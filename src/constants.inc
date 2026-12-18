; =====================================================================
; TITANS: THRONE OF DUST — hardware constants, bank map and RAM layout
; MMC5: 1 MiB PRG (128 x 8 KiB), 1 MiB CHR (4 x 256 KiB quarters),
;       64 KiB battery PRG-RAM (bank 0: overworld buffers, bank 1: save)
; =====================================================================

PPUCTRL   = $2000
PPUMASK   = $2001
PPUSTATUS = $2002
OAMADDR   = $2003
OAMDATA   = $2004
PPUSCROLL = $2005
PPUADDR   = $2006
PPUDATA   = $2007
OAMDMA    = $4014

SQ1_VOL   = $4000
SQ1_SWEEP = $4001
SQ1_LO    = $4002
SQ1_HI    = $4003
SQ2_VOL   = $4004
SQ2_SWEEP = $4005
SQ2_LO    = $4006
SQ2_HI    = $4007
TRI_LIN   = $4008
TRI_LO    = $400A
TRI_HI    = $400B
NOI_VOL   = $400C
NOI_LO    = $400E
NOI_HI    = $400F
APU_STAT  = $4015
APU_FRAME = $4017
JOY1      = $4016

MMC5_PRG_MODE  = $5100
MMC5_CHR_MODE  = $5101
MMC5_RAM_PRO1  = $5102
MMC5_RAM_PRO2  = $5103
MMC5_EX_MODE   = $5104  ; 0 = NT, 1 = ExGrafix, 2 = CPU RAM
MMC5_NT_MAP    = $5105
MMC5_FILL_TILE = $5106
MMC5_FILL_ATTR = $5107
MMC5_PRG_RAM   = $5113
MMC5_PRG_8000  = $5114
MMC5_PRG_A000  = $5115
MMC5_PRG_C000  = $5116
MMC5_PRG_E000  = $5117
MMC5_CHR_SP0   = $5120
MMC5_CHR_SP1   = $5121
MMC5_CHR_SP2   = $5122
MMC5_CHR_SP3   = $5123
MMC5_CHR_SP4   = $5124
MMC5_CHR_SP5   = $5125
MMC5_CHR_SP6   = $5126
MMC5_CHR_SP7   = $5127
MMC5_CHR_BG0   = $5128
MMC5_CHR_BG1   = $5129
MMC5_CHR_BG2   = $512A
MMC5_CHR_BG3   = $512B
MMC5_CHR_HI    = $5130  ; latched into CHR bank writes, used live by ExGrafix
MMC5_IRQ_LINE  = $5203
MMC5_IRQ_STAT  = $5204
MMC5_MUL_A     = $5205
MMC5_MUL_B     = $5206
MMC5_EXRAM     = $5C00

BTN_A      = $80
BTN_B      = $40
BTN_SELECT = $20
BTN_START  = $10
BTN_UP     = $08
BTN_DOWN   = $04
BTN_LEFT   = $02
BTN_RIGHT  = $01

; ---- PRG banks (8 KiB) ----
BANK_SCREENS     = 0    ; $8000 story, title, VS, result, news, map, ending
BANK_GAME        = 1    ; $8000 cover duel
BANK_GAME2       = 2    ; $A000 cover duel: champion styles + tables
BANK_AUDIO       = 3    ; $8000 2A03 driver + music (swapped in by the NMI)
BANK_OVERWORLD   = 4    ; $8000 3D overworld
BANK_OW_ASSETS   = 5    ; $A000 overworld tables + view directory
BANK_OW3D_SPR    = 6    ; $8000 3D projection + sprites
BANK_PHYS0       = 7    ; $A000 room heightmaps + collision (2 banks)
BANK_PHYS1       = 8
BANK_PROJ        = 9    ; $A000 duel projections, 4 arenas per bank (3 banks)
BANK_PANELS      = 12   ; $A000 panels (2 banks)
BANK_VIEWS       = 14   ; $A000 duel screens, 4 per bank (14 banks)
BANK_FIXED_C000  = 126
BANK_FIXED_E000  = 127

WRAM_BANK_OW     = 0
WRAM_BANK_SAVE   = 1

; ---- Game states ----
ST_STORY     = 0
ST_TITLE     = 1
ST_OVERWORLD = 2
ST_VS        = 3
ST_FIGHT     = 4
ST_RESULT    = 5
ST_NEWS      = 6
ST_MAP       = 7
ST_ENDING    = 8
ST_GAMEOVER  = 9

