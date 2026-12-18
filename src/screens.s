; =====================================================================
; TITANS: THRONE OF DUST — story, title, VS, result (spare or kill),
; throne-clock news, the map, endings, game over (BANK_SCREENS at $8000)
; Story pages pair a pre-rendered "side cinematic" panel with typed text,
; over a demoscene-style tall-letter scroller split off with the MMC5 IRQ.
; =====================================================================
.segment "SCREENS"

screens_tick:
    lda game_state
    asl a
    tax
    lda st_tbl,x
    sta ptr2
    lda st_tbl+1,x
    sta ptr2+1
    jmp (ptr2)

st_tbl:
    .word story_tick, title_tick, story_tick, vs_tick, story_tick, result_tick
    .word news_tick, map_tick, ending_tick, gameover_tick

; ---------------------------------------------------------------------
; Shared screen helpers
; ---------------------------------------------------------------------
screen_begin:
    jsr ppu_off
    jsr clear_oam
    jsr clear_screens
    lda #$03
    sta chr_hi
    lda #$00
    sta scroll_x
    sta scroll_y
    ldx #$1F
@p:
    lda default_pal,x
    sta pal_base,x
    dex
    bpl @p
    lda #$04
    sta fade_lvl
    jsr apply_fade
    lda #$02
    sta line_step
    ; sprites: none on these screens
    ldx #$07
@s:
    lda #$00
    sta spr_kb_lo,x
    sta spr_kb_hi,x
    dex
    bpl @s
    rts

default_pal:
    .byte $0F,$00,$10,$30, $0F,$06,$16,$27, $0F,$07,$17,$37, $0F,$01,$11,$21
    .byte $0F,$06,$16,$30, $0F,$06,$16,$30, $0F,$06,$16,$30, $0F,$06,$16,$30

screen_show:
    jsr apply_fade
    jmp ppu_on

; Print string (str_ptr) centered on row Y, PPU off
print_center:
    sty tmp6
    ldy #$00
@len:
    lda (str_ptr),y
    beq @got
    iny
    bne @len
@got:
    tya
    lsr a
    sta tmp0
    lda #16
    sec
    sbc tmp0
    tax
    ldy tmp6
    jmp print_direct

; ---------------------------------------------------------------------
; Typewriter: text (str_ptr) from column text_x0, row text_y0
; ---------------------------------------------------------------------
type_begin:
    lda #$00
    sta text_col
    sta text_row
    sta text_done
    rts

type_tick:
    lda text_done
    bne @r
    lda frame_lo
    and #$01
    bne @r
    jmp type_char
@r:
    rts

type_char:
    ldy #$00
    lda (str_ptr),y
    bne @ch
    lda #$01
    sta text_done
@r:
    rts
@ch:
    inc str_ptr
    bne @ni
    inc str_ptr+1
@ni:
    cmp #$0A
    bne @put
    lda #$00
    sta text_col
    lda text_row
    clc
    adc line_step
    sta text_row
    rts
@put:
    pha
    lda text_x0
    clc
    adc text_col
    tax
    lda text_y0
    clc
    adc text_row
    tay
    pla
    jsr vq_tile
    inc text_col
    lda text_col
    and #$03
    bne @q
    lda #SFX_BLIP
    jsr play_sfx
@q:
    rts

; Finish the text at once (several characters per frame)
type_rush:
    ldx #$06
@l:
    txa
    pha
    jsr type_char
    pla
    tax
    lda text_done
    bne @d
    dex
    bne @l
@d:
    rts

; ---------------------------------------------------------------------
; Demo scroller: tall letters on rows 24-25 across both nametables
; ---------------------------------------------------------------------
scroller_reset:
    lda #$00
    sta scroll_pos
    sta scroll_pos+1
    lda #64
    sta scroll_char
    rts

; Redraw all 64 columns for the current position (PPU off)
scroller_draw:
    lda scroll_pos+1
    lsr a
    lda scroll_pos
    ror a
    lsr a
    lsr a
    and #$3F
    sta tmp5                ; k = first visible column
    lda #$00
    sta tmp6                ; j
@col:
    ; text index = scroll_char - 64 + j (mod SCROLLER_LEN)
    lda scroll_char
    clc
    adc tmp6
    sta tmp0
    lda #$00
    adc #$00
    sta tmp1
    lda tmp0
    sec
    sbc #64
    sta tmp0
    lda tmp1
    sbc #$00
    sta tmp1
    bpl @pos
    lda tmp0
    clc
    adc #<SCROLLER_LEN
    sta tmp0
    jmp @idx
@pos:
    lda tmp1
    bne @sub
    lda tmp0
    cmp #<SCROLLER_LEN
    bcc @idx
@sub:
    lda tmp0
    sec
    sbc #<SCROLLER_LEN
    sta tmp0
@idx:
    ldy tmp0
    lda scroller_text,y
    sta tmp7
    lda tmp5
    clc
    adc tmp6
    and #$3F
    jsr scroll_col_addr
    lda PPUSTATUS
    lda tmp2
    sta PPUADDR
    lda tmp3
    sta PPUADDR
    lda tmp7
    clc
    adc #$40
    sta PPUDATA
    lda tmp2
    sta tmp4
    lda tmp3
    clc
    adc #32
    sta tmp3
    lda tmp2
    sta PPUADDR
    lda tmp3
    sta PPUADDR
    lda tmp7
    clc
    adc #$80
    sta PPUDATA
    inc tmp6
    lda tmp6
    cmp #64
    jne @col
    lda scroll_pos
    sta split_x
    lda scroll_pos+1
    and #$01
    ora #$A0
    sta split_ctrl
    lda #$01
    sta irq_on
    lda #(SCROLL_ROW * 8 - 3)
    sta irq_line
    rts

