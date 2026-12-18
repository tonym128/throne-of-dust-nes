// A small NES (2A03, NTSC) APU for the agnes core: two pulse channels, the
// triangle, noise, and the DMC's direct output level ($4011). DMC sample
// playback and the frame and DMC interrupts are not emulated. Output is mono
// 16-bit PCM at the rate given to begin().
#pragma once
#include <stdint.h>
#include <stddef.h>

namespace nes_apu {

void begin(uint32_t outRate);
void write(uint16_t addr, uint8_t val);
uint8_t readStatus();
void clock(int cpuCycles);

/// Samples produced since the last take(); returns how many were copied.
size_t take(int16_t *out, size_t max);

}  // namespace nes_apu
