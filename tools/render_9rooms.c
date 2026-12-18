/*
 * COLOSSUS ZERO 3D — High-Fidelity 9-Biome 3D Overworld Renderer (v2 HD Pipeline)
 *
 * Fidelity Upgrades (#1–#4):
 *   1. 96x96 smooth beveled & terraced heightfield + per-pixel procedural world-space
 *      textures (flagstone roads, rock strata, water ripples/foam, molten lava veins,
 *      fluted columns, rune-carved vaults, cardinal exit gateway pylons).
 *   2. 2x2 Supersampled rasterizer (768x608 -> 384x304) with smooth vertex normals,
 *      320x320 3x3 PCF soft shadows, 8-tap Screen-Space Ambient Occlusion (SSAO),
 *      and subtle anti-aliased manga cel-edge silhouette outlines.
 *   3. Tuned 3-step luminance biome palettes + gentle gradient-aware Bayer dithering
 *      (eliminating flat-surface speckle while preserving crisp lighting ramps).
 *   4. Perceptual luminance + edge-weighted tile quantizer with 3-pass bucketed
 *      Lloyd (K-Means) refinement + reserved solid-black Tile 0 (16,384 tiles/quarter).
 *
 * Pre-rendering every view into a shared tile set was inspired by Benj Edwards'
 * BX3D engine for the NES (BX Foundry): https://www.bxfoundry.com/bx3d/
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <math.h>
#ifdef _OPENMP
#include <omp.h>
#endif

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

#define NUM_ROOMS       9
#define NUM_YAW         16
#define NUM_VIEWS       (NUM_ROOMS * NUM_YAW) /* 144 (22.5-deg steps) */
#define VIEW_WT         48
#define VIEW_HT         38
#define VIEW_W          (VIEW_WT * 8)         /* 384 */
#define VIEW_H          (VIEW_HT * 8)         /* 304 */
#define SS_W            (VIEW_W * 2)          /* 768 */
#define SS_H            (VIEW_H * 2)          /* 608 */
#define VIEW_TILES      (VIEW_WT * VIEW_HT)   /* 1824 */
#define VIEW_RAW_SZ     (VIEW_TILES * 2 + (VIEW_WT / 2) * VIEW_HT) /* 4560 bytes */
#define MAX_BG_TILES    16384
#define Q3_BANK_BASE    44                    /* 4KB ExGrafix banks 44..63 in Quarter 3 (sync: build_full_assets.py) */
#define Q3_TILE_BASE    (Q3_BANK_BASE * 256)  /* 11,264 -> offset $2C000 in Q3 */
#define Q3_MAX_TILES    ((64 - Q3_BANK_BASE) * 256) /* 5,120 dedicated tiles for Room 8! */
#define VIEW_BANK_START 28
#define MAX_VIEW_BANKS  56  /* Banks 28..83 = 448 KiB */

/* Heroic 35-deg 3D camera projection (matches 6502 tables 100%!) */
#define CAM_PITCH_DEG   35.0f
#define CAM_SCALE       1.22f
#define U0              192.0f
#define V0              166.0f

#define HF_N            96  /* 96x96 visual terrain mesh (32x32 physics unchanged!) */

typedef struct { uint8_t r, g, b; } RGB;

/* Occlusion steps in pixels, rounded down when stored (same table: occ_step in src/sprites3d.s) */
static const int OCC_STEP[16] = { 0, 8, 12, 16, 20, 24, 28, 32, 40, 48, 56, 64, 80, 96, 128, 160 };

/* Full authentic NES 2C02 64-color NTSC RGB palette */
static const RGB NES_PAL[64] = {
    { 84, 84, 84},{  0, 30,116},{  8, 16,144},{ 48,  0,136},{ 68,  0,100},{ 92,  0, 48},{ 84,  4,  0},{ 60, 24,  0},
    { 32, 42,  0},{  8, 58,  0},{  0, 64,  0},{  0, 60,  0},{  0, 50, 60},{  0,  0,  0},{  0,  0,  0},{  0,  0,  0},
    {152,150,152},{  8, 76,196},{ 48, 50,236},{ 92, 30,228},{136, 20,176},{160, 20,100},{152, 34, 32},{120, 60,  0},
    { 84, 90,  0},{ 40,114,  0},{  8,124,  0},{  0,118, 40},{  0,102,120},{  0,  0,  0},{  0,  0,  0},{  0,  0,  0},
    {236,238,236},{ 76,154,236},{120,124,236},{176, 98,236},{228, 84,236},{236, 88,180},{236,106,100},{212,136, 32},
    {160,170,  0},{116,196,  0},{ 76,208, 32},{ 56,204,108},{ 56,180,204},{ 60, 60, 60},{  0,  0,  0},{  0,  0,  0},
    {236,238,236},{168,204,236},{188,188,236},{212,178,236},{236,174,236},{236,174,212},{236,180,176},{228,196,144},
    {204,210,120},{180,222,120},{168,226,144},{152,226,180},{160,214,228},{160,162,160},{  0,  0,  0},{  0,  0,  0}
};

static const float BAYER4[4][4] = {
    { -0.46875f,  0.03125f, -0.34375f,  0.15625f },
    {  0.28125f, -0.21875f,  0.40625f, -0.09375f },
    { -0.28125f,  0.21875f, -0.40625f,  0.09375f },
    {  0.46875f, -0.03125f,  0.34375f, -0.15625f },
};

/* =========================================================================
 * EXACT 9 ROOMS WITH TUNED 3-STEP LUMINANCE PALETTE RAMPS!
 * BG0: Ground & Carved Roads (col 3 = $30 crisp HUD white + specular rim)
 * BG1: Stratified Biome Cliffs & Boulders
 * BG2: Biome Accent (Magma / Spores / Water / Tech / Crystals — animated!)
 * BG3: RESERVED for boss entrances -- the same hot pink in every room, so the
 *      objective reads at a glance. The encoder never gives BG3 to any other tile.
 *      Keep pinks ($x4/$x5) out of BG0-BG2! Runtime pulse: anim_titan_* in
 *      src/overworld3d.s (turns emerald once the room's boss is defeated).
 * ========================================================================= */
#define TITAN_PAL       0x0F,0x05,0x25,0x35
#define PAL_TITAN       3
#define TITAN_MIN_PX    20  /* Of 64: tiles with this many entrance pixels are forced to BG3 */

typedef struct {
    const char *name;
    uint8_t pal[16];
    uint8_t boss_id;
    uint8_t chr_group;    /* 0, 1, or 2 ($5130 quarter) */
    uint8_t biome_style;  /* 0=volcanic, 1=spore, 2=dunes, 3=aqueduct, 4=hub, 5=cryo, 6=rust, 7=bastion, 8=trench */
    const char *grid[13];
} RoomDef;

static const RoomDef ROOMS[NUM_ROOMS] = {
    /* Room 0: (0,0) CALDERA RIM — Boss 3 (MONOLITH-K) -> Quarter 2 */
    {
        "CALDERA RIM   ",
        { 0x0F,0x00,0x10,0x30,  0x0F,0x06,0x16,0x27,  0x0F,0x16,0x27,0x37,  TITAN_PAL },
        3, 0, 0,
        {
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
        }
    },
    /* Room 1: (1,0) SPOREWOOD — Boss 4 (CHITIN-VEIL) */
    {
        "SPOREWOOD     ",
        { 0x0F,0x09,0x1A,0x30,  0x0F,0x03,0x13,0x23,  0x0F,0x0B,0x1B,0x2B,  TITAN_PAL },
        4, 0, 1,
        {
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
        }
    },
    /* Room 2: (2,0) GLASS DUNES — Boss 5 (VEX-OSIRIS) */
    {
        "GLASS DUNES   ",
        { 0x0F,0x07,0x27,0x30,  0x0F,0x08,0x18,0x28,  0x0F,0x0C,0x1C,0x3C,  TITAN_PAL },
        5, 0, 2,
        {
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
        }
    },
    /* Room 3: (0,1) AQUEDUCT BASIN — Boss 2 (HYDRO-LITH) */
    {
        "AQUEDUCT BASIN",
        { 0x0F,0x00,0x11,0x30,  0x0F,0x01,0x1C,0x2C,  0x0F,0x01,0x12,0x21,  TITAN_PAL },
        2, 0, 3,
        {
            "######====######",
            "#WW....==....WW#",
            "#W.,...==...,.W#",
            "#W..V..==..P..W#",
            "#W.....==.....W#",
            "###..======..###",
            "#WW..===========",
            "#WW..===========",
            "###..======..###",
            "#W.....==.....W#",
            "#W.,B..==..B,.W#",
            "#WW....==....WW#",
            "######====######",
        }
    },
    /* Room 4: (1,1) ASHEN HUB — Center Hub + Boss 9 Monolith Crown Portal! */
    {
        "ASHEN HUB     ",
        { 0x0F,0x00,0x10,0x30,  0x0F,0x07,0x17,0x27,  0x0F,0x0C,0x1C,0x3C,  TITAN_PAL },
        9, 1, 4,
        {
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
        }
    },
    /* Room 5: (2,1) CRYO RIDGE — Boss 6 (SOLARIS SERAPH) behind Mag-Claw Chasm! */
    {
        "CRYO RIDGE    ",
        { 0x0F,0x01,0x21,0x30,  0x0F,0x0C,0x1C,0x3C,  0x0F,0x02,0x22,0x32,  TITAN_PAL },
        6, 0, 5,
        {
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
        }
    },
    /* Room 6: (0,2) RUST CANYON — Boss 1 (FERRO-MAW!) */
    {
        "RUST CANYON   ",
        { 0x0F,0x07,0x17,0x30,  0x0F,0x06,0x16,0x27,  0x0F,0x0C,0x1C,0x3C,  TITAN_PAL },
        1, 1, 6,
        {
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
        }
    },
    /* Room 7: (1,2) IRON BASTION — Boss 8 (ARCHON KRAAL) + Hidden Pilot Shrine! */
    {
        "IRON BASTION  ",
        { 0x0F,0x00,0x10,0x30,  0x0F,0x06,0x16,0x27,  0x0F,0x0C,0x2C,0x37,  TITAN_PAL },
        8, 1, 7,
        {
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
        }
    },
    /* Room 8: (2,2) TRENCH SHORE — Boss 7 (LEVIATHAN-07) -> Dedicated Quarter 3-Upper! */
    {
        "TRENCH SHORE  ",
        { 0x0F,0x00,0x1C,0x30,  0x0F,0x01,0x11,0x21,  0x0F,0x0C,0x12,0x2C,  TITAN_PAL },
        7, 1, 8,
        {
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
        }
    },
};

/* =========================================================================
 * PROCEDURAL WORLD-SPACE NOISE & TEXTURE HELPERS
 * ========================================================================= */
static inline float hash2f(int x, int y) {
    uint32_t h = (uint32_t)(x * 374761393 + y * 668265263);
    h = (h ^ (h >> 13)) * 1274126177u;
    return (float)((h ^ (h >> 16)) & 0xFFFF) / 65535.0f;
}

static inline float vnoise2(float x, float y) {
    int ix = (int)floorf(x), iy = (int)floorf(y);
    float fx = x - ix, fy = y - iy;
    float ux = fx * fx * (3.0f - 2.0f * fx);
    float uy = fy * fy * (3.0f - 2.0f * fy);
    float a = hash2f(ix, iy), b = hash2f(ix + 1, iy);
    float c = hash2f(ix, iy + 1), d = hash2f(ix + 1, iy + 1);
    return (a + (b - a) * ux) + ((c + (d - c) * ux) - (a + (b - a) * ux)) * uy;
}

static inline float fbm2(float x, float y) {
    return 0.58f * vnoise2(x, y) + 0.28f * vnoise2(x * 2.03f + 7.1f, y * 2.01f - 3.4f)
         + 0.14f * vnoise2(x * 4.11f - 2.7f, y * 3.97f + 5.9f);
}

/* =========================================================================
 * 3D TRIANGLE MESH WITH SMOOTH VERTEX NORMALS & PROCEDURAL MATERIALS
 * ========================================================================= */
typedef struct { float x, y, z; } Vec3;

enum {
    MAT_GROUND  = 0,
    MAT_ROAD    = 1,
    MAT_CLIFF   = 2,
    MAT_WATER   = 3,
    MAT_FISSURE = 4,
    MAT_CHASM   = 5,
    MAT_PILLAR  = 6,
    MAT_BOULDER = 7,
    MAT_VAULT   = 8,
    MAT_TECH    = 9,
    MAT_MUSH    = 10,
    MAT_CRYSTAL = 11,
    MAT_SKIRT   = 12,
    MAT_SEAL    = 13, /* Titan Seal crystal inside a boss entrance (shaded like MAT_CRYSTAL) */
};

typedef struct {
    Vec3 v0, v1, v2;
    Vec3 n0, n1, n2;
    Vec3 fn;
    float r, g, b, em;
    uint8_t mat;
    uint8_t obj_id; /* 0 = terrain, 1+ = distinct landmark / cliff skirt for cel-edge ink */
} Tri;

static Tri *g_tris = NULL;
static int g_ntris = 0, g_captris = 0;

static inline Vec3 vnorm(Vec3 v) {
    float l = sqrtf(v.x*v.x + v.y*v.y + v.z*v.z);
    if (l < 1e-6f) return (Vec3){0, 0, 1};
    return (Vec3){ v.x/l, v.y/l, v.z/l };
}

static void reset_mesh(void) { g_ntris = 0; }

static void add_tri_n(Vec3 a, Vec3 b, Vec3 c, Vec3 na, Vec3 nb, Vec3 nc,
                      float r, float g, float bl, float em, uint8_t mat, uint8_t oid) {
    if (g_ntris >= g_captris) {
        g_captris = g_captris ? g_captris * 2 : 65536;
        g_tris = (Tri *)realloc(g_tris, (size_t)g_captris * sizeof(Tri));
    }
    Vec3 e1 = { b.x - a.x, b.y - a.y, b.z - a.z };
    Vec3 e2 = { c.x - a.x, c.y - a.y, c.z - a.z };
    Vec3 fn = { e1.y*e2.z - e1.z*e2.y, e1.z*e2.x - e1.x*e2.z, e1.x*e2.y - e1.y*e2.x };
    float l = sqrtf(fn.x*fn.x + fn.y*fn.y + fn.z*fn.z);
    if (l < 1e-5f) return;
    fn.x /= l; fn.y /= l; fn.z /= l;
    g_tris[g_ntris++] = (Tri){ a, b, c, vnorm(na), vnorm(nb), vnorm(nc), fn, r, g, bl, em, mat, oid };
}

static void add_tri(Vec3 a, Vec3 b, Vec3 c, float r, float g, float bl, float em, uint8_t mat, uint8_t oid) {
    Vec3 e1 = { b.x - a.x, b.y - a.y, b.z - a.z };
    Vec3 e2 = { c.x - a.x, c.y - a.y, c.z - a.z };
    Vec3 fn = vnorm((Vec3){ e1.y*e2.z - e1.z*e2.y, e1.z*e2.x - e1.x*e2.z, e1.x*e2.y - e1.y*e2.x });
    add_tri_n(a, b, c, fn, fn, fn, r, g, bl, em, mat, oid);
}

static void add_quad(Vec3 a, Vec3 b, Vec3 c, Vec3 d, float r, float g, float bl, float em, uint8_t mat, uint8_t oid) {
    add_tri(a, b, c, r, g, bl, em, mat, oid);
    add_tri(a, c, d, r, g, bl, em, mat, oid);
}