; ---- Champion status (champ_st) ----
CS_ALIVE   = 0
CS_SPARED  = 1
CS_SLAIN   = 2      ; by Varro
CS_FALLEN  = 3      ; by a rival, off-screen
HUB_ROOM   = 4      ; Khal-Zur's gate

START_LIVES   = 3
START_HP      = 100
MAX_DRAUGHTS  = 3
DRAUGHT_HP    = 30
DRINK_FRAMES  = 60
SKIRMISH_HEAL = 10
SKIRMISH      = 9    ; champ index of the Legionnaire

ITEM_POTION   = 1
ITEM_HEAL     = 2
ITEM_HPUP     = 3
ITEM_SHIELD   = 4
SHIELD_MAX    = 5    ; shield charges: each one stops a hit
SHIELD_PICKUP = 2    ; charges in an overworld shield
SHIELD_BOX    = 3    ; charges in a duel supply box

DUEL_BOXES    = 3    ; supply boxes in a champion duel
SKIRM_BOXES   = 1    ; supply boxes in an overworld skirmish (50% chance)
DBOX_POTION   = 1
DBOX_HEAL     = 2
DBOX_HPUP     = 3
DBOX_SHIELD   = 4

FHUD_DRT_F    = $05
FHUD_DRT_E    = $06
FHUD_SHIELD   = $07

; ---- Songs (tools/music_gen.py) ----
SONG_OVERTURE    = 0
SONG_MARCH       = 1
SONG_HARDROCK    = 2
SONG_ACIDTECHNO  = 3
SONG_SKATEPUNK   = 4
SONG_VICTORY     = 5
SONG_PRISM_RAVE  = 6
SONG_PROG_ROCK   = 7
SONG_TRANCE_RAVE = 8
SONG_SPEEDMETAL  = 9
SONG_INTRO   = SONG_OVERTURE
SONG_TITLE   = SONG_MARCH
SONG_MAP     = SONG_SKATEPUNK

SFX_NONE    = 0
SFX_BLIP    = 1
SFX_MOVE    = 2
SFX_SELECT  = 3
SFX_SHOT    = 4
SFX_DASH    = 5
SFX_EXPLODE = 6
SFX_COMPASS = 7
SFX_EJECT   = 8
SFX_LANCE   = 9
SFX_SHIELD  = 10
SFX_POWER   = 11
SFX_ALARM   = 12

; ---- Duel screen layout ----
PLAYER_X   = 36
PLAYER_Y   = 127
HIT_X      = 64
HIT_Y      = 168
SCROLL_ROW = 24

; ---- Overworld ----
TILE_SHAD_S     = $C1
TILE_SHAD_M     = $C3
TILE_SHAD_L     = $C5
TILE_PLASMA     = $C7
TILE_EXPL0      = $C9
TILE_EXPL1      = $CB
TILE_COMPASS    = $CD
TILE_RETICLE    = $CF
TILE_THRUST     = $D1
TILE_FLAME0     = $D3
TILE_FLAME1     = $D5
TILE_STAR       = $D7
TILE_ALERT      = $D9
TILE_CHEST_L    = $DB
TILE_CHEST_R    = $DD
TILE_CHEST_OL   = $DF
TILE_CHEST_OR   = $E1
TILE_DROP_POT   = $E3
TILE_DROP_HEAL  = $E5
TILE_DROP_HPUP  = $E7
TILE_PROMPT_A   = $E9
TILE_DROP_SHLD  = $EB
CINE_LINE       = 190
VIEW_WT         = 48
VIEW_HT         = 38
VIEW_MAX_SX     = 128
VIEW_MAX_SY     = 100

.include "gen/chr_layout.inc"
CHR_MECH_BASE = CHR_PILOT_BASE  ; Colossus mech code is unreachable (mech_room = $FF)
OW_HIT_HP     = 6               ; HP an overworld shot costs Varro per power
SHRINE_HP     = 20


