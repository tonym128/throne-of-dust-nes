# Titans: Throne of Dust

An NES game. The story and cover duels of **Titans of War** take place in the spinning
3D world of **Colossus Zero 3D**. Walk the Nine Lands in any order, find each
champion's duel ground, and spare or kill them when they kneel.

**Play it in your browser:** https://tonym128.github.io/throne-of-dust-nes/
**ROM:** see [Releases](https://github.com/tonym128/throne-of-dust-nes/releases).
It needs an emulator with full MMC5 support (ExGrafix, 64 KB of battery PRG-RAM), such as
[Mesen](https://www.mesen.ca/).

## The game

- **Nine lands, 16 camera angles each.** A 3×3 world of pre-rendered 3D rooms. Hold
  Select and press ◀ ▶ to orbit. The camera whips round between lands and screens.
- **Nine champions, nine styles.** Every duel is a cover shootout, and each champion has
  a style and a special that forces you to move: arrow rain, blinks, run-and-gun, laser
  lock, berserker charges, shields, firebombs, gatling barrages. Khal-Zur fights in three
  phases. Every champion turns savage at half health.
- **Cover wears down.** Six cover spots per arena. Cover breaks under fire and then lets
  half the damage through. Cover you're not using slowly knits back together.
- **Take their weapons.** Eight weapons with their own traits. Kill a champion and his
  weapon or gift is yours. Select switches weapons mid-duel.
- **Spare or kill.** Sparing heals Varro fully and weakens Khal-Zur. Killing gives you his
  arms and heals 40% of max HP (skirmish wins heal 10 HP). Three endings, decided by how many you spared.
- **Getting health back.**
  - *Overworld:* every land has a healing spring that restores HP and refills draughts. Only two
    treasure chests exist, a health box and a shield, hidden in two random lands each quest. About one
    foe in five drops a health box, shield, draught or max HP up.
  - *Shields:* each charge stops one hit, in the overworld or in a duel (up to 5). Charges you pick
    up in the Nine Lands come with you into the next duel, and what's left comes back out.
  - *Duels:* supply boxes appear at cover spots (health, draught, max HP up, shield): three in a
    champion duel; a skirmish has a 50/50 chance of one. Shoot one or
    dash to its spot to claim it. Start drinks a draught (+30 HP) but leaves you exposed for a second.
  - *Winning:* killing a champion heals 40% of max HP, sparing one heals fully, a skirmish win heals 10.
- **The throne clock.** After each of your duels two rival champions may fight off
  screen. The winner ranks up (more HP, accuracy and damage) and takes the loser's arms.
  The news screen types out what happened.
- **New Game+.** Keep your weapons and perks. Champions are tougher, and you have one life.
- **Skirmishes.** Let a Legion handler catch you in the overworld and you fight a
  shootout in that land's own arena.
- **Battery save.** Saved after every duel. Start → map, then Select saves anywhere.

### Controls

| Overworld | | Duel | |
|---|---|---|---|
| D-pad | walk | hold B | lean out and aim |
| A / B | jump (or open chest) / fire | A | fire (hold for the bow) |
| Select | compass to the nearest champion | D-pad in cover | dash to another spot |
| Select + ◀ ▶ | orbit the camera | A in cover | blind fire |
| Select + ▲ / ▼ | free camera / snap behind | Select | next weapon |
| Start | map (Select there saves) | Start | drink a draught (+30 HP) |

## Building

Needs `cc65` (ca65, ld65), `gcc` with OpenMP, Python 3 with NumPy and Pillow. For the
website's emulator, Emscripten.

```sh
make          # renders the 3D lands and arenas, packs assets, builds throne_of_dust.nes
make test     # headless end-to-end run in the Mesen libretro core (see tests/verify.py)
make run      # opens the ROM in mesen
make site     # builds the browser emulator into docs/play and copies the ROM there
```

A clean build takes a few minutes; most of it is the renderers.

`make test` needs the Mesen libretro core at `/usr/lib/libretro/mesen_libretro.so`.
A bot plays it: it boots, starts a quest, walks, orbits all 16 angles, saves, enters a
duel ground, and then fights every champion for real (aiming, dodging specials, three
tries each). It spares some and kills others, checks the rewards, the throne clock news,
the three endings, New Game+, and that the battery save survives a reset.

## Layout

| Path | What |
|---|---|
| `src/core.s` | Reset, the dual-mode NMI (3D overworld / 2D screens), IRQs, helpers, saving |
| `src/overworld3d.s`, `cinecam.s`, `enemies.s`, `sprites3d.s` | The Nine Lands (from Colossus Zero 3D) |
| `src/fight.s`, `fight_styles.s` | Duels (from Titans of War), cover, weapons, champion styles |
| `src/screens.s` | Story, title, VS, result, news, map, endings, game over |
| `tools/render_9rooms.c` | Renders the lands from 16 angles, with palette-coherent tiles |
| `tools/render_arenas.c` | Renders the nine duel arenas (6 views each) |
| `tools/build_game.py` | Packs CHR, tables, story text, music; holds the game's data |
| `emu/`, `docs/` | Browser emulator and the GitHub Pages site |

See [DESIGN.md](DESIGN.md) for how it fits on the cartridge.

## Credits

Built from Colossus Zero 3D and Titans of War. The 3D overworld idea comes from Benj
Edwards' [BX3D](https://www.bxfoundry.com/bx3d/). The browser emulator is
[agnes](https://github.com/kgabis/agnes) (MIT) with MMC5 support from CHGame.

An independent homebrew game, not affiliated with or endorsed by Nintendo.
