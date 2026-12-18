#!/usr/bin/env python3
"""
COLOSSUS ZERO 3D — 3D Scaled Sprite Renderer, HUD Font, Math Tables & Audio Compiler

Generates:
  gen/chr_rom.bin       512 KiB CHR-ROM (256 KiB BG ExGrafix + 256 KiB HUD Font & 3D Sprites)
  gen/tables.inc        6502 assembly lookup tables for 3D projection, movement & scrolling
  gen/sound_data.inc    2A03 orchestral music & SFX from Colossus Zero
  gen/previews/sprites_sheet.png  Visual sheet of 3D scaled & rotated Mech / Pilot / Hound
"""
import math
import os
import sys
import numpy as np
from PIL import Image

# Import Colossus Zero's authentic music generator!
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))
from tools.music_gen import nes_period_table, build_songs

os.makedirs("gen/previews", exist_ok=True)


def encode_nes_tile(px8x8):
    """Encode 8x8 array of 0..3 into 16-byte NES 2bpp planar tile."""
    out = bytearray(16)
    for y in range(8):
        p0 = 0
        p1 = 0
        for x in range(8):
            v = int(px8x8[y][x]) & 3
            p0 = (p0 << 1) | (v & 1)
            p1 = (p1 << 1) | ((v >> 1) & 1)
        out[y] = p0
        out[y + 8] = p1
    return bytes(out)


def pat_to_tile(rows, cmap={'.': 0, '1': 1, '2': 2, '3': 3}):
    assert len(rows) == 8
    return encode_nes_tile([[cmap[c] for c in r] for r in rows])


# =========================================================================
# 1. CRISP 8x8 ARCADE FONT + HUD / COMPASS ICONS (1KB Bank 256 = 64 tiles)
#    Wait: full ASCII $20..$5F = 64 tiles! Let's map:
#    Tile $00 = blank space (' '), $01..$3F = ASCII $21..$5F,
#    OR better: use 2KB (Banks 256..257 = 128 tiles) so ASCII codes $20..$5F
#    match their EXACT ASCII byte values with zero offset math!
# =========================================================================
FONT_5X7 = {
    ' ': ["00000","00000","00000","00000","00000","00000","00000"],
    '!': ["00100","00100","00100","00100","00100","00000","00100"],
    '#': ["01010","11111","01010","01010","11111","01010","00000"],
    '+': ["00000","00100","00100","11111","00100","00100","00000"],
    '-': ["00000","00000","00000","11111","00000","00000","00000"],
    '.': ["00000","00000","00000","00000","00000","01100","01100"],
    '/': ["00001","00010","00010","00100","01000","01000","10000"],
    '0': ["01110","10011","10101","10101","11001","10001","01110"],
    '1': ["00100","01100","00100","00100","00100","00100","01110"],
    '2': ["01110","10001","00001","00110","01000","10000","11111"],
    '3': ["11110","00001","00001","01110","00001","00001","11110"],
    '4': ["00010","00110","01010","10010","11111","00010","00010"],
    '5': ["11111","10000","11110","00001","00001","10001","01110"],
    '6': ["01110","10000","11110","10001","10001","10001","01110"],
    '7': ["11111","00001","00010","00100","01000","01000","01000"],
    '8': ["01110","10001","10001","01110","10001","10001","01110"],
    '9': ["01110","10001","10001","01111","00001","00010","01100"],
    ':': ["00000","00100","00100","00000","00100","00100","00000"],
    'A': ["01110","10001","10001","11111","10001","10001","10001"],
    'B': ["11110","10001","10001","11110","10001","10001","11110"],
    'C': ["01110","10001","10000","10000","10000","10001","01110"],
    'D': ["11100","10010","10001","10001","10001","10010","11100"],
    'E': ["11111","10000","10000","11110","10000","10000","11111"],
    'F': ["11111","10000","10000","11110","10000","10000","10000"],
    'G': ["01110","10001","10000","10111","10001","10001","01111"],
    'H': ["10001","10001","10001","11111","10001","10001","10001"],
    'I': ["01110","00100","00100","00100","00100","00100","01110"],
    'J': ["00111","00010","00010","00010","10010","10010","01100"],
    'K': ["10001","10010","10100","11000","10100","10010","10001"],
    'L': ["10000","10000","10000","10000","10000","10000","11111"],
    'M': ["10001","11011","10101","10101","10001","10001","10001"],
    'N': ["10001","11001","10101","10011","10001","10001","10001"],
    'O': ["01110","10001","10001","10001","10001","10001","01110"],
    'P': ["11110","10001","10001","11110","10000","10000","10000"],
    'Q': ["01110","10001","10001","10001","10101","10010","01101"],
    'R': ["11110","10001","10001","11110","10100","10010","10001"],
    'S': ["01111","10000","10000","01110","00001","00001","11110"],
    'T': ["11111","00100","00100","00100","00100","00100","00100"],
    'U': ["10001","10001","10001","10001","10001","10001","01110"],
    'V': ["10001","10001","10001","10001","10001","01010","00100"],
    'W': ["10001","10001","10001","10101","10101","11011","10001"],
    'X': ["10001","10001","01010","00100","01010","10001","10001"],
    'Y': ["10001","10001","01010","00100","00100","00100","00100"],
    'Z': ["11111","00001","00010","00100","01000","10000","11111"],
    '>': ["10000","11000","11100","11110","11100","11000","10000"],
    '<': ["00001","00011","00111","01111","00111","00011","00001"],
    '[': ["01110","01000","01000","01000","01000","01000","01110"],
    ']': ["01110","00010","00010","00010","00010","00010","01110"],
}


def build_hud_font_2kb():
    """Build 128 tiles (2KB = banks 256..257) so ASCII $20..$5F work directly!"""
    tiles = [bytes(16) for _ in range(128)]
    # $01: Solid HP bar pip, $02: Empty HP bar pip, $03: Crisp HUD divider bar
    tiles[0x01] = pat_to_tile([
        "........",".333333.",".322223.",".322223.",".322223.",".311113.",".111111.","........"
    ])
    tiles[0x02] = pat_to_tile([
        "........",".111111.",".1....1.",".1....1.",".1....1.",".1....1.",".111111.","........"
    ])
    tiles[0x03] = pat_to_tile([
        "........","........","33333333","22222222","11111111","........","........","........"
    ])
    # $04..$0B: 8-way compass dial icons (N, NE, E, SE, S, SW, W, NW)
    compass = [
        ["...33...","..3333..",".332233.","...22...","...22...","...11...","...11...","........"],
        ["...3333.","....333.","...3233.","..22..3.",".22.....",".1......","........","........"],
        ["........","....33..","....333.","11222333","11222333","....333.","....33..","........"],
        ["........",".1......",".22.....","..22..3.","...3233.","....333.","...3333.","........"],
        ["........","...11...","...11...","...22...","...22...",".332233.","..3333..","...33..."],
        ["........","......1.",".....22.",".3..22..",".3323...",".333....",".3333...","........"],
        ["........","..33....",".333....","33322211","33322211",".333....","..33....","........"],
        [".3333...",".333....",".3323...",".3..22..",".....22.","......1.","........","........"],
    ]
    for i, pat in enumerate(compass):
        tiles[0x04 + i] = pat_to_tile(pat)

    for code in range(0x20, 0x60):
        g = FONT_5X7.get(chr(code))
        if not g:
            continue
        px = [[0]*8 for _ in range(8)]
        for ry in range(7):
            for rx in range(5):
                if g[ry][rx] == '1':
                    if ry + 1 < 8 and rx + 2 < 8:
                        px[ry + 1][rx + 2] = 1
        for ry in range(7):
            for rx in range(5):
                if g[ry][rx] == '1':
                    # Shift down 1px only if bottom row fits; keeps top scanline crisp!
                    ty = min(7, ry + 1)
                    px[ty][rx + 1] = 3
        tiles[code] = encode_nes_tile(px)
    return b"".join(tiles)