; A = column 0..63 -> tmp2:tmp3 = address of row SCROLL_ROW in NT0/NT1
scroll_col_addr:
    tax
    and #$1F
    ora #<(SCROLL_ROW * 32)
    sta tmp3
    lda #>($2000 + SCROLL_ROW * 32)
    cpx #32
    bcc @n0
    ora #$04
@n0:
    sta tmp2
    rts

scroller_tick:
    inc scroll_pos
    bne @n
    inc scroll_pos+1
@n:
    lda scroll_pos+1
    and #$01
    sta scroll_pos+1
    ora #$A0
    sta split_ctrl
    lda scroll_pos
    sta split_x
    and #$07
    bne @r
    ; column (k - 1) & 63 left the screen: give it the next character
    lda scroll_pos+1
    lsr a
    lda scroll_pos
    ror a
    lsr a
    lsr a
    sec
    sbc #$01
    and #$3F
    jsr scroll_col_addr
    ldy scroll_char
    lda scroller_text,y
    sta tmp7
    ldx vram_len
    lda tmp2
    sta vram_buf,x
    lda tmp3
    sta vram_buf+1,x
    lda #$01
    sta vram_buf+2,x
    lda tmp7
    clc
    adc #$40
    sta vram_buf+3,x
    lda tmp2
    sta vram_buf+4,x
    lda tmp3
    clc
    adc #32
    sta vram_buf+5,x
    lda #$01
    sta vram_buf+6,x
    lda tmp7
    clc
    adc #$80
    sta vram_buf+7,x
    lda #$00
    sta vram_buf+8,x
    txa
    clc
    adc #$08
    sta vram_len
    inc scroll_char
    lda scroll_char
    cmp #<SCROLLER_LEN
    bcc @r
    lda #$00
    sta scroll_char
@r:
    rts

; ---------------------------------------------------------------------
; STORY: seven pages of side cinematics (START skips)
; ---------------------------------------------------------------------
story_tick:
    lda pad1_new
    and #BTN_START
    beq @no_skip
    lda #$02
    sta sub_state
    lda #STORY_PAGES
    sta page
@no_skip:
    lda sub_state
    beq @init
    cmp #$01
    beq @run
    jmp @out
@init:
    lda page
    bne @not_first
    jsr scroller_reset
    lda #SONG_INTRO
    jsr play_song
@not_first:
    jsr screen_begin
    ldx page
    lda page
    and #$01
    beq @left
    ; panel on the right, text on the left
    lda #1
    sta text_x0
    lda story_panel,x
    ldx #15
    jmp @pan
@left:
    lda #18
    sta text_x0
    lda story_panel,x
    ldx #1
@pan:
    ldy #4
    jsr load_panel
    lda #6
    sta text_y0
    ldx page
    lda story_text_lo,x
    sta str_ptr
    lda story_text_hi,x
    sta str_ptr+1
    jsr type_begin
    jsr scroller_draw
    jsr screen_show
    lda #$00
    sta timer
    inc sub_state
    rts
@run:
    jsr scroller_tick
    jsr fade_in_tick
    jsr type_tick
    lda pad1_new
    and #(BTN_A | BTN_B)
    beq @wait
    lda text_done
    bne @next
    jsr type_rush
    rts
@wait:
    lda text_done
    beq @r
    inc timer
    lda timer
    cmp #150
    bcc @r
@next:
    lda #$02
    sta sub_state
@r:
    rts
@out:
    jsr scroller_tick
    jsr fade_out_tick
    bcc @r
    inc page
    lda page
    cmp #STORY_PAGES
    bcs @title
    lda #$00
    sta sub_state
    rts
@title:
    lda #ST_TITLE
    jmp set_state

; ---------------------------------------------------------------------
; Small helpers
; ---------------------------------------------------------------------
; Print string at (str_ptr) at column X, row Y with print_direct; A:Y = lo/hi
; macro-ish: set str_ptr from a table entry
; X = index, ptr tables in tmp-free form
set_str:
    sta str_ptr
    sty str_ptr+1
    rts

; Print a byte value A (0..255) as decimal at column X, row Y (PPU off)
print_num:
    sta tmp7
    jsr nt_addr
    lda PPUSTATUS
    lda tmp2
    sta PPUADDR
    lda tmp3
    sta PPUADDR
    lda tmp7
    ldx #$00
@h:
    cmp #100
    bcc @hd
    sbc #100
    inx
    bne @h
@hd:
    sta tmp7
    txa
    beq @t0
    ora #'0'
    sta PPUDATA
    ldy #$01
    jmp @tens
@t0:
    ldy #$00
@tens:
    lda tmp7
    ldx #$00
@t:
    cmp #10
    bcc @td
    sbc #10
    inx
    bne @t
@td:
    sta tmp7
    txa
    bne @tp
    cpy #$00
    beq @ones
@tp:
    ora #'0'
    sta PPUDATA
@ones:
    lda tmp7
    ora #'0'
    sta PPUDATA
    rts

; Draw a menu cursor: menu_sel among menu_n rows starting at row A (step 2), column X
menu_cursor:
    sta tmp6
    stx tmp5
    lda #$00
    sta tmp4
