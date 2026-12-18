; =====================================================================
; COLOSSUS ZERO 3D — Overworld Enemies
;
; 18 individuals (2 native to each of 9 biomes) live in a persistent roster:
; w_room = where each one is now, w_hp = its health. Dead stays dead until a
; new quest. Up to 3 can share a room (so there is always space for a visitor
; to wander into); those in the player's room get a live slot (en_*).
;
;   PATROL -> (sees player: flash + "!") ALERT -> CHASE -> WINDUP (flash)
;          -> LUNGE or fire -> RECOVER -> CHASE ... -> loses player -> PATROL
;
; Patrols walk out through the passes into neighbouring rooms, others wander in,
; and something that was hunting you may follow you through the pass.
; ow_calm suppresses sight and contact damage (room entry, after a boss).
;
; Fixed bank. Expects BANK06 at $8000 and BANK_OW_ASSETS at $A000.
; =====================================================================

ST_PATROL   = 0
ST_IDLE     = 1         ; patrol pause: stop and look around
ST_ALERT    = 2
ST_CHASE    = 3
ST_WINDUP   = 4
ST_LUNGE    = 5
ST_RECOVER  = 6

CALM_ENTER  = 15        ; units of 4 frames
CALM_START  = 45
CALM_BOSS   = 120       ; 8 seconds to get clear of the vault
NEAR_ENTER  = 56        ; keep spawns at least this far from the player
NEAR_BOSS   = 96

.segment "CODE2"

; --- Species, indexed by home room 0..8 ---
;                    Crab Stalk Scorp Drone Hound Golem Walkr Tank Medusa
foe_hp:        .byte   4,   3,   3,   2,   3,   5,   3,   6,   3
foe_sight:     .byte  64,  68,  76,  84,  72,  64,  84,  92,  76
foe_walk:      .byte   2,   2,   3,   3,   3,   2,   2,   2,   3  ; ~0.12 px/frame each
foe_run:       .byte   3,   5,   4,   4,   6,   3,   3,   2,   6
foe_shots:     .byte   1,   0,   1,   1,   0,   2,   3,   1,   0  ; 0 = lunges instead
foe_shot_spd:  .byte  10,   0,  15,  13,   0,  11,  13,  15,   0
foe_power:     .byte   1,   1,   1,   1,   1,   1,   1,   2,   1
foe_cool:      .byte  80,  40,  70,  64,  36,  90,  96, 110,  44
foe_chr:                        ; minus 2: the renderer adds size*2 (2..8) + walk frame
    .byte CHR_FOE_0 - 2, CHR_FOE_1 - 2, CHR_FOE_2 - 2, CHR_FOE_3 - 2, CHR_FOE_4 - 2
    .byte CHR_FOE_5 - 2, CHR_FOE_6 - 2, CHR_FOE_7 - 2, CHR_FOE_8 - 2

; room * 4 + edge (0=N 1=E 2=S 3=W) -> neighbouring room, $FF = none
foe_next_room:
    .byte $FF,1,3,$FF,  $FF,2,4,0,  $FF,$FF,5,1
    .byte 0,4,6,$FF,    1,5,7,3,    2,$FF,8,4
    .byte 3,7,$FF,$FF,  4,8,$FF,6,  5,$FF,$FF,7
; where something walking in through each edge appears, and its heading
foe_edge_x:    .byte 128, 238, 128,  16
foe_edge_y:    .byte  28, 136, 226, 136
foe_edge_dir:  .byte   0,  24,  16,   8
foe_opposite:  .byte   2,   3,   0,   1
foe_aim_thr:   .byte  25,  78, 137, 210  ; tan(5.6, 16.9, 28.1, 39.4 deg) * 256

; ---------------------------------------------------------------------
; New quest: everyone home and healthy
; ---------------------------------------------------------------------
foes_reset:
    ldx #(NUM_FOES - 1)
