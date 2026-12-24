#!/usr/bin/env python3
"""A film asked for twice in a row plays twice (Roku).

Measures: the player starts a film when the scene writes `playUrl`, so every
write has to reach `onUrl`. SceneGraph tells a field's observers only when the
value CHANGES unless the field says alwaysNotify, and a channel's break draws
its one or two commercials from the pool with replacement (weaveBreaks), so
one break in 120 asks for the same address twice. The second write then
started nothing: the scene had moved its queue on, the Video node sat at
`finished`, and no `ended` came to move it again. The channel stayed black
until the viewer pressed Back.

This replays the scene's own writes against the field as PlayerScreen.xml
declares it, by SceneGraph's rule. If it fails: put alwaysNotify back on
`playUrl`, or make every launch site clear the field before it writes.

    python3 tools/test_roku_same_url_plays.py
"""
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
XML = ROOT / "roku/components/PlayerScreen.xml"
SCENE = (ROOT / "roku/components/MainScene.brs").read_text()

fails = []


def check(label, ok, detail=""):
    print(("PASS " if ok else "FAIL ") + label + (f" — {detail}" if detail and not ok else ""))
    if not ok:
        fails.append(label)


field = next(f for f in ET.parse(XML).getroot().iter("field") if f.get("id") == "playUrl")
check("writing playUrl is what starts a film", field.get("onChange") == "onUrl", str(field.attrib))


class Field:
    """One interface field, by SceneGraph's rule for telling its observers."""

    def __init__(self, always):
        self.always, self.value, self.starts = always, "", []

    def write(self, value):
        changed = value != self.value
        self.value = value
        # onUrl itself returns at once for an empty address.
        if (changed or self.always) and value:
            self.starts.append(value)


def body(name):
    m = re.search(rf"^sub {name}\(.*?^end sub", SCENE, re.S | re.M)
    return m.group(0) if m else ""


# The scene's side, read from the scene: a channel item is started by one
# write of its address, and nothing clears the field between two items.
item = body("playChannelItem")
check("a channel item is started by writing its address", "m.player.playUrl = it.url" in item)
clears_first = bool(re.search(r'm\.player\.playUrl = ""', item))
draws = re.search(r"for k = 1 to n\s+a = ads\[Rnd\(ads\.Count\(\)\) - 1\]", SCENE)
check("a break draws each commercial from the whole pool", bool(draws))

AD = "https://archive.org/download/VicksNyquil/VicksNyquil.mp4"
f = Field(field.get("alwaysNotify") == "true")
for url in (AD, AD):                 # one break, the same commercial drawn twice
    if clears_first:
        f.write("")
    f.write(url)
check("the same commercial drawn twice in a break plays twice", len(f.starts) == 2,
      f"{len(f.starts)} start(s) for 2 writes: the channel stops on a black screen")

# Leaving the player must still start nothing.
before = len(f.starts)
f.write("")
f.write("")
check("clearing the address on the way out starts nothing", len(f.starts) == before)

print("all passed" if not fails else f"{len(fails)} FAILED")
sys.exit(1 if fails else 0)