static void add_box(float x0, float y0, float z0, float x1, float y1, float z1,
                    float r, float g, float bl, float em, uint8_t mat, uint8_t oid) {
    Vec3 p000 = {x0,y0,z0}, p100 = {x1,y0,z0}, p110 = {x1,y1,z0}, p010 = {x0,y1,z0};
    Vec3 p001 = {x0,y0,z1}, p101 = {x1,y0,z1}, p111 = {x1,y1,z1}, p011 = {x0,y1,z1};
    add_quad(p001, p101, p111, p011, r, g, bl, em, mat, oid); /* +Z */
    add_quad(p010, p011, p111, p110, r, g, bl, em, mat, oid); /* +Y */
    add_quad(p100, p101, p001, p000, r, g, bl, em, mat, oid); /* -Y */
    add_quad(p110, p111, p101, p100, r, g, bl, em, mat, oid); /* +X */
    add_quad(p000, p001, p011, p010, r, g, bl, em, mat, oid); /* -X */
}

/* Smooth or faceted prism/cylinder */
static void add_prism(float cx, float cy, float z0, float z1, float rad0, float rad1, int sides,
                      float r, float g, float bl, float em, float rot0, int smooth, uint8_t mat, uint8_t oid) {
    float dz = z1 - z0, dr = rad0 - rad1;
    float sl = sqrtf(dz*dz + dr*dr);
    float nz = (sl > 1e-5f) ? (dr / sl) : 0.0f;
    float nr = (sl > 1e-5f) ? (dz / sl) : 1.0f;
    for (int i = 0; i < sides; i++) {
        float a0 = rot0 + (float)i * 2.0f * (float)M_PI / sides;
        float a1 = rot0 + (float)(i + 1) * 2.0f * (float)M_PI / sides;
        Vec3 b0 = { cx + cosf(a0)*rad0, cy + sinf(a0)*rad0, z0 };
        Vec3 b1 = { cx + cosf(a1)*rad0, cy + sinf(a1)*rad0, z0 };
        Vec3 t0 = { cx + cosf(a0)*rad1, cy + sinf(a0)*rad1, z1 };
        Vec3 t1 = { cx + cosf(a1)*rad1, cy + sinf(a1)*rad1, z1 };
        if (smooth) {
            Vec3 n0 = { cosf(a0)*nr, sinf(a0)*nr, nz };
            Vec3 n1 = { cosf(a1)*nr, sinf(a1)*nr, nz };
            add_tri_n(b0, b1, t1, n0, n1, n1, r, g, bl, em, mat, oid);
            add_tri_n(b0, t1, t0, n0, n1, n0, r, g, bl, em, mat, oid);
        } else {
            add_quad(b0, b1, t1, t0, r, g, bl, em, mat, oid);
        }
        if (rad1 > 0.05f) {
            Vec3 up = {0, 0, 1};
            add_tri_n((Vec3){cx, cy, z1}, t0, t1, up, up, up, r, g, bl, em, mat, oid);
        }
    }
}

/* Smooth shaded dome with optional organic displacement */
static void add_dome(float cx, float cy, float z0, float rad, float h, int segs, int rings,
                     float r, float g, float bl, float em, uint8_t mat, uint8_t oid) {
    for (int j = 0; j < rings; j++) {
        float p0 = (float)j * (float)M_PI * 0.5f / rings;
        float p1 = (float)(j + 1) * (float)M_PI * 0.5f / rings;
        float r0 = cosf(p0) * rad, z_0 = z0 + sinf(p0) * h;
        float r1 = cosf(p1) * rad, z_1 = z0 + sinf(p1) * h;
        for (int i = 0; i < segs; i++) {
            float a0 = (float)i * 2.0f * (float)M_PI / segs;
            float a1 = (float)(i + 1) * 2.0f * (float)M_PI / segs;
            Vec3 q00 = { cx + cosf(a0)*r0, cy + sinf(a0)*r0, z_0 };
            Vec3 q10 = { cx + cosf(a1)*r0, cy + sinf(a1)*r0, z_0 };
            Vec3 q11 = { cx + cosf(a1)*r1, cy + sinf(a1)*r1, z_1 };
            Vec3 q01 = { cx + cosf(a0)*r1, cy + sinf(a0)*r1, z_1 };
            Vec3 n00 = vnorm((Vec3){ cosf(a0)*cosf(p0)/rad, sinf(a0)*cosf(p0)/rad, sinf(p0)/h });
            Vec3 n10 = vnorm((Vec3){ cosf(a1)*cosf(p0)/rad, sinf(a1)*cosf(p0)/rad, sinf(p0)/h });
            Vec3 n11 = vnorm((Vec3){ cosf(a1)*cosf(p1)/rad, sinf(a1)*cosf(p1)/rad, sinf(p1)/h });
            Vec3 n01 = vnorm((Vec3){ cosf(a0)*cosf(p1)/rad, sinf(a0)*cosf(p1)/rad, sinf(p1)/h });
            if (j < rings - 1) {
                add_tri_n(q00, q10, q11, n00, n10, n11, r, g, bl, em, mat, oid);
                add_tri_n(q00, q11, q01, n00, n11, n01, r, g, bl, em, mat, oid);
            } else {
                add_tri_n(q00, q10, (Vec3){cx, cy, z0 + h}, n00, n10, (Vec3){0,0,1}, r, g, bl, em, mat, oid);
            }
        }
    }
}

/* Sculpted organic boulder (displaced smooth hemisphere) */
static void add_boulder(float cx, float cy, float z0, float rad, float h, float seed,
                        float r, float g, float bl, uint8_t oid) {
    int segs = 10, rings = 4;
    Vec3 pts[5][11];
    for (int j = 0; j <= rings; j++) {
        float phi = (float)j * (float)M_PI * 0.5f / rings;
        for (int i = 0; i <= segs; i++) {
            float a = (float)(i % segs) * 2.0f * (float)M_PI / segs;
            float n = 0.80f + 0.34f * fbm2(cosf(a)*1.9f + seed, sinf(a)*1.9f + phi*2.1f);
            float rr = cosf(phi) * rad * n;
            float zz = z0 + sinf(phi) * h * (0.85f + 0.25f * n);
            pts[j][i] = (Vec3){ cx + cosf(a)*rr, cy + sinf(a)*rr, zz };
        }
    }
    for (int j = 0; j < rings; j++) {
        for (int i = 0; i < segs; i++) {
            Vec3 p00 = pts[j][i], p10 = pts[j][i+1], p11 = pts[j+1][i+1], p01 = pts[j+1][i];
            Vec3 n00 = vnorm((Vec3){ p00.x - cx, p00.y - cy, (p00.z - z0) * 1.4f + 0.5f });
            Vec3 n10 = vnorm((Vec3){ p10.x - cx, p10.y - cy, (p10.z - z0) * 1.4f + 0.5f });
            Vec3 n11 = vnorm((Vec3){ p11.x - cx, p11.y - cy, (p11.z - z0) * 1.4f + 0.5f });
            Vec3 n01 = vnorm((Vec3){ p01.x - cx, p01.y - cy, (p01.z - z0) * 1.4f + 0.5f });
            if (j < rings - 1) {
                add_tri_n(p00, p10, p11, n00, n10, n11, r, g, bl, 0.0f, MAT_BOULDER, oid);
                add_tri_n(p00, p11, p01, n00, n11, n01, r, g, bl, 0.0f, MAT_BOULDER, oid);
            } else {
                add_tri_n(p00, p10, p01, n00, n10, (Vec3){0,0,1}, r, g, bl, 0.0f, MAT_BOULDER, oid);
            }
        }
    }
}

static uint8_t g_room_hmap[NUM_ROOMS][32][32];
static uint8_t g_room_col[NUM_ROOMS][32][32];
static uint8_t g_room_vault_xy[NUM_ROOMS][2];

static char sample_grid(int ridx, float wx, float wy) {
    int mx = (int)floorf(wx / 16.0f);
    int my = (int)floorf((wy - 24.0f) / 16.0f);
    if (mx < 0) mx = 0; if (mx > 15) mx = 15;
    if (my < 0) my = 0; if (my > 12) my = 12;
    return ROOMS[ridx].grid[my][mx];
}

/* Palettes the views are encoded with: the room's design palettes, except that the free slots
 * of BG2 are chosen by optimize_bridge_palette() (written to gen/views_dir.inc). */
static uint8_t g_pal[NUM_ROOMS][16];

/* BG2 slots the game leaves alone (bit c = colour c). The others are animated by
 * animate_biome_palette in src/overworld3d.s: lava/water cycle colours 2-3, the glint colour 3.
 * Sporewood's BG2 is not animated: it is the bridge between grass and rock there. */
static const uint8_t BG2_FREE[NUM_ROOMS] = { 0x2, 0xE, 0x6, 0x2, 0x6, 0x6, 0x6, 0x6, 0x2 };

/* A tile takes BG2 only when it is this much better than BG0/BG1: whole surfaces keep one hue,
 * and BG2 goes to the accents and the tiles where two materials meet. */
#define BG2_BIAS        0.5f

static void pal_rgb(int ridx, int p, int c, float *rr, float *gg, float *bb) {
    RGB rgb = NES_PAL[ROOMS[ridx].pal[p * 4 + c] & 0x3F];
    *rr = (float)rgb.r; *gg = (float)rgb.g; *bb = (float)rgb.b;
}

static float g_hf[HF_N + 1][HF_N + 1];
static Vec3  g_vn[HF_N + 1][HF_N + 1];
static uint8_t g_mat[HF_N][HF_N];

