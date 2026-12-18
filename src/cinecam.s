; =====================================================================
; TITANS: THRONE OF DUST — Cinematic Camera (spin / whip transitions)
; (engine from Colossus Zero 3D; 16 yaws of 22.5 degrees)
;
; The normal orbit streams 3 rows/frame. The cinematic camera instead:
;   - letterboxes the view at scanline CINE_LINE, buying ~5,800 blanked cycles
;   - stages a whole 24-row view in WRAM, then flushes 8 rows/frame (NT + ExRAM)
;     from the bottom IRQ while the CPU is already decompressing the next angle
;   - runs cine_hook once per frame from inside the decompressor, so sprites
;     stay at 60 fps however long a view takes
;
;   cine_spin_out  A=dir   quarter turn + fade to black, leaving a map screen
;   cine_arm_in    A=dir   make the next ow_load_room spin/fade in
; dir: CINE_CW / CINE_CCW. A, B or START skips any of it.
; =====================================================================

CINE_CW     = 1
CINE_CCW    = 2
CINE_INTRO  = 3
CINE_N      = 4         ; steps per transition spin (4 x 22.5 deg = 90 deg)
CINE_U      = 64        ; camera centred on the whole island
CINE_V      = 72        ; tile aligned: landing shake adds 0..7 without streaming
CINE_PACE   = 5         ; frames per 15 deg step at full speed
INTRO_STEPS = 48        ; 48 x 15 deg = 720 deg
INTRO_DROP  = 24        ; mech starts its descent with this many steps left
INTRO_H     = 136       ; starting altitude in pixels (above the top of the screen)
LAND_FRAMES = 28
NUM_STARS   = 14

; ---------------------------------------------------------------------
; FIXED BANK: 8-ROW BLANKED FLUSH (called from the bottom IRQ, rendering off)
; Budget: CINE_LINE..NMI = 51 scanlines (~5,800 cycles); cost ~5,000.
; ---------------------------------------------------------------------
.segment "CODE2"
cine_flush:
    ldx cine_rows
    bmi cine_idle
    lda #$02
    sta MMC5_EX_MODE
    cpx #$00
    bne @go
    lda #$01
    sta cine_latch      ; new scroll goes live together with the first rows
@go:
    lda PPUSTATUS
cine_row:
    stx cine_k
    lda cine_hi,x
    sta PPUADDR
    and #$03
    ora cine_page_tbl,x
    tay
    lda cine_jt_lo,y
    sta cine_jmp
    lda cine_jt_hi,y
    sta cine_jmp+1
    lda cine_lo,x
    sta PPUADDR
    tay
    lda cine_slot_tbl,x
    tax
    jmp (cine_jmp)
cine_row_done:
    ldx cine_k
    inx
    txa
    and #$07
    bne cine_row
    cpx #24
    bne @st
    ldx #$FF
@st:
    stx cine_rows
    rts
cine_idle:
    lda cine_bar        ; restore HUD divider row (NT1 row 2) after the intro
    beq @nb
    lda #$00
    sta cine_bar
    lda #$44
    sta MMC5_NT_MAP
    lda PPUSTATUS
    lda #$24
    sta PPUADDR
    lda #$40
    sta PPUADDR
    lda #$03
    ldx #32
@bar:
    sta PPUDATA
    dex
    bne @bar
@nb:
    rts

; One unrolled row copier per (staging page, ExRAM page)
.repeat 3, sp
    .repeat 4, dp
        .ident(.sprintf("cine_row_%d_%d", sp, dp)):
        .repeat 32, i
            lda cine_nt + sp*256 + i,x
            sta PPUDATA
        .endrepeat
        .repeat 32, i
            lda cine_ex + sp*256 + i,x
            sta $5C00 + dp*256 + i,y
        .endrepeat
        jmp cine_row_done
    .endrepeat
.endrepeat

cine_jt_lo:
.repeat 3, sp
    .repeat 4, dp
        .byte <.ident(.sprintf("cine_row_%d_%d", sp, dp))
    .endrepeat
.endrepeat
cine_jt_hi:
.repeat 3, sp
    .repeat 4, dp
        .byte >.ident(.sprintf("cine_row_%d_%d", sp, dp))
    .endrepeat
.endrepeat
cine_page_tbl:          ; staging page * 4
.repeat 24, i
    .byte (i / 8) * 4
