; =====================================================================
; COLOSSUS ZERO 3D — 3D Projection, Depth Occlusion & Z-Sorted Sprites
; Lives in BANK17 ($8000-$9FFF), expects:
;   $A000-$BFFF = BANK_OW_ASSETS (BANK07: 3D Projection & Row Tables)
;   $6200-$73CF = Decompressed Active 3D View in WRAM (NT / ExRAM / Depth)
;   $7400-$79FF = Active Room 32x32 Heightmap & Collision in WRAM
; =====================================================================

.segment "OWSPR"

asr6_acc:
    lda #$00
    bit acc_hi
    bpl @pos
    lda #$FF
@pos:
    sta tmp7
    asl acc_lo
    rol acc_hi
    rol tmp7
    asl acc_lo
    rol acc_hi
    rol tmp7
    lda acc_hi
    ldy tmp7
    rts

; ---------------------------------------------------------------------
; 32x32 WRAM HEIGHTMAP LOOKUP AT (tmp0=wx, tmp1=wy) -> A = wz (0..63)
; offset = ((wy >> 3) * 32) + (wx >> 3) in $7400..$77FF
; ---------------------------------------------------------------------
s3d_get_ground_z:
    ; gy = wy >> 3 (0..31), gx = wx >> 3 (0..31)
    ; hi = $74 | (gy >> 3), lo = ((gy & 7) << 5) | gx
    lda tmp1
    and #$38            ; bits 5..3 of wy = bits 2..0 of gy!
    asl a
    asl a               ; bits 7..5 = (gy & 7) << 5!
    sta ptr0
    lda tmp0
    lsr a
    lsr a
    lsr a               ; gx (0..31)
    ora ptr0
    sta ptr0
    lda tmp1
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a               ; wy >> 6 = gy >> 3 (0..3)
    ora #>ROOM_WRAM_HMAP ; $74..$77
    sta ptr0+1
    ldy #$00
    lda (ptr0),y
    rts

; acc += v * c (signed 8 x 8, inlined: this runs ~50 times a frame)
.macro SMUL_ACC v, c
    lda v
    sta MMC5_MUL_A
    ldy c
    sty MMC5_MUL_B
    lda MMC5_MUL_B
    bit v
    bpl :+
    sec
    sbc c
:   cpy #$80            ; also sets carry for the subtraction
    bcc :+
    sbc v
:   tay
    lda MMC5_MUL_A
    clc
    adc acc_lo
    sta acc_lo
    tya
    adc acc_hi
    sta acc_hi
.endmacro

; ---------------------------------------------------------------------
; PROJECT 3D WORLD POINT (tmp0=wx, tmp1=wy, tmp2=wz) TO 48x38 VIEW & SCREEN
; U0 = 192, V0 = 166 (matches tools/render_9rooms.c 100%!)
; ---------------------------------------------------------------------
project_3d_fast:         ; position only: proj_dep is left unset
    lda #$01
    bne project_3d_go
project_3d_point:
    lda #$00
