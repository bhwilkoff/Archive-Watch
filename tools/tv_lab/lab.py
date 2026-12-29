#!/usr/bin/env python3
"""Plays a film on an emulator that is already up, over the line of archive_stand_in.py. docs/TV-LAB.md

    lab.py SCENARIO PACKAGE OUT_DIR

Writes OUT_DIR/result.json (what was measured), probe.log, line.log and pictures.
"""
import base64, json, os, re, subprocess, sys, time, traceback, urllib.request
from pathlib import Path

SCENARIO, PKG, OUT = sys.argv[1], sys.argv[2], Path(sys.argv[3])
OUT.mkdir(parents=True, exist_ok=True)
FILM, OTHER_FILM = "reefer_madness1938", "suddenly"
TV = "leanback" in subprocess.run(["adb", "shell", "pm list features"], capture_output=True, text=True).stdout
result = {"scenario": SCENARIO, "package": PKG, "checks": [], "samples": []}


# ── The device ───────────────────────────────────────────────
def sh(cmd, timeout=60):
    try:
        return subprocess.run(["adb", "shell", cmd], capture_output=True, text=True, timeout=timeout, errors="replace").stdout
    except subprocess.TimeoutExpired:
        return ""


def key(*codes):
    sh("input keyevent " + " ".join(str(c) for c in codes))


UP, DOWN, LEFT, RIGHT, OK, BACK, HOME, NEXT = 19, 20, 21, 22, 23, 4, 3, 87


def picture(name):
    with open(OUT / f"{name}.png", "wb") as f:
        subprocess.run(["adb", "exec-out", "screencap", "-p"], stdout=f, timeout=60)


def show(path, wide=480):
    """The picture itself, in the run's log: a reader of the log then sees what the lab saw."""
    jpg = OUT / "shown.jpg"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(path), "-vf", f"scale={wide}:-2", "-q:v", "7", str(jpg)])
    if jpg.exists():
        print(f"PICTURE {Path(path).stem} {base64.b64encode(jpg.read_bytes()).decode()}", flush=True)
        jpg.unlink()


def sheet():
    """Every picture of the run on one, in order."""
    shots = sorted(OUT.glob("*.png"), key=lambda p: p.stat().st_mtime)
    if not shots:
        return
    tiles = OUT / "tiles"
    tiles.mkdir(exist_ok=True)
    for n, p in enumerate(shots[:30]):
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(p), "-vf",
                        "scale=400:226:force_original_aspect_ratio=decrease,pad=400:226:(ow-iw)/2:(oh-ih)/2", str(tiles / f"{n:02d}.png")])
    rows = (min(len(shots), 30) + 4) // 5
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(tiles / "%02d.png"), "-vf", f"tile=5x{rows}", "-frames:v", "1", str(OUT / "sheet.png")])
    print("pictures, in rows of five: " + ", ".join(p.stem for p in shots[:30]))
    show(OUT / "sheet.png", 1600)


def pid():
    return sh(f"pidof {PKG}").strip()


def free_mb():
    return int(sh("df -k /data | tail -1").split()[3]) // 1024


def disk():
    """The app's own word on its storage (add_probe.py): saved, left, free, catalog."""
    log.flush()
    lines = [l for l in (OUT / "probe.log").read_text(errors="replace").splitlines() if "AWDISK" in l]
    return dict(re.findall(r"(\w+)=(\S*)", lines[-1])) if lines else {}


def saved_mb():
    """The film on the storage: a file the app holds open and has already deleted."""
    return int(disk().get("saved", 0)) // 1_000_000


def fill(leave):
    """Writes real bytes until [leave] MB are free. (toybox's fallocate refuses here, and says nothing.)"""
    for n in range(4):
        more = free_mb() - leave
        if more <= 0:
            break
        sh(f"dd if=/dev/zero of=/data/local/tmp/filler{n} bs=1048576 count={more}", 400)
        sh("sync", 120)
    left = free_mb()
    assert left <= leave + 60, f"wanted {leave} MB free, got {left}"
    return left


