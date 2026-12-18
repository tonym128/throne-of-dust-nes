; =====================================================================
; TITANS: THRONE OF DUST — the Nine Lands (3D overworld, OWCODE)
; Engine from Colossus Zero 3D: 9 rooms in a 3x3 grid, 16 orbit angles.
;   - Varro on foot: D-pad walks (camera-relative), A jumps, B fires
;   - SELECT tap = compass to the nearest champion still holding a land
;   - SELECT + D-pad = orbit / snap / free camera
;   - START = pause map (and save)
;   - Each land's duel ground (vault tile) starts the VS screen while its
;     champion lives; the Ashen Hub's throne gate opens once all eight
;     lands are resolved. Healing springs, one hidden shrine (+20 max HP).
;   - Legion handlers patrol: touching one starts a skirmish duel.
;
; Inspired by Benj Edwards' BX3D engine for the NES (BX Foundry):
;   https://www.bxfoundry.com/bx3d/
; =====================================================================

.segment "OWCODE"

; ---------------------------------------------------------------------
; 32x32 WRAM HEIGHTMAP ($7400) & NIBBLE COLLISION ($7800) LOOKUPS
; Inputs: tmp0 = wx (0..255), tmp1 = wy (0..255)
; ---------------------------------------------------------------------
ow3d_get_ground_z:
    lda tmp1
    and #$38
    asl a
    asl a
    sta ptr0
    lda tmp0
    lsr a
    lsr a
    lsr a
    ora ptr0
    sta ptr0
    lda tmp1
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    ora #>ROOM_WRAM_HMAP
    sta ptr0+1
    ldy #$00
    lda (ptr0),y
    rts

; Collision code (0=open, 1=solid, 2=fissure, 3=repair, 4=vault, 5=shrine, 6=chasm)
ow3d_get_col:
    ; gy = wy >> 3 (0..31), gx = wx >> 3 (0..31)
    ; byte offset = gy * 16 + (gx >> 1) in $7800..$79FF
    lda tmp1
    and #$78            ; (gy & 15) << 3 -> asl -> (gy & 15) << 4!
    asl a
    sta ptr0
    lda tmp0
    lsr a
    lsr a
    lsr a
    pha                 ; save gx (0..31)
    lsr a               ; gx >> 1 (0..15)
    ora ptr0
    sta ptr0
    lda tmp1
    rol a               ; bit 7 of wy -> C (gy >= 16!)
    lda #>ROOM_WRAM_COL ; $78
    adc #$00            ; $78 or $79
    sta ptr0+1
    ldy #$00
    lda (ptr0),y
    sta tmp4
    pla
    and #$01
    beq @lo_n
    lda tmp4
    lsr a
    lsr a
    lsr a
    lsr a
    rts
@lo_n:
    lda tmp4
    and #$0F
    rts

; Check if entity can stand at (tmp0=wx, tmp1=wy, tmp2=wz, tmp3=is_pilot)
; Returns A=0 OK, A=1 BLOCKED
ow3d_can_stand:
    ; Allow walking to screen edge (8..247) so cardinal passes trigger transitions!
    lda tmp0
    cmp #6
    bcc @blk
    cmp #250
    bcs @blk
    lda tmp1
    cmp #16
    bcc @blk
    cmp #242
    bcs @blk
    jsr ow3d_get_col
    beq @chk_step
    cmp #$03            ; Repair pad
    beq @chk_step
    cmp #$04            ; Boss Vault threshold
    beq @chk_step
    cmp #$05            ; Pilot Shrine
    beq @chk_step
    cmp #$06            ; Cryo Ridge ice bridge: open on foot
    beq @chk_step

    cmp #$02            ; Pilot-only fissure
    bne @blk
    lda tmp3
    bne @chk_step
    lda tmp2
    cmp #14             ; Mech can jump over fissure!
    bcs @ok
@blk:
    lda #$01
    rts
@chk_step:
    jsr ow3d_get_ground_z
    sta tmp4
    lda tmp2
    clc
    adc #$06
    cmp tmp4
    bcc @blk
@ok:
    lda #$00
    rts

; ---------------------------------------------------------------------
; SAFE PLACEMENT: move (tmp0, tmp1) to the nearest spot where a character can
; stand AND step off in all four directions. Anything that positions a character
; (vault exit, room entry, eject, respawn, enemy posts) goes through here, so
; nobody can appear inside a column. Leaves the point alone if it is fine.
; ---------------------------------------------------------------------
safe_spot:
    lda tmp0
    sta safe_x
    lda tmp1
    sta safe_y
    ldx #$00
@try:
    lda safe_x
    clc
    adc safe_dx,x
    sta tmp0
    cmp #20             ; stay off the room-transition triggers
    bcc @nx
    cmp #234
    bcs @nx
    lda safe_y
    clc
    adc safe_dy,x
    sta tmp1
    cmp #28
    bcc @nx
    cmp #227
    bcs @nx
    jsr safe_open
    bne @nx
    lda tmp0            ; left, right, up, down
    sec
    sbc #$08
    sta tmp0
    jsr safe_open
    bne @nx
    lda tmp0
    clc
    adc #$10
    sta tmp0
    jsr safe_open
    bne @nx
    lda tmp0
    sec
    sbc #$08
    sta tmp0
    lda tmp1
    sec
    sbc #$08
    sta tmp1
    jsr safe_open
    bne @nx
    lda tmp1
    clc
    adc #$10
    sta tmp1
    jsr safe_open
    bne @nx
    lda tmp1
    sec
    sbc #$08
    sta tmp1
    rts
@nx:
    inx
    cpx #SAFE_N
    bne @try
    lda safe_x          ; nothing within 40 units (no room is that tight)
    sta tmp0
    lda safe_y
    sta tmp1
    rts

safe_open:              ; Z = plain floor or repair pad at (tmp0, tmp1)
    jsr ow3d_get_col
    beq @r
    cmp #$03
@r:
    rts

; Offsets by distance, nearest first, south before north on ties
SAFE_N = 89
safe_dx:
    .byte $00,$00,$F8,$08,$00,$F8,$08,$F8,$08,$00,$F0,$10,$00,$F8,$08,$F0
    .byte $10,$F0,$10,$F8,$08,$F0,$10,$F0,$10,$00,$E8,$18,$00,$F8,$08,$E8
    .byte $18,$E8,$18,$F8,$08,$F0,$10,$E8,$18,$E8,$18,$F0,$10,$00,$E0,$20
    .byte $00,$F8,$08,$E0,$20,$E0,$20,$F8,$08,$E8,$18,$E8,$18,$F0,$10,$E0
    .byte $20,$E0,$20,$F0,$10,$00,$E8,$18,$E0,$20,$D8,$28,$E0,$20,$E8,$18
    .byte $00,$F8,$08,$D8,$28,$D8,$28,$F8,$08
safe_dy:
    .byte $00,$08,$00,$00,$F8,$08,$08,$F8,$F8,$10,$00,$00,$F0,$10,$10,$08
    .byte $08,$F8,$F8,$F0,$F0,$10,$10,$F0,$F0,$18,$00,$00,$E8,$18,$18,$08
    .byte $08,$F8,$F8,$E8,$E8,$18,$18,$10,$10,$F0,$F0,$E8,$E8,$20,$00,$00
    .byte $E0,$20,$20,$08,$08,$F8,$F8,$E0,$E0,$18,$18,$E8,$E8,$20,$20,$10
    .byte $10,$F0,$F0,$E0,$E0,$28,$20,$20,$18,$18,$00,$00,$E8,$E8,$E0,$E0
    .byte $D8,$28,$28,$08,$08,$F8,$F8,$D8,$D8

; Controlled character -> safe spot in the room just loaded
place_player_safely:
    lda ow_mode
    bne @p
    lda mech_x
    sta tmp0
    lda mech_y
    sta tmp1
    jsr safe_spot
    lda tmp0
    sta mech_x
    lda tmp1
    sta mech_y
    rts
@p:
    lda pilot_x
    sta tmp0
    lda pilot_y
    sta tmp1
    jsr safe_spot
    lda tmp0
    sta pilot_x
    lda tmp1
    sta pilot_y
    rts