.endrepeat
cine_slot_tbl:          ; offset inside the staging page
.repeat 24, i
    .byte (i .mod 8) * 32
.endrepeat

; ---------------------------------------------------------------------
; BANK06: SEQUENCING
; ---------------------------------------------------------------------
.segment "OWCODE"

; A = yaw that may be -16..31 -> 0..15
cine_wrap_yaw:
    and #(NUM_YAW - 1)
    rts

; Advance cam_yaw one step in cine_dir
cine_step_yaw:
    lda cine_dir
    cmp #CINE_CCW
    beq @ccw
    lda cam_yaw
    clc
    adc #$01
    jmp @set
@ccw:
    lda cam_yaw
    sec
    sbc #$01
@set:
    jsr cine_wrap_yaw
    sta cam_yaw
    rts

; Next room load spins in with direction A and settles on the current yaw
cine_arm_in:
    sta cine_in
    sta cine_dir
    lda cam_yaw
    sta cine_yaw_end
    ldx cine_dir
    cpx #CINE_CCW
    beq @ccw
    sec
    sbc #CINE_N
    jmp @set
@ccw:
    clc
    adc #CINE_N
@set:
    jsr cine_wrap_yaw
    sta cam_yaw
    rts

; Snapshot live palette, then use cine_fade to show it at any brightness
cine_grab_pal:
    ldx #31
@lp:
    lda pal_buf,x
    sta cine_pal,x
    dex
    bpl @lp
    rts

; A = fade level (0 = full colour .. 4 = black)
cine_fade:
    asl a
    asl a
    asl a
    asl a
    sta tmp0
    ldx #31
@lp:
    lda cine_pal,x
    and #$0F
    cmp #$0D
    bcs @blk
    lda cine_pal,x
    sec
    sbc tmp0
    bcs @st
@blk:
    lda #$0F
@st:
    sta pal_buf,x
    dex
    bpl @lp
    lda #$01
    sta pal_dirty
    rts

; ow_load_room: hide the new palette until the spin-in fades it up
cine_load_pal:
    lda cine_in
    beq @no
    jsr cine_grab_pal
    lda #$04
    jmp cine_fade
@no:
    rts

; ow_load_room: starting camera position
cine_load_cam:
    lda cine_in
    bne @cine
    jmp snap_cam_to_player
@cine:
    lda #CINE_U
    sta cam_u
    lda #CINE_V
    sta cam_v
    jmp update_split_scroll

; ow_load_room: last step before rendering is switched on
cine_load_begin:
    ldx #224
    lda cine_in
    beq @set
    ldx #CINE_LINE
    cmp #CINE_INTRO
    bne @set
    jsr clear_nametable_1 ; nothing but space above the island
    jsr clear_oam
    ldx #CINE_LINE
    lda #CINE_INTRO
@set:
    stx irq_bot_line
    pha
    jsr cine_reset
    pla
    sta cine_mode
    rts

cine_reset:
    lda #$00
    sta cine_skip
    sta cine_fr
    sta cine_latch
    sta cine_bar
    sta cine_drop
    sta cine_land
    sta stream_rows_n
    sta stream_col_en
    sta ex_flushed
    lda #$FF
    sta cine_rows
    sta refresh_row
    lda #$01
    sta cine_oam
    rts

; ---------------------------------------------------------------------
; Once-per-frame work during cinematics (called from decompressor & waits).
; Must preserve ptr0/ptr1. Runs with BANK06 at $8000, any bank at $A000.
; ---------------------------------------------------------------------
cine_hook:
    lda frame_lo
    sta cine_last
    lda cine_mode
    bne @on
    rts
@on:
    inc cine_fr
    jsr read_joypad
    lda pad1_new
    and #(BTN_A | BTN_B | BTN_START)
    ora cine_skip
    sta cine_skip
    lda cine_mode
    cmp #CINE_INTRO
    bne @done
    jmp intro_frame
@done:
    rts

cine_poll:
    lda frame_lo
    cmp cine_last
    beq @no
    jmp cine_hook
@no:
    rts

; Wait until at least A frames have passed since the previous step
cine_wait_pace:
    sta cine_pace
@lp:
    jsr cine_poll
    lda cine_skip
    bne @go
    lda cine_fr
    cmp cine_pace
    bcc @lp