# =========================================================================
# 2. TRUE 3D MINI-VOXEL/ELLIPSOID SPRITE RENDERER (6 SCALES x 5 YAWS x 2 WALK)
#    Outputs 8x16 NES sprite banks (1KB = 32 8x16 sprites per scale+frame!)
# =========================================================================
def render_3d_sprite(parts, yaw_deg, width, height, scale):
    """
    2x2 Supersampled analytic ray-primitive 3D sprite rasterizer with crisp
    pixel-art silhouette dark-contour outlines!
    parts: list of (cx, cy, cz, rx, ry, rz, color_idx, shape)
    """
    sw, sh = width * 2, height * 2
    ss_img = np.zeros((sh, sw), dtype=np.uint8)
    zbuf = np.full((sh, sw), -1e9, dtype=np.float32)

    rad = math.radians(yaw_deg)
    ct, st = math.cos(rad), math.sin(rad)
    se, ce = math.sin(math.radians(26.0)), math.cos(math.radians(26.0))
    lx, ly, lz = -0.42, 0.58, 0.70

    cx0 = sw * 0.5
    cy0 = sh - 4.0
    s2 = scale * 2.0

    dx_r, dy_r, dz_r = st*ce, -ct*ce, -se
    rx_b, ry_b, rz_b = ct, st, 0.0
    ux_b, uy_b, uz_b = -st*se, ct*se, -ce

    for (px, py, pz, rx, ry, rz, col, shape) in parts:
        xr_c = ct*px + st*py
        yr_c = -st*px + ct*py
        u_c = cx0 + xr_c * s2
        v_c = cy0 + (yr_c * se - pz * ce) * s2
        rmax = max(rx, ry, rz) * 1.55 * s2 + 3.0
        ix0 = max(0, int(u_c - rmax))
        ix1 = min(sw - 1, int(u_c + rmax))
        iy0 = max(0, int(v_c - rmax))
        iy1 = min(sh - 1, int(v_c + rmax))

        for sy in range(iy0, iy1 + 1):
            dv = (sy + 0.5 - cy0) / s2
            for sx in range(ix0, ix1 + 1):
                du = (sx + 0.5 - cx0) / s2
                ox = du*rx_b + dv*ux_b - 50.0*dx_r - px
                oy = du*ry_b + dv*uy_b - 50.0*dy_r - py
                oz = du*rz_b + dv*uz_b - 50.0*dz_r - pz

                hit = False
                t_hit = 1e9
                nx = ny = nz = 0.0

                if shape == "ellipsoid":
                    a = (dx_r/rx)**2 + (dy_r/ry)**2 + (dz_r/rz)**2
                    b = 2.0 * ((ox*dx_r)/(rx*rx) + (oy*dy_r)/(ry*ry) + (oz*dz_r)/(rz*rz))
                    c = (ox/rx)**2 + (oy/ry)**2 + (oz/rz)**2 - 1.0
                    disc = b*b - 4.0*a*c
                    if disc >= 0.0:
                        t = (-b - math.sqrt(disc)) / (2.0 * a)
                        if t > 0.0:
                            hit = True
                            t_hit = t
                            hx, hy, hz = ox + t*dx_r, oy + t*dy_r, oz + t*dz_r
                            nx, ny, nz = hx/(rx*rx), hy/(ry*ry), hz/(rz*rz)
                else:  # "box"
                    tmin, tmax = -1e9, 1e9
                    hn = (0.0, 0.0, 0.0)
                    for axis, (o_a, d_a, r_a) in enumerate(((ox,dx_r,rx),(oy,dy_r,ry),(oz,dz_r,rz))):
                        if abs(d_a) < 1e-6:
                            if abs(o_a) > r_a:
                                tmin = 1e9; break
                        else:
                            t1 = (-r_a - o_a) / d_a
                            t2 = ( r_a - o_a) / d_a
                            sign = -1.0
                            if t1 > t2:
                                t1, t2 = t2, t1
                                sign = 1.0
                            if t1 > tmin:
                                tmin = t1
                                hn = (sign if axis==0 else 0.0,
                                      sign if axis==1 else 0.0,
                                      sign if axis==2 else 0.0)
                            if t2 < tmax:
                                tmax = t2
                    if tmin <= tmax and tmin > 0.0:
                        hit = True
                        t_hit = tmin
                        nx, ny, nz = hn

                if hit:
                    closeness = -t_hit
                    if closeness > zbuf[sy, sx]:
                        zbuf[sy, sx] = closeness
                        nl = math.sqrt(nx*nx + ny*ny + nz*nz) + 1e-6
                        nx /= nl; ny /= nl; nz /= nl
                        cnx = ct*nx + st*ny
                        cny = -st*nx + ct*ny
                        cnz = nz
                        ndotl = max(0.0, cnx*lx + cny*ly + cnz*lz)
                        if col == 3 or col == 4:
                            out_c = 3
                        elif col == 2:
                            out_c = 3 if ndotl > 0.84 else (2 if ndotl > 0.28 else 1)
                        else:
                            out_c = 2 if ndotl > 0.78 else 1
                        ss_img[sy, sx] = out_c

    # 2x2 downsample preserving bright accents (eyes/visors) & clean silhouettes!
    img = np.zeros((height, width), dtype=np.uint8)
    for y in range(height):
        for x in range(width):
            block = ss_img[y*2:y*2+2, x*2:x*2+2].ravel()
            nz_vals = block[block > 0]
            if len(nz_vals) >= 2:
                # Preserve glowing visor/eye highlights even on 1-2 subpixels
                if np.any(nz_vals == 3) and np.sum(nz_vals == 3) >= 2:
                    img[y, x] = 3
                else:
                    # Pick most common non-zero shade (ties favor darker contour)
                    vals, cnts = np.unique(nz_vals, return_counts=True)
                    img[y, x] = int(vals[np.argmax(cnts)])

    # Crisp SNES-style dark rim contour on midtone (color=2) silhouette edges!
    out = img.copy()
    for y in range(height):
        for x in range(width):
            if img[y, x] == 2:
                # Check 4-neighbors for transparent background -> sharpen with dark shade 1
                touches_bg = (
                    (x == 0 or img[y, x - 1] == 0) or
                    (x == width - 1 or img[y, x + 1] == 0) or
                    (y == 0 or img[y - 1, x] == 0) or
                    (y == height - 1 or img[y + 1, x] == 0)
                )
                if touches_bg:
                    # Keep top-left sunlit rim bright; outline bottom/right/sides cleanly
                    if (x == width - 1 or img[y, x + 1] == 0) or (y == height - 1 or img[y + 1, x] == 0):
                        out[y, x] = 1
    return out