@lp:
    ldy foe_home,x
    tya
    sta w_room,x
    lda foe_hp,y
    sta w_hp,x
    dex
    bpl @lp
    lda #$00
    sta arr_tmr
    lda #CALM_START
    sta ow_calm
    lda #NEAR_BOSS
    sta ow_near
    rts
foe_home:
.repeat NUM_FOES, i
    .byte i / 2
.endrepeat

; Z clear (A = 1) once all eight lands around the hub are resolved.
; Lives in the fixed bank: the sprite bank's compass needs it too.
ow_gate_open:
    ldx #8
@l:
    cpx #HUB_ROOM
    beq @n
    lda champ_st,x
    beq @shut
@n:
    dex
    bpl @l
    lda #$01
    rts
@shut:
    lda #$00
    rts

; A = room -> A = number living there. Preserves X.
foes_in_room:
    sta en_t0
    lda #$00
    sta en_t1
    ldy #(NUM_FOES - 1)
@lp:
    lda w_hp,y
    beq @nx
    lda w_room,y
    cmp en_t0
    bne @nx
    inc en_t1
@nx:
    dey
    bpl @lp
    lda en_t1
    rts

; ---------------------------------------------------------------------
; Room load: give every foe living here a slot, away from the player
; ---------------------------------------------------------------------
foes_enter_room:
    jsr foe_get_player
    lda #$00
    sta player_dead
    ldx #(MAX_EBUL - 1)
@cb:
    sta eb_tmr,x
    dex
    bpl @cb
    ldx #(MAX_ENEMIES - 1)
@cs:
    sta en_act,x
    dex
    bpl @cs
    lda ow_calm
    bne @calm
    lda #CALM_ENTER
    sta ow_calm
@calm:
    ldx #$00
    ldy #$00
@lp:
    lda w_hp,y
    beq @nx
    lda w_room,y
    cmp ow_room
    bne @nx
    cpx #MAX_ENEMIES
    bcs @done
    cpy arr_id          ; still walking here: foes_arrivals will bring it in
    bne @now
    lda arr_tmr
    bne @nx
@now:
    tya
    pha
    jsr foe_place
    pla
    tay
    inx
@nx:
    iny
    cpy #NUM_FOES
    bne @lp
@done:
    lda #NEAR_ENTER
    sta ow_near
    rts

; Put roster entry Y into slot X at its post, or at a far pass if that is too close
foe_place:
    tya
    sta en_id,x
    stx en_slot
    txa
    sta en_t2
    lda ow_room
    asl a
    adc ow_room
    adc en_t2
    tay
    lda room_en_x,y
    sta en_x,x
    lda room_en_y,y
    sta en_y,x
    txa                 ; no two start out in step
    asl a
    asl a
    asl a
    adc rng_lo
    and #$18
    sta en_dir,x
    jsr foe_init_slot
    jsr foe_range
    cmp ow_near
    bcs @ok
    lda #$04            ; try all four passes, each slot starting at a different one
    sta en_t3
    lda en_slot
    sta en_t2
@edge:
    lda ow_room
    asl a
    asl a
    ora en_t2
    tay
    lda foe_next_room,y
    bmi @nx
    ldy en_t2
    ldx en_slot
    lda foe_edge_x,y
    sta en_x,x
    lda foe_edge_y,y
    sta en_y,x
    lda foe_edge_dir,y
    sta en_dir,x
    jsr foe_range
    cmp #90
    bcs @ok
@nx:
    lda en_t2
    clc
    adc #$01
    and #$03
    sta en_t2
    dec en_t3
    bne @edge
@ok:
    ldx en_slot
    lda en_x,x
    sta tmp0
    lda en_y,x
    sta tmp1
    jsr safe_spot
    ldx en_slot
    lda tmp0
    sta en_x,x
    lda tmp1
    sta en_y,x
    jmp foe_snap_z