@go:
    lda #$00
    sta cine_fr
    rts

cine_wait_upload:
    jsr cine_poll
    lda cine_rows
    bpl cine_wait_upload
    rts

; ---------------------------------------------------------------------
; Stage 24 view rows starting A rows below the top of the camera window
; and hand them to the IRQ. The view buffer is free again on return.
; ---------------------------------------------------------------------
cine_present:
    sta cine_base
    jsr cine_wait_upload
    jsr update_split_scroll
    lda cam_u
    lsr a
    lsr a
    lsr a
    sta tmp1            ; first view column (0..16)
    lda #32
    sec
    sbc tmp1
    sta tmp2            ; columns before the nametable wraps
    lda #<cine_nt
    clc
    adc tmp1
    sta ptr2
    sta cine_ptr
    lda #>cine_nt
    sta ptr2+1
    lda #>cine_ex
    sta cine_ptr+1
    ldx #$00
@row:
    jsr cine_poll_x
    lda cam_v
    lsr a
    lsr a
    lsr a
    clc
    adc cine_base
    stx tmp3
    clc
    adc tmp3
    cmp #VIEW_HT
    bcc @in
    lda #(VIEW_HT - 1)
@in:
    tay                 ; Y = view row
    lda row48_lo,y
    clc
    adc tmp1
    sta ptr0
    lda row48_hi,y
    adc #>VIEW_WRAM_NT
    sta ptr0+1
    lda ptr0            ; ExRAM plane = NT plane + 1,824
    clc
    adc #<(VIEW_WRAM_EX - VIEW_WRAM_NT)
    sta ptr1
    lda ptr0+1
    adc #>(VIEW_WRAM_EX - VIEW_WRAM_NT)
    sta ptr1+1
    lda mod30_tbl,y
    tay
    lda row32_lo,y
    sta cine_lo,x
    lda row32_hi,y
    ora #$20
    sta cine_hi,x

    ldy #$00
@c1:
    lda (ptr0),y
    sta (ptr2),y
    lda (ptr1),y
    sta (cine_ptr),y
    iny
    cpy tmp2
    bne @c1
    cpy #32
    beq @next
    ; wrapped columns land 32 bytes earlier: back to the start of this slot
    jsr cine_dst_back
@c2:
    lda (ptr0),y
    sta (ptr2),y
    lda (ptr1),y
    sta (cine_ptr),y
    iny
    cpy #32
    bne @c2
    jsr cine_dst_fwd
@next:
    jsr cine_dst_fwd
    inx
    cpx #24
    bne @row
    lda #$00
    sta cine_rows       ; go!
    rts

.assert <VIEW_WRAM_NT = 0, error, "cine_present assumes a page-aligned view"
.assert <cine_nt = 0 && <cine_ex = 0, error, "staging buffers must be page aligned"

cine_dst_fwd:
    lda ptr2
    clc
    adc #32
    sta ptr2
    sta cine_ptr
    bcc @ok
    inc ptr2+1
    inc cine_ptr+1
@ok:
    rts
cine_dst_back:
    lda ptr2
    sec
    sbc #32
    sta ptr2
    sta cine_ptr
    bcs @ok
    dec ptr2+1
    dec cine_ptr+1
@ok:
    rts

; cine_poll for use inside cine_present (the hook clobbers tmp1..tmp3 and X)
cine_poll_x:
    lda frame_lo
    cmp cine_last
    beq @no
    txa
    pha
    lda tmp1
    pha
    lda tmp2
    pha
    jsr cine_hook
    pla
    sta tmp2
    pla
    sta tmp1
    pla
    tax
@no:
    rts

cine_draw_actors:
    lda #$00
    sta cine_oam
    jsr clear_oam
    jsr call_ow3d_render_sprites
    lda #$01
    sta cine_oam
    rts

; Move the camera a fraction of the way to (cine_tu, cine_tv); exact on last step
cine_ease_cam:
    lda cine_tu
    sec
    sbc cam_u
    jsr @frac
    clc
    adc cam_u
    sta cam_u
    lda cine_tv
    sec
    sbc cam_v
    jsr @frac
    clc
    adc cam_v
    sta cam_v
    rts
@frac:
    ldx cine_left
    cpx #$02
    bcc @all
    beq @half
    cmp #$80
    ror a
@half:
    cmp #$80
    ror a