def mech_parts(walk_frame):
    """Enriched MK-IV Aegis Strider Mech 3D model (knee guards, pauldrons, reactor core)."""
    stride = 2.6 if walk_frame == 1 else -1.0
    lift_l = 1.6 if walk_frame == 1 else 0.0
    lift_r = 0.0 if walk_frame == 1 else 1.3
    return [
        # Heavy armored feet & ankle thrusters
        (-3.3,  stride + 0.5, 1.4 + lift_l, 2.1, 3.1, 1.5, 1, "box"),
        ( 3.3, -stride + 0.5, 1.4 + lift_r, 2.1, 3.1, 1.5, 1, "box"),
        # Articulated shins + bright knee armor plates
        (-3.2,  stride*0.6, 4.8 + lift_l*0.6, 1.8, 2.1, 2.7, 2, "box"),
        ( 3.2, -stride*0.6, 4.8 + lift_r*0.6, 1.8, 2.1, 2.7, 2, "box"),
        (-3.2,  stride*0.6 + 1.8, 5.8 + lift_l*0.6, 1.3, 0.9, 1.2, 1, "box"),
        ( 3.2, -stride*0.6 + 1.8, 5.8 + lift_r*0.6, 1.3, 0.9, 1.2, 1, "box"),
        # Armored pelvis & waist Hydraulics
        ( 0.0,  0.0, 7.6, 4.2, 2.9, 1.6, 1, "box"),
        # Sculpted main cockpit hull + chest reactor plate
        ( 0.0,  0.2, 11.4, 5.2, 4.3, 3.5, 2, "ellipsoid"),
        ( 0.0,  3.7, 9.8,  2.2, 1.2, 1.1, 1, "box"),
        # Glowing white/cyan front cockpit visor (+Y)
        ( 0.0,  4.0, 12.4, 3.1, 1.2, 1.4, 3, "box"),
        # Back twin jump-jet thruster pack (-Y)
        ( 0.0, -3.9, 11.4, 3.3, 1.9, 2.5, 1, "box"),
        (-1.9, -5.2, 10.0, 1.0, 1.0, 1.2, 3, "ellipsoid"),
        ( 1.9, -5.2, 10.0, 1.0, 1.0, 1.2, 3, "ellipsoid"),
        # Armored shoulder pauldrons & twin autocannon pods
        (-6.4,  0.0, 13.0, 2.0, 3.0, 2.4, 2, "box"),
        ( 6.4,  0.0, 13.0, 2.0, 3.0, 2.4, 2, "box"),
        (-6.4,  0.0, 15.0, 1.8, 2.2, 0.8, 1, "box"),
        ( 6.4,  0.0, 15.0, 1.8, 2.2, 0.8, 1, "box"),
        # Forward twin cannon barrels (+Y)
        (-6.4,  3.8, 13.0, 0.9, 2.5, 0.9, 3, "box"),
        ( 6.4,  3.8, 13.0, 0.9, 2.5, 0.9, 3, "box"),
        # Top sensor crest & radar fin
        ( 0.0, -0.4, 15.4, 1.8, 2.4, 1.3, 3, "box"),
    ]


def pilot_parts(walk_frame):
    """Enriched Pilot Kael 3D model (Flight suit=1, Crimson scarf/armor=2, Visor/Gun=3)."""
    stride = 2.1 if walk_frame == 1 else -0.9
    return [
        (-1.6,  stride, 1.8, 1.2, 1.5, 2.2, 1, "box"),
        ( 1.6, -stride, 1.8, 1.2, 1.5, 2.2, 1, "box"),
        ( 0.0,  0.0, 6.2, 2.5, 1.9, 2.9, 1, "box"),
        # Compact back jet-pack
        ( 0.0, -2.0, 6.4, 1.7, 1.0, 2.0, 2, "box"),
        # Crimson scarf collar + flowing dynamic tail (-Y)
        ( 0.0,  0.2, 8.9, 2.7, 2.1, 1.0, 2, "ellipsoid"),
        ( 0.7, -2.8, 8.4 - (0.7 if walk_frame else 0.0), 1.4, 2.6, 0.8, 2, "box"),
        # Sculpted Ranger Helmet + Bright Visor (+Y)
        ( 0.0,  0.0, 11.6, 2.5, 2.4, 2.4, 2, "ellipsoid"),
        ( 0.0,  2.0, 11.6, 1.7, 1.1, 1.2, 3, "box"),
        # Right arm + Glowing Plasma Sidearm (+Y)
        ( 2.9,  1.2, 6.6, 1.0, 1.9, 1.0, 1, "box"),
        ( 2.9,  3.3, 6.9, 0.8, 1.6, 0.8, 3, "box"),
        (-2.9, -stride*0.5, 6.4, 1.0, 1.1, 1.7, 1, "box"),
    ]


def hound_parts(walk_frame):
    """Biome Enemy 0: Armored Rust-Hound (Caldera, Hub, Rust Canyon, Iron Bastion)."""
    st = 2.2 if walk_frame == 1 else -1.6
    return [
        (-3.1,  3.0 + st, 2.0, 1.3, 1.3, 2.3, 1, "box"),
        ( 3.1,  3.0 - st, 2.0, 1.3, 1.3, 2.3, 1, "box"),
        (-3.1, -3.1 - st, 2.0, 1.3, 1.3, 2.3, 1, "box"),
        ( 3.1, -3.1 + st, 2.0, 1.3, 1.3, 2.3, 1, "box"),
        ( 0.0,  0.0, 5.6, 3.9, 5.2, 2.9, 2, "ellipsoid"),
        ( 0.0, -0.8, 8.4, 1.5, 3.8, 1.4, 1, "box"),
        # Whip tail behind (-Y)
        ( 0.0, -5.8, 6.2 + (0.8 if walk_frame else 0.0), 0.9, 2.2, 0.9, 1, "box"),
        # Snarling armored skull (+Y)
        ( 0.0,  5.4, 6.9, 2.9, 2.7, 2.5, 2, "box"),
        (-1.4,  7.6, 7.6, 0.9, 0.8, 0.8, 3, "box"),
        ( 1.4,  7.6, 7.6, 0.9, 0.8, 0.8, 3, "box"),
        ( 0.0,  7.7, 5.5, 1.9, 1.1, 0.8, 3, "box"),
    ]


