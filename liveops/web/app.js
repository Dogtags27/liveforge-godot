// Patch Day Live Ops: polls /live-api/state, draws the infographics, and sends game controls.
// Every control writes a real Flagsmith feature state (liveops/server.py); after a change we ask
// any open Patch Day window to refresh its flags at once (BroadcastChannel + opener postMessage).
import { startStage } from "./voxels.js";

const API = "/live-api";
const POLL_MS = 3000;
const $ = (id) => document.getElementById(id);
const COHORT_COLORS = { human: "var(--c1)", bot: "var(--c2)", dev: "var(--c3)", preview: "var(--c4)", smoke: "var(--c5)" };
const GROUPS = [
  { title: "The hero", keys: ["player_speed", "dash_enabled"] },
  { title: "The baddies", keys: ["boss_speed", "bat_speed", "fire_interval", "burst_count"] },
  { title: "Rooms", keys: ["new_rooms_rollout", "difficulty", "heart_pickups"] },
  { title: "Events & extras", keys: ["live_event", "patch_notes_enabled", "story_enabled"] },
];
const UNITS = { player_speed: " px/s", boss_speed: " px/s", bat_speed: " px/s", fire_interval: " s", new_rooms_rollout: "%", burst_count: " bolts" };
let state = null;
let lastFeedTop = "";
const busy = new Set();
const channel = "BroadcastChannel" in window ? new BroadcastChannel("patchday-liveops") : null;

// --- Data -------------------------------------------------------------------------------------

async function poll() {
  try {
    const r = await fetch(`${API}/state`, { cache: "no-store" });
    if (!r.ok) throw new Error(r.status);
    state = await r.json();
    render();
    $("live").classList.remove("off");
  } catch (e) {
    $("live").classList.add("off");
    $("updated").textContent = "reconnecting…";
  }
}

async function send(key, value) {
  busy.add(key);
  renderControls();
  try {
    const r = await fetch(`${API}/control`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ key, value }) });
    const body = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(body.error || `HTTP ${r.status}`);
    state = body;
    toast(`${state.specs[key].label} → ${fmtValue(key, value)} · live in the game`);
    nudgeGame();
  } catch (e) {
    toast(`Couldn't change that: ${e.message}`, true);
  } finally {
    busy.delete(key);
    render();
  }
}

function nudgeGame() {
  channel?.postMessage({ type: "liveforge-refresh" });
  try { window.opener?.postMessage({ type: "liveforge-refresh" }, location.origin); } catch (e) { /* closed */ }
}

// --- Render -----------------------------------------------------------------------------------

function render() {
  if (!state) return;
  $("updated").textContent = "updated " + new Date(state.generated_at).toLocaleTimeString();
  const s = state.stats || {};
  count("k-online", s.online_now);
  count("k-today", s.players_24h);
  count("k-rooms", s.rooms_cleared);
  count("k-runs", s.runs_finished);
  count("k-deaths", s.deaths);
  $("k-time").textContent = s.avg_room_1_s ? `${s.avg_room_1_s}s` : "–";
  spark(s.events_per_min || []);
  funnel(s.funnel || []);
  feed();
  experiment(state.experiment || {});
  donut(s.cohorts || []);
  platforms(s.platforms || []);
  renderControls();
}

function count(id, value) {
  const el = $(id);
  const to = Number(value ?? 0);
  const from = Number(el.dataset.v ?? 0);
  el.dataset.v = to;
  if (from === to) { el.textContent = to.toLocaleString(); return; }
  const t0 = performance.now();
  const step = (t) => {
    const k = Math.min(1, Math.max(0, (t - t0) / 600)); // rAF time can be a little before t0
    el.textContent = Math.round(from + (to - from) * (1 - Math.pow(1 - k, 3))).toLocaleString();
    if (k < 1) requestAnimationFrame(step);
  };
  requestAnimationFrame(step);
}

function spark(per) {
  const svg = $("spark");
  const max = Math.max(1, ...per);
  $("k-epm").textContent = per.length ? per[per.length - 1] : "–";
  const pts = per.map((v, i) => `${(i / Math.max(1, per.length - 1)) * 300},${46 - (v / max) * 42}`).join(" ");
  svg.innerHTML = `<polygon points="0,48 ${pts} 300,48" fill="var(--c2)" opacity=".18"/>` +
    `<polyline points="${pts}" fill="none" stroke="var(--c2)" stroke-width="2" vector-effect="non-scaling-stroke" stroke-linejoin="round"/>`;
  svg.onmousemove = (e) => {
    const r = svg.getBoundingClientRect();
    const i = Math.round(((e.clientX - r.left) / r.width) * (per.length - 1));
    if (i >= 0 && i < per.length) tip(e, `${per[i]} events · ${per.length - 1 - i} min ago`);
  };
  svg.onmouseleave = hideTip;
}

