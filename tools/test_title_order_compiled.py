#!/usr/bin/env python3
"""The A to Z rule for a list in memory, compiled out of the app's own file and run on
the cases of Android's TitleOrderTest.kt. Needs a Mac; test_title_order.py holds the SQL."""
import re
import subprocess
import tempfile
from pathlib import Path

R = Path(__file__).resolve().parent.parent
# The rule for a list in memory, compiled out of the app's own file.
kt = (R / "android/app/src/test/java/app/archivewatch/android/data/TitleOrderTest.kt").read_text()
lists = [re.sub(r"\s+", " ", re.search(rf"val {n} = listOf\((.+?)\)\n", kt, re.S).group(1)) for n in ("want", "last")]
main = f"""let want = [{lists[0]}], last = [{lists[1]}]
let up = TitleOrder.sorted(Array((last + want).reversed())) {{ $0 }}
let down = TitleOrder.sorted(want + last, descending: true) {{ $0 }}
precondition(up == want + last, "\\(up)"); precondition(down == want.reversed() + last.reversed(), "\\(down)")
"""
with tempfile.TemporaryDirectory() as d:
    (Path(d) / "main.swift").write_text((R / "ArchiveWatch/ArchiveWatch/Services/TitleOrder.swift").read_text() + main)
    subprocess.run(["xcrun", "swiftc", "-o", f"{d}/t", f"{d}/main.swift"], check=True, capture_output=True)
    r = subprocess.run([f"{d}/t"], capture_output=True, text=True)
    assert r.returncode == 0, r.stderr[:600]
print("PASS: the Swift list rule files the same titles as the Kotlin test")