@l:
    lda tmp4
    asl a
    clc
    adc tmp6
    tay
    ldx tmp5
    lda #' '
    ldx tmp4
    cpx menu_sel
    bne @blank
    lda frame_lo
    and #$10
    bne @blank
    lda #'>'
    bne @put
@blank:
    lda #' '
@put:
    ldx tmp5
    jsr vq_tile
    inc tmp4
    lda tmp4
    cmp menu_n
    bne @l
    rts

; Up/down moves menu_sel; returns C set when A or START is pressed
menu_input:
    lda pad1_new
    and #BTN_UP
    beq @dn
    lda menu_sel
    beq @dn
    dec menu_sel
    lda #SFX_MOVE
    jsr play_sfx
@dn:
    lda pad1_new
    and #BTN_DOWN
    beq @ok
    ldx menu_sel
    inx
    cpx menu_n
    bcs @ok
    stx menu_sel
    lda #SFX_MOVE
    jsr play_sfx
@ok:
    lda pad1_new
    and #(BTN_A | BTN_START)
    beq @no
    lda #SFX_SELECT
    jsr play_sfx
    sec
    rts
@no:
    clc
    rts

; Common "fade in, wait for a button, fade out" run state. C set = fade-out done.
wait_screen:
    lda sub_state
    cmp #$02
    beq @out
    jsr fade_in_tick
    inc timer
    lda timer
    cmp #30
    bcc @r
    lda pad1_new
    and #(BTN_A | BTN_START)
    beq @r
    lda #SFX_SELECT
    jsr play_sfx
    lda #$02
    sta sub_state
@r:
    clc
    rts
@out:
    jmp fade_out_tick

; Into the overworld (ow_inited decides: fresh quest or carry on)
to_overworld:
    jsr ppu_off
    lda #ST_OVERWORLD
    jsr set_state
    jmp call_ow_init

; ---------------------------------------------------------------------
; QUEST STATE
; ---------------------------------------------------------------------
quest_new:
    ldx #(save_end - save_begin - 1)
    lda #$00
@c:
    sta save_begin,x
    dex
    bpl @c
    lda #START_HP
    sta v_maxhp
    sta v_hp
    lda #((1 << W_SWORD) | (1 << W_HANDGUN))
    sta v_weapons
    lda #START_LIVES
    sta lives
    lda #MAX_DRAUGHTS
    sta v_draughts
    jsr chest_rooms_roll
    lda #$00
    sta ow_inited
    rts

; New Game+: keep Varro's arms, perks and toughness; the champions return
; tougher, and Varro has a single life.
quest_ngplus:
    ldx #8
    lda #$00
@c:
    sta champ_st,x
    sta champ_rank,x
    sta champ_loot,x
    dex
    bpl @c
    sta spared_n
    sta slain_n
    sta quest_won
    sta chest_flags
    sta chest_flags+1
    inc ng_plus
    lda v_maxhp
    sta v_hp
    lda #MAX_DRAUGHTS
    sta v_draughts
    lda #$01
    sta lives
    jsr chest_rooms_roll
    lda #$00
    sta ow_inited
    rts

; All eight lands resolved? Z clear (A = 1) when the throne gate is open
gate_open:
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

; ---------------------------------------------------------------------
; THRONE CLOCK: while Varro fights, the others hunt each other.
; After each of Varro's duels there is a 60% chance two living rivals
; meet; the loser dies, the winner ranks up and takes the loser's arms.
; C set (and news_w / news_l) if a duel happened.
; ---------------------------------------------------------------------
throne_clock:
    ; collect the living rivals (Khal-Zur keeps to his throne)
    ldy #$00
    ldx #$00
@c:
    cpx #HUB_ROOM
    beq @n
    lda champ_st,x
    bne @n
    txa
    sta news_buf,y          ; scratch list
    iny
@n:
    inx
    cpx #9
    bne @c
    cpy #3
    bcc @none               ; the last two wait for Varro
    sty tmp5
    jsr rng_next
    cmp #154
    bcs @none
    ; two different rivals
    jsr pick_rival
    sta tmp6
@again:
    jsr pick_rival
    cmp tmp6
    beq @again
    sta tmp7
    ; rank decides, luck helps: (rank * 48 + rnd/4)
    ldx tmp6
    jsr rival_score
    sta tmp4
    ldx tmp7
    jsr rival_score
    cmp tmp4
    bcc @a_wins
    lda tmp7
    ldx tmp6
    jmp @result
@a_wins:
    lda tmp6
    ldx tmp7
@result:
    sta news_w
    stx news_l
    lda #CS_FALLEN
    sta champ_st,x
    ldy news_w
    lda champ_rank,y
    cmp #3
    bcs @r3
    clc
    adc #$01
    sta champ_rank,y
@r3:
    ; the winner takes the loser's weapon and loot
    lda champ_loot,x
    ora champ_loot,y
    sta champ_loot,y
    lda champ_reward,x
    bmi @r4
    tax
    lda bit_of,x
    ora champ_loot,y
    sta champ_loot,y
@r4:
    sec
    rts
@none:
    clc
    rts

; A = random entry of the scratch list (tmp5 entries)
pick_rival:
    jsr rng_next
    and #$07
    cmp tmp5
    bcs pick_rival
    tay
    lda news_buf,y
    rts

rival_score:
    lda champ_rank,x
    asl a
    asl a
    asl a
    asl a
    sta tmp3
    asl a
    adc tmp3                ; rank * 48
    sta tmp3
    jsr rng_next
    lsr a
    lsr a
    adc tmp3
    rts