def ask_app(what, **extra):
    sh(f"am broadcast -a AWLAB -p {PKG} --es do {what} " + " ".join(f"--es {k} {v}" for k, v in extra.items()))
    time.sleep(1)


def words():
    """What is on the screen: [(text, bounds, focused)]."""
    sh("uiautomator dump /sdcard/ui.xml >/dev/null 2>&1", timeout=40)
    xml = sh("cat /sdcard/ui.xml")
    out = []
    for m in re.finditer(r'<node [^>]*?>', xml):
        n = m.group()
        g = lambda k: (re.search(rf'{k}="([^"]*)"', n) or [None, ""])[1]
        b = [int(x) for x in re.findall(r"\d+", g("bounds"))]
        if len(b) == 4:
            out.append((g("text") or g("content-desc"), b, g("focused") == "true"))
    return out


# ── The line ─────────────────────────────────────────────────
def line(**k):
    urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:8099/set", json.dumps(k).encode())).read()


asked = []


def requests():
    got = json.load(urllib.request.urlopen("http://127.0.0.1:8099/log"))["log"]
    asked.extend(got)
    return got


# ── What the player says ─────────────────────────────────────
log = open(OUT / "probe.log", "wb")
subprocess.run(["adb", "logcat", "-c"])
tail = subprocess.Popen(["adb", "logcat", "-v", "epoch", "AWPROBE:I", "AWDISK:I", "AWPLAY:V", "AWTV:I", "AndroidRuntime:E", "*:S"], stdout=log)


def said():
    """Every line of the probe so far, as dicts."""
    log.flush()
    out = []
    for l in (OUT / "probe.log").read_text(errors="replace").splitlines():
        m = re.search(r"AWPROBE\s*: (\w+) (.*)", l)
        if m:
            d = {"what": m[1]}
            for k, v in re.findall(r"(\w+)=(\S+)", m[2]):
                d[k] = int(v) if re.fullmatch(r"-?\d+", v) else v
            if "t" in d and "pos" in d:
                out.append(d)
    return out


def now():
    s = said()
    return s[-1] if s else None


def wait_for(what, test, seconds):
    until = time.time() + seconds
    while time.time() < until:
        s = now()
        if s and test(s):
            return s
        time.sleep(0.5)
    raise AssertionError(f"waited {seconds} s for {what}; last: {now()}")


def playing(seconds=40, after=None):
    """The picture moves: the place and the frames drawn both go up over two seconds."""
    until = time.time() + seconds
    while time.time() < until:
        a = now()
        time.sleep(2)
        b = now()
        if a and b and b["state"] == 3 and b["pos"] > a["pos"] and b["frames"] > a["frames"] and (after is None or after(b)):
            return b
    raise AssertionError(f"no moving picture in {seconds} s: {now()}")


def stops(s):
    """Stops a viewer sees: buffering in the middle of the film while it should play, not from a jump."""
    out, began, jumped, open_ = [], False, -10**9, None
    for d in s:
        if d["what"] == "JUMP" and d.get("reason") in (1, 2):
            jumped = d["t"]
        if d["state"] == 3:
            began = True
            if open_:
                out.append({"at_s": round(open_["pos"] / 1000, 1), "clock": open_["t"], "seconds": round((d["t"] - open_["t"]) / 1000, 1)})
                open_ = None
        elif d["state"] == 2 and began and not open_ and d["wants"] == "true" and d["t"] - jumped > 1500 and d["what"] == "STATE":
            open_ = d
    if open_:
        out.append({"at_s": round(open_["pos"] / 1000, 1), "clock": open_["t"], "seconds": round((s[-1]["t"] - open_["t"]) / 1000, 1), "never_ended": True})
    return out