; ---------------------------------------------------------------------
; OVERWORLD INIT (Fresh Quest vs Returning from Boss Fight!)
; ---------------------------------------------------------------------
ow_init:
    lda #$00
    sta ow3d_active
    sta MMC5_IRQ_STAT
    sta cam_free
    sta cam_rot_cd
    sta select_used
    sta ow_msg_t
    lda #$01
    sta ow_mode         ; always on foot
    lda #$FF
    sta mech_room       ; no mech in the Nine Lands
    sta skirm_foe

    lda ow_inited
    bne @returning
    lda #$01
    sta ow_inited
    lda #HUB_ROOM       ; Varro wakes in the Ashen Hub
    sta ow_room
    lda #$02
    sta cam_yaw
    lda #128
    sta pilot_x
    lda #150
    sta pilot_y
    lda #$00
    sta pilot_x_sub
    sta pilot_y_sub
    sta pilot_vz
    lda #11
    sta pilot_z
    lda #$01
    sta pilot_ground
    lda #16             ; facing north
    sta pilot_dir
    lda cam_yaw
    sta cine_yaw_end
    jsr foes_reset
    lda #CINE_CW
    jsr cine_arm_in
    jmp @load_now

@returning:
    ; back from a duel, a screen or a saved game: step off the vault
    lda #$00
    sta pilot_vz
    lda #$01
    sta pilot_ground
    sta on_vault
    lda #90
    sta invuln_tmr
    lda #CALM_BOSS      ; room to breathe after a fight
    sta ow_calm
    lda #NEAR_BOSS
    sta ow_near
    lda #CINE_CW
    jsr cine_arm_in

@load_now:
    lda #SONG_MARCH
    jsr call_audio_play_song
    jmp ow_load_room

; ---------------------------------------------------------------------
; DECOMPRESS ACTIVE 3D VIEW (ow_room * 24 + cam_yaw -> 0..215!) INTO WRAM!
; ---------------------------------------------------------------------
ow3d_decompress_active_view:
    lda #BANK_OW_ASSETS
    jsr bank_select_A000

    ldx ow_room
    lda room_yaw_off,x
    clc
    adc cam_yaw
    tax
    lda view_lz_bank,x
    sta tmp0
    lda view_lz_lo,x
    sta ptr0
    lda view_lz_hi,x
    sta ptr0+1

    lda tmp0
    jsr bank_select_A000
    lda #<VIEW_WRAM_NT
    sta ptr1
    lda #>VIEW_WRAM_NT
    sta ptr1+1
    jsr lzss_to_wram

    ; Restore BANK_OW_ASSETS ($A000)!
    lda #BANK_OW_ASSETS
    jmp bank_select_A000

; ---------------------------------------------------------------------
; LOAD CURRENT 3D BIOME ROOM (`ow_room` = 0..8)
; ---------------------------------------------------------------------
ow_load_room:
    jsr ppu_off

    ; 1. Load room's 32x32 heightmap & collision (1,536 B) into WRAM $7400-$79FF
    lda #BANK_OW_ASSETS
    jsr bank_select_A000
    ldx ow_room
    lda room_chr_chunk,x
    sta cur_chr_chunk
    lda room_phys_bank,x
    sta tmp0
    lda room_phys_lo,x
    sta ptr0
    lda room_phys_hi,x
    sta ptr0+1
    lda tmp0
    jsr bank_select_A000

    lda #<ROOM_WRAM_HMAP
    sta ptr1
    lda #>ROOM_WRAM_HMAP
    sta ptr1+1
    ldx #$06            ; 6 * 256 = 1,536 bytes!
    ldy #$00
@cp_ph:
    lda (ptr0),y
    sta (ptr1),y
    iny
    bne @cp_ph
    inc ptr0+1
    inc ptr1+1
    dex
    bne @cp_ph

    ; 2. Decompress active 3D view (ow_room, cam_yaw) into WRAM $6200-$73CF!
    jsr ow3d_decompress_active_view

    ; 3. Load Biome BG Palette (with Healed Rust Canyon & Healed Vault emerald upgrades!)
    lda #BANK_OW_ASSETS
    jsr bank_select_A000
    ldx ow_room
    lda room_pal_lo,x
    sta ptr0
    lda room_pal_hi,x
    sta ptr0+1
    ldy #$00
@bp_lp:
    lda (ptr0),y
    sta pal_buf,y
    iny
    cpy #16
    bne @bp_lp
    jsr vault_pal

@sp_init:
    ; Keep HUD palette 0 crisp white text? Wait: BG0 is also used by HUD NT1!
    ; Ensure pal_buf[3] is ALWAYS bright white ($30) so HUD text is razor-crisp in every biome!
    lda #$30
    sta pal_buf+3
    ldy #$00
@sp_lp:
    lda ow3d_spr_pals,y
    sta pal_buf+16,y
    iny
    cpy #16
    bne @sp_lp
    ; Apply biome-themed enemy SPR2 palette (pal_buf+24..27)!
    lda ow_room
    asl a
    asl a
    tax
    lda room_en_pal+0,x
    sta pal_buf+24
    lda room_en_pal+1,x
    sta pal_buf+25
    lda room_en_pal+2,x
    sta pal_buf+26
    lda room_en_pal+3,x
    sta pal_buf+27
    lda #$01
    sta pal_dirty
    jsr cine_load_pal

    ; 4. Map Quarter 3 HUD Font ($5128-$512B) & Initial 3D Sprite CHR Banks!
    lda #$03
    sta MMC5_CHR_HI
    lda #CHR_3D_HUD_LO
    sta MMC5_CHR_BG0
    sta MMC5_CHR_BG2
    lda #CHR_3D_HUD_HI
    sta MMC5_CHR_BG1
    sta MMC5_CHR_BG3
    lda #(CHR_MECH_BASE + 4)
    sta spr_bank_mech
    sta MMC5_CHR_SP0
    lda #(CHR_PILOT_BASE + 4)
    sta spr_bank_pilot
    sta MMC5_CHR_SP1
    lda #(CHR_FOE_0 + 4)
    sta spr_bank_h0
    sta spr_bank_h1
    sta spr_bank_h2
    sta MMC5_CHR_SP2
    sta MMC5_CHR_SP3
    sta MMC5_CHR_SP4
    lda #CHR_3D_FX
    sta MMC5_CHR_SP7
    lda cur_chr_chunk
    sta MMC5_CHR_HI

    ; 5. Place player clear of scenery, snap Z to terrain & bring in the room's foes
    jsr place_player_safely
    lda mech_x
    sta tmp0
    lda mech_y
    sta tmp1
    jsr ow3d_get_ground_z
    sta mech_z
    lda pilot_x
    sta tmp0
    lda pilot_y
    sta tmp1
    jsr ow3d_get_ground_z
    sta pilot_z

    lda #$00
    sta shoot_cd
    sta compass_tmr
    sta fx_tmr+0
    sta fx_tmr+1
    sta near_chest
    sta stream_rows_n
    sta stream_col_en
    sta ex_flushed
    lda #$FF
    sta refresh_row
    ldx #(MAX_DROPS - 1)
    lda #$00
@cd:
    sta drop_act,x
    dex
    bpl @cd
    ldx #(MAX_BULLETS - 1)
    lda #$00
@cb:
    sta bul_act,x
    dex
    bpl @cb

    jsr foes_enter_room

    ; 6. Center Camera & Upload Full Initial 3D View + HUD while blanked!
    jsr cine_load_cam
    lda next_ppu_sx
    sta ppu_sx
    lda next_ppu_sy
    sta ppu_sy
    lda next_split_v
    sta split_v_lo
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

    jsr ow3d_clear_and_upload_full
    lda #$01
    sta hud_dirty
    jsr update_hud_strings
    jsr ow3d_upload_hud_blanked
    jsr clear_oam
    jsr call_ow3d_render_sprites
    jsr cine_load_begin

    ; Enable 3D Overworld Dual-IRQ NMI mode!
    lda #$01
    sta ow3d_active
    lda #$A0
    sta PPUCTRL
    jsr wait_frame
    jmp cine_play_in    ; returns at once unless a spin-in is armed

ow_bit_tbl:
    .byte $01, $02, $04, $08, $10, $20, $40, $80

ow3d_spr_pals:
    .byte $0F,$01,$21,$30   ; SPR0: MK-IV Aegis Strider
    .byte $0F,$01,$16,$37   ; SPR1: Pilot Kael
    .byte $0F,$06,$16,$27   ; SPR2: Roaming Beasts & Explosions
    .byte $0F,$0C,$27,$30   ; SPR3: Plasma Shots, Golden Compass & Reticle

; ---------------------------------------------------------------------
; FULL-SCREEN BLANKED 3D VIEW & HUD UPLOAD (ON ROOM ENTRY)
; ---------------------------------------------------------------------
ow3d_clear_and_upload_full:
    lda #$44
    sta MMC5_NT_MAP
    ; Clear NT0 ($2000) to tile 0 (jet black border!) & NT1 ($2400) for crisp HUD
    lda PPUSTATUS
    lda #$20
    sta PPUADDR
    lda #$00
    sta PPUADDR
    ldy #$04
    ldx #$00