project_3d_go:
    sta proj_fast
    lda tmp0
    eor #$80
    sta tmp3            ; signed dx = wx - 128
    lda tmp1
    eor #$80
    sta tmp4            ; signed dy = wy - 128
    lda tmp2
    sec
    sbc #10
    sta tmp5            ; signed dz = wz - 10

    ldx cam_yaw         ; X = 0..31

    ; 1. U = 192 + (dx*proj_ux[X] + dy*proj_uy[X]) >> 6
    lda #$00
    sta acc_lo
    sta acc_hi
    SMUL_ACC tmp3, {proj_ux,x}
    SMUL_ACC tmp4, {proj_uy,x}
    jsr asr6_acc
    clc
    adc #192
    sta proj_u_lo
    tya
    adc #$00
    sta proj_u_hi

    ; 2. V = 166 + (dx*proj_vx[X] + dy*proj_vy[X] - dz*PROJ_VZ_CONST) >> 6
    lda #$00
    sta acc_lo
    sta acc_hi
    SMUL_ACC tmp3, {proj_vx,x}
    SMUL_ACC tmp4, {proj_vy,x}
    lda acc_lo          ; the same point at z = 10: its row is how near it stands
    sta proj_b_lo
    lda acc_hi
    sta proj_b_hi
    lda #$00
    sec
    sbc tmp5
    sta tmp6
    SMUL_ACC tmp6, #PROJ_VZ_CONST
    jsr asr6_acc
    clc
    adc #166
    sta proj_v_lo
    tya
    adc #$00
    sta proj_v_hi
    lda proj_b_lo
    sta acc_lo
    lda proj_b_hi
    sta acc_hi
    jsr asr6_acc
    clc
    adc #166
    sta proj_b_lo
    tya
    adc #$00
    sta proj_b_hi

    lda proj_fast       ; shots, effects and the camera have no use for depth
    jne @dep_done

    ; 3. Depth = ((dx*proj_dx[X] + dy*proj_dy[X] + dz*PROJ_DZ_CONST) >> 6 + 128) >> 4
    lda #$00
    sta acc_lo
    sta acc_hi
    SMUL_ACC tmp3, {proj_dx,x}
    SMUL_ACC tmp4, {proj_dy,x}
    SMUL_ACC tmp5, {#PROJ_DZ_CONST}
    jsr asr6_acc
    clc
    adc #128
    pha
    tya
    adc #$00
    bmi @dep_min
    beq @dep_ok
    pla
    lda #15
    jmp @dep_set
@dep_min:
    pla
    lda #$00
    jmp @dep_set
@dep_ok:
    pla
    lsr a
    lsr a
    lsr a
    lsr a
@dep_set:
    sta proj_dep
@dep_done:

    ; 4. Screen coords relative to (cam_u, cam_v)
    lda #$00
    sta proj_vis
    lda proj_u_lo
    sec
    sbc cam_u
    sta proj_sx
    lda proj_u_hi
    sbc #$00
    bne @not_vis

    lda proj_v_lo
    sec
    sbc cam_v
    sta tmp6
    lda proj_v_hi
    sbc #$00
    bne @not_vis
    lda tmp6
    cmp #208
    bcs @not_vis
    clc
    adc #24
    sta proj_sy
    lda #$01
    sta proj_vis
@not_vis:
    rts

; ---------------------------------------------------------------------
; OCCLUSION: is a point of actor loop_i hidden behind the scenery?
; Each view tile holds a nibble from tools/render_9rooms.c: how far toward the camera
; its scenery reaches, as a row on the z = 10 plane, occ_step[n] below the tile's top.
; An upright actor is behind that scenery when its own row there (act_b) is smaller.
; Inputs: ptr1 = canvas U, ptr2 = canvas V of the point; loop_i = actor
; Returns: A = 1 if OCCLUDED, 0 if VISIBLE (Z flag set to match)
; Uses: ptr0, tmp5, tmp7, X, Y
; ---------------------------------------------------------------------
check_point_occluded:
    lda ptr1+1
    jmi @vis
    lda ptr1
    sta tmp7
    lda ptr1+1
    lsr a
    ror tmp7
    lsr a
    ror tmp7
    lsr a
    ror tmp7
    lda tmp7
    cmp #VIEW_WT
    jcs @vis            ; tx (0..47) in tmp7

    lda ptr2+1
    jmi @vis
    lda ptr2
    sta tmp5
    lda ptr2+1
    lsr a
    ror tmp5
    lsr a
    ror tmp5
    lsr a
    ror tmp5
    lda tmp5
    cmp #VIEW_HT
    jcs @vis
    tax                 ; ty (0..37)

    ; ptr0 = VIEW_WRAM_DEP + row24[ty] + (tx >> 1)
    lda tmp7
    lsr a
    clc
    adc row24_lo,x
    sta ptr0
    lda row24_hi,x
    adc #$00
    sta ptr0+1
    lda ptr0
    clc
    adc #<VIEW_WRAM_DEP
    sta ptr0
    lda ptr0+1
    adc #>VIEW_WRAM_DEP
    sta ptr0+1

    ldy #$00
    lda (ptr0),y
    lsr tmp7            ; odd tx -> high nibble
    bcc @lo_nib
    lsr a
    lsr a
    lsr a
    lsr a
@lo_nib:
    and #$0F
    beq @vis            ; flat ground: in front of nothing
    tay

    ; reach = ty * 8 + occ_step[n]  (16-bit; ty * 8 fits in 9 bits)
    lda #$00
    sta tmp7
    txa
    asl a
    asl a
    asl a
    rol tmp7
    clc
    adc occ_step,y
    sta tmp5
    lda tmp7
    adc #$00
    sta tmp7

    ; occluded when reach > act_b + OCC_SLACK
    ldx loop_i
    lda act_b_lo,x
    clc
    adc #OCC_SLACK
    sta ptr0
    lda act_b_hi,x
    adc #$00
    sta ptr0+1
    lda ptr0
    cmp tmp5
    lda ptr0+1
    sbc tmp7
    bvc @nv
    eor #$80
@nv:
    bmi @occ            ; act_b + slack < reach
@vis:
    lda #$00
    rts
@occ:
    lda #$01
    rts

OCC_SLACK = 2           ; a little give, so sprites don't flicker on the line
occ_step:               ; same table: OCC_STEP in tools/render_9rooms.c
    .byte 0, 8, 12, 16, 20, 24, 28, 32, 40, 48, 56, 64, 80, 96, 128, 160

; Dynamic depth scale (1..4 across room foreground/background!)
calc_sprite_scale:
    lda proj_dep
    lsr a               ; 0..7
    lsr a               ; 0..3
    clc
    adc #$01            ; 1..4
    rts

emit_oam_8x16:
    ldx oam_ptr
    cpx #$FC
    bcs @skip
    lda tmp1
    cmp #24
    bcc @skip
    cmp #216
    bcs @skip
    sec
    sbc #$01
    sta oam_buf,x
    lda tmp2
    sta oam_buf+1,x
    lda tmp3
    sta oam_buf+2,x
    lda tmp0
    sta oam_buf+3,x
    txa
    clc
    adc #$04
    sta oam_ptr
@skip:
    rts

; ---------------------------------------------------------------------
; RENDER ALL 3D ENTITIES FOR CURRENT BIOME ROOM
; ---------------------------------------------------------------------
render_3d_sprites:
    lda #$00
    sta act_count

    ; --- Actor 0: Aegis Strider Mech (only if parked/driven in current ow_room!) ---
    lda mech_room
    cmp ow_room
    jne @skip_mech
    lda mech_x
    sta tmp0
    lda mech_y
    sta tmp1
    lda mech_z
    sta tmp2
    jsr project_3d_point
    lda proj_vis
    jeq @skip_mech
    ldx act_count
    lda #$00
    sta act_id,x
    jsr store_actor_proj
    lda mech_ground     ; on the ground the shadow is right underneath
    bne @m_shad
    jsr s3d_get_ground_z
    sta tmp2
    jsr project_3d_fast
@m_shad:
    ldx act_count
    lda proj_sy
    sta act_shad_sy,x
    ldy cam_yaw
    lda mech_dir
    clc
    adc yaw_to_dir32,y
    and #31
    tay
    lda dir32_pose,y
    sta act_pose,x
    lda dir32_flip,y
    sta act_flip,x
    lda act_sc,x
    asl a
    sta tmp5
    lda ow_mode         ; parked: stand still (walk_anim is Kael's while on foot)
    beq @m_walk
    lda #$00
    beq @m_fr
@m_walk:
    lda walk_anim
    lsr a
    lsr a
    lsr a
    and #$01
@m_fr:
    ora tmp5
    clc
    adc #CHR_MECH_BASE
    sta spr_bank_mech
    inc act_count
@skip_mech:

    ; --- Actor 1: Pilot Kael (when on foot!) ---
    lda ow_mode
    jeq @skip_pilot
    lda pilot_x
    sta tmp0
    lda pilot_y
    sta tmp1
    lda pilot_z
    sta tmp2
    jsr project_3d_point
    lda proj_vis
    jeq @skip_pilot
    ldx act_count
    lda #$01
    sta act_id,x
    jsr store_actor_proj
    lda pilot_ground
    bne @p_shad
    jsr s3d_get_ground_z
    sta tmp2
    jsr project_3d_fast
@p_shad:
    ldx act_count
    lda proj_sy
    sta act_shad_sy,x
    ldy cam_yaw
    lda pilot_dir
    clc
    adc yaw_to_dir32,y
    and #31
    tay
    lda dir32_pose,y
    sta act_pose,x
    lda dir32_flip,y
    sta act_flip,x
    lda act_sc,x
    asl a
    sta tmp5
    lda walk_anim
    lsr a
    lsr a
    lsr a
    and #$01
    ora tmp5
    clc
    adc #CHR_PILOT_BASE
    sta spr_bank_pilot
    inc act_count
@skip_pilot:

    ; --- Actors 2..4: 3 Roaming 3D Beasts ---
    ldy #$00
@h_loop:
    sty loop_i
    lda en_act,y
    beq @h_next
    lda en_x,y
    sta tmp0
    lda en_y,y
    sta tmp1
    lda en_z,y
    sta tmp2
    jsr project_3d_point
    lda proj_vis
    beq @h_next
    ldx act_count
    lda loop_i
    clc
    adc #$02
    sta act_id,x
    jsr store_actor_proj
    lda proj_sy
    sta act_shad_sy,x
    ldy loop_i
    lda en_dir,y
    ldy cam_yaw
    clc
    adc yaw_to_dir32,y
    and #31
    tay
    lda dir32_pose,y
    sta act_pose,x
    lda dir32_flip,y
    sta act_flip,x
    lda act_sc,x
    asl a
    sta tmp5
    ldy loop_i
    lda en_walk,y
    lsr a
    lsr a
    lsr a
    and #$01
    ora tmp5
    ldx en_type,y
    clc
    adc foe_chr,x
    sta spr_bank_h0,y
    inc act_count
@h_next:
    ldy loop_i
    iny
    cpy #MAX_HOUNDS
    bne @h_loop

    ; --- Z-Sort Actors DESCENDING by act_dep ---
    lda act_count
    cmp #$02
    bcc @draw_actors
    sec
    sbc #$01
    sta tmp5
@s_outer:
    ldx #$00
@s_inner:
    lda act_dep,x
    cmp act_dep+1,x
    bcs @s_noswap
    jsr swap_actors_x
@s_noswap:
    inx
    cpx tmp5
    bcc @s_inner
    dec tmp5
    bne @s_outer

    ; --- Free-Cam Reticle ---
@draw_actors:
    lda cam_free
    beq @no_reticle
    lda frame_lo
    and #$10
    bne @no_reticle
    lda #112
    sta tmp0
    lda #108
    sta tmp1
    lda #TILE_RETICLE
    sta tmp2
    lda #$03
    sta tmp3
    jsr emit_oam_8x16
    lda #136
    sta tmp0
    lda #$43
    sta tmp3
    jsr emit_oam_8x16
    lda #112
    sta tmp0
    lda #132
    sta tmp1
    lda #$83
    sta tmp3
    jsr emit_oam_8x16
    lda #136
    sta tmp0
    lda #$C3
    sta tmp3
    jsr emit_oam_8x16
@no_reticle:

    ; --- Draw Each Z-Sorted 3D Actor ---
    ldx #$00
@a_loop:
    cpx act_count
    bcs @draw_fx
    stx loop_i
    jsr draw_actor_x
    ldx loop_i
    inx
    jmp @a_loop

    ; --- Draw 3D Plasma Projectiles ---
@draw_fx:
    ldx #$00
@b_loop:
    stx loop_i
    lda bul_act,x
    beq @b_next
    lda bul_x,x
    sta tmp0
    lda bul_y,x
    sta tmp1
    lda bul_z,x
    sta tmp2
    jsr project_3d_fast
    lda proj_vis
    beq @b_next
    lda proj_sx
    sec
    sbc #$04
    sta tmp0
    lda proj_sy
    sec
    sbc #$04
    sta tmp1
    lda #TILE_PLASMA
    sta tmp2
    lda #$03
    sta tmp3
    jsr emit_oam_8x16
@b_next:
    ldx loop_i
    inx
    cpx #MAX_BULLETS
    bne @b_loop

    ; --- Enemy shots (hot palette, alternating glow) ---
    ldx #$00
@eb_loop:
    stx loop_i
    lda eb_tmr,x
    beq @eb_next
    lda eb_x,x
    sta tmp0
    lda eb_y,x
    sta tmp1
    lda eb_z,x
    sta tmp2
    jsr project_3d_fast
    lda proj_vis
    beq @eb_next
    lda proj_sx
    sec
    sbc #$04
    sta tmp0
    lda proj_sy
    sec
    sbc #$04
    sta tmp1
    lda #TILE_PLASMA
    sta tmp2
    lda frame_lo
    lsr a
    lsr a
    and #$01
    ora #$02
    sta tmp3
    jsr emit_oam_8x16
@eb_next:
    ldx loop_i
    inx
    cpx #MAX_EBUL
    bne @eb_loop

    ; --- Draw 3D Explosions ---
    ldx #$00
@e_loop:
    stx loop_i
    lda fx_tmr,x
    beq @e_next
    lda fx_x,x
    sta tmp0
    lda fx_y,x
    sta tmp1
    lda fx_z,x
    sta tmp2
    jsr project_3d_fast
    lda proj_vis
    beq @e_next
    lda proj_sx
    sec
    sbc #$04
    sta tmp0
    lda proj_sy
    sec
    sbc #$08
    sta tmp1
    lda fx_tmr,x
    and #$04
    bne @ef1
    lda #TILE_EXPL0
    jmp @ef_set
@ef1:
    lda #TILE_EXPL1
@ef_set:
    sta tmp2
    lda #$02
    sta tmp3
    jsr emit_oam_8x16
@e_next:
    ldx loop_i
    inx
    cpx #MAX_FX
    bne @e_loop

    ; --- Draw Current Room's 3D Treasure Chest ---
    ldx ow_room
    lda room_chest_item,x   ; 0 = this land has no chest
    jeq @draw_drops
    lda room_chest_x,x
    sta tmp0
    lda room_chest_y,x
    sta tmp1
    jsr s3d_get_ground_z
    sta tmp2
    jsr project_3d_fast
    lda proj_vis
    jeq @draw_drops
    lda proj_sx
    sta mul_a
    lda proj_sy
    sta mul_b
    ; check if chest is already opened -> acc_lo = 0 closed, 1 open
    ldx ow_room
    cpx #$08
    beq @ch_r8
    lda chest_flags
    and spr_bit_tbl,x
    jmp @ch_st
@ch_r8:
    lda chest_flags+1
    and #$01
@ch_st:
    beq @ch_closed
    lda #TILE_CHEST_OL
    sta acc_lo
    lda #$00                ; muted palette for empty chest
    sta acc_hi
    jmp @ch_emit
@ch_closed:
    lda #TILE_CHEST_L
    sta acc_lo
    lda #$03                ; bright gold/white palette
    sta acc_hi
@ch_emit:
    ; left 8x16 half
    lda mul_a
    sec
    sbc #$08
    sta tmp0
    lda mul_b
    sec
    sbc #13
    sta tmp1
    lda acc_lo
    sta tmp2
    lda acc_hi
    sta tmp3
    jsr emit_oam_8x16
    ; right 8x16 half
    lda mul_a
    sta tmp0
    lda mul_b
    sec
    sbc #13
    sta tmp1
    lda acc_lo
    clc
    adc #$02
    sta tmp2
    lda acc_hi
    sta tmp3
    jsr emit_oam_8x16
    ; ground shadow
    lda mul_a
    sec
    sbc #$04
    sta tmp0
    lda mul_b
    sec
    sbc #$02
    sta tmp1
    lda #TILE_SHAD_M
    sta tmp2
    lda #$00
    sta tmp3
    jsr emit_oam_8x16
    ; bobbing [A] prompt when Varro is standing next to a closed chest
    lda near_chest
    beq @draw_drops
    lda frame_lo
    lsr a
    lsr a
    lsr a
    and #$03
    cmp #$03
    bne @pb
    lda #$01
@pb:
    sta tmp4
    lda mul_a
    sec
    sbc #$04
    sta tmp0
    lda mul_b
    sec
    sbc #28
    sec
    sbc tmp4
    sta tmp1
    lda #TILE_PROMPT_A
    sta tmp2
    lda #$03
    sta tmp3
    jsr emit_oam_8x16

    ; --- Draw Active Enemy Loot Drops ---
@draw_drops:
    ldx #$00
@d_loop:
    stx loop_i
    lda drop_act,x
    beq @d_next
    sta acc_lo              ; item kind 1..3
    lda drop_x,x
    sta tmp0
    lda drop_y,x
    sta tmp1
    lda drop_z,x
    sta tmp2
    jsr project_3d_fast
    lda proj_vis
    beq @d_next
    lda proj_sx
    sta mul_a
    lda proj_sy
    sta mul_b
    ; bobbing offset 0..2
    lda frame_lo
    lsr a
    lsr a
    lsr a
    clc
    adc loop_i
    and #$03
    cmp #$03
    bne @db
    lda #$01
@db:
    sta tmp4
    lda mul_a
    sec
    sbc #$04
    sta tmp0
    lda mul_b
    sec
    sbc #10
    sec
    sbc tmp4
    sta tmp1
    ldy acc_lo
    lda drop_tile_tbl-1,y
    sta tmp2
    lda drop_pal_tbl-1,y
    sta tmp3
    jsr emit_oam_8x16
    ; drop shadow
    lda mul_a
    sec
    sbc #$04
    sta tmp0
    lda mul_b
    sec
    sbc #$02
    sta tmp1
    lda #TILE_SHAD_S
    sta tmp2
    lda #$00
    sta tmp3
    jsr emit_oam_8x16
@d_next:
    ldx loop_i
    inx
    cpx #MAX_DROPS
    bne @d_loop

    ; --- Draw 3D Cross-Screen Resonance Compass Trail toward Next Undefeated Colossus! ---
    lda compass_tmr
    jeq @done_spr
    ; Pick target (mul_a=tx, mul_b=ty): either current room's Vault or cardinal pass toward next Boss room!
    jsr calc_compass_target_3d
    lda #$01
    sta loop_i
@c_loop:
    lda ow_mode
    bne @c_pil
    lda mech_x
    sta tmp0
    lda mech_y
    sta tmp1
    jmp @c_int
@c_pil:
    lda pilot_x
    sta tmp0
    lda pilot_y
    sta tmp1
@c_int:
    lda loop_i
    cmp #$02
    beq @c_mid
    bcs @c_far
    ; 1/4 toward target (mul_a, mul_b)
    lda tmp0
    clc
    adc mul_a
    ror a
    clc
    adc tmp0
    ror a
    sta tmp0
    lda tmp1
    clc
    adc mul_b
    ror a
    clc
    adc tmp1
    ror a
    sta tmp1
    jmp @c_proj
@c_mid:
    lda tmp0
    clc
    adc mul_a
    ror a
    sta tmp0
    lda tmp1
    clc
    adc mul_b
    ror a
    sta tmp1
    jmp @c_proj
@c_far:
    lda tmp0
    clc
    adc mul_a
    ror a
    clc
    adc mul_a
    ror a
    sta tmp0
    lda tmp1
    clc
    adc mul_b
    ror a
    clc
    adc mul_b
    ror a
    sta tmp1
@c_proj:
    lda #22
    sta tmp2
    jsr project_3d_fast
    lda proj_vis
    beq @c_next
    lda proj_sx
    sec
    sbc #$04
    sta tmp0
    lda proj_sy
    sec
    sbc #$04
    sta tmp1
    lda #TILE_COMPASS
    sta tmp2
    lda #$03
    sta tmp3
    jsr emit_oam_8x16
@c_next:
    inc loop_i
    lda loop_i
    cmp #$04
    jne @c_loop

@done_spr:
    rts

; Compass target (mul_a=wx, mul_b=wy): this room's vault if its champion
; still holds it, else the pass toward the nearest land whose champion does
; (the throne once the gate is open).
calc_compass_target_3d:
    ldx ow_room
    jsr champ_waiting
    bne @other
    ldx ow_room
    lda room_vault_wx,x
    sta mul_a
    lda room_vault_wy,x
    sta mul_b
    rts
@other:
    ; nearest waiting land by grid distance
    lda #$FF
    sta tmp5            ; best distance
    sta tmp4            ; best room
    ldx #8
@scan:
    stx tmp7
    jsr champ_waiting
    bne @nx
    ldx tmp7
    jsr room_dist
    cmp tmp5
    bcs @nx
    sta tmp5
    stx tmp4
@nx:
    ldx tmp7
    dex
    bpl @scan
    lda tmp4
    bpl @got
    lda #HUB_ROOM       ; nothing left: the throne
@got:
    cmp ow_room
    bne @pass
    tax
    lda room_vault_wx,x
    sta mul_a
    lda room_vault_wy,x
    sta mul_b
    rts
@pass:
    ; Point toward the pass leading from ow_room to the target room
    tax
    lda room_grid_x,x
    sta tmp5            ; target gx (0..2)
    lda room_grid_y,x
    sta tmp6            ; target gy (0..2)
    ldx ow_room
    lda room_grid_x,x
    cmp tmp5
    beq @chk_gy
    bcc @go_e
    lda #16             ; West pass
    sta mul_a
    lda #128
    sta mul_b
    rts
@go_e:
    lda #240            ; East pass
    sta mul_a
    lda #128
    sta mul_b
    rts
@chk_gy:
    lda room_grid_y,x
    cmp tmp6
    bcc @go_s
    lda #128            ; North pass
    sta mul_a
    lda #20
    sta mul_b
    rts
@go_s:
    lda #128            ; South pass
    sta mul_a
    lda #236
    sta mul_b
    rts

; X = room -> Z set if its champion waits there (the throne only once open)
champ_waiting:
    lda champ_st,x
    bne @no
    cpx #HUB_ROOM
    bne @yes
    jsr ow_gate_open
    beq @no
@yes:
    lda #$00
    rts
@no:
    lda #$01
    rts

; X = room -> A = grid distance to ow_room. Preserves X.
room_dist:
    ldy ow_room
    lda room_grid_x,x
    sec
    sbc room_grid_x,y
    bcs @px
    eor #$FF
    adc #$01
@px:
    sta tmp6
    lda room_grid_y,x
    sec
    sbc room_grid_y,y
    bcs @py
    eor #$FF
    adc #$01
@py:
    clc
    adc tmp6
    rts

room_grid_x:     .byte 0, 1, 2, 0, 1, 2, 0, 1, 2
room_grid_y:     .byte 0, 0, 0, 1, 1, 1, 2, 2, 2
spr_bit_tbl:     .byte $01,$02,$04,$08,$10,$20,$40,$80
drop_tile_tbl:   .byte TILE_DROP_POT, TILE_DROP_HEAL, TILE_DROP_HPUP, TILE_DROP_SHLD
drop_pal_tbl:    .byte $00, $03, $01, $03

store_actor_proj:
    lda proj_dep
    sta act_dep,x
    lda proj_sx
    sta act_sx,x
    lda proj_sy
    sta act_sy,x
    lda proj_u_lo
    sta act_u_lo,x
    lda proj_u_hi
    sta act_u_hi,x
    lda proj_v_lo
    sta act_v_lo,x
    lda proj_v_hi
    sta act_v_hi,x
    lda proj_b_lo
    sta act_b_lo,x
    lda proj_b_hi
    sta act_b_hi,x
    jsr calc_sprite_scale
    sta act_sc,x
    rts

swap_actors_x:
    .macro SWAP_ARR arr
        lda arr,x
        ldy arr+1,x
        sta arr+1,x
        tya
        sta arr,x
    .endmacro
    SWAP_ARR act_id
    SWAP_ARR act_dep
    SWAP_ARR act_sx
    SWAP_ARR act_sy
    SWAP_ARR act_u_lo
    SWAP_ARR act_u_hi
    SWAP_ARR act_v_lo
    SWAP_ARR act_v_hi
    SWAP_ARR act_sc
    SWAP_ARR act_pose
    SWAP_ARR act_flip
    SWAP_ARR act_shad_sy
    SWAP_ARR act_b_lo
    SWAP_ARR act_b_hi
    rts

draw_actor_x:
    lda act_id,x
    cmp #$02
    bcs @foe
    tay
    cpy ow_mode         ; the controlled character blinks after taking a hit
    bne @solid
    lda invuln_tmr
    and #$04
    beq @solid
    rts
@solid:
    tya
    beq @draw_mech
    jmp @draw_pilot
@foe:
    jmp @draw_hound

@draw_mech:
    lda act_pose,x
    asl a
    asl a
    sta tmp4
    asl a
    clc
    adc tmp4            ; pose * 12
    sta acc_lo
    lda #$00
    ldy act_flip,x
    beq @m_nf
    ora #$40
@m_nf:
    sta acc_hi
    lda #$03
    sta mul_a
    lda #12
    sta mul_b
    jmp draw_grid_actor

@draw_pilot:
    lda act_pose,x
    asl a
    asl a
    asl a
    clc
    adc #$40
    sta acc_lo
    lda #$01
    ldy act_flip,x
    beq @p_nf
    ora #$40
@p_nf:
    sta acc_hi
    lda #$02
    sta mul_a
    lda #8
    sta mul_b
    jmp draw_grid_actor

@draw_hound:
    sec
    sbc #$02
    tay
    lda en_hit,y
    beq @h_np
    lda #$03
    jmp @h_ps
@h_np:
    lda #$02
@h_ps:
    ldx loop_i
    ldy act_flip,x
    beq @h_nf
    ora #$40
@h_nf:
    sta acc_hi
    lda act_id,x
    sec
    sbc #$02
    tay
    lda hound_tile_base,y
    sta tmp4
    lda act_pose,x
    asl a
    asl a
    asl a
    clc
    adc tmp4
    sta acc_lo
    lda #$02
    sta mul_a
    lda #8
    sta mul_b
    lda en_st,y
    cmp #ST_ALERT
    bne @no_ex
    ; "!" pops above its head
    lda act_sx,x
    sec
    sbc #$04
    sta tmp0
    lda act_sy,x
    sec
    sbc #36
    sta tmp1
    lda #TILE_ALERT
    sta tmp2
    lda #$03
    sta tmp3
    jsr emit_oam_8x16
@no_ex:
    jmp draw_grid_actor

hound_tile_base:
    .byte $80, $C0, $01

draw_grid_actor:
    lda #$00
    sta tmp4            ; r = 0..1
@r_lp:
    ldx loop_i
    ldy tmp4
    beq @dv_top
    lda #$06
    jmp @dv_sub
@dv_top:
    lda #22
@dv_sub:
    sta tmp5
    lda act_v_lo,x
    sec
    sbc tmp5
    sta ptr2
    lda act_v_hi,x
    sbc #$00
    sta ptr2+1

    lda #$00
    sta tmp3
@c_lp:
    ; test this 8x16 sprite on its own, at its centre
    ldx loop_i
    lda tmp3
    asl a
    asl a
    asl a
    clc
    adc #$04
    sec
    sbc mul_b           ; column centre relative to the actor: c*8 + 4 - half width
    sta tmp5
    lda #$00
    sbc #$00            ; sign extend (borrow -> $FF)
    sta tmp7
    lda act_u_lo,x
    clc
    adc tmp5
    sta ptr1
    lda act_u_hi,x
    adc tmp7
    sta ptr1+1
    lda tmp3
    pha
    lda tmp4
    pha
    jsr check_point_occluded
    tay
    pla
    sta tmp4
    pla
    sta tmp3
    tya
    bne @next_col

    ldx loop_i
    lda acc_hi
    and #$40
    beq @no_hf
    lda mul_a
    sec
    sbc #$01
    sec
    sbc tmp3
    jmp @got_sc
@no_hf:
    lda tmp3
@got_sc:
    ldy tmp4
    beq @r0_t
    clc
    adc mul_a
@r0_t:
    asl a
    clc
    adc acc_lo
    sta tmp2

    lda tmp3
    asl a
    asl a
    asl a
    clc
    adc act_sx,x
    sec
    sbc mul_b
    sta tmp0

    lda act_sy,x
    sec
    sbc #30
    ldy tmp4
    beq @r0_y
    clc
    adc #16
@r0_y:
    sta tmp1

    lda tmp3
    pha
    lda acc_hi
    sta tmp3
    jsr emit_oam_8x16
    pla
    sta tmp3
@next_col:
    inc tmp3
    lda tmp3
    cmp mul_a
    jne @c_lp
    inc tmp4
    lda tmp4
    cmp #$02
    jeq @emit_shadow
    jmp @r_lp

@emit_shadow:
    ldx loop_i          ; no shadow when the feet are behind something
    lda act_u_lo,x
    sta ptr1
    lda act_u_hi,x
    sta ptr1+1
    lda act_v_lo,x
    sec
    sbc #$02
    sta ptr2
    lda act_v_hi,x
    sbc #$00
    sta ptr2+1
    jsr check_point_occluded
    beq @shadow_vis
    rts
@shadow_vis:
    ldx loop_i
    lda act_sx,x
    sec
    sbc #$04
    sta tmp0
    lda act_shad_sy,x
    sec
    sbc #$02
    sta tmp1
    lda #TILE_SHAD_S
    ldy act_id,x
    bne @sh_ok
    lda #TILE_SHAD_M
@sh_ok:
    sta tmp2
    lda #$00
    sta tmp3
    jmp emit_oam_8x16
