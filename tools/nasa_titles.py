"""A NASA upload's title, without the tape number it is filed under.

About 370 items from Johnson Space Center and the Space Station are named for
their file: "jsc2023m000160 NASAs SpaceX Crew-6 Flight Day 3 Highlights 230904."
They are modern, so they led every grid sorted by Newest. The item's archive id
carries the same words whole, where the title has sometimes lost them already
("iss059m261301459 JSC"), so the words come from the id.
"""
import re

CODE = re.compile(r"^(?:jsc|iss|ksc|msfc)\d{2,4}m\d{3,}[\s_-]*", re.I)
_EXT = re.compile(r"(?:[\s_.-]*(?:mxf|mp4|mov|srt|thumb|jpg|thumbnail|in[\s_-]?4k))+$", re.I)
_LEAD_DATE = re.compile(r"^(?:(\d{4})[_ ](\d{2})_?(\d{2})|(\d{1,2})-(\d{1,2})-(\d{2,4})|(\d{2})(\d{2})(\d{2}))[_ -]+(?=\D)")
_TAIL = re.compile(r"[\s_.-]+(?:\d{7,}|(\d{4})[_ ](\d{2})_?(\d{2})|(\d{1,2})[-.](\d{1,2})[-._](\d{2,4})|(\d{2})(\d{2})(\d{2}))\.?$")
_MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August",
           "September", "October", "November", "December"]


def _day(m):
    """"May 10" from whichever date form matched; the year is its own field."""
    g = m.groups()
    month, day = (g[1], g[2]) if g[0] else (g[3], g[4]) if g[3] else (g[7], g[8])
    if not month or not 1 <= int(month) <= 12 or not 1 <= int(day) <= 31:
        return None
    return f"{_MONTHS[int(month) - 1]} {int(day)}"


def clean(title, archive_id):
    """The readable title, or None when this is not one of these uploads."""
    if not CODE.match(title or ""):
        return None
    for source in (archive_id or "", title):
        if not CODE.match(source):
            continue
        t = _EXT.sub("", CODE.sub("", source))
        day = None
        for _ in range(3):
            m = _TAIL.search(t)
            if not m:
                break
            day = day or (_day(m) if any(m.groups()) else None)
            t = _EXT.sub("", t[:m.start()])
        m = _LEAD_DATE.match(t)
        if m:
            day = day or _day(m)
            t = t[m.end():]
        if "_" not in t and " " not in t:            # named with hyphens throughout
            t = t.replace("-", " ")
        t = re.sub(r"\s+", " ", t.replace("_", " ")).strip(" -.,")
        t = re.sub(r"\bNASAs\b", "NASA's", t)
        t = re.sub(r"^JSC (?:\d{4} \d{4} )", "", t)
        if len(re.findall(r"[A-Za-z]", t)) < 4:
            continue
        # A weekly show is told apart only by its day.
        if day and not re.search(r"\d", t) and (re.search(r"\bweekly\b", t, re.I) or len(t.split()) <= 2):
            t = f"{t}, {day}"
        return t[0].upper() + t[1:]
    return None