; =====================================================================
; ZERO PAGE
; =====================================================================
.segment "ZEROPAGE"
nmi_ready:      .res 1
frame_lo:       .res 1
frame_hi:       .res 1
game_state:     .res 1
sub_state:      .res 1
cur_bank_8000:  .res 1
cur_bank_A000:  .res 1
ow3d_active:    .res 1   ; 1 = 3D overworld NMI/IRQ, 0 = 2D screens and duels
ppu_loading:    .res 1   ; 1 = rendering off for a load: the NMI leaves the PPU alone
irq_stage:      .res 1
cur_chr_chunk:  .res 1
ppu_ctrl_val:   .res 1
ppu_mask_val:   .res 1
scroll_x:       .res 1
scroll_y:       .res 1
pal_dirty:      .res 1
vram_len:       .res 1
chr_hi:         .res 1   ; 2D: BG CHR quarter for ExGrafix
irq_on:         .res 1
irq_line:       .res 1
split_x:        .res 1
split_ctrl:     .res 1
split_mode:     .res 1   ; 0 = X-only scroller split, 1 = full XY split
sp_y:           .res 1
sp_nt:          .res 1
sp_lo:          .res 1
timer:          .res 1
timer_hi:       .res 1
fade_lvl:       .res 1
str_ptr:        .res 2

pad1:           .res 1
pad1_prev:      .res 1
pad1_new:       .res 1

ptr0:           .res 2
ptr1:           .res 2
ptr2:           .res 2
tmp0:           .res 1
tmp1:           .res 1
tmp2:           .res 1
tmp3:           .res 1
tmp4:           .res 1
tmp5:           .res 1
tmp6:           .res 1
tmp7:           .res 1
loop_i:         .res 1
oam_ptr:        .res 1
oam_full:       .res 1
rng_lo:         .res 1
rng_hi:         .res 1

; ---- Overworld: Varro on foot ----
ow_inited:      .res 1
ow_room:        .res 1
mech_room:      .res 1   ; always $FF: no mech in this game
ow_mode:        .res 1   ; always 1 (on foot)
pilot_x:        .res 1
pilot_y:        .res 1
pilot_dir:      .res 1
pilot_hp:       .res 1   ; unused: Varro's health is v_hp
walk_anim:      .res 1
shoot_cd:       .res 1
invuln_tmr:     .res 1
compass_tmr:    .res 1
hud_dirty:      .res 1
mech_x:         .res 1
mech_y:         .res 1
mech_dir:       .res 1

ow_zp_base:
mech_x_sub:     .res 1
mech_y_sub:     .res 1
mech_z:         .res 1
mech_vz:        .res 1
mech_ground:    .res 1
pilot_x_sub:    .res 1
pilot_y_sub:    .res 1
pilot_z:        .res 1
pilot_vz:       .res 1
pilot_ground:   .res 1

cam_yaw:        .res 1
cam_free:       .res 1
cam_rot_cd:     .res 1
select_used:    .res 1
cam_u:          .res 1
cam_v:          .res 1
cam_tx_prev:    .res 1
cam_ty_prev:    .res 1

ppu_sx:         .res 1
ppu_sy:         .res 1
split_v_lo:     .res 1
next_ppu_sx:    .res 1
next_ppu_sy:    .res 1
next_split_v:   .res 1

refresh_row:    .res 1
stream_rows_n:  .res 1
stream_col_en:  .res 1
stream_col_ntx: .res 1
ex_flushed:     .res 1

spr_bank_mech:  .res 1
spr_bank_pilot: .res 1
spr_bank_h0:    .res 1
spr_bank_h1:    .res 1
spr_bank_h2:    .res 1

mul_a:          .res 1
mul_b:          .res 1
acc_lo:         .res 1
acc_hi:         .res 1
proj_u_lo:      .res 1
proj_u_hi:      .res 1
proj_v_lo:      .res 1
proj_v_hi:      .res 1
proj_dep:       .res 1
proj_sx:        .res 1
proj_sy:        .res 1
proj_vis:       .res 1

irq_bot_line:   .res 1
cine_mode:      .res 1
cine_in:        .res 1
cine_dir:       .res 1
cine_left:      .res 1
cine_yaw_end:   .res 1
cine_last:      .res 1
cine_fr:        .res 1
cine_pace:      .res 1
cine_skip:      .res 1
cine_rows:      .res 1
cine_latch:     .res 1
cine_oam:       .res 1
cine_bar:       .res 1
cine_base:      .res 1
cine_k:         .res 1
cine_jmp:       .res 2
cine_ptr:       .res 2
cine_tu:        .res 1
cine_tv:        .res 1
cine_h:         .res 2
cine_drop:      .res 1
cine_land:      .res 1
cine_sx:        .res 1
cine_sy:        .res 1
cine_yl:        .res 1
cine_yh:        .res 1
cine_pose:      .res 1
cine_flip:      .res 1
cine_star:      .res 1