def stalker_parts(walk_frame):
    """Biome Enemy 1: 6-Legged Spore Stalker / Dune Crawler (Sporewood & Glass Dunes)."""
    st = 1.8 if walk_frame == 1 else -1.5
    bob = 0.6 if walk_frame == 1 else 0.0
    return [
        # 6 spider-like chitinous legs
        (-4.8,  3.2 + st, 2.2, 1.1, 1.1, 2.4, 1, "box"),
        ( 4.8,  3.2 - st, 2.2, 1.1, 1.1, 2.4, 1, "box"),
        (-5.4,  0.0 - st, 2.2, 1.1, 1.1, 2.4, 1, "box"),
        ( 5.4,  0.0 + st, 2.2, 1.1, 1.1, 2.4, 1, "box"),
        (-4.5, -3.2 + st, 2.2, 1.1, 1.1, 2.4, 1, "box"),
        ( 4.5, -3.2 - st, 2.2, 1.1, 1.1, 2.4, 1, "box"),
        # Broad armored fungal/chitin carapace
        ( 0.0, -0.4, 5.8 + bob, 4.6, 4.8, 2.8, 2, "ellipsoid"),
        # Bioluminescent glowing spore sac dome on back!
        ( 0.0, -1.2, 8.6 + bob, 2.8, 3.0, 2.2, 3, "ellipsoid"),
        # Twin forward pincer mandibles (+Y)
        (-2.2,  5.2, 4.8 + bob, 1.0, 2.4, 1.0, 1, "box"),
        ( 2.2,  5.2, 4.8 + bob, 1.0, 2.4, 1.0, 1, "box"),
        # Triple glowing optic cluster (+Y)
        ( 0.0,  4.4, 6.2 + bob, 2.2, 1.0, 1.0, 3, "box"),
    ]


def drone_parts(walk_frame):
    """Biome Enemy 2: Hovering Cryo / Aqua Sentinel Drone (Aqueduct, Cryo Ridge, Trench)."""
    hov = 1.4 if walk_frame == 1 else 0.0
    wing_z = 8.4 + hov
    return [
        # Floating glowing plasma thruster ring beneath
        ( 0.0,  0.0, 3.6 + hov, 2.4, 2.4, 0.9, 3, "ellipsoid"),
        # Armored spherical sentinel core
        ( 0.0,  0.0, 7.6 + hov, 3.8, 3.8, 3.6, 2, "ellipsoid"),
        # Top antenna dome fin
        ( 0.0, -0.5, 11.4 + hov, 1.2, 2.6, 1.4, 1, "box"),
        # Twin swept hydro/cryo stabilizer wings (left & right)
        (-5.6, -0.8, wing_z, 2.6, 2.2, 1.0, 1, "box"),
        ( 5.6, -0.8, wing_z, 2.6, 2.2, 1.0, 1, "box"),
        (-6.2, -0.8, wing_z + 0.6, 1.2, 1.8, 0.7, 3, "box"),
        ( 6.2, -0.8, wing_z + 0.6, 1.2, 1.8, 0.7, 3, "box"),
        # Large glowing cyclops scanner optic facing +Y!
        ( 0.0,  3.5, 7.8 + hov, 1.8, 1.2, 1.8, 3, "ellipsoid"),
    ]


def crab_parts(wf):
    """Caldera: Cinder Crab. Wide, low shell with a molten dome and raised claws."""
    st = 1.2 if wf == 1 else -1.2
    return [
        (-5.2,  1.8 + st, 1.8, 1.0, 1.0, 1.9, 1, "box"),
        ( 5.2,  1.8 - st, 1.8, 1.0, 1.0, 1.9, 1, "box"),
        (-5.2, -2.2 - st, 1.8, 1.0, 1.0, 1.9, 1, "box"),
        ( 5.2, -2.2 + st, 1.8, 1.0, 1.0, 1.9, 1, "box"),
        ( 0.0,  0.0, 4.6, 5.8, 4.2, 2.6, 2, "ellipsoid"),
        ( 0.0, -0.6, 7.2, 2.6, 2.4, 1.8, 3, "ellipsoid"),
        (-5.2,  4.6, 5.6, 1.9, 2.2, 1.9, 2, "ellipsoid"),
        ( 5.2,  4.6, 5.6, 1.9, 2.2, 1.9, 2, "ellipsoid"),
        (-1.5,  4.2, 6.6, 0.8, 0.8, 1.0, 3, "box"),
        ( 1.5,  4.2, 6.6, 0.8, 0.8, 1.0, 3, "box"),
    ]


def scorpion_parts(wf):
    """Glass Dunes: Glass Scorpion. Segmented tail arched over the back, lit stinger."""
    st = 1.4 if wf == 1 else -1.4
    sway = 0.6 if wf == 1 else -0.6
    return [
        (-4.0,  2.4 + st, 1.6, 1.0, 1.0, 1.7, 1, "box"),
        ( 4.0,  2.4 - st, 1.6, 1.0, 1.0, 1.7, 1, "box"),
        (-4.0, -1.6 - st, 1.6, 1.0, 1.0, 1.7, 1, "box"),
        ( 4.0, -1.6 + st, 1.6, 1.0, 1.0, 1.7, 1, "box"),
        ( 0.0,  0.4, 3.8, 3.0, 4.6, 2.0, 2, "ellipsoid"),
        (-3.2,  5.8, 3.6, 1.2, 2.2, 1.2, 2, "box"),
        ( 3.2,  5.8, 3.6, 1.2, 2.2, 1.2, 2, "box"),
        ( 0.0, -5.0, 5.6, 1.5, 1.5, 1.7, 2, "ellipsoid"),
        ( sway, -6.0, 8.8, 1.4, 1.4, 1.8, 2, "ellipsoid"),
        ( sway, -4.4, 12.0, 1.3, 1.8, 1.4, 1, "ellipsoid"),
        ( sway, -1.8, 13.2, 1.1, 1.6, 1.1, 3, "ellipsoid"),
        ( 0.0,  4.4, 5.0, 1.5, 0.8, 0.8, 3, "box"),
    ]


def golem_parts(wf):
    """Cryo Ridge: Frost Golem. Hunched, heavy fists, crystal spikes on its back."""
    st = 1.6 if wf == 1 else -1.6
    return [
        (-2.4,  st, 2.2, 1.7, 1.8, 2.3, 1, "box"),
        ( 2.4, -st, 2.2, 1.7, 1.8, 2.3, 1, "box"),
        ( 0.0,  0.0, 8.4, 4.4, 3.2, 4.0, 2, "ellipsoid"),
        (-5.4, -st + 0.8, 6.2, 1.8, 1.9, 3.4, 2, "box"),
        ( 5.4,  st + 0.8, 6.2, 1.8, 1.9, 3.4, 2, "box"),
        (-3.2, -2.2, 14.0, 0.9, 0.9, 2.8, 3, "box"),
        ( 0.0, -2.6, 15.4, 1.1, 1.1, 3.4, 3, "box"),
        ( 3.2, -2.2, 14.0, 0.9, 0.9, 2.8, 3, "box"),
        ( 0.0,  2.6, 11.6, 2.0, 1.5, 1.6, 1, "box"),
        ( 0.0,  4.0, 11.8, 1.5, 0.7, 0.7, 3, "box"),
    ]


