; =====================================================================
; TITANS: THRONE OF DUST — fixed core ($E000): reset, NMI, IRQ, helpers
;
; Two display modes share one NMI and one IRQ:
;   ow3d_active = 1  3D overworld (Colossus Zero 3D engine): HUD split at
;                    scanline 22, ExRAM streaming at 224, spin transitions
;   ow3d_active = 0  2D screens and cover duels (Titans of War engine):
;                    sprite CHR banks, palette fades, VRAM queue, scroller
;                    and camera-whip splits
; ppu_loading = 1 while rendering is off for a load: the NMI then only
; plays music, so the main loop may write the PPU freely.
; =====================================================================

.segment "HEADER"
    .byte "NES", $1A
    .byte 64            ; 64 x 16 KiB = 1 MiB PRG-ROM
    .byte 128           ; 128 x 8 KiB = 1 MiB CHR-ROM
    .byte $52           ; mapper 5 (MMC5), battery
    .byte $08           ; NES 2.0
    .byte $00           ; mapper/submapper high bits
    .byte $00           ; ROM size high bits
    .byte $A0           ; PRG-NVRAM 64 KiB (64 << 10), no volatile PRG-RAM
    .byte $00           ; no CHR-RAM
    .byte $00           ; NTSC
    .byte 0, 0, 0

.segment "CODE"

reset:
    sei
    cld
    ldx #$40
    stx APU_FRAME
    ldx #$FF
    txs
    inx
    stx PPUCTRL
    stx PPUMASK
    stx $4010
    stx MMC5_IRQ_STAT
@vb1:
    bit PPUSTATUS
    bpl @vb1
@vb2:
    bit PPUSTATUS
    bpl @vb2

    lda #$03
    sta MMC5_PRG_MODE       ; 4 x 8 KiB PRG
    sta MMC5_CHR_MODE       ; 8 x 1 KiB CHR
    lda #$02
    sta MMC5_RAM_PRO1
    lda #$01
    sta MMC5_RAM_PRO2
    lda #WRAM_BANK_OW
    sta MMC5_PRG_RAM
    lda #$00
    sta MMC5_EX_MODE
    lda #$44
    sta MMC5_NT_MAP
    lda #($80 | BANK_FIXED_C000)
    sta MMC5_PRG_C000
    lda #($80 | BANK_FIXED_E000)
    sta MMC5_PRG_E000

    lda #$00
    tax
@clr:
    sta $0000,x
    sta $0100,x
    sta $0300,x
    sta $0400,x
    sta $0500,x
    sta $0600,x
    sta $0700,x
    inx
    bne @clr
    jsr clear_oam

    lda #$A7
    sta rng_lo
    lda #$3D
    sta rng_hi
    lda #$01
    sta ppu_loading
    lda #224
    sta irq_bot_line
    lda #$FF
    sta refresh_row
    sta skirm_foe
    lda #BANK_OW_ASSETS
    jsr bank_select_A000
    jsr call_audio_init

    lda #$A0                ; NMI on, 8x16 sprites
    sta ppu_ctrl_val
    sta PPUCTRL
    lda #$00
    sta ppu_mask_val
    cli
    lda #ST_STORY
    jsr set_state

main_loop:
    jsr read_joypad
    jsr rng_next
    lda game_state
    cmp #ST_OVERWORLD
    bne @not_ow
    jsr clear_oam
    jsr call_ow_tick
    jmp @done
@not_ow:
    cmp #ST_FIGHT
    bne @screens
    jsr call_fight_tick
    jmp @done
@screens:
    lda #BANK_SCREENS
    jsr bank_select_8000
    jsr screens_tick
@done:
    jsr wait_frame
    jmp main_loop

set_state:
    sta game_state
    lda #$00
    sta sub_state
    sta timer
    sta timer_hi
    rts

wait_frame:
    lda #$01
    sta nmi_ready
@w:
    lda nmi_ready
    bne @w
    rts

; ---------------------------------------------------------------------
; NMI
; ---------------------------------------------------------------------
nmi:
    pha
    txa
    pha
    tya
    pha

    lda ow3d_active
    jne nmi_3d_overworld
    lda ppu_loading
    beq @live
    lda #$00                ; loading: music only
    sta nmi_ready
    jmp nmi_ppu_end
@live:
    ; === 2D: duels and screens ===
    lda nmi_ready
    beq @no_ppu
    lda #$00
    sta OAMADDR
    lda #>oam_buf
    sta OAMDMA
    ldx #$00