@c0:
    sta PPUDATA
    inx
    bne @c0
    dey
    bne @c0
    jsr clear_nametable_1
    ; Clear ExRAM ($5C00-$5FFF) to 0 so out-of-bounds rows stay pure black
    lda #$02
    sta MMC5_EX_MODE
    ldx #$00
    lda #$00
@ce:
    sta $5C00,x
    sta $5D00,x
    sta $5E00,x
    sta $5F00,x
    inx
    bne @ce
    ; Write 28 rows of active 3D view into NT0 ($2000) & ExRAM ($5C00)
    lda #$00
    sta loop_i
@lp:
    lda cam_v
    lsr a
    lsr a
    lsr a
    clc
    adc loop_i
    cmp #VIEW_HT
    bcs @skip_oob
    sta tmp0
    lda #$00
    jsr stage_one_row
    lda PPUSTATUS
    lda row_nt_hi+0
    sta PPUADDR
    lda row_nt_lo+0
    sta PPUADDR
    ldx #$00
@wn:
    lda row_nt_buf,x
    sta PPUDATA
    inx
    cpx #32
    bne @wn
    lda row_ex_lo+0
    sta ptr2
    lda row_ex_hi+0
    sta ptr2+1
    ldy #$00
@we:
    lda row_ex_buf,y
    sta (ptr2),y
    iny
    cpy #32
    bne @we
@skip_oob:
    inc loop_i
    lda loop_i
    cmp #28
    bne @lp
    rts

ow3d_upload_hud_blanked:
    lda #$44
    sta MMC5_NT_MAP
    lda PPUSTATUS
    lda #$24
    sta PPUADDR
    lda #$00
    sta PPUADDR
    ldx #$00
@h1:
    lda hud_line1,x
    sta PPUDATA
    inx
    cpx #32
    bne @h1
    ldx #$00
@h2:
    lda hud_line2,x
    sta PPUDATA
    inx
    cpx #32
    bne @h2
    lda #$03            ; Crisp divider bar on Row 2 (SL 18..20; SL 21..22 black!)
    ldx #32
@h3:
    sta PPUDATA
    dex
    bne @h3
    lda #$00
    sta hud_dirty
    rts

; ---------------------------------------------------------------------
; CAMERA CENTERING, SMOOTH FOLLOW & SPLIT SCROLL PRECOMPUTATION
; ---------------------------------------------------------------------
snap_cam_to_player:
    lda ow_mode
    bne @up
    lda mech_x
    sta tmp0
    lda mech_y
    sta tmp1
    lda mech_z
    sta tmp2
    jmp @dp
@up:
    lda pilot_x
    sta tmp0
    lda pilot_y
    sta tmp1
    lda pilot_z
    sta tmp2
@dp:
    jsr call_ow3d_project_point
    ; cam_u = clamp(proj_u - 128, 0, VIEW_MAX_SX)
    lda proj_u_lo
    sec
    sbc #128
    sta tmp0
    lda proj_u_hi
    sbc #$00
    bmi @u0
    bne @umax
    lda tmp0
    cmp #VIEW_MAX_SX
    bcc @uok
@umax:
    lda #VIEW_MAX_SX
    jmp @uok
@u0:
    lda #$00
@uok:
    sta cam_u

    ; cam_v = clamp(proj_v - 104, 0, VIEW_MAX_SY)
    lda proj_v_lo
    sec
    sbc #104
    sta tmp0
    lda proj_v_hi
    sbc #$00
    bmi @v0
    bne @vmax
    lda tmp0
    cmp #VIEW_MAX_SY
    bcc @vok
@vmax:
    lda #VIEW_MAX_SY
    jmp @vok
@v0:
    lda #$00
@vok:
    sta cam_v
    jmp update_split_scroll

follow_cam_smooth:
    lda cam_u
    pha
    lda cam_v
    pha
    jsr snap_cam_to_player
    lda cam_u
    sta tmp4
    lda cam_v
    sta tmp5
    pla
    sta cam_v
    pla
    sta cam_u

    lda tmp4
    cmp cam_u
    beq @chk_v
    bcs @u_inc
    lda cam_u
    sec
    sbc tmp4
    cmp #$04
    bcc @chk_v
    cmp #28
    bcs @us2
    dec cam_u
    jmp @chk_v
@us2:
    lda cam_u
    sec
    sbc #$02
    sta cam_u
    jmp @chk_v
@u_inc:
    sec
    sbc cam_u
    cmp #$04
    bcc @chk_v
    cmp #28
    bcs @ua2
    inc cam_u
    jmp @chk_v
@ua2:
    lda cam_u
    clc
    adc #$02
    sta cam_u

@chk_v:
    lda tmp5
    cmp cam_v
    beq @done_f
    bcs @v_inc
    lda cam_v
    sec
    sbc tmp5
    cmp #$04
    bcc @done_f
    cmp #28
    bcs @vs2
    dec cam_v
    jmp @done_f
@vs2:
    lda cam_v
    sec
    sbc #$02
    sta cam_v
    jmp @done_f
@v_inc:
    sec
    sbc cam_v
    cmp #$04
    bcc @done_f
    cmp #28
    bcs @va2
    inc cam_v
    jmp @done_f
@va2:
    lda cam_v
    clc
    adc #$02
    sta cam_v
@done_f:
    jmp update_split_scroll

update_split_scroll:
    lda cam_u
    sta next_ppu_sx
    lda cam_v
    sta next_ppu_sy
    and #$F8
    asl a
    asl a
    sta tmp0
    lda next_ppu_sx
    lsr a
    lsr a
    lsr a
    ora tmp0
    sta next_split_v
    rts

; Decompress new yaw angle into WRAM & start clean 9-frame atomic sweep!
start_view_refresh:
    jsr ow3d_decompress_active_view
    jsr update_split_scroll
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
    sta refresh_row
    lda #$01
    sta hud_dirty
    rts

; ---------------------------------------------------------------------
; 3D OVERWORLD FRAME TICK (CALLED EVERY FRAME WHEN STATE_OVERWORLD!)
; ---------------------------------------------------------------------
ow_tick:
    lda #BANK_OW_ASSETS
    jsr bank_select_A000

    lda shoot_cd
    beq @n0
    dec shoot_cd
@n0:
    lda invuln_tmr
    beq @n1
    dec invuln_tmr
@n1:
    lda compass_tmr
    beq @n2
    dec compass_tmr
@n2:
    lda cam_rot_cd
    beq @n3
    dec cam_rot_cd
@n3:
    lda ow_msg_t
    beq @n4
    dec ow_msg_t
    bne @n4
    lda #$01
    sta hud_dirty
@n4:

    ; --- 1. START = pause map ---
    lda pad1_new
    and #BTN_START
    beq @chk_sel
    lda #SFX_SELECT
    jsr call_audio_play_sfx
    lda #CINE_CW
    jsr cine_spin_out
    lda #ST_MAP
    jmp ow_to_state

@chk_sel:
    ; --- 2. SELECT = HOLD+D-PAD/A/B FOR 3D CAMERA | QUICK TAP TO EJECT/BOARD MECH! ---
    lda pad1
    and #BTN_SELECT
    jne @sel_held

    ; SELECT released without touching the camera -> compass
    lda pad1_prev
    and #BTN_SELECT
    jeq @do_move
    lda select_used
    bne @clr_su
    lda #72
    sta compass_tmr
    lda #SFX_COMPASS
    jsr call_audio_play_sfx
@clr_su:
    lda #$00
    sta select_used
    jmp @do_move

@sel_held:
    ; SELECT + UP (or SELECT + A) = Toggle Free-Cam Pan!
    lda pad1_new
    and #(BTN_UP | BTN_A)
    beq @chk_snap
    lda #$01
    sta select_used
    lda cam_free
    eor #$01
    sta cam_free
    lda #$01
    sta hud_dirty
    lda #SFX_SELECT
    jsr call_audio_play_sfx
    jmp @after_move

@chk_snap:
    ; SELECT + DOWN (or SELECT + B) = Snap Camera Directly Behind Player (24-angle)!
    lda pad1_new
    and #(BTN_DOWN | BTN_B)
    beq @chk_orbit
    lda #$01
    sta select_used
    lda #$00
    sta cam_free
    lda ow_mode
    bne @sn_p
    ldx mech_dir
    jmp @sn_lu
@sn_p:
    ldx pilot_dir
