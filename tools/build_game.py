"""TITANS: THRONE OF DUST — asset packer.

Inputs : gen/bg_chr_q0.bin, gen/bg_chr_q1.bin, gen/views_dir.inc   (tools/render_9rooms.c)
         gen/arena*_tiles.bin, gen/arena*_views.bin, gen/arenas.json (tools/render_arenas.c)
         gen/sprites.pkl                                              (tools/build_sprites.py)
Outputs: gen/chr_rom.bin      1 MiB CHR-ROM
         gen/arena_views.bin  duel screens, 4 per 8 KiB PRG bank (NT + ExRAM bytes)
         gen/proj.bin         champion screen positions for every duel view (4 arenas per bank)
         gen/panels.bin       story panels, portraits and the title logo
         gen/chr_layout.inc   1 KiB CHR page numbers (constants)
         gen/fixed_data.inc   tables for the fixed bank
         gen/fight_data.inc   tables for the fight bank
         gen/screen_data.inc  text and tables for the screens bank
         gen/ow3d_tables.inc  overworld projection tables and room metadata
         gen/sound_data.inc   music

CHR layout (4 quarters of 256 KiB, chosen by $5130):
  Q0 overworld rooms 0 1 2 3 5     Q1 overworld rooms 4 6 7 8
  Q2 font + the nine duel arenas, 7 x 4 KiB banks each (slot 0 of every bank blank)
  Q3 font, panels, overworld HUD/FX/Varro/foes, duel FX, Varro's duel frames, champions
"""
import json
import math
import os
import pickle
import sys

import numpy as np

TOOLS = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [os.path.dirname(TOOLS), TOOLS]

import build as TW                       # noqa: E402  Titans of War packer (library)
import build_assets as CZ                # noqa: E402  Colossus Zero 3D sprite renderer
import fighters as F                     # noqa: E402
import panels as PN                      # noqa: E402
from world_data import ROOMS             # noqa: E402
from music_gen import nes_period_table, build_songs  # noqa: E402

Q = 256 * 1024
NUM_YAW = 16
NUM_ARENAS = 9
VIEWS_PER_ARENA = 6
ARENA_BANKS = 7                          # 4 KiB banks per arena in quarter 2
VIEWS_PER_BANK = 4
VIEW_BYTES = 1920
PROJ_REC = 48
NODES = 6
PANEL_BANKS = 2
TEXT_COLS = 14

fmt_bytes = TW.fmt_bytes
asciiz = TW.asciiz
wrap = TW.wrap

# ---------------------------------------------------------------------------
# Game design data
# ---------------------------------------------------------------------------
WEAPONS = [
    # name, dmg, travel frames, cooldown, fx sprite, spread
    ("SWORD", 34, 0, 22, 0, 0),
    ("AXE", 24, 14, 30, 7, 2),
    ("CATTY", 8, 9, 12, 6, 3),
    ("BOW", 16, 11, 26, 5, 1),
    ("HANDGUN", 9, 4, 10, 2, 2),
    ("REVOLVER", 20, 4, 24, 2, 1),
    ("GATLING", 4, 3, 3, 2, 6),
    ("LASER", 13, 1, 14, 9, 0),
]
WEAPON_INDEX = {n.lower(): i for i, (n, *_r) in enumerate(WEAPONS)}

# Champion styles (src/fight.s STY_*)
STYLES = ["SUPPRESSOR", "ARCHER", "TRICKSTER", "FLANKER", "SOVEREIGN", "SNIPER", "BERSERKER", "BULWARK",
          "GRENADIER", "GUNNER"]
