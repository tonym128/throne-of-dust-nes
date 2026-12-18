; =====================================================================
; TITANS: THRONE OF DUST — NES (MMC5) entry point
; 1 MiB PRG-ROM + 1 MiB CHR-ROM + 64 KiB battery PRG-RAM.
; Overworld engine: Colossus Zero 3D. Duel engine: Titans of War.
; =====================================================================
.macpack longbranch

.include "src/constants.inc"
.include "src/core.s"

.segment "CODE2"
.include "gen/fixed_data.inc"

.include "src/audio.s"
.include "src/overworld3d.s"
.include "src/cinecam.s"
.include "src/enemies.s"
.include "src/sprites3d.s"
.include "src/fight.s"
.include "src/fight_styles.s"
.include "src/screens.s"

.segment "OWDATA"
.include "gen/ow3d_tables.inc"
.include "gen/views_dir.inc"

.segment "PHYS"
    .incbin "gen/rooms_phys.bin"
.segment "PROJ"
    .incbin "gen/proj.bin"
.segment "PANELS"
    .incbin "gen/panels.bin"
.segment "VIEWS"
    .incbin "gen/arena_views.bin"
.segment "VIEWS3D"
    .incbin "gen/views_lz.bin"
.segment "CHRROM"
    .incbin "gen/chr_rom.bin"