@sb:
    lda spr_kb_hi,x
    sta MMC5_CHR_HI
    lda spr_kb_lo,x
    sta MMC5_CHR_SP0,x
    inx
    cpx #$08
    bne @sb
    lda pal_dirty
    beq @no_pal
    lda PPUSTATUS
    lda #$3F
    sta PPUADDR
    lda #$00
    sta PPUADDR
    ldx #$00
@pl:
    lda pal_buf,x
    sta PPUDATA
    inx
    cpx #32
    bne @pl
    lda #$00
    sta pal_dirty
@no_pal:
    lda vram_len
    beq @no_vq
    ldx #$00
@vq:
    lda vram_buf,x          ; packet: hi, lo, count, bytes...; hi = 0 ends
    beq @vq_done
    sta PPUADDR
    inx
    lda vram_buf,x
    sta PPUADDR
    inx
    ldy vram_buf,x
    inx
@vqc:
    lda vram_buf,x
    sta PPUDATA
    inx
    dey
    bne @vqc
    jmp @vq
@vq_done:
    lda #$00
    sta vram_len
    sta vram_buf
@no_vq:
    lda #$00
    sta nmi_ready
@no_ppu:
    lda chr_hi
    sta MMC5_CHR_HI
    lda PPUSTATUS
    lda scroll_x
    sta PPUSCROLL
    lda scroll_y
    sta PPUSCROLL
    lda ppu_ctrl_val
    sta PPUCTRL
    lda ppu_mask_val
    sta PPUMASK
    lda irq_on
    beq @no_irq
    lda split_mode
    beq @arm
    lda nx_x                ; latch the XY split the main loop prepared
    sta split_x
    lda nx_y
    sta sp_y
    lda nx_nt
    sta sp_nt
    lda nx_lo
    sta sp_lo
@arm:
    lda irq_line
    sta MMC5_IRQ_LINE
    lda #$80
    sta MMC5_IRQ_STAT
    jmp nmi_ppu_end
@no_irq:
    lda #$00
    sta MMC5_IRQ_STAT
    jmp nmi_ppu_end

nmi_3d_overworld:
    ; --- Cinematic camera: rows are flushed by the IRQ, only latch state here ---
    lda cine_mode
    jeq @normal3d
    lda cine_oam
    beq @c_no_oam
    lda #$00
    sta cine_oam
    sta OAMADDR
    lda #>oam_buf
    sta OAMDMA
    lda #$03
    sta MMC5_CHR_HI
    lda spr_bank_mech
    sta MMC5_CHR_SP0
    lda spr_bank_pilot
    sta MMC5_CHR_SP1
    lda spr_bank_h0
    sta MMC5_CHR_SP2
    lda spr_bank_h1
    sta MMC5_CHR_SP3
    lda spr_bank_h2
    sta MMC5_CHR_SP4
    lda cur_chr_chunk
    sta MMC5_CHR_HI
@c_no_oam:
    lda pal_dirty
    beq @c_no_pal
    lda #$44
    sta MMC5_NT_MAP
    lda PPUSTATUS
    lda #$3F
    sta PPUADDR
    lda #$00
    sta PPUADDR
    sta pal_dirty
    tax
@c_pal:
    lda pal_buf,x
    sta PPUDATA
    inx
    cpx #32
    bne @c_pal
@c_no_pal:
    lda cine_latch
    beq @c_no_sc
    lda next_ppu_sx
    sta ppu_sx
    lda next_ppu_sy
    sta ppu_sy
    lda next_split_v
    sta split_v_lo
@c_no_sc:
    lda #$00
    sta cine_latch
    sta nmi_ready
    jmp @rearm_3d

@normal3d:
    lda nmi_ready
    jeq @rearm_3d

    ; Atomic handshake: if tile streaming pending, only proceed if SL-224 flushed ExRAM!
    lda stream_rows_n
    ora stream_col_en
    beq @v3_go
    lda ex_flushed
    jeq @rearm_3d

@v3_go:
    lda #$00
    sta ex_flushed

    ; 1. OAM DMA + Latch Dynamic 3D Scaled Sprite CHR Banks cleanly in VBlank!
    lda #$00
    sta OAMADDR
    lda #>oam_buf
    sta OAMDMA

    lda #$03            ; Quarter 3 = 3D Sprites & HUD Font!
    sta MMC5_CHR_HI
    lda spr_bank_mech
    sta MMC5_CHR_SP0
    lda spr_bank_pilot
    sta MMC5_CHR_SP1
    lda spr_bank_h0
    sta MMC5_CHR_SP2
    lda spr_bank_h1
    sta MMC5_CHR_SP3
    lda spr_bank_h2
    sta MMC5_CHR_SP4
    lda #CHR_3D_FX
    sta MMC5_CHR_SP7
    lda cur_chr_chunk   ; Restore current biome's 3D ExGrafix Quarter (0, 1, or 2)!
    sta MMC5_CHR_HI

    ; Vertical mirroring during VBlank ($2000=NT0 3D, $2400=NT1 HUD)
    lda #$44
    sta MMC5_NT_MAP

    ; 2. Palette upload if dirty
    lda pal_dirty
    beq @no_pal3d
    lda PPUSTATUS
    lda #$3F
    sta PPUADDR
    lda #$00
    sta PPUADDR
    ldx #$00
