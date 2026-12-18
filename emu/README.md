# Browser emulator

`make site` compiles this folder to `docs/play/emu.js` and `docs/play/emu.wasm`, the
emulator built into the website, and copies the ROM to `docs/play/`.

- `agnes.c`, `agnes.h`: [agnes](https://github.com/kgabis/agnes) by Krzysztof Gabis, MIT
  licence (`LICENSE.agnes`), as changed by
  [CHGame](https://github.com/tonym128/chgame-esp32) (`third_party/agnes`): MMC5
  (mapper 5) with ExGrafix and the scanline IRQ, sound hooks, and the backdrop colour
  while rendering is off. Not emulated: the MMC5's vertical split and sound channels,
  which this game doesn't use.
- `NesApu.cpp`, `NesApu.h`: the NES sound chip, from CHGame (MIT).
- `emu.c`, `apu.cpp`: the functions `docs/play/play.js` calls.

Take `agnes.c` and `NesApu.cpp` from CHGame again when it fixes them there.