foe_init_slot:          ; X = slot, en_id set
    ldy en_id,x
    lda foe_home,y
    sta en_type,x
    lda w_hp,y
    sta en_hp,x
    lda #$01
    sta en_act,x
    lda #ST_PATROL
    sta en_st,x
    sta en_hit,x
    sta en_walk,x
    sta en_xs,x
    sta en_ys,x
    txa
    lsr a
    ror a
    ror a
    eor rng_hi
    ora #$60            ; first leg: 96..255 frames
    sta en_tmr,x
    rts

foe_snap_z:
    ldx en_slot
    lda en_x,x
    sta tmp0
    lda en_y,x
    sta tmp1
    jsr ow3d_get_ground_z
    ldx en_slot
    sta en_z,x
    rts

foe_get_player:
    lda ow_mode
    bne @p
    lda mech_x
    sta pl_wx
    lda mech_y
    sta pl_wy
    lda mech_z
    sta pl_wz
    rts
@p:
    lda pilot_x
    sta pl_wx
    lda pilot_y
    sta pl_wy
    lda pilot_z
    sta pl_wz
    rts

; ---------------------------------------------------------------------
; Slot en_slot -> en_adx/en_ady = |player - foe|, en_sgn bit7 = player is at
; smaller x, bit6 = smaller y. Returns A = distance (max + min/2, capped).
; ---------------------------------------------------------------------
foe_range:
    ldx en_slot
    lda #$00
    sta en_sgn
    lda pl_wx
    sec
    sbc en_x,x
    bcs @xp
    eor #$FF
    adc #$01
    ldy #$80
    sty en_sgn
@xp:
    sta en_adx
    lda pl_wy
    sec
    sbc en_y,x
    bcs @yp
    eor #$FF
    adc #$01
    tay
    lda en_sgn
    ora #$40
    sta en_sgn
    tya
@yp:
    sta en_ady
    cmp en_adx
    bcs @ymax
    lsr a
    clc
    adc en_adx
    bcc @r
    lda #$FF
@r:
    rts
@ymax:
    lda en_adx
    lsr a
    clc
    adc en_ady
    bcc @r
    lda #$FF
    rts

; Heading (0..31, 0 = +y, 8 = +x) from the last foe_range to the player
foe_aim:
    lda en_adx
    cmp en_ady
    bcs @xmaj
    sta en_t0           ; minor
    lda en_ady
    jmp @sub
@xmaj:
    lda en_ady
    sta en_t0
    lda en_adx
@sub:
    sta MMC5_MUL_A      ; major * tan(threshold) / 256 vs minor
    ldy #$00
@t:
    lda foe_aim_thr,y
    sta MMC5_MUL_B
    lda MMC5_MUL_B
    cmp en_t0
    bcs @got
    iny
    cpy #$04
    bne @t
@got:
    sty en_t0           ; 0..4 steps off the major axis
    lda en_adx
    cmp en_ady
    tya
    bcc @oct
    lda #$08
    sec
    sbc en_t0
@oct:
    bit en_sgn
    bvc @yp
    sta en_t0
    lda #16
    sec
    sbc en_t0
@yp:
    bit en_sgn
    bpl @xp
    eor #$FF
    clc
    adc #33
@xp:
    and #31
    rts

; Can this foe see the player? Uses the last foe_range. C=1 yes.
foe_sees:
    ldx en_slot
    ldy en_type,x
    lda foe_sight,y
    sta en_t3
    lda en_dist
    cmp en_t3
    bcs @no
    lsr en_t3           ; within half range it hears you, whatever it faces
    cmp en_t3
    bcc @los
    jsr foe_aim
    ldx en_slot
    sec
    sbc en_dir,x
    clc
    adc #$08
    and #31
    cmp #17             ; 180-degree field of view
    bcs @no
