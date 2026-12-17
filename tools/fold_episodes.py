#!/usr/bin/env python3
"""One episode, one row. Two uploads of an episode stood side by side under one
number ("Failure" and "The Failure", both S1 E4), and a file whose place in the
uploader's list is not its place in the show wore another episode's number.

Within a season, rows that share a number: a row is folded into another only on
evidence that they are the same episode; a row that is not keeps its place and
loses the number when TVmaze gives that number to the other one. A folded id goes
to shared/editorial/episode_aliases.json, so a favorite or a link still opens.
Called by clean_series_titles.py, after the TV builders.
"""
import re
from collections import defaultdict

_JUNK = {"tv", "series", "pd", "colorized", "colorised", "colorzi", "colorzied", "color", "episode", "ep", "low", "hd", "sd",
         "the", "a", "an", "of", "and", "in", "pilot", "aka", "season", "xvid", "avi", "mkv", "mp4", "full"}
_WORDS = {w: str(n) for n, w in enumerate(
    "zero one two three four five six seven eight nine ten eleven twelve".split())}
_WORDS |= {"ii": "2", "iii": "3", "iv": "4", "mister": "mr", "lieutenant": "lt"}
_SXE = re.compile(r"s-?0?(\d{1,2})[-_ ]?e-?0?(\d{1,3})(?!\d)", re.I)


def tokens(title, show=""):
    """The words that name an episode: not the show's, not the upload's."""
    def words(t):
        t = re.sub(r"\([^)]*\)|\bS\d\d?(?:E\d+)?\b|['’]", "", t or "").replace("½", " and a half").lower()
        return {_WORDS.get(w, w) for w in re.findall(r"[a-z0-9]+", t)} - _JUNK
    # "The Lone Ranger Fights On" loses its show; a title that is ONLY the show's words names nothing.
    return words(title) - words(show)


def _own_number(aid):
    """The S and E the upload itself carries, from its token when it is a file of an item."""
    m = _SXE.search(aid.split("@", 1)[1] if "@" in aid else aid)
    # "S1E512HOURSTOLIVE" is episode 5, run into its title: not a number to argue with.
    return (int(m[1]), int(m[2])) if m and int(m[2]) < 100 else None


def same_episode(x, y, show=""):
    """Is `x` another copy of `y`, which stands under the same number?"""
    nx, ny = _own_number(x["archiveID"]), _own_number(y["archiveID"])
    if nx and ny and nx != ny:
        return False
    tx, ty = tokens(x.get("title"), show), tokens(y.get("title"), show)
    if {w for w in tx if w.isdigit()} != {w for w in ty if w.isdigit()} and tx and ty:
        return False
    if tx and ty:
        if len(tx & ty) / len(tx | ty) >= 0.5:
            return True
    elif ty:
        aid = x["archiveID"].lower()
        if all(w in aid for w in ty) or nx == (y.get("seasonNumber"), y.get("episodeNumber")):
            return True
    # A measured length, not TVmaze's round 30 or 60 minutes.
    a, b = x.get("runtimeSeconds") or 0, y.get("runtimeSeconds") or 0
    return a > 600 and b > 600 and a % 300 and b % 300 and abs(a - b) <= 2


def _rank(e):
    """The copy that stays: the one TVmaze places, then black and white (Decision 158)."""
    return (not e.get("airDate"), "colori" in e["archiveID"].lower() or "colorz" in e["archiveID"].lower())


def fold(d, aliases):
    """Fold a spine in place, adding to `aliases` -> (rows folded, numbers taken off)."""
    show, folded, cleared = d.get("title") or "", 0, 0
    for s in d.get("seasons") or []:
        here = {e["archiveID"] for e in s.get("episodes") or [] if e.get("archiveID")}
        gone = {a for a in here if aliases.get(a) in here}
        groups = defaultdict(list)
        for e in s.get("episodes") or []:
            if e.get("archiveID") and e["archiveID"] not in gone and e.get("episodeNumber") is not None:
                groups[e["episodeNumber"]].append(e)
        for rows in groups.values():
            kept = []
            for e in sorted(rows, key=_rank):
                twin = next((k for k in kept if same_episode(e, k, show)), None)
                if twin:
                    aliases[e["archiveID"]] = twin["archiveID"]
                    gone.add(e["archiveID"])
                else:
                    if kept and kept[0].get("airDate") and not e.get("airDate"):
                        e["episodeNumber"] = None
                        cleared += 1
                    kept.append(e)
        if gone:
            s["episodes"] = [e for e in s["episodes"] if e.get("archiveID") not in gone]
            folded += len(gone)
    if folded and isinstance(d.get("episodesCount"), int):
        d["episodesCount"] -= folded
    return folded, cleared
