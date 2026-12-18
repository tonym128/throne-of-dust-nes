"use strict";
const $ = (s, r = document) => r.querySelector(s);
const still = matchMedia("(prefers-reduced-motion: reduce)").matches;

/* ---- Rotating world: 16 real in-game views per land, 4x4 sheet of 256x200 ---- */
const sheets = {};
const sheet = name => sheets[name] ??= new Promise((ok, no) => {
  const i = new Image();
  i.onload = () => ok(i); i.onerror = no;
  i.src = `img/world/${name}.webp`;
});

function world(cv, { spin = false, label }) {
  const g = cv.getContext("2d");
  let img = null, want = 0, yaw = 2, timer = 0, visible = false, from = null;
  const draw = () => {
    if (img) g.drawImage(img, yaw % 4 * 256, (yaw / 4 | 0) * 200, 256, 200, 0, 0, 256, 200);
    cv.setAttribute("aria-valuenow", yaw * 22.5);
    cv.setAttribute("aria-valuetext", `${yaw * 22.5} degrees`);
  };
  const turn = n => { yaw = ((yaw + n) % 16 + 16) % 16; draw(); };
  const run = () => {
    clearInterval(timer);
    if (spin && visible) timer = setInterval(() => turn(1), 200);
  };
  const api = {
    get spinning() { return spin; },
    set spinning(v) { spin = v; run(); cv.dispatchEvent(new Event("spin")); },
    async show(name, text) {
      const id = ++want;
      const next = await sheet(name);
      if (id !== want) return;
      img = next; cv.setAttribute("aria-label", text); draw();
    }
  };
  Object.entries({ role: "slider", tabindex: 0, "aria-valuemin": 0, "aria-valuemax": 337.5, "aria-label": label }).forEach(a => cv.setAttribute(...a));
  cv.addEventListener("pointerdown", e => { from = e.clientX; cv.setPointerCapture(e.pointerId); if (spin) api.spinning = false; });
  cv.addEventListener("pointermove", e => {
    if (from === null) return;
    const step = Math.max(16, cv.clientWidth / 24), n = Math.trunc((e.clientX - from) / step);
    if (n) { turn(n); from += n * step; }
  });
  for (const t of ["pointerup", "pointercancel"]) cv.addEventListener(t, () => from = null);
  cv.addEventListener("keydown", e => {
    const d = { ArrowLeft: -1, ArrowDown: -1, ArrowRight: 1, ArrowUp: 1 }[e.key];
    if (d) { e.preventDefault(); if (spin) api.spinning = false; turn(d); }
  });
  new IntersectionObserver(([e]) => { visible = e.isIntersecting; run(); }).observe(cv);
  return api;
}

const hero = world($("#hero"), { spin: !still, label: "Rotate the Ashen Hub" });
hero.show("ashen-hub", "Rotate the Ashen Hub");
const spinBtn = $("#spin");
const syncSpin = () => { spinBtn.textContent = hero.spinning ? "Stop spin" : "Spin"; spinBtn.setAttribute("aria-pressed", hero.spinning); };
$("#hero").addEventListener("spin", syncSpin); syncSpin();
spinBtn.onclick = () => hero.spinning = !hero.spinning;

/* ---- Atlas ---- */
const BIOMES = [
  ["caldera-rim", "Caldera Rim", "Grexx", "Black rock and open magma."],
  ["sporewood", "Sporewood", "Sila Thrae", "A fungal forest that glows violet at the edges."],
  ["glass-dunes", "Glass Dunes", "Zahira", "Desert roads between spires of fused sand."],
  ["aqueduct-basin", "Aqueduct Basin", "Voss", "The drowned waterworks under the western cliffs."],
  ["ashen-hub", "Ashen Hub", "Khal-Zur", "Where Varro wakes. The throne gate stays dark until all eight lands are resolved."],
  ["cryo-ridge", "Cryo Ridge", "Nyxara", "Ice shelves and a bridge over the chasm."],
  ["rust-canyon", "Rust Canyon", "Korr Vex", "A dead quarry full of rusting machines."],
  ["iron-bastion", "Iron Bastion", "Moghul Rust", "A fortress road. Somewhere here, a shrine."],
  ["trench-shore", "Trench Shore", "Brutus Karg", "The last beach before deep water."]
];
const atlas = world($("#atlas"), { label: "Rotate the biome" });
const map = $("#map");
function pickBiome(i) {
  const [id, name, champ, text] = BIOMES[i];
  atlas.show(id, `Rotate ${name}`);
  [...map.children].forEach((b, j) => b.setAttribute("aria-pressed", i === j));
  $("#biome").innerHTML = `<h3>${name}</h3><p>${text}</p><p><b>Held by</b> <span class="pink">${champ}</span></p>`;
}
BIOMES.forEach(([id, name], i) => {
  const b = document.createElement("button");
  b.type = "button";
  b.innerHTML = `<img src="img/world/${id}-map.webp" width="256" height="200" loading="lazy" alt="${name}">`;
  b.onclick = () => pickBiome(i);
  map.append(b);
});
// Don't fetch the sheet until the section is near
new IntersectionObserver((e, o) => { if (e[0].isIntersecting) { o.disconnect(); pickBiome(1); } }, { rootMargin: "600px" }).observe($("#world"));

/* ---- Champions ---- */
const CHAMPS = [
  ["SILA THRAE", "Archer", "Sporewood", "Single arrows from far away, and every few peeks a rain of them on the spot you’re hiding in."],
  ["GREXX", "Suppressor", "Caldera Rim", "A gatling and plate armour that halves body hits. His barrage grinds cover to nothing."],
  ["ZAHIRA", "Trickster", "Glass Dunes", "Never runs between covers: she blinks. Pebble storms from a catty."],
  ["VOSS", "Flanker", "Aqueduct Basin", "Shoots while she runs, and never stays in one place for long."],
  ["NYXARA", "Sniper", "Cryo Ridge", "A laser dot crawls onto you. Get out of the line before it arrives, or hit her to break it."],
  ["KORR VEX", "Berserker", "Rust Canyon", "Charges across the field with an axe. Open while he charges; deadly when he lands."],
  ["MOGHUL RUST", "Bulwark", "Iron Bastion", "A shield that stops body shots. An axe smashes it. A laser ignores it."],
  ["BRUTUS KARG", "Grenadier", "Trench Shore", "Firebombs that set your cover burning. Burning cover hurts to stand behind."],
  ["KHAL-ZUR", "Sovereign", "The Throne", "Three phases: the lock, the rain, the bombs. Every champion you spared makes him weaker."],
];
const VS = [1, 0, 2, 3, 5, 6, 7, 8, 4];
CHAMPS.forEach(([name, style, home, text], i) => {
  const li = document.createElement("li");
  li.innerHTML = `<img src="img/vs${VS[i]}.webp" width="256" height="240" loading="lazy" alt="${name}"><h3>${name}</h3><p class="style">${style} · ${home}</p><p>${text}</p>`;
  $("#champs").append(li);
});

/* ---- Screenshots ---- */
const zoom = $("#zoom");
document.querySelectorAll(".shots button").forEach(b => b.onclick = () => {
  const a = $("img", b), z = $("img", zoom);
  z.src = a.src; z.alt = a.alt; $("span", zoom).textContent = $("span", b).textContent;
  zoom.showModal();
});
zoom.onclick = e => { if (e.target === zoom) zoom.close(); };