@los:                   ; solid terrain at 1/4, 1/2 or 3/4 of the way blocks sight
    ldx en_slot
    lda en_x,x
    clc
    adc pl_wx
    ror a
    sta en_t0
    lda en_y,x
    clc
    adc pl_wy
    ror a
    sta en_t1
    jsr @mid
    beq @no
    lda en_x,x
    clc
    adc en_t0
    ror a
    sta tmp0
    lda en_y,x
    clc
    adc en_t1
    ror a
    jsr @sample
    beq @no
    lda pl_wx
    clc
    adc en_t0
    ror a
    sta tmp0
    lda pl_wy
    clc
    adc en_t1
    ror a
    jsr @sample
    beq @no
    sec
    rts
@no:
    clc
    rts
@mid:
    lda en_t0
    sta tmp0
    lda en_t1
@sample:
    sta tmp1
    jsr ow3d_get_col
    cmp #$01
    rts

; A = signed table component, Y = speed -> en_vl/en_vh = signed 8.8 velocity
foe_vel:
    sty MMC5_MUL_B
    tay
    bpl @p
    eor #$FF
    clc
    adc #$01
@p:
    sta MMC5_MUL_A
    lda MMC5_MUL_A
    sta en_vl
    lda MMC5_MUL_B
    lsr a
    ror en_vl
    lsr a
    ror en_vl
    sta en_vh
    tya
    bpl @r
    lda #$00
    sec
    sbc en_vl
    sta en_vl
    lda #$00
    sbc en_vh
    sta en_vh
@r:
    rts

; Walk along en_dir at speed A. C=1 if an axis was blocked.
foe_move:
    sta en_spd
    lda #$00
    sta en_blk
    sta en_cell
    ldx en_slot
    inc en_walk,x
    lda en_z,x
    sta tmp2
    lda #$00
    sta tmp3
    ldy en_dir,x
    lda sin32_tbl,y
    ldy en_spd
    jsr foe_vel
    lda en_xs,x
    clc
    adc en_vl
    sta en_t0
    lda en_x,x
    adc en_vh
    sta tmp0
    eor en_x,x          ; same 8-unit terrain cell: nothing can have changed
    and #$F8
    beq @xfree
    inc en_cell
    lda en_y,x
    sta tmp1
    jsr ow3d_can_stand
    ldx en_slot
    tay
    bne @bx
@xfree:
    lda tmp0
    sta en_x,x
    lda en_t0
    sta en_xs,x
    jmp @y
@bx:
    inc en_blk
@y:
    ldy en_dir,x
    lda cos32_tbl,y
    ldy en_spd
    jsr foe_vel
    lda en_ys,x
    clc
    adc en_vl
    sta en_t0
    lda en_y,x
    adc en_vh
    sta tmp1
    eor en_y,x
    and #$F8
    beq @yfree
    inc en_cell
    lda en_x,x
    sta tmp0
    jsr ow3d_can_stand
    ldx en_slot
    tay
    bne @by
@yfree:
    lda tmp1
    sta en_y,x
    lda en_t0
    sta en_ys,x
    jmp @z
@by:
    inc en_blk
@z:
    lda en_cell
    beq @flat
    jsr foe_snap_z
@flat:
    lda en_blk
    cmp #$01
    rts

; ---------------------------------------------------------------------
; PER-FRAME UPDATE
; ---------------------------------------------------------------------
foes_update:
    jsr foe_get_player
    lda frame_lo
    and #$03
    bne @nocalm
    lda ow_calm
    beq @nocalm
    dec ow_calm
@nocalm:
    jsr foes_wander
    jsr foes_arrivals
    ldx #$00
@lp:
    stx en_slot
    lda en_act,x
    beq @nx
    lda en_hit,x
    beq @nh
    dec en_hit,x
@nh:
    jsr foe_range
    sta en_dist
    jsr foe_think
    jsr foe_touch
@nx:
    ldx en_slot
    inx
    cpx #MAX_ENEMIES
    bne @lp
    jmp foe_bullets_update

foe_think:
    ldx en_slot
    lda en_st,x
    asl a
    tay
    lda foe_states+1,y
    pha
    lda foe_states,y
    pha
    rts