static void build_room_3d(int ridx) {
    reset_mesh();
    const RoomDef *rm = &ROOMS[ridx];
    g_room_vault_xy[ridx][0] = 128;
    g_room_vault_xy[ridx][1] = 128;

    /* 1. Compute 32x32 physics heightmap & collision (100% compatible with 6502 engine!) */
    for (int gy = 0; gy < 32; gy++) {
        for (int gx = 0; gx < 32; gx++) {
            float wx = gx * 8.0f + 4.0f;
            float wy = gy * 8.0f + 4.0f;
            char ch = sample_grid(ridx, wx, wy);
            uint8_t col = 0;
            float h = 9.2f + 1.5f * sinf(wx * 0.055f + ridx) * cosf(wy * 0.055f);
            if (ch == '#')      { col = 1; h = 25.0f; }
            else if (ch == 'B') { col = 1; }
            else if (ch == 'P') { col = 1; }
            else if (ch == 'G') { col = 1; }
            else if (ch == 'D') { col = 1; h = 11.0f; }
            else if (ch == 'W') { col = 1; h = 2.5f; }
            else if (ch == 'F') { col = 2; h = 4.0f; }
            else if (ch == 'R') { col = 3; h = 11.0f; }
            else if (ch == 'V') { col = 4; h = 11.0f; }
            else if (ch == 'S') { col = 5; h = 11.0f; }
            else if (ch == 'C') { col = 6; h = 0.5f; }
            else if (ch == '=') { col = 0; h = 10.6f; }
            g_room_col[ridx][gy][gx] = col;
            int hi = (int)lroundf(h);
            if (hi < 0) hi = 0; else if (hi > 63) hi = 63;
            g_room_hmap[ridx][gy][gx] = (uint8_t)hi;
        }
    }

    /* 2. Build High-Res 96x96 Smooth Beveled & Terraced Visual Heightfield! */
    static float raw_hf[HF_N + 1][HF_N + 1];
    static float tmp_hf[HF_N + 1][HF_N + 1];
    float step = 256.0f / (float)HF_N;

    for (int gy = 0; gy <= HF_N; gy++) {
        for (int gx = 0; gx <= HF_N; gx++) {
            float wx = gx * step, wy = gy * step;
            char ch = sample_grid(ridx, wx, wy);
            float n0 = fbm2(wx * 0.045f + ridx * 3.7f, wy * 0.045f - ridx * 2.1f);
            float n1 = fbm2(wx * 0.11f  - ridx * 1.3f, wy * 0.11f  + ridx * 4.3f);
            float h = 8.4f + 2.8f * n0 + 0.9f * n1;
            if (ch == '=') {
                h = 10.8f + 0.25f * n1; /* Smooth raised ancient stone road */
            } else if (ch == '#') {
                /* Sculpted stepped mesa cliff with terraced ridge! */
                float ridge = 23.0f + 8.5f * n0 + 3.0f * n1;
                /* Soft mesa terracing */
                h = ridge - 1.4f * sinf(ridge * 0.55f);
            } else if (ch == 'W') {
                h = 2.6f;
            } else if (ch == 'C') {
                h = -10.0f;
            } else if (ch == 'F') {
                h = 3.2f + 0.8f * n1;
            } else if (ch == 'V' || ch == 'R' || ch == 'D' || ch == 'S') {
                h = 11.2f;
            }
            raw_hf[gy][gx] = h;
        }
    }

    /* 3 smoothing passes to create realistic beveled cliff slopes & organic curbs */
    memcpy(g_hf, raw_hf, sizeof(g_hf));
    for (int pass = 0; pass < 3; pass++) {
        for (int gy = 0; gy <= HF_N; gy++) {
            for (int gx = 0; gx <= HF_N; gx++) {
                float wx = gx * step, wy = gy * step;
                char ch = sample_grid(ridx, wx, wy);
                if (ch == 'W') { tmp_hf[gy][gx] = 2.6f; continue; }
                float sum = g_hf[gy][gx] * 4.0f, w = 4.0f;
                const int dx[4] = {-1, 1, 0, 0}, dy[4] = {0, 0, -1, 1};
                for (int k = 0; k < 4; k++) {
                    int nx = gx + dx[k], ny = gy + dy[k];
                    if (nx >= 0 && nx <= HF_N && ny >= 0 && ny <= HF_N) {
                        sum += g_hf[ny][nx];
                        w += 1.0f;
                    }
                }
                tmp_hf[gy][gx] = sum / w;
            }
        }
        memcpy(g_hf, tmp_hf, sizeof(g_hf));
    }

    /* Compute smooth vertex normals for 96x96 heightfield */
    for (int gy = 0; gy <= HF_N; gy++) {
        for (int gx = 0; gx <= HF_N; gx++) {
            int xm = gx > 0 ? gx - 1 : 0, xp = gx < HF_N ? gx + 1 : HF_N;
            int ym = gy > 0 ? gy - 1 : 0, yp = gy < HF_N ? gy + 1 : HF_N;
            float dhx = (g_hf[gy][xp] - g_hf[gy][xm]) / ((float)(xp - xm) * step);
            float dhy = (g_hf[yp][gx] - g_hf[ym][gx]) / ((float)(yp - ym) * step);
            g_vn[gy][gx] = vnorm((Vec3){ -dhx, -dhy, 1.0f });
        }
    }

    /* Material assignment per 96x96 visual quad */
    for (int gy = 0; gy < HF_N; gy++) {
        for (int gx = 0; gx < HF_N; gx++) {
            float wx = (gx + 0.5f) * step, wy = (gy + 0.5f) * step;
            char ch = sample_grid(ridx, wx, wy);
            float hc = 0.25f * (g_hf[gy][gx] + g_hf[gy][gx+1] + g_hf[gy+1][gx] + g_hf[gy+1][gx+1]);
            uint8_t m = MAT_GROUND;
            if (ch == '#' || hc > 15.2f) m = MAT_CLIFF;
            else if (ch == 'W') m = MAT_WATER;
            else if (ch == 'C') m = MAT_CHASM;
            else if (ch == 'F') m = MAT_FISSURE;
            else if (ch == '=' || ch == 'V' || ch == 'R' || ch == 'D' || ch == 'S') m = MAT_ROAD;
            g_mat[gy][gx] = m;
        }
    }

    /* Pull biome base colors cleanly from each room's 3-step NES palettes! */
    float g0r, g0g, g0b, rd0r, rd0g, rd0b, rd1r, rd1g, rd1b;
    float cl0r, cl0g, cl0b, cl1r, cl1g, cl1b, cl2r, cl2g, cl2b;
    float ac0r, ac0g, ac0b, ac1r, ac1g, ac1b, ac2r, ac2g, ac2b;
    float vl0r, vl0g, vl0b, vl1r, vl1g, vl1b, vl2r, vl2g, vl2b;

    pal_rgb(ridx, 0, 1, &g0r,  &g0g,  &g0b);
    pal_rgb(ridx, 0, 2, &rd0r, &rd0g, &rd0b);
    pal_rgb(ridx, 0, 3, &rd1r, &rd1g, &rd1b);
    pal_rgb(ridx, 1, 1, &cl0r, &cl0g, &cl0b);
    pal_rgb(ridx, 1, 2, &cl1r, &cl1g, &cl1b);
    pal_rgb(ridx, 1, 3, &cl2r, &cl2g, &cl2b);
    pal_rgb(ridx, 2, 1, &ac0r, &ac0g, &ac0b);
    pal_rgb(ridx, 2, 2, &ac1r, &ac1g, &ac1b);
    pal_rgb(ridx, 2, 3, &ac2r, &ac2g, &ac2b);
    pal_rgb(ridx, 3, 1, &vl0r, &vl0g, &vl0b);
    pal_rgb(ridx, 3, 2, &vl1r, &vl1g, &vl1b);
    pal_rgb(ridx, 3, 3, &vl2r, &vl2g, &vl2b);

    /* 3. Emit 96x96 Smooth-Shaded Terrain Triangles */
    for (int gy = 0; gy < HF_N; gy++) {
        for (int gx = 0; gx < HF_N; gx++) {
            float x0 = gx * step, x1 = (gx + 1) * step;
            float y0 = gy * step, y1 = (gy + 1) * step;
            Vec3 p00 = { x0, y0, g_hf[gy][gx] };
            Vec3 p10 = { x1, y0, g_hf[gy][gx+1] };
            Vec3 p11 = { x1, y1, g_hf[gy+1][gx+1] };
            Vec3 p01 = { x0, y1, g_hf[gy+1][gx] };
            Vec3 n00 = g_vn[gy][gx], n10 = g_vn[gy][gx+1];
            Vec3 n11 = g_vn[gy+1][gx+1], n01 = g_vn[gy+1][gx];

            uint8_t m = g_mat[gy][gx];
            float r, g, b, em = 0.0f;
            if (m == MAT_GROUND) {
                /* Keep ground cleanly between pal0[1] and pal0[2] (zero white speckle!) */
                r = 0.72f*g0r + 0.28f*rd0r;
                g = 0.72f*g0g + 0.28f*rd0g;
                b = 0.72f*g0b + 0.28f*rd0b;
            } else if (m == MAT_ROAD) {
                /* Crisp carved stone road sitting squarely at pal0[2] */
                r = rd0r * 1.04f; g = rd0g * 1.04f; b = rd0b * 1.04f;
            } else if (m == MAT_CLIFF) {
                /* Stratified mesa rock spanning pal1[1..3] */
                r = 0.35f*cl1r + 0.65f*cl2r;
                g = 0.35f*cl1g + 0.65f*cl2g;
                b = 0.35f*cl1b + 0.65f*cl2b;
            } else if (m == MAT_WATER) {
                if (rm->biome_style == 0) {
                    /* Caldera molten magma */
                    r = ac1r; g = ac1g; b = ac1b; em = 0.85f;
                } else {
                    /* Deep shimmering aqueduct/ocean water */
                    r = ac1r * 1.05f; g = ac1g * 1.05f; b = ac1b * 1.05f; em = 0.40f;
                }
            } else if (m == MAT_FISSURE) {
                r = cl0r * 0.85f; g = cl0g * 0.85f; b = cl0b * 0.85f;
            } else {
                r = 16.0f; g = 18.0f; b = 30.0f;
            }

            add_tri_n(p00, p11, p01, n00, n11, n01, r, g, b, em, m, 0);
            add_tri_n(p00, p10, p11, n00, n10, n11, r, g, b, em, m, 0);
        }
    }

    /* 3b. Sculpted Craggy Floating Island Cliff Skirts */
    for (int i = 0; i < HF_N; i++) {
        float c0 = i * step, c1 = (i + 1) * step;
        float zb0 = -10.0f - 4.0f * fbm2(c0 * 0.08f, 1.3f + ridx);
        float zb1 = -10.0f - 4.0f * fbm2(c1 * 0.08f, 1.3f + ridx);
        float sr = cl1r * 1.02f, sg = cl1g * 1.02f, sb = cl1b * 1.02f;
        add_quad((Vec3){c0,256,zb0}, (Vec3){c0,256,g_hf[HF_N][i]}, (Vec3){c1,256,g_hf[HF_N][i+1]}, (Vec3){c1,256,zb1}, sr,sg,sb, 0, MAT_SKIRT, 1);
        add_quad((Vec3){c1,  0,zb1}, (Vec3){c1,  0,g_hf[0][i+1]},   (Vec3){c0,  0,g_hf[0][i]},     (Vec3){c0,  0,zb0}, sr,sg,sb, 0, MAT_SKIRT, 1);
        add_quad((Vec3){256,c1,zb1}, (Vec3){256,c1,g_hf[i+1][HF_N]},(Vec3){256,c0,g_hf[i][HF_N]},  (Vec3){256,c0,zb0}, sr,sg,sb, 0, MAT_SKIRT, 1);
        add_quad((Vec3){  0,c0,zb0}, (Vec3){  0,c0,g_hf[i][0]},     (Vec3){  0,c1,g_hf[i+1][0]},   (Vec3){  0,c1,zb1}, sr,sg,sb, 0, MAT_SKIRT, 1);
    }

    /* 3c. Cardinal Exit Gateway Pylons flanking open N/S/E/W passes! */
    uint8_t next_oid = 2;
    /* North exit open? */
    if (rm->grid[0][7] == '=') {
        float z0 = 10.6f;
        add_box(88, 12, z0, 96, 20, z0 + 14.0f, rd0r, rd0g, rd0b, 0.0f, MAT_PILLAR, next_oid++);
        add_box(87, 11, z0 + 13.5f, 97, 21, z0 + 16.0f, ac1r, ac1g, ac1b, 0.45f, MAT_TECH, next_oid++);
        add_box(160, 12, z0, 168, 20, z0 + 14.0f, rd0r, rd0g, rd0b, 0.0f, MAT_PILLAR, next_oid++);
        add_box(159, 11, z0 + 13.5f, 169, 21, z0 + 16.0f, ac1r, ac1g, ac1b, 0.45f, MAT_TECH, next_oid++);
    }
    /* South exit open? */
    if (rm->grid[12][7] == '=') {
        float z0 = 10.6f;
        add_box(88, 236, z0, 96, 244, z0 + 14.0f, rd0r, rd0g, rd0b, 0.0f, MAT_PILLAR, next_oid++);
        add_box(87, 235, z0 + 13.5f, 97, 245, z0 + 16.0f, ac1r, ac1g, ac1b, 0.45f, MAT_TECH, next_oid++);
        add_box(160, 236, z0, 168, 244, z0 + 14.0f, rd0r, rd0g, rd0b, 0.0f, MAT_PILLAR, next_oid++);
        add_box(159, 235, z0 + 13.5f, 169, 245, z0 + 16.0f, ac1r, ac1g, ac1b, 0.45f, MAT_TECH, next_oid++);
    }
    /* West exit open? */
    if (rm->grid[6][0] == '=') {
        float z0 = 10.6f;
        add_box(4, 108, z0, 12, 116, z0 + 14.0f, rd0r, rd0g, rd0b, 0.0f, MAT_PILLAR, next_oid++);
        add_box(3, 107, z0 + 13.5f, 13, 117, z0 + 16.0f, ac1r, ac1g, ac1b, 0.45f, MAT_TECH, next_oid++);
        add_box(4, 156, z0, 12, 164, z0 + 14.0f, rd0r, rd0g, rd0b, 0.0f, MAT_PILLAR, next_oid++);
        add_box(3, 155, z0 + 13.5f, 13, 165, z0 + 16.0f, ac1r, ac1g, ac1b, 0.45f, MAT_TECH, next_oid++);
    }
    /* East exit open? */
    if (rm->grid[6][15] == '=') {
        float z0 = 10.6f;
        add_box(244, 108, z0, 252, 116, z0 + 14.0f, rd0r, rd0g, rd0b, 0.0f, MAT_PILLAR, next_oid++);
        add_box(243, 107, z0 + 13.5f, 253, 117, z0 + 16.0f, ac1r, ac1g, ac1b, 0.45f, MAT_TECH, next_oid++);
        add_box(244, 156, z0, 252, 164, z0 + 14.0f, rd0r, rd0g, rd0b, 0.0f, MAT_PILLAR, next_oid++);
        add_box(243, 155, z0 + 13.5f, 253, 165, z0 + 16.0f, ac1r, ac1g, ac1b, 0.45f, MAT_TECH, next_oid++);
    }

    /* 4. Emit Rich Sculpted 3D Landmarks for every special metatile! */
    for (int my = 0; my < 13; my++) {
        for (int mx = 0; mx < 16; mx++) {
            char ch = rm->grid[my][mx];
            float cx = mx * 16.0f + 8.0f;
            float cy = 24.0f + my * 16.0f + 8.0f;
            float z0 = 10.2f;
            uint8_t oid = next_oid++;
            if (next_oid > 250) next_oid = 20;

            if (ch == 'P') {
                if (rm->biome_style == 1) {
                    /* SPOREWOOD: Giant Multi-Tiered Bioluminescent Fungal Tree! */
                    add_prism(cx, cy, z0, z0 + 3.0f, 4.8f, 3.3f, 8, rd0r, rd0g, rd0b, 0.0f, 0.0f, 1, MAT_MUSH, oid);
                    add_prism(cx, cy, z0 + 3.0f, z0 + 14.0f, 3.3f, 2.2f, 8, rd0r, rd0g, rd0b, 0.0f, 0.0f, 1, MAT_MUSH, oid);
                    add_prism(cx, cy, z0 + 11.5f, z0 + 13.5f, 6.2f, 7.6f, 10, ac1r, ac1g, ac1b, 0.55f, 0.0f, 1, MAT_MUSH, oid);
                    add_dome(cx, cy, z0 + 13.2f, 7.8f, 7.2f, 10, 5, cl2r, cl2g, cl2b, 0.28f, MAT_MUSH, oid);
                    /* Secondary baby mushroom beside trunk! */
                    add_prism(cx + 4.2f, cy + 3.0f, z0, z0 + 5.5f, 1.4f, 1.0f, 6, rd0r, rd0g, rd0b, 0.0f, 0.0f, 1, MAT_MUSH, oid);
                    add_dome(cx + 4.2f, cy + 3.0f, z0 + 5.2f, 3.2f, 3.0f, 8, 3, ac2r, ac2g, ac2b, 0.65f, MAT_MUSH, oid);
                } else if (rm->biome_style == 5) {
                    /* CRYO RIDGE: Multi-Faceted Crystal Cluster Spire! */
                    add_prism(cx, cy, z0, z0 + 14.0f, 5.4f, 3.6f, 6, ac1r, ac1g, ac1b, 0.35f, 0.2f, 0, MAT_CRYSTAL, oid);
                    add_prism(cx, cy, z0 + 14.0f, z0 + 26.0f, 3.6f, 0.1f, 6, ac2r, ac2g, ac2b, 0.72f, 0.2f, 0, MAT_CRYSTAL, oid);
                    add_prism(cx - 4.2f, cy + 2.8f, z0, z0 + 14.0f, 2.8f, 0.1f, 5, cl2r, cl2g, cl2b, 0.55f, 0.8f, 0, MAT_CRYSTAL, oid);
                    add_prism(cx + 4.0f, cy - 2.5f, z0, z0 + 11.5f, 2.4f, 0.1f, 5, ac2r, ac2g, ac2b, 0.60f, 1.3f, 0, MAT_CRYSTAL, oid);
                } else if (rm->biome_style == 2) {
                    /* GLASS DUNES: Stepped Solar Prism Obelisk! */
                    add_box(cx - 6.0f, cy - 6.0f, z0, cx + 6.0f, cy + 6.0f, z0 + 3.2f, cl1r, cl1g, cl1b, 0.0f, MAT_PILLAR, oid);
                    add_prism(cx, cy, z0 + 3.2f, z0 + 18.0f, 4.6f, 2.8f, 4, ac1r, ac1g, ac1b, 0.35f, 0.785f, 0, MAT_CRYSTAL, oid);
                    add_prism(cx, cy, z0 + 18.0f, z0 + 25.0f, 2.8f, 0.1f, 4, ac2r, ac2g, ac2b, 0.80f, 0.785f, 0, MAT_CRYSTAL, oid);
                } else {
                    /* Classical Fluted Ruined Stone Pillar with Stepped Plinth & Capital! */
                    add_box(cx - 6.2f, cy - 6.2f, z0, cx + 6.2f, cy + 6.2f, z0 + 2.6f, rd0r, rd0g, rd0b, 0.0f, MAT_PILLAR, oid);
                    add_box(cx - 4.8f, cy - 4.8f, z0 + 2.6f, cx + 4.8f, cy + 4.8f, z0 + 4.4f, rd0r*1.08f, rd0g*1.08f, rd0b*1.08f, 0.0f, MAT_PILLAR, oid);
                    add_prism(cx, cy, z0 + 4.4f, z0 + 19.5f, 4.2f, 3.7f, 10, rd0r*1.12f, rd0g*1.12f, rd0b*1.12f, 0.0f, 0.0f, 1, MAT_PILLAR, oid);
                    add_box(cx - 5.4f, cy - 5.4f, z0 + 19.5f, cx + 5.4f, cy + 5.4f, z0 + 22.8f, rd1r*0.95f, rd1g*0.95f, rd1b*0.95f, 0.0f, MAT_PILLAR, oid);
                }
            } else if (ch == 'B') {
                /* Sculpted Smooth-Normal Multi-Faceted Boulder + Smaller Companion Rock! */
                float seed = (float)(mx * 7 + my * 13 + ridx * 3);
                add_boulder(cx, cy, z0 - 0.5f, 6.8f, 9.8f, seed, cl2r, cl2g, cl2b, oid);
                add_boulder(cx + 4.2f, cy + 3.4f, z0 - 0.5f, 3.6f, 4.8f, seed + 5.1f, cl1r, cl1g, cl1b, oid);
            } else if (ch == 'D') {
                /* Orbital Drop Pod with Landing Struts, Armored Hull & Glowing Viewport! */
                add_prism(cx, cy, z0, z0 + 2.2f, 8.2f, 7.2f, 8, rd0r, rd0g, rd0b, 0.0f, 0.39f, 0, MAT_TECH, oid);
                add_prism(cx, cy, z0 + 2.2f, z0 + 10.5f, 6.4f, 5.8f, 12, ac1r, ac1g, ac1b, 0.22f, 0.0f, 1, MAT_TECH, oid);
                add_dome(cx, cy, z0 + 10.5f, 5.8f, 5.8f, 12, 5, ac2r, ac2g, ac2b, 0.55f, MAT_TECH, oid);
                add_prism(cx, cy, z0 + 15.8f, z0 + 19.2f, 0.8f, 0.3f, 6, rd1r, rd1g, rd1b, 0.70f, 0.0f, 1, MAT_TECH, oid);
            } else if (ch == 'R') {
                /* Sci-Fi Glowing Repair Pad with Concentric Energy Rings! */
                add_prism(cx, cy, z0, z0 + 1.8f, 8.2f, 7.6f, 8, rd0r, rd0g, rd0b, 0.0f, 0.39f, 0, MAT_TECH, oid);
                add_prism(cx, cy, z0 + 1.8f, z0 + 2.8f, 6.4f, 6.0f, 8, ac1r, ac1g, ac1b, 0.55f, 0.39f, 0, MAT_TECH, oid);
                add_prism(cx, cy, z0 + 2.8f, z0 + 3.6f, 4.2f, 4.2f, 8, ac2r, ac2g, ac2b, 0.90f, 0.39f, 0, MAT_TECH, oid);
            } else if (ch == 'S') {
                /* Hidden Pilot Shrine HP Core Crystal on Stepped Altar! */
                add_prism(cx, cy, z0, z0 + 2.5f, 7.4f, 6.2f, 6, rd0r, rd0g, rd0b, 0.0f, 0.0f, 0, MAT_PILLAR, oid);
                add_prism(cx, cy, z0 + 2.5f, z0 + 5.0f, 5.4f, 4.4f, 6, rd1r*0.92f, rd1g*0.92f, rd1b*0.92f, 0.0f, 0.0f, 0, MAT_PILLAR, oid);
                add_prism(cx, cy, z0 + 5.0f, z0 + 11.5f, 2.8f, 4.6f, 6, ac1r, ac1g, ac1b, 0.60f, 0.5f, 0, MAT_CRYSTAL, oid);
                add_prism(cx, cy, z0 + 11.5f, z0 + 18.5f, 4.6f, 0.1f, 6, ac2r, ac2g, ac2b, 0.92f, 0.5f, 0, MAT_CRYSTAL, oid);
            } else if (ch == 'V') {
                /* Iconic Sculpted Boss Vault Blast Lock Shrine! */
                g_room_vault_xy[ridx][0] = (uint8_t)cx;
                g_room_vault_xy[ridx][1] = (uint8_t)cy;
                /* Tiered sacrificial dais */
                add_box(cx - 8.8f, cy - 8.8f, z0, cx + 8.8f, cy + 8.8f, z0 + 1.8f, vl0r, vl0g, vl0b, 0.20f, MAT_VAULT, oid);
                add_box(cx - 7.6f, cy - 7.6f, z0 + 1.8f, cx + 7.6f, cy + 7.6f, z0 + 3.2f, vl1r, vl1g, vl1b, 0.45f, MAT_VAULT, oid);
                /* Twin tapered monolithic buttress pylons */
                add_box(cx - 7.6f, cy - 7.4f, z0 + 3.2f, cx - 3.6f, cy - 2.0f, z0 + 19.5f, vl1r, vl1g, vl1b, 0.25f, MAT_VAULT, oid);
                add_box(cx + 3.6f, cy - 7.4f, z0 + 3.2f, cx + 7.6f, cy - 2.0f, z0 + 19.5f, vl1r, vl1g, vl1b, 0.25f, MAT_VAULT, oid);
                /* Sculpted stepped cornice lintel */
                add_box(cx - 8.6f, cy - 8.0f, z0 + 18.5f, cx + 8.6f, cy - 1.2f, z0 + 21.8f, vl1r*1.05f, vl1g*1.05f, vl1b*1.05f, 0.35f, MAT_VAULT, oid);
                add_box(cx - 7.2f, cy - 7.2f, z0 + 21.8f, cx + 7.2f, cy - 2.2f, z0 + 24.0f, vl2r, vl2g, vl2b, 0.55f, MAT_VAULT, oid);
                /* Floating glowing Titan Seal octahedron crystal in archway center! */
                add_prism(cx, cy - 4.4f, z0 + 6.5f, z0 + 11.5f, 0.4f, 3.6f, 4, vl2r, vl2g, vl2b, 0.90f, 0.785f, 0, MAT_SEAL, oid);
                add_prism(cx, cy - 4.4f, z0 + 11.5f, z0 + 16.5f, 3.6f, 0.4f, 4, vl2r, vl2g, vl2b, 0.95f, 0.785f, 0, MAT_SEAL, oid);
            } else if (ch == 'G') {
                /* Monolith Energy Barrier (accent colors: it is not a boss entrance!) */
                add_box(cx - 7.5f, cy - 2.2f, z0 + 3.5f, cx + 7.5f, cy + 2.2f, z0 + 5.8f, ac1r, ac1g, ac1b, 0.92f, MAT_TECH, oid);
                add_box(cx - 7.5f, cy - 2.2f, z0 + 10.5f, cx + 7.5f, cy + 2.2f, z0 + 12.8f, ac2r, ac2g, ac2b, 0.95f, MAT_TECH, oid);
            }
        }
    }
}

