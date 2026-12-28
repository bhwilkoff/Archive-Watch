#!/usr/bin/env python3
"""The site serves no file of a hidden title, and keeps every file of a shown one.

What a person would notice: the subtitles of a film the catalog hides for
copyright, or of a removed one, still open at archivewatch.org/subs/<id>/; or a
shown film that lost its captions. If this fails, the deploy step is wrong: fix
`plan` before the next deploy. Run: python3 tools/test_drop_hidden_site_files.py
"""
import json, subprocess, sys, tempfile
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import drop_hidden_site_files as D

TOOL = Path(D.__file__)
ok = True
def check(label, cond):
    global ok
    print(("PASS " if cond else "FAIL ") + label); ok &= bool(cond)

def ep(aid):
    return {"archiveID": aid}
def spine(slug, *eps):
    return {"seriesID": slug, "seasons": [{"episodes": [ep(e) for e in eps]}]}
def subs_url(aid):
    return f"https://archivewatch.org/subs/{aid}/master.m3u8"

items = [
    {"archiveID": "shown-film", "subtitleHLS": subs_url("shown-film")},
    {"archiveID": "shown-no-track"},
    {"archiveID": "modern-film", "excluded": True, "rightsAudit": "modern_copyright_confirmed"},
    {"archiveID": "claimed-film", "excluded": True, "copyrightClaimEvidence": {"via": "RE1"}},
    {"archiveID": "removed-film", "excluded": True, "excludedReason": "takedown"},
    {"archiveID": "dead-file", "excluded": True, "livenessDead": True},
    {"archiveID": "dead-after-unhide", "excluded": True, "rightsAudit": "unhidden_safe_pd_age", "playbackDead": True},
    {"archiveID": "card-hidden-episode-shown", "excluded": True, "rightsAudit": "no_evidence"},
    {"archiveID": "series:claimed-show", "seriesID": "claimed-show", "excluded": True,
     "copyrightClaimEvidence": {"via": "RE2"}},
    {"archiveID": "series:yearless-show", "seriesID": "yearless-show", "excluded": True, "rightsAudit": "no_evidence"},
    {"archiveID": "series:shown-show", "seriesID": "shown-show"},
]
table = {"listed-unknown": {"date": "2026-12-23", "case": "TD-TEST0001"},
         "bundle@e02": {"date": "2026-12-23", "case": "TD-TEST0002"}}
spines = {"claimed-show": spine("claimed-show", "claimed-ep-1", "shared-ep"),
          "yearless-show": spine("yearless-show", "yearless-ep-1"),
          "shown-show": spine("shown-show", "shown-ep-1", "shared-ep", "card-hidden-episode-shown")}
subs = {"shown-film", "shown-no-track", "modern-film", "claimed-film", "removed-film", "dead-file",
        "dead-after-unhide", "card-hidden-episode-shown", "claimed-ep-1", "shared-ep", "yearless-ep-1",
        "shown-ep-1", "listed-unknown", "bundle@e01", "bundle@e02", "nobody-knows"}
out, slugs = D.plan(items, table, subs, spines)

check("a film hidden for copyright loses its subtitles", "modern-film" in out)
check("so does one hidden under a claim", "claimed-film" in out)
check("so does a removed one", "removed-film" in out)
check("a listed item goes even when the catalog does not know it", "listed-unknown" in out)
check("a listed file goes alone", "bundle@e02" in out and "bundle@e01" not in out)
check("a show hidden under a claim loses its spine", slugs == {"claimed-show"})
check("and its episodes' subtitles", "claimed-ep-1" in out)
check("CONTROL: a shown film keeps its subtitles", "shown-film" not in out and "shown-no-track" not in out)
check("CONTROL: a dead file says nothing against the film", "dead-file" not in out and "dead-after-unhide" not in out)
check("CONTROL: an episode a shown show still plays keeps them", "shared-ep" not in out
      and "card-hidden-episode-shown" not in out and "shown-ep-1" not in out)
check("CONTROL: a show hidden only for want of a year keeps its spine and episodes",
      "yearless-show" not in slugs and "yearless-ep-1" not in out)
check("CONTROL: a folder nobody can place is left alone", "nobody-knows" not in out)

def site(names, catalog):
    tmp = Path(tempfile.mkdtemp())
    for n in names:
        (tmp / "site/subs" / n).mkdir(parents=True)
        (tmp / "site/subs" / n / "master.m3u8").write_text("#EXTM3U\n")
    (tmp / "site/series").mkdir()
    for slug, s in spines.items():
        (tmp / f"site/series/{slug}.json").write_text(json.dumps(s))
    (tmp / "catalog.json").write_text(json.dumps({"items": catalog}))
    r = subprocess.run([sys.executable, str(TOOL), "--site", str(tmp / "site"), "--catalog", str(tmp / "catalog.json")],
                       capture_output=True, text=True)
    return tmp / "site", r

spines["shorts"] = {"seriesID": "shorts", "genres": ["Comedy"], "seasons": [{"episodes": [
    {"archiveID": "shorts@e1", "title": "Boxing Gloves (1929)"}, {"archiveID": "shorts@e2", "title": "Bear Shooters (1930)"}]}]}
s, r = site(subs - {"listed-unknown", "bundle@e01", "bundle@e02"}, items)
check("a hidden episode leaves a shown show's spine, and its neighbor stays (Decision 211)",
      [e["archiveID"] for e in json.loads((s / "series/shorts.json").read_text())["seasons"][0]["episodes"]] == ["shorts@e2"])
check("the built site loses the hidden folders and the hidden spine", r.returncode == 0
      and not (s / "subs/modern-film").exists() and not (s / "subs/claimed-ep-1").exists()
      and not (s / "series/claimed-show.json").exists())
check("CONTROL: and keeps the shown ones", (s / "subs/shown-film/master.m3u8").exists()
      and (s / "subs/dead-file").exists() and (s / "series/shown-show.json").exists()
      and (s / "series/yearless-show.json").exists())
s, r = site({"modern-film", "claimed-film", "shown-film"}, items)
check("more than half the folders hidden is refused, and nothing is removed", r.returncode == 1
      and (s / "subs/modern-film").exists() and (s / "series/claimed-show.json").exists())
sys.exit(0 if ok else 1)
