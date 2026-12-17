#!/usr/bin/env python3
"""One episode, one row: what folds, what only loses a number, and what is left alone."""
import fold_episodes as F


def ep(aid, title, secs=1800, placed=False, n=1):
    return {"archiveID": aid, "title": title, "runtimeSeconds": secs, "airDate": "1959-01-01" if placed else None,
            "seasonNumber": 1, "episodeNumber": n}


def run(show, *rows):
    d, al = {"title": show, "episodesCount": len(rows), "seasons": [{"episodes": list(rows)}]}, {}
    F.fold(d, al)
    left = [(e["archiveID"], e["episodeNumber"]) for e in d["seasons"][0]["episodes"]]
    assert d["episodesCount"] == len(left)
    again = [dict(e) for e in d["seasons"][0]["episodes"]]
    F.fold(d, al)
    assert d["seasons"][0]["episodes"] == again, "not idempotent"
    return left, al


SAME = [("Lock-Up", "The Failure", "Failure", "x"), ("Annie Oakley", "Gunplay", "Gunplay", "x"),
        ("Stories of the Century", "Belle Starr", "Stories of the Century TV", "c-s01e01-belle-starr"),
        ("The Lone Ranger", "The Lone Ranger Fights On", "Fights On", "x"),
        ("One Step Beyond", "Twelve Hours to Live", "12 Hours to Live", "x"),
        ("The Dick Van Dyke Show", "4½", "4 and a Half", "x"), ("Mister Ed", "George Burns Meets Mister Ed", "George Burns Meets Mr Ed", "x"),
        ("One Step Beyond", "The Riddle", "▶ One Step Beyond The Riddle", "x")]
for show, a, b, aid in SAME:
    left, al = run(show, ep(aid, b), ep("placed", a, placed=True))
    assert left == [("placed", 1)] and al == {aid: "placed"}, (show, a, b, left)
# Another episode under a number that is not its own keeps its row and loses the number.
for show, a, b in (("Starsky & Hutch", "Gillian", "Murder At Sea Part I"), ("The Cisco Kid", "Convict Story", "Cattle Rustling"),
                   ("Branded", "The Mission Part 1", "The Mission Part 2"), ("Topper", "George's Old Flame", "TV Series")):
    left, al = run(show, ep("x", b), ep("placed", a, placed=True))
    assert left == [("x", None), ("placed", 1)] and not al, (show, left)
# Nobody vouches for either: both stay as they are, unless they run the same measured length.
assert run("Ozzie", ep("a", "Boys Day", 1178), ep("b", "Young City Officials", 1645)) == ([("a", 1), ("b", 1)], {})
assert run("Lock-Up", ep("a", "Case of Fred Crotty", 1558), ep("b", "The Case of Frank Corry", 1558))[0] == [("a", 1)]
assert len(run("Q", ep("a", "Alpha", 1800), ep("b", "Beta", 1800))[0]) == 2, "a round half hour is not a measurement"
# Black and white stands for both (Decision 158), and uploads numbered differently are never one.
assert run("B", ep("s01e01-gold-colorized", "Gold"), ep("s01e01-gold", "Gold"))[0] == [("s01e01-gold", 1)]
assert len(run("S", ep("s-01-e-03", "Puppy Love", placed=True), ep("s-01-e-02", "Puppy Love"))[0]) == 2
print("PASS: doubled episodes")
