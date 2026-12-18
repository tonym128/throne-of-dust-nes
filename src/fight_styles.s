; =====================================================================
; TITANS: THRONE OF DUST — champion styles (BANK_GAME2 at $A000)
;
; Every champion peeks, fires and flanks like the Titans of War AI, but
; each has a style with a special that changes how Varro has to fight:
;
;   SUPPRESSOR  Grexx       plate halves body hits; spin-up barrage that
;                           grinds cover down twice as fast
;   ARCHER      Sila Thrae  arrow rain on Varro's spot: move or bleed
;   TRICKSTER   Zahira      blinks between covers, pebble storms
;   FLANKER     Voss        shoots while she runs
;   SOVEREIGN   Khal-Zur    three phases: laser lock, arrow rain, firebombs
;   SNIPER      Nyxara      laser lock that burns through cover
;   BERSERKER   Korr Vex    charges, axe volleys, faster when enraged
;   BULWARK     Moghul Rust shield stops body shots (axe smashes it)
;   GRENADIER   Brutus Karg firebombs set Varro's cover alight
;   GUNNER      Legionnaire plain soldier of the skirmishes
;
; This bank is mapped at $A000 for the whole duel. Nothing here calls
; load_view / load_panel (they borrow $A000).
; =====================================================================
.segment "GAME2"

; Banners (hud row 1)
BN_FIGHT    = 0
BN_HEADSHOT = 1
BN_SHIELD   = 2
BN_ENRAGED  = 3
BN_PHASE2   = 4
BN_PHASE3   = 5
BN_SUPPRESS = 6
BN_COVER    = 7
BN_RAIN     = 8
BN_LOCK     = 9
BN_BOMB     = 10
BN_BARRAGE  = 11
BN_BLINK    = 12
BN_BURN     = 13
BN_DODGE    = 14
BN_AMBUSH   = 15
BN_VOLLEY   = 16

; A = banner id: shown for 1.5 s in place of HUD row 1
banner:
    sta banner_id
    lda #90
    sta banner_t
    lda #$01
    sta hud_dirty
    rts

; ptr0 = text of the current banner
banner_text:
    ldx banner_id
    cpx #BN_FIGHT
    bne @t
    lda champ
    cmp #SKIRMISH
    bne @t
    ldx #BN_AMBUSH
@t:
    lda bn_lo,x
    sta ptr0
    lda bn_hi,x
    sta ptr0+1
    rts

bn0:  .byte "FIGHT!", 0
bn1:  .byte "HEADSHOT!", 0
bn2:  .byte "SHIELD BROKEN!", 0
bn3:  .byte "ENRAGED!", 0
bn4:  .byte "KHAL-ZUR: PHASE TWO", 0
bn5:  .byte "KHAL-ZUR: PHASE THREE", 0
bn6:  .byte "SUPPRESSED!", 0
bn7:  .byte "COVER BROKEN - MOVE!", 0
bn8:  .byte "ARROW RAIN - MOVE!", 0
bn9:  .byte "LASER LOCK - MOVE!", 0
bn10: .byte "FIREBOMB - MOVE!", 0
bn11: .byte "BARRAGE!", 0
bn12: .byte "BLINK!", 0
bn13: .byte "YOUR COVER BURNS!", 0
bn14: .byte "DODGED!", 0
bn15: .byte "AMBUSH!", 0
bn16: .byte "AXE VOLLEY!", 0
bn_lo: .byte <bn0,<bn1,<bn2,<bn3,<bn4,<bn5,<bn6,<bn7,<bn8,<bn9,<bn10,<bn11,<bn12,<bn13,<bn14,<bn15,<bn16
bn_hi: .byte >bn0,>bn1,>bn2,>bn3,>bn4,>bn5,>bn6,>bn7,>bn8,>bn9,>bn10,>bn11,>bn12,>bn13,>bn14,>bn15,>bn16

; ---------------------------------------------------------------------
; A = chance (0..255) that a hidden champion charges instead of peeking
; ---------------------------------------------------------------------
charge_chance:
    ldx champ
    lda ai_charge,x
    ldy enraged
    beq @s
    ldy style
    cpy #STY_BERSERKER
    bne @s
    clc
    adc #60
    bcc @s
    lda #250