; ---------------------------------------------------------------------
; TITLE: CONTINUE / NEW QUEST / NEW GAME+
; ---------------------------------------------------------------------
TM_CONTINUE = 0
TM_NEW      = 1
TM_NGPLUS   = 2

title_tick:
    lda sub_state
    beq @init
    cmp #$01
    jeq @run
    jmp @out
@init:
    jsr screen_begin
    lda #PANEL_TITLE
    ldx #0
    ldy #3
    jsr load_panel
    ; which entries exist: menu_tbl holds the actions in order
    lda #$00
    sta menu_n
    sta menu_sel
    lda #$00
    jsr save_check          ; C = valid save
    bcc @nosave
    ldx menu_n
    lda #TM_CONTINUE
    sta menu_act,x
    inc menu_n
@nosave:
    ldx menu_n
    lda #TM_NEW
    sta menu_act,x
    inc menu_n
    ; New Game+ once Khal-Zur has fallen (peek at the save)
    lda #$00
    jsr save_check
    bcc @no_ng
    lda #WRAM_BANK_SAVE
    sta MMC5_PRG_RAM
    lda SAVE_DATA + (quest_won - save_begin)
    ldx #WRAM_BANK_OW
    stx MMC5_PRG_RAM
    cmp #$00
    beq @no_ng
    ldx menu_n
    lda #TM_NGPLUS
    sta menu_act,x
    inc menu_n
@no_ng:
    ldx #$00
@ml:
    stx tmp7
    lda menu_act,x
    tay
    lda title_str_lo,y
    sta str_ptr
    lda title_str_hi,y
    sta str_ptr+1
    lda tmp7
    asl a
    clc
    adc #18
    tay
    ldx #11
    jsr print_direct
    ldx tmp7
    inx
    cpx menu_n
    bne @ml
    lda #<str_rule
    sta str_ptr
    lda #>str_rule
    sta str_ptr+1
    ldy #15
    jsr print_center
    jsr scroller_draw
    jsr screen_show
    lda #SONG_TITLE
    jsr play_song
    inc sub_state
    rts
@run:
    jsr scroller_tick
    jsr fade_in_tick
    lda #18
    ldx #9
    jsr menu_cursor
    jsr menu_input
    bcc @r
    lda #$02
    sta sub_state
@r:
    rts
@out:
    jsr scroller_tick
    jsr fade_out_tick
    bcc @r
    ldx menu_sel
    lda menu_act,x
    cmp #TM_CONTINUE
    beq @cont
    cmp #TM_NGPLUS
    beq @ng
    jsr quest_new
    jmp to_overworld
@ng:
    lda #$01
    jsr save_check          ; load the finished quest, then reset it
    jsr quest_ngplus
    jmp to_overworld
@cont:
    lda #$01
    jsr save_check
    jsr restore_pos
    jmp to_overworld

; saved position -> overworld (ow_init then carries on from there)
restore_pos:
    lda s_room
    sta ow_room
    lda s_x
    sta pilot_x
    lda s_y
    sta pilot_y
    lda s_yaw
    and #$0F
    sta cam_yaw
    lda #$01
    sta ow_inited
    rts

menu_act = news_buf + 80
str_rule:   .byte "NINE LANDS. ONE THRONE.", 0
str_cont:   .byte "CONTINUE", 0
str_newq:   .byte "NEW QUEST", 0
str_ngp:    .byte "NEW GAME+", 0
title_str_lo: .byte <str_cont, <str_newq, <str_ngp
title_str_hi: .byte >str_cont, >str_newq, >str_ngp

; ---------------------------------------------------------------------
; VS: the champion, his style and creed. A fights, B walks away.
; ---------------------------------------------------------------------
vs_tick:
    lda sub_state
    beq @init
    cmp #$01
    jeq @run
    jmp @out
@init:
    jsr screen_begin
    lda champ
    clc
    adc #PANEL_CHAMP0
    ldx #1
    ldy #5
    jsr load_panel
    ldx champ
    lda champ_name_lo,x
    ldy champ_name_hi,x
    jsr set_str
    ldx #18
    ldy #5
    jsr print_direct
    ldx champ
    lda champ_title_lo,x
    ldy champ_title_hi,x
    jsr set_str
    ldx #18
    ldy #7
    jsr print_direct
    ldx champ
    lda champ_home_lo,x
    ldy champ_home_hi,x
    jsr set_str
    ldx #18
    ldy #9
    jsr print_direct
    ldx champ
    lda champ_weapon_s,x
    tax
    lda weapon_name_lo,x
    ldy weapon_name_hi,x
    jsr set_str
    ldx #18
    ldy #11
    jsr print_direct
    ldx champ
    lda champ_style_name_lo,x
    ldy champ_style_name_hi,x
    jsr set_str
    ldx #18
    ldy #13
    jsr print_direct
    ; throne-clock rank: "RANK +n"
    ldx champ
    lda champ_rank,x
    beq @norank
    pha
    lda #<str_rank
    ldy #>str_rank
    jsr set_str
    ldx #18
    ldy #15
    jsr print_direct
    pla
    ldx #24
    ldy #15
    jsr print_num
