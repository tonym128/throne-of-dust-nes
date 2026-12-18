#!/usr/bin/env python3
"""
COLOSSUS ZERO — 9-Screen Overworld Biome Maps & Boss 1 Quarry Platformer Arena
"""

# =====================================================================
# 3x3 INTERCONNECTED OVERWORLD MAP (9 Screens, 16x13 metatiles each)
# Layout:
#   (0,0) Caldera Rim     (1,0) Fungal Sporewood  (2,0) Glass Dunes
#   (0,1) Drowned Aque.   (1,1) Ashen Hub         (2,1) Cryo-Spire Ridge
#   (0,2) Rust Canyon     (1,2) Iron Bastion Rd   (2,2) Trench Shore
#
# Metatile Legend:
#   '.' = Open ground     ',' = Textured ground   '=' = Ancient stone road
#   '#' = Cliff / Wall    'B' = Cracked boulder   'P' = Ruined pillar
#   'W' = Water / Magma   'F' = Pilot-only fissure'C' = Chasm (Mag-Claw crosses!)
#   'D' = Drop Pod        'R' = Repair Pad        'S' = Pilot Shrine (HP Upgrade!)
#   'V' = Boss Vault Lock (Pilot on foot enters!) 'G' = Energy Barrier
# =====================================================================