/* =========================================================================
 * HIGH-RES 320x320 3x3 PCF SOFT SHADOW MAP
 * ========================================================================= */
#define SMAP_RES 320
static float g_smap[SMAP_RES * SMAP_RES];
static Vec3  g_sun_dir, g_sun_u, g_sun_v;

static void build_shadow_map(void) {
    g_sun_dir = vnorm((Vec3){ -0.52f, 0.44f, 0.732f });
    Vec3 up = {0, 0, 1};
    g_sun_u = vnorm((Vec3){ up.y*g_sun_dir.z - up.z*g_sun_dir.y,
                            up.z*g_sun_dir.x - up.x*g_sun_dir.z,
                            up.x*g_sun_dir.y - up.y*g_sun_dir.x });
    g_sun_v = (Vec3){ g_sun_dir.y*g_sun_u.z - g_sun_dir.z*g_sun_u.y,
                      g_sun_dir.z*g_sun_u.x - g_sun_dir.x*g_sun_u.z,
                      g_sun_dir.x*g_sun_u.y - g_sun_dir.y*g_sun_u.x };

    for (int i = 0; i < SMAP_RES * SMAP_RES; i++) g_smap[i] = -1e9f;
    float sscale = 0.86f;
    for (int t = 0; t < g_ntris; t++) {
        const Tri *tr = &g_tris[t];
        float sx[3], sy[3], sz[3];
        Vec3 vs[3] = { tr->v0, tr->v1, tr->v2 };
        for (int k = 0; k < 3; k++) {
            float dx = vs[k].x - 128.0f, dy = vs[k].y - 128.0f, dz = vs[k].z - 10.0f;
            sx[k] = (dx*g_sun_u.x + dy*g_sun_u.y + dz*g_sun_u.z) * sscale + SMAP_RES * 0.5f;
            sy[k] = (dx*g_sun_v.x + dy*g_sun_v.y + dz*g_sun_v.z) * sscale + SMAP_RES * 0.5f;
            sz[k] =  dx*g_sun_dir.x + dy*g_sun_dir.y + dz*g_sun_dir.z;
        }
        int x0 = (int)floorf(fminf(sx[0], fminf(sx[1], sx[2])));
        int x1 = (int)ceilf (fmaxf(sx[0], fmaxf(sx[1], sx[2])));
        int y0 = (int)floorf(fminf(sy[0], fminf(sy[1], sy[2])));
        int y1 = (int)ceilf (fmaxf(sy[0], fmaxf(sy[1], sy[2])));
        if (x0 < 0) x0 = 0; if (y0 < 0) y0 = 0;
        if (x1 >= SMAP_RES) x1 = SMAP_RES - 1; if (y1 >= SMAP_RES) y1 = SMAP_RES - 1;
        float denom = (sy[1]-sy[2])*(sx[0]-sx[2]) + (sx[2]-sx[1])*(sy[0]-sy[2]);
        if (fabsf(denom) < 1e-4f) continue;
        float inv_d = 1.0f / denom;
        for (int py = y0; py <= y1; py++) {
            for (int px = x0; px <= x1; px++) {
                float fx = px + 0.5f, fy = py + 0.5f;
                float w0 = ((sy[1]-sy[2])*(fx-sx[2]) + (sx[2]-sx[1])*(fy-sy[2])) * inv_d;
                float w1 = ((sy[2]-sy[0])*(fx-sx[2]) + (sx[0]-sx[2])*(fy-sy[2])) * inv_d;
                float w2 = 1.0f - w0 - w1;
                if (w0 >= -1e-4f && w1 >= -1e-4f && w2 >= -1e-4f) {
                    float z = w0*sz[0] + w1*sz[1] + w2*sz[2];
                    int idx = py * SMAP_RES + px;
                    if (z > g_smap[idx]) g_smap[idx] = z;
                }
            }
        }
    }
}

static inline float sample_shadow(float wx, float wy, float wz) {
    float dx = wx - 128.0f, dy = wy - 128.0f, dz = wz - 10.0f;
    float u = (dx*g_sun_u.x + dy*g_sun_u.y + dz*g_sun_u.z) * 0.86f + SMAP_RES * 0.5f;
    float v = (dx*g_sun_v.x + dy*g_sun_v.y + dz*g_sun_v.z) * 0.86f + SMAP_RES * 0.5f;
    float z =  dx*g_sun_dir.x + dy*g_sun_dir.y + dz*g_sun_dir.z;
    int iu = (int)u, iv = (int)v;
    if (iu < 1 || iu >= SMAP_RES - 2 || iv < 1 || iv >= SMAP_RES - 2) return 1.0f;
    float lit = 0.0f;
    for (int oy = -1; oy <= 1; oy++)
        for (int ox = -1; ox <= 1; ox++)
            if (z + 2.1f >= g_smap[(iv + oy) * SMAP_RES + (iu + ox)]) lit += (1.0f / 9.0f);
    return lit;
}

/* =========================================================================
 * 2x2 SUPERSAMPLED RASTERIZER + PROCEDURAL TEXTURES + SSAO + MANGA OUTLINES
 * Thread-local buffers allow all 32 yaw angles to render in parallel via OpenMP!
 * ========================================================================= */
typedef struct {
    float   ss_rgb[SS_W * SS_H * 3];
    float   ss_z[SS_W * SS_H];
    uint8_t ss_oid[SS_W * SS_H];
    uint8_t ss_titan[SS_W * SS_H]; /* 1 = duel-ground surface */
    int32_t ss_sid[SS_W * SS_H];   /* world-anchored surface id (see surface_id) */
    float   ss_base[SS_W * SS_H];  /* screen v of the surface point dropped to the z = 10 plane */
    uint8_t fb_rgb[VIEW_W * VIEW_H * 3];
    uint8_t fb_titan[VIEW_W * VIEW_H];
    float   fb_z[VIEW_W * VIEW_H];
    float   fb_base[VIEW_W * VIEW_H];
    float   fb_grad[VIEW_W * VIEW_H];
    int32_t fb_sid[VIEW_W * VIEW_H];
} RenderCtx;

/* World-anchored surface id: material x facing x 8-unit world cell. The palette a surface
 * gets is voted over every camera angle, so a rock face keeps its colours as the view turns. */
#define NSID (16 * 5 * 1024)
static inline int32_t surface_id(int mat, float wx, float wy, float nx, float ny, float nz) {
    int cx = ((int)(wx * 0.125f)) & 31, cy = ((int)(wy * 0.125f)) & 31;
    int nb = (nz > 0.70f) ? 4 : (fabsf(nx) > fabsf(ny)) ? (nx > 0 ? 0 : 1) : (ny > 0 ? 2 : 3);
    return ((mat & 15) * 5 + nb) * 1024 + cx * 32 + cy;
}

