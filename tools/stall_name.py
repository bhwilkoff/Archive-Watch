#!/usr/bin/env python3
"""Read the thread name StallWitness leaves in a Play ANR report (Decision 206).

    python3 tools/stall_name.py "AW m31c5q1f42 l0 android/graphics/HardwareRenderer/nSetStopped:-2" [mapping.txt]

mapping.txt is that build's own: the `r8-mapping` artifact of the play-release.yml run that made it
(90 days). Without it the times still read, and R8's short class names stay short.
"""
import glob
import os
import re
import subprocess
import sys
import tempfile

NAME = re.compile(r"AW m(\d+)(?:c(\d+)q(\d+)f(\d+))?(?: l(\d+))?(?: (.*))?$")


def parse(name):
    """The name's parts, times in seconds; None when it is not a stall's name. A report that
    kept only 15 characters has cut its last number short, so that number is dropped."""
    name = name.strip().strip('"').strip()
    m = NAME.match(name)
    if not m:
        cut = re.match(r"AW m(\d+)(?:c(\d+)(?:q(\d+))?)?", name)
        if not cut:
            return None
        got = dict(zip(("gone", "ran", "queued"), cut.groups()))
        if cut.end() == len(name):          # cut inside this number: unknown, not small
            got[[k for k in got if got[k] is not None][-1]] = None
        return {k: int(v) / 10 for k, v in got.items() if v is not None} or None
    gone, ran, queued, faults, late, code = m.groups()
    out = {"gone": int(gone) / 10}
    if ran is not None:
        out.update(ran=int(ran) / 10, queued=int(queued) / 10)
        if late is not None:
            out["faults"] = int(faults)
    if late is not None and (code is not None or len(name) != 15):   # 15: perhaps cut inside it
        out["late"] = int(late) / 10
    out["code"] = [frame(c) for c in (code or "").split(" < ") if c]
    return out


def frame(code):
    """`cd0/o:12` -> `cd0.o(SourceFile:12)`, the shape retrace reads."""
    where, _, line = code.rpartition(":")
    cls, _, method = (where or code).rpartition("/")
    return f"{cls.replace('/', '.')}.{method}(SourceFile:{line})"


def retrace(frames, mapping):
    sdk = os.environ.get("ANDROID_HOME") or os.path.expanduser("~/Library/Android/sdk")
    tool = next(iter(sorted(glob.glob(f"{sdk}/cmdline-tools/*/bin/retrace"), reverse=True)), None)
    if not tool:
        return frames
    with tempfile.NamedTemporaryFile("w", suffix=".txt") as f:
        f.write("java.lang.Exception: stall\n" + "".join(f"\tat {x}\n" for x in frames))
        f.flush()
        out = subprocess.run([tool, mapping, f.name], capture_output=True, text=True, timeout=120).stdout
    return [ln.strip()[3:] for ln in out.splitlines() if ln.strip().startswith("at ")] or frames


if __name__ == "__main__":
    got = parse(sys.argv[1]) if len(sys.argv) > 1 else None
    if not got:
        sys.exit(__doc__)
    def s(k):
        return f"{got[k]:.1f} s" if k in got else "unknown"
    print(f"main thread gone {s('gone')}: on a processor {s('ran')}, waiting for one {s('queued')}, "
          f"{got.get('faults', 'unknown')} page faults; the watcher itself woke {s('late')} late")
    for x in retrace(got.get("code", []), sys.argv[2]) if len(sys.argv) > 2 else got.get("code", []):
        print("  at", x)
