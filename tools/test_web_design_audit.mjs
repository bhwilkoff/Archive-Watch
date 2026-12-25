// The design audit of 2026-12-24, held as behavior in the real viewer: what a
// person presses, and what the page then shows. Network off the machine is
// answered here, so nothing leaves it.
//   node tools/test_web_design_audit.mjs [name ...]   only the named checks
//   SHOTS=/some/dir    saves what the viewer sees
//   REAL_IMAGES=1      lets poster hosts through (screenshots)
//   ROOT=/other/tree   serves another checkout (to see a check fail)
import { spawn, execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, readFileSync, writeFileSync, rmSync, readdirSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const HERE = new URL("..", import.meta.url).pathname;
const ROOT = process.env.ROOT || HERE;
const HTTP = 18779, PORT = 9347;
const SITE = `http://127.0.0.1:${HTTP}/`;
const CHROME = process.env.CHROME || "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const SHOTS = process.env.SHOTS || "";
const ONLY = process.argv.slice(2);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let failures = 0;
const check = (label, ok, detail = "") => {
  console.log(`${ok ? "PASS" : "FAIL"} ${label}${detail !== "" ? ` — ${detail}` : ""}`);
  if (!ok) failures++;
};

const index = JSON.parse(readFileSync(join(ROOT, "catalog-index.json"), "utf8"));
const rows = index.items;
const merged = (() => {
  const a = JSON.parse(readFileSync(join(ROOT, "aliases.json"), "utf8"));
  const ids = new Set(rows.map((r) => r[0]));
  return Object.values(a.aliases || a).find((t) => ids.has(t) && !t.startsWith("series:"));
})();

const tmp = mkdtempSync(join(tmpdir(), "aw-design-"));
if (SHOTS) mkdirSync(SHOTS, { recursive: true });
execFileSync("ffmpeg", ["-v", "error", "-f", "lavfi", "-i", "testsrc=size=320x180:rate=10:duration=60",
  "-c:v", "libvpx", "-b:v", "100k", join(tmp, "clip.webm")]);
execFileSync("ffmpeg", ["-v", "error", "-f", "lavfi", "-i", "color=c=0x445566:size=342x513",
  "-frames:v", "1", join(tmp, "poster.png")]);
const clip = readFileSync(join(tmp, "clip.webm")).toString("base64");
const poster = readFileSync(join(tmp, "poster.png")).toString("base64");

const server = spawn("python3", [join(HERE, "tools/devserve.py"), String(HTTP)], { stdio: "ignore", cwd: ROOT });
const chrome = spawn(CHROME, ["--headless=new", ...(process.env.CHROME ? ["--no-sandbox"] : []), "--disable-gpu",
  `--remote-debugging-port=${PORT}`, "--mute-audio", "--no-first-run",
  "--autoplay-policy=no-user-gesture-required",
  // A mouse: a headless Linux runner reports no pointer, so hover rules stay off.
  "--blink-settings=primaryHoverType=2,availableHoverTypes=2,primaryPointerType=4,availablePointerTypes=4",
  `--user-data-dir=${join(tmp, "profile")}`, "about:blank"],
  { stdio: "ignore" });
const hardStop = setTimeout(() => { console.log("FAIL the run passed its 280 s deadline"); cleanup(); process.exit(1); }, 280000);
function cleanup() {
  chrome.kill("SIGKILL");
  server.kill();
  try { rmSync(tmp, { recursive: true, force: true }); } catch { /* the profile is still closing */ }
}

try {
  let target;
  for (let i = 0; i < 100 && !target; i++) {
    await sleep(200);
    try { target = (await fetch(`http://127.0.0.1:${PORT}/json/list`).then((r) => r.json())).find((x) => x.type === "page"); } catch { /* starting */ }
  }
  const ws = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((res, rej) => { ws.onopen = res; ws.onerror = rej; });
  let n = 0;
  const pending = new Map();
  const errors = [];
  const cdp = (method, params = {}) => new Promise((res) => {
    const id = ++n; pending.set(id, res); ws.send(JSON.stringify({ id, method, params }));
  });

  // What the network does for one check. Each entry: [pattern, how].
  let net = [];
  let noPictures = false;    // every poster host down
  const cors = [{ name: "Access-Control-Allow-Origin", value: "*" },
    { name: "Access-Control-Allow-Headers", value: "*" }];
  const fulfill = (requestId, code, type, body) => cdp("Fetch.fulfillRequest", {
    requestId, responseCode: code,
    responseHeaders: [...cors, { name: "Content-Type", value: type }], body });
  const answer = async (p) => {
    const { requestId, request: { url }, resourceType } = p;
    const rule = net.find(([re]) => re.test(url));
    if (rule) {
      const how = rule[1];
      if (how === "fail") return cdp("Fetch.failRequest", { requestId, errorReason: "ConnectionFailed" });
      if (how === "hang") return;
      if (how.delay) { await sleep(how.delay); if (!how.json) return cdp("Fetch.continueRequest", { requestId }); }
      return fulfill(requestId, how.code || 200, "application/json",
        Buffer.from(JSON.stringify(how.json ?? {})).toString("base64"));
    }
    if (url.startsWith(SITE)) return cdp("Fetch.continueRequest", { requestId });
    if (noPictures && resourceType === "Image") return cdp("Fetch.failRequest", { requestId, errorReason: "ConnectionFailed" });
    if (/archive\.org\/download\//.test(url)) return fulfill(requestId, 200, "video/webm", clip);
    if (/archive\.org\/metadata\//.test(url)) return fulfill(requestId, 200, "application/json", Buffer.from("{}").toString("base64"));
    if (resourceType === "Image") {
      return process.env.REAL_IMAGES ? cdp("Fetch.continueRequest", { requestId }) : fulfill(requestId, 200, "image/png", poster);
    }
    return cdp("Fetch.failRequest", { requestId, errorReason: "BlockedByClient" });
  };
  ws.onmessage = (e) => {
    const m = JSON.parse(e.data);
    if (m.method === "Fetch.requestPaused") answer(m.params);
    if (m.method === "Runtime.exceptionThrown") errors.push(m.params.exceptionDetails?.exception?.description || m.params.exceptionDetails?.text);
    if (m.method === "Page.javascriptDialogOpening") cdp("Page.handleJavaScriptDialog", { accept: true });
    if (m.id && pending.has(m.id)) { pending.get(m.id)(m.result); pending.delete(m.id); }
  };
  await cdp("Runtime.enable");
  await cdp("Page.enable");
  await cdp("Network.enable");
  await cdp("Network.setCacheDisabled", { cacheDisabled: true });
  await cdp("Fetch.enable", { patterns: [{ urlPattern: "*" }] });

  const ev = async (expression) => {
    const r = await cdp("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true });
    if (r?.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description || "evaluate failed");
    return r?.result?.value;
  };
  const until = async (expression, ms = 10000) => {
    for (const end = Date.now() + ms; Date.now() < end; await sleep(100)) {
      const v = await ev(expression).catch(() => false);
      if (v) return v;
    }
    return false;
  };
  const size = (width, height = width < 700 ? 844 : 900) =>
    cdp("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: 1, mobile: false });
  /** A fresh visit: nothing stored, the catalog loaded. */
  const open = async (hash, { width = 390, rules = [], keep = false } = {}) => {
    net = rules;
    await cdp("Page.navigate", { url: "about:blank" });
    if (!keep) await cdp("Storage.clearDataForOrigin", { origin: SITE.slice(0, -1), storageTypes: "all" });
    await size(width);
    await cdp("Page.navigate", { url: SITE + hash });
    await until("document.documentElement.dataset.catalog === 'ready'", 20000);
    await sleep(500);
  };
  const go = async (hash) => { await ev(`location.hash = ${JSON.stringify(hash)}`); await sleep(500); };
  const shot = async (name) => {
    if (!SHOTS) return;
    const r = await cdp("Page.captureScreenshot", { format: "jpeg", quality: 70 });
    writeFileSync(join(SHOTS, `${name}.jpg`), Buffer.from(r.data, "base64"));
  };
  const open_ = (id) => ev(`document.getElementById('${id}').open`);
  const inView = (sel) => `(() => { const e = document.querySelector(${JSON.stringify(sel)}); if (!e) return false;
    const r = e.getBoundingClientRect(); return r.width > 0 && r.left >= 0 && r.right <= innerWidth && r.top >= 0 && r.bottom <= innerHeight; })()`;

  const checks = {
    async buttons() {
      const html = readFileSync(join(ROOT, "index.html"), "utf8");
      const js = ["watch.js", "tv.js", "cast-sender.js", ...readdirSync(join(ROOT, "js")).map((f) => `js/${f}`)]
        .map((f) => readFileSync(join(ROOT, f), "utf8")).join("\n");
      const ids = [...html.matchAll(/<button[^>]*\sid="([^"]+)"/g)].map((m) => m[1]);
      const dead = ids.filter((id) => !new RegExp(`['"\`#]${id}['"\`]`).test(js));
      check("every button id in index.html is used by a script", ids.length > 10 && !dead.length, dead.join(", "));
      const copy = ["index.html", "watch.js"].map((f) => readFileSync(join(ROOT, f), "utf8")).join("\n");
      check("the website explains no switch with 'Off by default'", !/Off by default/.test(copy.replace(/\/\/.*|\/\*[\s\S]*?\*\/|<!--[\s\S]*?-->/g, "")));
    },
    async party() {
      await open("#/surprise");
      await shot("party-surprise");
      await ev("document.getElementById('party-start').click()");
      const on = await until("document.getElementById('player').open && document.getElementById('video').muted", 8000);
      await shot("party-after-press");
      check("Party Play opens the player, muted", !!on);
      await open("#/surprise", { rules: [[/channel-pools\.json/, { code: 500 }]] });
      await ev("document.getElementById('party-start').click()");
      const msg = await until("/Party Play couldn't load\\./.test(document.getElementById('view-surprise').innerText)", 8000);
      await shot("party-failed");
      check("a Party Play that cannot load says so", !!msg);
      check("…with Try Again, and its own label untouched", await ev("[...document.querySelectorAll('#view-surprise button')].some(b => b.textContent === 'Try Again') && document.getElementById('party-start').textContent === 'Party Play' && !document.getElementById('party-start').disabled"));
    },
    async hero() {
      // The carousel moves on by itself; look at the first slide.
      const first = "document.getElementById('hero-rail').scrollTo({ left: 0, behavior: 'instant' })";
      for (const width of [390, 1440]) {
        await open("#/", { width });
        const height = "document.querySelector('.hero-slide').getBoundingClientRect().height";
        await sleep(800);
        const good = await ev(height);
        await ev(first);
        await shot(`hero-${width}-with-pictures`);
        noPictures = true;
        await open("#/", { width });
        const ph = await until("document.querySelector('.hero-slide .card-ph')", 15000);
        await sleep(500);
        await ev(first);
        await sleep(50);
        await shot(`hero-${width}-no-pictures`);
        const bad = await ev(height);
        check(`${width}: a failed hero picture leaves a card`, !!ph);
        check(`${width}: the title's button stays on screen`, await ev(inView(".hero-slide .hero-cta")));
        check(`${width}: the slide keeps its height`, Math.abs(bad - good) <= good * 0.1, `${Math.round(good)} → ${Math.round(bad)}`);
        noPictures = false;
      }
    },
    async header() {
      const routes = ["", "browse", "search", "channels", "library", "surprise", "cartoons", "collections", "about", "item/his_girl_friday", "together", "feeds"];
      for (const width of [360, 375, 390]) {
        await open("#/", { width });
        const wide = [];
        for (const r of routes) {
          await go(`#/${r}`);
          if (r === "channels") await until("document.querySelector('.epg-row')");
          const over = await ev("document.getElementById('main').scrollWidth - document.getElementById('main').clientWidth");
          if (over > 0) wide.push(`${r || "home"}+${over}`);
          if (r === "channels") await shot(`channels-header-${width}`);
        }
        check(`${width}: no page slides sideways`, !wide.length, wide.join(" "));
      }
    },
    async back() {
      const top = "document.getElementById('main').scrollTop";
      await open("#/browse?type=animation");
      const cards = "document.querySelectorAll('#browse-grid .card').length";
      for (let i = 0; i < 12 && (await ev(cards)) < 420; i++) {
        await ev("document.getElementById('main').scrollTop = 1e7");
        await sleep(300);
      }
      await ev("document.getElementById('main').scrollTop = 16000");
      await sleep(600);
      const before = await ev(top);
      await ev(`[...document.querySelectorAll('#browse-grid .card')].find(c => c.getBoundingClientRect().top > 100).click()`);
      await sleep(1200);
      await ev("history.back()");
      await until(`Math.abs(${top} - ${before}) < 50`, 5000);
      await sleep(500);
      const [after, shown] = [await ev(top), await ev(cards)];
      await shot("back-browse");
      check("Back returns to the same place in Browse", Math.abs(after - before) <= 50 && shown >= 420, `${before} → ${after}, ${shown} cards`);
      check("…with that film's card focused", await ev("!!document.activeElement?.closest('#browse-grid .card')"));
      await go("#/library");
      await go("#/browse?type=animation");
      check("a new visit starts at the top", (await ev(top)) === 0);

      await open("#/search?q=chaplin");
      await until("document.querySelector('#search-filters button')");
      await ev("[...document.querySelectorAll('#search-filters button')].find(b => b.textContent === '1910s').click()");
      await sleep(400);
      const count = "document.querySelectorAll('#search-grid .card').length";
      const total = "document.getElementById('search-count')?.textContent || ''";
      const [c1, t1] = [await ev(count), await ev(total)];
      await ev("document.getElementById('main').scrollTop = 600");
      await sleep(600);
      await ev("[...document.querySelectorAll('#search-grid .card')].find(c => c.getBoundingClientRect().top > 100).click()");
      await sleep(1200);
      await ev("history.back()");
      await sleep(1500);
      const [c2, t2] = [await ev(count), await ev(total)];
      await shot("back-search");
      check("Back keeps the search's filter and results",
        c2 === c1 && t2 === t1 && await ev("[...document.querySelectorAll('#search-filters button')].find(b => b.textContent === '1910s')?.getAttribute('aria-pressed') === 'true'"),
        `${c1} "${t1}" → ${c2} "${t2}"`);
      check("…and its place", Math.abs((await ev(top)) - 600) <= 50, await ev(top));
    },
    async create() {
      await open("#/channels", { width: 1280 });
      await until("document.querySelector('.epg-row')", 15000);
      await ev("document.getElementById('channels-create').click()");
      await until("document.getElementById('channelnew').open");
      await shot("create-channel");
      const pairs = await ev(`(async () => {
        const type = document.getElementById('channelnew-type'), decade = document.getElementById('channelnew-decade');
        const out = [];
        for (const t of [...type.options].map(o => o.value)) {
          type.value = t; type.dispatchEvent(new Event('change'));
          for (const d of [...decade.options].map(o => o.value)) if (t || d) out.push([t, d]);
          type.value = ''; type.dispatchEvent(new Event('change'));
        }
        document.getElementById('channelnew-cancel').click();
        return out;
      })()`);
      const labels = await ev("[...document.querySelectorAll('#channelnew-type option')].map(o => o.textContent.replace(/ \\(.*\\)$/, ''))");
      await go("#/browse"); const chips = await ev("[...document.querySelectorAll('#browse-type-chips button')].map(b => b.textContent)");
      check("Create a Channel names types as Browse does", labels.slice(1).every((l) => chips.includes(l)), labels.join(", "));
      await go("#/channels");
      await until("document.querySelector('.epg-row')");
      const nothing = [];
      let start = await ev("document.querySelectorAll('.epg-row').length");
      // Every pair would draw the guide hundreds of times; each type alone,
      // each decade alone, and every seventh pair stand for them.
      const sample = pairs.filter(([t, d], i) => !t || !d || i % 7 === 0);
      for (const [t, d] of sample) {
        await ev(`(async () => {
          document.getElementById('channels-create').click();
          await new Promise(r => setTimeout(r, 60));
          const type = document.getElementById('channelnew-type'), decade = document.getElementById('channelnew-decade');
          type.value = ${JSON.stringify(t)}; type.dispatchEvent(new Event('change'));
          decade.value = ${JSON.stringify(d)}; decade.dispatchEvent(new Event('change'));
          document.getElementById('channelnew-create').click();
        })()`);
        const added = await until(`document.querySelectorAll('.epg-row').length === ${start + 1}`, 3000);
        if (!added) nothing.push(`${t || "any"}/${d || "any"}`);
        start = await ev("document.querySelectorAll('.epg-row').length");
      }
      check(`every offered choice makes a channel (${sample.length} of ${pairs.length} tried)`, sample.length > 5 && !nothing.length, nothing.join(" "));

      await open("#/channels", { width: 1280 });
      await until("document.querySelector('.epg-row')", 15000);
      await ev(`new Promise((res, rej) => { const o = indexedDB.open(${JSON.stringify("archivewatch")});
        o.onerror = () => rej(o.error); o.onsuccess = () => { const db = o.result;
          const name = [...db.objectStoreNames].find(s => /channel/i.test(s) && !/order/i.test(s));
          const tx = db.transaction(name, 'readwrite');
          tx.objectStore(name).put({ id: 'seeded', name: '1930s silent film', type: 'silent-film', decade: 1930, createdAt: 1 });
          tx.oncomplete = () => { db.close(); res(true); }; }; })`);
      await open("#/channels", { width: 1280, keep: true });
      await until("document.querySelector('.epg-row')", 15000);
      await ev("document.getElementById('channels-arrange').click()");
      await sleep(400);
      await shot("arrange-empty-channel");
      const found = await ev(`[...document.querySelectorAll('#channelorder-list .arrange-row')].find(r => r.textContent.includes('1930s silent film'))?.textContent.includes('Delete')`);
      check("a saved channel with nothing to play can be deleted from Arrange", !!found);
      if (found) {
        await ev(`[...document.querySelectorAll('#channelorder-list .arrange-row')].find(r => r.textContent.includes('1930s silent film')).querySelector('button').click()`);
        check("…and is gone", !!(await until("!document.getElementById('channelorder-list').textContent.includes('1930s silent film')", 5000)));
      }
    },
    async search() {
      const fold = (s) => (s || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
      const war = rows.filter((r) => r[3] !== "commercial" && `${fold(r[1])} ${fold(r[6])} ${fold(r[12])}`.includes("war"));
      await open("#/search?q=war", { rules: [[/people\.json/, { json: {} }]] });
      await until("document.querySelector('#search-filters button')");
      await shot("search-war");
      const text = "document.getElementById('search-count')?.textContent || ''";
      check("search says how many it found", (await ev(text)) === `${war.length.toLocaleString("en-US")} titles`, `${await ev(text)} / ${war.length}`);
      await ev("[...document.querySelectorAll('#search-filters button')].find(b => b.textContent === '1940s').click()");
      await sleep(400);
      const forties = war.filter((r) => Math.floor(r[2] / 10) * 10 === 1940).length;
      await shot("search-war-1940s");
      check("a filter looks at every match", (await ev(text)) === `${forties.toLocaleString("en-US")} titles`, `${await ev(text)} / ${forties}`);
      check("…drawn sixty at a time", (await ev("document.querySelectorAll('#search-grid .card').length")) >= 60);
      const chips = await ev("[...document.querySelectorAll('#search-filters .chips')][0]?.textContent || ''");
      check("search filters use Browse's names", !/Feature film|Silent film|Short film|Ephemeral film/.test(chips), chips);
    },
    async cast() {
      await open("#/search", { rules: [[/people\.json/, { delay: 6000 }]] });
      await ev("const i = document.getElementById('search-input'); i.value = 'chaplin'; i.dispatchEvent(new Event('input'))");
      await sleep(180 + 500);
      await shot("search-cast-loading");
      check("titles show while the cast file is loading", (await ev("document.querySelectorAll('#search-grid .card').length")) > 0);
      check("…with a status", await ev("/Searching cast…/.test(document.getElementById('view-search').innerText)"));
      check("…which goes when it lands", !!(await until("!/Searching cast…/.test(document.getElementById('view-search').innerText)", 9000)));
    },
    async room() {
      const submit = "document.getElementById('together-code').value = 'QZQZ'; document.getElementById('together-join').requestSubmit()";
      const visible = "(() => { const c = document.getElementById('together-code'); return c.getBoundingClientRect().width > 0 && document.activeElement === c && c.value === 'QZQZ'; })()";
      const say = "document.getElementById('view-together').innerText";
      const said = [];
      for (const [name, how] of [["no-room", { code: 404 }], ["offline", "fail"]]) {
        await open("#/together", { rules: [[/\/together\/[A-Z0-9]{4}/, how]] });
        await ev(submit);
        await until(visible + " && !document.getElementById('together-refusal').hidden", 10000);
        await shot(`room-${name}`);
        check(`${name}: the code field stays, filled and focused`, await ev(visible));
        said.push(await ev(say));
      }
      check("a failed connection is not blamed on the code", said[0] !== said[1] && /Couldn't reach the room/.test(said[1]) && /No room with that code/.test(said[0]));
      net = [[/\/together\/[A-Z0-9]{4}\/here/, { json: {} }], [/\/together\/[A-Z0-9]{4}/, { json: { filmID: "his_girl_friday", position: 0, atServerTime: Date.now() / 1000, rate: 1, paused: true, generation: 1, serverTime: Date.now() / 1000 } }]];
      await ev(submit);
      check("a room that answers hides the form and plays", !!(await until("document.getElementById('player').open && document.getElementById('together-join').hidden", 8000)));
      // The control for "stops following" below: a followed room is seen asking.
      const asked = "performance.getEntriesByType('resource').filter(e => /\\/together\\/QZQZ$/.test(e.name)).length";
      await ev("performance.clearResourceTimings()");
      check("a joined room keeps asking where the host is", !!(await until(asked, 12000)));
      await ev("document.getElementById('player-close').click()");
      const rejoin = await until("[...document.querySelectorAll('#view-together button')].some(b => b.textContent === 'Rejoin' && !b.hidden && b.getBoundingClientRect().width > 0)", 8000);
      await shot("room-left");
      check("leaving a live room offers Rejoin", !!rejoin);
      await ev("[...document.querySelectorAll('#view-together button')].find(b => b.textContent === 'Rejoin')?.click()");
      check("…which joins again", !!(await until("document.getElementById('player').open", 8000)));
      // A slow file: the guest leaves while the film is still starting.
      let polls = 0;
      await open("#/together", { rules: [[/archive\.org\/download\//, "hang"], ...net] });
      await ev(submit);
      await until("document.getElementById('player').open", 8000);
      await ev("document.getElementById('player-close').click()");
      check("leaving while the film is still loading offers Rejoin", !!(await until("(() => { const b = document.getElementById('together-rejoin'); return !b.hidden && b.getBoundingClientRect().width > 0; })()", 5000)));
      await ev("performance.clearResourceTimings()");
      await sleep(5000);     // a room still followed asks again within this
      polls = await ev(asked);
      check("…and stops following the room", polls === 0, `${polls} polls`);
      // Gone to another page while the room is still answering: nothing opens.
      await open("#/together", { rules: [[/\/together\/QZQZ$/, { delay: 1500, json: { filmID: "his_girl_friday", position: 0, atServerTime: Date.now() / 1000, rate: 1, paused: true, generation: 1, serverTime: Date.now() / 1000 } }]] });
      await ev(submit);
      await sleep(300);
      await go("#/library");
      await sleep(4000);
      check("leaving the page while joining opens no player", !(await open_("player")));
    },
    async player() {
      await open("#/library");
      await go("#/item/his_girl_friday");
      await until("!document.getElementById('item-play').disabled && !document.getElementById('item-play').hidden");
      await sleep(800);
      await ev("document.getElementById('item-play').click()");
      await until("document.getElementById('video').currentTime > 12", 25000);
      await ev("history.back()");
      await sleep(900);
      await shot("player-back");
      check("Back closes the player and stays on the film", !(await open_("player")) && (await ev("location.hash")) === "#/item/his_girl_friday", await ev("location.hash"));
      check("…with progress saved", await ev(`new Promise(res => { const o = indexedDB.open('archivewatch'); o.onsuccess = () => {
        const db = o.result; const s = [...db.objectStoreNames].find(n => /progress/i.test(n));
        const g = db.transaction(s).objectStore(s).get('his_girl_friday'); g.onsuccess = () => { db.close(); res((g.result?.position || 0) > 5); }; }; })`));
      await ev("history.back()");
      await sleep(900);
      check("a second Back reaches Library", (await ev("location.hash")) === "#/library", await ev("location.hash"));
      await go("#/item/his_girl_friday");
      await sleep(800);
      await ev("document.getElementById('item-play').click()");
      await until("document.getElementById('player').open");
      await ev("document.getElementById('player-close').click()");
      await sleep(600);
      await ev("history.back()");
      await sleep(900);
      check("after the close button, one Back leaves the film", (await ev("location.hash")) === "#/library", await ev("location.hash"));
    },
    async guide() {
      await open("#/channels", { rules: [[/channel-schedule\.json/, { code: 500 }]] });
      await sleep(800);
      await shot("guide-failed");
      const retry = "[...document.querySelectorAll('#view-channels button')].find(b => b.textContent === 'Try Again')";
      check("a guide that fails offers Try Again", !!(await ev(`!!${retry}`)));
      check("…without a programmer's words", await ev("!/HTTP|fetch/i.test(document.getElementById('view-channels').innerText)"));
      await ev("document.getElementById('channels-create').click()");
      await sleep(400);
      check("Create Channel still opens", await open_("channelnew"));
      await ev("document.getElementById('channelnew').close()");
      net = [];
      await ev(`${retry}?.click()`);
      check("Try Again draws the guide", !!(await until("document.querySelector('.epg-row')", 10000)));
    },
    async version() {
      const press = async (how) => {
        await open(`#/item/${encodeURIComponent(merged)}`, { rules: [[/archive\.org\/metadata\//, how]] });
        await until("!document.getElementById('item-version').hidden", 10000);
        await ev("document.getElementById('item-version').click()");
        await sleep(200);
      };
      await press("hang");
      await shot("version-loading");
      check("Choose Version opens at once and says it is loading", await ev("document.getElementById('versionmenu').open && /Loading versions…/.test(document.getElementById('versionmenu').innerText) && /Choose Version/.test(document.getElementById('versionmenu').innerText)"));
      await press("fail");
      await sleep(800);
      await shot("version-failed");
      check("…and Try Again when archive.org cannot be reached", await ev("/Couldn't reach archive\\.org\\./.test(document.getElementById('versionmenu').innerText) && [...document.querySelectorAll('#versionmenu button')].some(b => b.textContent === 'Try Again')"));
    },
    async states() {
      await open("#/item/his_girl_friday", { width: 1280 });
      await sleep(800);
      const at = async (sel) => ev(`(() => { const r = document.querySelector(${JSON.stringify(sel)}).getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2]; })()`);
      const look = (sel) => ev(`(() => { const s = getComputedStyle(document.querySelector(${JSON.stringify(sel)})); const i = document.querySelector(${JSON.stringify(sel)} + ' img, ' + ${JSON.stringify(sel)} + ' .card-ph');
        return [s.backgroundColor, s.transform, s.filter, i ? getComputedStyle(i).filter : ''].join('|'); })()`);
      const mouse = (type, x, y) => cdp("Input.dispatchMouseEvent", { type, x, y, button: type === "mouseMoved" ? "none" : "left", clickCount: 1 });
      const measure = async (name, sel) => {
        await ev(`document.querySelector(${JSON.stringify(sel)}).scrollIntoView({ block: 'center' })`);
        await mouse("mouseMoved", 1, 1); await sleep(250);
        const rest = await look(sel);
        const [x, y] = await at(sel);
        // A view still cross-fading takes no pointer, so the move is repeated.
        let hover = rest;
        for (let i = 0; i < 8 && hover === rest; i++) {
          await mouse("mouseMoved", x + (i % 2), y); await sleep(250);
          hover = await look(sel);
        }
        const cursor = await ev(`getComputedStyle(document.querySelector(${JSON.stringify(sel)})).cursor`);
        await shot(`state-${name}-hover`);
        await mouse("mousePressed", x, y); await sleep(250);
        const press = await look(sel);
        await mouse("mouseMoved", 1, 1);
        await mouse("mouseReleased", 1, 1);
        const differ = new Set([rest, hover, press]).size === 3 && cursor === "pointer";
        check(`${name}: hover and press both look different`, differ, differ ? cursor : [cursor, rest, hover, press].join("  /  "));
      };
      await measure("primary", "#item-play");
      await measure("ghost", "#item-share");
      await go("#/browse"); await measure("chip", "#browse-type-chips button:nth-child(2)");
      await measure("card", "#browse-grid .card");
      await go("#/channels"); await until("document.querySelector('.epg-block')");
      await ev("document.getElementById('epg').scrollLeft += 0");
      await measure("guide-block", ".epg-block.airing");
    },
    async focus() {
      await open("#/browse", { width: 1280 });
      const enter = async () => {
        await cdp("Input.dispatchKeyEvent", { type: "keyDown", key: "Enter", code: "Enter", windowsVirtualKeyCode: 13, text: "\r" });
        await cdp("Input.dispatchKeyEvent", { type: "keyUp", key: "Enter", code: "Enter", windowsVirtualKeyCode: 13 });
        await sleep(700);
      };
      const chip = (host, label) => ev(`[...document.querySelectorAll('${host} button')].find(b => b.textContent === '${label}').focus()`);
      const on = () => ev("document.activeElement.tagName + ' ' + document.activeElement.textContent.slice(0, 20)");
      await chip("#browse-type-chips", "Films"); await enter();
      check("Enter on a Browse chip keeps focus on it", (await on()) === "BUTTON Films", await on());
      await go("#/search?q=war");
      await until("document.querySelector('#search-filters button')");
      await chip("#search-filters", "Silent"); await enter();
      check("Enter on a search chip keeps focus on it", (await on()) === "BUTTON Silent", await on());
    },
    async phone() {
      await open("#/browse", { width: 375 });
      const lost = [];
      let last = "";
      for (const type of ["", "feature-film", "tv-series", "silent-film", "documentary", "commercial"]) {
        await go(type ? `#/browse?type=${type}` : "#/browse");
        // The chip row is brought round after the page's cross-fade, however long that takes.
        const pressed = "document.querySelector('#browse-type-chips [aria-pressed=true]')?.textContent";
        await until(`(${pressed} || ${JSON.stringify(last)}) !== ${JSON.stringify(last)} && ${inView("#browse-type-chips [aria-pressed=true]")}`, 5000);
        last = await ev(pressed);
        for (const [what, sel] of [["chip", "#browse-type-chips [aria-pressed=true]"], ["count", "#browse-count"], ["Collections", "#view-browse a[href='#/collections']"]]) {
          if (!(await ev(inView(sel)))) lost.push(`${type || "all"}:${what}`);
        }
        if (type === "documentary") await shot("browse-375-documentary");
      }
      check("375: the chosen type, the count and Collections are on screen", !lost.length, lost.join(" "));
    },
    async settings() {
      await open("#/library");
      await sleep(600);
      check("preferences live in Library", await ev("!!document.querySelector('#view-library #pref-autoplay') && document.getElementById('pref-autoplay').getBoundingClientRect().width > 0"));
      check("…with the categories listed", (await ev("document.querySelectorAll('#view-library #pref-categories input').length")) > 3);
      await ev("document.getElementById('pref-autoplay').scrollIntoView({ block: 'center' })");
      await shot("settings-library");
      await go("#/about");
      await shot("settings-about");
    },
    async words() {
      await open("#/library", { rules: [[/cdn\.apple-cloudkit\.com/, "fail"]] });
      await ev(`new Promise(res => { const o = indexedDB.open('archivewatch'); o.onsuccess = () => { const db = o.result;
        const tx = db.transaction('playlists', 'readwrite'); tx.objectStore('playlists').put({ id: 'one', name: 'One film', archiveIDs: ['his_girl_friday'], createdAt: 1, modifiedAt: 1 });
        tx.oncomplete = () => { db.close(); res(true); }; }; })`);
      await open("#/library", { keep: true, rules: [[/cdn\.apple-cloudkit\.com/, "fail"]] });
      await sleep(1000);
      await ev("document.getElementById('library-playlists').scrollIntoView({ block: 'start' })");
      await shot("library-words");
      const card = await ev("document.getElementById('library-sync-card').innerText");
      check("a sync that cannot load says so plainly", /Couldn't reach Apple\. Sync is unavailable\./.test(card) && !/CloudKit|HTTP/.test(card) && /Try Again/.test(card), card.replace(/\n/g, " "));
      const one = await ev("document.querySelector('#library-playlists').innerText");
      check("one film is '1 title'", /\b1 title\b/.test(one) && !/1 titles/.test(one), one.replace(/\n/g, " "));
    },
  };

  for (const [name, run] of Object.entries(checks)) {
    if (ONLY.length && !ONLY.includes(name)) continue;
    console.log(`— ${name}`);
    try { await run(); } catch (e) { check(`${name} ran`, false, String(e.message).split("\n")[0]); }
  }
  const real = errors.filter((e) => !/cloudkit|gsi|cast_sender/i.test(e));
  check("no script error anywhere in the run", !real.length, real.slice(0, 3).join(" / "));
} finally {
  clearTimeout(hardStop);
  cleanup();
}
console.log(failures ? `${failures} FAILED` : "all passed");
process.exit(failures ? 1 : 0);