def walker_parts(wf):
    """Rust Canyon: Scrap Walker. Salvaged turret on two long legs."""
    st = 2.2 if wf == 1 else -2.2
    return [
        (-2.8,  st + 0.6, 0.9, 1.5, 2.2, 0.9, 1, "box"),
        ( 2.8, -st + 0.6, 0.9, 1.5, 2.2, 0.9, 1, "box"),
        (-2.8,  st * 0.5, 4.6, 0.9, 1.0, 3.4, 1, "box"),
        ( 2.8, -st * 0.5, 4.6, 0.9, 1.0, 3.4, 1, "box"),
        ( 0.0,  0.0, 10.4, 3.8, 3.6, 2.9, 2, "box"),
        ( 0.0, -3.9, 11.4, 2.2, 1.0, 1.8, 1, "box"),
        ( 4.6,  2.0, 10.2, 0.9, 4.4, 0.9, 1, "box"),
        ( 4.6,  6.4, 10.2, 1.0, 0.7, 1.0, 3, "box"),
        (-0.6,  3.8, 11.2, 1.7, 0.7, 0.9, 3, "box"),
        (-2.0, -1.0, 14.8, 0.5, 0.5, 2.0, 3, "box"),
    ]


def tank_parts(wf):
    """Iron Bastion: Siege Crawler. Twin treads, domed turret, long cannon."""
    roll = 0.9 if wf == 1 else -0.9
    return [
        (-4.8,  0.0, 2.4, 1.8, 6.2, 2.4, 1, "box"),
        ( 4.8,  0.0, 2.4, 1.8, 6.2, 2.4, 1, "box"),
        (-5.2,  roll * 3.0, 4.9, 1.4, 0.8, 0.5, 2, "box"),
        ( 5.2, -roll * 3.0, 4.9, 1.4, 0.8, 0.5, 2, "box"),
        ( 0.0,  0.0, 4.4, 3.4, 5.2, 1.8, 2, "box"),
        ( 0.0, -0.6, 8.0, 3.8, 3.6, 2.8, 2, "ellipsoid"),
        ( 0.0,  5.0, 8.2, 1.1, 4.0, 1.1, 1, "box"),
        ( 0.0,  8.8, 8.2, 1.3, 0.8, 1.3, 3, "box"),
        (-1.9,  2.2, 10.0, 0.9, 0.8, 0.8, 3, "box"),
    ]


def ray_parts(wf):
    """Trench Shore: Abyss Medusa. Floating bell with a lure and trailing tendrils."""
    bob = 1.2 if wf == 1 else 0.0
    sw = 0.9 if wf == 1 else -0.9
    return [
        (-3.0,  sw, 3.6 + bob, 0.7, 0.7, 3.0, 1, "box"),
        ( 3.0, -sw, 3.6 + bob, 0.7, 0.7, 3.0, 1, "box"),
        ( sw, -2.6, 3.2 + bob, 0.7, 0.7, 3.0, 1, "box"),
        (-sw,  2.4, 4.0 + bob, 0.7, 0.7, 2.6, 1, "box"),
        ( 0.0,  0.0, 9.4 + bob, 5.4, 5.0, 3.6, 2, "ellipsoid"),
        ( 0.0,  0.0, 7.0 + bob, 4.6, 4.4, 0.9, 1, "ellipsoid"),
        ( 0.0, -0.4, 12.6 + bob, 2.2, 2.2, 1.4, 3, "ellipsoid"),
        (-2.0,  4.2, 9.2 + bob, 1.0, 0.9, 1.1, 3, "box"),
        ( 2.0,  4.2, 9.2 + bob, 1.0, 0.9, 1.1, 3, "box"),
    ]


# Overworld species, indexed by home room 0..8: (parts, scales for depth sizes 1..4)
ENEMY_SPECIES = [
    (crab_parts,     [0.86, 1.00, 1.12, 1.26]),
    (stalker_parts,  [0.86, 1.00, 1.14, 1.28]),
    (scorpion_parts, [0.86, 1.00, 1.14, 1.28]),
    (drone_parts,    [0.88, 1.02, 1.16, 1.30]),
    (hound_parts,    [0.90, 1.04, 1.18, 1.34]),
    (golem_parts,    [0.90, 1.04, 1.18, 1.32]),
    (walker_parts,   [0.90, 1.04, 1.18, 1.32]),
    (tank_parts,     [0.86, 0.98, 1.10, 1.22]),
    (ray_parts,      [0.90, 1.04, 1.18, 1.32]),
]


def pack_8x16_grid(img, cols, rows_8x16):
    """
    Pack a (cols*8) x (rows_8x16*16) image into 8x16 NES sprite tile pairs!
    In 8x16 mode, each hardware sprite consumes 2 consecutive 8x8 tiles (top, bottom).
    Returns bytes of length cols * rows_8x16 * 32.
    """
    out = bytearray()
    for r in range(rows_8x16):
        for c in range(cols):
            top = img[r*16 : r*16+8, c*8 : c*8+8]
            bot = img[r*16+8 : r*16+16, c*8 : c*8+8]
            out.extend(encode_nes_tile(top))
            out.extend(encode_nes_tile(bot))
    return bytes(out)


def build_entity_banks(parts_fn, cols, rows_8x16, scales):
    """
    Build 12 x 1KB banks (6 scales x 2 walk frames) for an entity.
    Inside each 1KB bank (32 8x16 sprites = 1024 bytes):
      5 yaw angles: 0° (Front), 45° (Front-Right), 90° (Right), 135° (Back-Right), 180° (Back)
      (Angles 225°, 270°, 315° use H-flip in OAM!)
    """
    banks = bytearray()
    preview_imgs = []
    w, h = cols * 8, rows_8x16 * 16
    yaws = [0.0, 45.0, 90.0, 135.0, 180.0]

    for sc_idx, sc in enumerate(scales):
        for wf in range(2):
            bank = bytearray()
            parts = parts_fn(wf)
            row_imgs = []
            for ydeg in yaws:
                img = render_3d_sprite(parts, ydeg, w, h, sc)
                bank.extend(pack_8x16_grid(img, cols, rows_8x16))
                if wf == 0:
                    row_imgs.append(img)
            assert len(bank) <= 1024, f"Sprite bank overflow: {len(bank)} > 1024"
            bank.extend(bytes(1024 - len(bank)))
            banks.extend(bank)
            if wf == 0:
                preview_imgs.append(row_imgs)
    return bytes(banks), preview_imgs


