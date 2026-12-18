// C entry points for NesApu (from CHGame, MIT), for emu.c.
#include "NesApu.h"

extern "C" {
void apu_begin(unsigned rate) { nes_apu::begin(rate); }
void apu_write(uint16_t addr, uint8_t val) { nes_apu::write(addr, val); }
uint8_t apu_status(void) { return nes_apu::readStatus(); }
void apu_clock(int cycles) { nes_apu::clock(cycles); }
int apu_take(int16_t *out, int max) { return (int)nes_apu::take(out, (size_t)max); }
}