@p3_lp:
    lda pal_buf,x
    sta PPUDATA
    inx
    cpx #32
    bne @p3_lp
    lda #$00
    sta pal_dirty
@no_pal3d:

    lda stream_rows_n
    ora stream_col_en
    pha

    ; 3. Flush 0..3 staged 32-tile NT rows (ExRAM already flushed at SL 224!)
    lda stream_rows_n
    jeq @chk_nt_col3d

    lda PPUSTATUS
    lda row_nt_hi+0
    sta PPUADDR
    lda row_nt_lo+0
    sta PPUADDR
    .repeat 32, i
        lda row_nt_buf+i
        sta PPUDATA
    .endrepeat
    lda stream_rows_n
    cmp #$02
    jcc @rows_done3d

    lda row_nt_hi+1
    sta PPUADDR
    lda row_nt_lo+1
    sta PPUADDR
    .repeat 32, i
        lda row_nt_buf+32+i
        sta PPUDATA
    .endrepeat
    lda stream_rows_n
    cmp #$03
    jcc @rows_done3d

    lda row_nt_hi+2
    sta PPUADDR
    lda row_nt_lo+2
    sta PPUADDR
    .repeat 32, i
        lda row_nt_buf+64+i
        sta PPUDATA
    .endrepeat

@rows_done3d:
    lda #$00
    sta stream_rows_n

@chk_nt_col3d:
    lda stream_col_en
    jeq @chk_hud3d
    lda #$A4            ; +32 vertical increment
    sta PPUCTRL
    lda PPUSTATUS
    lda #$20
    sta PPUADDR
    lda stream_col_ntx
    sta PPUADDR
    .repeat 30, i
        lda col_nt_buf+i
        sta PPUDATA
    .endrepeat
    lda #$A0            ; restore +1 horizontal increment
    sta PPUCTRL
    lda #$00
    sta stream_col_en

@chk_hud3d:
    pla
    bne @fin_3d
    lda hud_dirty
    beq @fin_3d
    lda PPUSTATUS
    lda #$24
    sta PPUADDR
    lda #$00
    sta PPUADDR
    ldx #$00
@uh1:
    lda hud_line1,x
    sta PPUDATA
    inx
    cpx #32
    bne @uh1
    ldx #$00
@uh2:
    lda hud_line2,x
    sta PPUDATA
    inx
    cpx #32
    bne @uh2
    lda #$00
    sta hud_dirty

@fin_3d:
    ; Atomically latch next frame's 2D scroll right alongside OAM & NT/ExRAM!
    lda next_ppu_sx
    sta ppu_sx
    lda next_ppu_sy
    sta ppu_sy
    lda next_split_v
    sta split_v_lo
    lda #$00
    sta nmi_ready

@rearm_3d:
    ; Setup Top HUD (SL 0..22, Normal BG mode using Quarter 3 HUD Font, NT1 $2400)
    lda #$00
    sta MMC5_EX_MODE
    lda #$55
    sta MMC5_NT_MAP
    lda PPUSTATUS
    lda #$00
    sta PPUSCROLL
    sta PPUSCROLL
    lda #$A0            ; NMI on, 8x16 sprites, BG=$0000
    sta PPUCTRL
    lda #$1E            ; Show BG + Sprites
    sta PPUMASK

    ; Arm Zero-Jitter Scanline 22 Split IRQ!
    lda #$00
    sta irq_stage
    lda #22
    sta MMC5_IRQ_LINE
    lda #$80
    sta MMC5_IRQ_STAT

nmi_ppu_end:
    inc frame_lo
    bne @fc_ok
    inc frame_hi
@fc_ok:
    lda cur_bank_8000
    pha
    lda #($80 | BANK_AUDIO)
    sta MMC5_PRG_8000
    jsr audio_tick
    pla
    sta cur_bank_8000
    ora #$80
    sta MMC5_PRG_8000
    pla
    tay
    pla
    tax
    pla
    rti

