# TITANS: THRONE OF DUST — make | make run | make test | make site
GAME ?= throne_of_dust
CA65 ?= ca65
LD65 ?= ld65
CC   ?= gcc
PY   ?= python3
EMU  ?= mesen
EMCC ?= $(shell command -v emcc || echo /usr/lib/emscripten/emcc)

SRC := $(wildcard src/*.s src/*.inc)
GEN_OW := gen/bg_chr_q0.bin gen/bg_chr_q1.bin gen/views_lz.bin gen/views_dir.inc gen/rooms_phys.bin
GEN_ARENA := gen/arenas.json
GEN_SPRITES := gen/sprites.pkl
GEN_ASSETS := gen/chr_rom.bin gen/arena_views.bin gen/proj.bin gen/panels.bin gen/chr_layout.inc \
              gen/fixed_data.inc gen/fight_data.inc gen/screen_data.inc gen/ow3d_tables.inc gen/sound_data.inc

all: $(GAME).nes

$(GAME).nes: gen/main.o mmc5.cfg
	$(LD65) -C mmc5.cfg -o $@ gen/main.o -m gen/$(GAME).map -Ln gen/$(GAME).lbl --dbgfile gen/$(GAME).dbg
	@ls -lh $@

gen/main.o: $(SRC) $(GEN_ASSETS) $(GEN_OW)
	$(CA65) -g -I . src/main.s -o $@

gen/render_9rooms: tools/render_9rooms.c
	@mkdir -p gen/previews
	$(CC) -O3 -fopenmp -w $< -o $@ -lm

gen/render_arenas: tools/render_arenas.c
	@mkdir -p gen
	$(CC) -O2 -fopenmp -w $< -o $@ -lm

$(GEN_OW) &: gen/render_9rooms
	./gen/render_9rooms

$(GEN_ARENA): gen/render_arenas
	./gen/render_arenas

$(GEN_SPRITES): tools/fighters.py tools/build_sprites.py
	$(PY) tools/build_sprites.py $@

$(GEN_ASSETS) &: $(GEN_OW) $(GEN_ARENA) $(GEN_SPRITES) tools/build_game.py tools/build.py tools/build_assets.py \
                 tools/panels.py tools/music_gen.py tools/world_data.py
	$(PY) tools/build_game.py

run: $(GAME).nes
	$(EMU) $<

test: $(GAME).nes
	$(PY) tests/verify.py $(GAME).nes

# The website's built-in emulator (emu/README.md) and the ROM it plays
EMU_SRC := emu/emu.c emu/apu.cpp emu/NesApu.cpp $(wildcard emu/*.h) emu/agnes.c
EMU_EXPORTS := _emu_rom,_emu_start,_emu_frame,_emu_pixels,_emu_audio,_emu_pcm,_emu_sram,_emu_sram_size

site: docs/play/emu.js $(GAME).nes
	cp $(GAME).nes docs/play/$(GAME).nes

docs/play/emu.js: $(EMU_SRC)
	$(EMCC) -O3 -Wall -Iemu emu/emu.c emu/apu.cpp emu/NesApu.cpp -o $@ \
	    -sMODULARIZE -sEXPORT_NAME=NesEmu -sENVIRONMENT=web -sFILESYSTEM=0 \
	    -sEXPORTED_FUNCTIONS=$(EMU_EXPORTS) -sEXPORTED_RUNTIME_METHODS=HEAPU8,HEAP16

clean:
	rm -rf gen $(GAME).nes

.PHONY: all test run site clean