@norank:
    ldx champ
    lda champ_quote_lo,x
    ldy champ_quote_hi,x
    jsr set_str
    ldx #18
    ldy #17
    jsr print_direct
    lda #<str_vs
    ldy #>str_vs
    jsr set_str
    ldy #2
    jsr print_center
    ldx champ
    lda room_name_s_lo,x
    ldy room_name_s_hi,x
    jsr set_str
    ldy #23
    jsr print_center
    lda #<str_vs_keys
    ldy #>str_vs_keys
    jsr set_str
    ldy #26
    jsr print_center
    jsr screen_show
    lda #SFX_ALARM
    jsr play_sfx
    inc sub_state
    rts
@run:
    jsr fade_in_tick
    inc timer
    lda timer
    cmp #20
    bcc @r
    lda pad1_new
    and #(BTN_START | BTN_A)
    bne @go
    lda pad1_new
    and #BTN_B
    beq @r
    ; walk away (not from the throne: that gate only opens once)
    lda #$FF
    sta result_win
    lda #SFX_MOVE
    jsr play_sfx
    lda #$02
    sta sub_state
    rts
@go:
    lda #$00
    sta result_win
    lda #$02
    sta sub_state
@r:
    rts
@out:
    jsr fade_out_tick
    bcc @r
    lda result_win
    bmi @leave
    lda #ST_FIGHT
    jmp set_state
@leave:
    lda #$00
    sta result_win
    jmp to_overworld

str_vs:      .byte "VARRO  VS", 0
str_rank:    .byte "RANK +", 0
str_vs_keys: .byte "A: FIGHT    B: WALK AWAY", 0

; ---------------------------------------------------------------------
; RESULT
;   skirmish won  -> the foe is gone for good, back to the overworld
;   duel won      -> SPARE (full heal, he leaves the war, Khal-Zur weaker)
;                    or KILL (take his weapon or gift); then the throne clock
;   Khal-Zur won  -> ending
;   lost          -> a life; back at the Ashen Hub, or game over
; ---------------------------------------------------------------------
result_tick:
    lda sub_state
    beq @init
    cmp #$01
    jeq @run
    jmp @out
@init:
    jsr screen_begin
    lda result_win
    jeq @lose
    lda champ
    cmp #SKIRMISH
    jeq @skirm
    cmp #HUB_ROOM
    jeq @king
    ; a champion kneels: spare or kill
    lda champ
    clc
    adc #PANEL_CHAMP0
    ldx #1
    ldy #5
    jsr load_panel
    ldx champ
    lda champ_name_lo,x
    ldy champ_name_hi,x
    jsr set_str
    ldx #18
    ldy #5
    jsr print_direct
    lda #<str_kneels
    ldy #>str_kneels
    jsr set_str
    ldx #18
    ldy #7
    jsr print_direct
    lda #<str_spare
    ldy #>str_spare
    jsr set_str
    ldx #19
    ldy #12
    jsr print_direct
    lda #<str_kill
    ldy #>str_kill
    jsr set_str
    ldx #19
    ldy #14
    jsr print_direct
    lda #<str_spare_d
    ldy #>str_spare_d
    jsr set_str
    ldx #18
    ldy #17
    jsr print_direct
    ; KILL: what Varro would take
    lda #<str_take
    ldy #>str_take
    jsr set_str
    ldx #18
    ldy #23
    jsr print_direct
    jsr reward_name
    ldx #18
    ldy #25
    jsr print_direct
    lda #$02
    sta menu_n
    lda #$00
    sta menu_sel
    lda #SONG_VICTORY
    jsr play_song
    jmp @show
@skirm:
    lda #<str_legion
    ldy #>str_legion
    jsr set_str
    ldy #11
    jsr print_center
    lda #<str_falls
    ldy #>str_falls
    jsr set_str
    ldy #13
    jsr print_center
    lda #<str_sk_heal
    ldy #>str_sk_heal
    jsr set_str
    ldy #16
    jsr print_center
    lda #$00
    sta menu_n
    jmp @show
@king:
    lda #<str_king
    ldy #>str_king
    jsr set_str
    ldy #12
    jsr print_center
    lda #<str_throne
    ldy #>str_throne
    jsr set_str
    ldy #14
    jsr print_center
    lda #$00
    sta menu_n
    lda #SONG_VICTORY
    jsr play_song
    jmp @show
@lose:
    lda #<str_vfallen
    ldy #>str_vfallen
    jsr set_str
    ldy #10
    jsr print_center
    lda lives
    cmp #$02
    bcc @last
    lda #<str_rise
    ldy #>str_rise
    jsr set_str
    ldy #14
    jsr print_center
    lda #<str_lives_left
    ldy #>str_lives_left
    jsr set_str
    ldx #11
    ldy #17
    jsr print_direct
    ldx lives
    dex
    txa
    ldx #23
    ldy #17
    jsr print_num
    jmp @lsong
@last:
    lda #<str_dust
    ldy #>str_dust
    jsr set_str
    ldy #14
    jsr print_center
@lsong:
    lda #$00
    sta menu_n
    lda #SONG_INTRO
    jsr play_song
@show:
    jsr screen_show
    inc sub_state
    rts
@run:
    jsr fade_in_tick
    inc timer
    lda menu_n
    beq @plain
    lda #12
    ldx #17
    jsr menu_cursor
    lda timer
    cmp #30
    bcc @r
    jsr menu_input
    bcc @r
    lda #$02
    sta sub_state
@r:
    rts
@plain:
    lda timer
    cmp #40
    bcc @r
    lda pad1_new
    and #(BTN_START | BTN_A)
    beq @r
    lda #$02
    sta sub_state
    rts