function funnel(steps) {
  const top = Math.max(1, steps[0]?.players || 1);
  $("funnel").innerHTML = steps.map((f) => {
    const pct = Math.round((f.players / top) * 100);
    return `<div class="frow" data-tip="${f.players.toLocaleString()} players · ${pct}% of everyone who started"><span>${f.step}</span>` +
      `<div class="track"><div class="bar" style="width:${Math.max(2, pct)}%"></div></div><span class="n">${f.players.toLocaleString()}</span></div>`;
  }).join("");
  bindTips($("funnel"));
}

function feed() {
  const s = state.stats || {};
  const items = [];
  for (const a of state.activity || []) {
    const text = a.kind === "reset" ? "Someone reset every control" : `Someone set <b>${a.label}</b> to <b>${fmtAny(a.to)}</b>`;
    items.push({ at: a.at, icon: "🎛️", text, cls: "control" });
  }
  for (const m of s.moments || []) {
    let icon = "🚪", text = `${m.who} cleared ${m.event === "room_1_complete" ? "room 1" : "room " + m.value}`;
    if (m.event === "run_complete") { icon = "🏆"; text = `${m.who} finished the whole run in ${fmtTime(Number(m.value))}`; }
    else if (m.event === "room_1_death" || m.event === "death") { icon = "💀"; text = `${m.who} got bonked${m.event === "death" ? " in room " + m.value : " in room 1"}`; }
    else if (m.event === "quit_before_room_1") { icon = "🏃"; text = `${m.who} left before clearing room 1`; }
    items.push({ at: m.at, icon, text, cls: "" });
  }
  items.sort((a, b) => (a.at < b.at ? 1 : -1));
  const top = items.slice(0, 18);
  const key = top[0] ? top[0].at + top[0].text : "";
  $("feed").innerHTML = top.length ? top.map((it, i) =>
    `<li class="${it.cls}${i === 0 && key !== lastFeedTop && lastFeedTop ? " new" : ""}"><span class="ico">${it.icon}</span><span>${it.text}</span><time>${ago(it.at)}</time></li>`).join("")
    : `<li><span class="ico">🌱</span><span>Quiet so far. Open the game and play a room!</span><time></time></li>`;
  lastFeedTop = key;
}