@s:
    ldy style               ; Khal-Zur's second phase is a berserker's
    cpy #STY_SOVEREIGN
    bne @r
    ldy phase
    cpy #$01
    bne @r
    clc
    adc #80
    bcc @r
    lda #250
@r:
    rts

; ---------------------------------------------------------------------
; Peek: every ai_special peeks the champion uses his special instead.
; Called as the champion becomes exposed (e_shots / e_timer already set).
; ---------------------------------------------------------------------
style_peek:
    ldx champ
    lda ai_special,x
    beq @r
    inc pops
    lda pops
    cmp ai_special,x
    bcc @r
    lda spec
    bne @r                  ; one special at a time
    lda #$00
    sta pops
    lda style
    cmp #STY_SOVEREIGN
    bne @go
    ldx phase               ; Khal-Zur: lock, rain, bombs
    lda sov_special,x
@go:
    asl a
    tax
    lda style_tbl,x
    sta ptr2
    lda style_tbl+1,x
    sta ptr2+1
    jmp (ptr2)
@r:
    rts

sov_special: .byte STY_SNIPER, STY_ARCHER, STY_GRENADIER

style_tbl:
    .word sp_barrage, sp_rain, sp_storm, sp_flank, sp_none
    .word sp_lock, sp_volley, sp_fan, sp_bomb, sp_none

sp_none:
    rts

; Grexx: a long, tight barrage
sp_barrage:
    lda #16
    sta e_shots
    lda #110
    sta e_timer
    lda #BN_BARRAGE
    jmp banner

; Zahira: pebble storm
sp_storm:
    lda #9
    sta e_shots
    lda #80
    sta e_timer
    lda #BN_BLINK
    jmp banner

; Voss: two bursts back to back
sp_flank:
    lda #6
    sta e_shots
    lda #96
    sta e_timer
    rts

; Korr Vex: three axes
sp_volley:
    lda #3
    sta e_shots
    lda #70
    sta e_timer
    lda #BN_VOLLEY
    jmp banner

; Moghul: fans all six
sp_fan:
    lda #6
    sta e_shots
    lda #70
    sta e_timer
    rts

; Arrows on Varro's spot in 80 frames
sp_rain:
    lda #SP_RAIN
    ldx #80
    ldy #BN_RAIN
    jmp spec_start

; The laser dot crawls onto Varro: 72 frames to get out of the line
sp_lock:
    lda #$00
    sta e_shots             ; she holds fire while the dot crawls
    lda #96
    sta e_timer
    lda #SP_LOCK
    ldx #72
    ldy #BN_LOCK
    jmp spec_start

; A firebomb lobbed at Varro's spot, 56 frames in the air
sp_bomb:
    lda #$00
    sta e_shots
    lda #SP_BOMB
    ldx #56
    ldy #BN_BOMB
    jsr spec_start
    jsr enemy_place
    lda e_x
    sta spec_x
    lda e_y
    sta spec_y
    rts

; A = special, X = frames, Y = banner
spec_start:
    sta spec
    stx spec_t
    lda spot
    sta spec_spot
    tya
    jsr banner
    lda #SFX_ALARM
    jmp play_sfx

; ---------------------------------------------------------------------
; Every frame of the duel: specials in flight, burning cover
; ---------------------------------------------------------------------
style_tick:
    ; cover Varro is not using slowly knits back together (1 point / 2 s)
    lda frame_lo
    and #$7F
    bne @nr
    ldx #5
@rg:
    cpx spot
    beq @rn
    lda cov_hp,x
    cmp #COVER_HP
    bcs @rn
    inc cov_hp,x
@rn:
    dex
    bpl @rg
@nr:
    lda burn_t
    beq @nb
    dec burn_t
    bne @burning
    lda #$FF
    sta burn_spot
    jmp @nb
