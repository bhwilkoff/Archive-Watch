// What every browser test shares: a site and a headless Chrome on ports nobody
// else holds, both closed however the run ends (a pass, a throw, process.exit,
// a timeout's SIGTERM, or the run's own deadline). Fixed ports failed a whole
// run whenever an earlier run had left its browser behind.
import { spawn } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { createServer } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

export const CHROME = process.env.CHROME || "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const ROOT = fileURLToPath(new URL("..", import.meta.url));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const children = [], scratch = [];
process.on("exit", () => {
  for (const c of children) c.kill("SIGKILL");
  for (const d of scratch) {
    try { rmSync(d, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 }); } catch { /* still closing */ }
  }
});
for (const [signal, code] of [["SIGINT", 130], ["SIGTERM", 143], ["SIGHUP", 129]]) process.once(signal, () => process.exit(code));

function freePort() {
  return new Promise((res, rej) => {
    const s = createServer();
    s.on("error", rej);
    s.listen(0, () => { const { port } = s.address(); s.close(() => res(port)); });
  });
}

/** Serves `cwd` and returns its URL once it answers. `plain` serves sw.js too. */
export async function serve({ cwd = ROOT, plain = false, env = {} } = {}) {
  const port = await freePort();
  const args = plain ? ["-m", "http.server", String(port), "--bind", "127.0.0.1"]
    : [join(ROOT, "tools/devserve.py"), String(port)];
  const server = spawn("python3", args, { stdio: "ignore", cwd, env: { ...process.env, ...env } });
  children.push(server);
  const url = `http://127.0.0.1:${port}/`;
  // Waited for, not slept: a loaded machine can take longer than any fixed wait.
  for (let i = 0; i < 300; i++) {
    if (await fetch(url, { method: "HEAD" }).then((r) => r.ok, () => false)) return url;
    await sleep(100);
  }
  throw new Error("the site's server did not answer in 30 s");
}

/** Starts headless Chrome and returns its debugging port. Chrome picks the
    port itself and writes it into its profile. */
export async function launchChrome(args = [], { deadlineMs = 290000 } = {}) {
  setTimeout(() => { console.log(`FAIL the run passed its ${deadlineMs / 1000} s deadline`); process.exit(1); }, deadlineMs).unref();
  const profile = mkdtempSync(join(tmpdir(), "aw-chrome-"));
  scratch.push(profile);
  const engine = process.env.CHROME ? ["--headless", "--no-sandbox", "--disable-gpu"] : ["--headless=new"];
  const chrome = spawn(CHROME, [...engine, "--remote-debugging-port=0", "--mute-audio", "--no-first-run",
    ...args, `--user-data-dir=${profile}`, "about:blank"], { stdio: "ignore" });
  children.push(chrome);
  // Two minutes: Rosetta is slow to start an old engine.
  for (let i = 0; i < 480; i++) {
    let port = 0;
    try { port = Number(readFileSync(join(profile, "DevToolsActivePort"), "utf8").split("\n")[0]); } catch { /* not yet */ }
    if (port) return { chrome, port };
    await sleep(250);
  }
  throw new Error("could not start Chrome");
}