ROOMS = [
    # Room 0: (0,0) OBSIDIAN CALDERA RIM (NW) — Boss 3 Vault (MONOLITH-K — Puzzle Pop!)
    {
        "name": "CALDERA RIM   ",
        "pal": [0x0F,0x00,0x10,0x30,  0x0F,0x06,0x16,0x27,  0x0F,0x07,0x27,0x37,  0x0F,0x05,0x16,0x30],
        "boss_id": 3,
        "en_xy": [(112, 88), (176, 144), (64, 160)],
        "grid": [
            "################",
            "#WWWW..==..WWWW#",
            "#WWW,..==..,WWW#",
            "#WW.V..==..B.WW#",
            "#W.....==.....W#",
            "###..======..###",
            "#....===========",
            "#..P.===========",
            "###..======..###",
            "#..B...==...B..#",
            "#.,....==....,.#",
            "#.....====.....#",
            "######====######",
        ],
    },
    # Room 1: (1,0) FUNGAL SPOREWOOD (N) — Boss 4 Vault (CHITIN-VEIL)
    {
        "name": "SPOREWOOD     ",
        "pal": [0x0F,0x09,0x1A,0x30,  0x0F,0x03,0x14,0x24,  0x0F,0x0B,0x2B,0x30,  0x0F,0x04,0x24,0x30],
        "boss_id": 4,
        "en_xy": [(64, 104), (176, 104), (120, 168)],
        "grid": [
            "################",
            "#.,..======..,.#",
            "#.P..==..==..P.#",
            "#....==V.==....#",
            "#..B.======.B..#",
            "###..======..###",
            "=====..==..=====",
            "=====..==..=====",
            "###..======..###",
            "#.,..======..,.#",
            "#.P..==..==..P.#",
            "#....======....#",
            "######====######",
        ],
    },
    # Room 2: (2,0) GLASS DUNES (NE) — Boss 5 Vault (VEX-OSIRIS)
    {
        "name": "GLASS DUNES   ",
        "pal": [0x0F,0x08,0x28,0x30,  0x0F,0x07,0x27,0x37,  0x0F,0x0C,0x2C,0x30,  0x0F,0x01,0x21,0x37],
        "boss_id": 5,
        "en_xy": [(96, 88), (168, 160), (64, 152)],
        "grid": [
            "################",
            "#.,.,======.,.,#",
            "#.P....==....P.#",
            "#......==..V...#",
            "#..B...==......#",
            "###..======..###",
            "=====......P...#",
            "=====......P...#",
            "###..======..###",
            "#....======..,.#",
            "#.B..==..==..B.#",
            "#....======....#",
            "######====######",
        ],
    },
    # Room 3: (0,1) DROWNED AQUEDUCT (W) — Boss 2 Vault (HYDRO-LITH)
    {
        "name": "AQUEDUCT BASIN",
        "pal": [0x0F,0x01,0x11,0x30,  0x0F,0x0C,0x1C,0x2C,  0x0F,0x0C,0x2C,0x30,  0x0F,0x02,0x21,0x30],
        "boss_id": 2,
        "en_xy": [(88, 96), (160, 168), (88, 176)],
        "grid": [
            "######====######",
            "#WW....==....WW#",
            "#W.,...==...,.W#",
            "#W..V..==..P..W#",
            "#W.....==.....W#",
            "###..======..###",
            "#WW..===========#",
            "#WW..===========#",
            "###..======..###",
            "#W.....==.....W#",
            "#W.,B..==..B,.W#",
            "#WW....==....WW#",
            "######====######",
        ],
    },
    # Room 4: (1,1) ASHEN CROSSROADS (CENTER HUB!) — Monolith Crown Portal (Boss 9) at (7, 2)!
    {
        "name": "ASHEN HUB     ",
        "pal": [0x0F,0x00,0x10,0x30,  0x0F,0x07,0x17,0x27,  0x0F,0x0C,0x2C,0x30,  0x0F,0x05,0x16,0x27],
        "boss_id": 9,
        "en_xy": [(88, 88), (192, 168), (128, 64)],
        "grid": [
            "######====######",
            "#.,..======..,.#",
            "#.B..==V===..B.#",
            "#....======....#",
            "#..P.======.P..#",
            "###..======..###",
            "=====D.==.R=====",
            "=====..==..=====",
            "###..======..###",
            "#.,..======..,.#",
            "#.B..==FF==..P.#",
            "#.,..======..,.#",
            "######====######",
        ],
    },
    # Room 5: (2,1) CRYO-SPIRE RIDGE (E) — Boss 6 Vault (SOLARIS SERAPH — Bullet Hell!) behind Chasm!
    {
        "name": "CRYO RIDGE    ",
        "pal": [0x0F,0x01,0x21,0x30,  0x0F,0x0C,0x2C,0x3C,  0x0F,0x02,0x22,0x30,  0x0F,0x04,0x24,0x30],
        "boss_id": 6,
        "en_xy": [(80, 96), (176, 96), (144, 176)],
        "grid": [
            "######====######",
            "#.,..======..,.#",
            "#.B..==..==..P.#",
            "#....==..==....#",
            "#..P.==CC==.R..#",
            "###..======..###",
            "=====..CC..V...#",
            "=====..CC......#",
            "###..======..###",
            "#.,..==..==..,.#",
            "#.B..==..==..B.#",
            "#....======....#",
            "######====######",
        ],
    },
    # Room 6: (0,2) RUST CANYON QUARRY (SW) — BOSS 1 VAULT (FERRO-MAW!)
    {
        "name": "RUST CANYON   ",
        "pal": [0x0F,0x07,0x17,0x30,  0x0F,0x06,0x16,0x27,  0x0F,0x0C,0x2C,0x30,  0x0F,0x05,0x16,0x27],
        "pal_healed": [0x0F,0x08,0x27,0x30,  0x0F,0x07,0x27,0x37,  0x0F,0x0C,0x2C,0x30,  0x0F,0x0B,0x2A,0x30],
        "boss_id": 1,
        "en_xy": [(88, 104), (168, 160), (96, 176)],
        "grid": [
            "######====######",
            "#.,..======..,.#",
            "#.B..==..==..B.#",
            "#....==..==....#",
            "#..P.======..P.#",
            "###..======..###",
            "#..V.===========",
            "#....===========",
            "###..======..###",
            "#.,..======..,.#",
            "#.B..==..==..B.#",
            "#.,..======..,.#",
            "################",
        ],
    },
    # Room 7: (1,2) IRON BASTION ROAD (S) — Boss 8 Vault (ARCHON KRAAL) + Hidden Pilot Shrine!
    {
        "name": "IRON BASTION  ",
        "pal": [0x0F,0x00,0x10,0x30,  0x0F,0x06,0x16,0x27,  0x0F,0x0C,0x2C,0x37,  0x0F,0x05,0x16,0x27],
        "boss_id": 8,
        "en_xy": [(72, 96), (176, 96), (120, 176)],
        "grid": [
            "######====######",
            "#.,..======..,.#",
            "#.P..======..P.#",
            "#....======.V..#",
            "#..B.======.B..#",
            "###..======..###",
            "=====..==..=====",
            "=====..==..=====",
            "###..==FF==..###",
            "#.,..#....#..,.#",
            "#.B..#..S.#..B.#",
            "#.,..######..,.#",
            "######GGGG######",
        ],
    },
    # Room 8: (2,2) TRENCH OF SIGHS SHORE (SE) — Boss 7 Vault (LEVIATHAN-07)!
    {
        "name": "TRENCH SHORE  ",
        "pal": [0x0F,0x0C,0x1C,0x30,  0x0F,0x01,0x11,0x21,  0x0F,0x0C,0x2C,0x30,  0x0F,0x02,0x21,0x30],
        "boss_id": 7,
        "en_xy": [(72, 96), (144, 152), (88, 176)],
        "grid": [
            "######====######",
            "#.,..======..WW#",
            "#.B..==..==.WWW#",
            "#....==..==.WWW#",
            "#..P.======..WW#",
            "###..======..WW#",
            "=====..V...WWWW#",
            "=====..P...WWWW#",
            "###..======..WW#",
            "#.,..==..==.WWW#",
            "#.B..==..==.WWW#",
            "#.,..======WWWW#",
            "################",
        ],
    },
]

