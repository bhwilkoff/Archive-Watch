#!/usr/bin/env python3
"""A to Z files a title at its first word, with the SAME rule in Swift and Kotlin."""
import re
import sqlite3
from pathlib import Path

R = Path(__file__).resolve().parent.parent
swift = re.search(r'static let titleOrder = #"(.+?)"#\n', (R / "ArchiveWatch/ArchiveWatch/Store/CatalogDB.swift").read_text()).group(1)
kotlin = re.search(r'const val TITLE_ORDER = """(.+?)"""\n',
                   (R / "android/app/src/main/java/app/archivewatch/android/data/CatalogDatabase.kt").read_text()).group(1)
assert swift == kotlin, "Swift and Kotlin file a title differently"
for f, n in (("ArchiveWatch/ArchiveWatch/Store/CatalogDB.swift", r"\(Self.titleOrder) NOT GLOB '[A-Za-z]*', \(Self.titleOrder) COLLATE"),
             ("android/app/src/main/java/app/archivewatch/android/data/CatalogDatabase.kt", "$TITLE_ORDER NOT GLOB '[A-Za-z]*', $TITLE_ORDER COLLATE")):
    assert (R / f).read_text().count(n) == 2, f"{f}: A to Z and Z to A both use the rule"

db = sqlite3.connect(":memory:")
db.execute("CREATE TABLE items (title TEXT)")
WANT = ["Adventure", "\"Berlin: Symphony of a Great City\"", "(Broken) Blossoms", "A Corner in Wheat", "An Eastern Westerner",
        "“Far East”", "The General", "'Neath the Arizona Skies", "Nosferatu", "The \"Quoted\" Film", "A-Haunting We Will Go",
        "Theodora", "There It Is", "¿Who Is Zero?"]
LAST = ["The $64,000 Question", "000673 SF", "26 Men", "国立映画アーカイブ"]
WANT.sort(key=lambda t: {"A-Haunting We Will Go": "a-haunting"}.get(t, re.sub(r'^(the|an|a) ', "", t.lower().lstrip(' "\'“”‘’(¿')).lstrip('"')))
db.executemany("INSERT INTO items VALUES (?)", [(t,) for t in reversed(LAST + WANT)])
got = [t for t, in db.execute(f"SELECT title FROM items i ORDER BY {swift} NOT GLOB '[A-Za-z]*', {swift} COLLATE NOCASE ASC, i.title COLLATE NOCASE ASC")]
WANT += LAST
assert got == WANT, "\n".join(f"{g!r:45} want {w!r}" for g, w in zip(got, WANT) if g != w)
assert got[0] == "A-Haunting We Will Go" and got.index("The General") == got.index("“Far East”") + 1
# The rule for a list in memory, compiled out of the app's own file.
import subprocess  # noqa: E402
import tempfile  # noqa: E402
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
print(f"PASS: {len(WANT)} titles filed at their first word, one rule in both languages")
