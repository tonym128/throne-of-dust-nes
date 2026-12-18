#!/usr/bin/env python3
"""
TITANS: THRONE OF DUST — headless end-to-end checks (Mesen libretro core).

  python3 tests/verify.py throne_of_dust.nes [--shots DIR] [--quick]

1. Boot -> story -> title -> NEW QUEST -> the Ashen Hub
2. Overworld: walking, all 16 camera angles (no black frames), compass,
   pause map, saving
3. Duel ground: stepping on a land's vault opens the VS screen
4. A bot fights every champion and the Legion skirmish for real (aims at
   the champion, dodges specials): every duel must be winnable
5. Spare / kill: rewards, throne clock news, back to the overworld
6. Losing a duel costs a life; the last life ends in GAME OVER
7. The three endings, New Game+, battery save -> CONTINUE after a reset
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mesen_runner import MesenRunner  # noqa: E402

ST_STORY, ST_TITLE, ST_OVERWORLD, ST_VS, ST_FIGHT, ST_RESULT, ST_NEWS, ST_MAP, ST_ENDING, ST_GAMEOVER = range(10)
ES_HIDE, ES_ALERT, ES_EXPOSE, ES_MOVE, ES_CHARGE, ES_STRIKE, ES_HIT, ES_KO = range(8)
PS_COVER, PS_AIM, PS_FIRE, PS_BLIND, PS_MOVE, PS_KO, PS_WIN = range(7)
NAMES = ["GREXX", "SILA THRAE", "ZAHIRA", "VOSS", "KHAL-ZUR", "NYXARA", "KORR VEX", "MOGHUL RUST",
         "BRUTUS KARG", "LEGIONNAIRE"]

ROM = sys.argv[1] if len(sys.argv) > 1 and not sys.argv[1].startswith("-") else "throne_of_dust.nes"
LBL = os.path.join(os.path.dirname(ROM) or ".", "gen", "throne_of_dust.lbl")
SHOTS = sys.argv[sys.argv.index("--shots") + 1] if "--shots" in sys.argv else None
QUICK = "--quick" in sys.argv

failures = []


def check(cond, what):
    print(("  ok    " if cond else "  FAIL  ") + what)
    if not cond:
        failures.append(what)


class Game:
    def __init__(self):
        self.r = MesenRunner(ROM, LBL)

    def __getattr__(self, k):
        return getattr(self.r, k)

    def st(self):
        return self.r.ram("game_state")

    def shot(self, name):
        if SHOTS:
            os.makedirs(SHOTS, exist_ok=True)
            self.r.save_shot(os.path.join(SHOTS, name + ".png"))

    def wait_state(self, state, frames=900):
        for _ in range(frames):
            if self.st() == state:
                return True
            self.r.step(1)
        return False

    def frame_black(self):
        f = self.r.last_frame
        return f is not None and f[40:220].max() < 16

    def sram(self, off):
        """Battery RAM byte (64 KiB: the save lives in 8 KiB bank 1)."""
        import ctypes
        ptr = self.r.lib.retro_get_memory_data(0)
        return (ctypes.c_uint8 * 0x10000).from_address(ptr)[off]

    def new_quest(self):
        self.r.step(90)
        self.r.tap("START")                 # skip the story
        self.wait_state(ST_TITLE)
        self.r.step(60)
        # NEW QUEST is the entry after CONTINUE when a save exists
        if self.r.ram("menu_n") > 1:
            self.r.tap("DOWN")
            self.r.step(4)
        self.r.tap("START")
        ok = self.wait_state(ST_OVERWORLD)
        self.r.step(150)
        return ok

    def calm(self):
        self.r.set_ram("ow_calm", 255)
        self.r.set_ram("invuln_tmr", 255)

    def to_screen(self, state, champ=None, room=None):
        """From the overworld: through the pause map into a screen state."""
        self.r.tap("START")
        self.wait_state(ST_MAP)
        self.r.step(60)
        if champ is not None:
            self.r.set_ram("champ", champ)
        if room is not None:
            self.r.set_ram("ow_room", room)
        self.r.set_ram("game_state", state)
        self.r.set_ram("sub_state", 0)
        self.r.step(60)

    # ---- the duel bot ----
    def duel_bot(self, limit=60 * 240):
        r = self.r
        held = []
        # pick a weapon for the champion: the axe smashes Moghul's shield
        prefer = [1, 7, 6, 5, 4] if r.ram("champ") == 7 else [6, 5, 7, 4]
        owned = r.ram("v_weapons")
        want = next((w for w in prefer if owned & (1 << w)), 4)
        for _ in range(8):
            if r.ram("weapon") == want:
                break
            r.tap("SELECT")
        for f in range(limit):
            if self.st() != ST_FIGHT:
                return True
            es = r.ram("e_state")
            ps = r.ram("p_state")
            spec = r.ram("spec")
            buttons = []
            danger = (spec and r.ram("spec_spot") == r.ram("spot")) or \
                (r.ram("burn_t") and r.ram("burn_spot") == r.ram("spot")) or \
                (r.ram("cov_hp", r.ram("spot")) == 0)
            if danger and ps in (PS_COVER, PS_AIM, PS_FIRE):
                # dash to another cover spot (a fresh press each time)
                if ps == PS_COVER and not held:
                    col, row = r.ram("spot") % 3, r.ram("spot") // 3
                    buttons = [["RIGHT", "LEFT"][col == 2 or (col == 1 and (f // 64) % 2)]]
                    if (f // 128) % 3 == 0:
                        buttons = ["DOWN" if row == 0 else "UP"]
            elif es in (ES_ALERT, ES_EXPOSE, ES_HIT, ES_STRIKE, ES_CHARGE, ES_MOVE) and \
                    not (es == ES_EXPOSE and r.ram("e_shots") > 8):     # sit out a barrage
                buttons = ["B"]
                tx, ty = r.ram("e_x"), r.ram("e_y") - 18
                cx, cy = r.ram("cross_x"), r.ram("cross_y")
                if cx < tx - 3:
                    buttons.append("RIGHT")
                elif cx > tx + 3:
                    buttons.append("LEFT")
                if cy < ty - 3:
                    buttons.append("DOWN")
                elif cy > ty + 3:
                    buttons.append("UP")
                if abs(cx - tx) < 8 and abs(cy - ty) < 10 and ps in (PS_AIM, PS_FIRE):
                    if r.ram("weapon") == 3:     # bow: draw, then let go
                        if r.ram("bow_charge") < 40:
                            buttons.append("A")
                    elif "A" not in held or r.ram("weapon") == 6:
                        buttons.append("A")
            held = buttons
            r.hold(buttons)
            r.step(1)
        r.hold([])
        return False


def main():
    g = Game()
    r = g.r
    print("1. Boot, story, title")
    r.step(200)
    check(g.st() == ST_STORY, "boots into the story")
    g.shot("01_story")
    check(g.new_quest(), "NEW QUEST reaches the overworld")
    check(r.ram("ow_room") == 4, "Varro wakes in the Ashen Hub")
    check(r.ram("v_hp") == 100 and r.ram("lives") == 3, "100 HP, 3 lives")
    g.shot("02_hub")

    print("2. Overworld")
    g.calm()
    x0, y0 = r.ram("pilot_x"), r.ram("pilot_y")
    r.hold(["DOWN"])
    r.step(40)
    r.hold([])
    check((r.ram("pilot_x"), r.ram("pilot_y")) != (x0, y0), "D-pad walks Varro")
    yaws = set()
    black = 0
    for _ in range(16):
        g.calm()
        cur = r.ram("cam_yaw")
        r.hold(["SELECT", "RIGHT"])
        for _ in range(120):
            r.step(1)
            if r.ram("cam_yaw") != cur:
                break
        r.hold(["SELECT"])
        r.step(14)
        if g.frame_black():
            black += 1
        yaws.add(r.ram("cam_yaw"))
    r.hold([])
    r.step(10)
    check(len(yaws) == 16, f"camera orbits through all 16 angles ({len(yaws)})")
    check(black == 0, "no black frames while orbiting")
    r.tap("SELECT")
    r.step(3)
    check(r.ram("compass_tmr") > 0, "SELECT tap shows the compass")
    g.calm()
    r.tap("START")
    check(g.wait_state(ST_MAP), "START opens the map")
    r.step(40)
    g.shot("03_map")
    r.tap("SELECT")
    r.step(10)
    check(bytes(g.sram(0x2000 + i) for i in range(4)) == b"TOD1", "SELECT on the map saves")
    r.tap("START")
    check(g.wait_state(ST_OVERWORLD), "map returns to the overworld")
    r.step(120)

    print("3. Duel ground")
    g.to_screen(ST_OVERWORLD, room=1)
    r.set_ram("game_state", ST_MAP)
    r.set_ram("sub_state", 2)                # leave the map into land 1
    g.wait_state(ST_OVERWORLD)
    r.step(150)
    g.calm()
    r.set_ram("pilot_x", 120)
    r.set_ram("pilot_y", 82)                 # Sporewood's vault
    check(g.wait_state(ST_VS, 120), "stepping on a vault opens the VS screen")
    r.step(60)
    check(r.ram("champ") == 1, "the VS is against Sila Thrae")
    g.shot("04_vs")
    r.tap("B")
    check(g.wait_state(ST_OVERWORLD, 300), "B walks away from the duel")
    r.step(150)

    print("4. The bot fights every champion")
    order = [9, 0, 1, 2, 3, 5, 6, 7, 8, 4] if not QUICK else [0, 4]
    for c in order:
        if c == 4:
            for i in range(9):
                if i != 4 and r.ram("champ_st", i) == 0:
                    r.set_ram("champ_st", 2, i)
        tries = 0
        while True:
            tries += 1
            g.calm()
            r.set_ram("v_hp", r.ram("v_maxhp"))
            r.set_ram("lives", 3)
            if c == 9:
                g.to_screen(ST_FIGHT, champ=9, room=4)
            else:
                g.to_screen(ST_VS, champ=c, room=c)
                r.tap("A")
            g.wait_state(ST_FIGHT, 300)
            r.step(90)
            g.shot(f"05_duel_{c}")
            won = g.duel_bot()
            g.wait_state(ST_RESULT, 600)
            r.step(60)
            win = r.ram("result_win")
            if win == 1 or tries == 3:
                break
            # lost: a life, back at the hub, try again
            r.tap("A")
            g.wait_state(ST_OVERWORLD, 900)
            r.step(150)
        check(won and win == 1, f"bot beats {NAMES[c]} in {tries} tries (Varro HP left {r.ram('p_hp')})")
        g.shot(f"06_result_{c}")
        if c in (9, 4):
            r.tap("A")
            break_state = ST_OVERWORLD if c == 9 else ST_ENDING
            check(g.wait_state(break_state, 600), "after the skirmish: overworld" if c == 9 else "Khal-Zur falls: ending")
            r.step(120)
            if c == 4:
                g.shot("07_ending")
                r.step(900)
                r.tap("START")
                g.wait_state(ST_TITLE)
            continue
        if win != 1:
            r.tap("A")
            g.wait_state(ST_OVERWORLD, 900)
            r.step(120)
            continue
        kill = c % 2 == 0
        weapons = r.ram("v_weapons")
        if kill:
            r.tap("DOWN")
            r.step(4)
        r.tap("A")
        for _ in range(900):
            r.step(1)
            s = g.st()
            if s == ST_NEWS:
                r.step(240)
                g.shot(f"08_news_{c}")
                r.tap("A")
                r.step(4)
                r.tap("A")
            if s == ST_OVERWORLD:
                break
        r.step(150)
        st = r.ram("champ_st", c)
        check(st == (2 if kill else 1), f"{NAMES[c]} {'slain' if kill else 'spared'}")
        if kill and c in (0, 1, 2, 6):
            check(r.ram("v_weapons") != weapons, f"killing {NAMES[c]} gives Varro his weapon")

    print("5. Endings, New Game+, battery save")
    endings = []
    for spared, want in ((5, 0), (0, 1), (3, 2)):
        g2, r2 = g, r
        r.lib.retro_reset()
        g2.new_quest()
        for i in range(9):
            r2.set_ram("champ_st", 0 if i == 4 else (1 if i < spared + (i > 4) else 2), i)
        r2.set_ram("spared_n", spared)
        g2.to_screen(ST_RESULT, champ=4, room=4)
        r2.set_ram("result_win", 1)
        r2.set_ram("sub_state", 0)
        r2.step(60)
        r2.tap("A")
        g2.wait_state(ST_ENDING, 600)
        r2.step(60)
        endings.append(r2.ram("ending_id"))
        check(r2.ram("ending_id") == want, f"{spared} spared -> ending {want}")
        if want == 2:
            r2.step(900)
            r2.tap("START")
            g2.wait_state(ST_TITLE)
            r2.step(60)
            check(r2.ram("menu_n") == 3, "title offers CONTINUE / NEW QUEST / NEW GAME+")
            g2.shot("09_title_ng")
            r2.tap("DOWN")
            r2.step(4)
            r2.tap("DOWN")
            r2.step(4)
            r2.tap("START")
            g2.wait_state(ST_OVERWORLD)
            r2.step(60)
            check(r2.ram("ng_plus") == 1 and r2.ram("lives") == 1, "New Game+: tougher champions, one life")
            # save, reset, continue
            r2.set_ram("champ_st", 1, 3)
            g2.to_screen(ST_MAP)
            r2.set_ram("game_state", ST_MAP)
            r2.tap("SELECT")
            r2.step(20)
            r2.lib.retro_reset()
            r2.step(90)
            r2.tap("START")
            g2.wait_state(ST_TITLE)
            r2.step(60)
            r2.tap("START")                 # CONTINUE
            g2.wait_state(ST_OVERWORLD)
            r2.step(60)
            check(r2.ram("champ_st", 3) == 1 and r2.ram("ng_plus") == 1, "battery save survives a reset")

    print("6. Losing")
    g3, r3 = g, r
    r.lib.retro_reset()
    g3.new_quest()
    r3.set_ram("lives", 1)
    g3.to_screen(ST_RESULT, champ=0, room=0)
    r3.set_ram("result_win", 0)
    r3.set_ram("sub_state", 0)
    r3.step(60)
    r3.tap("A")
    check(g3.wait_state(ST_GAMEOVER, 600), "losing the last life: GAME OVER")

    print()
    if failures:
        print(f"{len(failures)} FAILED:")
        for f in failures:
            print("  - " + f)
        sys.exit(1)
    print("All checks passed.")


if __name__ == "__main__":
    main()