@sn_lu:
    lda dir32_to_snap_yaw,x
    cmp cam_yaw
    beq @sn_sfx
    sta cam_yaw
    jsr start_view_refresh
@sn_sfx:
    lda #SFX_MOVE
    jsr call_audio_play_sfx
    jmp @after_move

@chk_orbit:
    ; SELECT + LEFT / RIGHT = Smooth 360° 3D Orbit (24 x 15° angles!)
    lda refresh_row
    cmp #$FF
    jne @after_move
    lda cam_rot_cd
    jne @after_move
    lda pad1
    and #BTN_LEFT
    beq @chk_or
    lda #$01
    sta select_used
    lda cam_yaw
    sec
    sbc #$01
    and #(NUM_YAW - 1)
    sta cam_yaw
    lda #$01
    sta cam_rot_cd
    jsr start_view_refresh
    lda #SFX_BLIP
    jsr call_audio_play_sfx
    jmp @after_move
@chk_or:
    lda pad1
    and #BTN_RIGHT
    jeq @after_move
    lda #$01
    sta select_used
    lda cam_yaw
    clc
    adc #$01
    and #(NUM_YAW - 1)
    sta cam_yaw
    lda #$01
    sta cam_rot_cd
    jsr start_view_refresh
    lda #SFX_BLIP
    jsr call_audio_play_sfx
    jmp @after_move

    ; --- 3. MOVEMENT: FREE-CAM PAN OR 3D MECH / PILOT ---
@do_move:
    lda cam_free
    beq @mv_pl
    jsr update_freecam_pan
    jmp @after_move

@mv_pl:
    lda ow_mode
    bne @mv_pil
    jsr update_mech_3d
    jmp @chk_edges
@mv_pil:
    jsr update_pilot_3d
    ; stepped onto a living champion's duel ground?
    lda game_state
    cmp #ST_VS
    bne @chk_edges
    lda #CINE_CW
    jsr cine_spin_out
    lda #ST_VS
    jmp ow_to_state

@chk_edges:
    ; Check 3x3 Overworld Room-to-Room Cardinal Transitions!
    jsr ow_check_screen_transition
    beq @after_move
    jmp ow_load_room

@after_move:
    jsr update_bullets_3d
    jsr update_drops_3d
    jsr foes_update
    lda player_dead
    beq @alive
    jmp ow_player_down
@alive:
    lda skirm_foe
    bmi @no_sk
    ; a Legion handler caught Varro: skirmish in this land
    lda #SKIRMISH
    sta champ
    lda #SFX_ALARM
    jsr call_audio_play_sfx
    lda #CINE_CCW
    jsr cine_spin_out
    lda #ST_FIGHT
    jmp ow_to_state
@no_sk:
    jsr update_fx_3d

    lda cam_free
    bne @do_str
    lda refresh_row
    cmp #$FF
    bne @do_str
    jsr follow_cam_smooth
@do_str:
    jsr schedule_tile_streaming
    jsr animate_biome_palette
    jsr update_hud_strings
    jmp call_ow3d_render_sprites

; A life is lost: spin out and wake healed at the Ashen Hub.
; Anything already resolved stays resolved.
ow_player_down:
    lda #SFX_EXPLODE
    jsr call_audio_play_sfx
    lda #CINE_CCW
    jsr cine_spin_out
    dec lives
    bne @again
    jmp game_over
@again:
    lda #HUB_ROOM
    sta ow_room
    lda #128
    sta pilot_x
    lda #150
    sta pilot_y
    lda #$00
    sta cam_free
    sta pilot_vz
    sta invuln_tmr
    sta arr_tmr
    sta player_dead
    lda #$01
    sta pilot_ground
    lda v_maxhp
    sta v_hp
    lda #MAX_DRAUGHTS
    sta v_draughts
    lda #CALM_BOSS
    sta ow_calm
    lda #NEAR_BOSS
    sta ow_near
    lda #CINE_CCW
    jsr cine_arm_in
    jmp ow_load_room

; ---------------------------------------------------------------------
; 3x3 INTERCONNECTED OVERWORLD ROOM TRANSITIONS (ALL 9 BIOMES!)
; Returns A=1 if room changed, A=0 otherwise
; ---------------------------------------------------------------------
ow_check_screen_transition:
    lda ow_mode
    bne @p_xy
    lda mech_x
    sta tmp0
    lda mech_y
    sta tmp1
    jmp @chk_n
@p_xy:
    lda pilot_x
    sta tmp0
    lda pilot_y
    sta tmp1

@chk_n:
    lda tmp1
    cmp #24
    bcs @chk_s
    lda ow_room
    cmp #$03
    jcc @no_chg
    lda #CINE_CCW
    jsr cine_leave_room
    sec
    sbc #$03
    sta ow_room
    lda #2
    sta arr_edge
    lda #222
    jsr @set_py
    jmp @changed

@chk_s:
    lda tmp1
    cmp #230
    bcc @chk_w
    lda ow_room
    cmp #$06
    bcs @no_chg
    lda #CINE_CW
    jsr cine_leave_room
    clc
    adc #$03
    sta ow_room
    lda #0
    sta arr_edge
    lda #34
    jsr @set_py
    jmp @changed

@chk_w:
    lda tmp0
    cmp #16
    bcs @chk_e
    ldx ow_room
    lda rm_col_idx,x
    beq @no_chg
    lda #CINE_CCW
    jsr cine_leave_room
    dec ow_room
    lda #1
    sta arr_edge
    lda #232
    jsr @set_px
    jmp @changed

@chk_e:
    lda tmp0
    cmp #240
    bcc @no_chg
    ldx ow_room
    lda rm_col_idx,x
    cmp #$02
    bcs @no_chg
    lda #CINE_CW
    jsr cine_leave_room
    inc ow_room
    lda #3
    sta arr_edge
    lda #24
    jsr @set_px

@changed:
    lda ow_mode
    bne @ch_p
    lda ow_room
    sta mech_room
@ch_p:
    lda arr_edge        ; edge we are entering by
    jsr foes_follow
    lda #SFX_MOVE
    jsr call_audio_play_sfx
    lda #$01
    rts
@no_chg:
    lda #$00
    rts

@set_px:
    ldy ow_mode
    bne @sp_x
    sta mech_x
    rts
@sp_x:
    sta pilot_x
    rts
@set_py:
    ldy ow_mode
    bne @sp_y
    sta mech_y
    rts
@sp_y:
    sta pilot_y
    rts

; Spin out of this room and keep turning the same way (A) into the next one
cine_leave_room:
    jsr cine_spin_out
    lda cine_dir
    jsr cine_arm_in
    lda ow_room
    rts

rm_col_idx: .byte 0, 1, 2, 0, 1, 2, 0, 1, 2

; ---------------------------------------------------------------------
; FREE-CAM PAN, MECH <-> PILOT EJECT/BOARD & CAMERA-RELATIVE D-PAD
; ---------------------------------------------------------------------
update_freecam_pan:
    lda pad1
    and #BTN_LEFT
    beq @fc_r
    lda cam_u
    cmp #$02
    bcc @fc_u0
    sec
    sbc #$02
    sta cam_u
    jmp @fc_v
@fc_u0:
    lda #$00
    sta cam_u
    jmp @fc_v
@fc_r:
    lda pad1
    and #BTN_RIGHT
    beq @fc_v
    lda cam_u
    clc
    adc #$02
    cmp #VIEW_MAX_SX
    bcc @fc_ru
    lda #VIEW_MAX_SX
@fc_ru:
    sta cam_u
@fc_v:
    lda pad1
    and #BTN_UP
    beq @fc_d
    lda cam_v
    cmp #$02
    bcc @fc_v0
    sec
    sbc #$02
    sta cam_v
    jmp @fc_dne
@fc_v0:
    lda #$00
    sta cam_v
    jmp @fc_dne
@fc_d:
    lda pad1
    and #BTN_DOWN
    beq @fc_dne
    lda cam_v
    clc
    adc #$02
    cmp #VIEW_MAX_SY
    bcc @fc_dv
    lda #VIEW_MAX_SY
@fc_dv:
    sta cam_v
@fc_dne:
    jmp update_split_scroll

get_dpad_world_dir:
    lda pad1
    and #$0F
    tax
    lda dpad_rel_dir,x
    bmi @none
    ldy cam_yaw
    sec
    sbc yaw_to_dir32,y
    and #31
    sec
    rts
@none:
    clc
    rts

dpad_rel_dir:
    .byte $FF,  8, 24, $FF
    .byte   0,  4, 28, $FF
    .byte  16, 12, 20, $FF
    .byte $FF, $FF, $FF, $FF

