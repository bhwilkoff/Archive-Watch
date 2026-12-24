#!/usr/bin/env python3
"""A tarball that does not unpack whole stops the step that restores it.

What a person would notice: captions gone from thousands of films. The subtitle
writers unpack the whole published set, count it, add to it and upload it over
the old one; `tar xzf X && rm -f X` let a truncated tarball through, because the
shell does not stop on a failure inside an && list, and the count that guards
against a shrunken set was then taken from the half that did unpack. If this
fails, put the unpack on a line of its own. Run: python3 tools/test_unpack_is_fatal.py
"""
import re, subprocess, sys, tarfile, tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
UNPACK = re.compile(r"^\s*(tar xzf (\S+\.tar\.gz)(?: -C (\S+))?.*)$")
ok = True
def check(label, cond):
    global ok
    print(("PASS " if cond else "FAIL ") + label); ok &= bool(cond)

def run(line, name, into, whole):
    """The workflow's own line, in its own shell, on a tarball of 300 files."""
    tmp = Path(tempfile.mkdtemp())
    (tmp / "src/subs").mkdir(parents=True)
    for i in range(300):
        (tmp / f"src/subs/{i}.vtt").write_bytes(bytes([i % 251]) * 97 + str(i).encode() * 400)
    with tarfile.open(tmp / "whole.tar.gz", "w:gz") as t:
        t.add(tmp / "src/subs", arcname="subs")
    data = (tmp / "whole.tar.gz").read_bytes()
    (tmp / "work").mkdir()
    (tmp / "work" / name).write_bytes(data if whole else data[:len(data) // 2])
    if into:
        (tmp / "work" / into).mkdir(parents=True)
    r = subprocess.run(["bash", "-eo", "pipefail", "-c", line + "\necho REACHED"], cwd=tmp / "work",
                       capture_output=True, text=True)
    return r.returncode, "REACHED" in r.stdout

lines = []
for wf in sorted((REPO / ".github/workflows").glob("*.yml")):
    for text in wf.read_text(encoding="utf-8").splitlines():
        m = UNPACK.match(text)
        if m:
            lines.append((wf.name, m.group(1).strip(), m.group(2), m.group(3)))
check("the workflows that restore a published set are found", len(lines) >= 5)
for wf, line, name, into in lines:
    code, reached = run(line, name, into, whole=False)
    check(f"{wf}: half a tarball stops the step ({line})", code != 0 and not reached)
    code, reached = run(line, name, into, whole=True)
    check(f"CONTROL {wf}: a whole one goes on", code == 0 and reached)

old = "tar xzf subs.tar.gz && rm -f subs.tar.gz"
code, reached = run(old, "subs.tar.gz", None, whole=False)
check("CONTROL: the old line went on with half a set", code == 0 and reached)
subs = (REPO / ".github/workflows/subtitles.yml").read_text(encoding="utf-8")
check("a download that failed is not followed by an unpack of what it left",
      "-O subs.tar.gz || true" not in subs)
sys.exit(0 if ok else 1)