def build_shared_fx_1kb():
    """
    1KB Shared FX Bank (32 8x16 sprites, always mapped to $5127, tile IDs $E0..$FE):
      $E0: Small Shadow (16x8 in top/bottom)
      $E2: Medium Shadow
      $E4: Large Shadow
      $E6: Plasma Bolt (bright cyan/gold orb)
      $E8: Explosion Frame 0
      $EA: Explosion Frame 1
      $EC: Resonance Compass Golden Star
      $EE: Free-Cam Reticle Corner (TL)
      $F0: Vault Beacon Sparkle
    """
    tiles = [bytes(16) for _ in range(64)]  # 64 8x8 tiles = 32 8x16 pairs

    def set_pair(pair_idx, top_pat, bot_pat=None):
        tiles[pair_idx * 2] = pat_to_tile(top_pat)
        tiles[pair_idx * 2 + 1] = pat_to_tile(bot_pat) if bot_pat else bytes(16)

    # Pair 0 ($E0): Small shadow ellipse (in bottom half of 8x16 or top half)
    set_pair(0, [
        "........","........","..1.1...",".1.1.1..","..1.1...","........","........","........"
    ])
    # Pair 1 ($E2): Medium shadow ellipse
    set_pair(1, [
        "........","..1.1.1.",".1.1.1.1","1.1.1.1.",".1.1.1.1","..1.1.1.","........","........"
    ])
    # Pair 2 ($E4): Large shadow (left half + right half with H-flip)
    set_pair(2, [
        "....1.1.","..1.1.1.",".1.1.1.1","1.1.1.1.","1.1.1.1.",".1.1.1.1","..1.1.1.","....1.1."
    ])
    # Pair 3 ($E6): Plasma Autocannon Bolt (glowing core)
    set_pair(3, [
        "........","..2332..",".233332.",".333333.",".233332.","..2332..","........","........"
    ])
    # Pair 4 ($E8): Explosion Frame 0
    set_pair(4, [
        "...3....",".3.2.3..","..232...","3233323.","..232...",".3.2.3..","...3....","........"
    ], [
        ".2...2..","..3.3...","...2....","........","........","........","........","........"
    ])
    # Pair 5 ($EA): Explosion Frame 1
    set_pair(5, [
        ".1...1..","1.2.2.1.",".2...2..","..1.1...",".2...2..","1.2.2.1.",".1...1..","........"
    ])
    # Pair 6 ($EC): Resonance Compass Golden Star
    set_pair(6, [
        "...3....","...3....","..323...","3323233.","..323...","...3....","...3....","........"
    ])
    # Pair 7 ($EE): Free-Cam Crosshair Reticle
    set_pair(7, [
        "3333....","322.....","32......","3.......","........","........","........","........"
    ])
    # Pair 8 ($F0): Thruster Boost Flame
    set_pair(8, [
        "..33....",".3223...",".2212...","..1.1...","........","........","........","........"
    ])
    # Pairs 9-10: long booster flames for the orbital drop intro (2-frame flicker)
    set_pair(9, [
        ".233332.",".233332.",".233332.",".223322.","..2332..","..2332..","..2332..","..2332.."
    ], [
        "..1221..","...22...","...22...","...22...","...11...","...1....","........","........"
    ])
    set_pair(10, [
        "..3333..",".233332.",".233332.","..2332..","..2332..","..1221..","...22...","...21..."
    ], [
        "...1....","........","....1...","........","........","........","........","........"
    ])
    # Pair 12: "!" over an enemy that has just spotted the player
    set_pair(12, [
        "..3333..","..3333..","..3333..","..3333..","..3223..","...22...","........","..3333.."
    ], [
        "..3333..","........","........","........","........","........","........","........"
    ])
    # Pair 11: distant star
    set_pair(11, [
        "........","........","...3....","........","........","........","........","........"
    ])
    # Pairs 13-14 ($DB, $DD): Closed Treasure Chest (16x16)
    chest_closed = [
        "................",
        "................",
        "..111111111111..",
        ".12222333322221.",
        "1233333333333321",
        "1222222222222221",
        "1111113333111111",
        "1222213223122221",
        "1222213333122221",
        "1222221111222221",
        "1212222222222121",
        "1212222222222121",
        "1222222222222221",
        "1111111111111111",
        "................",
        "................",
    ]
    set_pair(13, [r[:8] for r in chest_closed[:8]], [r[:8] for r in chest_closed[8:]])
    set_pair(14, [r[8:] for r in chest_closed[:8]], [r[8:] for r in chest_closed[8:]])
    # Pairs 15-16 ($DF, $E1): Open Treasure Chest (16x16)
    chest_open = [
        "..111111111111..",
        ".12222222222221.",
        "1233333333333321",
        "1111111111111111",
        "11............11",
        "11............11",
        "1111111111111111",
        "1222211111122221",
        "1222222222222221",
        "1212222222222121",
        "1212222222222121",
        "1222222222222221",
        "1111111111111111",
        "................",
        "................",
        "................",
    ]
    set_pair(15, [r[:8] for r in chest_open[:8]], [r[:8] for r in chest_open[8:]])
    set_pair(16, [r[8:] for r in chest_open[:8]], [r[8:] for r in chest_open[8:]])
    # Pair 17 ($E3): Dropped Potion / Draught Flask
    set_pair(17, [
        "........","..1331..","..1221..",".132231.","13233231","13232231","13222231",".111111."
    ])
    # Pair 18 ($E5): Dropped Health Box (medical cross crate)
    set_pair(18, [
        "11111111","12233221","12233221","13333331","13333331","12233221","12233221","11111111"
    ])
    # Pair 19 ($E7): Dropped Health Up Box (heart emblem)
    set_pair(19, [
        "11111111","13322331","13333331","13333331","12333321","12233221","12222221","11111111"
    ])
    # Pair 21 ($EB): Dropped Shield (kite shield, gold rim)
    set_pair(21, [
        ".111111.","13333331","13222231","13233231","13222231",".132231.","..1331..","...11..."
    ])
    # Pair 20 ($E9): "[A]" Prompt icon above closed chest when nearby
    set_pair(20, [
        ".111111.","12233221","12322321","12333321","12322321","12322321","12222221",".111111."
    ], [
        "...33...","...33...","..3333..","...33...","........","........","........","........"
    ])

    return b"".join(tiles)


def save_sprite_preview(mech_prev, pilot_prev, hound_prev):
    """Save visual contact sheet of all 6 scales x 5 angles for visual QA."""
    pal_rgb = {
        "mech":  [(16,12,28), (24,52,188), (64,152,248), (244,248,252)],
        "pilot": [(16,12,28), (28,60,196), (216,44,32),  (248,216,168)],
        "hound": [(16,12,28), (124,24,16), (212,48,28),  (248,184,56)],
    }
    W, H = 560, 440
    canvas = Image.new("RGB", (W, H), (16, 12, 28))
    px = canvas.load()

    def blit(img_arr, ox, oy, pal, zoom=2):
        h, w = img_arr.shape
        for y in range(h):
            for x in range(w):
                c = pal[int(img_arr[y, x])]
                for zy in range(zoom):
                    for zx in range(zoom):
                        if 0 <= ox + x*zoom + zx < W and 0 <= oy + y*zoom + zy < H:
                            px[ox + x*zoom + zx, oy + y*zoom + zy] = c

    # Row 0..5: Mech (scales 0..5, 5 yaws each)
    for sc in range(6):
        for y in range(5):
            blit(mech_prev[sc][y], 8 + y*36, 8 + sc*70, pal_rgb["mech"], zoom=2)
            blit(pilot_prev[sc][y], 200 + y*34, 8 + sc*70, pal_rgb["pilot"], zoom=2)
            blit(hound_prev[sc][y], 380 + y*34, 8 + sc*70, pal_rgb["hound"], zoom=2)

    canvas.save("gen/previews/sprites_sheet.png")