; ---------------------------------------------------------------------
; UPDATE AEGIS MECH (3D MOVE, JUMP, REPAIR PAD, TWIN AUTOCANNONS)
; ---------------------------------------------------------------------
update_mech_3d:
    lda pad1_new
    and #BTN_A
    beq @no_j
    lda mech_ground
    beq @no_j
    lda #$04
    sta mech_vz
    lda #$00
    sta mech_ground
    lda #SFX_DASH
    jsr call_audio_play_sfx
@no_j:

    jsr get_dpad_world_dir
    jcc @m_phys_z
    sta mech_dir
    inc walk_anim
    tax
    lda sin32_tbl,x
    asl a
    sta tmp5
    lda sin32_tbl,x
    bpl @sxp
    lda mech_x_sub
    clc
    adc tmp5
    sta tmp6
    lda mech_x
    adc #$FF
    jmp @tmx
@sxp:
    lda mech_x_sub
    clc
    adc tmp5
    sta tmp6
    lda mech_x
    adc #$00
@tmx:
    sta tmp0
    lda mech_y
    sta tmp1
    lda mech_z
    sta tmp2
    lda #$00
    sta tmp3
    jsr ow3d_can_stand
    bne @dmy
    lda tmp0
    sta mech_x
    lda tmp6
    sta mech_x_sub

@dmy:
    ldx mech_dir
    lda cos32_tbl,x
    asl a
    sta tmp5
    lda cos32_tbl,x
    bpl @syp
    lda mech_y_sub
    clc
    adc tmp5
    sta tmp6
    lda mech_y
    adc #$FF
    jmp @tmy
@syp:
    lda mech_y_sub
    clc
    adc tmp5
    sta tmp6
    lda mech_y
    adc #$00
@tmy:
    sta tmp1
    lda mech_x
    sta tmp0
    lda mech_z
    sta tmp2
    lda #$00
    sta tmp3
    jsr ow3d_can_stand
    bne @m_phys_z
    lda tmp1
    sta mech_y
    lda tmp6
    sta mech_y_sub

@m_phys_z:
    lda mech_x
    sta tmp0
    lda mech_y
    sta tmp1
    jsr ow3d_get_ground_z
    sta tmp4
    lda mech_ground
    beq @m_air
    lda tmp4
    clc
    adc #$02
    cmp mech_z
    bcc @m_fall
    lda tmp4
    sta mech_z
    jmp @m_tiles
@m_fall:
    lda #$00
    sta mech_ground
    sta mech_vz
@m_air:
    lda frame_lo
    and #$01
    bne @m_tiles
    lda mech_z
    clc
    adc mech_vz
    bpl @mzo
    lda #$00
@mzo:
    cmp #56
    bcc @mzc
    lda #56
@mzc:
    sta mech_z
    lda mech_vz
    cmp #$FC
    beq @mcl
    dec mech_vz
@mcl:
    lda mech_vz
    bpl @m_tiles
    lda mech_z
    cmp tmp4
    beq @mland
    bcs @m_tiles
@mland:
    lda tmp4
    sta mech_z
    lda #$00
    sta mech_vz
    lda #$01
    sta mech_ground

@m_tiles:
    lda mech_x
    sta tmp0
    lda mech_y
    sta tmp1
    jsr ow3d_get_col
    cmp #$03
    bne @m_fire
    lda mech_hp
    cmp max_mech_hp
    bcs @m_fire
    lda max_mech_hp
    sta mech_hp

@m_fire:
    lda pad1
    and #BTN_B
    beq @m_done
    lda shoot_cd
    bne @m_done
    lda #12
    sta shoot_cd
    lda mech_x
    sta tmp0
    lda mech_y
    sta tmp1
    lda mech_z
    clc
    adc #10
    sta tmp2
    lda mech_dir
    sta tmp3
    lda #$02
    sta tmp4
    jsr spawn_bullet_3d
    lda #SFX_SHOT
    jsr call_audio_play_sfx
@m_done:
    rts

; ---------------------------------------------------------------------
; UPDATE PILOT KAEL ON FOOT (VAULT ENTRY, SHRINE UPGRADE, FISSURES!)
; ---------------------------------------------------------------------
update_pilot_3d:
    jsr check_near_chest
    lda pad1_new
    and #BTN_A
    beq @pnj
    lda near_chest
    beq @try_jump
    jsr open_room_chest
    jmp @pnj
@try_jump:
    lda pilot_ground
    beq @pnj
    lda #$03
    sta pilot_vz
    lda #$00
    sta pilot_ground
    lda #SFX_BLIP
    jsr call_audio_play_sfx
@pnj:

    jsr get_dpad_world_dir
    jcc @p_phys_z
    sta pilot_dir
    inc walk_anim
    tax
    lda sin32_tbl,x
    asl a
    sta tmp5
    lda sin32_tbl,x
    bpl @pxp
    lda pilot_x_sub
    clc
    adc tmp5
    sta tmp6
    lda pilot_x
    adc #$FF
    jmp @tpx
@pxp:
    lda pilot_x_sub
    clc
    adc tmp5
    sta tmp6
    lda pilot_x
    adc #$00
@tpx:
    sta tmp0
    lda pilot_y
    sta tmp1
    lda pilot_z
    sta tmp2
    lda #$01
    sta tmp3
    jsr ow3d_can_stand
    bne @dpy
    lda tmp0
    sta pilot_x
    lda tmp6
    sta pilot_x_sub

@dpy:
    ldx pilot_dir
    lda cos32_tbl,x
    asl a
    sta tmp5
    lda cos32_tbl,x
    bpl @pyp
    lda pilot_y_sub
    clc
    adc tmp5
    sta tmp6
    lda pilot_y
    adc #$FF
    jmp @tpy
@pyp:
    lda pilot_y_sub
    clc
    adc tmp5
    sta tmp6
    lda pilot_y
    adc #$00
@tpy:
    sta tmp1
    lda pilot_x
    sta tmp0
    lda pilot_z
    sta tmp2
    lda #$01
    sta tmp3
    jsr ow3d_can_stand
    bne @p_phys_z
    lda tmp1
    sta pilot_y
    lda tmp6
    sta pilot_y_sub

@p_phys_z:
    lda pilot_x
    sta tmp0
    lda pilot_y
    sta tmp1
    jsr ow3d_get_ground_z
    sta tmp4
    lda pilot_ground
    beq @p_air
    lda tmp4
    clc
    adc #$02
    cmp pilot_z
    bcc @p_fall
    lda tmp4
    sta pilot_z
    jmp @p_special
@p_fall:
    lda #$00
    sta pilot_ground
    sta pilot_vz
@p_air:
    lda frame_lo
    and #$01
    bne @p_special
    lda pilot_z
    clc
    adc pilot_vz
    bpl @pzo
    lda #$00
@pzo:
    sta pilot_z
    lda pilot_vz
    cmp #$FC
    beq @pcl
    dec pilot_vz
@pcl:
    lda pilot_vz
    bpl @p_special
    lda pilot_z
    cmp tmp4
    beq @pland
    bcs @p_special
@pland:
    lda tmp4
    sta pilot_z
    lda #$00
    sta pilot_vz
    lda #$01
    sta pilot_ground

@p_special:
    lda pilot_x
    sta tmp0
    lda pilot_y
    sta tmp1
    jsr ow3d_get_col
    cmp #$04            ; duel ground
    beq @vault
    ldy #$00
    sty on_vault
    cmp #$05            ; the hidden shrine (Iron Bastion)
    bne @chk_ph
    lda shrine_flags
    and #$01
    jne @p_fire
    lda shrine_flags
    ora #$01
    sta shrine_flags
    lda v_maxhp
    clc
    adc #SHRINE_HP
    bcc @mx
    lda #250
@mx:
    sta v_maxhp
    sta v_hp
    lda #OWM_SHRINE
    jsr ow_message
    lda #SFX_POWER
    jsr call_audio_play_sfx
    jmp @p_fire

@chk_ph:
    cmp #$03            ; healing spring: refill draughts + 1 HP every 4 frames
    bne @p_fire
    lda v_draughts
    cmp #MAX_DRAUGHTS
    bcs @spr_hp
    lda #MAX_DRAUGHTS
    sta v_draughts
    lda #OWM_SPRING
    jsr ow_message
    lda #SFX_POWER
    jsr call_audio_play_sfx