; ---------------------------------------------------------------------
; IRQ
;   2D: scroller split (X only) or the duel's camera-whip XY split
;   3D: stage 0 (SL 22) HUD -> ExGrafix view split,
;       stage 1 (SL 224) bezel + ExRAM flush (or cinematic row flush)
; ---------------------------------------------------------------------
irq_handler:
    pha
    lda MMC5_IRQ_STAT
    lda ow3d_active
    bne @ow
    lda split_mode
    beq @x_only
    lda PPUSTATUS
    lda sp_nt
    sta PPUADDR
    lda sp_y
    sta PPUSCROLL
    lda split_x
    sta PPUSCROLL
    lda sp_lo
    sta PPUADDR
    pla
    rti
@x_only:
    lda PPUSTATUS
    lda split_x
    sta PPUSCROLL
    lda #$00
    sta PPUSCROLL
    lda split_ctrl
    sta PPUCTRL
    pla
    rti
@ow:
    txa
    pha
    tya
    pha
    lda irq_stage
    bne @irq_bot

    ; === STAGE 0: EXACT HBLANK SPLIT ON BLACK SCANLINE 22 ===
    ldx #$05
@hb_w:
    dex
    bne @hb_w

    lda #$00
    sta PPUADDR
    lda ppu_sy
    sta PPUSCROLL
    lda ppu_sx
    sta PPUSCROLL

    lda #$01            ; ExGrafix Mode 1
    ldx #$00            ; Single-screen NT0 ($2000)
    ldy split_v_lo      ; Write 4: exact HBlank t -> v latch!
    sta MMC5_EX_MODE
    stx MMC5_NT_MAP
    sty PPUADDR

    lda #$01
    sta irq_stage
    lda irq_bot_line    ; 224, or higher up while the cinematic camera runs
    sta MMC5_IRQ_LINE
    jmp @irq_exit

    ; === STAGE 1: HBLANK BOTTOM BEZEL + ATOMIC EXRAM FLUSH ===
@irq_bot:
    ldx #$0B
@hb_b:
    dex
    bne @hb_b
    lda #$00
    sta PPUMASK
    sta MMC5_IRQ_STAT

    lda cine_mode
    beq @irq_norm
    jsr cine_flush
    jmp @irq_exit
@irq_norm:
    lda nmi_ready
    jeq @irq_exit

    lda #$02
    sta MMC5_EX_MODE    ; ExRAM CPU RAM mode

    lda stream_rows_n
    jeq @ib_col

    lda ptr1
    pha
    lda ptr1+1
    pha
    lda ptr2
    pha
    lda ptr2+1
    pha

    lda #>row_ex_buf
    sta ptr1+1
    lda #<row_ex_buf
    sta ptr1
    ldx #$00
@ib_rlp:
    lda row_ex_lo,x
    sta ptr2
    lda row_ex_hi,x
    sta ptr2+1
    jsr flush_ex_32
    lda ptr1
    clc
    adc #32
    sta ptr1
    bcc @ib_nc
    inc ptr1+1
@ib_nc:
    inx
    cpx stream_rows_n
    bne @ib_rlp

    pla
    sta ptr2+1
    pla
    sta ptr2
    pla
    sta ptr1+1
    pla
    sta ptr1

@ib_col:
    lda stream_col_en
    jeq @ib_done
    ldx stream_col_ntx
    .repeat 30, i
        lda col_ex_buf+i
        sta $5C00 + i * 32,x
    .endrepeat

@ib_done:
    lda #$01
    sta ex_flushed

@irq_exit:
    pla
    tay
    pla
    tax
    pla
    rti

flush_ex_32:
    ldy #$00
    .repeat 32, i
        lda (ptr1),y
        sta (ptr2),y
        .if i < 31
            iny
        .endif
    .endrepeat
    rts

; ---------------------------------------------------------------------
; Banking
; ---------------------------------------------------------------------
bank_select_8000:
    sta cur_bank_8000
    ora #$80
    sta MMC5_PRG_8000
    rts

bank_select_A000:
    sta cur_bank_A000
    ora #$80
    sta MMC5_PRG_A000
    rts

bank_8000 = bank_select_8000
bank_a000 = bank_select_A000

; ---------------------------------------------------------------------
; FAST 6502 LZSS + RLE DECOMPRESSOR (PRG ptr0 -> WRAM ptr1)
; Format:
;   $00             : End
;   $01..$7F        : Copy N literal bytes
;   $80..$BF <val>  : Repeat <val> (c & $3F) + 2 times
;   $C0..$FF <dist> : Copy (c & $3F) + 3 bytes from ptr1 - (dist + 1)
; ---------------------------------------------------------------------
; (cine_hook is called at most once per frame between tokens; it lives in
;  BANK06, which is always mapped here, and preserves ptr0/ptr1)
lzss_to_wram:
@next:
    lda frame_lo
    cmp cine_last
    beq @same
    jsr cine_hook