safe_x:         .res 1
safe_y:         .res 1
proj_fast:      .res 1
proj_b_lo:      .res 1
proj_b_hi:      .res 1

en_slot:        .res 1
en_dist:        .res 1
en_adx:         .res 1
en_ady:         .res 1
en_sgn:         .res 1
en_spd:         .res 1
en_blk:         .res 1
en_cell:        .res 1
en_vl:          .res 1
en_vh:          .res 1
en_t0:          .res 1
en_t1:          .res 1
en_t2:          .res 1
en_t3:          .res 1
pl_wx:          .res 1
pl_wy:          .res 1
pl_wz:          .res 1
ow_calm:        .res 1
ow_near:        .res 1
player_dead:    .res 1
arr_tmr:        .res 1
arr_id:         .res 1
arr_edge:       .res 1
ow_zp_end:

aud_ptr:        .res 2
aud_tmp:        .res 1

; =====================================================================
; OAM
; =====================================================================
.segment "OAMBUF"
oam_buf:        .res 256

; =====================================================================
; RAM ($0300..$07FF)
; =====================================================================
.segment "BSS"
pal_buf:        .res 32
pal_base:       .res 32
cine_pal:       .res 32
cine_lo:        .res 24
cine_hi:        .res 24
vram_buf:       .res 160
spr_kb_lo:      .res 8
spr_kb_hi:      .res 8

aud_playing:    .res 1
aud_song:       .res 1
aud_speed:      .res 1
aud_tick_cnt:   .res 1
aud_ch_lo:      .res 4
aud_ch_hi:      .res 4
aud_ch_start_l: .res 4
aud_ch_start_h: .res 4
aud_ch_dur:     .res 4
aud_ch_inst:    .res 4
aud_ch_age:     .res 4
aud_ch_note:    .res 4
aud_ch_meter:   .res 4
sfx_id:         .res 1
sfx_tmr:        .res 1

; ---- Quest state: everything a save keeps (save_begin..save_end) ----
save_begin:
champ_st:       .res 9   ; CS_* per champion (index = home room)
champ_rank:     .res 9   ; throne-clock wins: +hp, +aim, +damage each
champ_loot:     .res 9   ; weapons a winner took from a fallen rival (bit per weapon)
v_hp:           .res 1   ; Varro's health, carried between fights
v_maxhp:        .res 1
v_weapons:      .res 1   ; bit per weapon owned
v_perks:        .res 1   ; bit 0 IRON HIDE, bit 1 WAR BRAND
lives:          .res 1
ng_plus:        .res 1   ; 0 = first quest, 1+ = New Game+ cycles
spared_n:       .res 1
slain_n:        .res 1
shrine_flags:   .res 1
v_draughts:     .res 1   ; healing draughts carried (0..MAX_DRAUGHTS)
v_shield:       .res 1   ; shield charges carried between overworld and duels
chest_flags:    .res 2   ; 9 bits: opened world treasure chests (rooms 0..8)
s_room:         .res 1
s_x:            .res 1
s_y:            .res 1
s_yaw:          .res 1
quest_won:      .res 1   ; 1 once Khal-Zur has fallen (unlocks New Game+)
NUM_FOES = 18
w_room:         .res NUM_FOES
w_hp:           .res NUM_FOES
save_end:
; Stored right after the checksummed block so saves from v1.0-v1.2 still
; load; out-of-range values are re-rolled on load.
chest_heal_room: .res 1  ; land (0..8) holding the world's health box chest
chest_shld_room: .res 1  ; land (0..8) holding the world's shield chest

; ---- Overworld entities ----
MAX_BULLETS = 4
bul_act:        .res MAX_BULLETS
bul_x:          .res MAX_BULLETS
bul_y:          .res MAX_BULLETS
bul_z:          .res MAX_BULLETS
bul_dx:         .res MAX_BULLETS
bul_dy:         .res MAX_BULLETS
bul_tmr:        .res MAX_BULLETS
bul_pow:        .res MAX_BULLETS

MAX_ENEMIES = 3
MAX_HOUNDS  = 3
en_act:         .res MAX_ENEMIES
en_x:           .res MAX_ENEMIES
en_y:           .res MAX_ENEMIES
en_z:           .res MAX_ENEMIES
en_hp:          .res MAX_ENEMIES
en_dir:         .res MAX_ENEMIES
en_tmr:         .res MAX_ENEMIES
en_hit:         .res MAX_ENEMIES
en_walk:        .res MAX_ENEMIES
en_id:          .res MAX_ENEMIES
en_type:        .res MAX_ENEMIES
en_st:          .res MAX_ENEMIES
en_cnt:         .res MAX_ENEMIES
en_xs:          .res MAX_ENEMIES
en_ys:          .res MAX_ENEMIES