foe_states:
    .word foe_patrol-1, foe_idle-1, foe_alert-1, foe_chase-1
    .word foe_windup-1, foe_lunge-1, foe_recover-1

; Sight check, staggered: each slot looks every 4th frame. C=1 spotted.
foe_look:
    lda ow_calm
    bne @no
    txa
    eor frame_lo
    and #$03
    bne @no
    jmp foe_sees
@no:
    clc
    rts

foe_patrol:
    jsr foe_look
    bcs foe_spot
    ldx en_slot
    dec en_tmr,x
    beq @pause
    ldy en_type,x
    lda foe_walk,y
    jsr foe_move
    bcs @turn
    jmp foe_try_leave
@turn:                  ; wall: square off along the patrol circuit
    lda en_dir,x
    clc
    adc #$08
    and #$18
    sta en_dir,x
    rts
@pause:
    lda #ST_IDLE
    sta en_st,x
    lda #48
    sta en_tmr,x
    rts

foe_idle:
    jsr foe_look
    bcs foe_spot
    ldx en_slot
    dec en_tmr,x
    beq @go
    lda en_tmr,x
    cmp #24
    bne @r
    lda en_dir,x        ; glance to one side...
    clc
    adc #$08
    jmp @set
@go:
    lda rng_lo          ; ...then usually carry on round the circuit
    ora #$70
    sta en_tmr,x
    lda #ST_PATROL
    sta en_st,x
    lda rng_hi
    and #$07
    bne @r
    lda en_dir,x
    clc
    adc #$10
@set:
    and #$18
    sta en_dir,x
@r:
    rts

; It has seen you: face the player, flash, "!"
foe_spot:
    jsr foe_aim
    ldx en_slot
    sta en_dir,x
    lda #ST_ALERT
    sta en_st,x
    lda #36
    sta en_tmr,x
    lda #SFX_EJECT
    jmp call_audio_play_sfx

foe_flash:              ; gold flash, toggling every 4 frames
    lda en_tmr,x
    and #$04
    beq @r
    lda #$02
    sta en_hit,x
@r:
    rts

foe_alert:
    jsr foe_flash
    dec en_tmr,x
    bne foe_rts
    lda #20
foe_to_chase:           ; A = frames before the first/next attack
    sta en_tmr,x
    lda #ST_CHASE
    sta en_st,x
foe_rts:
    rts

foe_chase:
    ldy en_type,x
    lda foe_sight,y
    clc
    adc #48
    cmp en_dist
    bcc foe_lost
    lda en_tmr,x
    beq @ready
    dec en_tmr,x
@ready:
    txa                 ; re-aim every 8th frame
    eor frame_lo
    and #$07
    bne @noaim
    jsr foe_aim
    ldx en_slot
    sta en_dir,x
@noaim:
    ldy en_type,x
    lda foe_shots,y
    beq @melee
    ; shooters: close in, then stand off and fire
    lda en_tmr,x
    bne @sh_move
    lda en_dist
    cmp foe_sight,y
    bcs @sh_move
    txa                 ; take turns with the sight test
    eor frame_lo
    and #$03
    bne @sh_move
    jsr foe_sees        ; no shooting through cliffs
    ldx en_slot
    bcs @attack
    ldy en_type,x
@sh_move:
    lda en_dist
    cmp #44
    bcc foe_rts
    jmp foe_run_on
@melee:
    lda en_dist
    cmp #42
    bcs @run
    lda en_tmr,x
    beq @attack
@run:
    lda en_dist
    cmp #14
    bcc foe_rts
    jmp foe_run_on
@attack:
    jsr foe_may_strike
    bcc foe_rts
    jsr foe_aim
    ldx en_slot
    sta en_dir,x
    ldy en_type,x
    lda foe_shots,y
    sta en_cnt,x
    lda #24