@spr_hp:
    lda v_hp
    cmp v_maxhp
    bcs @p_fire
    lda frame_lo
    and #$03
    bne @p_fire
    inc v_hp
    lda #$01
    sta hud_dirty
    lda frame_lo
    and #$1F
    bne @p_fire
    lda #SFX_BLIP
    jsr call_audio_play_sfx
    jmp @p_fire

@vault:
    lda on_vault
    bne @p_fire         ; once per visit
    inc on_vault
    jsr vault_state
    cmp #VS_ACTIVE
    bne @v_shut
    lda ow_room
    sta champ
    lda #ST_VS          ; ow_tick spins out to the VS screen
    sta game_state
    rts
@v_shut:
    cmp #VS_LOCKED
    bne @v_done
    lda #OWM_SEALED
    jmp @v_msg
@v_done:
    lda #OWM_FREE
@v_msg:
    jsr ow_message
    lda #SFX_MOVE
    jsr call_audio_play_sfx

@p_fire:
    lda pad1_new
    and #BTN_B
    beq @p_done
    lda shoot_cd
    bne @p_done
    lda #14
    sta shoot_cd
    lda pilot_x
    sta tmp0
    lda pilot_y
    sta tmp1
    lda pilot_z
    clc
    adc #$07
    sta tmp2
    lda pilot_dir
    sta tmp3
    lda #$01
    sta tmp4
    jsr spawn_bullet_3d
    lda #SFX_SHOT
    jsr call_audio_play_sfx
@p_done:
    rts

; ---------------------------------------------------------------------
; 3D BULLETS, ROAMING BEASTS & FX
; ---------------------------------------------------------------------
spawn_bullet_3d:
    ldx #$00
@find:
    lda bul_act,x
    beq @slot
    inx
    cpx #MAX_BULLETS
    bne @find
    rts
@slot:
    lda #$01
    sta bul_act,x
    lda tmp0
    sta bul_x,x
    lda tmp1
    sta bul_y,x
    lda tmp2
    sta bul_z,x
    lda tmp4
    sta bul_pow,x
    lda #32
    sta bul_tmr,x
    ldy tmp3
    lda sin32_tbl,y
    jsr asr5_a
    sta bul_dx,x
    lda cos32_tbl,y
    jsr asr5_a
    sta bul_dy,x
    rts

asr5_a:
    cmp #$80
    ror a
    cmp #$80
    ror a
    cmp #$80
    ror a
    cmp #$80
    ror a
    cmp #$80
    ror a
    rts

update_bullets_3d:
    ldx #$00
@blp:
    stx loop_i
    lda bul_act,x
    jeq @bnx
    dec bul_tmr,x
    jeq @bkill
    lda bul_x,x
    clc
    adc bul_dx,x
    sta bul_x,x
    sta tmp0
    cmp #16
    jcc @bkill
    cmp #240
    jcs @bkill
    lda bul_y,x
    clc
    adc bul_dy,x
    sta bul_y,x
    sta tmp1
    cmp #20
    jcc @bkill
    cmp #236
    jcs @bkill
    jsr ow3d_get_col
    cmp #$01
    jeq @bkill
    ldy #$00
@hlp:
    lda en_act,y
    beq @hnx
    lda bul_x,x
    sec
    sbc en_x,y
    clc
    adc #10
    cmp #20
    bcs @hnx
    lda bul_y,x
    sec
    sbc en_y,y
    clc
    adc #10
    cmp #20
    bcs @hnx
    lda #$00
    sta bul_act,x
    lda #$08
    sta en_hit,y
    lda en_hp,y
    sec
    sbc bul_pow,x
    sta en_hp,y
    beq @hdie
    bpl @hhurt
@hdie:
    jsr foe_killed
    jsr spawn_drop_from_en
    lda en_x,y
    sta fx_x+0
    lda en_y,y
    sta fx_y+0
    lda en_z,y
    clc
    adc #$06
    sta fx_z+0
    lda #18
    sta fx_tmr+0
    lda #SFX_EXPLODE
    jsr call_audio_play_sfx
    jmp @bnx
@hhurt:
    jsr foe_wounded
    lda #SFX_BLIP
    jsr call_audio_play_sfx
    jmp @bnx
@hnx:
    iny
    cpy #MAX_ENEMIES
    bne @hlp
    jmp @bnx
@bkill:
    lda #$00
    sta bul_act,x
@bnx:
    ldx loop_i
    inx
    cpx #MAX_BULLETS
    jne @blp
    rts

update_fx_3d:
    ldx #$00
@lp:
    lda fx_tmr,x
    beq @nx
    dec fx_tmr,x
@nx:
    inx
    cpx #MAX_FX
    bne @lp
    rts

; ---------------------------------------------------------------------
; WORLD TREASURE CHESTS & ENEMY LOOT DROPS
; ---------------------------------------------------------------------
; A = 0 if current room's chest is closed, nonzero if already opened
chest_is_open:
    ldx ow_room
    cpx #$08
    beq @r8
    lda chest_flags
    and ow_bit_tbl,x
    rts
@r8:
    lda chest_flags+1
    and #$01
    rts

chest_mark_open:
    ldx ow_room
    cpx #$08
    beq @r8
    lda chest_flags
    ora ow_bit_tbl,x
    sta chest_flags
    rts
@r8:
    lda chest_flags+1
    ora #$01
    sta chest_flags+1
    rts

check_near_chest:
    lda #$00
    sta near_chest
    ldx ow_room
    lda room_chest_item,x   ; 0 = this land has no chest
    beq @far
    jsr chest_is_open
    bne @far
    ldx ow_room
    lda pilot_x
    sec
    sbc room_chest_x,x
    clc
    adc #20
    cmp #40
    bcs @far
    lda pilot_y
    sec
    sbc room_chest_y,x
    clc
    adc #20
    cmp #40
    bcs @far
    lda #$01
    sta near_chest
@far:
    rts

open_room_chest:
    jsr chest_mark_open
    lda #$00
    sta near_chest
    ldx ow_room
    lda room_chest_x,x
    sta fx_x+1
    lda room_chest_y,x
    sta fx_y+1
    lda pilot_z
    clc
    adc #$08
    sta fx_z+1
    lda #18
    sta fx_tmr+1
    lda room_chest_item,x
    jmp ow_grant_item

; Spawn a loot drop where enemy slot Y just died (preserves X and Y)
spawn_drop_from_en:
    stx tmp6
    jsr rng_next
    cmp #51                 ; 51/256 = 20% of kills drop loot
    bcc @roll
    rts
@roll:
    ldx #$00
@f:
    lda drop_act,x
    beq @got
    inx
    cpx #MAX_DROPS
    bne @f
    ldx tmp6
    rts
@got:
    lda en_x,y
    sta drop_x,x
    lda en_y,y
    sta drop_y,x
    lda en_z,y
    sta drop_z,x
    jsr rng_next
    cmp #100
    bcc @d_heal
    cmp #160
    bcc @d_shld
    cmp #225
    bcc @d_pot
    lda #ITEM_HPUP
    bne @d_set
@d_shld:
    lda #ITEM_SHIELD
    bne @d_set
@d_pot:
    lda #ITEM_POTION
    bne @d_set
@d_heal:
    lda #ITEM_HEAL
@d_set:
    sta drop_act,x
    ldx tmp6
    rts

update_drops_3d:
    ldx #(MAX_DROPS - 1)
@lp:
    lda drop_act,x
    beq @nx
    lda pilot_x
    sec
    sbc drop_x,x
    clc
    adc #14
    cmp #28
    bcs @nx
    lda pilot_y
    sec
    sbc drop_y,x
    clc
    adc #14
    cmp #28
    bcs @nx
    lda drop_act,x
    pha
    lda #$00
    sta drop_act,x
    stx tmp6
    pla
    jsr ow_grant_item
    ldx tmp6
@nx:
    dex
    bpl @lp
    rts

; Grant world item A (ITEM_POTION / ITEM_HEAL / ITEM_HPUP)
ow_grant_item:
    cmp #ITEM_SHIELD
    bne @not_shld
    lda v_shield
    clc
    adc #SHIELD_PICKUP
    cmp #SHIELD_MAX + 1
    bcc @sh_ok
    lda #SHIELD_MAX
@sh_ok:
    sta v_shield
    lda #$01
    sta hud_dirty
    lda #OWM_SHIELD
    jmp @done
@not_shld:
    cmp #ITEM_POTION
    beq @pot
    cmp #ITEM_HPUP
    beq @hpup
    ; ITEM_HEAL: +30 HP
    lda #30
    jsr ow_heal_a
    lda #OWM_HEAL30
    jmp @done