# hp, hide frames, expose frames, shots per pop, frames between shots, shot damage,
# shot travel frames, charge chance, move chance, accuracy (0..255), special every N pops
CHAMP_AI = [
    (170, 70, 90, 12, 4, 2, 5, 20, 40, 105, 3),     # 0 Grexx: gatling wall, armoured
    (110, 80, 60, 1, 40, 11, 14, 10, 60, 200, 2),   # 1 Sila Thrae: archer, arrow rain
    (120, 50, 60, 4, 10, 4, 10, 20, 90, 170, 2),    # 2 Zahira: blinks, pebble storms
    (120, 40, 50, 3, 12, 5, 5, 20, 170, 160, 2),    # 3 Voss: runs and guns
    (230, 45, 60, 3, 16, 9, 2, 90, 110, 185, 2),   # 4 Khal-Zur: three phases
    (140, 70, 50, 1, 30, 13, 2, 20, 110, 200, 1),   # 5 Nyxara: laser lock
    (135, 45, 45, 1, 26, 10, 14, 150, 70, 150, 2),  # 6 Korr Vex: berserker
    (155, 60, 60, 6, 9, 6, 5, 30, 50, 150, 2),      # 7 Moghul Rust: shield bulwark
    (160, 55, 50, 1, 26, 11, 16, 90, 80, 150, 2),  # 8 Brutus Karg: firebombs
    (60, 60, 60, 2, 14, 6, 5, 20, 90, 150, 0),      # 9 Legionnaire: skirmish gunner
]
CHAMP_STYLE = list(range(10))
CHAMP_QUOTE = [
    "I AM THE MOUNTAIN. CLIMB ME.",
    "YOU WILL NEVER SEE THE ARROW.",
    "THE SAND REMEMBERS EVERY FOOL.",
    "COLD STAR. COLD STEEL. COLD GRAVE.",
    "I WON THE LAST WAR. KNEEL.",
    "THE VOID HAS ALREADY TAKEN YOU.",
    "YOUR BONES WILL LINE THIS CANYON.",
    "SIX SHOTS. ONE FOR EACH OF YOU.",
    "OSTRAKON BURNED FOR ME. SO WILL YOU.",
    "FOR THE UNBAR!",
]
# What killing each champion gives Varro: a weapon (index) or a perk ($80 | n)
PERK_HIDE = 0x80          # +20 max hp
PERK_BRAND = 0x81         # +25% damage
CHAMP_REWARD = [WEAPON_INDEX["gatling"], WEAPON_INDEX["bow"], WEAPON_INDEX["catty"], PERK_HIDE,
                0xFF, WEAPON_INDEX["laser"], WEAPON_INDEX["axe"], WEAPON_INDEX["revolver"], PERK_BRAND, 0xFF]
REWARD_TEXT = {PERK_HIDE: "IRON HIDE", PERK_BRAND: "WAR BRAND"}
CHAMP_SONG = [2, 7, 9, 3, 9, 8, 4, 2, 7, 3]

STORY = [
    ("unbar", "FOR TEN THOUSAND YEARS THE UNBAR RULED THE STARS. THEIR FLEETS BLOTTED OUT WHOLE SUNS."),
    ("fall", "THEN THE LAST EMPEROR FELL, AND HIS CROWN WORLD UNABARII WAS CRUSHED TO DUST AND ASH."),
    ("worlds", "THE UNBAR DO NOT BREED KINGS. THEY TAKE THEM, FROM THE BARBARIAN WORLDS THEY CONQUERED."),
    ("champions", "TEN CHAMPIONS WERE TORN FROM TEN WORLDS AND CAST DOWN ON THE BROKEN FACE OF UNABARII."),
    ("lands", "EIGHT LANDS RING THE THRONE OF DUST. A CHAMPION HOLDS EACH ONE. EACH MUST FALL OR KNEEL."),
    ("throne", "KHAL-ZUR, THE LAST SOVEREIGN, GUARDS THE THRONE. HIS GATE OPENS WHEN THE LANDS ARE WON."),
    ("varro", "YOU ARE VARRO OF KESH. THE OTHERS HUNT EACH OTHER WHILE YOU WANDER. CHOOSE YOUR FIGHTS."),
]
SCROLLER = ("      TITANS  *  THRONE OF DUST  *  NINE LANDS  *  TEN CHAMPIONS  *  ONE THRONE  *  "
            "SPARE THEM OR TAKE THEIR STEEL  *  THE DUST REMEMBERS  *  "
            "ENGINES: COLOSSUS ZERO 3D + TITANS OF WAR  *      ")
assert len(SCROLLER) < 250, len(SCROLLER)
ENDINGS = [
    ("MERCY", "VARRO TAKES THE THRONE WITH THE SPARED AT HIS SIDE. FOR THE FIRST TIME, THE UNBAR ARE ASKED, NOT TOLD."),
    ("TYRANT", "VARRO SITS ALONE ON A THRONE OF BONES. THE UNBAR KNEEL IN FEAR, AND THE FLEETS TURN TO THE DARK."),
    ("IRON", "THE LAST TITAN FALLS. THE UNBAR KNEEL. VARRO OF KESH TAKES THE DUST THRONE, HALF KING, HALF BLADE."),
]


# ---------------------------------------------------------------------------
# Overworld sprites
# ---------------------------------------------------------------------------
def varro_parts(walk_frame):
    """Varro on foot: leather boots (1), red cloth (2), skin and steel (3)."""
    stride = 2.1 if walk_frame == 1 else -0.9
    return [
        (-1.6, stride, 1.8, 1.2, 1.5, 2.2, 1, "box"),
        (1.6, -stride, 1.8, 1.2, 1.5, 2.2, 1, "box"),
        (0.0, 0.0, 4.3, 2.6, 2.0, 1.3, 2, "box"),                  # war kilt
        (0.0, 0.0, 6.7, 2.4, 1.8, 2.3, 3, "box"),                  # bare chest
        (0.0, -0.3, 7.9, 2.8, 2.1, 0.9, 1, "box"),                 # harness
        (0.0, -1.9, 7.0, 2.2, 0.6, 3.4, 2, "box"),                 # cape
        (0.0, 0.0, 10.4, 1.9, 1.9, 2.0, 3, "ellipsoid"),           # head
        (0.0, -0.3, 12.1, 0.7, 2.3, 0.9, 2, "box"),                # red crest
        (2.9, 1.0, 6.6, 1.0, 1.7, 1.0, 3, "box"),                  # sword arm
        (2.9, 3.6, 7.4, 0.45, 3.2, 0.45, 3, "box"),                # blade
        (-2.9, -stride * 0.5, 6.4, 1.0, 1.1, 1.7, 3, "box"),
    ]


