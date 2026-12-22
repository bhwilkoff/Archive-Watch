"""Cooperative leases so two agent sessions can share one bench of test devices.

The problem, named by the owner: two Claude Code sessions were driving the SAME
physical devices from different repos. Each kept finding the other's app in the
foreground, each force-stopped the other's app as part of its own "reset to a clean
state", and each diagnosed it as a bug in its own product. The Fire TV and the
Android TV changed hands mid-run repeatedly, and this harness spent four rounds of
fixes making its recovery smarter at fighting a peer it did not know existed.

No shared memory is needed to fix it — only a shared filesystem and an agreed
convention:

    ~/.device-lease/<device>.json   {"owner", "pid", "task", "acquired", "expires"}

Rules, deliberately few enough that any other tool can implement them in an hour:

  * Take a lease BEFORE touching a device; release it after.
  * A lease has a TTL. A crashed session must not hold a device forever, and no
    session should have to ask a human to break a lock.
  * Never steal a live lease. Wait, or skip the device and SAY the run did not
    cover it — a skipped device reported honestly beats a contended device
    reported as a product failure.
  * Reading a foreign lease tells you WHO has it, so a message names a peer
    instead of blaming the app.

    with lease("firetv", task="appname live join"):
        ...                       # the device is yours for the duration

    ok, holder = try_lease("firetv")
    if not ok:  print(f"skipping firetv — held by {holder}")

HOLD IT FOR THE WHOLE RUN, IN ONE PROCESS. Install, launch, capture, assert and
tear down under ONE lease. Taking a lease per invocation leaves a gap between calls,
and the other session grabbed an Apple TV in exactly one of those gaps. `hold()`
below is the runner form: it takes every device a run needs up front, renews them in
the background for as long as the run lasts, and releases them on any exit.

A suite that shells out to per-device runners (tools/qa_suite.py) holds the lease
itself and hands it DOWN: children see DEVICE_LEASE_HOLDER_PID and treat a lease
held by that pid as their own, without rewriting or releasing it. Otherwise the
suite's lease would lock its own runners out — or, releasing per child, reopen the
very gap this exists to close.

THE DEVICE KEYS ARE A CONTRACT. The lease directory, the filename, the JSON fields
and the KEYS are shared with every other repo on this machine that speaks this
protocol; a unilateral change silently stops the interlock rather than failing
loudly. The key for a device is its name in the bench manifest (tools/bench.py) —
write the machine's table down ONCE, in ~/.device-bench.json, so two repos cannot
disagree about what the Fire TV is called:

    atv          the harness Apple TV          firetv      the Fire TV stick
    atv-<room>   every further Apple TV        androidtv   the Google TV
    ipad         the test iPad                 pixel       the test phone
    iphone       the test iPhone               roku        the Roku (roku-<x> more)
    mac          this Mac's window capture     windows     the Windows box

The Mac itself is shared too, with the owner as well as with other sessions:

    mac-browser-1, -2    agent browsers (tools/agentweb.py), about 500 MB each
    mac-profile-<name>   a kept, signed-in agent browser profile
    mac-input-<bundle>   driving one native app
    mac-heavy            a build, a video encode, a big test suite
    mac-front            anything that must come to the front: only when the owner
                         asked to see it

TAKING A LEASE IS ONE STEP. Until December 2026 this wrote a shared ".tmp" file and
renamed it over the lease: two sessions starting at the same instant could both win
(5 rounds in 30) or neither (6 in 30). Now every change to a lease happens under a
lock on ~/.device-lease/.lock, which the kernel releases if the holder dies, and a
free lease is created with link(), which fails if the file exists, so an older copy
of this file in another repo cannot be overwritten either. Another tool that speaks
this protocol should take the same lock.

A SLEEPING MAC IS NOT A DEAD HOLDER. The wall clock runs while the Mac sleeps, so on
waking every lease looked expired and a peer could take a device still in use. A lease
from hold() also records its end on the clock that stops during sleep ("awake"), and is
free only when both have passed. If a holder does lose its lease, to a tool that reads
only "expires", hold() stops the run: two sessions on one device is the worse outcome.

    python3 tools/devlease.py              # who holds what
    python3 tools/devlease.py release-all  # release only OUR leases
"""
import contextlib
import json
import os
import signal
import subprocess
import sys
import threading
import time
from pathlib import Path

DIR = Path(os.environ.get("DEVICE_LEASE_DIR", Path.home() / ".device-lease"))
DEFAULT_TTL = 900          # 15 min: longer than any single run here, short enough
                           # that a crashed session frees the bench on its own.
# Who holds it, in words a PEER can read: the repo's directory name unless set.
OWNER = os.environ.get("DEVICE_LEASE_OWNER",
                       Path(__file__).resolve().parent.parent.name.lower())