def check(name, fn):
    started = time.time()
    try:
        note, ok = fn(), True
    except Exception as e:                      # the next check still says something
        note, ok = f"{type(e).__name__}: {e}", False
        traceback.print_exc()
    result["checks"].append({"name": name, "ok": ok, "note": str(note or ""), "seconds": round(time.time() - started)})
    print(("ok    " if ok else "FAIL  ") + name + (f": {note}" if note else ""), flush=True)
    shot = re.sub(r"\W+", "-", name)[:50]
    picture(shot)
    if not ok:
        show(OUT / f"{shot}.png")
        print("on the screen:", [(t, b, "FOCUS" if f else "") for t, b, f in words() if t or f][:40])
        print("said last:", *(OUT / "probe.log").read_text(errors="replace").splitlines()[-6:], sep="\n  ")
        print("asked last:", *asked[-6:], sep="\n  ", flush=True)
    return ok


# ── Getting to a film ────────────────────────────────────────
def link(url, extra=""):
    sh(f"am start -W -n {PKG}/app.archivewatch.android.MainActivity -a android.intent.action.VIEW -d '{url}' {extra}")


def first_run():
    """The catalog comes as it does for a viewer, then a fresh start reads it."""
    sh(f"am start -W -n {PKG}/app.archivewatch.android.MainActivity")
    for _ in range(90):
        if "catalog.sqlite" in disk().get("catalog", "").split(","):
            break
        time.sleep(2)
    time.sleep(15)
    result["catalog"] = disk().get("catalog")
    sh(f"am force-stop {PKG}")


def press(label, tries=25):
    """Moves the remote to a row that says [label], and presses it. A phone is tapped."""
    for _ in range(tries):
        w = words()
        want = [b for t, b, _ in w if label.lower() in t.lower()]
        if not want:
            if TV:
                key(DOWN)
            time.sleep(1)
            continue
        x, y = (want[0][0] + want[0][2]) // 2, (want[0][1] + want[0][3]) // 2
        if not TV:
            sh(f"input tap {x} {y}")
            return
        at = [b for _, b, f in w if f]
        if at:
            b = min(at, key=lambda b: (b[2] - b[0]) * (b[3] - b[1]))
            if b[0] <= x <= b[2] and b[1] <= y <= b[3]:
                key(OK)
                return
            if y > b[3]:
                key(DOWN)
            elif y < b[1]:
                key(UP)
            else:
                key(RIGHT if x > b[2] else LEFT)
        else:
            key(DOWN)
        time.sleep(0.5)
    (OUT / "lost.txt").write_text(repr(words()))
    raise AssertionError(f"could not reach '{label}'")


def play(film=FILM):
    link(f"archivewatch://item/{film}")
    time.sleep(8)
    if TV:
        key(OK)                                  # Play holds the first focus (TV-DESIGN §3.1)
    else:
        press("Play")
    try:
        wait_for("the player", lambda s: s["what"] != "GONE", 15)
    except AssertionError:
        picture("no-player")
        press("Play")
    s = playing(60)
    return f"moving {round(s['pos'] / 1000)} s in"


backs = []


def panel():
    return any(t == "Player Options" for t, _, _ in words())


def options():
    if not panel():
        key(UP); time.sleep(2)


def close_options():
    """Back, until the options are gone. One press should do it: `backs` keeps how many it took."""
    n = 0
    while panel() and n < 4:
        key(BACK); n += 1; time.sleep(1.5)
    backs.append(n)


def watch(minutes, every=30):
    """Leaves it alone, as a viewer does, and writes down what it holds."""
    until = time.time() + minutes * 60
    shots = 0
    while time.time() < until:
        s = now() or {}
        mem = re.search(r"TOTAL(?: PSS)?:?\s+(\d+)", sh(f"dumpsys meminfo {PKG}"))
        clock = json.load(urllib.request.urlopen("http://127.0.0.1:8099/log"))
        asked.extend(clock["log"])
        result["samples"].append({
            "clock_s": round(clock["clock"] or 0), "mbps": clock["mbps"], "place_s": round(s.get("pos", 0) / 1000),
            "memory_ahead_s": round(s.get("ahead", 0) / 1000), "saved_mb": saved_mb(), "free_mb": free_mb(),
            "heap_mb": round(s.get("heap", 0) / 1024), "heap_max_mb": round(s.get("heapMax", 0) / 1024),
            "app_mb": int(mem[1]) // 1024 if mem else None, "stops": len(stops(said())), "dropped": s.get("dropped"), "frames": s.get("frames"), "alive": bool(pid()),
        })
        print(result["samples"][-1], flush=True)
        if shots % 4 == 0:
            picture(f"watching-{shots // 2:02d}min")
        shots += 1
        time.sleep(max(0, every - 4))


