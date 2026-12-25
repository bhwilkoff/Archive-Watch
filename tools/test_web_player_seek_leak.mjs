// A film starts at its OWN place. The resume seek waits for the file's
// metadata, and a file that never loads (a slow storage node the viewer gave up
// on, a copy archive.org refuses) used to leave that seek waiting on the
// <video> element, where the next film's metadata set it off: the next film
// opened at the first one's saved minute, and saved that as its own progress.
// Real <video> playback of a generated clip, in the real viewer; only the
// network is answered here.
//   node tools/test_web_player_seek_leak.mjs
//   CHROME=/path/to/chrome   another engine
import { spawn, execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
const SITE_PORT = 18791, PORT = 9357;
const SITE = `http://127.0.0.1:${SITE_PORT}/`;
const CHROME = process.env.CHROME || "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let failures = 0;
const check = (l, ok, d = "") => { console.log(`${ok ? "PASS" : "FAIL"} ${l}${d ? ` — ${d}` : ""}`); if (!ok) failures++; };

// Twenty seconds, so a place 12 s in is resumable (past 10 s, short of 95%).
const tmp = mkdtempSync(join(tmpdir(), "aw-seek-leak-"));
const clipPath = join(tmp, "clip.webm");
execFileSync("ffmpeg", ["-v", "error", "-f", "lavfi", "-i", "testsrc=size=160x90:rate=5:duration=20",
  "-c:v", "libvpx", "-b:v", "60k", "-g", "5", clipPath]);
const clip = readFileSync(clipPath);

const server = spawn("python3", ["tools/devserve.py", String(SITE_PORT)],
  { stdio: "ignore", cwd: new URL("..", import.meta.url).pathname });
await sleep(1500);
const engine = process.env.CHROME ? ["--headless", "--no-sandbox", "--disable-gpu"] : ["--headless=new"];
const chrome = spawn(CHROME, [...engine, `--remote-debugging-port=${PORT}`, "--mute-audio", "--no-first-run",
  "--autoplay-policy=no-user-gesture-required", "--window-size=1280,900",
  `--user-data-dir=${join(tmp, "profile")}`, "about:blank"], { stdio: "ignore" });
const deadline = setTimeout(() => { console.log("FAIL the run took over four minutes"); chrome.kill("SIGKILL"); server.kill(); process.exit(1); }, 280000);
try {
  let target;
  for (let i = 0; i < 120 && !target; i++) { await sleep(250);
    try { target = (await fetch(`http://127.0.0.1:${PORT}/json/list`).then((r) => r.json())).find((x) => x.type === "page"); } catch {} }
  const ws = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((res, rej) => { ws.onopen = res; ws.onerror = rej; });
  let n = 0; const pending = new Map(); const errors = [];
  let details = {};
  // What the network does: a file that never answers, and one the server refuses.
  const held = new Set(), dead = new Set(), waiting = [];
  const cors = [{ name: "Access-Control-Allow-Origin", value: "*" }];
  const answer = (id, url, headers = {}) => {
    const json = (o) => cdp("Fetch.fulfillRequest", { requestId: id, responseCode: 200,
      responseHeaders: [...cors, { name: "Content-Type", value: "application/json" }],
      body: Buffer.from(JSON.stringify(o)).toString("base64") });
    if (/\/details\/[0-9a-f]{2}\.json/.test(url)) return json(details);
    const file = /archive\.org\/download\/([^/]+)\//.exec(url);
    if (file) {
      const item = decodeURIComponent(file[1]);
      if (held.has(item)) return void waiting.push([id, url, headers]);   // not answered yet
      if (dead.has(item)) return cdp("Fetch.fulfillRequest", { requestId: id, responseCode: 404, responseHeaders: cors, body: "" });
      // Byte ranges, as archive.org serves them: without them a browser cannot
      // seek, and a resume would land at 0 whatever the player asked for.
      const want = /bytes=(\d+)-(\d*)/.exec(headers.Range || headers.range || "");
      const from = want ? Number(want[1]) : 0;
      const to = want && want[2] ? Math.min(Number(want[2]), clip.length - 1) : clip.length - 1;
      return cdp("Fetch.fulfillRequest", { requestId: id, responseCode: want ? 206 : 200,
        responseHeaders: [...cors, { name: "Content-Type", value: "video/webm" }, { name: "Accept-Ranges", value: "bytes" },
          ...(want ? [{ name: "Content-Range", value: `bytes ${from}-${to}/${clip.length}` }] : [])],
        body: clip.subarray(from, to + 1).toString("base64") });
    }
    if (/archive\.org\/metadata\//.test(url)) return json({});
    return cdp("Fetch.failRequest", { requestId: id, errorReason: "BlockedByClient" });
  };
  ws.onmessage = (e) => { const m = JSON.parse(e.data);
    if (m.method === "Fetch.requestPaused") answer(m.params.requestId, m.params.request.url, m.params.request.headers);
    if (m.method === "Runtime.exceptionThrown") errors.push(`${m.params.exceptionDetails?.url || ""} ${m.params.exceptionDetails?.exception?.description || m.params.exceptionDetails?.text}`);
    if (m.id && pending.has(m.id)) { pending.get(m.id)(m.result); pending.delete(m.id); } };
  const cdp = (method, params = {}) => new Promise((res) => { const k = ++n; pending.set(k, res); ws.send(JSON.stringify({ id: k, method, params })); });
  const ev = async (x) => (await cdp("Runtime.evaluate", { expression: x, returnByValue: true, awaitPromise: true }))?.result?.value;
  const until = async (x, tries = 80) => { let v; for (let i = 0; i < tries; i++) { await sleep(125); v = await ev(x); if (v) return v; } return v; };
  await cdp("Runtime.enable");
  await cdp("Page.enable");
  await cdp("Fetch.enable", { patterns: [{ urlPattern: "*/details/*" }, { urlPattern: "*archive.org/*" },
    { urlPattern: "*workers.dev*" }] });

  await cdp("Page.navigate", { url: `${SITE}#/library` });
  await until("!!document.getElementById('library-playlists')");
  const rows = await until(`fetch('catalog-index.json').then(r => r.json()).then(d =>
    d.items.filter(r => r[3] === 'feature-film' && r[8] === 1).slice(0, 4).map(r => [r[0], r[1]]))`);
  check("the local index has four films", rows?.length === 4);
  const [A, B, X, R] = rows.map((r) => r[0]);
  const title = Object.fromEntries(rows);
  held.add(A);
  dead.add(X);
  for (const id of [A, B, X, R]) details[id] = [`https://archive.org/download/${encodeURIComponent(id)}/film.webm`];

  const list = (id, ids) => ({ id, name: id, archiveIDs: ids, createdAt: 1000, modifiedAt: 1000 });
  const store = (name, mode, body) => ev(`new Promise((res, rej) => { const q = indexedDB.open('archivewatch');
    q.onsuccess = () => { const t = q.result.transaction('${name}', '${mode}'); const s = t.objectStore('${name}'); let out; ${body}
      t.oncomplete = () => { q.result.close(); res(out); }; t.onerror = () => rej(t.error); }; q.onerror = () => rej(q.error); })`);
  await store("playlists", "readwrite",
    `for (const p of ${JSON.stringify([list("slow", [A]), list("next", [B]), list("refused", [X, B]), list("loads", [R])])}) s.put(p);`);
  // Every film but the one that follows was left 12 s in.
  const leftAt12 = () => store("progress", "readwrite",
    `s.clear(); for (const id of ${JSON.stringify([A, X, R])}) s.put({ id, position: 12, duration: 20, title: id, at: 1, firstAt: 1, plays: 1, everDone: false });`);
  const progress = () => store("progress", "readonly", `const q2 = s.getAll(); q2.onsuccess = () => { out = q2.result; };`);
  await leftAt12();
  await cdp("Page.reload");
  await until("!!document.getElementById('library-playlists')");
  await sleep(800);

  const open = async (id) => {
    await ev(`location.hash = '#/playlist/${id}'`);
    await until(`document.getElementById('playlist-title').textContent === '${id}' && !document.getElementById('view-playlist').hidden`);
    await sleep(350);
  };
  const play = () => ev("document.getElementById('playlist-play').click()");
  const nowTitle = () => ev("document.getElementById('player-title').textContent");
  const playing = (t) => until(`(function () { const v = document.getElementById('video');
    return document.getElementById('player').open && document.getElementById('player-title').textContent === ${JSON.stringify(t)}
      && v.currentTime > 0.2 && !v.paused; })()`);
  const now = () => ev("document.getElementById('video').currentTime");
  const closePlayer = async () => { await ev("window.AWPlayer.close()"); await until("!document.getElementById('player').open"); };

  // --- the FIRST film of a visit never answers. No earlier film has left its
  // handlers on the element, and play() never settles, so the stall watch has to
  // be armed before it.
  await open("slow");
  await ev("document.getElementById('playlist-play').click()");
  for (let i = 0; i < 240 && waiting.length < 2; i++) await sleep(125);
  check("a visit's first film is reset while it waits", waiting.length >= 2, `${waiting.length} request(s)`);
  // A slow storage node must get to answer: each reset waits longer than the last.
  const second = Date.now();
  for (let i = 0; i < 400 && waiting.length < 3; i++) await sleep(125);
  const gap = Date.now() - second;
  check("…and the next reset waits longer", waiting.length >= 3 && gap >= 20000, `${waiting.length} request(s), ${gap} ms`);
  await ev("window.AWPlayer.close()");
  await until("!document.getElementById('player').open");
  waiting.length = 0;
  await leftAt12();

  // --- the fixture can seek: a film left 12 s in resumes there
  await open("loads");
  await play();
  check("a film that loads resumes where it was left", await playing(title[R]) && (await now()) >= 12, `at ${(await now())?.toFixed?.(1)} s`);
  await closePlayer();

  // --- the viewer gives up on a film that is slow to load, and plays another
  await open("slow");
  await play();
  await until(`document.getElementById('player').open && document.getElementById('player-title').textContent === ${JSON.stringify(title[A])}`);
  await sleep(1200);
  check("the first film is open and has not loaded", (await ev("document.getElementById('video').readyState")) === 0, await nowTitle());
  await closePlayer();
  await open("next");
  await play();
  check("the next film plays", await playing(title[B]), await nowTitle());
  let t = await now();
  check("it starts at its beginning, not where the other film was left", t < 6, `at ${t?.toFixed?.(1)} s`);
  await sleep(600);
  await closePlayer();
  let saved = (await progress()).find((p) => p.id === B);
  check("and the place saved for it is its own", saved?.position < 6, JSON.stringify(saved));
  const kept = (await progress()).find((p) => p.id === A);
  check("the film that never loaded keeps its place", kept?.position === 12, JSON.stringify(kept));

  // --- a list's title the server refuses hands on to the next one
  await leftAt12();
  await open("refused");
  await play();
  check("the title after a refused one plays", await playing(title[B]), await nowTitle());
  t = await now();
  check("it starts at its beginning too", t < 6, `at ${t?.toFixed?.(1)} s`);
  await closePlayer();

  // --- a film slower than the stall timer: the player nudges it, then resets it,
  // all before any metadata. The place it was left at has to survive both.
  await leftAt12();
  await open("slow");
  waiting.length = 0;
  await play();
  // Waited for, not slept: the stall timers take 8 s at best and 14 s after a recent seek.
  for (let i = 0; i < 240 && waiting.length < 2; i++) await sleep(125);
  check("a slow film is reset while it waits", waiting.length >= 2, `${waiting.length} request(s)`);
  held.delete(A);
  for (const w of waiting.splice(0)) answer(...w);      // the abandoned request's answer goes nowhere
  check("the slow film plays at last", await playing(title[A]), await nowTitle());
  t = await now();
  check("and resumes where it was left", t >= 12, `at ${t?.toFixed?.(1)} s`);
  await closePlayer();

  // CloudKit refuses this origin's token on any local run; it has nothing to do with playing.
  const real = errors.filter((e) => !/cdn\.apple-cloudkit\.com/.test(e));
  check("no script error anywhere in the run", real.length === 0, real.slice(0, 3).join(" / "));
} finally {
  clearTimeout(deadline);
  chrome.kill("SIGKILL");
  server.kill();
  await sleep(300);
  rmSync(tmp, { recursive: true, force: true });
}
console.log(failures ? `${failures} FAILED` : "all passed");
process.exit(failures ? 1 : 0);