@pot:
    lda v_draughts
    cmp #MAX_DRAUGHTS
    bcs @pot_full
    inc v_draughts
    lda #OWM_DRAUGHT
    jmp @done
@pot_full:
    lda #20
    jsr ow_heal_a
    lda #OWM_HEAL20
    jmp @done
@hpup:
    lda v_maxhp
    clc
    adc #10
    bcc @mx_ok
    lda #250
@mx_ok:
    cmp #251
    bcc @mx_st
    lda #250
@mx_st:
    sta v_maxhp
    lda #20
    jsr ow_heal_a
    lda #OWM_HPUP
@done:
    jsr ow_message
    lda #SFX_POWER
    jmp call_audio_play_sfx

ow_heal_a:
    clc
    adc v_hp
    bcs @cap
    cmp v_maxhp
    bcc @st
@cap:
    lda v_maxhp
@st:
    sta v_hp
    rts

; ---------------------------------------------------------------------
; WRAM-BACKED TILE & EXRAM STREAMING SCHEDULER (48x38 VIEW!)
; ---------------------------------------------------------------------
schedule_tile_streaming:
    lda #$00
    sta stream_rows_n
    sta stream_col_en

    lda refresh_row
    cmp #$FF
    beq @chk_scroll_edges

    ldx #$00
@ref_lp:
    lda refresh_row
    cmp #26
    bcs @ref_done
    stx tmp7
    lda cam_v
    lsr a
    lsr a
    lsr a
    clc
    adc refresh_row
    cmp #VIEW_HT
    bcc @rty_ok
    lda #(VIEW_HT - 1)
@rty_ok:
    sta tmp0
    lda tmp7
    jsr stage_one_row
    inc refresh_row
    ldx tmp7
    inx
    cpx #$03
    bne @ref_lp
    stx stream_rows_n
    rts
@ref_done:
    stx stream_rows_n
    lda #$FF
    sta refresh_row
    rts

@chk_scroll_edges:
    lda cam_u
    lsr a
    lsr a
    lsr a
    cmp cam_tx_prev
    beq @chk_vy
    bcs @scr_right
    sta cam_tx_prev
    jsr stage_one_col
    jmp @chk_vy
@scr_right:
    sta cam_tx_prev
    clc
    adc #31
    cmp #VIEW_WT
    bcc @sr_ok
    lda #(VIEW_WT - 1)
@sr_ok:
    jsr stage_one_col

@chk_vy:
    lda cam_v
    lsr a
    lsr a
    lsr a
    cmp cam_ty_prev
    beq @str_done
    bcs @scr_down
    sta cam_ty_prev
    sta tmp0
    lda #$00
    jsr stage_one_row
    lda #$01
    sta stream_rows_n
    rts
@scr_down:
    sta cam_ty_prev
    clc
    adc #25
    cmp #VIEW_HT
    bcc @sd_ok
    lda #(VIEW_HT - 1)
@sd_ok:
    sta tmp0
    lda #$00
    jsr stage_one_row
    lda #$01
    sta stream_rows_n
@str_done:
    rts

; Stage 1 32-tile row from WRAM ($6200 NT, $6920 ExRAM) into row_nt_buf/row_ex_buf[slot]
stage_one_row:
    sta tmp6
    tax
    ldy tmp0
    lda mod30_tbl,y
    tay
    lda row32_lo,y
    sta row_nt_lo,x
    sta row_ex_lo,x
    lda row32_hi,y
    clc
    adc #$20
    sta row_nt_hi,x
    lda row32_hi,y
    clc
    adc #$5C
    sta row_ex_hi,x

    ; ptr0 = VIEW_WRAM_NT ($6200) + row48[view_ty]
    ldy tmp0
    lda row48_lo,y
    clc
    adc #<VIEW_WRAM_NT
    sta ptr0
    lda row48_hi,y
    adc #>VIEW_WRAM_NT
    sta ptr0+1

    ; ptr1 = VIEW_WRAM_EX ($6920) + row48[view_ty]
    lda row48_lo,y
    clc
    adc #<VIEW_WRAM_EX
    sta ptr1
    lda row48_hi,y
    adc #>VIEW_WRAM_EX
    sta ptr1+1

    lda tmp6
    asl a
    asl a
    asl a
    asl a
    asl a
    sta tmp5

    lda cam_u
    lsr a
    lsr a
    lsr a
    tay
    lda #32
    sta tmp2
@cp_lp:
    tya
    and #$1F
    clc
    adc tmp5
    tax
    lda (ptr0),y
    sta row_nt_buf,x
    lda (ptr1),y
    sta row_ex_buf,x
    iny
    dec tmp2
    bne @cp_lp
    rts

stage_one_col:
    sta tmp0
    and #$1F
    sta stream_col_ntx
    lda #$01
    sta stream_col_en

    lda cam_v
    lsr a
    lsr a
    lsr a
    sta tmp1
    lda #30
    sta tmp2
@c_lp:
    lda tmp1
    cmp #VIEW_HT
    bcc @ty_ok
    lda #(VIEW_HT - 1)
@ty_ok:
    tax
    ; ptr0 = VIEW_WRAM_NT + row48[X] + view_tx
    lda row48_lo,x
    clc
    adc #<VIEW_WRAM_NT
    sta ptr0
    lda row48_hi,x
    adc #>VIEW_WRAM_NT
    sta ptr0+1
    lda ptr0
    clc
    adc tmp0
    sta ptr0
    bcc @nc0
    inc ptr0+1
@nc0:
    ; ptr1 = VIEW_WRAM_EX + row48[X] + view_tx
    lda row48_lo,x
    clc
    adc #<VIEW_WRAM_EX
    sta ptr1
    lda row48_hi,x
    adc #>VIEW_WRAM_EX
    sta ptr1+1
    lda ptr1
    clc
    adc tmp0
    sta ptr1
    bcc @nc1
    inc ptr1+1
@nc1:
    ldy tmp1
    ldx mod30_tbl,y
    ldy #$00
    lda (ptr0),y
    sta col_nt_buf,x
    lda (ptr1),y
    sta col_ex_buf,x
    inc tmp1
    dec tmp2
    bne @c_lp
    rts

; ---------------------------------------------------------------------
; DYNAMIC 3D OVERWORLD HUD (Preserves Colossus Zero Seals + Biome Name + Lives!)
;   Row 0: "AEGIS ########          LIVES:3 " (on foot: "PILOT HHH O2oooooooooo LIVES:3 ")
;   Row 1: "SEALS:oooooooo ASHEN HUB       " (or Free-Cam controls!)
; ---------------------------------------------------------------------
HUD_HEART     = $04         ; full, empty
HUD_ALIVE     = $06         ; champion holds his land
HUD_SPARED    = $07
HUD_SLAIN     = $08
HUD_DRAUGHT_F = $0A         ; filled draught flask
HUD_DRAUGHT_E = $0B         ; empty draught flask
HUD_SHIELD  = $0C