function experiment(exps) {
  const x = exps[2];
  if (!x) { $("arms").innerHTML = `<p class="hint">Waiting for results…</p>`; return; }
  const arms = [["control", "Tutorial screen", "the original (control)", "var(--arm-control)"], ["learn_by_doing", "Learn by doing", "the new idea (variant)", "var(--arm-variant)"]];
  $("arms").innerHTML = arms.map(([k, name, sub, col]) => {
    const a = x.arms[k] || { n: 0, rate: 0 };
    const pct = (a.rate * 100).toFixed(1);
    return `<div class="arm" data-tip="${a.n.toLocaleString()} players saw this · ${pct}% cleared room 1"><div class="name">${name}<small>${sub}</small></div>` +
      `<div class="track"><div class="bar" style="width:${pct}%;background:${col}"></div></div><div class="val">${pct}%</div></div>`;
  }).join("");
  bindTips($("arms"));
  const inf = x.inference;
  if (inf) {
    const chance = inf.chance_to_win >= 0.9999 ? "over 99.99%" : `${(inf.chance_to_win * 100).toFixed(1)}%`;
    $("exp-lift").innerHTML = `Learn by doing cleared room 1 <strong>${pct(inf.lift)}</strong> more often ` +
      `(95% sure it's between ${pct(inf.ci_low)} and ${pct(inf.ci_high)}). Chance it's really better: <strong>${chance}</strong>.`;
  }
  // Guardrails: 3 = time in room 1 (lower is better), 4 = quit before room 1 (lower is better).
  const g = Object.fromEntries((x.guardrails || []).map((m) => [m.metric_id, m]));
  const guards = [];
  let breached = false;
  if (g[3]) {
    const c = g[3].arms.control?.mean || 0, v = g[3].arms.learn_by_doing?.mean || 0;
    const bad = g[3].inference && g[3].inference.chance_to_win < 0.05;
    breached = breached || bad;
    guards.push(`<div class="guard ${bad ? "bad" : "ok"}"><b>${bad ? "✖ Guardrail broken" : "✔ Guardrail OK"}: time in room 1</b>` +
      `Learn by doing ${v > c ? "is slower" : "is faster"}: ${v.toFixed(1)}s vs ${c.toFixed(1)}s per player.</div>`);
  }
  if (g[4]) {
    const c = (g[4].arms.control?.mean || 0) * 100, v = (g[4].arms.learn_by_doing?.mean || 0) * 100;
    guards.push(`<div class="guard ok"><b>✔ Guardrail OK: quitting early</b>${v.toFixed(1)}% quit vs ${c.toFixed(1)}% with the tutorial.</div>`);
  }
  const aa = exps[3];
  if (aa?.inference) {
    const p = aa.inference.chance_to_win;
    const fine = p > 0.05 && p < 0.95;
    guards.push(`<div class="guard ${fine ? "ok" : "bad"}"><b>${fine ? "✔" : "✖"} A/A check</b>Two identical groups: ${fine ? "no real difference, as it should be" : "unexpected difference"} (${(p * 100).toFixed(0)}%).</div>`);
  }
  $("guards").innerHTML = guards.join("");
  const win = inf && inf.chance_to_win > 0.95;
  const pill = $("decision");
  pill.className = "pill " + (win && !breached ? "ship" : "keep");
  pill.textContent = win && !breached ? "✔ SHIP IT" : (win ? "✖ KEPT THE TUTORIAL" : "◐ KEEP TESTING");
  $("exp-asof").textContent = `${win && breached ? "It won on clearing, but the rule we wrote down first says a broken guardrail means no. " : ""}Live from Flagsmith (bots + humans), as of ${new Date(x.as_of).toLocaleString()}.`;
}

function donut(cohorts) {
  const total = cohorts.reduce((a, c) => a + c.players, 0) || 1;
  let a0 = -Math.PI / 2;
  const R = 52, r = 32, cx = 60, cy = 60;
  const arcs = cohorts.map((c) => {
    const a1 = a0 + (c.players / total) * Math.PI * 2;
    const gap = cohorts.length > 1 ? 0.03 : 0;
    const [s0, s1] = [a0 + gap, a1 - gap];
    const large = s1 - s0 > Math.PI ? 1 : 0;
    const p = (ang, rad) => `${cx + Math.cos(ang) * rad},${cy + Math.sin(ang) * rad}`;
    const d = `M${p(s0, R)} A${R},${R} 0 ${large} 1 ${p(s1, R)} L${p(s1, r)} A${r},${r} 0 ${large} 0 ${p(s0, r)} Z`;
    a0 = a1;
    return `<path d="${d}" fill="${COHORT_COLORS[c.name] || "var(--c-other)"}" data-tip="${c.players.toLocaleString()} ${c.name} players"/>`;
  });
  $("donut").innerHTML = arcs.join("") + `<text x="60" y="58" text-anchor="middle" fill="var(--text)" font-family="PressStart" font-size="11">${total.toLocaleString()}</text>` +
    `<text x="60" y="74" text-anchor="middle" fill="var(--muted)" font-size="9">players</text>`;
  bindTips($("donut"));
  const names = { human: "Humans", bot: "Test bots", automated: "Automated browsers", dev: "Developers", preview: "Editor previews", smoke: "Smoke tests", unknown: "Unknown" };
  $("cohorts").innerHTML = cohorts.map((c) => `<li><i style="background:${COHORT_COLORS[c.name] || "var(--c-other)"}"></i>${names[c.name] || c.name}<b>${c.players.toLocaleString()}</b></li>`).join("");
}

function platforms(list) {
  const max = Math.max(1, ...list.map((p) => p.players));
  $("platforms").innerHTML = list.map((p) => `<div class="brow" data-tip="${p.players.toLocaleString()} players on ${p.name}"><span>${p.name}</span>` +
    `<div class="track"><div class="bar" style="width:${Math.max(2, (p.players / max) * 100)}%"></div></div><span class="n">${p.players.toLocaleString()}</span></div>`).join("");
  bindTips($("platforms"));
}

// --- Controls ---------------------------------------------------------------------------------