# Set by a parent process (a suite) that holds leases on behalf of its children.
# Comma-separated when a suite runs a wrapper that holds a lease of its own.
HOLDER_ENV = "DEVICE_LEASE_HOLDER_PID"


def _ours(held):
    """Held by this process, or by the parent that handed its lease down."""
    if not held:
        return False
    pid = held.get("pid")
    return pid is not None and (
        pid == os.getpid() or str(pid) in os.environ.get(HOLDER_ENV, "").split(","))


def _path(dev):
    DIR.mkdir(parents=True, exist_ok=True)
    return DIR / f"{dev}.json"


LOCK_WAIT = 5.0             # seconds: a holder needs milliseconds, so longer means it is stuck
_mine = {}                  # device -> the lease this process holds


def _awake():
    """Seconds since boot, not counting sleep."""
    clock = getattr(time, "CLOCK_UPTIME_RAW", getattr(time, "CLOCK_MONOTONIC", None))
    return time.clock_gettime(clock) if clock is not None else time.monotonic()


@contextlib.contextmanager
def _locked():
    """One process at a time reads and changes the lease files. TimeoutError if another
    process sits on the lock: a stuck peer must not hang every session."""
    try:
        import fcntl
    except ImportError:                 # Windows: link() alone still picks one winner
        yield
        return
    DIR.mkdir(parents=True, exist_ok=True)
    with open(DIR / ".lock", "w") as f:
        end = time.monotonic() + LOCK_WAIT
        while True:
            try:
                fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)   # the kernel frees it if we die
                break
            except BlockingIOError:
                if time.monotonic() >= end:
                    raise TimeoutError(f"{DIR / '.lock'} has been held for {LOCK_WAIT:g} s") from None
                time.sleep(0.02)
        yield


def _alive(pid):
    """Is that process still running? Only meaningful for a lease taken on THIS
    machine, which is the only kind this bench has."""
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True                     # exists, owned by someone else
    except (OSError, TypeError):
        return True                     # unknown: assume held, never steal on a guess
    return True


def _expired(d):
    if d.get("expires", 0) >= time.time():
        return False
    start, end = d.get("awake") or (0, 0)
    return not start <= _awake() < end      # before start: the Mac restarted since


def _record(task, ttl):
    now, awake = time.time(), _awake()
    return {"owner": OWNER, "pid": os.getpid(), "task": task,
            "acquired": now, "expires": now + ttl, "awake": [awake, awake + ttl]}


def read(dev):
    """The current lease, or None when free / expired / held by a dead process."""
    p = _path(dev)
    try:
        d = json.loads(p.read_text())
    except (OSError, ValueError):
        return None
    if _expired(d):
        return None                     # expired: treated as free, not stolen
    # A killed session must not hold the bench for the rest of its TTL. A sweep died
    # to a timeout without releasing, and the next sweep was refused for four more
    # minutes with "this sweep covers NOTHING" — correct, and needlessly so.
    #
    # Only ever reclaimed from a DEAD pid, never a slow one: the check is "does this
    # process still exist", not "has it taken too long".
    if not _alive(d.get("pid")):
        return None
    return d


def _refusal(held):
    left = int(held.get("expires", 0) - time.time())
    return (f"{held.get('owner', '?')} (pid {held.get('pid')}) — "
            f"{held.get('task') or 'unnamed work'}, {left}s left")


def try_lease(dev, task="", ttl=DEFAULT_TTL):
    """Take `dev` if it is free. Returns (ok, holder_description)."""
    path = _path(dev)
    tmp = DIR / f".{dev}.{os.getpid()}.{threading.get_ident()}.new"
    try:
        with _locked():
            held = read(dev)
            if held and held.get("pid") != os.getpid():
                # Inherited from the suite that spawned us, or somebody else's.
                return (True, "") if _ours(held) else (False, _refusal(held))
            record = _record(task, ttl)
            tmp.write_text(json.dumps(record))
            path.unlink(missing_ok=True)     # ours already, expired, or a dead holder's
            try:
                os.link(tmp, path)
            except FileExistsError:          # a tool that does not take the lock
                return False, _refusal(read(dev) or {})
            _mine[dev] = record
    except OSError as e:
        return False, f"could not write lease: {e}"
    finally:
        with contextlib.suppress(OSError):
            tmp.unlink()
    return True, ""


def release(dev):
    _mine.pop(dev, None)
    try:
        with _locked():
            held = read(dev)
            if held and held.get("pid") != os.getpid():
                return False            # never release someone else's
            with contextlib.suppress(OSError):
                _path(dev).unlink()
    except TimeoutError:
        return False                    # it frees itself when this process ends
    return True