def build_ow_hud_font():
    """2 KiB HUD font for the overworld's top bar (normal BG mode)."""
    pat = CZ.pat_to_tile
    tiles = [bytes(16) for _ in range(128)]
    tiles[0x01] = pat(["........", "33333333", "32222223", "32222223", "32222223", "31111113", "11111111", "........"])
    tiles[0x02] = pat(["........", "11111111", "1......1", "1......1", "1......1", "1......1", "11111111", "........"])
    tiles[0x03] = pat(["........", "33331111", "32221..1", "32221..1", "32221..1", "31111..1", "11111111", "........"])
    tiles[0x04] = pat(["........", ".33.33..", "3223223.", "3222223.", ".32223..", "..323...", "...3....", "........"])
    tiles[0x05] = pat(["........", ".11.11..", "1..1..1.", "1.....1.", ".1...1..", "..1.1...", "...1....", "........"])
    tiles[0x06] = pat(["...33...", "..3223..", ".322223.", "32222223", ".322223.", "..3223..", "...33...", "........"])  # alive
    tiles[0x07] = pat(["...11...", "..1..1..", ".1....1.", "1......1", ".1....1.", "..1..1..", "...11...", "........"])  # spared
    tiles[0x08] = pat(["3......3", ".3....3.", "..3..3..", "...33...", "..3..3..", ".3....3.", "3......3", "........"])  # slain
    tiles[0x09] = pat(["........", "33333333", "22222222", "11111111", "........", "........", "........", "........"])
    tiles[0x0A] = pat(["...33...", "...22...", "..3223..", ".323323.", ".322223.", ".312213.", "..1111..", "........"])  # draught full
    tiles[0x0B] = pat(["...11...", "...11...", "..1..1..", ".1....1.", ".1....1.", ".1....1.", "..1111..", "........"])  # draught empty
    tiles[0x0C] = pat([".333333.", "32233223", "32333323", "32233223", ".322223.", "..3223..", "...33...", "........"])  # shield
    for code in range(0x20, 0x60):
        g = TW.FONT_5X7.get(chr(code))
        if not g:
            continue
        px = [[0] * 8 for _ in range(8)]
        for ry in range(7):
            for rx in range(5):
                if g[ry][rx] == "1" and rx + 2 < 8:
                    px[ry + 1][rx + 2] = 1
        for ry in range(7):
            for rx in range(5):
                if g[ry][rx] == "1":
                    px[min(7, ry + 1)][rx + 1] = 3
        tiles[code] = CZ.encode_nes_tile(px)
    return b"".join(tiles)