@all:
    rts

; ---------------------------------------------------------------------
; SPIN OUT: quarter turn, pull back to the whole island, fade to black
; ---------------------------------------------------------------------
cine_spin_out:
    sta cine_dir
    lda cam_yaw
    sta cine_yaw_end    ; restored at the end
    lda #CINE_U
    sta cine_tu
    lda #CINE_V
    sta cine_tv
    jsr cine_grab_pal
    jsr cine_reset
    lda #CINE_LINE
    sta irq_bot_line
    lda #CINE_CW
    sta cine_mode
    lda #SFX_DASH
    jsr call_audio_play_sfx
    lda #CINE_N
    sta cine_left
@step:
    jsr cine_step_yaw
    jsr cine_ease_cam
    jsr ow3d_decompress_active_view
    lda #CINE_PACE
    jsr cine_wait_pace
    lda #$00
    jsr cine_present
    jsr cine_draw_actors
    lda #$05            ; levels 0,0,1,2,3,4
    sec
    sbc cine_left
    bcs @f
    lda #$00
@f:
    jsr cine_fade
    lda cine_skip
    bne @end
    dec cine_left
    bne @step
    lda #CINE_PACE
    jsr cine_wait_pace
@end:
    lda #$04            ; also reached by a skip: always leave on black
    jsr cine_fade
@blk:
    lda pal_dirty
    bne @blk
    sta cine_mode
    lda cine_yaw_end
    sta cam_yaw
    rts

; ---------------------------------------------------------------------
; SPIN IN / INTRO: runs at the end of ow_load_room when cine_in is armed
; ---------------------------------------------------------------------
cine_play_in:
    lda cine_in
    bne @go
    rts
@go:
    cmp #CINE_INTRO
    jeq cine_play_intro

    ; Where the follow camera will want to be once the spin settles
    lda cam_yaw
    pha
    lda cine_yaw_end
    sta cam_yaw
    jsr snap_cam_to_player
    lda cam_u
    sta cine_tu
    lda cam_v
    sta cine_tv
    pla
    sta cam_yaw
    jsr cine_load_cam

    lda #CINE_N
    sta cine_left
@step:
    jsr cine_step_yaw
    lda cine_skip
    beq @ns
    lda #$01
    sta cine_left
    lda cine_yaw_end
    sta cam_yaw
@ns:
    jsr cine_ease_cam
    jsr ow3d_decompress_active_view
    lda #CINE_PACE
    jsr cine_wait_pace
    lda #$00
    jsr cine_present
    jsr cine_draw_actors
    lda cine_left       ; levels 3,2,1,0,0,0
    sec
    sbc #$03
    bcs @f
    lda #$00
@f:
    jsr cine_fade
    dec cine_left
    bne @step
    jmp cine_handoff

; Fill the letterboxed rows, then give the screen back to the normal engine
cine_handoff:
    lda #$02
    jsr cine_present    ; rows 2..25 = everything the full-height view needs
    jsr cine_wait_upload
    lda #$00
    jsr cine_fade
@w:
    lda pal_dirty
    ora cine_bar
    bne @w
    jsr cine_draw_actors
@wo:
    lda cine_oam
    bne @wo
    lda cam_u
    lsr a
    lsr a
    lsr a
    sta cam_tx_prev
    lda cam_v
    lsr a
    lsr a
    lsr a
    sta cam_ty_prev
    lda #$00
    sta cine_in
    sta cine_mode
    sta nmi_ready
    sta pad1_new
    lda #224
    sta irq_bot_line
    lda #$01
    sta hud_dirty
    jmp update_hud_strings ; rebuild now: the next NMI may upload before ow_tick runs

; ---------------------------------------------------------------------
; INTRO: 720 deg orbit while the Aegis Strider drops from space
; ---------------------------------------------------------------------
cine_play_intro:
    lda #CINE_CW
    sta cine_dir
    lda #<INTRO_H
    sta cine_h+1
    lda #$00
    sta cine_h
    sta cine_star
    lda #(CHR_MECH_BASE + 6)
    sta spr_bank_mech
    ; The landing site is the island's centre, so it stays put on screen
    lda mech_x
    sta tmp0
    lda mech_y
    sta tmp1
    lda mech_z
    sta tmp2
    jsr call_ow3d_project_point
    lda proj_sx
    sta cine_sx
    lda proj_sy
    sta cine_sy
    jsr intro_pose

    lda #INTRO_STEPS
    sta cine_left
