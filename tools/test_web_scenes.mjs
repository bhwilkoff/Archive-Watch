// Scenes on web Detail (WEB-DESIGN §4.4e): archive.org's own frames of the
// copy that will play; a frame starts the film at its second. archive.org is
// answered here (the file list and a generated clip with byte ranges; the frame
// pictures are refused, only their addresses are read), so the test measures the page and not somebody else's network.
//   node tools/test_web_scenes.mjs
import { spawn, execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
const SITE_PORT = 18769, PORT = 9337;
const SITE = `http://127.0.0.1:${SITE_PORT}/`;
const CHROME = process.env.CHROME || "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let failures = 0;
const check = (l, ok, d = "") => { console.log(`${ok ? "PASS" : "FAIL"} ${l}${d ? ` — ${d}` : ""}`); if (!ok) failures++; };

// Longer than the last frame (30:00), one frame a second, so any scene can be sought to.
const tmp = mkdtempSync(join(tmpdir(), "aw-scenes-"));
const clipPath = join(tmp, "clip.webm");
execFileSync("ffmpeg", ["-v", "error", "-f", "lavfi", "-i", "testsrc=size=160x90:rate=1:duration=1900",
  "-c:v", "libvpx", "-b:v", "20k", "-g", "5", clipPath]);
const clip = readFileSync(clipPath);

const server = spawn("python3", ["tools/devserve.py", String(SITE_PORT)],
  { stdio: "ignore", cwd: new URL("..", import.meta.url).pathname });
// Waited for, not slept: a loaded machine can take longer than any fixed wait.
for (let i = 0; i < 100; i++) {
  if (await fetch(SITE, { method: "HEAD" }).then((r) => r.ok, () => false)) break;
  await sleep(100);
}
const engine = process.env.CHROME ? ["--headless", "--no-sandbox", "--disable-gpu"] : ["--headless=new"];
const chrome = spawn(CHROME, [...engine, `--remote-debugging-port=${PORT}`, "--mute-audio",
  "--autoplay-policy=no-user-gesture-required", "--no-first-run",
  `--user-data-dir=${join(tmp, "profile")}`, "about:blank"], { stdio: "ignore" });
const deadline = setTimeout(() => { console.log("FAIL the run took over three minutes"); chrome.kill("SIGKILL"); server.kill(); process.exit(1); }, 180000);
try {
  let target;
  for (let i = 0; i < 80 && !target; i++) { await sleep(250);
    try { target = (await fetch(`http://127.0.0.1:${PORT}/json/list`).then((r) => r.json())).find((x) => x.type === "page"); } catch {} }
  const ws = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((res, rej) => { ws.onopen = res; ws.onerror = rej; });
  let n = 0; const pending = new Map();
  const cors = [{ name: "Access-Control-Allow-Origin", value: "*" }];
  // Which copy archive.org's frames were cut from varies by item and changes
  // under us (The General's item became an alias), so the file list is fixed.
  // Two other files' frames are in it and must not be drawn.
  const frame = (t, original) => ({ name: `suddenly.thumbs/suddenly_${String(t).padStart(6, "0")}.jpg`, format: "Thumbnail", original });
  const files = [...Array.from({ length: 30 }, (_, k) => frame(60 * (k + 1), "suddenly.mp4")),
    frame(15, "suddenly.mp4"), frame(45, "suddenly.mpeg")];
  const answer = ({ requestId, request: { url, headers } }) => {
    const reply = (responseCode, type, body, more = []) => cdp("Fetch.fulfillRequest", { requestId, responseCode,
      responseHeaders: [...cors, { name: "Content-Type", value: type }, ...more], body: body.toString("base64") });
    if (/archive\.org\/metadata\//.test(url)) return reply(200, "application/json",
      Buffer.from(JSON.stringify({ metadata: { identifier: "suddenly" }, files })));
    if (/archive\.org\/download\/suddenly\/suddenly\.mp4$/.test(url)) {
      const want = /bytes=(\d+)-(\d*)/.exec(headers.Range || headers.range || "");
      const from = want ? Number(want[1]) : 0;
      const to = want && want[2] ? Math.min(Number(want[2]), clip.length - 1) : clip.length - 1;
      return reply(want ? 206 : 200, "video/webm", clip.subarray(from, to + 1), [{ name: "Accept-Ranges", value: "bytes" },
        ...(want ? [{ name: "Content-Range", value: `bytes ${from}-${to}/${clip.length}` }] : [])]);
    }
    return cdp("Fetch.failRequest", { requestId, errorReason: "BlockedByClient" });
  };
  ws.onmessage = (e) => { const m = JSON.parse(e.data);
    if (m.method === "Fetch.requestPaused") answer(m.params);
    if (m.id && pending.has(m.id)) { pending.get(m.id)(m.result); pending.delete(m.id); } };
  const cdp = (method, params = {}) => new Promise((res) => { const k = ++n; pending.set(k, res); ws.send(JSON.stringify({ id: k, method, params })); });
  const ev = async (x) => (await cdp("Runtime.evaluate", { expression: x, returnByValue: true }))?.result?.value;
  await cdp("Page.enable");
  await cdp("Fetch.enable", { patterns: [{ urlPattern: "*archive.org/*" }, { urlPattern: "*workers.dev*" }] });
  await cdp("Page.navigate", { url: `${SITE}#/item/suddenly` });
  let s;
  for (let i = 0; i < 120; i++) { await sleep(250);
    s = await ev(`(() => { const r = document.getElementById('item-scenes'); const b = [...document.querySelectorAll('#item-scenes-row .scene')];
      return { shown: !!r && !r.hidden, n: b.length, labels: b.map(x => x.textContent), src: b[0]?.querySelector('img').src }; })()`);
    if (s.shown) break; }
  check("Scenes shows up to 12 frames", s.shown && s.n === 12 && s.labels[0] === "1:00", JSON.stringify(s).slice(0, 300));
  check("frames are the playing copy's own", /suddenly\.thumbs\/suddenly_\d{6}\.jpg$/.test(s.src || ""), s.src);
  if (s.shown) {
    const label = s.labels[3];
    const want = label.split(":").map(Number).reduce((a, b) => a * 60 + b, 0);
    await ev("document.querySelectorAll('#item-scenes-row .scene')[3].click()");
    let t = 0;
    for (let i = 0; i < 120; i++) { await sleep(250); t = await ev("document.getElementById('video').currentTime"); if (t >= want) break; }
    check(`a frame starts the film at its second (${label})`, t >= want && t < want + 20, `currentTime=${t}`);
  }
} catch (e) { console.log("FAIL", e.message); failures++; }
finally {
  clearTimeout(deadline);
  chrome.kill("SIGKILL");
  server.kill();
  await sleep(300);
  rmSync(tmp, { recursive: true, force: true });
}
console.log(failures === 0 ? "PASS web scenes" : `FAILED (${failures})`);
process.exit(failures ? 1 : 0);