foe_to_windup:
    sta en_tmr,x
    lda #ST_WINDUP
    sta en_st,x
    rts
foe_lost:
    lda #ST_IDLE
    sta en_st,x
    lda #48
    sta en_tmr,x
    rts

; Run at the player, but swing round a packmate in the way instead of overlapping
foe_run_on:
    ldx en_slot
    beq @go
    ldy en_slot
@lp:
    dey
    bmi @go
    lda en_act,y
    beq @lp
    lda en_x,x
    sec
    sbc en_x,y
    clc
    adc #13
    cmp #27
    bcs @lp
    lda en_y,x
    sec
    sbc en_y,y
    clc
    adc #13
    cmp #27
    bcs @lp
    txa                 ; slot 1 peels off one way, slot 2 the other
    lsr a
    lda #$06
    bcs @t
    lda #($100 - 6)
@t:
    clc
    adc en_dir,x
    and #31
    sta en_dir,x
@go:
    ldy en_type,x
    lda foe_run,y
    jmp foe_move

; One attacker at a time; the rest of the pack circles. C=1 clear to strike.
foe_may_strike:
    ldx #(MAX_ENEMIES - 1)
@lp:
    lda en_act,x
    beq @nx
    lda en_st,x
    cmp #ST_WINDUP
    beq @no
    cmp #ST_LUNGE
    beq @no
@nx:
    dex
    bpl @lp
    ldx en_slot
    sec
    rts
@no:
    ldx en_slot
    clc
    rts

foe_windup:             ; telegraph: stand still and flash
    jsr foe_flash
    dec en_tmr,x
    bne foe_rts2
    lda en_cnt,x
    beq @lunge
    jsr foe_shoot
    ldx en_slot
    dec en_cnt,x
    beq @rest
    lda #12             ; next shot of the burst
    jmp foe_to_windup
@lunge:
    lda #ST_LUNGE
    sta en_st,x
    lda #22
    sta en_tmr,x
    lda #SFX_DASH
    jmp call_audio_play_sfx
@rest:
foe_to_recover:
    lda #ST_RECOVER
    sta en_st,x
    lda #30
    sta en_tmr,x
foe_rts2:
    rts

foe_lunge:
    dec en_tmr,x
    beq foe_to_recover
    lda #14             ; 1.6 px/frame, heading locked in: sidestep it
    jsr foe_move
    bcs foe_to_recover
    rts

foe_recover:
    dec en_tmr,x
    bne foe_rts2
    ldy en_type,x
    lda foe_cool,y
    jmp foe_to_chase

; ---------------------------------------------------------------------
; Contact damage and shots
; ---------------------------------------------------------------------
foe_touch:
    lda ow_calm
    bne foe_rts2
    jsr foe_range       ; it may have moved
    lda en_adx
    cmp #11
    bcs foe_rts2
    lda en_ady
    cmp #11
    bcs foe_rts2
    ldx en_slot
    lda en_z,x          ; jump clean over it
    clc
    adc #12
    cmp pl_wz
    bcc foe_rts2
    ; contact: a Legion handler drags Varro into a skirmish
    lda invuln_tmr
    bne foe_rts2
    ldx en_slot
    lda en_id,x
    sta skirm_foe
    rts

foe_shoot:
    ldy #(MAX_EBUL - 1)
@f:
    lda eb_tmr,y
    beq @got
    dey
    bpl @f
    rts
@got:
    sty en_t2
    ldx en_slot
    lda en_x,x
    sta eb_x,y
    lda en_y,x
    sta eb_y,y
    lda en_z,x
    clc
    adc #$08
    sta eb_z,y
    lda #$80
    sta eb_xs,y
    sta eb_ys,y
    lda #100
    sta eb_tmr,y
    lda en_type,x
    tax
    lda foe_power,x
    sta eb_pow,y
    lda foe_shot_spd,x
    sta en_spd
    ; later shots of a burst track the player
    jsr foe_range
    jsr foe_aim
    ldx en_slot
    sta en_dir,x
    tax
    lda sin32_tbl,x
    ldy en_spd
    jsr foe_vel
    ldy en_t2
    lda en_vl
    sta eb_vxl,y
    lda en_vh
    sta eb_vxh,y
    lda cos32_tbl,x
    ldy en_spd
    jsr foe_vel
    ldy en_t2
    lda en_vl
    sta eb_vyl,y
    lda en_vh
    sta eb_vyh,y
    lda #SFX_SHOT
    jmp call_audio_play_sfx