# ── The scenarios ────────────────────────────────────────────
def slow(film_file, fast, slow_, minutes=(4, 10, 2)):
    """Fine, then a long slow stretch, then fine again. Connections are reset every 97 s, and one
    left unread for 30 s goes silent."""
    a, b, c = minutes
    line(map={"*": film_file}, idle_after=30, cut_every=97, profile=[[0, fast], [a * 60, slow_], [(a + b) * 60, fast]])
    check("the film starts", play)
    watch(a + b + c)
    s = said()
    all_ = stops(s)
    start = next((d["t"] for d in s if d["state"] == 3), 0)
    for x in all_:
        x["clock_s"] = round((x.pop("clock") - start) / 1000)
    result["stops"] = all_
    result["stops_before_the_slow_stretch"] = sum(x["clock_s"] < a * 60 for x in all_)
    result["line"] = f"{fast} Mbps, then {slow_} for {b} min, then {fast}"
    gaps = [round(y["clock_s"] - x["clock_s"]) for x, y in zip(all_, all_[1:])]
    result["seconds_between_stops"] = gaps
    result["stopped_for_s"] = round(sum(x["seconds"] for x in all_))
    result["frames_dropped"] = s[-1]["dropped"] if s else None


def jumps():
    def forward():
        place = now()["pos"]
        key(*[RIGHT] * 12)
        s = playing(40, lambda s: s["pos"] > place + 100_000)
        return f"{round(place / 1000)} s to {round(s['pos'] / 1000)} s"

    def back():
        requests()
        place = now()["pos"]
        key(*[LEFT] * 5)
        s = playing(30, lambda s: s["pos"] < place)
        n = sum(r["ask"] == "film" for r in requests())
        return f"{round(place / 1000)} s to {round(s['pos'] / 1000)} s; the line was asked {n} times"

    def far():
        place = now()["pos"]
        key(*[RIGHT] * 60)
        s = playing(60, lambda s: s["pos"] > place + 400_000)
        return f"to {round(s['pos'] / 1000)} s"

    def far_back():
        place = now()["pos"]
        assert place > 500_000, place
        key(*[LEFT] * 70)
        s = playing(60, lambda s: s["pos"] < 400_000)
        return f"{round(place / 1000)} s to {round(s['pos'] / 1000)} s"

    def to_and_fro():
        for _ in range(12):
            key(RIGHT, RIGHT, RIGHT); time.sleep(0.4); key(LEFT, LEFT); time.sleep(0.4)
        return f"playing at {round(playing(60)['pos'] / 1000)} s"

    check("two minutes forward", forward)
    check("fifty seconds back", back)
    check("ten minutes forward", far)
    check("back to the start", far_back)
    check("to and fro twelve times", to_and_fro)


