"use strict";
// The built-in emulator: agnes with MMC5, compiled to WebAssembly (emu/README.md).
// Nothing is downloaded until the player presses Play.
(() => {
const $ = s => document.querySelector(s);
const box = $("#emu"), tv = $("#tv"), cv = $("#nes"), cover = $("#cover"), power = $("#power"), note = $("#emu-msg");
const bar = $("#emu-bar"), pauseBtn = $("#pause"), muteBtn = $("#mute"), fullBtn = $("#full"), pad = $("#pad");
if (!box) return;

// The palette the game's art was made with (tools/render_9rooms.c)
const HEX = "545454001e740810903000884400645c00305404003c1800202a00083a00004000003c0000323c000000000000000000989698084cc43032ec5c1ee48814b0a01464982220783c00545a00287200087c00007628006678000000000000000000eceeec4c9aec787cecb062ece454ecec58b4ec6a64d48820a0aa0074c4004cd02038cc6c38b4cc3c3c3c000000000000eceeeca8ccecbcbcecd4b2ececaeececaed4ecb4b0e4c490ccd278b4de78a8e29098e2b4a0d6e4a0a2a0000000000000";
const PAL = new Uint32Array(64);
for (let i = 0; i < 64; i++) {
  const [r, g, b] = [0, 2, 4].map(o => parseInt(HEX.substr(i * 6 + o, 2), 16));
  PAL[i] = 0xff000000 | b << 16 | g << 8 | r;
}
const g = cv.getContext("2d"), image = g.createImageData(256, 240), px = new Uint32Array(image.data.buffer);

const BTN = { A: 1, B: 2, SELECT: 4, START: 8, UP: 16, DOWN: 32, LEFT: 64, RIGHT: 128 };
const KEYS = {
  ArrowUp: BTN.UP, ArrowDown: BTN.DOWN, ArrowLeft: BTN.LEFT, ArrowRight: BTN.RIGHT,
  KeyW: BTN.UP, KeyS: BTN.DOWN, KeyA: BTN.LEFT, KeyD: BTN.RIGHT,
  KeyX: BTN.A, KeyK: BTN.A, KeyZ: BTN.B, KeyJ: BTN.B,
  ShiftLeft: BTN.SELECT, ShiftRight: BTN.SELECT, Enter: BTN.START, NumpadEnter: BTN.START,
};
// Standard gamepad layout, as RetroArch maps it: east = A, south = B
const PADS = [[1, BTN.A], [3, BTN.A], [0, BTN.B], [2, BTN.B], [8, BTN.SELECT], [9, BTN.START],
  [12, BTN.UP], [13, BTN.DOWN], [14, BTN.LEFT], [15, BTN.RIGHT]];
const FRAME_MS = 1000 / 60.0988;

let emu = null, rom = null, audio = null, sound = null, gain = null;
let on = false, paused = false, autoPaused = false, muted = false, shown = true;
let keys = 0, tapped = 0, last = 0, due = 0, saveTick = 0;   // tapped: pressed since the last frame, so a quick tap still counts
const touches = new Map();

const say = t => note.textContent = t;

function script(src) {
  return new Promise((ok, no) => {
    const s = document.createElement("script");
    s.src = src; s.onload = ok; s.onerror = () => no(new Error("the emulator didn't load"));
    document.head.append(s);
  });
}

async function startAudio() {
  try {
    audio = new AudioContext();
    await audio.audioWorklet.addModule("play/pcm.js");
    sound = new AudioWorkletNode(audio, "pcm", { numberOfInputs: 0, outputChannelCount: [1] });
    gain = audio.createGain();
    sound.connect(gain).connect(audio.destination);
  } catch {
    sound = null;              // play without sound rather than not at all
  }
}

// Battery save: the game keeps its save in PRG-RAM bank 1 ($6000 with $5113 = 1).
// That 8 KiB goes to localStorage whenever it changes, and back in at power on.
const SAVE_KEY = "throne_of_dust.sav", SAVE_AT = 0x2000, SAVE_LEN = 0x2000;
let saved = "";
function sram() {
  const at = emu._emu_sram(), n = emu._emu_sram_size();
  return at && n >= SAVE_AT + SAVE_LEN ? emu.HEAPU8.subarray(at + SAVE_AT, at + SAVE_AT + SAVE_LEN) : null;
}
function loadSave() {
  const bank = sram(), b64 = localStorage.getItem(SAVE_KEY);
  if (!bank || !b64) return;
  try {
    const bytes = Uint8Array.from(atob(b64), c => c.charCodeAt(0));
    if (bytes.length === SAVE_LEN) { bank.set(bytes); saved = b64; }
  } catch { /* a damaged save is ignored: the game checks its own checksum too */ }
}
function storeSave() {
  const bank = emu && sram();
  if (!bank) return;
  let bin = "";
  for (let i = 0; i < bank.length; i += 4096) bin += String.fromCharCode(...bank.subarray(i, i + 4096));
  const b64 = btoa(bin);
  if (b64 === saved) return;
  try { localStorage.setItem(SAVE_KEY, b64); saved = b64; } catch { /* storage full or blocked */ }
}

function boot() {
  const at = emu._emu_rom(rom.length);
  emu.HEAPU8.set(rom, at);
  if (!emu._emu_start(rom.length, audio ? audio.sampleRate : 44100)) throw new Error("the ROM didn't load");
  loadSave();
  sound?.port.postMessage("clear");
  due = 0;
}

async function powerOn() {
  power.disabled = true;
  say("Loading…");
  try {
    const sounding = startAudio();             // inside the click, so the browser allows sound
    const [, bytes] = await Promise.all([
      script("play/emu.js").then(async () => emu = await NesEmu({ locateFile: f => "play/" + f })),
      fetch("play/throne_of_dust.nes").then(r => {
        if (!r.ok) throw new Error("the ROM didn't download");
        return r.arrayBuffer();
      }),
      sounding,
    ]);
    rom = new Uint8Array(bytes);
    boot();
  } catch (e) {
    say(`Sorry, ${e.message}. You can still download the ROM below.`);
    power.disabled = false;
    return;
  }
  on = true;
  cover.hidden = true;
  bar.hidden = false;
  if (matchMedia("(pointer: coarse)").matches) pad.hidden = false;
  tv.classList.add("on");
  last = performance.now();
  requestAnimationFrame(tick);
}

function held() {
  let b = keys | tapped;
  for (const v of touches.values()) b |= v;
  for (const p of navigator.getGamepads?.() ?? []) {
    if (!p) continue;
    for (const [i, bit] of PADS) if (p.buttons[i]?.pressed) b |= bit;
    const [x = 0, y = 0] = p.axes;
    if (x < -0.5) b |= BTN.LEFT; if (x > 0.5) b |= BTN.RIGHT;
    if (y < -0.5) b |= BTN.UP; if (y > 0.5) b |= BTN.DOWN;
  }
  if ((b & (BTN.LEFT | BTN.RIGHT)) === (BTN.LEFT | BTN.RIGHT)) b &= ~(BTN.LEFT | BTN.RIGHT);
  if ((b & (BTN.UP | BTN.DOWN)) === (BTN.UP | BTN.DOWN)) b &= ~(BTN.UP | BTN.DOWN);
  return b;
}

function frame() {
  const b = held();
  tapped = 0;
  if (!emu._emu_frame(b)) {
    on = false;
    say("The emulator stopped. Press Restart to try again.");
    return false;
  }
  const n = emu._emu_audio();
  if (n && sound && !muted) {
    const at = emu._emu_pcm() >> 1, pcm = emu.HEAP16.subarray(at, at + n), f = new Float32Array(n);
    for (let i = 0; i < n; i++) f[i] = pcm[i] / 12000;
    sound.port.postMessage(f, [f.buffer]);
  }
  return true;
}

function draw() {
  const at = emu._emu_pixels(), pix = emu.HEAPU8.subarray(at, at + 61440);
  for (let i = 0; i < 61440; i++) px[i] = PAL[pix[i] & 63];
  g.putImageData(image, 0, 0);
}

function tick(now) {
  requestAnimationFrame(tick);
  const dt = Math.min(now - last, 100);
  last = now;
  if (!on || paused) return;
  due += dt;
  let n = 0;
  while (due >= FRAME_MS && n < 4) { due -= FRAME_MS; n++; if (!frame()) return; }
  if (n) draw();
  if (n && ++saveTick % 120 === 0) storeSave();
}

function setPaused(v, auto = false) {
  if (!on || v === paused) return;
  paused = v;
  autoPaused = v && auto;
  pauseBtn.textContent = v ? "Resume" : "Pause";
  tv.classList.toggle("paused", v);
  if (audio) v ? audio.suspend() : audio.resume();
  if (!v) sound?.port.postMessage("clear");
}

// Pause when the game scrolls out of sight or the tab is hidden; carry on when it's back
new IntersectionObserver(([e]) => {
  shown = e.isIntersecting;
  if (!shown && !paused) setPaused(true, true);
  else if (shown && autoPaused && !document.hidden) setPaused(false);
}, { threshold: 0.3 }).observe(cv);
addEventListener("pagehide", storeSave);
document.addEventListener("visibilitychange", () => {
  if (document.hidden) storeSave();
  if (document.hidden && !paused) setPaused(true, true);
  else if (!document.hidden && autoPaused && shown) setPaused(false);
});

addEventListener("keydown", e => {
  if (!on || !shown || e.ctrlKey || e.metaKey || e.altKey || e.target.closest?.("input, textarea, select")) return;
  if (e.code === "Escape" || e.code === "KeyP") { setPaused(!paused); e.preventDefault(); return; }
  const bit = KEYS[e.code];
  if (!bit) return;
  e.preventDefault();                          // keep the arrows from scrolling the page
  keys |= bit; tapped |= bit;
});
addEventListener("keyup", e => { const bit = KEYS[e.code]; if (bit) keys &= ~bit; });
addEventListener("blur", () => keys = 0);

// Touch controls
function press(el, id, bits) { touches.set(id, bits); tapped |= bits; el.classList.toggle("down", !!bits); }
for (const b of pad.querySelectorAll("button[data-b]")) {
  const bit = +b.dataset.b;
  b.addEventListener("pointerdown", e => { e.preventDefault(); b.setPointerCapture(e.pointerId); press(b, e.pointerId, bit); });
  for (const t of ["pointerup", "pointercancel", "lostpointercapture"]) b.addEventListener(t, e => press(b, e.pointerId, 0));
}
const dpad = $("#dpad");
const aim = e => {
  const r = dpad.getBoundingClientRect(), x = (e.clientX - r.left) / r.width - 0.5, y = (e.clientY - r.top) / r.height - 0.5;
  const dead = 0.14;
  return (x < -dead ? BTN.LEFT : x > dead ? BTN.RIGHT : 0) | (y < -dead ? BTN.UP : y > dead ? BTN.DOWN : 0);
};
dpad.addEventListener("pointerdown", e => { e.preventDefault(); dpad.setPointerCapture(e.pointerId); press(dpad, e.pointerId, aim(e)); });
dpad.addEventListener("pointermove", e => { if (touches.has(e.pointerId)) press(dpad, e.pointerId, aim(e)); });
for (const t of ["pointerup", "pointercancel", "lostpointercapture"]) dpad.addEventListener(t, e => { touches.delete(e.pointerId); dpad.classList.remove("down"); });
addEventListener("touchstart", () => { if (on) pad.hidden = false; }, { passive: true });

power.addEventListener("click", powerOn);
pauseBtn.addEventListener("click", () => setPaused(!paused));
$("#reset").addEventListener("click", () => {
  try { boot(); on = true; say(""); setPaused(false); } catch (e) { say(`Sorry, ${e.message}.`); }
});
muteBtn.addEventListener("click", () => {
  muted = !muted;
  if (gain) gain.gain.value = muted ? 0 : 1;
  muteBtn.textContent = muted ? "Sound on" : "Sound off";
  muteBtn.setAttribute("aria-pressed", muted);
});
if (!document.fullscreenEnabled) fullBtn.hidden = true;
fullBtn.addEventListener("click", () => document.fullscreenElement ? document.exitFullscreen() : box.requestFullscreen());
})();
