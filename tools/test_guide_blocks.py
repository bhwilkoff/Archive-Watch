#!/usr/bin/env python3
"""A guide row's blocks start where their times fall (GuideChannel.blocks).

Compiles the shipped function out of Models/Channels.swift and gives it twenty
seven-minute cartoons with the schedule's 90-second gap after each. The control
is the old layout, blocks stacked end to end, which must drift. Needs a Mac.
"""
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

SRC = Path(__file__).resolve().parent.parent / "ArchiveWatch/ArchiveWatch/Models/Channels.swift"
HEAD = """import Foundation
struct ScheduledProgram: Identifiable { let id = UUID(); let start: Date; let end: Date }
enum GuideChannel {}
"""
MAIN = """
let t0 = Date(timeIntervalSince1970: 0), ppm: CGFloat = 8
var t = t0, slots: [ScheduledProgram] = []
for _ in 0..<20 { slots.append(.init(start: t, end: t.addingTimeInterval(420))); t = t.addingTimeInterval(510) }
let blocks = GuideChannel.blocks(slots, from: t0, to: t0.addingTimeInterval(10800),
                                 pointsPerMinute: ppm, spacing: 4, minWidth: 18)
var x: CGFloat = 0, worst: CGFloat = 0, stacked: CGFloat = 0, drift: CGFloat = 0
for b in blocks {
    x += b.lead
    let want = CGFloat(b.slot.start.timeIntervalSince(t0) / 60) * ppm
    worst = max(worst, abs(x - want)); drift = max(drift, abs(stacked - want))
    x += b.width + 4; stacked += b.width + 4
}
print("\\(blocks.count) blocks, worst error \\(worst)pt; stacked end to end \\(drift)pt")
exit(blocks.count == 20 && worst < 0.01 && drift > 100 ? 0 : 1)
"""

if not shutil.which("xcrun"):
    sys.exit("needs a Mac with Xcode")
s = SRC.read_text()
a = s.index("struct GuideBlock: Identifiable")
b = s.index("    /// The guide in the viewer's order", a)
with tempfile.TemporaryDirectory() as d:
    f = Path(d) / "main.swift"
    f.write_text(HEAD + s[a:b] + "}\n" + MAIN)
    subprocess.run(["xcrun", "swiftc", str(f), "-o", f"{d}/t"], check=True)
    r = subprocess.run([f"{d}/t"], capture_output=True, text=True)
print(("PASS: " if r.returncode == 0 else "FAIL: ") + r.stdout.strip())
sys.exit(r.returncode)