def behave():
    """What the change could break, on a film of 1.5 GB, more than may be saved."""
    line(map={"*": "big.mp4", FILM + "/" + FILM + "_other.mp4": "small.mp4", OTHER_FILM: "small.mp4"},
         idle_after=30, cut_every=97, profile=[[0, 60]])
    free_before = free_mb()
    result["free_mb_before"] = free_before
    sh(f"am start -W -n {PKG}/app.archivewatch.android.MainActivity"); time.sleep(5)
    ask_app("subs", id=FILM)
    check("the film starts", play)

    def subtitles(label, name):
        def go():
            options(); press(label); time.sleep(1); close_options()
            s = wait_for("words on the picture", lambda s: s["cues"] > 0, 240)      # the first words of this film come at 209 s
            picture(name)
            return f"shown at {round(s['pos'] / 1000)} s"
        return go

    check("fetched subtitles, a file", subtitles("OpenSubtitles", "fetched-subtitles"))
    check("published subtitles", subtitles("English", "published-subtitles"))
    jumps()

    def grows():
        for _ in range(24):
            time.sleep(5)
            if saved_mb() > 850:
                break
        time.sleep(20)
        mb = saved_mb()
        if os.environ.get("APP") == "before":
            return "the live app saves nothing"
        assert 300 < mb <= 1100, f"{mb} MB saved"
        return f"{mb} MB saved of a 1.5 GB film, {free_mb()} MB still free"

    check("a film bigger than the space for it", grows)

    def long_pause():
        key(OK); time.sleep(2)
        assert now()["wants"] == "false", now()
        requests(); time.sleep(240)
        n = [r for r in requests() if r["ask"] == "film"]
        place = now()["pos"]
        t = time.time(); key(OK)
        playing(40, lambda s: s["pos"] > place)
        return f"moving {round(time.time() - t, 1)} s after the press; {sum(r['how'] == 'silent' for r in n)} connections went silent"

    check("a four minute pause", long_pause)

    def leave():
        place = now()["pos"]
        key(HOME); time.sleep(8); requests()
        time.sleep(50)
        while_away = sum(r.get("sent", 0) for r in requests()) // 1_000_000
        sh(f"am start -W -n {PKG}/app.archivewatch.android.MainActivity"); time.sleep(3)
        if now()["wants"] == "false":
            key(OK)
        s = playing(40)
        assert abs(s["pos"] - place) < 30_000, f"was at {place}, came back at {s['pos']}"
        return f"back at the same place; {while_away} MB fetched while away"

    check("leaving and coming back", leave)

    def other_copy():
        place, was = now()["pos"], now()["file"]
        options(); press("720p"); close_options()
        s = playing(60, lambda s: s["file"] != was)
        assert abs(s["pos"] - place) < 90_000, f"was at {place}, now {s['pos']}"
        options(); press("360p"); close_options()
        s = playing(60, lambda s: s["file"] == was)
        assert abs(s["pos"] - place) < 180_000, f"was at {place}, now {s['pos']}"
        return "to the other file and back, the place kept"

    check("switching the copy", other_copy)

    def cleared():
        ask_app("clear")
        time.sleep(20); playing(20)
        key(*[RIGHT] * 70)
        return f"still playing at {round(playing(60)['pos'] / 1000)} s after a jump"

    check("the cache cleared in the middle", cleared)

    check("one Back closes the options", lambda: one_back())

    def tidy():
        key(BACK); time.sleep(3)
        if now()["what"] != "GONE":
            key(BACK)
        wait_for("the player to close", lambda s: s["what"] == "GONE", 10); time.sleep(4)
        assert saved_mb() == 0, f"{saved_mb()} MB still held"
        return f"free {free_before} MB before, {free_mb()} MB after"

    check("the space comes back when the film is closed", tidy)

    def killed():
        play(OTHER_FILM); time.sleep(20)
        held = saved_mb()
        sh(f"am force-stop {PKG}"); time.sleep(4)
        free = free_mb()
        sh(f"am start -W -n {PKG}/app.archivewatch.android.MainActivity"); time.sleep(8)
        left = int(disk()["left"])
        assert left == 0, f"{left} bytes left behind"
        return f"{held} MB was held; {free} MB free after"

    check("the space comes back when the app is killed", killed)


def one_back():
    assert backs and max(backs) == 1, f"presses it took: {backs}"
    return f"{len(backs)} times out of {len(backs)}"