@same:
    ldy #$00
    lda (ptr0),y
    beq @done
    bmi @hi_tok
    ; --- Literal run of A (1..127) bytes ---
    sta tmp7
    inc ptr0
    bne @l1
    inc ptr0+1
@l1:
    tay
    dey
@lit_lp:
    lda (ptr0),y
    sta (ptr1),y
    dey
    bpl @lit_lp
    lda tmp7
    clc
    adc ptr0
    sta ptr0
    bcc @adv_dst
    inc ptr0+1
    ; --- ptr1 += tmp7 ---
@adv_dst:
    lda tmp7
    clc
    adc ptr1
    sta ptr1
    bcc @next
    inc ptr1+1
    jmp @next
@done:
    rts

@hi_tok:
    cmp #$C0
    bcs @lz_match
    ; --- RLE Repeat: (A & $3F) + 2 copies of next byte ---
    and #$3F
    adc #$02            ; C = 0 from the compare
    sta tmp7
    iny
    lda (ptr0),y
    ldy tmp7
    dey
@rle_lp:
    sta (ptr1),y
    dey
    bpl @rle_lp
@adv_src2:
    lda ptr0
    clc
    adc #$02
    sta ptr0
    bcc @adv_dst
    inc ptr0+1
    jmp @adv_dst

@lz_match:
    ; --- LZ Back-Reference: (A & $3F) + 3 bytes from ptr1 - (dist + 1) ---
    and #$3F
    clc
    adc #$03
    sta tmp7
    tax
    iny
    lda (ptr0),y        ; A = dist - 1; ptr2 = ptr1 + ~A - 256
    eor #$FF
    clc
    adc ptr1
    sta ptr2
    lda ptr1+1
    adc #$FF
    sta ptr2+1
    ldy #$00
@lz_lp:                 ; must copy forwards: source may overlap destination
    lda (ptr2),y
    sta (ptr1),y
    iny
    dex
    bne @lz_lp
    jmp @adv_src2

; ---------------------------------------------------------------------
; Cross-bank trampolines
; ---------------------------------------------------------------------
call_audio_init:
    lda #BANK_AUDIO
    jsr bank_select_8000
    jmp audio_init