static void render_view_ssaa(RenderCtx *ctx, int ridx, int yaw_idx) {
    const RoomDef *rm = &ROOMS[ridx];
    float theta = (float)yaw_idx * (2.0f * (float)M_PI / (float)NUM_YAW);
    float ct = cosf(theta), st = sinf(theta);
    float elev = CAM_PITCH_DEG * (float)M_PI / 180.0f;
    float se = sinf(elev), ce = cosf(elev);
    float sc = CAM_SCALE * 2.0f; /* 2x2 Supersampling! */
    float u0s = U0 * 2.0f, v0s = V0 * 2.0f;

    memset(ctx->ss_rgb, 0, sizeof(ctx->ss_rgb));
    memset(ctx->ss_oid, 0, sizeof(ctx->ss_oid));
    memset(ctx->ss_titan, 0, sizeof(ctx->ss_titan));
    for (int i = 0; i < SS_W * SS_H; i++) { ctx->ss_z[i] = -1e9f; ctx->ss_sid[i] = -1; }

    Vec3 view_dir = { -st * ce, ct * ce, se };
    Vec3 half_vec = vnorm((Vec3){ g_sun_dir.x + view_dir.x, g_sun_dir.y + view_dir.y, g_sun_dir.z + view_dir.z });

    /* Preload room magma/foam highlight colors */
    RGB ac2_c = NES_PAL[rm->pal[2*4 + 3] & 0x3F];
    RGB cl0_c = NES_PAL[rm->pal[1*4 + 1] & 0x3F];

    for (int t = 0; t < g_ntris; t++) {
        const Tri *tr = &g_tris[t];
        float ndotv = tr->fn.x*view_dir.x + tr->fn.y*view_dir.y + tr->fn.z*view_dir.z;
        if (ndotv <= -0.10f) continue;

        float sx[3], sy[3], sz[3];
        Vec3 vs[3] = { tr->v0, tr->v1, tr->v2 };
        for (int k = 0; k < 3; k++) {
            float dx = vs[k].x - 128.0f, dy = vs[k].y - 128.0f, dz = vs[k].z - 10.0f;
            float xr =  ct * dx + st * dy;
            float yr = -st * dx + ct * dy;
            sx[k] = u0s + sc * xr;
            sy[k] = v0s + sc * (yr * se - dz * ce);
            sz[k] = yr * ce + dz * se;
        }
        float area = (sx[1]-sx[0])*(sy[2]-sy[0]) - (sy[1]-sy[0])*(sx[2]-sx[0]);
        if (fabsf(area) < 1e-4f) continue;

        int x0 = (int)floorf(fminf(sx[0], fminf(sx[1], sx[2])));
        int x1 = (int)ceilf (fmaxf(sx[0], fmaxf(sx[1], sx[2])));
        int y0 = (int)floorf(fminf(sy[0], fminf(sy[1], sy[2])));
        int y1 = (int)ceilf (fmaxf(sy[0], fmaxf(sy[1], sy[2])));
        if (x1 < 0 || y1 < 0 || x0 >= SS_W || y0 >= SS_H) continue;
        if (x0 < 0) x0 = 0; if (y0 < 0) y0 = 0;
        if (x1 >= SS_W) x1 = SS_W - 1; if (y1 >= SS_H) y1 = SS_H - 1;
        float inv_a = 1.0f / area;

        for (int py = y0; py <= y1; py++) {
            float fy = py + 0.5f;
            for (int px = x0; px <= x1; px++) {
                float fx = px + 0.5f;
                float w0 = ((sx[1]-fx)*(sy[2]-fy) - (sy[1]-fy)*(sx[2]-fx)) * inv_a;
                float w1 = ((sx[2]-fx)*(sy[0]-fy) - (sy[2]-fy)*(sx[0]-fx)) * inv_a;
                float w2 = 1.0f - w0 - w1;
                if (w0 >= -1e-4f && w1 >= -1e-4f && w2 >= -1e-4f) {
                    float z = w0*sz[0] + w1*sz[1] + w2*sz[2];
                    int idx = py * SS_W + px;
                    if (z > ctx->ss_z[idx]) {
                        ctx->ss_z[idx] = z;
                        ctx->ss_oid[idx] = tr->obj_id;
                        ctx->ss_titan[idx] = (tr->mat == MAT_VAULT || tr->mat == MAT_SEAL);

                        float wx = w0*tr->v0.x + w1*tr->v1.x + w2*tr->v2.x;
                        float wy = w0*tr->v0.y + w1*tr->v1.y + w2*tr->v2.y;
                        float wz = w0*tr->v0.z + w1*tr->v1.z + w2*tr->v2.z;
                        /* Screen row (1x) of this point dropped to the z = 10 plane: how near it is */
                        ctx->ss_base[idx] = V0 + CAM_SCALE * (-st * (wx - 128.0f) + ct * (wy - 128.0f)) * se;

                        /* Smooth interpolated vertex normal */
                        float nx = w0*tr->n0.x + w1*tr->n1.x + w2*tr->n2.x;
                        float ny = w0*tr->n0.y + w1*tr->n1.y + w2*tr->n2.y;
                        float nz = w0*tr->n0.z + w1*tr->n1.z + w2*tr->n2.z;
                        float nl = sqrtf(nx*nx + ny*ny + nz*nz);
                        if (nl > 1e-5f) { nx /= nl; ny /= nl; nz /= nl; }
                        ctx->ss_sid[idx] = surface_id(tr->mat, wx, wy, nx, ny, nz);

                        /* === PER-PIXEL PROCEDURAL WORLD-SPACE TEXTURING === */
                        float br = tr->r, bg = tr->g, bb = tr->b, em = tr->em;
                        float tex_mul = 1.0f;
                        float spec = 0.0f;

                        if (tr->mat == MAT_ROAD) {
                            /* Staggered ancient carved stone flagstones + mortar lines! */
                            int row = (int)floorf(wy / 6.0f);
                            float fx_s = fmodf(wx + (row & 1) * 4.0f + 256.0f, 8.0f);
                            float fy_s = fmodf(wy + 256.0f, 6.0f);
                            float grain = fbm2(wx * 0.35f, wy * 0.35f);
                            int blk = (int)floorf((wx + (row & 1) * 4.0f) / 8.0f);
                            float tile_var = 0.90f + 0.16f * hash2f(blk, row);
                            if (fx_s < 0.75f || fy_s < 0.70f) {
                                tex_mul = 0.62f; /* Crisp recessed stone mortar! */
                            } else {
                                tex_mul = tile_var * (0.93f + 0.12f * grain);
                            }
                        } else if (tr->mat == MAT_GROUND) {
                            /* Organic terrain micro-detail (pebbles, soil drift, moss) */
                            float g0 = fbm2(wx * 0.16f + ridx, wy * 0.16f);
                            float g1 = vnoise2(wx * 0.65f, wy * 0.65f);
                            tex_mul = 0.80f + 0.28f * g0 + 0.10f * g1;
                        } else if (tr->mat == MAT_CLIFF || tr->mat == MAT_SKIRT) {
                            /* Geological horizontal rock strata + vertical fracture veins! */
                            float warp = 2.6f * fbm2(wx * 0.09f, wy * 0.09f);
                            float strata = 0.5f + 0.5f * sinf((wz + warp) * 1.15f);
                            float crack = vnoise2(wx * 0.35f + wy * 0.12f, wz * 0.20f);
                            float top_cap = (nz > 0.72f) ? 1.08f : 0.86f;
                            tex_mul = top_cap * (0.76f + 0.32f * strata);
                            if (crack < 0.16f) tex_mul *= 0.72f;
                        } else if (tr->mat == MAT_WATER) {
                            if (rm->biome_style == 0) {
                                /* CALDERA MAGMA: Dark volcanic crust floating over glowing lava veins! */
                                float v = fbm2(wx * 0.14f, wy * 0.14f);
                                float vein = fabsf(v - 0.50f);
                                if (vein < 0.075f) {
                                    br = (float)ac2_c.r; bg = (float)ac2_c.g; bb = (float)ac2_c.b;
                                    em = 0.98f; tex_mul = 1.08f;
                                } else if (vein < 0.14f) {
                                    em = 0.82f; tex_mul = 0.98f;
                                } else {
                                    br = (float)cl0_c.r; bg = (float)cl0_c.g; bb = (float)cl0_c.b;
                                    em = 0.15f; tex_mul = 0.80f;
                                }
                            } else {
                                /* AQUEDUCT / TRENCH WATER: Shimmering ripples + coastal foam! */
                                float rip = sinf(wx * 0.55f + wy * 0.32f + 2.5f * vnoise2(wx * 0.15f, wy * 0.15f));
                                tex_mul = 0.88f + 0.18f * rip;
                                if (rip > 0.72f) {
                                    br = 0.55f*br + 0.45f*(float)ac2_c.r;
                                    bg = 0.55f*bg + 0.45f*(float)ac2_c.g;
                                    bb = 0.55f*bb + 0.45f*(float)ac2_c.b;
                                }
                                spec = 0.25f;
                            }
                        } else if (tr->mat == MAT_PILLAR) {
                            /* Horizontal masonry courses + carved vertical stone fluting */
                            float course = fmodf(wz + 64.0f, 3.8f);
                            float flute = 0.5f + 0.5f * sinf((wx + wy) * 1.4f);
                            tex_mul = (course < 0.38f) ? 0.72f : (0.90f + 0.14f * flute);
                        } else if (tr->mat == MAT_BOULDER) {
                            float grain = fbm2(wx * 0.32f + wz * 0.25f, wy * 0.32f);
                            tex_mul = 0.80f + 0.32f * grain;
                        } else if (tr->mat == MAT_VAULT) {
                            /* Glowing energy rune bands carved into monolithic stone! */
                            float band = fmodf(wz + 64.0f, 4.5f);
                            if (band < 0.65f && nz < 0.5f) {
                                em = fmaxf(em, 0.82f);
                                tex_mul = 1.18f;
                            } else {
                                tex_mul = 0.90f + 0.12f * vnoise2(wx * 0.4f, wz * 0.4f);
                            }
                        } else if (tr->mat == MAT_MUSH) {
                            /* Spotted bioluminescent fungal caps */
                            float spot = vnoise2(wx * 0.55f, wy * 0.55f);
                            if (spot > 0.74f && wz > 24.0f) {
                                em = 0.80f; tex_mul = 1.22f;
                            }
                        } else if (tr->mat == MAT_CRYSTAL || tr->mat == MAT_SEAL) {
                            /* Sharp faceted specular sheen */
                            spec = 0.55f;
                            tex_mul = 0.92f + 0.16f * sinf(wz * 0.9f + wx * 0.4f);
                        } else if (tr->mat == MAT_TECH) {
                            spec = 0.30f;
                            float seam = fmodf(wz + 64.0f, 3.0f);
                            tex_mul = (seam < 0.30f) ? 0.78f : 1.02f;
                        }

                        /* 3-Point Lighting + Soft PCF Shadow + Subtle Specular */
                        float ndotl = fmaxf(0.0f, nx*g_sun_dir.x + ny*g_sun_dir.y + nz*g_sun_dir.z);
                        float sh = (em > 0.6f) ? 1.0f : sample_shadow(wx, wy, wz);
                        float hemi = 0.24f + 0.18f * fmaxf(0.0f, nz);
                        float ndoth = fmaxf(0.0f, nx*half_vec.x + ny*half_vec.y + nz*half_vec.z);
                        float sp_term = (spec > 0.0f) ? (spec * powf(ndoth, 10.0f) * sh) : 0.0f;

                        float shade = hemi + ndotl * (0.22f + 0.64f * sh) + sp_term;
                        if (em > 0.0f) shade = shade * (1.0f - em) + 1.05f * em;
                        shade *= tex_mul;
                        if (shade > 1.16f) shade = 1.16f;

                        float cr = br * shade, cg = bg * shade, cb = bb * shade;
                        if (cr > 255.0f) cr = 255.0f;
                        if (cg > 255.0f) cg = 255.0f;
                        if (cb > 255.0f) cb = 255.0f;
                        ctx->ss_rgb[idx*3 + 0] = cr;
                        ctx->ss_rgb[idx*3 + 1] = cg;
                        ctx->ss_rgb[idx*3 + 2] = cb;
                    }
                }
            }
        }
    }

    /* === POST-PASS ON 768x608 SS BUFFER: SSAO CREVICES + MANGA CEL-EDGE INK === */
    static const int ao_dx[8] = { -3,  3,  0,  0, -5,  5, -5,  5 };
    static const int ao_dy[8] = {  0,  0, -3,  3, -5, -5,  5,  5 };

    for (int py = 0; py < SS_H; py++) {
        for (int px = 0; px < SS_W; px++) {
            int idx = py * SS_W + px;
            float zc = ctx->ss_z[idx];
            if (zc < -1e8f) continue;
            uint8_t oc = ctx->ss_oid[idx];

            /* 1. 8-tap Screen-Space Ambient Occlusion (darkens cliff & pillar bases!) */
            int occ = 0;
            for (int k = 0; k < 8; k++) {
                int nx = px + ao_dx[k], ny = py + ao_dy[k];
                if (nx >= 0 && nx < SS_W && ny >= 0 && ny < SS_H) {
                    float dz = ctx->ss_z[ny * SS_W + nx] - zc;
                    if (dz > 1.8f && dz < 22.0f) occ++;
                }
            }
            float mul = 1.0f - 0.052f * (float)occ;

            /* 2. Subtle Manga Silhouette Ink Outlines on Landmark & Cliff Edges! */
            int is_edge = 0;
            if (px > 0 && px < SS_W - 1 && py > 0 && py < SS_H - 1) {
                float zl = ctx->ss_z[idx - 1], zr = ctx->ss_z[idx + 1];
                float zu = ctx->ss_z[idx - SS_W], zd = ctx->ss_z[idx + SS_W];
                /* Draw ink on foreground silhouette side where depth drops sharply! */
                if ((zc - zl > 9.5f) || (zc - zr > 9.5f) || (zc - zu > 9.5f) || (zc - zd > 9.5f))
                    is_edge = 1;
                else if (oc >= 2) {
                    uint8_t ol = ctx->ss_oid[idx - 1], or_ = ctx->ss_oid[idx + 1];
                    uint8_t ou = ctx->ss_oid[idx - SS_W], od = ctx->ss_oid[idx + SS_W];
                    if ((ol != oc && zc >= zl - 1.5f) || (or_ != oc && zc >= zr - 1.5f) ||
                        (ou != oc && zc >= zu - 1.5f) || (od != oc && zc >= zd - 1.5f))
                        is_edge = 1;
                }
            }
            if (is_edge) mul *= 0.56f;

            ctx->ss_rgb[idx*3 + 0] *= mul;
            ctx->ss_rgb[idx*3 + 1] *= mul;
            ctx->ss_rgb[idx*3 + 2] *= mul;
        }
    }

    /* === 2x2 BOX DOWNSAMPLE (768x608 -> 384x304) === */
    for (int py = 0; py < VIEW_H; py++) {
        for (int px = 0; px < VIEW_W; px++) {
            float r = 0, g = 0, b = 0, zmax = -1e9f, base = -1e9f;
            int cnt = 0, titan = 0, sid = -1;
            for (int sy = 0; sy < 2; sy++) {
                for (int sx = 0; sx < 2; sx++) {
                    int si = (py * 2 + sy) * SS_W + (px * 2 + sx);
                    r += ctx->ss_rgb[si*3 + 0];
                    g += ctx->ss_rgb[si*3 + 1];
                    b += ctx->ss_rgb[si*3 + 2];
                    titan += ctx->ss_titan[si];
                    if (ctx->ss_z[si] > zmax) { zmax = ctx->ss_z[si]; base = ctx->ss_base[si]; sid = ctx->ss_sid[si]; }
                    if (ctx->ss_z[si] > -1e8f) cnt++;
                }
            }
            int di = py * VIEW_W + px;
            ctx->fb_titan[di] = (titan >= 2);
            ctx->fb_sid[di] = sid;
            ctx->fb_z[di] = (cnt > 0) ? zmax : -1e9f;
            ctx->fb_base[di] = (cnt > 0) ? base : -1e9f;
            int ir = (int)(r * 0.25f + 0.5f), ig = (int)(g * 0.25f + 0.5f), ib = (int)(b * 0.25f + 0.5f);
            if (ir > 255) ir = 255; if (ig > 255) ig = 255; if (ib > 255) ib = 255;
            ctx->fb_rgb[di*3 + 0] = (uint8_t)ir;
            ctx->fb_rgb[di*3 + 1] = (uint8_t)ig;
            ctx->fb_rgb[di*3 + 2] = (uint8_t)ib;
        }
    }

    /* Compute local RGB gradient magnitude for slope-aware gentle dithering */
    for (int py = 0; py < VIEW_H; py++) {
        for (int px = 0; px < VIEW_W; px++) {
            int xm = px > 0 ? px - 1 : 0, xp = px < VIEW_W - 1 ? px + 1 : VIEW_W - 1;
            int ym = py > 0 ? py - 1 : 0, yp = py < VIEW_H - 1 ? py + 1 : VIEW_H - 1;
            int il = (py * VIEW_W + xm) * 3, ir = (py * VIEW_W + xp) * 3;
            int iu = (ym * VIEW_W + px) * 3, id = (yp * VIEW_W + px) * 3;
            float gx = fabsf((float)ctx->fb_rgb[ir]   - ctx->fb_rgb[il])
                     + fabsf((float)ctx->fb_rgb[ir+1] - ctx->fb_rgb[il+1])
                     + fabsf((float)ctx->fb_rgb[ir+2] - ctx->fb_rgb[il+2]);
            float gy = fabsf((float)ctx->fb_rgb[id]   - ctx->fb_rgb[iu])
                     + fabsf((float)ctx->fb_rgb[id+1] - ctx->fb_rgb[iu+1])
                     + fabsf((float)ctx->fb_rgb[id+2] - ctx->fb_rgb[iu+2]);
            ctx->fb_grad[py * VIEW_W + px] = (gx + gy) / 6.0f;
        }
    }
}

/* =========================================================================
 * PERCEPTUAL EDGE-WEIGHTED TILE QUANTIZER + 3-PASS BUCKETED LLOYD REFINEMENT
 * ========================================================================= */
typedef struct {
    uint8_t  chr[16];
    uint8_t  px[64];
    float    feat[64];  /* Perceptual luminance feature (0..3) */
    float    ew[64];    /* Local edge importance weight (1.0 .. 1.8) */
    uint32_t count;
    uint32_t hash;
    int32_t  mapped_id;
} RawTile;

#define HT_SIZE (1 << 19)
static int32_t  g_ht[HT_SIZE];
static RawTile *g_raw_tiles = NULL;
static int      g_nraw = 0, g_capraw = 0;