MAX_EBUL = 4
eb_tmr:         .res MAX_EBUL
eb_x:           .res MAX_EBUL
eb_xs:          .res MAX_EBUL
eb_y:           .res MAX_EBUL
eb_ys:          .res MAX_EBUL
eb_z:           .res MAX_EBUL
eb_vxl:         .res MAX_EBUL
eb_vxh:         .res MAX_EBUL
eb_vyl:         .res MAX_EBUL
eb_vyh:         .res MAX_EBUL
eb_pow:         .res MAX_EBUL

MAX_FX = 2
fx_tmr:         .res MAX_FX
fx_x:           .res MAX_FX
fx_y:           .res MAX_FX
fx_z:           .res MAX_FX

ow_msg:         .res 1   ; overworld HUD message id (0 = room status)
ow_msg_t:       .res 1
heal_t:         .res 1
skirm_foe:      .res 1   ; roster index of the foe that started a skirmish ($FF none)
max_pilot_hp:   .res 1
max_mech_hp:    .res 1
mech_hp:        .res 1
mech_boost:     .res 1
mech_dash_tmr:  .res 1
on_vault:       .res 1   ; Varro stands on a vault tile (fires once per visit)
near_chest:     .res 1   ; 1 when standing next to an unopened treasure chest
MAX_DROPS = 3
drop_act:       .res MAX_DROPS
drop_x:         .res MAX_DROPS
drop_y:         .res MAX_DROPS
drop_z:         .res MAX_DROPS

; ---- Screens ----
page:           .res 1
text_col:       .res 1
text_row:       .res 1
text_x0:        .res 1
text_y0:        .res 1
text_done:      .res 1
scroll_pos:     .res 2
scroll_char:    .res 2
blink:          .res 1
line_step:      .res 1
menu_sel:       .res 1
menu_n:         .res 1
news_buf:       .res 96
news_w:         .res 1   ; throne clock: winner and loser of the last rival duel
news_l:         .res 1
ending_id:      .res 1