; A = song / sfx (A and X preserved for the overworld's callers)
call_audio_play_song:
    pha
    lda cur_bank_8000
    pha
    lda #BANK_AUDIO
    jsr bank_select_8000
    tsx
    lda $0102,x
    jsr audio_play_song
    pla
    jsr bank_select_8000
    pla
    rts

call_audio_play_sfx:
    pha
    lda cur_bank_8000
    pha
    lda #BANK_AUDIO
    jsr bank_select_8000
    tsx
    lda $0102,x
    jsr audio_play_sfx
    pla
    jsr bank_select_8000
    pla
    rts

play_song = call_audio_play_song
play_sfx  = call_audio_play_sfx

call_ow_init:
    lda #BANK_OVERWORLD
    jsr bank_select_8000
    jmp ow_init

call_ow_tick:
    lda #BANK_OVERWORLD
    jsr bank_select_8000
    jmp ow_tick

call_ow3d_render_sprites:
    lda #BANK_OW3D_SPR
    jsr bank_select_8000
    jsr render_3d_sprites
    lda #BANK_OVERWORLD
    jmp bank_select_8000

call_ow3d_project_point:
    lda #BANK_OW3D_SPR
    jsr bank_select_8000
    jsr project_3d_fast
    lda #BANK_OVERWORLD
    jmp bank_select_8000

call_fight_tick:
    lda #BANK_GAME
    jsr bank_select_8000
    lda #BANK_GAME2
    jsr bank_select_A000
    jmp fight_tick

; The overworld hands over to a 2D state (A = state): its display is off
ow_to_state:
    pha
    lda #$00
    sta ow3d_active
    sta MMC5_IRQ_STAT
    sta cine_mode
    lda #$44
    sta MMC5_NT_MAP
    pla
    jmp set_state

; Varro's last life is gone
game_over:
    lda #ST_GAMEOVER
    jmp ow_to_state

; ---------------------------------------------------------------------
; PPU on/off. Off: rendering stops at the next NMI, then the NMI keeps
; its hands off the PPU until ppu_on. NMIs stay enabled for the music.
; ---------------------------------------------------------------------
ppu_off:
    lda #$00
    sta ow3d_active
    sta irq_on
    sta split_mode
    sta MMC5_IRQ_STAT
    sta ppu_mask_val
    lda ppu_loading
    bne @already
    jsr wait_frame
@already:
    lda #$01
    sta ppu_loading
    lda #$00
    sta PPUMASK
    sta MMC5_EX_MODE
    lda #$44
    sta MMC5_NT_MAP
    rts

; 2D screens and duels: ExGrafix on, rendering on from the next frame
ppu_on:
    lda #$01
    sta MMC5_EX_MODE
    lda #$1E
    sta ppu_mask_val
    lda #$A0
    sta ppu_ctrl_val
    lda #$01
    sta pal_dirty
    lda #$00
    sta ppu_loading
    jmp wait_frame

; ---------------------------------------------------------------------
; Input / RNG / OAM
; ---------------------------------------------------------------------
read_joypad:
    lda pad1
    sta pad1_prev
    lda #$01
    sta JOY1
    lda #$00
    sta JOY1
    ldx #$08
@lp:
    lda JOY1
    lsr a
    rol pad1
    dex
    bne @lp
    lda pad1_prev
    eor #$FF
    and pad1
    sta pad1_new
    rts

rng_next:
    lda rng_lo
    asl a
    rol rng_hi
    bcc @no_xor
    eor #$2D
@no_xor:
    sta rng_lo
    adc frame_lo
    rts

clear_oam:
    lda #$FF
    ldx #$00
@lp:
    sta oam_buf,x
    inx
    inx
    inx
    inx
    bne @lp
    stx oam_ptr
    stx oam_full
    rts

; Overworld API: tmp0 = x, tmp1 = y, tmp2 = tile, tmp3 = attr
oam_push:
    ldx oam_ptr
    cpx #$FC
    bcs @full
    lda tmp1
    sta oam_buf,x
    inx
    lda tmp2
    sta oam_buf,x
    inx
    lda tmp3
    sta oam_buf,x
    inx
    lda tmp0
    sta oam_buf,x
    inx
    stx oam_ptr
@full:
    rts

; Duel API: A = y, X = x, tmp0 = tile, tmp1 = attr. Clobbers Y.
spr_push:
    ldy oam_full
    bne @full
    ldy oam_ptr
    sta oam_buf,y
    lda tmp0
    sta oam_buf+1,y
    lda tmp1
    sta oam_buf+2,y
    txa
    sta oam_buf+3,y
    iny
    iny
    iny
    iny
    sty oam_ptr
    bne @full
    inc oam_full
@full:
    rts

clear_nametable_1:
    lda PPUSTATUS
    lda #$24
    sta PPUADDR
    lda #$00
    sta PPUADDR
    ldy #$04
    lda #$20
@nt_y:
    ldx #240
@nt_x:
    sta PPUDATA
    dex
    bne @nt_x
    dey
    bne @nt_y
    lda #$00
    ldx #64
@at_lp:
    sta PPUDATA
    dex
    bne @at_lp
    rts

; ---------------------------------------------------------------------
; Palette fade: pal_buf = pal_base darkened by fade_lvl (0 = full, 4 = black)
; ---------------------------------------------------------------------
apply_fade:
    ldx #$1F
@l:
    lda pal_base,x
    ldy fade_lvl
    beq @st
@dim:
    sec
    sbc #$10
    bcc @blk
    dey
    bne @dim
    jmp @st
@blk:
    lda #$0F
@st:
    cmp #$0D
    bne @w
    lda #$0F
@w:
    sta pal_buf,x
    dex
    bpl @l
    lda #$01
    sta pal_dirty
    rts

fade_in_tick:
    lda fade_lvl
    beq @done
    lda frame_lo
    and #$03
    bne @nc
    dec fade_lvl
    jsr apply_fade
@nc:
    clc
    rts
@done:
    sec
    rts

fade_out_tick:
    lda fade_lvl
    cmp #$04
    bcs @done
    lda frame_lo
    and #$03
    bne @nc
    inc fade_lvl
    jsr apply_fade
@nc:
    clc
    rts
@done:
    sec
    rts

; ---------------------------------------------------------------------
; VRAM queue: A bytes from (ptr0) to PPU address tmp2:tmp3 (hi:lo)
; ---------------------------------------------------------------------
vq_bytes:
    sta tmp4
    ldx vram_len
    lda tmp2
    sta vram_buf,x
    lda tmp3
    sta vram_buf+1,x
    lda tmp4
    sta vram_buf+2,x
    inx
    inx
    inx
    ldy #$00
@c:
    lda (ptr0),y
    sta vram_buf,x
    inx
    iny
    cpy tmp4
    bne @c
    lda #$00
    sta vram_buf,x
    stx vram_len
    rts

; One byte A at NT0 column X, row Y (via queue)
vq_tile:
    pha
    jsr nt_addr
    ldx vram_len
    lda tmp2
    sta vram_buf,x
    lda tmp3
    sta vram_buf+1,x
    lda #$01
    sta vram_buf+2,x
    pla
    sta vram_buf+3,x
    lda #$00
    sta vram_buf+4,x
    inx
    inx
    inx
    inx
    stx vram_len
    rts

; tmp2:tmp3 = $2000 + Y*32 + X
nt_addr:
    tya
    lsr a
    lsr a
    lsr a
    ora #$20
    sta tmp2
    tya
    asl a
    asl a
    asl a
    asl a
    asl a
    sta tmp3
    txa
    ora tmp3
    sta tmp3
    rts

; Clear both nametables to tile 0 and ExRAM to font bank / palette 0 (PPU off)
clear_screens:
    lda #$02
    sta MMC5_EX_MODE
    lda PPUSTATUS
    lda #$20
    sta PPUADDR
    lda #$00
    sta PPUADDR
    ldy #$08
    tax
@n:
    sta PPUDATA
    inx
    bne @n
    dey
    bne @n
    ldx #$00
@e:
    sta $5C00,x
    sta $5D00,x
    sta $5E00,x
    sta $5F00,x
    inx
    bne @e
    rts

; Print zero-terminated string (str_ptr) at column X, row Y, PPU off.
; $0A starts a new line two rows down at the same column.
print_direct:
    stx tmp5
    sty tmp6
@line:
    ldx tmp5
    ldy tmp6
    jsr nt_addr
    lda PPUSTATUS
    lda tmp2
    sta PPUADDR
    lda tmp3
    sta PPUADDR
    ldy #$00
@c:
    lda (str_ptr),y
    beq @done
    iny
    cmp #$0A
    beq @nl
    sta PPUDATA
    jmp @c
@nl:
    tya
    clc
    adc str_ptr
    sta str_ptr
    bcc @nc
    inc str_ptr+1
@nc:
    inc tmp6
    inc tmp6
    jmp @line
@done:
    rts

; Duel screen A (arena*6 + view) -> NT0 + ExRAM, PPU off. $A000 is restored.
load_view:
    tax
    lda cur_bank_A000
    pha
    lda view_bank,x
    clc
    adc #BANK_VIEWS
    jsr bank_select_A000
    lda view_lo,x
    sta ptr0
    lda view_hi,x
    sta ptr0+1
    lda PPUSTATUS
    lda #$20
    sta PPUADDR
    lda #$00
    sta PPUADDR
    ldx #$04
    ldy #$00
@nt:
    lda (ptr0),y
    sta PPUDATA
    iny
    cpx #$01
    bne @nt_go
    cpy #$C0
    beq @nt_end
@nt_go:
    cpy #$00
    bne @nt
    inc ptr0+1
    dex
    bne @nt
@nt_end:
    tya
    clc
    adc ptr0
    sta ptr0
    bcc @ok
    inc ptr0+1
@ok:
    lda #$02
    sta MMC5_EX_MODE
    lda #<MMC5_EXRAM
    sta ptr1
    lda #>MMC5_EXRAM
    sta ptr1+1
    ldx #$04
    ldy #$00
@ex:
    lda (ptr0),y
    sta (ptr1),y
    iny
    cpx #$01
    bne @ex_go
    cpy #$C0
    beq @ex_end
@ex_go:
    cpy #$00
    bne @ex
    inc ptr0+1
    inc ptr1+1
    dex
    bne @ex
@ex_end:
    pla
    jmp bank_select_A000

; Panel A at tile column X, row Y, PPU off. Palettes -> pal_base 0..15. $A000 restored.
load_panel:
    stx tmp5
    sty tmp6
    tax
    lda cur_bank_A000
    pha
    lda panel_w,x
    sta tmp0
    lda panel_h,x
    sta tmp1
    lda panel_bank,x
    clc
    adc #BANK_PANELS
    jsr bank_select_A000
    lda panel_lo,x
    sta ptr0
    lda panel_hi,x
    sta ptr0+1
    lda tmp0
    sta MMC5_MUL_A
    lda tmp1
    sta MMC5_MUL_B
    lda MMC5_MUL_A
    clc
    adc ptr0
    sta ptr2
    lda MMC5_MUL_B
    adc ptr0+1
    sta ptr2+1
    lda tmp1
    sta tmp7
@row:
    ldx tmp5
    ldy tmp6
    jsr nt_addr
    lda PPUSTATUS
    lda tmp2
    sta PPUADDR
    lda tmp3
    sta PPUADDR
    ldy #$00
@n:
    lda (ptr0),y
    sta PPUDATA
    iny
    cpy tmp0
    bne @n
    lda tmp3
    sta ptr1
    lda tmp2
    and #$03
    ora #>MMC5_EXRAM
    sta ptr1+1
    lda #$02
    sta MMC5_EX_MODE
    ldy #$00
@e:
    lda (ptr2),y
    sta (ptr1),y
    iny
    cpy tmp0
    bne @e
    lda tmp0
    clc
    adc ptr0
    sta ptr0
    bcc @c1
    inc ptr0+1
@c1:
    lda tmp0
    clc
    adc ptr2
    sta ptr2
    bcc @c2
    inc ptr2+1
@c2:
    inc tmp6
    dec tmp7
    bne @row
    ldy #$0F
@p:
    lda (ptr2),y
    sta pal_base,y
    dey
    bpl @p
    pla
    jmp bank_select_A000

; ---------------------------------------------------------------------
; The Nine Lands' two treasure chests sit in random lands each quest
; ---------------------------------------------------------------------
; Pick two different lands: one health box chest, one shield chest
chest_rooms_roll:
    jsr chest_rand9
    sta chest_heal_room
@again:
    jsr chest_rand9
    cmp chest_heal_room
    beq @again
    sta chest_shld_room
    rts

; A = random land 0..8
chest_rand9:
    jsr rng_next
@m:
    cmp #9
    bcc @r
    sbc #9
    jmp @m
@r:
    rts

; A save from before v1.3 has no chest lands: roll them, fresh and unopened
chest_rooms_check:
    lda chest_heal_room
    cmp #9
    bcs @bad
    lda chest_shld_room
    cmp #9
    bcs @bad
    cmp chest_heal_room
    bne @ok
@bad:
    lda #$00
    sta chest_flags
    sta chest_flags+1
    jmp chest_rooms_roll
@ok:
    rts

; X = land -> A = ITEM_* in its chest, 0 if it has none (X preserved)
room_chest_item:
    cpx chest_heal_room
    bne @s
    lda #ITEM_HEAL
    rts
@s:
    cpx chest_shld_room
    bne @n
    lda #ITEM_SHIELD
    rts
@n:
    lda #$00
    rts

; ---------------------------------------------------------------------
; Battery save (PRG-RAM bank 1): "TOD1", checksum, quest state
; ---------------------------------------------------------------------
SAVE_LEN = save_end - save_begin

; tmp0 = checksum of the save in WRAM bank 1 (bank mapped by the caller)
save_sum:
    lda #$5A
    ldx #$00
@l:
    clc
    adc SAVE_DATA,x
    eor #$A5
    inx
    cpx #SAVE_LEN
    bne @l
    sta tmp0
    rts

save_game:
    lda #WRAM_BANK_SAVE
    sta MMC5_PRG_RAM
    ldx #$00
@c:
    lda save_begin,x
    sta SAVE_DATA,x
    inx
    cpx #SAVE_LEN
    bne @c
    jsr save_sum
    lda tmp0
    sta SAVE_SUM
    lda chest_heal_room
    sta SAVE_DATA + SAVE_LEN
    lda chest_shld_room
    sta SAVE_DATA + SAVE_LEN + 1
    ldx #$03
@m:
    lda save_magic,x
    sta SAVE_MAGIC,x
    dex
    bpl @m
    lda #WRAM_BANK_OW
    sta MMC5_PRG_RAM
    rts

; C set if a valid save exists (also loads it when A = 1)
save_check:
    sta tmp1
    lda #WRAM_BANK_SAVE
    sta MMC5_PRG_RAM
    ldx #$03
@m:
    lda SAVE_MAGIC,x
    cmp save_magic,x
    bne @no
    dex
    bpl @m
    jsr save_sum
    lda tmp0
    cmp SAVE_SUM
    bne @no
    lda tmp1
    beq @yes
    ldx #$00
@c:
    lda SAVE_DATA,x
    sta save_begin,x
    inx
    cpx #SAVE_LEN
    bne @c
    lda SAVE_DATA + SAVE_LEN
    sta chest_heal_room
    lda SAVE_DATA + SAVE_LEN + 1
    sta chest_shld_room
    jsr chest_rooms_check
@yes:
    lda #WRAM_BANK_OW
    sta MMC5_PRG_RAM
    sec
    rts
@no:
    lda #WRAM_BANK_OW
    sta MMC5_PRG_RAM
    clc
    rts

save_magic: .byte "TOD1"

.segment "VECTORS"
    .word nmi, reset, irq_handler
