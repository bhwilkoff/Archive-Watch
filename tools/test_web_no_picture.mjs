// A copy whose picture this browser cannot decode (sound over black) says so
// or moves to another H.264 copy (WEB-DESIGN §4.4d, 2026-09-26). Runs the
// SHIPPED watch.js in headless Chrome. Control: an H.264 film plays with a
// picture and no message.
//
// Both films are clips made here: asking archive.org for them measured its
// network, and a slow answer failed the run with nothing wrong on the page.
//   node tools/test_web_no_picture.mjs [siteRoot]
import { launchChrome, serve } from "./webtest.mjs";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const SITE = process.argv[2] || await serve();
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let failures = 0;
const check = (label, ok, detail = "") => {
  console.log(`${ok ? "PASS" : "FAIL"} ${label}${detail ? ` — ${detail}` : ""}`);
  if (!ok) failures++;
};
// Two seconds of picture and tone. MPEG-4 Part 2 is what Chrome cannot draw
// while it still plays the AAC beside it, as with the uploads this is about.
const tmp = mkdtempSync(join(tmpdir(), "aw-nopic-"));
const clip = (name, codec) => {
  execFileSync("ffmpeg", ["-v", "error", "-f", "lavfi", "-i", "testsrc=size=160x90:rate=10:duration=2",
    "-f", "lavfi", "-i", "sine=duration=2", "-c:v", codec, "-pix_fmt", "yuv420p", "-c:a", "aac",
    "-movflags", "+faststart", join(tmp, name)]);
  return readFileSync(join(tmp, name));
};
const h264 = clip("h264.mp4", "libx264"), part2 = clip("part2.mp4", "mpeg4");
rmSync(tmp, { recursive: true, force: true });
const { port: PORT } = await launchChrome(["--autoplay-policy=no-user-gesture-required"]);
try {
  let target;
  for (let i = 0; i < 80 && !target; i++) {
    await sleep(250);
    try { target = (await fetch(`http://127.0.0.1:${PORT}/json/list`).then((r) => r.json())).find((x) => x.type === "page"); } catch {}
  }
  const ws = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((res, rej) => { ws.onopen = res; ws.onerror = rej; });
  let n = 0; const pending = new Map();
  const cdp = (method, params = {}) => new Promise((res) => { const k = ++n; pending.set(k, res); ws.send(JSON.stringify({ id: k, method, params })); });
  // archive.org, answered here. No file list, so there is no other copy to move to.
  const answer = ({ requestId, request: { url, headers } }) => {
    const cors = [{ name: "Access-Control-Allow-Origin", value: "*" }];
    const reply = (code, type, body, more = []) => cdp("Fetch.fulfillRequest", { requestId, responseCode: code,
      responseHeaders: [...cors, { name: "Content-Type", value: type }, ...more], body: body.toString("base64") });
    if (/archive\.org\/metadata\//.test(url)) return reply(200, "application/json", Buffer.from('{"files":[]}'));
    if (!/archive\.org\/download\/.*\.mp4/i.test(url)) return cdp("Fetch.failRequest", { requestId, errorReason: "BlockedByClient" });
    const file = url.includes("Silver_Fleet_The") ? part2 : h264;
    const want = /bytes=(\d+)-(\d*)/.exec(headers.Range || headers.range || "");
    const from = want ? Number(want[1]) : 0;
    const to = want && want[2] ? Math.min(Number(want[2]), file.length - 1) : file.length - 1;
    return reply(want ? 206 : 200, "video/mp4", file.subarray(from, to + 1), [{ name: "Accept-Ranges", value: "bytes" },
      ...(want ? [{ name: "Content-Range", value: `bytes ${from}-${to}/${file.length}` }] : [])]);
  };
  ws.onmessage = (e) => {
    const m = JSON.parse(e.data);
    if (m.method === "Fetch.requestPaused") answer(m.params);
    if (m.id && pending.has(m.id)) { pending.get(m.id)(m.result); pending.delete(m.id); }
  };
  const evaluate = async (x) => (await cdp("Runtime.evaluate", { expression: x, returnByValue: true }))?.result?.value;
  const STATE = `(() => { const v = document.getElementById('video'); const e = document.getElementById('player-error');
    return { w: v.videoWidth, ready: v.readyState, src: v.currentSrc, err: e.hidden ? '' : e.textContent }; })()`;
  await cdp("Fetch.enable", { patterns: [{ urlPattern: "*archive.org/*" }] });
  async function play(id) {
    await cdp("Page.navigate", { url: `${SITE}#/item/${id}` });
    for (let i = 0; i < 60; i++) { await sleep(500); if (await evaluate("!!document.getElementById('item-play') && document.getElementById('details-title')?.textContent !== ''")) break; }
    await sleep(1500);
    await evaluate("document.getElementById('item-play').click()");
    let s;
    for (let i = 0; i < 60; i++) { await sleep(500); s = await evaluate(STATE); if (s.err || s.w > 0) break; }
    return s;
  }
  let s = await play("TheGeneral720p1926");
  check("control: an H.264 film has a picture and no message", s.w > 0 && !s.err, JSON.stringify(s));
  s = await play("Silver_Fleet_The");
  check("an undecodable picture says so", /picture doesn't play in this browser/.test(s.err), JSON.stringify(s));
} catch (e) { console.log("FAIL", e.message); failures++; }
console.log(failures === 0 ? "PASS web no picture" : `FAILED (${failures})`);
process.exit(failures ? 1 : 0);