@out:
    jsr fade_out_tick
    bcc @r
    lda result_win
    jeq @lost
    lda champ
    cmp #SKIRMISH
    beq @skirm_done
    cmp #HUB_ROOM
    beq @won_quest
    ldx champ
    lda menu_sel
    bne @kill
    ; ---- spare: full heal, out of the war ----
    lda #CS_SPARED
    sta champ_st,x
    inc spared_n
    lda v_maxhp
    sta v_hp
    jmp @clock
@kill:
    lda #CS_SLAIN
    sta champ_st,x
    inc slain_n
    jsr grant_reward
    ; spoils of the kill: heal ~40% of max HP (v_maxhp * 103 >> 8)
    lda v_maxhp
    sta MMC5_MUL_A
    lda #103
    sta MMC5_MUL_B
    lda MMC5_MUL_B
    jsr heal_varro_a
@clock:
    jsr throne_clock
    bcc @home
    lda #ST_NEWS
    jmp set_state
@home:
    jsr store_pos
    jsr save_game
    jmp to_overworld
@skirm_done:
    lda #SKIRMISH_HEAL
    jsr heal_varro_a
    ldx skirm_foe
    cpx #NUM_FOES
    bcs @home
    lda #$00
    sta w_hp,x
    lda #$FF
    sta skirm_foe
    jmp @home
@won_quest:
    lda #CS_SLAIN
    sta champ_st+HUB_ROOM
    lda #$01
    sta quest_won
    jsr store_pos
    jsr save_game
    lda #ST_ENDING
    jmp set_state
@lost:
    lda #$FF
    sta skirm_foe
    dec lives
    bne @respawn
    lda #ST_GAMEOVER
    jmp set_state
@respawn:
    ; wake at the Ashen Hub, healed
    lda v_maxhp
    sta v_hp
    lda #MAX_DRAUGHTS
    sta v_draughts
    lda #HUB_ROOM
    sta ow_room
    lda #128
    sta pilot_x
    lda #150
    sta pilot_y
    jsr store_pos
    jsr save_game
    jmp to_overworld

; Add A to v_hp, clamped to v_maxhp
heal_varro_a:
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

str_kneels:  .byte "KNEELS IN THE", $0A, "DUST.", 0
str_spare:   .byte "SPARE", 0
str_kill:    .byte "KILL", 0
str_spare_d: .byte "SPARE: VARRO", $0A, "HEALS, THE", $0A, "THRONE WEAKENS", 0
str_take:    .byte "KILL: TAKE HIS", 0
str_legion:  .byte "THE LEGIONNAIRE", 0
str_falls:   .byte "FALLS IN THE DUST", 0
str_sk_heal: .byte "SPOILS: +10 HP", 0
str_king:    .byte "KHAL-ZUR HAS FALLEN", 0
str_throne:  .byte "THE THRONE IS EMPTY", 0
str_vfallen: .byte "VARRO HAS FALLEN", 0
str_dust:    .byte "THE DUST CLAIMS ANOTHER", 0
str_rise:    .byte "VARRO RISES AT THE HUB", 0
str_lives_left:   .byte "LIVES LEFT:", 0
str_nothing: .byte "HIS TRINKETS", 0

; str_ptr = name of what killing champ gives (weapon or gift)
reward_name:
    ldx champ
    lda champ_reward,x
    bmi @perk
    tax
    lda weapon_name_lo,x
    ldy weapon_name_hi,x
    jmp set_str
@perk:
    cmp #$FF
    beq @none
    and #$01
    tax
    lda perk_name_lo,x
    ldy perk_name_hi,x
    jmp set_str
@none:
    lda #<str_nothing
    ldy #>str_nothing
    jmp set_str

; Killing champ: his weapon (or gift) and all he took from fallen rivals
grant_reward:
    ldx champ
    lda champ_loot,x
    ora v_weapons
    sta v_weapons
    lda champ_reward,x
    bmi @perk
    tax
    lda bit_of,x
    ora v_weapons
    sta v_weapons
    rts
@perk:
    cmp #PERK_HIDE
    bne @brand
    lda v_perks
    ora #$01
    sta v_perks
    lda v_maxhp
    clc
    adc #20
    sta v_maxhp
    sta v_hp
    rts
@brand:
    cmp #PERK_BRAND
    bne @r
    lda v_perks
    ora #$02
    sta v_perks
@r:
    rts

bit_of: .byte $01,$02,$04,$08,$10,$20,$40,$80

store_pos:
    lda ow_room
    sta s_room
    lda pilot_x
    sta s_x
    lda pilot_y
    sta s_y
    lda cam_yaw
    sta s_yaw
    rts

; ---------------------------------------------------------------------
; NEWS FROM THE DUST: the throne clock's latest duel, typed out
; ---------------------------------------------------------------------
news_tick:
    lda sub_state
    beq @init
    cmp #$01
    beq @run
    jmp @out
@init:
    jsr screen_begin
    lda news_w
    clc
    adc #PANEL_CHAMP0
    ldx #1
    ldy #5
    jsr load_panel
    lda #<str_news
    ldy #>str_news
    jsr set_str
    ldy #2
    jsr print_center
    jsr news_build
    lda #18
    sta text_x0
    lda #5
    sta text_y0
    lda #<news_buf
    sta str_ptr
    lda #>news_buf
    sta str_ptr+1
    jsr type_begin
    jsr screen_show
    lda #SFX_ALARM
    jsr play_sfx
    inc sub_state
    rts
