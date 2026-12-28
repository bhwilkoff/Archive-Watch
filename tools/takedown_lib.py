#!/usr/bin/env python3
"""One list, every kind of content (docs/TAKEDOWNS.md, Decision 175).

shared/editorial/takedowns.json holds one line per thing removed, keyed by:

    <item>            an archive.org item: its catalog card, and every episode
                      or file served from it
    <item>@<token>    one file of a whole-series item, and nothing else in it
    series:<slug>     a whole show: its card, spine and every episode

A line may carry "until": the year it stops holding, because its work leaves
copyright then. Lines with "rule" are written by audit_tv_rights (Decision 179),
which keeps them in step with the record; a person's lines are never touched.

This repository is public, so a line holds a date and a case number and never
a person. Who asked is in the private case record (worker/src/takedown.js).

Run directly it strips the spines and reports what it removed; remediate_catalog
calls strip_spines on every build, so a spine rebuilt from TVmaze cannot bring
an episode back.
"""
import datetime as dt
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from us_date import us_today  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
SEP = "@"


def path(repo=None) -> Path:
    return (repo or REPO) / "shared/editorial/takedowns.json"


def load(repo=None) -> dict:
    p = path(repo)
    table = json.loads(p.read_text(encoding="utf-8")) if p.exists() else {}
    year = us_today().year
    return {k: v for k, v in table.items() if not k.startswith("_") and v.get("until", year + 1) > year}


def write_rule_lines(claims, held, repo=None):
    """Bring the rule's lines into step: `claims` {id: {case, until}} is what the
    record says now, `held` the files that could be asked. A line for a file that
    is not in a spine is left alone: nobody asked about it. Returns (added, dropped)."""
    p = path(repo)
    table = json.loads(p.read_text(encoding="utf-8"))
    dropped = [k for k, v in table.items() if isinstance(v, dict) and v.get("rule") and k in held and k not in claims]
    for k in dropped:
        del table[k]
    added = [k for k in claims if k not in table]
    for k, v in claims.items():
        if k in added or table[k].get("rule"):
            table[k] = {"date": table.get(k, {}).get("date") or dt.date.today().isoformat(), **v, "rule": "file"}
    if added or dropped:
        p.write_text(json.dumps(table, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return len(added), len(dropped)


def item_of(aid: str) -> str:
    return (aid or "").split(SEP, 1)[0]


def blocked(aid, table, source=None) -> bool:
    """True if this id is listed, or the item it lives in is. A listed file
    (`X@e01`) blocks that file alone: the item's other files stay."""
    if not aid:
        return False
    return aid in table or item_of(aid) in table or (source or "") in table


def hidden_by_title(ep, spine) -> bool:
    """An episode hidden for what it is, as a film would be: a slur in its title
    (Decision 209), or a racist film (Decision 210): in a cartoon collection, listed
    by its own id, or titled with a film's name AND year ("Boxing Gloves (1929)").
    Any other show's episode only shares a name with a film."""
    import remediate_catalog as R
    it = {"archiveID": ep.get("archiveID"), "title": ep.get("title"), "contentType": "animation",
          "year": ep.get("year") or spine.get("yearStart")}
    if R.slur_in_title(it) or it["archiveID"] in R._racist_table()["add"]:
        return True
    dated = re.fullmatch(r"(.+?)\s*\((1[89]\d\d)\)", ep.get("title") or "")
    if dated and R.racist_film({**it, "title": dated.group(1), "contentType": "short-film", "year": int(dated.group(2))}):
        return True
    return bool("Animation" in (spine.get("genres") or []) and R.racist_film(it))


def strip_spines(table=None, repo=None) -> dict:
    """Remove from series/*.json, in place, the listed episodes and the ones
    `hidden_by_title` names. A show left with no episodes, or listed itself, loses
    its spine file. Returns {"episodes": n, "emptied": [slug, ...]}."""
    repo = repo or REPO
    table = load(repo) if table is None else table
    out = {"episodes": 0, "emptied": []}
    for f in sorted((repo / "series").glob("*.json")):
        spine = json.loads(f.read_text(encoding="utf-8"))
        slug = spine.get("seriesID") or f.stem
        seasons = spine.get("seasons") or []
        had = sum(len(s.get("episodes") or []) for s in seasons)
        if f"series:{slug}" in table:
            out["episodes"] += had
            out["emptied"].append(slug)
            f.unlink()
            continue
        gone = 0
        for s in seasons:
            eps = s.get("episodes") or []
            keep = [e for e in eps
                    if not blocked(e.get("archiveID"), table, e.get("sourceID"))
                    and not hidden_by_title(e, spine)]
            gone += len(eps) - len(keep)
            s["episodes"] = keep
        if not gone:
            continue
        out["episodes"] += gone
        if gone == had:
            out["emptied"].append(slug)
            f.unlink()
            continue
        spine["seasons"] = [s for s in seasons if s.get("episodes")]
        if "episodesCount" in spine:
            spine["episodesCount"] = had - gone
        f.write_text(json.dumps(spine, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return out


def hidden_series_slugs(items) -> set:
    """Series under a claim a reader can open, or hidden as racist (Decision 210). Not every hidden card: 32 are hidden
    only for want of a year (`no_evidence`), which says nothing against the show,
    and dropping them took The Iron Claw (1916) and NASA's own series off the air."""
    return {it.get("seriesID") for it in items
            if str(it.get("archiveID") or "").startswith("series:") and it.get("excluded")
            and (it.get("copyrightClaimEvidence") or it.get("excludedReason") == "racist_film")}


def drop_hidden_series(repo=None) -> int:
    """A series under a copyright claim still had its spine, so its episodes were in
    the DB, search and feeds behind a hidden card. publish-db runs this before it
    builds; the files stay in git, so a card that returns brings them back."""
    repo = repo or REPO
    cat = json.loads((repo / "catalog.json").read_text(encoding="utf-8"))
    n = 0
    for slug in hidden_series_slugs(cat["items"]):
        f = repo / "series" / f"{slug}.json"
        if slug and f.exists():
            f.unlink()
            n += 1
    return n


if __name__ == "__main__":
    if "--hidden-series" in sys.argv:
        print(f"spines of hidden series left out of this build: {drop_hidden_series()}")
        sys.exit(0)
    r = strip_spines()
    print(f"takedowns: {r['episodes']} episodes stripped, "
          f"{len(r['emptied'])} spines removed")
    sys.exit(0)