static uint32_t g_grp_raw[96][VIEW_TILES];
static uint8_t  g_grp_pal[96][VIEW_TILES];
static uint8_t  g_grp_dep[96][VIEW_TILES];
static uint8_t  g_final_chr[MAX_BG_TILES][16];
static int      g_nfinal = 0;

static uint8_t g_all_views[NUM_VIEWS][VIEW_RAW_SZ];

static uint32_t fnv1a_16(const uint8_t *b) {
    uint32_t h = 2166136261u;
    for (int i = 0; i < 16; i++) { h ^= b[i]; h *= 16777619u; }
    return h;
}

static uint32_t intern_tile(const uint8_t px[64], const uint8_t chr[16]) {
    uint32_t h = fnv1a_16(chr);
    uint32_t slot = h & (HT_SIZE - 1);
    while (g_ht[slot] != -1) {
        int32_t id = g_ht[slot];
        if (g_raw_tiles[id].hash == h && memcmp(g_raw_tiles[id].chr, chr, 16) == 0) {
            g_raw_tiles[id].count++;
            return (uint32_t)id;
        }
        slot = (slot + 1) & (HT_SIZE - 1);
    }
    if (g_nraw >= g_capraw) {
        g_capraw = g_capraw ? g_capraw * 2 : 65536;
        g_raw_tiles = (RawTile *)realloc(g_raw_tiles, (size_t)g_capraw * sizeof(RawTile));
    }
    int32_t id = g_nraw++;
    memcpy(g_raw_tiles[id].chr, chr, 16);
    memcpy(g_raw_tiles[id].px, px, 64);
    /* Perceptual nonlinear ramp & edge-importance weighting (protects crisp outlines!) */
    static const float L_RAMP[4] = { 0.0f, 1.05f, 2.00f, 3.00f };
    for (int y = 0; y < 8; y++) {
        for (int x = 0; x < 8; x++) {
            int k = y * 8 + x;
            g_raw_tiles[id].feat[k] = L_RAMP[px[k] & 3];
            int diff = 0;
            if (x > 0 && px[k] != px[k - 1]) diff++;
            if (x < 7 && px[k] != px[k + 1]) diff++;
            if (y > 0 && px[k] != px[k - 8]) diff++;
            if (y < 7 && px[k] != px[k + 8]) diff++;
            g_raw_tiles[id].ew[k] = (diff > 0) ? (1.0f + 0.22f * (float)diff) : 1.0f;
        }
    }
    g_raw_tiles[id].count = 1;
    g_raw_tiles[id].hash = h;
    g_raw_tiles[id].mapped_id = id;
    g_ht[slot] = id;
    return (uint32_t)id;
}

static inline int cdist(int r0, int g0, int b0, RGB c) {
    /* Redmean perceptual RGB distance approximation */
    int rmean = (r0 + (int)c.r) >> 1;
    int dr = r0 - (int)c.r, dg = g0 - (int)c.g, db = b0 - (int)c.b;
    return (((512 + rmean) * dr * dr) >> 8) + 4 * dg * dg + (((767 - rmean) * db * db) >> 8);
}

/* Pre-encoded view tile batch (thread-safe per yaw angle, then interned serially) */
typedef struct {
    uint8_t px[VIEW_TILES][64];
    uint8_t chr[VIEW_TILES][16];
    uint8_t pal[VIEW_TILES];
    uint8_t dep[VIEW_TILES];
} EncodedView;

/* Palette votes per surface (pass 1) and the winner each surface keeps (pass 2) */
static float  g_votes[NSID][4];
static int8_t g_pref[NSID];
#define PAL_COHERE 1.45f   /* a tile pays this much more for leaving its surface's palette */

static int dominant_sid(const RenderCtx *ctx, int tx, int ty, int *share) {
    int32_t ids[64]; int cnt[64], n = 0, best = -1, bc = 0;
    for (int k = 0; k < 64; k++) {
        int32_t s = ctx->fb_sid[(ty * 8 + k / 8) * VIEW_W + tx * 8 + k % 8];
        if (s < 0) continue;
        int j = 0;
        while (j < n && ids[j] != s) j++;
        if (j == n) { ids[n] = s; cnt[n++] = 0; }
        if (++cnt[j] > bc) { bc = cnt[j]; best = s; }
    }
    /* share of the tile on surfaces of the dominant one's material */
    int same = 0;
    for (int j = 0; j < n; j++) if (ids[j] / 5120 == best / 5120) same += cnt[j];
    *share = same;
    return best;
}

static void encode_view_pixels(const RenderCtx *ctx, int ridx, EncodedView *out, int vote) {
    RGB bpals[4][4];
    for (int p = 0; p < 4; p++)
        for (int c = 0; c < 4; c++)
            bpals[p][c] = NES_PAL[g_pal[ridx][p*4 + c] & 0x3F];

    for (int ty = 0; ty < VIEW_HT; ty++) {
        for (int tx = 0; tx < VIEW_WT; tx++) {
            int best_p = 0;
            int64_t best_err = (int64_t)1 << 60;
            uint8_t best_px[64];

            /* BG3 is exclusive to boss entrances: forced on tiles they clearly occupy,
             * optional on their fringe tiles, forbidden everywhere else. */
            int titan_px = 0;
            for (int ly = 0; ly < 8; ly++)
                for (int lx = 0; lx < 8; lx++)
                    titan_px += ctx->fb_titan[(ty*8 + ly) * VIEW_W + tx*8 + lx];
            int p_min = (titan_px >= TITAN_MIN_PX) ? PAL_TITAN : 0;
            int p_max = (titan_px > 0) ? PAL_TITAN : PAL_TITAN - 1;
            int share = 0;
            int sid = dominant_sid(ctx, tx, ty, &share);
            /* Only single-material tiles keep their surface's palette: tiles where two
             * materials meet stay free to take the bridge palette. */
            int pref = (!vote && sid >= 0 && share >= 52) ? g_pref[sid] : -1;

            for (int p = p_min; p <= p_max; p++) {
                uint8_t cur_px[64];
                int64_t err = 0;
                for (int ly = 0; ly < 8; ly++) {
                    int py = ty * 8 + ly;
                    for (int lx = 0; lx < 8; lx++) {
                        int px = tx * 8 + lx;
                        int pidx = py * VIEW_W + px;
                        int idx = pidx * 3;
                        int r0 = ctx->fb_rgb[idx+0], g0 = ctx->fb_rgb[idx+1], b0 = ctx->fb_rgb[idx+2];
                        /* Gentle gradient-aware Bayer dithering: clean flat faces, smooth slopes! */
                        float damp = 13.0f + fminf(11.0f, ctx->fb_grad[pidx] * 0.45f);
                        float bv = BAYER4[py & 3][px & 3] * damp;
                        int r = r0 + (int)bv, g = g0 + (int)bv, b = b0 + (int)bv;
                        if (r < 0) r = 0; else if (r > 255) r = 255;
                        if (g < 0) g = 0; else if (g > 255) g = 255;
                        if (b < 0) b = 0; else if (b > 255) b = 255;
                        int bc = 0, bd = 1 << 30;
                        for (int c = 0; c < 4; c++) {
                            int d = cdist(r, g, b, bpals[p][c]);
                            if (d < bd) { bd = d; bc = c; }
                        }
                        cur_px[ly*8 + lx] = (uint8_t)bc;
                        err += cdist(r0, g0, b0, bpals[p][bc]);
                    }
                }
                if (p == 2) err = (int64_t)((float)err / BG2_BIAS);
                if (pref >= 0 && p != pref && p != PAL_TITAN) err = (int64_t)((float)err * PAL_COHERE);
                if (err < best_err) { best_err = err; best_p = p; memcpy(best_px, cur_px, 64); }
            }
            if (vote) {
                if (sid >= 0 && best_p != PAL_TITAN) {
                    #pragma omp atomic
                    g_votes[sid][best_p] += 1.0f;
                }
                continue;
            }

            int tidx = ty * VIEW_WT + tx;
            memcpy(out->px[tidx], best_px, 64);
            for (int row = 0; row < 8; row++) {
                uint8_t p0 = 0, p1 = 0;
                for (int col = 0; col < 8; col++) {
                    uint8_t v = best_px[row*8 + col];
                    p0 = (uint8_t)((p0 << 1) | (v & 1));
                    p1 = (uint8_t)((p1 << 1) | ((v >> 1) & 1));
                }
                out->chr[tidx][row] = p0;
                out->chr[tidx][row + 8] = p1;
            }

            /* Occlusion: how far toward the camera this tile's scenery reaches, measured on the
             * ground plane. An upright sprite whose feet are further back than that is behind it.
             * Stored as a 4-bit step of OCC_STEP below the tile's top row (0 = never in front). */
            float bs[64]; int nb = 0;
            for (int ly = 0; ly < 8; ly++)
                for (int lx = 0; lx < 8; lx++) {
                    float bv = ctx->fb_base[(ty*8 + ly)*VIEW_W + (tx*8 + lx)];
                    if (bv > -1e8f) bs[nb++] = bv;
                }
            uint8_t dq = 0;
            if (nb > 0) {
                for (int i = 1; i < nb; i++) {
                    float key = bs[i]; int j = i - 1;
                    while (j >= 0 && bs[j] > key) { bs[j+1] = bs[j]; j--; }
                    bs[j+1] = key;
                }
                float off = bs[nb / 2] - (float)(ty * 8);   /* median: most of the tile must be in front */
                for (int q = 15; q > 0; q--)
                    if (off >= (float)OCC_STEP[q]) { dq = (uint8_t)q; break; }
            }
            out->pal[tidx] = (uint8_t)best_p;
            out->dep[tidx] = dq;
        }
    }
}

typedef struct { int start, count, split_dim; float split_val; int64_t err_score; } Cluster;
static int32_t *g_order = NULL;
static Cluster  g_heap[MAX_BG_TILES + 16];
static int      g_heap_n = 0;

static void compute_split(Cluster *cl) {
    if (cl->count <= 1) { cl->err_score = 0; cl->split_dim = 0; cl->split_val = 0; return; }
    double mean[64] = {0}, wsum[64] = {0};
    for (int i = 0; i < cl->count; i++) {
        const RawTile *rt = &g_raw_tiles[g_order[cl->start + i]];
        double cnt = (double)rt->count;
        for (int d = 0; d < 64; d++) {
            double w = cnt * (double)rt->ew[d];
            mean[d] += w * (double)rt->feat[d];
            wsum[d] += w;
        }
    }
    for (int d = 0; d < 64; d++) mean[d] /= (wsum[d] > 1e-9 ? wsum[d] : 1.0);
    double best_v = -1, tot = 0; int best_d = 0;
    for (int d = 0; d < 64; d++) {
        double v = 0;
        for (int i = 0; i < cl->count; i++) {
            const RawTile *rt = &g_raw_tiles[g_order[cl->start + i]];
            double df = (double)rt->feat[d] - mean[d];
            v += (double)rt->count * (double)rt->ew[d] * df * df;
        }
        tot += v;
        if (v > best_v) { best_v = v; best_d = d; }
    }
    cl->split_dim = best_d; cl->split_val = (float)mean[best_d]; cl->err_score = (int64_t)(tot * 100.0);
}

static void hpush(Cluster c) {
    int i = g_heap_n++; g_heap[i] = c;
    while (i > 0) {
        int p = (i - 1) >> 1;
        if (g_heap[p].err_score >= g_heap[i].err_score) break;
        Cluster t = g_heap[p]; g_heap[p] = g_heap[i]; g_heap[i] = t; i = p;
    }
}
static Cluster hpop(void) {
    Cluster top = g_heap[0]; g_heap[0] = g_heap[--g_heap_n];
    int i = 0;
    while (1) {
        int l = 2*i+1, r = 2*i+2, b = i;
        if (l < g_heap_n && g_heap[l].err_score > g_heap[b].err_score) b = l;
        if (r < g_heap_n && g_heap[r].err_score > g_heap[b].err_score) b = r;
        if (b == i) break;
        Cluster t = g_heap[i]; g_heap[i] = g_heap[b]; g_heap[b] = t; i = b;
    }
    return top;
}

static void encode_px_to_chr(const uint8_t cpx[64], uint8_t chr[16]) {
    for (int row = 0; row < 8; row++) {
        uint8_t p0 = 0, p1 = 0;
        for (int col = 0; col < 8; col++) {
            uint8_t v = cpx[row*8 + col];
            p0 = (uint8_t)((p0 << 1) | (v & 1));
            p1 = (uint8_t)((p1 << 1) | ((v >> 1) & 1));
        }
        chr[row] = p0; chr[row + 8] = p1;
    }
}

/* Fast coarse-to-fine bucketed Lloyd refinement over 16,384 centroids! */
#define N_COARSE 128

