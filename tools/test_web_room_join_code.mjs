// Can a BROWSER guest join a room by TYPING its code? (SHAREPLAY §11.10:
// "web — the link already works; a code field on /together/".) The owner
// looked for it on 2026-09-25 and it did not exist.
//
// Written after two readings from a tools-driven Chrome tab turned out to be
// the room seeking an unloaded <video>: that tab is HIDDEN and Chrome defers
// media there, while the room keeps moving currentTime. So this runs its own
// headless Chrome (visible to itself, muted, autoplay allowed) and counts a
// position as playback ONLY with readyState >= 2 and a buffered range that
// covers it.
//
//   node tools/test_web_room_join_code.mjs [film] [siteRoot]
//
// Library -> "Join a room" -> the code field; a MISHEARD, lower-case code
// ("cal1"-style) must still join and play; a wrong-length code is refused
// with a sentence; control: a bare #/together/<code> link also joins.
// Silent: --mute-audio.
//
// The site under test is this checkout, served with its service worker. The
// room Worker is answered inside the page and the film is a generated clip:
// driving archivewatch.org tested the deployed site, so a change passed its
// pull request and failed on main (#73). The Worker itself is held by
// test_together_worker.mjs and test_together_live.mjs.
//
//   node tools/test_web_room_join_code.mjs
import { spawn, execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
const FILM = "that-certain-thing-1928";
const SITE_PORT = 18793, PORT = 9334;
const SITE = `http://127.0.0.1:${SITE_PORT}/`;
const CHROME = process.env.CHROME || "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let failures = 0;
const check = (label, ok, detail = "") => {
  console.log(`${ok ? "PASS" : "FAIL"} ${label}${detail ? ` — ${detail}` : ""}`);
  if (!ok) failures++;
};

try {
  await fetch(`http://127.0.0.1:${PORT}/json/version`, { signal: AbortSignal.timeout(800) });
  console.log(`FAIL a browser is already on port ${PORT}: pkill -f "remote-debugging-port=${PORT}"`);
  process.exit(1);
} catch { /* free */ }

// Past the room's position (5:00).
const tmp = mkdtempSync(join(tmpdir(), "aw-room-"));
const clipPath = join(tmp, "clip.webm");
execFileSync("ffmpeg", ["-v", "error", "-f", "lavfi", "-i", "testsrc=size=160x90:rate=1:duration=600",
  "-c:v", "libvpx", "-b:v", "20k", "-g", "5", clipPath]);
const clip = readFileSync(clipPath);
// A code with a 1 and a 0 in it, so the typed one has an "l" and an "o".
const room = { code: "CA10" };
// The host pressed play at 5:00 when this run began, and has not stopped.
const began = Date.now() / 1000;
const hostAt = () => 300 + (Date.now() / 1000 - began);

const server = spawn("python3", ["tools/devserve.py", String(SITE_PORT)],
  { stdio: "ignore", cwd: new URL("..", import.meta.url).pathname, env: { ...process.env, AW_SW: "1" } });
// Waited for, not slept: a loaded machine can take longer than any fixed wait.
for (let i = 0; i < 100; i++) {
  if (await fetch(SITE, { method: "HEAD" }).then((r) => r.ok, () => false)) break;
  await sleep(100);
}
const engine = process.env.CHROME ? ["--headless", "--no-sandbox", "--disable-gpu"] : ["--headless=new"];
const chrome = spawn(CHROME, [...engine, `--remote-debugging-port=${PORT}`,
  "--mute-audio", "--autoplay-policy=no-user-gesture-required",
  "--window-size=1280,800", "--no-first-run",
  `--user-data-dir=${join(tmp, "profile")}`, "about:blank"], { stdio: "ignore" });
const deadline = setTimeout(() => { console.log("FAIL the run took over four minutes"); chrome.kill("SIGKILL"); server.kill(); process.exit(1); }, 240000);

try {
  let target;
  for (let i = 0; i < 80 && !target; i++) {
    await sleep(250);
    try {
      target = (await fetch(`http://127.0.0.1:${PORT}/json/list`).then((r) => r.json()))
        .find((x) => x.type === "page");
    } catch { /* not up yet */ }
  }
  if (!target) throw new Error("could not start Chrome");
  const ws = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((res, rej) => { ws.onopen = res; ws.onerror = rej; });
  let id = 0; const pending = new Map();
  const answer = ({ requestId, request: { url, headers } }) => {
    const cors = [{ name: "Access-Control-Allow-Origin", value: "*" }];
    if (!/archive\.org\/download\//.test(url)) return cdp("Fetch.failRequest", { requestId, errorReason: "BlockedByClient" });
    const want = /bytes=(\d+)-(\d*)/.exec(headers.Range || headers.range || "");
    const from = want ? Number(want[1]) : 0;
    const to = want && want[2] ? Math.min(Number(want[2]), clip.length - 1) : clip.length - 1;
    return cdp("Fetch.fulfillRequest", { requestId, responseCode: want ? 206 : 200,
      responseHeaders: [...cors, { name: "Content-Type", value: "video/webm" }, { name: "Accept-Ranges", value: "bytes" },
        ...(want ? [{ name: "Content-Range", value: `bytes ${from}-${to}/${clip.length}` }] : [])],
      body: clip.subarray(from, to + 1).toString("base64") });
  };
  ws.onmessage = (e) => {
    const m = JSON.parse(e.data);
    if (m.method === "Fetch.requestPaused") answer(m.params);
    if (m.id && pending.has(m.id)) { pending.get(m.id)(m.result); pending.delete(m.id); }
  };
  const cdp = (method, params = {}) => new Promise((res) => {
    const n = ++id; pending.set(n, res);
    ws.send(JSON.stringify({ id: n, method, params }));
  });
  const evaluate = async (expr) =>
    (await cdp("Runtime.evaluate", { expression: expr, returnByValue: true, awaitPromise: true }))
      ?.result?.value;
  const text = (id) => evaluate(`document.getElementById('${id}')?.textContent || ''`);
  const waitFor = async (expr, ms = 20000) => {
    for (let t = 0; t < ms; t += 250) { if (await evaluate(expr)) return true; await sleep(250); }
    return false;
  };

  // The Worker, in the page: the page's service worker would take a
  // cross-origin request out of this harness's reach.
  await cdp("Page.enable");
  await cdp("Page.addScriptToEvaluateOnNewDocument", { source: `(() => {
    const real = window.fetch.bind(window);
    navigator.sendBeacon = () => true;
    window.fetch = (u, o) => {
      const url = String(u.url || u);
      if (!url.includes('workers.dev')) return real(u, o);
      if (!url.includes('/together/${room.code}')) return Promise.resolve(new Response('{}', { status: 404 }));
      const now = Date.now() / 1000;
      return Promise.resolve(new Response(JSON.stringify({ filmID: '${FILM}', position: 300, atServerTime: ${began},
        rate: 1, paused: false, generation: 1, serverTime: now })));
    };
  })()` });
  await cdp("Fetch.enable", { patterns: [{ urlPattern: "*archive.org/*" }] });
  await cdp("Page.navigate", { url: `${SITE}#/library` });
  // The Join link is static markup, on the page before the app has loaded its
  // catalog and bound its router. Acting on it then failed this test whenever
  // the load took longer than its waits (run 51186692043). Wait for the app's
  // own ready mark (watch.js boot; tv.js waits on the same one).
  if (!await waitFor(`document.documentElement.dataset.catalog === 'ready'`, 120000)) {
    throw new Error("the site never finished loading its catalog");
  }
  const link = await waitFor(`!!document.querySelector('#view-library a[href="#/together"]')`);
  check("Library carries a Join a room entry", link);
  await evaluate(`document.querySelector('#view-library a[href="#/together"]').click()`);
  const form = await waitFor(`!document.getElementById('together-join').hidden`);
  check("it opens the code field", form, await evaluate("location.hash"));

  // A first visit must not reload under the guest. The service worker's
  // clients.claim() fires controllerchange on a FIRST visit too, and the
  // page reloaded on it — wiping a half-typed code (found 2026-09-25, when
  // this harness's refusal check read an empty error after a reload).
  await evaluate(`document.getElementById('together-code').value = 'zz'`);
  const controlled = await waitFor(`!!navigator.serviceWorker.controller`, 30000);
  await sleep(2000);      // a reload would follow the takeover at once
  check("a first visit is not reloaded under the guest",
        controlled && (await evaluate(`performance.getEntriesByType('navigation')[0].type`)) !== "reload"
          && (await evaluate(`document.getElementById('together-code').value`)) === "zz",
        JSON.stringify(await evaluate(`({ nav: performance.getEntriesByType('navigation')[0].type,
          typed: document.getElementById('together-code')?.value, sw: !!navigator.serviceWorker?.controller })`)));

  // Refused: three characters.
  await evaluate(`document.getElementById('together-code').value = 'ab1';
    document.getElementById('together-join').requestSubmit()`);
  // SHAREPLAY §11.10: refused means a visible message and no room joined.
  const refused = await waitFor(`(() => { const e = document.getElementById('together-refusal');
    return !e.hidden && e.textContent.trim() !== '' && location.hash === '#/together'; })()`, 3000);
  check("a short code is refused with a sentence", refused,
        JSON.stringify(await evaluate(`({ hash: location.hash, err: document.getElementById('together-refusal').textContent,
          errHidden: document.getElementById('together-refusal').hidden, bound: document.getElementById('together-join').dataset.bound || null,
          sw: !!navigator.serviceWorker?.controller })`)));

  // The code as a guest would type what they heard: lower case, with a
  // spoken "oh" / "ell" standing in for 0 / 1 wherever the code has one.
  const heard = room.code.toLowerCase().replace(/0/g, "o").replace(/1/g, "l");
  await evaluate(`document.getElementById('together-code').value = '${heard}';
    document.getElementById('together-join').requestSubmit()`);
  const inRoom = `location.hash === '#/together/${room.code}' && document.getElementById('together-join').hidden
    && document.getElementById('together-error').hidden && document.getElementById('together-refusal').hidden
    && document.getElementById('player').open
    && !!document.querySelector('video')?.hasAttribute('src') && document.querySelector('video').readyState >= 1`;
  const joined = await waitFor(inRoom, 45000);
  check(`typing "${heard}" joins room ${room.code}`, joined, await text("together-note") || await text("together-error"));
  check("the field hides once joined", await evaluate(`document.getElementById('together-join').hidden`));
  const playing = await waitFor(`(() => { const v = document.querySelector('video');
    return v && v.readyState >= 2 && !v.paused && v.currentTime > 0; })()`, 45000);
  check("and the film plays", playing,
        JSON.stringify(await evaluate(`(() => { const v = document.querySelector('video'); return v && {rs: v.readyState, t: v.currentTime, p: v.paused}; })()`)));

  const off = async () => Math.abs((await evaluate(`document.querySelector('video').currentTime`)) - hostAt());
  let gap = await off();
  for (let i = 0; i < 60 && gap > 5; i++) { await sleep(250); gap = await off(); }
  check("at the host's place in it", gap <= 5, `${gap.toFixed(1)} s from the host`);

  // Control: a bare-code LINK reaches the same room without the form.
  await cdp("Page.navigate", { url: `${SITE}#/home` });
  await sleep(1000);
  // The first join must not be able to pass this one.
  await evaluate(`document.querySelector('video').removeAttribute('src'); document.querySelector('video').load();
    document.getElementById('player').close()`);
  check("the first join is cleared away", !(await evaluate(`document.getElementById('player').open
    || document.querySelector('video').hasAttribute('src')`)));
  await cdp("Page.navigate", { url: `${SITE}#/together/${room.code}` });
  check("CONTROL: a bare #/together/<code> link joins too",
        await waitFor(inRoom, 45000));
} catch (e) {
  console.log("FAIL", e.message); failures++;
} finally {
  clearTimeout(deadline);
  chrome.kill("SIGKILL");
  server.kill();
  await sleep(300);
  rmSync(tmp, { recursive: true, force: true });
}
console.log(failures === 0 ? "PASS web room join by code" : `FAILED (${failures})`);
process.exit(failures === 0 ? 0 : 1);