@step:
    jsr cine_step_yaw
    lda cine_skip
    beq @ns
    lda #$01
    sta cine_left
    sta cine_drop
    lda cine_yaw_end
    sta cam_yaw
    lda #$00
    sta cine_h
    sta cine_h+1
@ns:
    jsr ow3d_decompress_active_view
    ldx cine_left
    lda #CINE_PACE
    cpx #9
    bcs @p
    lda intro_pace-1,x  ; ease out of the spin
@p:
    jsr cine_wait_pace
    lda #$00
    jsr cine_present
    jsr intro_pose
    lda cine_left       ; fade up from black over the first steps
    sec
    sbc #(INTRO_STEPS - 3)
    bcs @f
    lda #$00
@f:
    jsr cine_fade
    lda cine_left
    cmp #(INTRO_DROP + 1)
    bne @nd
    lda #$01
    sta cine_drop
@nd:
    dec cine_left
    bne @step
@land:
    jsr cine_poll
    lda cine_land
    cmp #LAND_FRAMES
    bcc @land
    jsr update_split_scroll
    lda #$01
    sta cine_bar
    sta cine_mode       ; hand sprites back to the normal renderer
    jmp cine_handoff

intro_pace: .byte 16, 12, 10, 8, 7, 6, 6, 5 ; indexed by steps left

; Mech keeps its world heading, so it turns with the planet
intro_pose:
    ldy cam_yaw
    lda mech_dir
    clc
    adc yaw_to_dir32,y
    and #31
    tay
    lda dir32_flip,y
    beq @nf
    lda #$40
@nf:
    sta cine_flip
    lda dir32_pose,y
    asl a
    asl a
    sta tmp0
    asl a
    adc tmp0            ; pose * 12 (carry is clear: pose <= 4)
    sta cine_pose
    rts

; Per-frame intro simulation + sprites (60 fps, independent of the view rate)
intro_frame:
    lda cine_drop
    beq @draw
    lda cine_h
    ora cine_h+1
    beq @landed
    ; descent speed = altitude/64 + 1/4 px: fast entry, soft touchdown
    lda cine_h+1
    sta tmp1
    lda cine_h
    asl a
    rol tmp1
    lda #$00
    rol a
    sta tmp2
    lda cine_h
    asl a
    asl a
    rol tmp1
    rol tmp2            ; tmp2:tmp1 = altitude >> 6
    lda tmp1
    clc
    adc #$40
    sta tmp1
    bcc @nc
    inc tmp2
@nc:
    lda cine_h
    sec
    sbc tmp1
    sta cine_h
    lda cine_h+1
    sbc tmp2
    sta cine_h+1
    bcs @air
    lda #$00
    sta cine_h
    sta cine_h+1
@air:
    lda cine_fr
    bne @draw
    lda #SFX_DASH       ; booster rumble
    jsr call_audio_play_sfx
    jmp @draw
@landed:
    lda cine_land
    bne @shake
    lda #SFX_EXPLODE
    jsr call_audio_play_sfx
@shake:
    lda cine_land
    cmp #LAND_FRAMES
    bcs @draw
    inc cine_land
    lda cine_rows       ; leave the scroll alone while a view is uploading
    bpl @draw
    ldx cine_land
    lda #CINE_V
    cpx #16
    bcs @sv
    lda frame_lo
    and #$02
    beq @sv0
    lda #$03
@sv0:
    clc
    adc #CINE_V
@sv:
    sta next_ppu_sy
    lda #$01
    sta cine_latch

@draw:
    lda #$00
    sta cine_oam
    jsr clear_oam
    jsr intro_draw_mech
    jsr intro_draw_stars
    lda #$01
    sta cine_oam
    rts

; Sprite at (tmp0, cine_yl:cine_yh), tile tmp2, attr tmp3; drops it if off the top
intro_push:
    lda cine_yh
    bne @no
    lda cine_yl
    cmp #CINE_LINE
    bcs @no
    sta tmp1
    jmp oam_push
@no:
    rts

; cine_yl/yh = feet Y (ground - altitude) + signed offset A
intro_set_y:
    ldx #$00
    cmp #$80
    bcc @p
    dex