function renderControls() {
  if (!state) return;
  const host = $("controls");
  if (host.contains(document.activeElement) && document.activeElement.type === "range") return;   // don't fight a drag
  host.innerHTML = GROUPS.map((g) => `<div class="group"><h3>${g.title}</h3>${g.keys.map(controlHtml).join("")}</div>`).join("");
  host.querySelectorAll("[data-key]").forEach(bind);
}

function controlHtml(key) {
  const spec = state.specs[key];
  if (!spec) return "";
  const v = state.controls[key];
  const cls = busy.has(key) ? "ctl busy" : "ctl";
  if (spec.kind === "enabled" || spec.kind === "event") {
    return `<div class="${cls}"><div class="ctl-row"><span>${spec.label}</span><label class="switch"><input type="checkbox" data-key="${key}" ${v ? "checked" : ""} aria-label="${spec.label}"><span></span></label></div>` +
      (key === "live_event" ? `<span class="hint">Starts "Judges' Weekend": a banner and double crystals.</span>` : "") + `</div>`;
  }
  if (spec.type === "choice") {
    return `<div class="${cls}"><div class="ctl-row"><span>${spec.label}</span><span class="seg">${spec.choices.map((c) =>
      `<button type="button" data-key="${key}" data-value="${c}" class="${c === v ? "on" : ""}">${c}</button>`).join("")}</span></div></div>`;
  }
  const step = key === "fire_interval" ? 0.1 : 1;
  return `<div class="${cls}"><div class="ctl-row"><span>${spec.label}</span><output>${fmtValue(key, v)}</output></div>` +
    `<input type="range" data-key="${key}" min="${spec.min}" max="${spec.max}" step="${step}" value="${v ?? spec.default}" aria-label="${spec.label}"></div>`;
}

function bind(el) {
  const key = el.dataset.key;
  if (el.type === "checkbox") el.addEventListener("change", () => send(key, el.checked));
  else if (el.tagName === "BUTTON") el.addEventListener("click", () => send(key, el.dataset.value));
  else if (el.type === "range") {
    const out = el.closest(".ctl").querySelector("output");
    el.addEventListener("input", () => { out.textContent = fmtValue(key, Number(el.value)); });
    el.addEventListener("change", () => send(key, Number(el.value)));
  }
}

$("reset").addEventListener("click", async () => {
  if (!confirm("Put every control back to its default?")) return;
  const r = await fetch(`${API}/reset`, { method: "POST" });
  if (r.ok) { state = await r.json(); render(); toast("Everything is back to normal"); nudgeGame(); }
  else toast("Couldn't reset right now", true);
});

// --- Helpers ----------------------------------------------------------------------------------

function fmtValue(key, v) { return v === undefined || v === null ? "–" : `${v}${UNITS[key] || ""}`; }
function fmtAny(v) { return typeof v === "boolean" ? (v ? "on" : "off") : v; }
function fmtTime(s) { return `${Math.floor(s / 60)}:${(s % 60).toFixed(1).padStart(4, "0")}`; }
function pct(x) { return `${x >= 0 ? "+" : ""}${(x * 100).toFixed(1)}%`; }
function ago(iso) {
  const s = Math.max(0, (Date.now() - new Date(iso).getTime()) / 1000);
  if (s < 60) return "just now";
  if (s < 3600) return `${Math.floor(s / 60)}m ago`;
  if (s < 86400) return `${Math.floor(s / 3600)}h ago`;
  return `${Math.floor(s / 86400)}d ago`;
}
let toastTimer = 0;
function toast(text, err = false) {
  const t = $("toast");
  t.textContent = text;
  t.className = "toast show" + (err ? " err" : "");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { t.className = "toast"; }, 2600);
}
function tip(e, text) {
  const t = $("tip");
  t.textContent = text;
  t.style.left = `${Math.min(window.innerWidth - 220, e.clientX + 12)}px`;
  t.style.top = `${e.clientY + 14}px`;
  t.style.opacity = 1;
}
function hideTip() { $("tip").style.opacity = 0; }
function bindTips(root) {
  root.querySelectorAll("[data-tip]").forEach((el) => {
    el.addEventListener("mousemove", (e) => tip(e, el.dataset.tip));
    el.addEventListener("mouseleave", hideTip);
  });
}

// The Flagsmith dashboard lives next to this site: play.<domain> → dash.<domain>.
$("flagsmith").href = location.hostname.startsWith("play.") ? `https://dash.${location.hostname.slice(5)}/` : "#";
try { startStage($("voxels")); } catch (e) { /* no WebGL: the rest still works */ }
poll();
setInterval(poll, POLL_MS);