static void quantize_group(const char *chr_path, int grp, int max_tiles) {
    /* Ensure local Tile 0 is ALWAYS reserved pure solid black ($00)! */
    uint8_t zpx[64] = {0}, zchr[16] = {0};
    int32_t black_id = (int32_t)intern_tile(zpx, zchr);

    if (g_nraw <= max_tiles) {
        g_nfinal = g_nraw;
        /* Put black_id at slot 0 */
        memset(g_final_chr[0], 0, 16);
        g_raw_tiles[black_id].mapped_id = 0;
        int dst = 1;
        for (int i = 0; i < g_nraw; i++) {
            if (i == black_id) continue;
            memcpy(g_final_chr[dst], g_raw_tiles[i].chr, 16);
            g_raw_tiles[i].mapped_id = dst++;
        }
        printf("  Quarter %d: %d raw tiles -> %d CHR tiles (LOSSLESS!)\n", grp, g_nraw, g_nfinal);
    } else {
        /* Collect all non-black raw tiles for (max_tiles - 1) clusters (slot 0 = pure black!) */
        int n_nb = g_nraw - 1;
        g_order = (int32_t *)malloc((size_t)n_nb * sizeof(int32_t));
        int oi = 0;
        for (int i = 0; i < g_nraw; i++) if (i != black_id) g_order[oi++] = i;

        g_heap_n = 0;
        Cluster root = { 0, n_nb, 0, 0, 0 };
        compute_split(&root); hpush(root);
        int target_k = max_tiles - 1;
        while (g_heap_n < target_k) {
            Cluster cl = hpop();
            if (cl.count <= 1 || cl.err_score <= 0) { hpush(cl); break; }
            int dim = cl.split_dim; float th = cl.split_val;
            int l = cl.start, r = cl.start + cl.count - 1;
            while (l <= r) {
                while (l <= r && g_raw_tiles[g_order[l]].feat[dim] <= th) l++;
                while (l <= r && g_raw_tiles[g_order[r]].feat[dim] >  th) r--;
                if (l < r) { int32_t t = g_order[l]; g_order[l] = g_order[r]; g_order[r] = t; l++; r--; }
            }
            int lc = l - cl.start;
            if (lc <= 0 || lc >= cl.count) lc = cl.count / 2;
            Cluster c1 = { cl.start, lc, 0, 0, 0 };
            Cluster c2 = { cl.start + lc, cl.count - lc, 0, 0, 0 };
            compute_split(&c1); compute_split(&c2);
            hpush(c1); hpush(c2);
        }

        g_nfinal = g_heap_n + 1; /* +1 for reserved black tile 0 */
        float (*cents)[64] = (float (*)[64])calloc((size_t)g_nfinal, sizeof(float[64]));
        uint8_t (*cpx_arr)[64] = (uint8_t (*)[64])calloc((size_t)g_nfinal, sizeof(uint8_t[64]));

        /* Slot 0 = solid black */
        g_raw_tiles[black_id].mapped_id = 0;

        /* Initial centroids from variance-split clusters */
        for (int ci = 0; ci < g_heap_n; ci++) {
            int cid = ci + 1;
            Cluster cl = g_heap[ci];
            double mean[64] = {0}, wsum[64] = {0};
            for (int i = 0; i < cl.count; i++) {
                RawTile *rt = &g_raw_tiles[g_order[cl.start + i]];
                rt->mapped_id = cid;
                double cnt = (double)rt->count;
                for (int d = 0; d < 64; d++) {
                    double w = cnt * (double)rt->ew[d];
                    mean[d] += w * (double)rt->feat[d];
                    wsum[d] += w;
                }
            }
            for (int d = 0; d < 64; d++) cents[cid][d] = (float)(mean[d] / (wsum[d] > 1e-9 ? wsum[d] : 1.0));
        }

        /* === 3 PASSES OF BUCKETED LLOYD (K-MEANS) REFINEMENT (OPENMP PARALLEL!) === */
        static float coarse_c[N_COARSE][64];
        int *c_bucket = (int *)malloc((size_t)g_nfinal * sizeof(int));
        int *b_head   = (int *)malloc((size_t)N_COARSE * sizeof(int));
        int *b_next   = (int *)malloc((size_t)g_nfinal * sizeof(int));

        /* Seed 128 coarse buckets evenly across initial centroids */
        for (int b = 0; b < N_COARSE; b++) {
            int src = 1 + (b * (g_nfinal - 1)) / N_COARSE;
            memcpy(coarse_c[b], cents[src], sizeof(float[64]));
        }

        for (int pass = 0; pass < 3; pass++) {
            /* 1. Assign each fine centroid (1..g_nfinal-1) to its nearest coarse bucket */
            #pragma omp parallel for schedule(static)
            for (int cid = 1; cid < g_nfinal; cid++) {
                int best_b = 0; float best_d = 1e30f;
                for (int b = 0; b < N_COARSE; b++) {
                    float d = 0.0f;
                    for (int k = 0; k < 64; k += 4) {
                        float df0 = cents[cid][k]   - coarse_c[b][k];
                        float df1 = cents[cid][k+1] - coarse_c[b][k+1];
                        float df2 = cents[cid][k+2] - coarse_c[b][k+2];
                        float df3 = cents[cid][k+3] - coarse_c[b][k+3];
                        d += df0*df0 + df1*df1 + df2*df2 + df3*df3;
                    }
                    if (d < best_d) { best_d = d; best_b = b; }
                }
                c_bucket[cid] = best_b;
            }
            /* Update coarse bucket centers & build bucket linked lists */
            memset(coarse_c, 0, sizeof(coarse_c));
            int b_cnt[N_COARSE] = {0};
            for (int b = 0; b < N_COARSE; b++) b_head[b] = -1;
            for (int cid = 1; cid < g_nfinal; cid++) {
                int b = c_bucket[cid];
                b_next[cid] = b_head[b];
                b_head[b] = cid;
                b_cnt[b]++;
                for (int d = 0; d < 64; d++) coarse_c[b][d] += cents[cid][d];
            }
            for (int b = 0; b < N_COARSE; b++)
                if (b_cnt[b] > 0) for (int d = 0; d < 64; d++) coarse_c[b][d] /= (float)b_cnt[b];

            /* 2. Reassign each raw tile to best fine centroid in its 4 nearest coarse buckets! */
            #pragma omp parallel for schedule(dynamic, 256)
            for (int i = 0; i < g_nraw; i++) {
                if (i == black_id) continue;
                RawTile *rt = &g_raw_tiles[i];
                /* Find top 4 nearest coarse buckets */
                int top_b[4] = {0, 0, 0, 0};
                float top_d[4] = {1e30f, 1e30f, 1e30f, 1e30f};
                for (int b = 0; b < N_COARSE; b++) {
                    if (b_head[b] < 0) continue;
                    float d = 0.0f;
                    for (int k = 0; k < 64; k += 4) {
                        float df0 = rt->feat[k]   - coarse_c[b][k];
                        float df1 = rt->feat[k+1] - coarse_c[b][k+1];
                        float df2 = rt->feat[k+2] - coarse_c[b][k+2];
                        float df3 = rt->feat[k+3] - coarse_c[b][k+3];
                        d += df0*df0 + df1*df1 + df2*df2 + df3*df3;
                    }
                    if (d < top_d[3]) {
                        int pos = 3;
                        while (pos > 0 && d < top_d[pos - 1]) {
                            top_d[pos] = top_d[pos - 1]; top_b[pos] = top_b[pos - 1];
                            pos--;
                        }
                        top_d[pos] = d; top_b[pos] = b;
                    }
                }
                /* Start with current centroid as incumbent */
                int best_c = rt->mapped_id;
                float best_d = 0.0f;
                for (int k = 0; k < 64; k++) {
                    float df = rt->feat[k] - cents[best_c][k];
                    best_d += rt->ew[k] * df * df;
                }
                for (int tb = 0; tb < 4; tb++) {
                    for (int cid = b_head[top_b[tb]]; cid >= 0; cid = b_next[cid]) {
                        float d = 0.0f;
                        for (int k = 0; k < 64; k++) {
                            float df = rt->feat[k] - cents[cid][k];
                            d += rt->ew[k] * df * df;
                            if (d >= best_d) break;
                        }
                        if (d < best_d) { best_d = d; best_c = cid; }
                    }
                }
                rt->mapped_id = best_c;
            }

            /* 3. Recompute exact weighted centroids */
            double (*acc)[64] = (double (*)[64])calloc((size_t)g_nfinal, sizeof(double[64]));
            double (*aws)[64] = (double (*)[64])calloc((size_t)g_nfinal, sizeof(double[64]));
            for (int i = 0; i < g_nraw; i++) {
                if (i == black_id) continue;
                const RawTile *rt = &g_raw_tiles[i];
                int cid = rt->mapped_id;
                double cnt = (double)rt->count;
                for (int d = 0; d < 64; d++) {
                    double w = cnt * (double)rt->ew[d];
                    acc[cid][d] += w * (double)rt->feat[d];
                    aws[cid][d] += w;
                }
            }
            for (int cid = 1; cid < g_nfinal; cid++) {
                if (aws[cid][0] > 1e-9) {
                    for (int d = 0; d < 64; d++) cents[cid][d] = (float)(acc[cid][d] / aws[cid][d]);
                }
            }
            free(acc); free(aws);
        }

        free(c_bucket); free(b_head); free(b_next);

        /* Snap final centroids to NES 2-bit pixel levels (0..3) and encode CHR! */
        static const float L_RAMP[4] = { 0.0f, 1.05f, 2.00f, 3.00f };
        memset(g_final_chr[0], 0, 16);
        for (int cid = 1; cid < g_nfinal; cid++) {
            for (int d = 0; d < 64; d++) {
                float v = cents[cid][d];
                int best_q = 0; float bd = 1e30f;
                for (int q = 0; q < 4; q++) {
                    float dd = fabsf(v - L_RAMP[q]);
                    if (dd < bd) { bd = dd; best_q = q; }
                }
                cpx_arr[cid][d] = (uint8_t)best_q;
            }
            encode_px_to_chr(cpx_arr[cid], g_final_chr[cid]);
        }

        /* Measure final pixel RMS error */
        double mse = 0.0, npx = 0.0;
        for (int i = 0; i < g_nraw; i++) {
            const RawTile *rt = &g_raw_tiles[i];
            int cid = rt->mapped_id;
            for (int d = 0; d < 64; d++) {
                double df = (double)rt->px[d] - (double)cpx_arr[cid][d];
                mse += (double)rt->count * df * df;
            }
            npx += (double)rt->count * 64.0;
        }
        printf("  Quarter %d: %d raw tiles -> %d CHR tiles (Lloyd-3 RMS err=%.4f)\n",
               grp, g_nraw, g_nfinal, sqrt(mse / npx));

        free(cents); free(cpx_arr); free(g_order);
    }

    FILE *f = fopen(chr_path, "wb");
    uint8_t zero[16] = {0};
    for (int i = 0; i < max_tiles; i++)
        fwrite(i < g_nfinal ? g_final_chr[i] : zero, 1, 16, f);
    fclose(f);
}

static void save_preview_ppm(const char *path, int ridx, int local_v) {
    FILE *f = fopen(path, "wb");
    if (!f) return;
    fprintf(f, "P6\n%d %d\n255\n", VIEW_W, VIEW_H);
    uint8_t *img = (uint8_t *)malloc(VIEW_W * VIEW_H * 3);
    for (int ty = 0; ty < VIEW_HT; ty++) {
        for (int tx = 0; tx < VIEW_WT; tx++) {
            int tidx = ty * VIEW_WT + tx;
            int cid = g_raw_tiles[g_grp_raw[local_v][tidx]].mapped_id;
            int pal = g_grp_pal[local_v][tidx];
            const uint8_t *chr = g_final_chr[cid];
            for (int row = 0; row < 8; row++) {
                uint8_t b0 = chr[row], b1 = chr[row + 8];
                for (int col = 0; col < 8; col++) {
                    int sh = 7 - col;
                    int c = ((b0 >> sh) & 1) | (((b1 >> sh) & 1) << 1);
                    RGB rgb = NES_PAL[g_pal[ridx][pal*4 + c] & 0x3F];
                    int o = ((ty*8 + row)*VIEW_W + (tx*8 + col)) * 3;
                    img[o] = rgb.r; img[o+1] = rgb.g; img[o+2] = rgb.b;
                }
            }
        }
    }
    fwrite(img, 1, VIEW_W * VIEW_H * 3, f);
    free(img); fclose(f);
}

/* =========================================================================
 * FAST 6502 LZSS + RLE COMPRESSOR
 * ========================================================================= */
/* =========================================================================
 * BRIDGE PALETTE: choose BG2's free colours from what the room really shows.
 * A tile can only use one 3-colour palette, so where grass meets rock the other
 * material used to fall to black. BG2 is picked to cover those tiles (and the
 * room's accents) as well as possible, judged on a few sample angles.
 * Error of a pixel = distance to the nearest dithered mix of two palette colours.
 * ========================================================================= */
#define BR_SAMPLES 8
static float br_err(const float *px, int n, const float cols[4][3]) {
    float sum = 0.0f;
    for (int k = 0; k < n; k++) {
        const float *x = px + k * 3;
        float best = 1e30f;
        for (int i = 0; i < 4; i++)
            for (int j = i; j < 4; j++) {
                float ab[3], L = 0.0f, t = 0.0f, d = 0.0f;
                for (int c = 0; c < 3; c++) { ab[c] = cols[j][c] - cols[i][c]; L += ab[c] * ab[c]; }
                if (L > 0.0f) {
                    for (int c = 0; c < 3; c++) t += (x[c] - cols[i][c]) * ab[c];
                    t /= L; if (t < 0.0f) t = 0.0f; if (t > 1.0f) t = 1.0f;
                }
                for (int c = 0; c < 3; c++) { float e = x[c] - (cols[i][c] + t * ab[c]); d += e * e; }
                d += 0.15f * L * t * (1.0f - t);          /* dithering is a little noisy */
                if (d < best) best = d;
            }
        sum += best;
    }
    return sum;
}

static void br_cols(const uint8_t *pal4, float cols[4][3]) {
    static const float W[3] = { 1.41421f, 2.0f, 1.73205f };   /* eye weights, as cdist() */
    for (int i = 0; i < 4; i++) {
        RGB c = NES_PAL[pal4[i] & 0x3F];
        cols[i][0] = c.r * W[0]; cols[i][1] = c.g * W[1]; cols[i][2] = c.b * W[2];
    }
}

static void optimize_bridge_palette(int ridx) {
    static const float W[3] = { 1.41421f, 2.0f, 1.73205f };
    int cap = BR_SAMPLES * VIEW_TILES;
    float *tp = (float *)malloc((size_t)cap * 64 * 3 * sizeof(float));
    uint8_t *use = (uint8_t *)calloc(cap, 1);
    int nt = 0;

    #pragma omp parallel
    {
        RenderCtx *ctx = (RenderCtx *)malloc(sizeof(RenderCtx));
        #pragma omp for schedule(dynamic, 1)
        for (int s = 0; s < BR_SAMPLES; s++) {
            render_view_ssaa(ctx, ridx, 1 + s * (NUM_YAW / BR_SAMPLES));
            for (int t = 0; t < VIEW_TILES; t++) {
                int tx = t % VIEW_WT, ty = t / VIEW_WT, lit = 0, titan = 0;
                for (int k = 0; k < 64; k++) {
                    int pi = (ty * 8 + k / 8) * VIEW_W + tx * 8 + k % 8;
                    lit += ctx->fb_z[pi] > -1e8f;
                    titan += ctx->fb_titan[pi];
                }
                int slot = s * VIEW_TILES + t;
                use[slot] = lit && !titan;                    /* not empty sky, not a boss door (BG3) */
                if (!use[slot]) continue;
                for (int k = 0; k < 64; k++) {
                    int pi = (ty * 8 + k / 8) * VIEW_W + tx * 8 + k % 8;
                    for (int c = 0; c < 3; c++) tp[((size_t)slot * 64 + k) * 3 + c] = ctx->fb_rgb[pi * 3 + c] * W[c];
                }
            }
        }
        free(ctx);
    }

    for (int i = 0; i < cap; i++)                     /* pack the used tiles, in a fixed order */
        if (use[i]) {
            if (i != nt) memmove(tp + (size_t)nt * 192, tp + (size_t)i * 192, 192 * sizeof(float));
            nt++;
        }
    free(use);
    float *e01 = (float *)malloc(nt * sizeof(float));
    float cols0[4][3], cols1[4][3];
    br_cols(&g_pal[ridx][0], cols0);
    br_cols(&g_pal[ridx][4], cols1);
    #pragma omp parallel for schedule(static)
    for (int t = 0; t < nt; t++) {
        float a = br_err(tp + (size_t)t * 192, 64, cols0), b = br_err(tp + (size_t)t * 192, 64, cols1);
        e01[t] = a < b ? a : b;
    }

    uint8_t *p2 = &g_pal[ridx][8];
    uint8_t before[4]; memcpy(before, p2, 4);
    double best_total = -1.0;
    for (int sweep = 0; sweep < 3; sweep++) {
        int changed = 0;
        for (int slot = 1; slot < 4; slot++) {
            if (!(BG2_FREE[ridx] & (1 << slot))) continue;
            double tot[64];
            #pragma omp parallel for schedule(dynamic, 1)
            for (int cand = 0; cand < 64; cand++) {
                tot[cand] = -1.0;
                if ((cand & 0x0F) >= 0x0D) continue;          /* the blacks and the "blacker than black" $0D */
                uint8_t q[4]; memcpy(q, p2, 4); q[slot] = (uint8_t)cand;
                float cols2[4][3]; br_cols(q, cols2);
                double sum = 0.0;
                for (int t = 0; t < nt; t++) {
                    float e2 = br_err(tp + (size_t)t * 192, 64, cols2);
                    sum += (e2 < BG2_BIAS * e01[t]) ? e2 : e01[t];
                }
                tot[cand] = sum;
            }
            int bc = p2[slot];
            for (int cand = 0; cand < 64; cand++)
                if (tot[cand] >= 0.0 && tot[cand] < tot[bc] - 1e-6) bc = cand;
            if (bc != p2[slot]) { p2[slot] = (uint8_t)bc; changed = 1; }
            best_total = tot[bc];
        }
        if (!changed) break;
    }
    printf("  Room %d BG2 %02X %02X %02X -> %02X %02X %02X (%d sample tiles, error %.0f)\n", ridx,
           before[1], before[2], before[3], p2[1], p2[2], p2[3], nt, best_total / 1e6);
    free(e01); free(tp);
}