@p:
    clc
    adc cine_sy
    sta cine_yl
    txa
    adc #$00
    sta cine_yh
    lda cine_yl
    sec
    sbc cine_h+1
    sta cine_yl
    lda cine_yh
    sbc #$00
    sta cine_yh
    rts

intro_draw_mech:
    lda cine_drop
    bne @go
    rts
@go:
    ; 3 x 2 grid of 8x16 sprites
    lda #$00
    sta tmp4            ; row * 3
    lda #($100 - 31)
@row:
    jsr intro_set_y
    lda #$00
    sta tmp5            ; column
@col:
    lda tmp5
    ldx cine_flip
    beq @nf
    lda #$02
    sec
    sbc tmp5
@nf:
    clc
    adc tmp4
    asl a
    adc cine_pose
    sta tmp2
    lda cine_flip
    sta tmp3
    lda tmp5
    asl a
    asl a
    asl a
    adc cine_sx
    sec
    sbc #12
    sta tmp0
    jsr intro_push
    inc tmp5
    lda tmp5
    cmp #$03
    bne @col
    lda tmp4
    bne @flame
    lda #$03
    sta tmp4
    lda #($100 - 15)
    jmp @row

@flame:
    lda cine_h
    ora cine_h+1
    beq @dust
    ; twin boosters: long flame alternates with short, 30 Hz flicker
    lda #$00
    jsr intro_set_y
    ldx #TILE_FLAME0
    lda frame_lo
    and #$02
    beq @fl
    ldx #TILE_FLAME1
@fl:
    stx tmp2
    lda #$02            ; hot palette
    sta tmp3
    lda cine_sx
    sec
    sbc #9
    sta tmp0
    jsr intro_push
    lda cine_sx
    clc
    adc #1
    sta tmp0
    jsr intro_push
    ; shadow on the ground, flickering in as the mech gets close
    lda cine_h+1
    cmp #80
    bcs @nosh
    lsr a
    lsr a
    lsr a
    lsr a
    beq @sh
    lda frame_lo
    and #$01
    beq @nosh
@sh:
    jsr intro_shadow
@nosh:
    lda cine_h+1
    cmp #22
    bcs @done
    ; exhaust kicks up dust just before touchdown
    lda frame_lo
    and #$0F
    jmp intro_dust
@dust:
    jsr intro_shadow
    lda cine_land
    cmp #18
    bcs @done
    asl a
    jmp intro_dust
@done:
    rts

intro_shadow:
    lda cine_sx
    sec
    sbc #4
    sta tmp0
    lda cine_sy
    sec
    sbc #3
    sta tmp1
    lda #TILE_SHAD_M
    sta tmp2
    lda #$00
    sta tmp3
    jmp oam_push

; Two dust puffs A pixels out from the landing point
intro_dust:
    sta tmp4
    lda cine_sy
    sec
    sbc #6
    sta tmp1
    ldx #TILE_EXPL0
    lda frame_lo
    and #$04
    beq @t
    ldx #TILE_EXPL1
@t:
    stx tmp2
    lda #$02
    sta tmp3
    lda cine_sx
    clc
    adc #4
    adc tmp4
    sta tmp0
    jsr oam_push
    lda cine_sx
    sec
    sbc #12
    sec
    sbc tmp4
    sta tmp0
    jmp oam_push

; Starfield behind the island, drifting with the spin; blinks out on landing
intro_draw_stars:
    lda cine_left
    beq @still
    cmp #9
    lda #$00
    adc #$01            ; 2 px/frame at full spin, 1 while easing out
    sta tmp4
    lda cine_star
    sec
    sbc tmp4
    sta cine_star
@still:
    lda #TILE_STAR
    sta tmp2
    lda #$23            ; behind background
    sta tmp3
    lda #NUM_STARS
    sec
    sbc cine_land
    bcc @done
    beq @done
    sta tmp4
@lp:
    ldx tmp4
    lda star_x-1,x
    clc
    adc cine_star
    sta tmp0
    lda star_y-1,x
    sta tmp1
    jsr oam_push
    dec tmp4
    bne @lp
@done:
    rts

star_x: .byte  12, 200,  96, 150,  40, 232,  70, 180, 118,  24, 214, 140,  56, 248
star_y: .byte  30,  14,  24,  40,  58,  66,  10, 168, 178, 150, 140,   8, 172, 104
