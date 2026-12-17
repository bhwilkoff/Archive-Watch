#!/usr/bin/env python3
"""Which copy plays when one will not: Swift's CopyPlan, on the cases of Android's
CopyPlanTest.kt. Compiles the rule out of the app's own file. Run on a Mac:
python3 tools/test_copy_plan.py
"""
import pathlib, re, subprocess, sys, tempfile
ROOT = pathlib.Path(__file__).resolve().parent.parent / "ArchiveWatch/ArchiveWatch/Services"
plan = (ROOT / "ArchiveFallback.swift").read_text()
plan = plan[plan.index("enum CopyPlan {"):plan.index("/// One title's search")]
src = (ROOT / "ArchiveVersions.swift").read_text()
dur = re.search(r"    static func duration\(.*?\n    \}\n", src, re.S).group(0)
main = '''
import Foundation
enum ArchiveVersions {
    struct Version { var name = "", sizeBytes: Int64 = 0, isDerivative = false, sourceItemID = "", isOtherUpload = false,
                     original = "", seconds: Double?
        var choiceKey: String { isOtherUpload ? "@\\(sourceItemID):\\(name)" : name } }
''' + dur + "}\n" + plan + '''
func v(_ n: String, _ mb: Int64, _ o: String? = nil, _ item: String = "film", _ s: Double? = 5400) -> ArchiveVersions.Version {
    .init(name: n, sizeBytes: mb * 1_000_000, isDerivative: (o ?? n) != n, sourceItemID: item,
          isOtherUpload: item != "film", original: o ?? n, seconds: s) }
let master = v("a.mp4", 2000), h264 = v("a.ia.mp4", 800, "a.mp4"), small = v("a_512kb.mp4", 300, "a.mp4")
let twin = v("b.ia.mp4", 700, "b.mp4", "twin", 5420), trailer = v("t.ia.mp4", 900, "t.mp4", "other", 180)
let unknown = v("u.mp4", 900, "u.mp4", "other2", nil), reel2 = v("reel2.mp4", 1900)
let all = [master, reel2, trailer, unknown, h264, twin, small]
func order(_ f: String, _ t: [String] = []) -> [String] {
    CopyPlan.order(all, failed: f, runtime: nil, tried: Set([f] + t)).map(\\.choiceKey) }
var bad = 0
func check(_ n: String, _ a: [String], _ b: [String]) { if a != b { bad += 1; print("FAIL", n, a) } else { print("PASS", n) } }
check("a lighter copy, then another upload, then the rest", order("a.mp4"), ["a.ia.mp4", "@twin:b.ia.mp4", "a_512kb.mp4"])
check("a tried copy is not tried again", order("a.mp4", ["a.ia.mp4", "@twin:b.ia.mp4"]), ["a_512kb.mp4"])
check("a reel is never answered with another reel", order("reel2.mp4"), ["@twin:b.ia.mp4"])
let huge = v("4k.ia.mp4", 3600, "4k.mp4", "uhd", 5400)
check("a far heavier upload comes last", CopyPlan.order(all + [huge], failed: "a.mp4", runtime: nil, tried: ["a.mp4"]).map(\\.choiceKey),
      ["a.ia.mp4", "@twin:b.ia.mp4", "a_512kb.mp4", "@uhd:4k.ia.mp4"])
check("with no length, another upload is not guessed",
      CopyPlan.order([twin], failed: "gone.mp4", runtime: nil, tried: ["gone.mp4"]).map(\\.choiceKey), [])
check("lengths", ["5534.12", "1:32:14", "", "x"].map { ArchiveVersions.duration($0).map { String($0) } ?? "nil" },
      ["5534.12", "5534.0", "nil", "nil"])
exit(bad == 0 ? 0 : 1)
'''
# Roku's copy of the rule runs only on a Roku (contentId selftest:copyplan): its cases must be these.
brs = (ROOT.parents[2] / "roku/components/CopyPlan.brs").read_text()
for want in re.findall(r'check\("([^"]+)", .*?\[((?:"[^"]*"(?:, )?)*)\]\)\n', main[main.index("var bad"):], re.S)[:-1]:
    line = " ".join(w.split(":")[-1] for w in re.findall(r'"([^"]*)"', want[1]))
    assert f'w: "{line}"' in brs, f"Roku's CopyPlan has no case answering {line!r}"
with tempfile.TemporaryDirectory() as d:
    f = pathlib.Path(d) / "main.swift"; f.write_text(main)
    r = subprocess.run(["xcrun", "swiftc", str(f), "-o", d + "/t"], capture_output=True, text=True)
    if r.returncode: print(r.stderr[-1500:]); sys.exit(1)
    r = subprocess.run([d + "/t"], capture_output=True, text=True); print(r.stdout, end=""); sys.exit(r.returncode)