@burning:
    lda spot
    cmp burn_spot
    bne @nb
    lda frame_lo
    and #$1F
    bne @nb
    lda p_state
    cmp #PS_KO
    bcs @nb
    lda #$03
    jsr player_damage
@nb:
    lda spec
    beq @r
    lda e_state
    cmp #ES_KO
    beq @cancel
    lda spec
    cmp #SP_LOCK
    bne @tick
    ; the lock needs her standing: staggered or hidden, it breaks
    lda e_state
    cmp #ES_EXPOSE
    bne @cancel
@tick:
    dec spec_t
    bne @r
    ; ---- it lands ----
    lda spec
    pha
    lda #SP_NONE
    sta spec
    lda spot
    cmp spec_spot
    bne @dodged
    lda p_state
    cmp #PS_KO
    bcs @pl
    pla
    cmp #SP_BOMB
    bne @pierce
    ; firebomb: 1.5x damage through cover, and the spot burns
    lda spot
    sta burn_spot
    lda #180
    sta burn_t
    lda #BN_BURN
    jsr banner
    jsr shot_dmg
    sta tmp0
    lsr a
    clc
    adc tmp0
    jmp spec_hit
@pierce:
    ; arrows and the laser ignore cover: double damage
    jsr shot_dmg
    asl a
    jmp spec_hit
@dodged:
    lda #BN_DODGE
    jsr banner
@pl:
    pla
@r:
    rts
@cancel:
    lda #SP_NONE
    sta spec
    rts

spec_hit:
    jsr player_damage
    lda #SFX_EXPLODE
    jmp play_sfx

; ---------------------------------------------------------------------
; Zahira blinks: gone from one cover, at the next one already peeking
; ---------------------------------------------------------------------
style_blink:
    lda #10
    sta hfx_kind
    lda e_ox
    sec
    sbc #$04
    sta hfx_x
    lda e_oy
    sbc #24
    sta hfx_y
    lda #$08
    sta hfx_t
    lda e_tx
    sta e_node
    lda #ES_ALERT
    sta e_state
    lda #$08
    sta e_timer
    lda #SFX_DASH
    jmp play_sfx

; Voss (and Khal-Zur at the end) shoot on the run
run_and_gun:
    lda style
    cmp #STY_FLANKER
    beq @go
    cmp #STY_SOVEREIGN
    bne @r
    lda phase
    cmp #$02
    bne @r
@go:
    lda frame_lo
    and #$0F
    bne @r
    jmp enemy_fire
@r:
    rts

; ---------------------------------------------------------------------
; Drawing: shield, arrow rain, laser dot, firebomb, flames
; ---------------------------------------------------------------------
draw_specials:
    ; Moghul's shield over his chest while he stands
    lda shield
    beq @ns
    lda e_state
    cmp #ES_ALERT
    bcc @ns
    cmp #ES_MOVE
    bcs @ns
    jsr enemy_place
    ldx e_size
    lda size_h,x
    lsr a
    sta tmp2
    lda e_y
    sec
    sbc tmp2
    sbc #$08
    sta tmp2                ; y
    lda e_x
    sec
    sbc #$0A
    sta tmp3                ; x
    lda #(15 * 2 + 1)
    sta tmp0
    lda #$02
    sta tmp1
    ldx tmp3
    lda tmp2
    jsr spr_push
    lda #(16 * 2 + 1)
    sta tmp0
    lda tmp3
    clc
    adc #$08
    tax
    lda tmp2
    jsr spr_push
@ns:
    jsr draw_burn
    lda spec
    cmp #SP_RAIN
    beq draw_rain
    cmp #SP_LOCK
    jeq draw_lock
    cmp #SP_BOMB
    jeq draw_bomb
    rts

; warning chevrons over Varro, then arrows dropping out of the sky
draw_rain:
    lda spot
    cmp spec_spot
    bne @r
    lda spec_t
    cmp #24
    bcc @fall
    lda frame_lo
    and #$08
    beq @r
    lda #(21 * 2 + 1)
    sta tmp0
    lda #$03
    sta tmp1
    ldx #HIT_X - 4
    lda #HIT_Y - 72
    jmp spr_push