# =========================================================================
# 3. 6502 3D PROJECTION, CAMERA MOVEMENT & SCROLL LOOKUP TABLES
# =========================================================================
def write_tables_inc():
    """
    Generate exact fixed-point 6502 tables synchronized 100% with tools/render_world.c!
    For each (pitch in 0..2, yaw in 0..31):
      Projection in render_world.c:
        U = 224 + sc * ( ct*dx + st*dy)
        V = 206 + sc * ((-st*dx + ct*dy)*se - (wz - 10)*ce)
        closeness = (-st*dx + ct*dy)*ce + (wz - 10)*se
      In 6502 signed 8x8 -> 16-bit multiply (using MMC5 $5205/$5206 unsigned mult
      with sign handling, scaling factor = 64 -> shift right 6 bits!):
        U = 224 + (dx * pu_x + dy * pu_y) / 64
        V = 206 + (dx * pv_x + dy * pv_y - (wz - 10) * pv_z) / 64
        D = 128 + (dx * pd_x + dy * pd_y + (wz - 10) * pd_z) / 64
          where D in [0..255] maps directly to depth nibble [0..15] via (D - 48) >> 4!
      Let's verify range of coefficients * 64:
        max |sc * ct| = 1.62 -> * 64 = 103.68 <= 127 (FITS SIGNED 8-BIT!)
        max |sc * ce| = 1.62 * 0.921 = 1.49 -> * 64 = 95.4 <= 127 (FITS SIGNED 8-BIT!)
        max |ce|      = 0.921 -> * 64 = 58.9 <= 127!
      Check depth nibble mapping:
        In render_world.c: q = floor((closeness + 160) * 14 / 320) + 1
        So if we multiply closeness by 64 * (14 / 320) * 16 = 44.8:
          d_raw = (dx * pd_x + dy * pd_y + (wz - 10) * pd_z) / 64
          where pd_x = round(-st * ce * 44.8), pd_y = round(ct * ce * 44.8), pd_z = round(se * 44.8)
          Then q_exact = ((d_raw + 128) >> 4)!
          Let's double check!
            At closeness = -160: d_raw = -160 * 44.8 / 64 = -112 -> (-112 + 128) >> 4 = 16 >> 4 = 1!
            At closeness =    0: d_raw = 0 -> 128 >> 4 = 8!
            At closeness = +160: d_raw = +112 -> (112 + 128) >> 4 = 240 >> 4 = 15!
          EXACT 1-TO-1 MATCH WITH RENDER_WORLD.C DEPTH BUFFER!!
    """
    pitches = [(50.0, 1.05), (35.0, 1.32), (23.0, 1.62)]

    def s8(v):
        iv = int(round(v))
        iv = max(-127, min(127, iv))
        return iv & 0xFF

    def fmt_tbl(name, vals):
        lines = [f"{name}:"]
        for i in range(0, len(vals), 16):
            lines.append("    .byte " + ",".join(f"${v:02X}" for v in vals[i:i+16]))
        return "\n".join(lines) + "\n"

    pu_x, pu_y = [], []
    pv_x, pv_y, pv_z = [], [], []
    pd_x, pd_y, pd_z = [], [], []

    for deg, sc in pitches:
        se = math.sin(math.radians(deg))
        ce = math.cos(math.radians(deg))
        pv_z.append(s8(sc * ce * 64.0))
        pd_z.append(s8(se * 44.8))
        for yaw in range(32):
            th = yaw * (2.0 * math.pi / 32.0)
            ct, st = math.cos(th), math.sin(th)
            pu_x.append(s8(sc * ct * 64.0))
            pu_y.append(s8(sc * st * 64.0))
            pv_x.append(s8(-sc * st * se * 64.0))
            pv_y.append(s8( sc * ct * se * 64.0))
            pd_x.append(s8(-st * ce * 44.8))
            pd_y.append(s8( ct * ce * 44.8))

    # Camera-relative movement unit vectors (in 8.8 fixed point, speed = 1.25 world units/frame!)
    # Screen RIGHT (+U) in world space = ( ct,  st)
    # Screen DOWN  (+V) in world space = (-st,  ct)
    # Screen UP    (-V) in world space = ( st, -ct)
    # Screen LEFT  (-U) in world space = (-ct, -st)
    # Store cos(theta)*127 and sin(theta)*127 for 32 yaw angles!
    cos32 = [s8(math.cos(y * 2.0 * math.pi / 32.0) * 120.0) for y in range(32)]
    sin32 = [s8(math.sin(y * 2.0 * math.pi / 32.0) * 120.0) for y in range(32)]

    # Row offset tables for 56-wide view (NT & ExRAM), 28-wide depth, and 32-wide NES nametable
    row56_lo = [(y * 56) & 0xFF for y in range(48)]
    row56_hi = [((y * 56) >> 8) & 0xFF for y in range(48)]
    row28_lo = [(y * 28) & 0xFF for y in range(48)]
    row28_hi = [((y * 28) >> 8) & 0xFF for y in range(48)]
    row32_lo = [(y * 32) & 0xFF for y in range(30)]
    row32_hi = [((y * 32) >> 8) & 0xFF for y in range(30)]

    # Pitch-dependent base scale index (0..3) so depth adds +0..+2 -> total 0..5!
    # Pitch 0 (1.05x) -> scales 0..2
    # Pitch 1 (1.32x) -> scales 2..4
    # Pitch 2 (1.62x) -> scales 3..5
    pitch_base_sc = [0, 2, 3]

    # Map relative 32-step facing angle (0..31) -> (pose_idx 0..4, hflip 0/1)
    # 0 = facing South (+Y, toward viewer at yaw=0) -> Front (pose 0)
    # 4 = facing SE -> Front-Right (pose 1)
    # 8 = facing East -> Right (pose 2)
    # 12 = facing NE -> Back-Right (pose 3)
    # 16 = facing North -> Back (pose 4)
    # 20 = facing NW -> Back-Left (pose 3, flip)
    # 24 = facing West -> Left (pose 2, flip)
    # 28 = facing SW -> Front-Left (pose 1, flip)
    dir32_pose = []
    dir32_flip = []
    for a in range(32):
        # Quantize 32 steps into 8 octants (centered at 0,4,8,12,16,20,24,28)
        octant = ((a + 2) & 31) >> 2  # 0..7
        if octant <= 4:
            dir32_pose.append(octant)
            dir32_flip.append(0)
        else:
            dir32_pose.append(8 - octant)
            dir32_flip.append(1)

    with open("gen/tables.inc", "w") as f:
        f.write("; AUTO-GENERATED BY tools/build_assets.py — DO NOT EDIT\n")
        f.write(fmt_tbl("proj_ux", pu_x))
        f.write(fmt_tbl("proj_uy", pu_y))
        f.write(fmt_tbl("proj_vx", pv_x))
        f.write(fmt_tbl("proj_vy", pv_y))
        f.write(fmt_tbl("proj_vz", pv_z))
        f.write(fmt_tbl("proj_dx", pd_x))
        f.write(fmt_tbl("proj_dy", pd_y))
        f.write(fmt_tbl("proj_dz", pd_z))
        f.write(fmt_tbl("cos32_tbl", cos32))
        f.write(fmt_tbl("sin32_tbl", sin32))
        f.write(fmt_tbl("row56_lo", row56_lo))
        f.write(fmt_tbl("row56_hi", row56_hi))
        f.write(fmt_tbl("row28_lo", row28_lo))
        f.write(fmt_tbl("row28_hi", row28_hi))
        f.write(fmt_tbl("row32_lo", row32_lo))
        f.write(fmt_tbl("row32_hi", row32_hi))
        f.write(fmt_tbl("pitch_base_sc", pitch_base_sc))
        f.write(fmt_tbl("dir32_pose", dir32_pose))
        f.write(fmt_tbl("dir32_flip", dir32_flip))
        # Mod-30 lookup table for fast nametable vertical wrap (0..63 -> 0..29)
        f.write(fmt_tbl("mod30_tbl", [i % 30 for i in range(64)]))
        # Yaw-to-compass-icon table (32 yaws -> 0..7 compass icon)
        f.write(fmt_tbl("yaw_compass_tbl", [((y + 2) & 31) >> 2 for y in range(32)]))
        # Yaw degrees string index (32 x 3 chars: "000", "011", ..., "349")
        deg_bytes = []
        for y in range(32):
            d = int(round(y * 360.0 / 32.0)) % 360
            s = f"{d:03d}"
            deg_bytes.extend(ord(c) for c in s)
        f.write(fmt_tbl("yaw_deg_str", deg_bytes))


