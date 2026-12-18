/* The browser build of the game: agnes (MIT, see LICENSE.agnes) with MMC5 and
 * sound added by CHGame, compiled to WebAssembly by `make site`.
 * docs/play/play.js drives it: copy the ROM to emu_rom(), call emu_start(),
 * then emu_frame() once per frame and read emu_pixels() and emu_audio(). */
#include <emscripten.h>
#include <stdlib.h>
#include "agnes.c"

/* NesApu.cpp, through apu.cpp */
void apu_begin(unsigned rate);
void apu_write(uint16_t addr, uint8_t val);
uint8_t apu_status(void);
void apu_clock(int cycles);
int apu_take(int16_t *out, int max);

static agnes_t *nes;
static uint8_t *rom;
static int16_t pcm[4096];

static void on_write(void *u, uint16_t a, uint8_t v) { (void)u; apu_write(a, v); }
static uint8_t on_read(void *u, uint16_t a) { (void)u; (void)a; return apu_status(); }
static void on_clock(void *u, int c) { (void)u; apu_clock(c); }

/* A buffer for the ROM image, n bytes. */
EMSCRIPTEN_KEEPALIVE uint8_t *emu_rom(int n) {
    free(rom);
    rom = malloc(n);
    return rom;
}

/* Powers on with the ROM in emu_rom()'s buffer. Returns 1 when it loaded. */
EMSCRIPTEN_KEEPALIVE int emu_start(int len, int rate) {
    if (nes) agnes_destroy(nes);
    apu_begin(rate);
    agnes_set_apu_hooks(on_write, on_read, on_clock, NULL);
    nes = agnes_make();
    return nes && rom && agnes_load_ines_data(nes, rom, len);
}

/* Runs one frame with controller 1 held as given (bit 0 A, 1 B, 2 Select,
 * 3 Start, 4 Up, 5 Down, 6 Left, 7 Right). Returns 0 if the CPU stopped. */
EMSCRIPTEN_KEEPALIVE int emu_frame(int b) {
    agnes_input_t in = {
        .a = b & 1, .b = b >> 1 & 1, .select = b >> 2 & 1, .start = b >> 3 & 1,
        .up = b >> 4 & 1, .down = b >> 5 & 1, .left = b >> 6 & 1, .right = b >> 7 & 1,
    };
    agnes_set_input(nes, &in, NULL);
    return agnes_next_frame(nes);
}

/* 256 x 240 palette indices (0-63, plus emphasis bits above). */
EMSCRIPTEN_KEEPALIVE const uint8_t *emu_pixels(void) { return nes->ppu.screen_buffer; }

/* Sound made since the last call, as 16-bit mono at the rate given to emu_start().
 * Returns the number of samples at emu_pcm(). */
EMSCRIPTEN_KEEPALIVE int emu_audio(void) { return apu_take(pcm, 4096); }
EMSCRIPTEN_KEEPALIVE const int16_t *emu_pcm(void) { return pcm; }

/* Battery RAM: MMC5's 64 KiB of PRG-RAM. The page keeps it in localStorage
 * so a saved quest survives closing the tab. */
EMSCRIPTEN_KEEPALIVE uint8_t *emu_sram(void) { return nes ? nes->mapper.m5.prg_ram : NULL; }
EMSCRIPTEN_KEEPALIVE int emu_sram_size(void) { return nes ? (int)sizeof nes->mapper.m5.prg_ram : 0; }