@run:
    jsr fade_in_tick
    jsr type_tick
    lda pad1_new
    and #(BTN_A | BTN_START)
    beq @r
    lda text_done
    bne @next
    jmp type_rush
@next:
    lda #$02
    sta sub_state
@r:
    rts
@out:
    jsr fade_out_tick
    bcc @r
    jsr store_pos
    jsr save_game
    jmp to_overworld

str_news: .byte "NEWS FROM THE DUST", 0

; news_buf = "W\nHAS SLAIN\nL\nAT THE\nROOM\n\nAND GROWS\nSTRONGER."
news_build:
    ldy #$00
    ldx news_w
    lda champ_name_lo,x
    sta ptr0
    lda champ_name_hi,x
    sta ptr0+1
    jsr nb_copy
    lda #<str_n1
    sta ptr0
    lda #>str_n1
    sta ptr0+1
    jsr nb_copy
    ldx news_l
    lda champ_name_lo,x
    sta ptr0
    lda champ_name_hi,x
    sta ptr0+1
    jsr nb_copy
    lda #<str_n2
    sta ptr0
    lda #>str_n2
    sta ptr0+1
    jsr nb_copy
    ldx news_l
    lda room_name_s_lo,x
    sta ptr0
    lda room_name_s_hi,x
    sta ptr0+1
    jsr nb_copy
    lda #<str_n3
    sta ptr0
    lda #>str_n3
    sta ptr0+1
    jsr nb_copy
    lda #$00
    sta news_buf,y
    rts

; append (ptr0) to news_buf at Y, then a newline
nb_copy:
    sty tmp0
    ldy #$00
@l:
    lda (ptr0),y
    beq @d
    sty tmp1
    ldy tmp0
    sta news_buf,y
    inc tmp0
    ldy tmp1
    iny
    bne @l
@d:
    ldy tmp0
    lda #$0A
    sta news_buf,y
    iny
    rts

str_n1: .byte $0A, "HAS SLAIN", 0
str_n2: .byte $0A, "AT THE", 0
str_n3: .byte $0A, "AND GROWS", $0A, "STRONGER.", 0

; ---------------------------------------------------------------------
; MAP (START in the overworld): the nine lands, Varro's arms. SELECT saves.
; ---------------------------------------------------------------------
map_tick:
    lda sub_state
    beq @init
    cmp #$01
    jeq @run
    jmp @out
@init:
    jsr screen_begin
    lda #<str_map
    ldy #>str_map
    jsr set_str
    ldy #2
    jsr print_center
    lda #$00
    sta tmp7
@room:
    ; row = 5 + r*2: marker, land, status
    lda tmp7
    asl a
    adc #5
    sta tmp6
    ldx tmp7
    lda room_name_s_lo,x
    ldy room_name_s_hi,x
    jsr set_str
    ldx #3
    ldy tmp6
    jsr print_direct
    ldx tmp7
    cpx #HUB_ROOM
    bne @champ_st
    ; the throne gate
    lda champ_st+HUB_ROOM
    bne @st_word
    jsr gate_open
    bne @open
    lda #<str_sealed
    ldy #>str_sealed
    jmp @put_st
@open:
    lda #<str_open
    ldy #>str_open
    jmp @put_st
@champ_st:
    lda champ_st,x
@st_word:
    tax
    lda st_word_lo,x
    ldy st_word_hi,x
@put_st:
    jsr set_str
    ldx #19
    ldy tmp6
    jsr print_direct
    ; rank pips of the living
    ldx tmp7
    lda champ_st,x
    bne @np
    lda champ_rank,x
    beq @np
    sta tmp5
    ldx #26
    ldy tmp6
    jsr nt_addr
    lda PPUSTATUS
    lda tmp2
    sta PPUADDR
    lda tmp3
    sta PPUADDR
    lda #'+'
@pp:
    sta PPUDATA
    dec tmp5
    bne @pp
@np:
    ; Varro's marker
    lda tmp7
    cmp ow_room
    bne @nm
    ldx #1
    ldy tmp6
    jsr nt_addr
    lda PPUSTATUS
    lda tmp2
    sta PPUADDR
    lda tmp3
    sta PPUADDR
    lda #'>'
    sta PPUDATA
@nm:
    inc tmp7
    lda tmp7
    cmp #9
    jne @room
    ; HP and lives
    lda #<str_hp
    ldy #>str_hp
    jsr set_str
    ldx #3
    ldy #24
    jsr print_direct
    lda v_hp
    ldx #6
    ldy #24
    jsr print_num
    lda #'/'
    sta PPUDATA
    lda v_maxhp
    sta tmp7
    jsr print_num_cont
    lda #<str_lv
    ldy #>str_lv
    jsr set_str
    ldx #15
    ldy #24
    jsr print_direct
    lda lives
    ldx #21
    ldy #24
    jsr print_num
    ; draught pips on row 24, cols 24..26
    ldx #24
    ldy #24
    jsr nt_addr
    lda PPUSTATUS
    lda tmp2
    sta PPUADDR
    lda tmp3
    sta PPUADDR
    ldx #$00
@dr:
    lda #FHUD_DRT_F
    cpx v_draughts
    bcc @drp
    lda #FHUD_DRT_E
@drp:
    sta PPUDATA
    inx
    cpx #MAX_DRAUGHTS
    bne @dr
    ; arms: owned weapons as 3-letter codes
    ldx #3
    ldy #26
    jsr nt_addr
    lda PPUSTATUS
    lda tmp2
    sta PPUADDR
    lda tmp3
    sta PPUADDR
    ldx #$00