def renew(dev, ttl=DEFAULT_TTL):
    """Extend our own lease, even one that ran out or was deleted, as long as nobody else
    has the device. False means a peer has it now: stop using it. TimeoutError means
    nothing was learned: try again."""
    with _locked():
        ours = _mine.get(dev)
        if ours and ours["pid"] != os.getpid():
            ours = None                 # a fork inherits _mine, not the lease
        try:
            on_file = json.loads(_path(dev).read_text())
        except (OSError, ValueError):
            on_file = None
        if on_file and on_file.get("pid") != os.getpid():
            if read(dev) or not ours:
                return False            # a live peer's, or never ours
        elif not ours:
            return False
        record = {**ours, **{k: v for k, v in _record("", ttl).items() if k in ("expires", "awake")}}
        tmp = DIR / f".{dev}.{os.getpid()}.{threading.get_ident()}.new"
        tmp.write_text(json.dumps(record))
        os.replace(tmp, _path(dev))     # whole or not at all: a reader never sees half
        _mine[dev] = record
    return True


def mac_busy(max_load=None, min_free=15):
    """Why this Mac should not be given heavy work now, or "".

    The owner works on it at the same time. Asked once, before the work starts:
    asked again later it would count our own load against us."""
    if sys.platform != "darwin" or os.environ.get("CI"):
        return ""
    limit = float(os.environ.get("MAC_MAX_LOAD", 8) if max_load is None else max_load)
    now = os.getloadavg()[0]
    if now > limit:
        return f"load {now:.1f} is over {limit:g}"
    try:
        out = subprocess.run(["memory_pressure"], capture_output=True, text=True, timeout=10).stdout
        free = int(out.split("free percentage:")[1].split("%")[0])
    except (OSError, subprocess.SubprocessError, IndexError, ValueError):
        return ""
    return f"memory {free}% free is under {min_free}%" if free < min_free else ""


def _stop_the_run():
    """KeyboardInterrupt in the main thread, so the run's own cleanup happens. A job started
    in the background may have SIGINT ignored; then it is SIGTERM."""
    sig = signal.SIGINT if callable(signal.getsignal(signal.SIGINT)) else signal.SIGTERM
    signal.pthread_kill(threading.main_thread().ident, sig)


@contextlib.contextmanager
def hold(devs, task="", ttl=DEFAULT_TTL, wait=0):
    """Hold EVERY device in `devs` for the whole block, renewed in the background.

    All-or-nothing: if one cannot be had within `wait` seconds the ones already
    taken are released and RuntimeError names the holder — a half-leased run is a
    run that will fight a peer for the other half. Inherited leases (see HOLDER_ENV)
    count as held and are neither renewed nor released here."""
    devs = [d for d in dict.fromkeys(devs) if d]
    taken = []
    try:
        for d in devs:
            deadline = time.time() + wait
            while True:
                ok, holder = try_lease(d, task, ttl)
                if ok:
                    break
                if time.time() >= deadline:
                    raise RuntimeError(f"{d} is leased by {holder}")
                time.sleep(3)
            if (read(d) or {}).get("pid") == os.getpid():
                taken.append(d)
    except BaseException:
        for d in taken:
            release(d)
        raise

    stop = threading.Event()

    def _renew():
        # Often, whatever the TTL: after a sleep, tools that read only "expires" think
        # the device is free until this has run.
        while not stop.wait(min(30, ttl / 3)):
            for d in taken:
                try:
                    kept = renew(d, ttl)
                except OSError:
                    continue            # the lock was busy; the next turn is soon
                if not kept and not stop.is_set():
                    print(f"STOPPED: {d} now belongs to {_refusal(read(d) or {})}", file=sys.stderr)
                    _stop_the_run()
                    return

    t = threading.Thread(target=_renew, daemon=True)
    t.start()
    try:
        yield taken
    finally:
        stop.set()
        t.join(LOCK_WAIT + 1)           # a renewal in flight must not outlive the release
        for d in taken:
            release(d)


def child_env(env=None):
    """The environment a child runner needs to inherit this process's leases."""
    e = dict(os.environ if env is None else env)
    e[HOLDER_ENV] = ",".join(p for p in (e.get(HOLDER_ENV), str(os.getpid())) if p)
    return e


@contextlib.contextmanager
def lease(dev, task="", ttl=DEFAULT_TTL, wait=0):
    """Hold `dev` for the block. Raises if it cannot be had within `wait` seconds."""
    with hold([dev], task, ttl, wait):
        yield


def status():
    DIR.mkdir(parents=True, exist_ok=True)
    rows = []
    for p in sorted(DIR.glob("*.json")):
        dev = p.stem
        d = read(dev)
        rows.append((dev, d))
    return rows


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "release-all":
        for dev, _ in status():
            print(f"  released {dev}" if release(dev) else f"  {dev} is not ours")
    else:
        for dev, d in status():
            if d is None:
                print(f"  {dev:12} free")
            else:
                left = int(d["expires"] - time.time())
                print(f"  {dev:12} {d['owner']} (pid {d['pid']}) — "
                      f"{d.get('task') or 'unnamed'}, {left}s left")
        if not status():
            print("  (no leases: the whole bench is free)")