; ---- Duel ----
champ:          .res 1   ; current opponent 0..9 (9 = skirmish Legionnaire)
arena:          .res 1
result_win:     .res 1
view_row:       .res 1
view_col:       .res 1
view_id:        .res 1
p_hp:           .res 1
p_state:        .res 1
p_timer:        .res 1
p_hurt:         .res 1
p_frame:        .res 1
p_cool:         .res 1
weapon:         .res 1
cross_x:        .res 1
cross_y:        .res 1
move_dir:       .res 1
e_hp_lo:        .res 1
e_hp_hi:        .res 1
e_max_lo:       .res 1
e_max_hi:       .res 1
e_state:        .res 1
e_timer:        .res 1
e_node:         .res 1
e_shots:        .res 1
e_pose:         .res 1
e_x:            .res 1
e_y:            .res 1
e_size:         .res 1
e_step:         .res 1
e_flash:        .res 1
e_tx:           .res 1
e_ty:           .res 1
e_ox:           .res 1
e_oy:           .res 1
e_occ:          .res 1
e_cover_y:      .res 1
e_vis:          .res 1
fight_end:      .res 1
shake:          .res 1
hfx_kind:       .res 1
hfx_x:          .res 1
hfx_y:          .res 1
hfx_t:          .res 1
NUM_SHOTS = 6
sh_t:           .res NUM_SHOTS
sh_tot:         .res NUM_SHOTS
sh_x:           .res NUM_SHOTS
sh_xl:          .res NUM_SHOTS
sh_y:           .res NUM_SHOTS
sh_yl:          .res NUM_SHOTS
sh_dx:          .res NUM_SHOTS
sh_dxl:         .res NUM_SHOTS
sh_dy:          .res NUM_SHOTS
sh_dyl:         .res NUM_SHOTS
sh_fx:          .res NUM_SHOTS
sh_dmg:         .res NUM_SHOTS
p_pose_t:       .res 1
e_pose_t:       .res 1
e_unit:         .res 1
p_unit:         .res 1
new_row:        .res 1
mv_dir:         .res 1
mv_t:           .res 1
pan_x:          .res 2
pan_y:          .res 2
p_dx:           .res 1
p_dy:           .res 1
p_pos:          .res 1
p_walk:         .res 1
tap_dir:        .res 1
tap_t:          .res 1
nx_x:           .res 1
nx_y:           .res 1
nx_nt:          .res 1
nx_lo:          .res 1
new_col:        .res 1
mask_buf:       .res 4
tile_base:      .res 1
cells_n:        .res 1
cell_k:         .res 1
cell_r:         .res 1
cell_c:         .res 1
cell_x:         .res 1
cell_xh:        .res 1
st_from:        .res 1
st_to:          .res 1
st_from2:       .res 1
st_to2:         .res 1
st_frames:      .res 1
st_neg:         .res 1
; duel additions
style:          .res 1   ; STY_*
phase:          .res 1   ; 0..2 (Khal-Zur)
enraged:        .res 1   ; set at half health
pops:           .res 1   ; peeks since the last special
spec:           .res 1   ; special in progress (SP_*), 0 = none
spec_t:         .res 1
spec_x:         .res 1
spec_y:         .res 1
spec_spot:      .res 1   ; cover spot the special is aimed at
cov_hp:         .res 6   ; Varro's cover integrity per spot (0 = broken)
shield:         .res 1   ; Bulwark shield hits left
bow_charge:     .res 1
supp_t:         .res 1   ; gatling suppression: champion stays down
e_dmg_bonus:    .res 1
e_acc_bonus:    .res 1
burn_spot:      .res 1   ; spot set alight by a firebomb ($FF none)
burn_t:         .res 1
banner_t:       .res 1
banner_id:      .res 1
lock_t:         .res 1   ; sniper laser lock
spot:           .res 1   ; Varro's cover spot: row * 3 + col
spec_dmg:       .res 1
flash_t:        .res 1
p_drink_t:      .res 1   ; drinking a draught: exposed while > 0
p_shield:       .res 1   ; shield hits left for Varro (from duel supply box)
box_type:       .res 1   ; 0 = none, 1..4 = DBOX_*
box_node:       .res 1   ; arena node / cover spot (0..5)
box_t:          .res 1   ; despawn timer (every 2 frames)
box_cd:         .res 1   ; spawn cooldown (every 4 frames)
box_x:          .res 1
box_y:          .res 1
box_hpup_done:  .res 1
box_left:       .res 1   ; supply boxes still to come this duel
hud1:           .res 32
hud2:           .res 32

; =====================================================================
; WRAM bank 0 ($6000..$7FFF): overworld buffers. Duels borrow $6000 for
; their projection table (the overworld reloads everything afterwards).
; =====================================================================
.segment "WRAMBUF"
row_nt_buf:     .res 96
row_ex_buf:     .res 96
col_nt_buf:     .res 32
col_ex_buf:     .res 32
row_nt_hi:      .res 4
row_nt_lo:      .res 4
row_ex_hi:      .res 4
row_ex_lo:      .res 4
hud_line1:      .res 32
hud_line2:      .res 32
MAX_ACTORS = 5
act_id:         .res MAX_ACTORS
act_dep:        .res MAX_ACTORS
act_sx:         .res MAX_ACTORS
act_sy:         .res MAX_ACTORS
act_u_lo:       .res MAX_ACTORS
act_u_hi:       .res MAX_ACTORS
act_v_lo:       .res MAX_ACTORS
act_v_hi:       .res MAX_ACTORS
act_sc:         .res MAX_ACTORS
act_pose:       .res MAX_ACTORS
act_flip:       .res MAX_ACTORS
act_shad_sy:    .res MAX_ACTORS
act_b_lo:       .res MAX_ACTORS
act_b_hi:       .res MAX_ACTORS
act_count:      .res 1
wram_pad1:      .res (256 - 16 - 64 - 71)

VIEW_WRAM_NT    = $6200
VIEW_WRAM_EX    = $6920
VIEW_WRAM_DEP   = $7040
view_wram_buf:  .res 4608

ROOM_WRAM_HMAP  = $7400
ROOM_WRAM_COL   = $7800
room_phys_buf:  .res 1536

cine_nt:        .res 768
cine_ex:        .res 768

PROJ_WRAM       = $6000  ; duels: this arena's 6 views x 6 spots x 48 bytes

; WRAM bank 1: the save
SAVE_MAGIC      = $6000  ; "TOD1"
SAVE_SUM        = $6004
SAVE_DATA       = $6010