@w:
    lda v_weapons
    and bit_of,x
    beq @wn
    txa
    asl a
    asl a
    tay
    lda wcode,y
    sta PPUDATA
    lda wcode+1,y
    sta PPUDATA
    lda wcode+2,y
    sta PPUDATA
    lda #' '
    sta PPUDATA
@wn:
    inx
    cpx #8
    bne @w
    lda #<str_mapkeys
    ldy #>str_mapkeys
    jsr set_str
    ldy #28
    jsr print_center
    jsr screen_show
    lda #SONG_MAP
    jsr play_song
    inc sub_state
    rts
@run:
    jsr fade_in_tick
    inc timer
    lda pad1_new
    and #BTN_SELECT
    beq @ns
    jsr store_pos
    jsr save_game
    lda #SFX_POWER
    jsr play_sfx
    lda #<str_saved
    sta ptr0
    lda #>str_saved
    sta ptr0+1
    lda #$23
    sta tmp2
    lda #$8C                ; row 28, column 12
    sta tmp3
    lda #8
    jsr vq_bytes
@ns:
    lda timer
    cmp #10
    bcc @r
    lda pad1_new
    and #(BTN_START | BTN_B | BTN_A)
    beq @r
    lda #$02
    sta sub_state
@r:
    rts
@out:
    jsr fade_out_tick
    bcc @r
    jmp to_overworld

; continue printing a number (A in tmp7) at the current PPU address
print_num_cont:
    lda tmp7
    ldx #$00
@h:
    cmp #100
    bcc @hd
    sbc #100
    inx
    bne @h
@hd:
    sta tmp7
    txa
    beq @t0
    ora #'0'
    sta PPUDATA
@t0:
    lda tmp7
    ldx #$00
@t:
    cmp #10
    bcc @td
    sbc #10
    inx
    bne @t
@td:
    sta tmp7
    txa
    ora #'0'
    sta PPUDATA
    lda tmp7
    ora #'0'
    sta PPUDATA
    rts

str_map:     .byte "THE NINE LANDS", 0
str_sealed:  .byte "SEALED", 0
str_open:    .byte "OPEN", 0
str_alive:   .byte "HELD", 0
str_spared:  .byte "SPARED", 0
str_slain:   .byte "SLAIN", 0
str_fallen:  .byte "FALLEN", 0
st_word_lo:  .byte <str_alive, <str_spared, <str_slain, <str_fallen
st_word_hi:  .byte >str_alive, >str_spared, >str_slain, >str_fallen
str_hp:      .byte "HP", 0
str_lv:      .byte "LIVES", 0
str_mapkeys: .byte "START: BACK  SELECT: SAVE", 0
str_saved:   .byte " SAVED! "
wcode:       .byte "SWD AXE CAT BOW GUN REV GAT LAS "

; ---------------------------------------------------------------------
; ENDING: mercy (5+ spared), tyrant (none spared) or iron
; ---------------------------------------------------------------------
ending_tick:
    lda sub_state
    beq @init
    jmp @run
@init:
    jsr screen_begin
    jsr scroller_reset
    lda #2                  ; iron
    ldx spared_n
    beq @tyrant
    cpx #5
    bcc @set
    lda #0                  ; mercy
    beq @set
@tyrant:
    lda #1
@set:
    sta ending_id
    lda #PANEL_VARRO
    ldx #1
    ldy #3
    jsr load_panel
    ldx ending_id
    lda ending_name_lo,x
    ldy ending_name_hi,x
    jsr set_str
    ldy #1
    jsr print_center
    lda #18
    sta text_x0
    lda #3
    sta text_y0
    lda #$02
    sta line_step
    ldx ending_id
    lda ending_text_lo,x
    sta str_ptr
    lda ending_text_hi,x
    sta str_ptr+1
    jsr type_begin
    jsr scroller_draw
    jsr screen_show
    lda #SONG_VICTORY
    jsr play_song
    inc sub_state
    rts
@run:
    jsr scroller_tick
    jsr fade_in_tick
    jsr type_tick
    lda text_done
    beq @r
    lda sub_state
    cmp #$02
    beq @wait
    inc sub_state
    lda #<str_end
    sta ptr0
    lda #>str_end
    sta ptr0+1
    lda #$22
    sta tmp2
    lda #$A6                ; row 21, column 6
    sta tmp3
    lda #20
    jsr vq_bytes
@wait:
    lda pad1_new
    and #BTN_START
    beq @r
    lda #ST_TITLE
    jmp set_state
@r:
    rts

str_end: .byte "NEW GAME+ AWAITS... "

; ---------------------------------------------------------------------
; GAME OVER
; ---------------------------------------------------------------------
gameover_tick:
    lda sub_state
    bne @run
    jsr screen_begin
    lda #<str_vfallen
    ldy #>str_vfallen
    jsr set_str
    ldy #11
    jsr print_center
    lda #<str_dust
    ldy #>str_dust
    jsr set_str
    ldy #13
    jsr print_center
    lda #<str_over
    ldy #>str_over
    jsr set_str
    ldy #18
    jsr print_center
    jsr screen_show
    lda #SONG_INTRO
    jsr play_song
    inc sub_state
    rts
@run:
    jsr wait_screen
    bcc @r
    lda #ST_TITLE
    jmp set_state
@r:
    rts

str_over: .byte "THE THRONE WAITS. PRESS START", 0

.include "gen/screen_data.inc"