foe_bullets_update:
    ldx #(MAX_EBUL - 1)
@lp:
    lda eb_tmr,x
    jeq @nx
    dec eb_tmr,x
    jeq @nx
    lda eb_xs,x
    clc
    adc eb_vxl,x
    sta eb_xs,x
    lda eb_x,x
    sta en_t0
    adc eb_vxh,x
    sta eb_x,x
    sta tmp0
    eor en_t0
    sta en_t0
    lda eb_ys,x
    clc
    adc eb_vyl,x
    sta eb_ys,x
    lda eb_y,x
    sta en_t1
    adc eb_vyh,x
    sta eb_y,x
    sta tmp1
    eor en_t1
    ora en_t0
    and #$F8
    beq @same_cell
    lda tmp1
    cmp #20
    bcc @kill
    cmp #236
    bcs @kill
    lda tmp0
    cmp #14
    bcc @kill
    cmp #242
    bcs @kill
    jsr ow3d_get_col
    cmp #$01
    beq @kill
@same_cell:
    lda pl_wx
    sec
    sbc tmp0
    clc
    adc #8
    cmp #17
    bcs @nx
    lda pl_wy
    sec
    sbc tmp1
    clc
    adc #8
    cmp #17
    bcs @nx
    lda eb_z,x          ; shots fly low: jump them
    clc
    adc #$02
    cmp pl_wz
    bcc @nx
    lda eb_pow,x
    jsr hurt_player
@kill:
    lda #$00
    sta eb_tmr,x
@nx:
    dex
    jpl @lp
    rts

; A = damage to whoever is being controlled. Preserves X.
hurt_player:
    ldy invuln_tmr
    bne @r
    ldy player_dead
    bne @r
    sta en_t3
    lda #72
    sta invuln_tmr
    lda #$01
    sta hud_dirty
    lda v_shield            ; a shield charge stops the whole hit
    beq @bare
    dec v_shield
    txa
    pha
    lda #SFX_SHIELD
    jsr call_audio_play_sfx
    pla
    tax
    rts
@bare:
    ; every shot chips OW_HIT_HP x power off Varro's health
    lda #$00
    ldy en_t3
@m:
    clc
    adc #OW_HIT_HP
    dey
    bne @m
    sta en_t3
    lda v_hp
    sec
    sbc en_t3
    beq @pdead
    bcs @pok
@pdead:
    inc player_dead
    lda #$00
@pok:
    sta v_hp
@snd:
    txa
    pha
    lda #SFX_EXPLODE
    jsr call_audio_play_sfx
    pla
    tax
@r:
    rts

; ---------------------------------------------------------------------
; Player shot hit slot Y (en_hp,y already reduced). Preserve X and Y.
; ---------------------------------------------------------------------
foe_wounded:
    stx en_t2
    sty en_t3
    ldx en_id,y
    lda en_hp,y
    sta w_hp,x          ; the roster remembers wounds
    lda en_st,y
    cmp #ST_ALERT
    bcs @done           ; already hunting
    sty en_slot
    jsr foe_range
    jsr foe_spot        ; being shot gives you away
@done:
    ldx en_t2
    ldy en_t3
    rts

foe_killed:             ; gone for the rest of the quest
    stx en_t2
    ldx en_id,y
    lda #$00
    sta w_hp,x
    sta en_act,y
    ldx en_t2
    rts