# Fix Room 3 rows 6..7 length to exact 16 chars
for r in ROOMS:
    r["grid"] = [row[:16] for row in r["grid"]]
    assert len(r["grid"]) == 13
    for row in r["grid"]:
        assert len(row) == 16, f"Bad row len {len(row)} in {r['name']}: {row}"

# =====================================================================
# BOSS 1: FERRO-MAW QUARRY ARENA (32x13 Metatiles = 512x208 Scrolling!)
# Uses 2 NES Nametables side-by-side ($2000 Left + $2400 Right)
# Legend:
#   '.' = Cavern air (dark quarry backdrop)
#   '#' = Steel Quarry Wall / Solid Floor
#   '=' = Steel Scaffolding Girder (One-way jump-through platform!)
#   'H' = Steel Ladder (Climbable Up/Down + stand on top!)
#   'K' = Overhead Crane Pulley Hook (Visual anchor for Hanging Crates)
#   '~' = Molten Slag Pit (Hazards at bottom chasm gaps)
# =====================================================================
QUARRY_ARENA = [
    "################################",  # row 0  (y=32)  Ceiling steel beam
    "#......K................K......#",  # row 1  (y=48)  Crane anchors at mx=7 & mx=24
    "#..............................#",  # row 2  (y=64)
    "#...===H==............==H===...#",  # row 3  (y=80)  Upper tier girders (ladders flush through top!)
    "#......H..============..H......#",  # row 4  (y=96)  Center upper bridge + ladders
    "#......H................H......#",  # row 5  (y=112)
    "#..==H======........======H==..#",  # row 6  (y=128) Mid tier girders (ladders flush through top!)
    "#....H....................H....#",  # row 7  (y=144)
    "#....H....============....H....#",  # row 8  (y=160) Mid-low center bridge
    "#....H....................H....#",  # row 9  (y=176)
    "#========..==========..========#",  # row 10 (y=192) Main quarry catwalk floor
    "######~~~~~~~~~~~~~~~~~~~~######",  # row 11 (y=208) Slag chasm below catwalk gaps
    "################################",  # row 12 (y=224) Bedrock bottom
]
assert len(QUARRY_ARENA) == 13
for row in QUARRY_ARENA:
    assert len(row) == 32