# ---------------------------------------------------------------------------
# Overworld tables (16 camera angles)
# ---------------------------------------------------------------------------
def write_ow3d_tables(path, champ_names):
    deg, sc = 35.0, 1.22
    se, ce = math.sin(math.radians(deg)), math.cos(math.radians(deg))

    def s8(v):
        return max(-127, min(127, int(round(v)))) & 0xFF

    def tbl(name, vals):
        return fmt_bytes(bytes(v & 0xFF for v in vals), name)

    pu_x, pu_y, pv_x, pv_y, pd_x, pd_y = [], [], [], [], [], []
    for y in range(NUM_YAW):
        th = y * (2.0 * math.pi / NUM_YAW)
        ct, st = math.cos(th), math.sin(th)
        pu_x.append(s8(sc * ct * 64.0))
        pu_y.append(s8(sc * st * 64.0))
        pv_x.append(s8(-sc * st * se * 64.0))
        pv_y.append(s8(sc * ct * se * 64.0))
        pd_x.append(s8(-st * ce * 44.8))
        pd_y.append(s8(ct * ce * 44.8))
    cos32 = [s8(math.cos(d * math.pi / 16) * 120.0) for d in range(32)]
    sin32 = [s8(math.sin(d * math.pi / 16) * 120.0) for d in range(32)]
    yaw_to_dir32 = [int(round(y * 32.0 / NUM_YAW)) & 31 for y in range(NUM_YAW)]
    dir32_to_snap_yaw = [int(round(((16 - d) & 31) * NUM_YAW / 32.0)) % NUM_YAW for d in range(32)]
    yaw_compass = [int(round(y * 8.0 / NUM_YAW)) & 7 for y in range(NUM_YAW)]
    dir32_pose, dir32_flip = [], []
    for a in range(32):
        octant = ((a + 2) & 31) >> 2
        dir32_pose.append(octant if octant <= 4 else 8 - octant)
        dir32_flip.append(0 if octant <= 4 else 1)
    deg_bytes = []
    for y in range(NUM_YAW):
        deg_bytes.extend(ord(c) for c in f"{int(round(y * 360 / NUM_YAW)) % 360:03d}")
    room_en_pal = [
        0x0F, 0x06, 0x16, 0x37, 0x0F, 0x03, 0x1A, 0x2B, 0x0F, 0x07, 0x1C, 0x28,
        0x0F, 0x01, 0x1C, 0x30, 0x0F, 0x06, 0x16, 0x27, 0x0F, 0x02, 0x21, 0x30,
        0x0F, 0x06, 0x16, 0x27, 0x0F, 0x00, 0x16, 0x27, 0x0F, 0x01, 0x12, 0x3C,
    ]
    with open(path, "w") as f:
        f.write("; AUTO-GENERATED BY tools/build_game.py\n")
        f.write(f"NUM_YAW = {NUM_YAW}\n")
        f.write(f"PROJ_VZ_CONST = ${s8(sc * ce * 64.0):02X}\nPROJ_DZ_CONST = ${s8(se * 44.8):02X}\n")
        for name, vals in (("proj_ux", pu_x), ("proj_uy", pu_y), ("proj_vx", pv_x), ("proj_vy", pv_y),
                           ("proj_dx", pd_x), ("proj_dy", pd_y), ("cos32_tbl", cos32), ("sin32_tbl", sin32),
                           ("yaw_to_dir32", yaw_to_dir32), ("dir32_to_snap_yaw", dir32_to_snap_yaw),
                           ("room_yaw_off", [r * NUM_YAW for r in range(9)]),
                           ("row48_lo", [(y * 48) & 0xFF for y in range(38)]),
                           ("row48_hi", [(y * 48) >> 8 for y in range(38)]),
                           ("row24_lo", [(y * 24) & 0xFF for y in range(38)]),
                           ("row24_hi", [(y * 24) >> 8 for y in range(38)]),
                           ("row32_lo", [(y * 32) & 0xFF for y in range(30)]),
                           ("row32_hi", [(y * 32) >> 8 for y in range(30)]),
                           ("dir32_pose", dir32_pose), ("dir32_flip", dir32_flip),
                           ("mod30_tbl", [i % 30 for i in range(64)]),
                           ("yaw_compass_tbl", yaw_compass), ("yaw_deg_str", deg_bytes),
                           ("room_en_pal", room_en_pal)):
            f.write(tbl(name, vals))
        f.write("room_pal_lo:\n    .byte " + ",".join(f"<room{i}_pal" for i in range(9)) + "\n")
        f.write("room_pal_hi:\n    .byte " + ",".join(f">room{i}_pal" for i in range(9)) + "\n")
        f.write("room_name_lo:\n    .byte " + ",".join(f"<room{i}_name" for i in range(9)) + "\n")
        f.write("room_name_hi:\n    .byte " + ",".join(f">room{i}_name" for i in range(9)) + "\n")
        f.write("room_en_x:\n")
        for r in ROOMS:
            f.write("    .byte " + ",".join(str(p[0]) for p in r["en_xy"]) + "\n")
        f.write("room_en_y:\n")
        for r in ROOMS:
            f.write("    .byte " + ",".join(str(p[1]) for p in r["en_xy"]) + "\n")
        # World treasure chests: one per room (verified open-floor coords), items: 1=draught, 2=heal, 3=hp_up, 4=shield
        room_chests = [
            # item 0 = no chest in that land: only two chests in the world
            (180, 116, 0),  # 0 Caldera Rim
            (84,  124, 0),  # 1 Sporewood
            (76,  124, 0),  # 2 Glass Dunes
            (172, 116, 0),  # 3 Aqueduct Basin
            (172, 148, 2),  # 4 Ashen Hub: Health Heal (right near start)
            (84,  124, 0),  # 5 Cryo Ridge
            (76,  116, 0),  # 6 Rust Canyon
            (84,  116, 4),  # 7 Iron Bastion: Shield
            (68,  116, 0),  # 8 Trench Shore
        ]
        f.write("room_chest_x:\n    .byte " + ",".join(str(c[0]) for c in room_chests) + "\n")
        f.write("room_chest_y:\n    .byte " + ",".join(str(c[1]) for c in room_chests) + "\n")
        f.write("room_chest_item:\n    .byte " + ",".join(str(c[2]) for c in room_chests) + "\n")
        for i, r in enumerate(ROOMS):
            f.write(f'room{i}_name: .byte "{r["name"].strip()}", 0\n')
        for i, n in enumerate(champ_names):
            f.write(f'ow_champ_name{i}: .byte "{n}", 0\n')
        f.write("ow_champ_name_lo:\n    .byte " + ",".join(f"<ow_champ_name{i}" for i in range(len(champ_names))) + "\n")
        f.write("ow_champ_name_hi:\n    .byte " + ",".join(f">ow_champ_name{i}" for i in range(len(champ_names))) + "\n")


