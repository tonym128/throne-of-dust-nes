# Design notes

## Cartridge

MMC5 (mapper 5), NES 2.0 header: 1 MiB PRG, 1 MiB CHR, 64 KiB battery PRG-RAM.

| PRG (8 KiB banks) | Contents |
|---|---|
| 0 | Screens (story, title, VS, result, news, map, endings) |
| 1, 2 | Duel code ($8000) and champion styles + duel tables ($A000) |
| 3 | Music and sound |
| 4, 5, 6 | Overworld code, overworld tables, 3D sprite renderer |
| 7–8 | Room heightmaps and collision |
| 9–11 | Duel projection tables (copied to WRAM at duel start) |
| 12–13 | Story / portrait panels |
| 14–27 | Duel arena screens (9 arenas × 6 views) |
| 28–83 | Overworld views, LZSS (9 rooms × 16 yaws) |
| 84–125 | Free |
| 126–127 | Fixed: NMI, IRQ, helpers, foes |

CHR is four 256 KiB quarters, picked per tile through ExGrafix:

| Quarter | Contents |
|---|---|
| 0, 1 | Overworld tiles (5 rooms / 4 rooms, 16384 tiles each) |
| 2 | Duel arenas: 7 × 4 KiB banks per arena |
| 3 | Fonts, panels, HUD, Varro, foes, champions (3 sprite sizes × 8 poses), FX |

PRG-RAM bank 0 holds the decompressed view, the heightmap and the duel projections; bank 1
holds the save (magic `TOD1`, checksum, then the save block from `src/constants.inc`).

## One engine, two modes

The two games had different NMIs. Here one NMI runs either the Colossus 3D path (two
IRQ splits, tile streaming) or the Titans 2D path (OAM, sprite banks, VRAM queue, split
scroll), picked by `ow3d_active`. While a screen loads with rendering off
(`ppu_loading`), the NMI only plays music, so loads never hang the frame wait.

The duel needs `$A000` for its style code and tables, so the projection tables for the
arena are copied into WRAM when a duel starts.

## Palettes through the rotation

Every overworld room is rendered from 16 angles, and each 8×8 tile picks one of four
palettes. Picked per angle, the same wall could change colour as the camera turns. So
`render_9rooms.c` gives every surface a world-anchored id (material × facing × 8-unit
cell), counts which palette each surface wins across *all* angles, and then makes tiles
that are mostly one surface pay a penalty to leave that palette. The camera turns and
the surfaces keep their colours.

Arenas are rendered from 6 positions (2 rows × 3 columns of cover), and their tiles are
shared through k-means quantisation down to 1785 tiles per arena.

## Duels

Each champion has a row in `CHAMP_AI` (`tools/build_game.py`): HP, hide/expose times,
burst, gap, damage, shot travel, charge chance, move chance, accuracy, special
frequency. The style (`STY_*`) adds behaviour in `src/fight_styles.s`:

| Style | Champion | Special |
|---|---|---|
| Suppressor | Grexx | plate halves body hits; 16-round barrage |
| Archer | Sila Thrae | arrow rain on Varro's spot (moving dodges it) |
| Trickster | Zahira | blinks between covers; pebble storms |
| Flanker | Voss | shoots on the run |
| Sovereign | Khal-Zur | phases at 2/3 and 1/3: lock → rain → firebombs, then run-and-gun |
| Sniper | Nyxara | laser lock: pierces cover, hitting her breaks it |
| Berserker | Korr Vex | charges more and faster when enraged; axe volleys |
| Bulwark | Moghul Rust | shield stops body shots (6 hits; the axe breaks it, the laser ignores it) |
| Grenadier | Brutus Karg | firebombs set the cover alight |
| Gunner | Legionnaire | the skirmish soldier |

Champions get +25 HP, more accuracy and damage for each throne-clock rank, more again in
New Game+. Khal-Zur loses 30 HP for every champion spared.
