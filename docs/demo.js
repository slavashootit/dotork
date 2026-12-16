// The trackpad on the page. Zones, thresholds and the choice inside a fan follow the app (Sources/Core.swift).
(() => {
  const EDGE = 0.12, CORNER = 0.17, HOLD = 450, START = 0.04, TAP = 280, DEAD = 0.07;
  const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const screen = $(".screen"), pad = $(".pad"), tip = $(".tip"), T = JSON.parse($("#demo-text").textContent);
  const calm = matchMedia("(prefers-reduced-motion: reduce)").matches;
  const level = { l: 0.8, r: 0.6 };   // brightness, volume
  const fades = {};
  const fx = $(".fx");
  let muted = false, paused = false, relight = null;

  // On a small screen only a part of the hero is in view: the light belongs to that part.
  function fit() {
    const r = screen.getBoundingClientRect();
    fx.style.top = Math.max(0, -r.top) + "px";
    fx.style.bottom = Math.max(0, r.bottom - innerHeight) + "px";
  }

  const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));

  function showLevel(side, hold) {
    const el = $(".edge." + side), v = level[side];
    el.style.setProperty("--v", v);
    $("b", el).textContent = Math.round(v * 100);
    el.classList.add("on");
    if (side === "l") screen.style.setProperty("--dim", (Math.max(0, 0.8 - v) * 0.95).toFixed(3));
    if (side === "r") { muted = false; screen.style.setProperty("--loud", Math.round(200 + v * 660)); }
    clearTimeout(relight);
    // Nobody should have to read a dark page: the brightness comes back by itself.
    if (side === "l" && !hold) relight = setTimeout(() => { level.l = 0.8; screen.style.setProperty("--dim", "0"); }, 3200);
    clearTimeout(fades[side]);
    if (!hold) fades[side] = setTimeout(() => el.classList.remove("on"), 900);
  }

  function replay(el) { el.classList.remove("go"); void el.offsetWidth; el.classList.add("go"); }

  function flash(corner, text) {
    const el = $(".flash");
    el.className = "flash c-" + corner;
    $("p", el).textContent = text;
    replay(el);
  }

  function act(corner, id) {
    let text = T.names[id];
    if (id === "pause") { paused = !paused; text = paused ? T.paused : T.playing; }
    if (id === "mute") {
      muted = !muted;
      text = muted ? T.muted : T.sound;
      screen.style.setProperty("--loud", muted ? 100 : Math.round(200 + level.r * 660));
    }
    if (id.startsWith("shot")) replay($(".shot"));
    flash(corner, text);
  }

  // Fan
  const fan = $(".fan");
  let picked = null;
  function openFan(corner) {
    const left = corner[1] === "l", top = corner[0] === "t", small = innerWidth < 640;
    const items = T.fans[corner], radius = small ? 190 : 330, step = small ? 50 : 56;
    fan.className = "fan c-" + corner;
    fan.replaceChildren(...items.map((id, i) => {
      const y = 44 + i * step, x = Math.max(40, Math.sqrt(Math.max(0, radius * radius - y * y))) - 23;
      const s = document.createElement("span");
      s.append($("#i-" + id).content.cloneNode(true), T.names[id]);
      s.style[left ? "left" : "right"] = x + "px";
      s.style[top ? "top" : "bottom"] = y - 23 + "px";
      s.style.setProperty("--fx", (left ? -x : x) * 0.7 + "px");
      s.style.setProperty("--fy", (top ? -y : y) * 0.7 + "px");
      s.style.setProperty("--d", i * 35 + "ms");
      return s;
    }));
    void fan.offsetWidth;
    fan.classList.add("on");
    picked = null;
  }
  function pickFan(i) {
    if (i === picked) return;
    picked = i;
    [...fan.children].forEach((s, n) => s.classList.toggle("pick", n === i));
  }
  function choose(corner, dx, dy) {
    const u = dx * (corner[1] === "l" ? 1 : -1) * 1.5, v = dy * (corner[0] === "t" ? 1 : -1);
    if (Math.hypot(u, v) < DEAD || u < -0.05 || v < -0.05) return null;
    const n = T.fans[corner].length;
    return Math.min(n - 1, Math.floor(Math.atan2(Math.max(0, v), Math.max(0, u)) / (Math.PI / 2) * n));
  }

  // One touch, real or played. x and y are 0…1 from the top left of the trackpad.
  let t = null;
  function place(x, y) { tip.style.transform = `translate(${x * pad.clientWidth}px, ${y * pad.clientHeight}px)`; }
  function down(x, y) {
    fit();
    clearTimeout(relight);
    place(x, y);
    tip.classList.add("on");
    tip.classList.remove("hit"); void tip.offsetWidth; tip.classList.add("hit");
    pad.classList.add("down");
    pad.style.setProperty("--rx", (0.5 - y) * 5 + "deg");
    pad.style.setProperty("--ry", (x - 0.5) * 5 + "deg");
    const cx = x < CORNER ? "l" : x > 1 - CORNER ? "r" : "", cy = y < CORNER * 1.5 ? "t" : y > 1 - CORNER * 1.5 ? "b" : "";
    t = { x, y, x0: x, y0: y, last: y, at: performance.now(), corner: cx && cy ? cy + cx : null,
          side: x < EDGE ? "l" : x > 1 - EDGE ? "r" : null, active: false, fan: null };
    const mine = t;
    if (t.corner) t.timer = setTimeout(() => {
      if (t !== mine || !t.corner) return;
      t.fan = t.corner; t.x0 = t.x; t.y0 = t.y;
      openFan(t.fan);
    }, HOLD);
  }
  function move(x, y) {
    if (!t) return;
    x = clamp(x); y = clamp(y);
    place(x, y);
    t.x = x; t.y = y;
    if (t.fan) { pickFan(choose(t.fan, x - t.x0, y - t.y0)); return; }
    const dx = Math.abs(x - t.x0), dy = Math.abs(y - t.y0);
    if (Math.max(dx, dy) > 0.03) t.corner = null;
    if (!t.side) return;
    if (!t.active) {
      if (dy >= START && dy > dx) { t.active = true; t.last = y; showLevel(t.side, true); }
      else if (dx > START) t.side = null;
      return;
    }
    level[t.side] = clamp(level[t.side] + (t.last - y) * 1.15);
    t.last = y;
    showLevel(t.side, true);
  }
  function up(cancel) {
    if (!t) return;
    clearTimeout(t.timer);
    if (t.fan) {
      fan.classList.remove("on");
      if (!cancel && picked !== null) act(t.fan, T.fans[t.fan][picked]);
    } else if (t.active) showLevel(t.side);
    else if (!cancel && t.corner && performance.now() - t.at < TAP && T.taps[t.corner]) act(t.corner, T.taps[t.corner]);
    tip.classList.remove("on");
    pad.classList.remove("down");
    t = null;
  }

  // The visitor's own finger
  let play = 0, resting = null;
  const spot = e => { const r = pad.getBoundingClientRect(); return [(e.clientX - r.left) / r.width, (e.clientY - r.top) / r.height]; };
  pad.addEventListener("pointerdown", e => {
    if (e.button) return;
    e.preventDefault();
    stop();
    pad.setPointerCapture(e.pointerId);
    down(...spot(e));
  });
  pad.addEventListener("pointermove", e => { if (t && pad.hasPointerCapture(e.pointerId)) move(...spot(e)); });
  pad.addEventListener("pointerup", () => { up(); rest(); });
  pad.addEventListener("pointercancel", () => { up(true); rest(); });
  pad.addEventListener("contextmenu", e => e.preventDefault());

  // Played gestures
  const buttons = $$(".plays button"), order = ["volume", "tap", "fan", "brightness"];
  const wait = (ms, id) => new Promise((ok, no) => setTimeout(() => (id === play ? ok() : no(0)), ms));
  async function glide(from, to, ms, id) {
    const start = performance.now();
    for (;;) {
      const p = calm ? 1 : clamp((performance.now() - start) / ms), k = p < 0.5 ? 2 * p * p : 1 - (2 - 2 * p) ** 2 / 2;
      move(from[0] + (to[0] - from[0]) * k, from[1] + (to[1] - from[1]) * k);
      if (p >= 1) return;
      await new Promise(requestAnimationFrame);
      if (id !== play) throw 0;
    }
  }
  const scenes = {
    async volume(id) {
      down(0.96, 0.62); await wait(260, id);
      await glide([0.96, 0.62], [0.96, 0.22], 1000, id); await glide([0.96, 0.22], [0.96, 0.8], 1300, id);
      await glide([0.96, 0.8], [0.96, 0.6], 600, id); await wait(250, id); up();
    },
    async brightness(id) {
      down(0.04, 0.3); await wait(260, id);
      await glide([0.04, 0.3], [0.04, 0.8], 1100, id); await wait(350, id);
      await glide([0.04, 0.8], [0.04, 0.3], 1100, id); await wait(200, id); up();
    },
    async tap(id) { down(0.06, 0.1); await wait(130, id); up(); },
    async fan(id) {
      down(0.95, 0.09); await wait(HOLD + 450, id);
      await glide([0.95, 0.09], [0.78, 0.13], 450, id); await wait(320, id);
      await glide([0.78, 0.13], [0.84, 0.36], 650, id); await wait(500, id); up();
    },
  };
  function mark(name) { buttons.forEach(b => b.setAttribute("aria-pressed", b.dataset.play === name)); }
  function stop() { play++; clearTimeout(resting); up(true); mark(null); }
  async function run(name) {
    stop();
    const id = play;
    mark(name);
    try { await scenes[name](id); await wait(1200, id); mark(null); return true; } catch (e) { if (e) throw e; return false; }
  }
  async function tour() {
    for (let i = 0; ; i++) if (document.hidden || !(await run(order[i % order.length]))) return;
  }
  let visible = false;
  function rest() { clearTimeout(resting); if (!calm) resting = setTimeout(() => visible && tour(), 7000); }
  buttons.forEach(b => b.addEventListener("click", () => run(b.dataset.play).then(done => done && rest())));
  new IntersectionObserver(([e]) => {
    visible = e.isIntersecting;
    if (!visible) stop();
    else if (!calm) { clearTimeout(resting); resting = setTimeout(tour, 1300); }
  }, { threshold: 0.35 }).observe(pad);
  document.addEventListener("visibilitychange", () => (document.hidden ? stop() : visible && rest()));
  screen.style.setProperty("--loud", Math.round(200 + level.r * 660));
  if (calm) showLevel("r", true);

  // Latest version and size from GitHub
  fetch("https://api.github.com/repos/slavashootit/dotork/releases/latest").then(r => (r.ok ? r.json() : null)).then(rel => {
    const dmg = rel && (rel.assets || []).find(a => a.name === "Dotork.dmg");
    if (!dmg) return;
    const mb = (dmg.size / 1048576).toFixed(1).replace(".", T.point);
    $("#meta").textContent = T.meta.replace("{v}", rel.tag_name.replace(/^v/, "")).replace("{mb}", mb);
  }).catch(() => {});
})();
