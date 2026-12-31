#!/usr/bin/env python3
"""The Roku channel keeps the look its design document binds, as far as source can show it.

MEASURES (design): a person on a Roku sees one typeface, the titles of the row they are on, and a still that stands on its own title
IF RED (2): fix the line it names, or change ROKU-DESIGN first
SEEN RED: roku/components/GridTile.brs: `if ready then AWSeatArt(m.art, 0, 0, m.plate.width, m.plate.height, "foot")` -> `if ready then print "loaded"`
EXPECTS: docs/ROKU-DESIGN.md: "Art of another shape stands on its caption."
SOURCE RULE: nothing runs a Roku in CI, so this reads the components for shapes that were on the screen once and were refused.

    python3 tools/test_roku_design_lint.py
"""
import contextlib
import io
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import roku_design_lint as lint


def findings(root=None):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        lint.main(root)
    return out.getvalue().strip().splitlines()[:-1]


def of(name, source):
    with tempfile.TemporaryDirectory() as d:
        (Path(d) / name).write_text(source)
        return [f for f in findings(Path(d)) if f]


fails = [f for f in findings() if f]
if not list(lint.ROOT.glob("*Screen.brs")):
    fails.append("the lint found no screens to read")
SEATS = 'sub onArtLoaded()\n  AWSeatArt(m.art, 0, 0, 1, 1, "foot")\nend sub\n'
BUTTON = 'b = m.group.CreateChild("Button")'
for what, name, source, wrong in [
    ("a button in Roku's font", "A.brs", BUTTON + "\nb.height = 66", True),
    ("the same, with a comment after it", "A.brs", BUTTON + "  ' a pill\nb.height = 66", True),
    ("a button in the app's font", "A.brs", BUTTON + "\nAWChipFont(b)", False),
    ("bare minutes", "A.brs", 'x = fmt(mins) + "m left"', True),
    ("a still left floating", "GridTile.brs", "sub onArtLoaded()\n  x = 1\nend sub", True),
    ("a still that floats once its tile grows", "GridTile.brs", SEATS + "sub setSize(w, h)\nend sub", True),
    ("a still on its caption", "GridTile.brs", SEATS + SEATS.replace("onArtLoaded()", "setSize(w, h)"), False),
    ("a lit row that runs off the screen", "A.brs", 'm.grid.vertFocusAnimationStyle = "floatingFocus"', True),
]:
    if bool(of(name, source)) != wrong:
        fails.append(f"the lint {'missed' if wrong else 'refused'} {what}")
for f in fails:
    print("FAIL", f)
print("PASS" if not fails else f"{len(fails)} failed")
sys.exit(1 if fails else 0)