def write_sound_data_inc():
    """Export Colossus Zero's authentic 2A03 orchestral soundtrack & SFX period tables."""
    periods = nes_period_table()
    songs = build_songs()
    def fmt_bytes(data, label):
        lines = [f"{label}:"]
        for i in range(0, len(data), 16):
            lines.append("    .byte " + ",".join(f"${b:02X}" for b in data[i:i+16]))
        return "\n".join(lines) + "\n"

    with open("gen/sound_data.inc", "w") as f:
        f.write("; COLOSSUS ZERO 3D — 2A03 Audio Data (reused from Colossus Zero)\n")
        f.write(fmt_bytes(bytes(p & 0xFF for p in periods), "nes_period_lo"))
        f.write(fmt_bytes(bytes((p >> 8) & 0x07 for p in periods), "nes_period_hi"))
        f.write(f"SONG_COUNT = {len(songs)}\n")
        f.write("song_speed_tbl:\n    .byte " + ",".join(str(s[2]) for s in songs) + "\n")
        for ch_name in ("p1", "p2", "tri", "noi"):
            f.write(f"song_{ch_name}_lo:\n    .byte " + ",".join(f"<song{i}_{ch_name}" for i in range(len(songs))) + "\n")
            f.write(f"song_{ch_name}_hi:\n    .byte " + ",".join(f">song{i}_{ch_name}" for i in range(len(songs))) + "\n")
        for i, (title, genre, spd, p1s, p2s, tris, nois) in enumerate(songs):
            f.write(f"\n; Track {i}: {title} ({genre})\n")
            f.write(fmt_bytes(p1s, f"song{i}_p1"))
            f.write(fmt_bytes(p2s, f"song{i}_p2"))
            f.write(fmt_bytes(tris, f"song{i}_tri"))
            f.write(fmt_bytes(nois, f"song{i}_noi"))


def main():
    print("Building HUD Font (2 KiB)...")
    hud_font = build_hud_font_2kb()
    assert len(hud_font) == 2048

    print("Rendering 3D Scaled & Rotated Sprites (6 scales x 5 angles x 2 walk frames)...")
    # Scales match Pitch 0 (1.05x) -> Pitch 2 (1.62x) + foreground depth!
    mech_scales  = [0.95, 1.12, 1.30, 1.48, 1.66, 1.85]
    pilot_scales = [0.80, 0.96, 1.12, 1.28, 1.45, 1.62]
    hound_scales = [0.78, 0.92, 1.08, 1.24, 1.40, 1.56]

    mech_banks, mech_prev   = build_entity_banks(mech_parts,  3, 2, mech_scales)   # 12 KB (banks 260..271)
    pilot_banks, pilot_prev = build_entity_banks(pilot_parts, 2, 2, pilot_scales)  # 12 KB (banks 272..283)
    hound_banks, hound_prev = build_entity_banks(hound_parts, 2, 2, hound_scales)  # 12 KB (banks 284..295)
    fx_bank = build_shared_fx_1kb()                                                #  1 KB (bank 259)

    save_sprite_preview(mech_prev, pilot_prev, hound_prev)

    # Assemble complete 512 KiB CHR-ROM:
    #   Banks   0..255 (256 KiB): gen/bg_chr.bin (16,384 unique 8x8 3D BG tiles)
    #   Banks 256..257 (  2 KiB): HUD Font & Icons ($00..$7F)
    #   Bank  258      (  1 KiB): Reserved blank
    #   Bank  259      (  1 KiB): Shared FX Sprites ($5127, tile IDs $E0..$FE)
    #   Banks 260..271 ( 12 KiB): Aegis Mech 3D Sprites (6 scales x 2 frames)
    #   Banks 272..283 ( 12 KiB): Pilot Kael 3D Sprites (6 scales x 2 frames)
    #   Banks 284..295 ( 12 KiB): Rust-Hound 3D Sprites (6 scales x 2 frames)
    #   Banks 296..511 (216 KiB): Zero padding to exact 512 KiB power-of-2
    with open("gen/bg_chr.bin", "rb") as f:
        bg_chr = f.read()
    assert len(bg_chr) == 256 * 1024

    upper_chr = bytearray()
    upper_chr.extend(hud_font)       # banks 256..257 (2 KB)
    upper_chr.extend(bytes(1024))    # bank 258 (1 KB)
    upper_chr.extend(fx_bank)        # bank 259 (1 KB)
    upper_chr.extend(mech_banks)     # banks 260..271 (12 KB)
    upper_chr.extend(pilot_banks)    # banks 272..283 (12 KB)
    upper_chr.extend(hound_banks)    # banks 284..295 (12 KB)
    assert len(upper_chr) <= 256 * 1024
    upper_chr.extend(bytes(256 * 1024 - len(upper_chr)))

    with open("gen/chr_rom.bin", "wb") as f:
        f.write(bg_chr)
        f.write(upper_chr)

    print("Generating 6502 math tables (gen/tables.inc) & audio (gen/sound_data.inc)...")
    write_tables_inc()
    write_sound_data_inc()
    print("SUCCESS! gen/chr_rom.bin (512 KiB), gen/tables.inc, gen/sound_data.inc, gen/previews/sprites_sheet.png")


if __name__ == "__main__":
    main()