static int lz_compress(const uint8_t *src, int len, uint8_t *dst) {
    int i = 0, o = 0;
    uint8_t lit[128];
    int lcnt = 0;

    #define FLUSH_LIT() do { \
        if (lcnt > 0) { \
            dst[o++] = (uint8_t)lcnt; \
            memcpy(dst + o, lit, (size_t)lcnt); \
            o += lcnt; lcnt = 0; \
        } \
    } while (0)

    while (i < len) {
        int rle = 1;
        while (i + rle < len && rle < 65 && src[i + rle] == src[i]) rle++;

        int best_ml = 0, best_d = 0;
        int max_d = (i < 256) ? i : 256;
        for (int d = 1; d <= max_d; d++) {
            if (src[i - d] != src[i]) continue;
            int ml = 1;
            while (i + ml < len && ml < 66 && src[i - d + ml] == src[i + ml]) ml++;
            if (ml > best_ml) { best_ml = ml; best_d = d; if (ml == 66) break; }
        }

        if (rle >= 3 && rle >= best_ml) {
            FLUSH_LIT();
            dst[o++] = (uint8_t)(0x80 | (rle - 2));
            dst[o++] = src[i];
            i += rle;
        } else if (best_ml >= 3) {
            FLUSH_LIT();
            dst[o++] = (uint8_t)(0xC0 | (best_ml - 3));
            dst[o++] = (uint8_t)(best_d - 1);
            i += best_ml;
        } else if (rle == 2 && lcnt == 0) {
            dst[o++] = 0x80;
            dst[o++] = src[i];
            i += 2;
        } else {
            lit[lcnt++] = src[i++];
            if (lcnt == 127) FLUSH_LIT();
        }
    }
    FLUSH_LIT();
    dst[o++] = 0x00;
    return o;
}

static int lz_verify(const uint8_t *comp, const uint8_t *orig, int len) {
    uint8_t tmp[VIEW_RAW_SZ + 256];
    int ip = 0, op = 0;
    while (1) {
        uint8_t c = comp[ip++];
        if (c == 0) break;
        if (c < 0x80) {
            for (int k = 0; k < c; k++) tmp[op++] = comp[ip++];
        } else if (c < 0xC0) {
            int cnt = (c & 0x3F) + 2;
            uint8_t v = comp[ip++];
            for (int k = 0; k < cnt; k++) tmp[op++] = v;
        } else {
            int cnt = (c & 0x3F) + 3;
            int dist = (int)comp[ip++] + 1;
            for (int k = 0; k < cnt; k++) { tmp[op] = tmp[op - dist]; op++; }
        }
    }
    return (op == len && memcmp(tmp, orig, (size_t)len) == 0);
}

int main(void) {
    printf("=== TITANS: THRONE OF DUST — 9-biome overworld renderer, 16 angles, 2 CHR quarters ===\n");

    const char *chr_paths[2] = { "gen/bg_chr_q0.bin", "gen/bg_chr_q1.bin" };
    const int grp_max_tiles[2] = { MAX_BG_TILES, MAX_BG_TILES };
    const int grp_tile_base[2] = { 0, 0 };
    RenderCtx **vctx = (RenderCtx **)malloc(NUM_YAW * sizeof(RenderCtx *));
    for (int y = 0; y < NUM_YAW; y++) vctx[y] = (RenderCtx *)malloc(sizeof(RenderCtx));

    EncodedView *enc_batch = (EncodedView *)malloc(NUM_YAW * sizeof(EncodedView));
    for (int r = 0; r < NUM_ROOMS; r++) memcpy(g_pal[r], ROOMS[r].pal, 16);

    for (int grp = 0; grp < 2; grp++) {
        memset(g_ht, -1, sizeof(g_ht));
        g_nraw = 0;
        int grp_rooms[9], ngr = 0;
        for (int r = 0; r < NUM_ROOMS; r++)
            if (ROOMS[r].chr_group == grp) grp_rooms[ngr++] = r;

        int lv = 0;
        for (int ri = 0; ri < ngr; ri++) {
            int ridx = grp_rooms[ri];
            build_room_3d(ridx);
            build_shadow_map();
            optimize_bridge_palette(ridx);

            /* Render every angle, vote each surface's palette across all of them,
             * then encode every angle with those palettes preferred. */
            #pragma omp parallel for schedule(dynamic, 1)
            for (int y = 0; y < NUM_YAW; y++) render_view_ssaa(vctx[y], ridx, y);
            memset(g_votes, 0, sizeof(g_votes));
            #pragma omp parallel for schedule(dynamic, 1)
            for (int y = 0; y < NUM_YAW; y++) encode_view_pixels(vctx[y], ridx, NULL, 1);
            int nsurf = 0;
            for (int i = 0; i < NSID; i++) {
                float b = 0.0f; int bp = -1;
                for (int p = 0; p < 4; p++) if (g_votes[i][p] > b) { b = g_votes[i][p]; bp = p; }
                g_pref[i] = (int8_t)bp;
                nsurf += bp >= 0;
            }
            #pragma omp parallel for schedule(dynamic, 1)
            for (int y = 0; y < NUM_YAW; y++) encode_view_pixels(vctx[y], ridx, &enc_batch[y], 0);
            printf("  Room %d: palettes voted for %d surfaces over %d angles\n", ridx, nsurf, NUM_YAW);

            /* Serial deterministic tile interning */
            for (int y = 0; y < NUM_YAW; y++) {
                for (int i = 0; i < VIEW_TILES; i++) {
                    g_grp_raw[lv][i] = intern_tile(enc_batch[y].px[i], enc_batch[y].chr[i]);
                    g_grp_pal[lv][i] = enc_batch[y].pal[i];
                    g_grp_dep[lv][i] = enc_batch[y].dep[i];
                }
                lv++;
            }
            printf("  Rendered Room %d (%s): %d tris, %d angles -> Q%d\n",
                   ridx, ROOMS[ridx].name, g_ntris, NUM_YAW, grp);
            fflush(stdout);
        }

        quantize_group(chr_paths[grp], grp, grp_max_tiles[grp]);

        int base_id = grp_tile_base[grp];
        lv = 0;
        for (int ri = 0; ri < ngr; ri++) {
            int ridx = grp_rooms[ri];
            char ppath[128];
            snprintf(ppath, sizeof(ppath), "gen/previews/room%d.ppm", ridx);
            save_preview_ppm(ppath, ridx, lv + 2);
            for (int y = 0; y < NUM_YAW; y++) {
                int vid = ridx * NUM_YAW + y;
                uint8_t *dst = g_all_views[vid];
                for (int i = 0; i < VIEW_TILES; i++) {
                    int cid = base_id + g_raw_tiles[g_grp_raw[lv][i]].mapped_id;
                    uint8_t pal = g_grp_pal[lv][i];
                    dst[i] = (uint8_t)(cid & 0xFF);
                    dst[VIEW_TILES + i] = (uint8_t)((pal << 6) | ((cid >> 8) & 0x3F));
                }
                int dep_off = VIEW_TILES * 2;
                for (int ty = 0; ty < VIEW_HT; ty++) {
                    for (int tx = 0; tx < VIEW_WT; tx += 2) {
                        uint8_t d0 = g_grp_dep[lv][ty * VIEW_WT + tx] & 0x0F;
                        uint8_t d1 = g_grp_dep[lv][ty * VIEW_WT + tx + 1] & 0x0F;
                        dst[dep_off + ty * (VIEW_WT / 2) + (tx / 2)] = (uint8_t)(d0 | (d1 << 4));
                    }
                }
                lv++;
            }
        }
    }
    free(enc_batch);

    /* Compress all 288 views with LZSS+RLE into 8 KiB PRG banks */
    uint8_t *prg = (uint8_t *)calloc(MAX_VIEW_BANKS, 8192);
    uint8_t  v_bank[NUM_VIEWS];
    uint16_t v_addr[NUM_VIEWS];

    typedef struct { uint8_t buf[VIEW_RAW_SZ + 1024]; int sz; } CompView;
    CompView *cviews = (CompView *)malloc(NUM_VIEWS * sizeof(CompView));

    #pragma omp parallel for schedule(dynamic, 4)
    for (int v = 0; v < NUM_VIEWS; v++) {
        cviews[v].sz = lz_compress(g_all_views[v], VIEW_RAW_SZ, cviews[v].buf);
    }

    /* Best-Fit Decreasing (BFD) bin packing into 8 KiB PRG banks (saves ~10-14 banks!) */
    int bank_used[MAX_VIEW_BANKS] = {0};
    int used_banks = 0;
    int order[NUM_VIEWS];
    for (int v = 0; v < NUM_VIEWS; v++) order[v] = v;
    /* Sort views descending by compressed size */
    for (int i = 1; i < NUM_VIEWS; i++) {
        int key = order[i], j = i - 1;
        while (j >= 0 && cviews[order[j]].sz < cviews[key].sz) {
            order[j + 1] = order[j];
            j--;
        }
        order[j + 1] = key;
    }

    long total_raw = 0, total_comp = 0;
    for (int oi = 0; oi < NUM_VIEWS; oi++) {
        int v = order[oi];
        int csz = cviews[v].sz;
        if (!lz_verify(cviews[v].buf, g_all_views[v], VIEW_RAW_SZ)) {
            fprintf(stderr, "FATAL: LZSS verification failed on view %d!\n", v);
            return 1;
        }
        int best_b = -1, best_rem = 999999;
        for (int b = 0; b < used_banks; b++) {
            int rem = 8192 - (bank_used[b] + csz);
            if (rem >= 0 && rem < best_rem) { best_rem = rem; best_b = b; }
        }
        if (best_b < 0) {
            if (used_banks >= MAX_VIEW_BANKS) {
                fprintf(stderr, "FATAL: Exceeded %d view PRG banks at view %d!\n", MAX_VIEW_BANKS, v);
                return 1;
            }
            best_b = used_banks++;
        }
        int off = bank_used[best_b];
        v_bank[v] = (uint8_t)(VIEW_BANK_START + best_b);
        v_addr[v] = (uint16_t)(0xA000 + off);
        memcpy(prg + best_b * 8192 + off, cviews[v].buf, (size_t)csz);
        bank_used[best_b] += csz;
        total_raw += VIEW_RAW_SZ;
        total_comp += csz;
    }
    free(cviews);

    printf("LZSS+RLE Compression (BFD): %ld B -> %ld B (%.2fx ratio!) -> %d / %d 8KB PRG banks (%d KiB)\n",
           total_raw, total_comp, (double)total_raw / (double)total_comp,
           used_banks, MAX_VIEW_BANKS, used_banks * 8);

    {
        FILE *f = fopen("gen/views_lz.bin", "wb");
        fwrite(prg, 1, (size_t)MAX_VIEW_BANKS * 8192, f);
        fclose(f);
    }
    free(prg);

    /* Write 16 KiB Physics Bank (gen/rooms_phys.bin) */
    {
        uint8_t phys[16384];
        memset(phys, 0, sizeof(phys));
        for (int r = 0; r < NUM_ROOMS; r++) {
            int bank_i = (r < 5) ? 0 : 1;
            int local_r = (r < 5) ? r : (r - 5);
            int base = bank_i * 8192 + local_r * 1536;
            memcpy(phys + base, g_room_hmap[r], 1024);
            for (int gy = 0; gy < 32; gy++) {
                for (int gx = 0; gx < 32; gx += 2) {
                    uint8_t c0 = g_room_col[r][gy][gx] & 0x0F;
                    uint8_t c1 = g_room_col[r][gy][gx+1] & 0x0F;
                    phys[base + 1024 + gy * 16 + (gx / 2)] = (uint8_t)(c0 | (c1 << 4));
                }
            }
        }
        FILE *f = fopen("gen/rooms_phys.bin", "wb");
        fwrite(phys, 1, sizeof(phys), f);
        fclose(f);
    }

    /* Write 288-entry view directory + synced tuned palettes (gen/views_dir.inc) */
    {
        FILE *f = fopen("gen/views_dir.inc", "w");
        fprintf(f, "; AUTO-GENERATED BY tools/render_9rooms.c — 288 HD Compressed 3D Views\n");
        fprintf(f, "room_chr_chunk:\n    .byte ");
        for (int r = 0; r < NUM_ROOMS; r++) fprintf(f, "%d%s", ROOMS[r].chr_group, r < 8 ? "," : "\n");
        fprintf(f, "room_phys_bank:\n    .byte BANK_PHYS0,BANK_PHYS0,BANK_PHYS0,BANK_PHYS0,BANK_PHYS0,BANK_PHYS1,BANK_PHYS1,BANK_PHYS1,BANK_PHYS1\n");
        fprintf(f, "room_phys_lo:\n    .byte <($A000+0),<($A000+1536),<($A000+3072),<($A000+4608),<($A000+6144),<($A000+0),<($A000+1536),<($A000+3072),<($A000+4608)\n");
        fprintf(f, "room_phys_hi:\n    .byte >($A000+0),>($A000+1536),>($A000+3072),>($A000+4608),>($A000+6144),>($A000+0),>($A000+1536),>($A000+3072),>($A000+4608)\n");
        fprintf(f, "room_vault_wx:\n    .byte ");
        for (int r = 0; r < NUM_ROOMS; r++) fprintf(f, "%d%s", g_room_vault_xy[r][0], r < 8 ? "," : "\n");
        fprintf(f, "room_vault_wy:\n    .byte ");
        for (int r = 0; r < NUM_ROOMS; r++) fprintf(f, "%d%s", g_room_vault_xy[r][1], r < 8 ? "," : "\n");

        /* Emit exact synced 3D biome palettes (single source of truth!) */
        for (int r = 0; r < NUM_ROOMS; r++) {
            fprintf(f, "room%d_pal:\n    .byte ", r);
            for (int i = 0; i < 16; i++)
                fprintf(f, "$%02X%s", g_pal[r][i], i < 15 ? "," : "\n");
        }

        fprintf(f, "view_lz_bank:\n");
        for (int v = 0; v < NUM_VIEWS; v++) {
            if (v % 16 == 0) fprintf(f, "    .byte ");
            fprintf(f, "%d%s", v_bank[v], (v % 16 == 15 || v == NUM_VIEWS - 1) ? "\n" : ",");
        }
        fprintf(f, "view_lz_lo:\n");
        for (int v = 0; v < NUM_VIEWS; v++) {
            if (v % 16 == 0) fprintf(f, "    .byte ");
            fprintf(f, "$%02X%s", v_addr[v] & 0xFF, (v % 16 == 15 || v == NUM_VIEWS - 1) ? "\n" : ",");
        }
        fprintf(f, "view_lz_hi:\n");
        for (int v = 0; v < NUM_VIEWS; v++) {
            if (v % 16 == 0) fprintf(f, "    .byte ");
            fprintf(f, "$%02X%s", (v_addr[v] >> 8) & 0xFF, (v % 16 == 15 || v == NUM_VIEWS - 1) ? "\n" : ",");
        }
        fclose(f);
    }

    printf("SUCCESS! Generated HD 3x256 KiB BG CHR + 288 compressed views + physics!\n");
    return 0;
}