; Line 1: VARRO [##########] LIVES 3
; Line 2: land name, then the nine champions' marks (or a message)
update_hud_strings:
    lda hud_dirty
    bne @build
    rts
@build:
    ldx #31
    lda #' '
@clr:
    sta hud_line1,x
    sta hud_line2,x
    dex
    bpl @clr
    ldx #$04
@nm:
    lda str_varro_ow,x
    sta hud_line1+1,x
    dex
    bpl @nm
    ; ten segments: seg = ceil(hp * 10 / max)
    lda v_hp
    sta MMC5_MUL_A
    lda #10
    sta MMC5_MUL_B
    lda MMC5_MUL_A
    sta tmp0
    lda MMC5_MUL_B
    sta tmp1
    ldx #$00            ; segments
@dv:
    lda tmp0
    sec
    sbc v_maxhp
    tay
    lda tmp1
    sbc #$00
    bcc @dvd
    sta tmp1
    sty tmp0
    inx
    cpx #10
    bne @dv
@dvd:
    cpx #10
    bcs @seg
    lda tmp0
    ora tmp1
    beq @seg
    inx                 ; a sliver still shows
@seg:
    stx tmp2
    ldx #$00
@hpl:
    lda #$01
    cpx tmp2
    bcc @hps
    lda #$02
@hps:
    sta hud_line1+7,x
    inx
    cpx #10
    bne @hpl
    ; 3 draught pips at cols 18..20
    ldx #$00
@drp:
    lda #HUD_DRAUGHT_F
    cpx v_draughts
    bcc @drs
    lda #HUD_DRAUGHT_E
@drs:
    sta hud_line1+18,x
    inx
    cpx #MAX_DRAUGHTS
    bne @drp
    ldx #$04
@lv:
    lda str_lives,x
    sta hud_line1+22,x
    dex
    bpl @lv
    lda lives
    ora #'0'
    sta hud_line1+28
    lda v_shield
    beq @no_sh
    lda #HUD_SHIELD
    sta hud_line1+30
    lda v_shield
    ora #'0'
    sta hud_line1+31
@no_sh:

    ; Line 2: Free-Cam banner, a message, or land + champion marks
    lda cam_free
    beq @l2
    ldx #$00
@fc:
    lda str_freecam,x
    sta hud_line2+1,x
    inx
    cpx #30
    bne @fc
    rts
@l2:
    lda ow_msg_t
    beq @land
    ldx ow_msg
    lda owm_lo,x
    sta ptr0
    lda owm_hi,x
    sta ptr0+1
    ldy #$00
@ml:
    lda (ptr0),y
    beq @md
    sta hud_line2+1,y
    iny
    bne @ml
@md:
    rts
@land:
    ldx ow_room
    lda room_name_lo,x
    sta ptr0
    lda room_name_hi,x
    sta ptr0+1
    ldy #$00
@rn_lp:
    lda (ptr0),y
    beq @rn_dn
    sta hud_line2+1,y
    iny
    cpy #14
    bne @rn_lp
@rn_dn:
    ldx #$00
@cm:
    lda champ_st,x
    tay
    lda hud_mark,y
    sta hud_line2+18,x
    inx
    cpx #9
    bne @cm
    rts

hud_mark:    .byte HUD_ALIVE, HUD_SPARED, HUD_SLAIN, HUD_SLAIN
str_varro_ow:.byte "VARRO"
str_lives:   .byte "LIVES"
str_freecam: .byte "FREE-CAM: D:PAN SEL+UP:FOLLOW "

; Overworld messages (line 2, about 3 seconds)
OWM_SEALED  = 0
OWM_FREE    = 1
OWM_SHRINE  = 2
OWM_SPRING  = 3
OWM_DRAUGHT = 4
OWM_HEAL20  = 5
OWM_HEAL30  = 6
OWM_HPUP    = 7
OWM_SHIELD  = 8
owm0: .byte "THE THRONE GATE IS SEALED", 0
owm1: .byte "THIS LAND IS FREE", 0
owm2: .byte "SHRINE: VARRO +20 MAX HP", 0
owm3: .byte "SPRING: DRAUGHTS REFILLED", 0
owm4: .byte "LOOT: +1 DRAUGHT", 0
owm5: .byte "LOOT: +20 HP (FULL FLASKS)", 0
owm6: .byte "HEALTH BOX: +30 HP", 0
owm7: .byte "HEALTH UP: +10 MAX HP", 0
owm8: .byte "SHIELD: BLOCKS 2 HITS", 0
owm_lo: .byte <owm0, <owm1, <owm2, <owm3, <owm4, <owm5, <owm6, <owm7, <owm8
owm_hi: .byte >owm0, >owm1, >owm2, >owm3, >owm4, >owm5, >owm6, >owm7, >owm8

; A = message id
ow_message:
    sta ow_msg
    lda #180
    sta ow_msg_t
    lda #$01
    sta hud_dirty
    rts

; ---------------------------------------------------------------------
; Duel ground of the current land: A = VS_NONE / VS_ACTIVE / VS_DONE / VS_LOCKED
; ---------------------------------------------------------------------
VS_ACTIVE = 1
VS_DONE   = 2
VS_LOCKED = 3
vault_state:
    ldx ow_room
    lda champ_st,x
    bne @done
    cpx #HUB_ROOM
    bne @act
    jsr ow_gate_open
    beq @locked
@act:
    lda #VS_ACTIVE
    rts
@done:
    lda #VS_DONE
    rts
@locked:
    lda #VS_LOCKED
    rts

; BG3 (vault) palette for the current land
vault_pal:
    jsr vault_state
    cmp #VS_LOCKED
    bne @r
    lda #GATE_DIM_C1
    sta pal_buf+13
    lda #GATE_DIM_C2
    sta pal_buf+14
    lda #GATE_DIM_C3
    sta pal_buf+15
@r:
    cmp #VS_DONE
    bne @r2
    lda #$0F
    sta pal_buf+12
    lda #$0B
    sta pal_buf+13
    lda #$2A
    sta pal_buf+14
    lda #$30
    sta pal_buf+15
@r2:
    rts

; ---------------------------------------------------------------------
; LIVE 60 FPS ANIMATED BIOME PALETTES (Lava, Water, Spores, Crystals, Vaults)
; Updates pal_buf[10..11] (BG2 accents) & pal_buf[14..15] (BG3 Vaults) every
; 16 frames (~3.75 Hz) and flags pal_dirty=1 for zero-flicker VBlank upload!
; ---------------------------------------------------------------------
GATE_DIM_C1 = $0F       ; locked Ashen Hub gate: unlit maroon, not entrance pink
GATE_DIM_C2 = $05
GATE_DIM_C3 = $15
animate_biome_palette:
    lda frame_lo
    and #$0F
    beq @do_anim
    rts
@do_anim:
    ; phase Y = (frame_lo >> 4) & 3 (0, 1, 2, 3 smooth cycle)
    lda frame_lo
    lsr a
    lsr a
    lsr a
    lsr a
    and #$03
    tay

    ; 1. Biome-specific BG2 accent animation (pal_buf+10, pal_buf+11)
    ldx ow_room
    cpx #$00            ; Caldera Rim: flowing molten lava!
    bne @chk_r1
    lda anim_lava_c2,y
    sta pal_buf+10
    lda anim_lava_c3,y
    sta pal_buf+11
    jmp @anim_vault
@chk_r1:
    cpx #$01            ; Sporewood: BG2 is the grass/rock bridge (tools/render_9rooms.c), so it stays still
    jeq @anim_vault
@chk_wat:
    cpx #$03            ; Aqueduct Basin: shimmering canal water!
    beq @do_wat
    cpx #$08            ; Trench Shore: shimmering ocean surf!
    bne @chk_cryo
@do_wat:
    lda anim_water_c2,y
    sta pal_buf+10
    lda anim_water_c3,y
    sta pal_buf+11
    jmp @anim_vault
@chk_cryo:
    cpx #$05            ; Cryo Ridge: glistening crystal spires!
    bne @do_tech
    lda anim_cryo_c3,y
    sta pal_buf+11
    jmp @anim_vault
@do_tech:
    ; Glass Dunes, Ashen Hub, Rust Canyon, Iron Bastion: Drop Pod / Pad / Crystal glint!
    lda anim_tech_c3,y
    sta pal_buf+11

@anim_vault:
    ; 2. Vault pulse: hot pink while a champion holds it, emerald once resolved
    tya
    pha
    jsr vault_state
    sta tmp0
    pla
    tay
    lda tmp0
    cmp #VS_ACTIVE
    beq @active_v
    cmp #VS_DONE
    beq @healed_v
    cmp #VS_LOCKED
    bne @finish_anim
    lda #GATE_DIM_C1
    sta pal_buf+13
    lda #GATE_DIM_C2
    sta pal_buf+14
    lda #GATE_DIM_C3
    sta pal_buf+15
    jmp @finish_anim

@active_v:
    ; Same reserved hot pink in EVERY biome = "boss entrance here"!
    lda #$05
    sta pal_buf+13      ; also relights the hub gate if it was dim
    lda anim_titan_c2,y
    sta pal_buf+14
    lda anim_titan_c3,y
    sta pal_buf+15
    jmp @finish_anim

@healed_v:
    lda anim_vheal_c2,y
    sta pal_buf+14
    lda anim_vheal_c3,y
    sta pal_buf+15

@finish_anim:
    lda #$01
    sta pal_dirty
    rts

anim_lava_c2:  .byte $27, $16, $27, $28
anim_lava_c3:  .byte $37, $27, $37, $38
anim_water_c2: .byte $12, $11, $21, $12
anim_water_c3: .byte $21, $2C, $3C, $21
anim_cryo_c3:  .byte $32, $30, $32, $22
anim_tech_c3:  .byte $3C, $30, $3C, $2C
; Boss entrance pulse: RESERVED hues, keep in sync with TITAN_PAL in tools/render_9rooms.c
anim_titan_c2: .byte $25, $25, $25, $25   ; body stays solid pink (never washes out)
anim_titan_c3: .byte $35, $30, $35, $25   ; highlights + runes pulse
anim_vheal_c2: .byte $2A, $2A, $1A, $2A
anim_vheal_c3: .byte $30, $3A, $2A, $3A