def full():
    """The storage fills up while the film is being saved."""
    line(map={"*": "big.mp4"}, idle_after=30, cut_every=97, profile=[[0, 25]])
    check("the film starts", play)

    def fills():
        time.sleep(40)
        before = saved_mb()
        assert before > 20 or os.environ.get("APP") == "before", f"only {before} MB saved"
        left = fill(0)
        t = now()["t"]
        time.sleep(150)
        assert "FATAL EXCEPTION" not in (OUT / "probe.log").read_text(errors="replace"), "the app crashed"
        s = playing(20)
        n = [x for x in stops(said()) if x["clock"] > t]
        assert not n, n
        return f"{before} MB saved, then {left} MB left on the stick; 150 s later at {round(s['pos'] / 1000)} s with no stop, {saved_mb()} MB saved"

    check("the storage fills up in the middle", fills)

    def jump():
        place = now()["pos"]
        key(*[RIGHT] * 30)
        s = playing(60, lambda s: s["pos"] > place + 200_000)
        return f"to {round(s['pos'] / 1000)} s"

    check("a jump with the storage full", jump)
    sh("rm -f /data/local/tmp/filler*")


def queue():
    """A season: one episode runs into the next by itself, and the remote's Next goes on."""
    line(map={"*": "short.mp4"}, idle_after=30, cut_every=97, profile=[[0, 20]])
    check("the episode starts", lambda: play("26Men-TheRecruit"))

    def runs_on():
        s = wait_for("the next episode", lambda s: s["item"] == 1, 150)
        time.sleep(4)
        s = playing(30)
        assert s["item"] == 1, s
        n = stops(said())
        assert not n, n
        return "with no stop"

    def pressed():
        key(NEXT)
        s = playing(40, lambda s: s["item"] == 2)
        return f"at {round(s['pos'] / 1000)} s"

    def back_into():
        key(88)
        s = playing(40, lambda s: s["item"] == 1)
        return f"at {round(s['pos'] / 1000)} s"

    check("it runs on into the next episode", runs_on)
    check("Next on the remote", pressed)
    check("and Previous", back_into)


def little_room():
    """Too little space to save anything: memory only, as on a stick that is nearly full."""
    result["free_mb_before"] = fill(660)
    slow("small.mp4", 5, 0.48, (2, 7, 1))
    result["checks"].append({"name": "nothing is saved", "ok": all(x["saved_mb"] == 0 for x in result["samples"]), "note": ""})


def phone():
    slow("small.mp4", 5, 0.48, (4, 6, 1))

    def leave():
        key(HOME); time.sleep(10)
        sh(f"am start -W -n {PKG}/app.archivewatch.android.MainActivity"); time.sleep(3)
        return f"at {round(playing(40)['pos'] / 1000)} s"

    check("leaving and coming back", leave)


SCENARIOS = {
    "slow-360p": lambda: slow("small.mp4", 5, 0.48),
    "slow-early": lambda: slow("small.mp4", 5, 0.48, (1, 14, 1)),      # slow before much could be saved
    "slow-high": lambda: slow("big.mp4", 60, 6),
    "behave": behave, "queue": queue, "full": full, "little-room": little_room, "phone": phone,
}

if __name__ == "__main__":
    code = 0
    try:
        first_run()
        SCENARIOS[SCENARIO]()
    except Exception as e:
        result["broke"] = f"{type(e).__name__}: {e}"
        traceback.print_exc()
        code = 1
    finally:
        try:
            requests()
        except Exception:
            pass
        s = said()
        result["errors"] = [d for d in s if d["what"] == "ERROR"]
        result["crashed"] = "FATAL EXCEPTION" in (OUT / "probe.log").read_text(errors="replace")
        if result["crashed"]:
            lines = [l for l in (OUT / "probe.log").read_text(errors="replace").splitlines() if "AndroidRuntime" in l]
            print("the app crashed:", *lines[:30], sep="\n  ")
        result["all_stops"] = len(stops(s))
        result["heap_max_mb"] = s[-1]["heapMax"] // 1024 if s else None
        (OUT / "line.log").write_text("\n".join(json.dumps(r) for r in asked))
        (OUT / "result.json").write_text(json.dumps(result, indent=1))
        tail.terminate()
        picture("last")
        sheet()
        print("RESULT " + json.dumps({k: v for k, v in result.items() if k != "samples"}), flush=True)
    sys.exit(code)