# ---------------------------------------------------------------------------
def name_table(prefix, strings):
    s = ""
    for i, t in enumerate(strings):
        s += fmt_bytes(asciiz(t), f"{prefix}_{i}")
    s += f"{prefix}_lo:\n    .byte " + ",".join(f"<{prefix}_{i}" for i in range(len(strings))) + "\n"
    s += f"{prefix}_hi:\n    .byte " + ",".join(f">{prefix}_{i}" for i in range(len(strings))) + "\n"
    return s


def wrapped(text, cols=TEXT_COLS):
    return asciiz("\n".join(wrap(text, cols))).replace(b"\n", b"\x0A")


def main():
    print("=== TITANS: THRONE OF DUST — asset packer ===")
    os.makedirs("gen", exist_ok=True)
    chr_rom = bytearray(4 * Q)
    font = TW.build_font()
    q0 = open("gen/bg_chr_q0.bin", "rb").read()
    q1 = open("gen/bg_chr_q1.bin", "rb").read()
    assert len(q0) == len(q1) == Q
    chr_rom[0:Q] = q0
    chr_rom[Q:2 * Q] = q1
    chr_rom[2 * Q:2 * Q + 4096] = font
    chr_rom[3 * Q:3 * Q + 4096] = font

    arenas = json.load(open("gen/arenas.json"))["arenas"]
    assert len(arenas) == NUM_ARENAS
    sprites = pickle.load(open("gen/sprites.pkl", "rb"))
    fixed, fight, scr, layout = [], [], [], []

    # ---- Duel arenas: quarter 2 ----
    views = bytearray()
    view_dir = []
    for a, ar in enumerate(arenas):
        tiles = open(f"gen/arena{a}_tiles.bin", "rb").read()
        n = len(tiles) // 16
        assert n <= ARENA_BANKS * 255, (a, n)
        first = 1 + a * ARENA_BANKS
        remap = np.array([(first + k // 255) * 256 + 1 + (k % 255) for k in range(n)], np.int32)
        for k in range(n):
            g0 = 2 * Q + int(remap[k]) * 16
            chr_rom[g0:g0 + 16] = tiles[k * 16:(k + 1) * 16]
        raw = open(f"gen/arena{a}_views.bin", "rb").read()
        for vi in range(VIEWS_PER_ARENA):
            off = vi * (960 * 3)
            tid = np.frombuffer(raw[off:off + 1920], np.uint16)
            tpal = raw[off + 1920:off + 2880]
            g = remap[tid.astype(np.int32)]
            nt = bytearray(int(x) & 0xFF for x in g)
            ex = bytearray(((tpal[i] & 3) << 6) | ((int(g[i]) >> 8) & 0x3F) for i in range(960))
            for i in range(32 * 3):          # HUD rows 0..2: blank font tiles
                nt[i] = 0x00
                ex[i] = 0x00
            gv = a * VIEWS_PER_ARENA + vi
            bank = gv // VIEWS_PER_BANK
            addr = 0xA000 + (gv % VIEWS_PER_BANK) * VIEW_BYTES
            view_dir.append((bank, addr))
            pad_to = bank * 8192 + (gv % VIEWS_PER_BANK) * VIEW_BYTES
            views.extend(b"\x00" * (pad_to - len(views)))
            views.extend(nt + ex)
        print(f"  Arena {a} {ar['name']}: {n} tiles in Q2 banks {first}..{first + ARENA_BANKS - 1}")
    views.extend(b"\x00" * (-len(views) % 8192))
    open("gen/arena_views.bin", "wb").write(views)
    n_view_banks = len(views) // 8192

    # ---- Quarter 3 ----
    q3_base = 3 * 16384                     # global tile index of quarter 3
    pool = TW.TilePool(q3_base + 256, 6000)
    panel_bin = bytearray()
    panel_dir = []

    def add_panel(name, img, pals=None):
        nt, ex, pals = TW.encode_panel(img, pool, pals)
        h, w = img.shape[0] // 8, img.shape[1] // 8
        blob = nt + ex + bytes(sum(pals, []))
        if (len(panel_bin) % 8192) + len(blob) > 8192:
            panel_bin.extend(b"\x00" * (-len(panel_bin) % 8192))
        bank = len(panel_bin) // 8192
        addr = 0xA000 + len(panel_bin) % 8192
        panel_bin.extend(blob)
        panel_dir.append((name, bank, addr, w, h))
        return len(panel_dir) - 1

    portraits = sprites["portraits"]
    panel_ids = {}
    panel_ids["title"] = add_panel("title", PN.title_logo("THRONE OF DUST", 3),
                                   [[0x0F, 0x00, 0x10, 0x30], [0x0F, 0x07, 0x17, 0x27], [0x0F, 0x17, 0x27, 0x37],
                                    [0x0F, 0x06, 0x27, 0x38]])
    painters = {
        "unbar": PN.panel_unbar, "fall": PN.panel_fall, "worlds": PN.panel_worlds,
        "lands": lambda: PN.panel_ladder("gen/arena4_view1.ppm"), "throne": PN.panel_throne,
        "champions": lambda: PN.panel_champions(portraits),
        "varro": lambda: PN.panel_portrait(portraits[10], (40, 20, 10)),
    }
    for key, _ in STORY:
        panel_ids[key] = add_panel(key, painters[key]())
    for c in range(9):
        panel_ids[f"champ{c}"] = add_panel(f"champ{c}", PN.panel_portrait(portraits[c]))
    print(f"  Panels: {len(panel_dir)} using {len(pool.tiles)} tiles, {len(panel_bin)} bytes")
    assert len(panel_bin) <= PANEL_BANKS * 8192, "panel data overflow"
    panel_bin.extend(b"\x00" * (PANEL_BANKS * 8192 - len(panel_bin)))
    open("gen/panels.bin", "wb").write(panel_bin)
    for i, t in enumerate(pool.tiles):
        chr_rom[(pool.base + i) * 16:(pool.base + i) * 16 + 16] = t
    page = (pool.base + len(pool.tiles) - q3_base + 63) // 64      # next free 1 KiB page of Q3

    def put(data, align=1):
        nonlocal page
        page = (page + align - 1) // align * align
        start = page
        at = 3 * Q + page * 1024
        chr_rom[at:at + len(data)] = data
        page += (len(data) + 1023) // 1024
        assert page <= 256, f"quarter 3 overflow at {name}"
        return start

    name = "overworld"
    hud_pg = put(build_ow_hud_font())
    owfx_pg = put(CZ.build_shared_fx_1kb())
    varro_banks, _ = CZ.build_entity_banks(varro_parts, 2, 2, [0.92, 1.08, 1.22, 1.38])
    varro_pg = put(varro_banks)
    foe_pg = []
    for fn, scl in CZ.ENEMY_SPECIES:
        banks, _ = CZ.build_entity_banks(fn, 2, 2, scl)
        foe_pg.append(put(banks))
    name = "duel fx"
    fx_pg = put(TW.build_fx())
    name = "player frames"
    pf_attr = bytearray()
    player_pg = put(b"", 2)
    for f, (idx, cellpal) in enumerate(sprites["player"]):
        blk = bytearray(2048)
        for k, (data, used) in enumerate(TW.cells_8x16(idx, 7, 7)):
            blk[k * 32:k * 32 + 32] = data
            pf_attr.append(cellpal.get((k % 7, k // 7), 0) if used else 0xFF)
        put(bytes(blk), 2)
    name = "champions"
    champ_pg = []
    masks = bytearray()
    for c in range(len(F.CHAMPIONS)):
        champ_pg.append(page)
        for p, pose in enumerate(F.ENEMY_POSES):
            bank = bytearray(1024)
            for s in range(len(F.ENEMY_SIZES)):
                w, h = F.ENEMY_SIZES[s]
                cells = TW.cells_8x16(sprites["enemy"][(c, pose, s)], w // 8, h // 16)
                bits = 0
                tile_off = (0, 8, 26)[s]
                for k, (data, used) in enumerate(cells):
                    bank[(tile_off + k * 2) * 16:(tile_off + k * 2) * 16 + 32] = data
                    if used:
                        bits |= 1 << k
                masks.extend(bits.to_bytes(4, "little"))
            put(bytes(bank))
    print(f"  Quarter 3: {page} of 256 KiB used (panels {len(pool.tiles)} tiles, foes {len(foe_pg)} species)")
    open("gen/chr_rom.bin", "wb").write(chr_rom)

    layout.append("; AUTO-GENERATED BY tools/build_game.py: quarter 3 1 KiB CHR pages\n")
    layout.append(f"CHR_3D_HUD_LO = ${hud_pg:02X}\nCHR_3D_HUD_HI = ${hud_pg + 1:02X}\nCHR_3D_FX = ${owfx_pg:02X}\n")
    layout.append(f"CHR_PILOT_BASE = ${varro_pg - 2:02X}   ; the renderer adds size*2 (size 1..4)\n")
    for i, pg in enumerate(foe_pg):
        layout.append(f"CHR_FOE_{i} = ${pg:02X}\n")
    layout.append(f"FX_KB = {3 * 256 + fx_pg}\nPLAYER_KB = {3 * 256 + player_pg}\n")
    layout.append(f"PLAYER_FRAMES = {len(sprites['player'])}\n")
    open("gen/chr_layout.inc", "w").write("".join(layout))

    # ---- Projections: 4 arenas per bank ----
    def sz(hh):
        return int(max(0, min(2, round((hh - 32) / 16))))

    proj = bytearray()
    for a, ar in enumerate(arenas):
        if a % 4 == 0:
            proj.extend(b"\x00" * (-len(proj) % 8192))
        for vw in ar["views"]:
            for nd in vw["nodes"]:
                ex_, ey, eh = nd["ex"], nd["ey"], nd["eh"]
                nx, ny, nh = nd["nx"], nd["ny"], nd["nh"]
                vis = (1 if 12 <= ex_ <= 244 else 0) | (2 if 12 <= nx <= 244 else 0)
                rec = [int(max(0, min(255, round(ex_)))), int(max(0, min(239, round(ey)))), sz(eh),
                       int(max(0, min(255, round(nx)))), int(max(0, min(239, round(ny)))), sz(nh),
                       int(max(0, min(239, round(nd["cy"])))), vis]
                for (px, py, ph, _) in nd["path"]:
                    rec += [int(max(0, min(255, round(px)))), int(max(0, min(239, round(py)))), sz(ph)]
                rec += [nd["eo"]] + [st[3] for st in nd["path"]]
                rec += [0] * (PROJ_REC - len(rec))
                assert len(rec) == PROJ_REC
                proj.extend(rec)
    proj.extend(b"\x00" * (-len(proj) % 8192))
    assert len(proj) == 3 * 8192, len(proj)
    open("gen/proj.bin", "wb").write(proj)

    # ---- Fixed bank: views, panels ----
    fixed.append("; AUTO-GENERATED BY tools/build_game.py\n")
    fixed.append(f"ARENA_VIEW_BANKS = {n_view_banks}\nVIEWS_PER_ARENA = {VIEWS_PER_ARENA}\n")
    fixed.append("view_bank:\n    .byte " + ",".join(str(b) for b, _ in view_dir) + "\n")
    fixed.append("view_lo:\n    .byte " + ",".join(f"<${x:04X}" for _, x in view_dir) + "\n")
    fixed.append("view_hi:\n    .byte " + ",".join(f">${x:04X}" for _, x in view_dir) + "\n")
    fixed.append(f"PANEL_COUNT = {len(panel_dir)}\n")
    for k, v in panel_ids.items():
        fixed.append(f"PANEL_{k.upper()} = {v}\n")
    fixed.append("panel_bank:\n    .byte " + ",".join(str(p[1]) for p in panel_dir) + "\n")
    fixed.append("panel_lo:\n    .byte " + ",".join(f"<${p[2]:04X}" for p in panel_dir) + "\n")
    fixed.append("panel_hi:\n    .byte " + ",".join(f">${p[2]:04X}" for p in panel_dir) + "\n")
    fixed.append("panel_w:\n    .byte " + ",".join(str(p[3]) for p in panel_dir) + "\n")
    fixed.append("panel_h:\n    .byte " + ",".join(str(p[4]) for p in panel_dir) + "\n")
    fixed.append(f"NUM_CHAMPS = {len(F.CHAMPIONS)}\nCHAMP_LEGION = 9\n")
    fixed.append("champ_reward:\n    .byte " + ",".join(f"${r:02X}" for r in CHAMP_REWARD) + "\n")
    fixed.append(f"PERK_HIDE = ${PERK_HIDE:02X}\nPERK_BRAND = ${PERK_BRAND:02X}\n")
    open("gen/fixed_data.inc", "w").write("".join(fixed))

    # ---- Fight bank ----
    fight.append("; AUTO-GENERATED BY tools/build_game.py\n")
    fight.append(fmt_bytes(bytes(sum((ar["pal"] for ar in arenas), [])), "arena_bg_pal"))
    fight.append("champ_kb_lo:\n    .byte " + ",".join(f"<{3 * 256 + p}" for p in champ_pg) + "\n")
    fight.append("champ_kb_hi:\n    .byte " + ",".join(f">{3 * 256 + p}" for p in champ_pg) + "\n")
    fight.append("champ_weapon:\n    .byte " + ",".join(str(WEAPON_INDEX[c[2]]) for c in F.CHAMPIONS) + "\n")
    fight.append("champ_pal:\n    .byte " + ",".join(",".join(f"${x:02X}" for x in c[4]) for c in F.CHAMPIONS) + "\n")
    fight.append("champ_style:\n    .byte " + ",".join(str(x) for x in CHAMP_STYLE) + "\n")
    fight.append("champ_song:\n    .byte " + ",".join(str(x) for x in CHAMP_SONG) + "\n")
    for k, field in enumerate(["hp", "hide", "expose", "burst", "gap", "dmg", "travel", "charge", "move", "acc",
                               "special"]):
        fight.append(f"ai_{field}:\n    .byte " + ",".join(str(ai[k]) for ai in CHAMP_AI) + "\n")
    fight.append(name_table("fchamp_name", [c[0] for c in F.CHAMPIONS]))
    fight.append(name_table("fweapon_name", [w[0] for w in WEAPONS]))
    for k, field in enumerate(["dmg", "travel", "cool", "fx", "spread"]):
        fight.append(f"weapon_{field}:\n    .byte " + ",".join(str(w[k + 1]) for w in WEAPONS) + "\n")
    fight.append("; Player frame cell palettes: 49 per frame, $FF = empty cell\n")
    fight.append(fmt_bytes(pf_attr, "player_cell_attr"))
    fight.append("; Enemy cell masks: champion x pose x size, 4 bytes (bit k = 8x16 cell k used)\n")
    fight.append(fmt_bytes(masks, "enemy_mask"))
    open("gen/fight_data.inc", "w").write("".join(fight))

    # ---- Screens bank ----
    scr.append("; AUTO-GENERATED BY tools/build_game.py\n")
    scr.append(name_table("champ_name", [c[0] for c in F.CHAMPIONS]))
    scr.append(name_table("champ_title", [c[6] for c in F.CHAMPIONS]))
    scr.append(name_table("champ_home", [c[1] for c in F.CHAMPIONS]))
    scr.append(name_table("champ_style_name", STYLES))
    scr.append("champ_weapon_s:\n    .byte " + ",".join(str(WEAPON_INDEX[c[2]]) for c in F.CHAMPIONS) + "\n")
    scr.append(name_table("weapon_name", [w[0] for w in WEAPONS]))
    scr.append(name_table("perk_name", ["IRON HIDE", "WAR BRAND"]))
    for c, q in enumerate(CHAMP_QUOTE):
        scr.append(fmt_bytes(wrapped('"' + q + '"'), f"champ_quote_{c}"))
    scr.append("champ_quote_lo:\n    .byte " + ",".join(f"<champ_quote_{c}" for c in range(len(CHAMP_QUOTE))) + "\n")
    scr.append("champ_quote_hi:\n    .byte " + ",".join(f">champ_quote_{c}" for c in range(len(CHAMP_QUOTE))) + "\n")
    scr.append(name_table("room_name_s", [r["name"].strip() for r in ROOMS]))
    scr.append(f"STORY_PAGES = {len(STORY)}\n")
    for i, (key, text) in enumerate(STORY):
        scr.append(fmt_bytes(wrapped(text), f"story_text_{i}"))
    scr.append("story_text_lo:\n    .byte " + ",".join(f"<story_text_{i}" for i in range(len(STORY))) + "\n")
    scr.append("story_text_hi:\n    .byte " + ",".join(f">story_text_{i}" for i in range(len(STORY))) + "\n")
    scr.append("story_panel:\n    .byte " + ",".join(str(panel_ids[k]) for k, _ in STORY) + "\n")
    for i, (key, text) in enumerate(ENDINGS):
        scr.append(fmt_bytes(wrapped(text), f"ending_text_{i}"))
    scr.append("ending_text_lo:\n    .byte " + ",".join(f"<ending_text_{i}" for i in range(len(ENDINGS))) + "\n")
    scr.append("ending_text_hi:\n    .byte " + ",".join(f">ending_text_{i}" for i in range(len(ENDINGS))) + "\n")
    scr.append(name_table("ending_name", [f"THE {k} ENDING" for k, _ in ENDINGS]))
    scr.append(fmt_bytes(asciiz(SCROLLER), "scroller_text"))
    scr.append(f"SCROLLER_LEN = {len(SCROLLER)}\n")
    open("gen/screen_data.inc", "w").write("".join(scr))

    write_ow3d_tables("gen/ow3d_tables.inc", [c[0] for c in F.CHAMPIONS])

    # ---- Music ----
    periods = nes_period_table()
    songs = build_songs()
    with open("gen/sound_data.inc", "w") as f:
        f.write(fmt_bytes(bytes(p & 0xFF for p in periods), "nes_period_lo"))
        f.write(fmt_bytes(bytes((p >> 8) & 0x07 for p in periods), "nes_period_hi"))
        f.write(f"SONG_COUNT = {len(songs)}\n")
        f.write("song_speed_tbl:\n    .byte " + ",".join(str(s[2]) for s in songs) + "\n")
        for ch in ("p1", "p2", "tri", "noi"):
            f.write(f"song_{ch}_lo:\n    .byte " + ",".join(f"<song{i}_{ch}" for i in range(len(songs))) + "\n")
            f.write(f"song_{ch}_hi:\n    .byte " + ",".join(f">song{i}_{ch}" for i in range(len(songs))) + "\n")
        for i, (title, genre, spd, p1, p2, tri, noi) in enumerate(songs):
            f.write(f"; Track {i}: {title} ({genre})\n")
            f.write(fmt_bytes(p1, f"song{i}_p1"))
            f.write(fmt_bytes(p2, f"song{i}_p2"))
            f.write(fmt_bytes(tri, f"song{i}_tri"))
            f.write(fmt_bytes(noi, f"song{i}_noi"))
    print(f"  Music: {len(songs)} tracks")


if __name__ == "__main__":
    main()
