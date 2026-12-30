// A one-season show never wears the last show's season chips (a viewer,
// 2026-11-30: Captain Z-ro "listed" seven seasons of Leave It to Beaver).
// `.season-chips { display: flex }` beat the browser's own [hidden] rule.
// Headless Chrome with a throwaway profile against a local server of the repo.
//   node tools/test_web_series_seasons.mjs
import { launchChrome, serve } from "./webtest.mjs";
const SITE = await serve({ plain: true });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let failures = 0;
const check = (l, ok, d = "") => { console.log(`${ok ? "PASS" : "FAIL"} ${l}${d ? ` — ${d}` : ""}`); if (!ok) failures++; };
const { port: PORT } = await launchChrome();
let target;
for (let i = 0; i < 80 && !target; i++) { await sleep(250);
  try { target = (await fetch(`http://127.0.0.1:${PORT}/json/list`).then((r) => r.json())).find((x) => x.type === "page"); } catch {} }
const ws = new WebSocket(target.webSocketDebuggerUrl);
await new Promise((res, rej) => { ws.onopen = res; ws.onerror = rej; });
let n = 0; const pending = new Map();
ws.onmessage = (e) => { const m = JSON.parse(e.data); if (m.id && pending.has(m.id)) { pending.get(m.id)(m.result); pending.delete(m.id); } };
const cdp = (method, params = {}) => new Promise((res) => { const k = ++n; pending.set(k, res); ws.send(JSON.stringify({ id: k, method, params })); });
const ev = async (x) => (await cdp("Runtime.evaluate", { expression: x, returnByValue: true, awaitPromise: true }))?.result?.value;
const until = async (x, tries = 80) => { let v; for (let i = 0; i < tries; i++) { await sleep(250); v = await ev(x); if (v) return v; } return v; };
const chips = "[...document.querySelectorAll('#series-season .season-chip')].filter(c => c.getClientRects().length).length";
const open = async (slug, title) => {
  await ev(`location.hash = '#/series/${slug}'`);
  return until(`document.getElementById('series-title').textContent === ${JSON.stringify(title)} && document.querySelectorAll('#series-episodes .episode').length`);
};
await cdp("Page.navigate", { url: SITE });
await until("!!document.getElementById('series-season')");
check("Leave It to Beaver opens under its whole title", await open("leave-it-to-beaver-1957", "Leave It to Beaver"));
check("and shows a chip per season", (await ev(chips)) === 8, String(await ev(chips)));
check("Captain Z-ro opens after it", (await open("captain-z-ro-1955", "Captain Z-ro")) === 24);
check("with no season chips on screen", (await ev(chips)) === 0, String(await ev(chips)));
await ev("(() => { const s = document.createElement('style'); s.id = 'old'; s.textContent = '.season-chips[hidden] { display: flex }'; document.head.append(s); })()");
check("control: under the old rule the last show's chips are on screen", (await ev(chips)) === 8, String(await ev(chips)));
await ev("document.getElementById('old').remove()");
const leaks = await ev("[...document.querySelectorAll('[hidden]')].filter(e => getComputedStyle(e).display !== 'none').map(e => e.id || e.className).join(', ')");
check("nothing marked hidden is displayed", leaks === "", leaks);
console.log(failures ? `FAIL ${failures}` : "PASS");
process.exit(failures ? 1 : 0);