@fall:
    ; y = HIT_Y - spec_t * 6, five arrows across Varro
    lda spec_t
    asl a
    sta tmp2
    asl a
    adc tmp2
    sta tmp2
    lda #HIT_Y - 16
    sec
    sbc tmp2
    bcc @r
    sta tmp2
    lda #(20 * 2 + 1)
    sta tmp0
    lda #$01
    sta tmp1
    ldy #$00
@a:
    sty tmp3
    ldx rain_x,y
    lda tmp2
    clc
    adc rain_dy,y
    jsr spr_push
    ldy tmp3
    iny
    cpy #$05
    bne @a
@r:
    rts
rain_x:  .byte 30, 48, 66, 84, 102
rain_dy: .byte 6, 0, 10, 2, 8

; the dot crawls from the sniper to Varro's head
draw_lock:
    lda frame_lo
    and #$02
    beq @r
    jsr enemy_place
    ; t = (72 - spec_t) * 3.5 -> 0..252
    lda #72
    sec
    sbc spec_t
    sta tmp0
    asl a
    adc tmp0
    sta tmp1
    lda tmp0
    lsr a
    adc tmp1
    sta tmp4                ; t
    ldx e_size
    lda e_y
    sec
    sbc size_h,x
    clc
    adc #$04
    sta tmp5                ; from y (her eyes)
    lda e_x
    ldx #HIT_X
    jsr lerp_t
    sta tmp6
    lda tmp5
    ldx #HIT_Y - 44
    jsr lerp_t
    sta tmp5
    lda #(17 * 2 + 1)
    sta tmp0
    lda #$01
    sta tmp1
    ldx tmp6
    lda tmp5
    jmp spr_push
@r:
    rts

; the firebomb arcs from the grenadier to Varro's spot
draw_bomb:
    ; t = (56 - spec_t) * 4.5
    lda #56
    sec
    sbc spec_t
    sta tmp0
    asl a
    asl a
    sta tmp1
    lda tmp0
    lsr a
    adc tmp1
    sta tmp4
    lda spec_x
    ldx #HIT_X
    jsr lerp_t
    sta tmp6
    lda spec_y
    sec
    sbc #40
    ldx #HIT_Y - 16
    jsr lerp_t
    sta tmp5
    ; arc: lift by t * (255 - t) / 512
    lda tmp4
    sta MMC5_MUL_A
    eor #$FF
    sta MMC5_MUL_B
    lda MMC5_MUL_B
    lsr a
    sta tmp2
    lda tmp5
    sec
    sbc tmp2
    bcs @y
    lda #$00
@y:
    sta tmp5
    lda #(18 * 2 + 1)
    sta tmp0
    lda #$03
    sta tmp1
    ldx tmp6
    lda tmp5
    jmp spr_push

; flames along the bottom while Varro's cover burns
draw_burn:
    lda burn_t
    beq @r
    lda spot
    cmp burn_spot
    bne @r
    lda #(19 * 2 + 1)
    sta tmp0
    lda #$03
    sta tmp1
    ldy #$00
@f:
    sty tmp3
    lda frame_lo
    lsr a
    lsr a
    clc
    adc tmp3
    and #$03
    eor #$FF
    clc
    adc #200
    pha
    ldx flame_x,y
    pla
    jsr spr_push
    ldy tmp3
    iny
    cpy #$05
    bne @f
@r:
    rts
flame_x: .byte 16, 40, 64, 88, 112

; A = from, X = to, tmp4 = t (0..255) -> A = from + (to - from) * t / 256
lerp_t:
    sta tmp7
    stx tmp2
    cpx tmp7
    bcc @down
    txa
    sec
    sbc tmp7
    sta MMC5_MUL_A
    lda tmp4
    sta MMC5_MUL_B
    lda MMC5_MUL_B
    clc
    adc tmp7
    rts
@down:
    lda tmp7
    sec
    sbc tmp2
    sta MMC5_MUL_A
    lda tmp4
    sta MMC5_MUL_B
    lda tmp7
    sec
    sbc MMC5_MUL_B
    rts

.include "gen/fight_data.inc"