; ---------------------------------------------------------------------
; Movement between rooms
; ---------------------------------------------------------------------
; A patrolling foe standing in a pass walks on into the next room
foe_try_leave:
    ldx en_slot
    ldy #$00
    lda en_y,x
    cmp #24
    bcc @edge
    iny
    lda en_x,x
    cmp #242
    bcs @edge
    iny
    lda en_y,x
    cmp #230
    bcs @edge
    iny
    lda en_x,x
    cmp #12
    bcc @edge
    rts
@edge:
    sty en_t2
    lda ow_room
    asl a
    asl a
    ora en_t2
    tay
    lda foe_next_room,y
    bmi @back
    sta en_t2
    jsr foes_in_room
    cmp #MAX_ENEMIES
    bcs @back
    ldy en_id,x
    lda en_t2
    sta w_room,y
    lda #$00
    sta en_act,x
    rts
@back:
    lda en_dir,x
    clc
    adc #16
    and #31
    sta en_dir,x
    rts

; Every ~4 s one foe somewhere else strolls into a neighbouring room
foes_wander:
    lda frame_lo
    cmp #$40
    bne @r
    lda rng_lo
    and #$1F
    cmp #NUM_FOES
    bcc @pick
    sbc #NUM_FOES
@pick:
    tax
    lda w_hp,x
    beq @r
    cpx arr_id
    bne @free
    lda arr_tmr
    bne @r
@free:
    lda w_room,x
    cmp ow_room
    beq @r              ; on screen ones walk for themselves
    asl a
    asl a
    sta en_t2
    lda rng_hi
    and #$03
    sta en_t3
    ora en_t2
    tay
    lda foe_next_room,y
    bmi @r
    sta en_t2
    jsr foes_in_room
    cmp #MAX_ENEMIES
    bcs @r
    lda en_t2
    cmp ow_room
    beq @here
    sta w_room,x
@r:
    rts
@here:
    lda arr_tmr
    ora ow_calm
    bne @r
    ldy en_t3           ; it left by this edge, so it enters by the opposite one
    lda foe_opposite,y
    tay
    lda #$01
; Roster X will walk into the current room by edge Y after A*2 frames
foe_schedule:
    sta arr_tmr
    sty arr_edge
    stx arr_id
    lda ow_room
    sta w_room,x
    rts

; Player is leaving (ow_room already changed, en_* still the old room, A = edge
; the player enters by): one foe that was hunting them comes too
foes_follow:
    sta en_t3
    lda #$00
    sta arr_tmr
    ldx #(MAX_ENEMIES - 1)
@lp:
    lda en_act,x
    beq @nx
    lda en_st,x
    cmp #ST_ALERT
    bcs @got
@nx:
    dex
    bpl @lp
    rts
@got:
    lda ow_room
    jsr foes_in_room
    cmp #MAX_ENEMIES
    bcs @r
    lda en_id,x
    tax
    ldy en_t3
    lda #90             ; 3 s head start
    jmp foe_schedule
@r:
    rts

foes_arrivals:
    lda arr_tmr
    beq @r
    lda frame_lo
    lsr a
    bcs @r
    lda arr_tmr
    cmp #$01
    beq @now
    dec arr_tmr
@r:
    rts
@now:
    lda ow_calm
    bne @r
    ldx #(MAX_ENEMIES - 1)
@f:
    lda en_act,x
    beq @slot
    dex
    bpl @f
    rts                 ; room busy: wait at the pass
@slot:
    stx en_slot
    ldy arr_edge
    lda foe_edge_x,y
    sta en_x,x
    lda foe_edge_y,y
    sta en_y,x
    lda foe_edge_dir,y
    sta en_dir,x
    jsr foe_range
    cmp #48
    bcc @r              ; never materialise on top of the player
    ldx en_slot
    lda arr_id
    sta en_id,x
    lda #$00
    sta arr_tmr
    jsr foe_init_slot
    jmp foe_snap_z
