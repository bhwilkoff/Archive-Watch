#!/usr/bin/env python3
"""Find VERIFIABLE evidence that a kept title is still under US copyright.

Owner, 2026-09-28: "If we have verifiable copyright claims on movies or TV
shows, we should work to remove those items from the database. If we truly
don't know about the copyright status, then they can stay because of that
ambiguity." audit_rights hides a title in the `copyright_claim_evidence`
bucket when it carries `copyrightClaimEvidence`; this tool is what sets it.
Only evidence a reader can open counts:

  1. US Copyright Office public records (publicrecords.copyright.gov, the
     open JSON search the site itself uses): a RENEWAL (class RE) of a
     MOTION PICTURE whose title is this title and whose original
     registration ("Renewal registration for: LP...") is within a year of
     this title's year. Renewals for works published 1950-63 were filed from
     1978 on and are online; earlier ones are not. A post-1978 PA
     registration is NOT evidence about an old film: it registers new
     material (Plan 9 from Outer Space's trailer and a 2007 colorized
     version are both there, and Plan 9 is public domain).
  2. Wikidata: copyright status (P6216) = copyrighted (Q50423863) on the
     title's item (its wikidataQID, or the item whose Internet Archive ID
     P724 is this archiveID), with a reference, not ended (no P582 end time
     in the past), applying to the United States (P1001 = US or worldwide,
     or no jurisdiction on a film whose country of origin P495 is the US) —
     and no current US public-domain statement and no licence (P275) on the
     same item. "Copyrighted" with a Creative Commons licence is FREE
     (Apartment 5A, Spirit Chaser).

  3. The same records' NOTICES OF INTENT TO ENFORCE a restored copyright (what a
     foreign owner filed under the URAA), for a title audit_rights or remediate
     already marked as restored abroad. A notice prints no year and no medium, so
     the title alone is not enough: it must also name the film's director
     (Decision 217). Owner, 2026-12-31: "if we need more in order to prove the
     foreign films, let's do that rather than filtering them out without evidence."

Measured 2026-09-28 before shipping: 0 of 20 public-domain canon films
(Night of the Living Dead, Charade, Plan 9, Carnival of Souls, McLintock!...)
matched source 1, and 3 of 3 known renewals did.

Only titles the audit KEEPS and whose year is past the age line are checked
(a pre-1930 "copyrighted" on Wikidata is stale: Rival Romeos, 1928), and those
one year below it, of print alone (renewal_below_line). Results
ride on the catalog: `copyrightClaimEvidence` for a claim, `copyrightChecked`
(date) for none, so a re-run skips what it checked within RECHECK_DAYS.
A person can clear a wrong match in
shared/editorial/copyright_evidence_overrides.json ({archiveID: reason});
audit_rights honors it.

    python3 tools/corroborate_copyright.py [--dry-run] [--limit N] [--budget-min M]
"""
import concurrent.futures as cf
import datetime as dt, json, re, sys, time, unicodedata, urllib.parse, urllib.request
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import audit_rights as AR  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
CATALOG = REPO / "catalog.json"
UA = "ArchiveWatch/1.0 (https://archivewatch.org; rights corroboration)"
USCO = "https://api.publicrecords.copyright.gov/search_service_external/simple_search_dsl"
USCO_RECORD = "https://publicrecords.copyright.gov/detailed-record/"
SPARQL = "https://query.wikidata.org/sparql"
RECHECK_DAYS = 90
# Bumped when the MATCH changes, so a title checked under an older rule is
# checked again now rather than after RECHECK_DAYS. 2: a "; motion picture
# photoplay" tail and the Office's own variant titles (Gentlemen Prefer
# Blondes' RE0000094825 was missed under 1), and 100 records a page, not 25:
# a popular title's renewal sits deep in its results (The Pink Panther's
# RE0000523059 is record 54 of 5,525), and popular is who renewed.
# 3: a renewal filed any time in a 1964-77 work's second term counts, and a
# season's record ("Monty Python's flying circus. Ser. 1, ep. 1-13") is its series'.
# 4: "&" is "and" (Zoom & Bored, RE0000242931), a "Motion picture." sentence is not
# the title (What's Opera, Doc?, RE0000242926), and 26 years: the film's year may be
# one after its registration, as it already could be one before (Duck Amuck, 1953,
# registered earlier, renewed January 1979, RE0000012245).
RULE = 4
RENEWAL_YEARS = (26, 29)
# From 1964 renewal is automatic (Copyright Renewal Act of 1992) and its
# registration may be filed at any point in the second term: Python (Monty)
# Pictures registered Flying Circus (1969) in 2006, 37 years on. Before 1964 a
# renewal had to be filed in the 28th year, so a later record is another work.
AUTOMATIC_RENEWAL_FROM = 1964
# Stamps made while the Office's new response was being misread say nothing: every
# title in this window read "no claim found". They are asked again.
BLIND_FROM, BLIND_TO = "2026-10-28", "2026-11-04"
CHECKED_BUCKETS = {"presumed_pd", "renewal_zone", "renewal_zone_bw", "unknown_year",
                   "safe_archive_license", "safe_cc", "commercial_keep"}
YEARLESS_HIDES = {"no_evidence", "unknown_year", "modern_noyear_risk"}
USCO_FIRST_YEAR = 1950     # renewals of earlier works were filed before 1978: not online
# A 1950 work was renewed in 1977 (in print only) or 1978 (online only), so it is
# asked both; a 1951 upload of a 1950 registration is too.
PRINTED_LAST_YEAR = 1951
COPYRIGHTED, PUBLIC_DOMAIN = "Q50423863", "Q19652"
US, WORLDWIDE = "Q30", "Q13780930"


# A season or volume of a series, registered as one work.
_SEASON_TAIL = re.compile(r"[.,]\s+(?:ser|series|season|vol|volume)\.?\s*\d+\b.*$")


def renewal_fits(renewed, year):
    """Whether a renewal registered in `renewed` can be the renewal of a work of `year`."""
    gap = renewed - year
    if year >= AUTOMATIC_RENEWAL_FROM:
        return gap >= RENEWAL_YEARS[0]
    return RENEWAL_YEARS[0] <= gap <= RENEWAL_YEARS[1]


def norm_title(t):
    """Title key for comparing a record to a film: the part before an
    author/claimant tail ("Kiss me deadly.  By Parklane Pictures, Inc."),
    no leading article, letters and digits only."""
    t = (t or "").lower().replace("&", " and ")
    t = re.split(r"\s+by\s+|\s*/\s*|\s+:\s*|\s*;\s*| a motion picture|[.?!,]\s+motion picture\b", t)[0]
    t = _SEASON_TAIL.sub("", t)
    t = re.sub(r"^(the|a|an)\s+", "", t)
    return re.sub(r"[^a-z0-9]", "", t)


_CCE = None
# Bumped with the Catalog of Copyright Entries table (2026-09-29): every
# pre-1950 title checked under an older rule is asked again, once.
# 9: descriptions stuck to titles trimmed, and hand-read entries added.
# 10: 1950 and 1951 titles are asked of print too, and the unconfirmed
# candidates were read and recorded by hand.
# 11: a film's name is read inside a series title or beside a second-language one.
CCE_RULE = 11


def cce_renewal(title, year, minutes=None, kind=None, full_length=False):
    """A renewal printed in the Catalog of Copyright Entries, 1950-77
    (tools/fetch_cce_renewals.py): the pre-1950 half of the record the Copyright
    Office's online search does not have. Same title rule and year tolerance as
    renewal_in. `full_length` asks more of a name found inside a title: the file has
    to be as long as the whole film, so a serial's chapter "The Wrecker" is not
    Columbia's feature."""
    global _CCE
    if _CCE is None:
        _CCE = {}
        try:
            editorial = REPO / "shared/editorial"
            # Entries the OCR damaged, read on the page (the fetch cannot).
            by_hand = json.loads((editorial / "cce_renewals_by_hand.json").read_text())["rows"]
            # A row a person read answers before the OCR's reading of the same entry.
            for r in by_hand + json.loads((editorial / "cce_renewals.json").read_text()):
                # A chapter's own name says nothing about a film of that name:
                # Overland with Kit Carson's "The fight for life" is not Pare
                # Lorentz's. A chapter answers for its series, here, and for
                # itself only through cce_chapter.
                _CCE.setdefault(norm_title(r.get("s") or r["t"]), []).append(r)
                if r.get("s"):
                    _CCE.setdefault("\0" + norm_title(r["s"]), []).append(r)
        except Exception:
            pass
    want = norm_title(title)
    # Another script reads as its digits alone: "마부제 박사 2" is the key "2".
    if not re.search(r"[a-z]{3}", want) or not isinstance(year, int):
        return None
    for r in _CCE.get(want, []):
        # A renewed newsreel issue says nothing of the next one; a serial is one work.
        if r.get("s") and (full_length or not r.get("sr")):
            continue
        if full_length and not (r.get("rl") and minutes and minutes >= r["rl"] * 5):
            continue
        if abs(r["y"] - year) <= 1 and same_length(r.get("rl"), minutes, kind):
            return {"source": f"https://archive.org/details/{r['vol']}",
                    "via": f"Catalog of Copyright Entries: {cited(r)} ({r['y']})"
                           + (f", {r['s']}" if r.get("s") else ""),
                    "claimant": r.get("c", ""), "year": term_year(r)}
    return None


def whole_title(t):
    """norm_title without its cuts: "Murder!" is not "Murder by the Clock"."""
    t = re.sub(r"^(the|a|an)\s+", "", (t or "").lower().replace("&", " and "))
    return re.sub(r"[^a-z0-9]", "", t)


def renewal_below_line(it, age_line):
    """The claim on a title dated one year below the age line, which is free by age
    unless its entry dates it on the line: an upload of Spooks dated 1931 is the
    film registered in 1932 (Decision 202). The bar is higher than at the line.
    The whole title must match, and a same-titled entry below the line settles it
    as free, which is where a person records an earlier title-card notice."""
    y, title = film_year(it), it.get("title") or ""
    cce_renewal("", None)
    rows = [r for r in _CCE.get(norm_title(title), [])
            if not r.get("s") and abs(r["y"] - y) <= 1
            and whole_title(r["t"]) == whole_title(title)
            and same_length(r.get("rl"), _minutes(it), it.get("contentType"))]
    if not rows or any(term_year(r) < age_line for r in rows):
        return None
    r = rows[0]
    return {"source": f"https://archive.org/details/{r['vol']}",
            "via": f"Catalog of Copyright Entries: {cited(r)} ({r['y']})",
            "claimant": r.get("c", ""), "year": term_year(r)}


def cited(row):
    """The renewal, and the registration where the entry's number could be read."""
    return f"renewal {row['r']}" + (f" of {row['reg']}" if row["reg"] else "")


def tidy_claims(items):
    """Claims stored before an empty registration was left out read "of  (year)"."""
    n = 0
    for it in items:
        ev = it.get("copyrightClaimEvidence") or {}
        if " of  (" in (ev.get("via") or ""):
            ev["via"] = ev["via"].replace(" of  (", " (")
            n += 1
    return n


def term_year(row):
    """The year the 95-year term runs from: the entry's publication year, or the
    earlier one a person recorded as `term`."""
    return row.get("term") or row["y"]


def same_length(reels, minutes, kind=None):
    """The reels the entry prints against the running time of the file. Le Corbeau
    (92 minutes, shown in the US as The Raven) is not the one-reel The Raven of 1942.
    A feature's fragment stays: a short file can be a piece of a long film, but a
    cartoon is never a piece of a photoplay. Unknown on either side is no contradiction."""
    if not reels or not minutes:
        return True
    if minutes > reels * 22:
        return False
    return not (kind == "animation" and reels >= 5 and minutes < 20)


def _minutes(it):
    s = it.get("fileRuntimeSeconds")
    if isinstance(s, (int, float)) and s > 0:
        return s / 60
    m = it.get("runtimeMinutes")
    return m if isinstance(m, (int, float)) and m > 0 else None


def cce_chapter(series, chapter, number, year):
    """The printed renewal of one chapter of a named series (Decision 179): its
    title, else its number. None when the series is not on record, or is but this
    chapter is not: a renewed chapter says nothing about its neighbors."""
    cce_renewal("", None)
    want, name = norm_title(series), norm_title(chapter)
    for r in _CCE.get("\0" + want, []):
        if abs(r["y"] - (year or r["y"])) <= 1:
            lo, _, hi = str(r.get("ch") or "").partition("-")
            same = bool(name) and norm_title(r["t"]) == name
            numbered = number is not None and lo.isdigit() and int(lo) <= number <= int(hi or lo) and \
                (not name or norm_title(r["t"]) == want)
            if same or numbered:
                return {"source": f"https://archive.org/details/{r['vol']}",
                        "via": f"Catalog of Copyright Entries: {cited(r)} ({r['y']}), "
                               f"chapter of {r['s']}",
                        "claimant": r.get("c", ""), "year": term_year(r)}
    return None


def stated_year(title):
    """A date the file's own title prints: "Big Man from the North [1-19-31 LT]",
    "Soda Squirt (1933)". Only a bracketed date counts: a bare number in a title is
    as often the title (Space: 1999)."""
    m = re.search(r"[\[(]\s*\d{1,2}[-/]\d{1,2}[-/](\d{2})\b", title or "")
    if m:
        return 1900 + int(m.group(1))
    m = re.search(r"[\[(]\s*(?:produced\s+\w+\s+)?(1[89]\d{2})\s*[\])\s]", title or "")
    return int(m.group(1)) if m else None


def file_title(title, show):
    """What a file's title says it is: without its brackets, its show's name in
    front, or the capitals of a run-together name ("TheVillageSpecialist")."""
    t = re.sub(r"\s*[\[(].*$", "", title or "")
    t = re.sub(r"(?<=[a-z])(?=[A-Z])", " ", t).strip()
    if show and t.lower().startswith(show.lower()):
        t = t[len(show):].lstrip(" -:.")
    return t


def run_of(spine):
    """The years a compilation can span: from the year it carries to its stated
    end, else ten years on (Flip the Frog carries 1930 and ran to 1933)."""
    y = spine.get("yearStart")
    if not isinstance(y, int):
        return None
    return y - 1, spine.get("yearEnd") or y + 10


def _batch(r):
    m = re.fullmatch(r"R(\d{5,6})", r["r"])
    return (r["vol"], int(m.group(1))) if m else None


def _claimant(r):
    """The claimant's name in a form OCR's stray letters do not change."""
    words = re.findall(r"[A-Z][a-z]{3,}", (r.get("c") or "").replace("Exelusive", "Exclusive"))
    return words[0] if words else None


def compilation_claims(spines, age_line):
    """{file id: (year, row)} for each file of a whole-series item that is renewed
    in its own right. A bundle stamps one year on every file, so a renewal has to be
    asked of each file's own title (Decision 179).

    A title alone is not enough: "The Mechanical Cow" (an Oswald of 1927) and When
    the Cat's Away (a Mickey of 1929) share names with later cartoons another studio
    renewed. A row counts only for a claimant who renewed at least three titles of
    this compilation, or when it was filed in the same batch as one of theirs, which
    is what answers a claimant OCR ruined. And a file whose own date is older than
    the age line is free by age, whatever year its registration carries.

    Only printed renewals are asked, so a title never renewed reads as free; that is
    the rule of Decision 151 (not knowing is not a claim), and it covers 1931-50 only."""
    cce_renewal("", None)
    if not _CCE:
        raise RuntimeError("the renewal table could not be read")   # absence is not a verdict
    out = {}
    for d in spines:
        span = run_of(d)
        if not span:
            continue
        found = []
        for s in d.get("seasons") or []:
            for e in s.get("episodes") or []:
                t = file_title(e.get("title"), d.get("title"))
                bare = re.sub(r"[^a-z0-9]", "", re.sub(r"^(the|a|an)\s+", "", t.lower()))
                mins = (e.get("runtimeSeconds") or 0) / 60
                hits = [r for r in _CCE.get(bare, []) if not r.get("s")
                        and span[0] <= r["y"] <= span[1] and same_length(r.get("rl"), mins, "animation")]
                # A date the file or its uploader states settles which film it is:
                # UPA's The Tell-Tale Heart (1953) is not MGM's of 1941.
                if e.get("yearSource") in ("title", "description") and isinstance(e.get("year"), int):
                    hits = [r for r in hits if abs(r["y"] - e["year"]) <= 1]
                if hits:
                    found.append((e, hits))
        names = {}
        for e, hits in found:
            for n in {_claimant(r) for r in hits} - {None}:
                names[n] = names.get(n, 0) + 1
        owners = {n for n, c in names.items() if c >= 3}
        filed = [_batch(r) for _, hits in found for r in hits if _claimant(r) in owners]
        for e, hits in found:
            for r in hits:
                b = _batch(r)
                if _claimant(r) in owners or (b and any(f and f[0] == b[0] and abs(f[1] - b[1]) <= 30 for f in filed)):
                    # Registered in 1931 and released in 1930 is 1930. Ten years
                    # from it is a same-named film, and the printed date stands.
                    own = e.get("year") if e.get("yearSource") else None
                    y = own if isinstance(own, int) and abs(own - r["y"]) <= 1 else r["y"]
                    if y >= age_line:
                        out[e["archiveID"]] = (y, r)
                    break
    return out


def renewal_in(records, title, year):
    """The first record that is verifiable renewal evidence for (title, year).

    Since about 2026-10-28 the Office's search no longer returns the ORIGINAL
    registration's date, only the renewal's own. A work's renewal term came due
    in its 28th year, so the renewal must be dated 26 to 29 years after the film
    (a year either way between registration and the film's own year);
    from 1964 it may be registered at any point after that (`renewal_fits`).
    Every renewal is a pre-1978 work: later works have no renewal term."""
    want = norm_title(title)
    if not want or not isinstance(year, int):
        return None
    for h in records or []:
        r = h.get("hit", h)
        number = str(r.get("registration_number") or "")
        if not number.startswith("RE") or r.get("type_of_work_to_english") != "Motion Pictures":
            continue
        variants = (r.get("title_variant_title_list") or {}).get("title_variant_title") or []
        if isinstance(variants, str):
            variants = [variants]
        if want not in {norm_title(t) for t in [r.get("title_concatenated"), *variants]}:
            continue
        m = re.match(r"(\d{4})", str(r.get("registration_date") or "").strip())
        if m and renewal_fits(int(m.group(1)), year):
            claimant = ((r.get("claimants_list") or [{}])[0].get("claimant_full_name") or "").strip()
            return {"source": USCO_RECORD + r.get("public_records_id", ""),
                    "via": f"US Copyright Office renewal {number} ({m.group(1)}) of a {year} film",
                    "claimant": claimant}
    return None


def office_answers_as_expected():
    """A title whose renewal is on record must be found, or the parser and the
    Office have parted. They did on about 2026-10-28, and for a week every title
    was stamped "no claim found" while the runs stayed green. Kiss Me Deadly
    (1955, RE0000168113); None means the Office could not be asked."""
    recs = usco_search("Kiss Me Deadly")
    return None if recs is None else bool(renewal_in(recs, "Kiss Me Deadly", 1955))


# How uploaders wrap a film's own name: 'Betty Boop: Mask-a-Raid', 'Fleischer Screen
# Song "Any Rags"', "City Streets - Las calles de la ciudad".
_SERIES_WRAP = re.compile(r"^(?:betty boop|fleischer screen song|screen song|talkartoon|popeye)\b(?:\s+the sailor)?\s*(?::|-|\bin\b|(?=[\"“]))\s*(.+)$", re.I)


def wrapped_names(title):
    """The film names inside an upload's title. The rest of the title has to be a
    cartoon series, or a second name after a dash. Nothing proves that second name is
    a translation, so cce_renewal also has to agree on the year and the full length."""
    t = (title or "").strip()
    m = _SERIES_WRAP.match(t)
    if m:
        return [m[1].strip(" \"“”")]
    a, dash, b = t.partition(" - ")
    return [x.strip() for x in (a, b) if dash and len(x.split()) >= 2]


def cce_renewal_any(it):
    """The renewal under the displayed title, else under another name the item
    carries for the SAME film (its match's canonical, original or also-known-as
    titles). Double Indemnity was served as "Pacto De Sangre" and The Spy in
    Black was renewed as U-Boat 29 (2026-09-30). An alternate title can name a
    different film (Liebesbriefe's "Love Letters"), so the evidence says which
    name matched, and a wrong one goes in copyright_evidence_overrides.json."""
    y, mins, kind = film_year(it), _minutes(it), it.get("contentType")
    hit = cce_renewal(it.get("title") or "", y, mins, kind)
    if hit:
        return hit
    for n in [it.get("canonicalTitle"), it.get("originalTitle"), *(it.get("akaTitles") or [])]:
        if isinstance(n, str) and n.strip() and n != it.get("title"):
            hit = cce_renewal(n, y, mins, kind)
            if hit:
                return {**hit, "via": f"{hit['via']}, under the alternate title \"{n}\""}
    for n in wrapped_names(it.get("title")):
        hit = cce_renewal(n, y, mins, kind, full_length=True)
        if hit:
            return {**hit, "via": f"{hit['via']}, named in \"{it['title']}\""}
    return None


def usco_search(title):
    """Up to three pages: recordations fill the first hundred results of a busy
    title, and The Pink Panther's renewal sits behind them."""
    out = []
    for page in (1, 2, 3):
        url = USCO + "?" + urllib.parse.urlencode({"page_number": page, "query": title,
                                                   "field_type": "title", "records_per_page": 100})
        for attempt in range(3):
            try:
                req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/json"})
                data = json.load(urllib.request.urlopen(req, timeout=30)).get("data", [])
                break
            except Exception:  # noqa: BLE001
                time.sleep(3 * (attempt + 1))
        else:
            return None   # a failed check is not a verdict (Decision 027)
        out += data
        if len(data) < 100:
            break
    return out


NOTICE = "gatt_notices_of_intent_to_enforce_a_copyright"
NOTICE_RULE = 1


def wants_notice(it):
    """A restored-abroad title with a director to check a notice against."""
    return str(it.get("noRecommendReason") or "").startswith("URAA") and bool(_directors(it))


def _plain(t):
    t = unicodedata.normalize("NFKD", str(t or "")).encode("ascii", "ignore").decode().lower()
    return re.sub(r"[^a-z0-9]+", " ", t).strip()


def _notice_key(t):
    return re.sub(r"^(the|a|an|el|la|il|le|los|las|der|die|das) ", "", _plain(t))


def _directors(it):
    d = it.get("director")
    names = d if isinstance(d, list) else [d]
    # A surname of three letters or fewer ("Ozu", "Ray") matches too much else.
    return [w[-1] for w in (_plain(n).split() for n in names if n) if w and len(w[-1]) > 3]


def notice_names(it):
    """The names to search a notice under: the displayed title without its year or
    the uploader's tail, and the film's original and canonical names."""
    shown = re.split(r"\s+[-|]\s+|\s*[(\[]|\s+\b19\d\d\b", it.get("title") or "")[0].strip(" .!-")
    names = [shown, it.get("originalTitle"), it.get("canonicalTitle")]
    return list(dict.fromkeys(n for n in names if isinstance(n, str) and len(_notice_key(n)) >= 3))


def notice_in(records, name, it):
    """The first notice filed under `name` that also names this film's director."""
    want, surnames = _notice_key(name), _directors(it)
    for h in records or []:
        r = h.get("hit", h)
        if r.get("recordation_item_type_code") != NOTICE:
            continue
        titles = re.split(r";|=|:|/|Add\. ti\.|\s\.\s|\.\s*$", r.get("title_concatenated") or "")
        if want not in {_notice_key(t) for t in titles if t.strip()}:
            continue
        named = _plain(json.dumps([r.get("party_1"), r.get("party_2")], ensure_ascii=False))
        if any(re.search(rf"\b{s}\b", named) for s in surnames):
            number = r.get("recordation_number") or ""
            return {"source": USCO_RECORD + r.get("public_records_id", ""),
                    "via": f"US Copyright Office notice {number} enforcing a restored copyright",
                    "claimant": ""}
    return None


def wikidata_claims(qids, ias):
    """{("item", qid) | ("ia", archiveID): evidence} for claims that pass the rule."""
    body = """
      ?item p:P6216 ?st . ?st ps:P6216 ?status .
      OPTIONAL { ?st pq:P1001 ?jur . }
      OPTIONAL { ?st pq:P582 ?end . }
      OPTIONAL { ?st prov:wasDerivedFrom ?r . OPTIONAL { ?r pr:P854 ?url . } }
      OPTIONAL { ?item wdt:P495 ?country . }
      OPTIONAL { ?item wdt:P275 ?lic . }"""
    rows = []

    def run(query):
        data = urllib.parse.urlencode({"query": query, "format": "json"}).encode()
        for attempt in range(3):
            try:
                req = urllib.request.Request(SPARQL, data=data, headers={
                    "User-Agent": UA, "Accept": "application/sparql-results+json",
                    "Content-Type": "application/x-www-form-urlencoded"})
                return json.load(urllib.request.urlopen(req, timeout=120))["results"]["bindings"]
            except Exception as e:  # noqa: BLE001
                print(f"  [wikidata] {e} (attempt {attempt + 1})", flush=True)
                time.sleep(5 * (attempt + 1))
        return []

    sel = "?item ?st ?status ?jur ?end ?r ?url ?country ?lic"
    for i in range(0, len(qids), 200):
        vals = " ".join("wd:" + q for q in qids[i:i + 200])
        rows += [("item", r) for r in run(f"SELECT {sel} WHERE {{ VALUES ?item {{{vals}}} {body} }}")]
        time.sleep(1)
    for i in range(0, len(ias), 200):
        vals = " ".join(json.dumps(a) for a in ias[i:i + 200])
        rows += [("ia", r) for r in run(f"SELECT ?ia {sel} WHERE {{ VALUES ?ia {{{vals}}} ?item wdt:P724 ?ia . {body} }}")]
        time.sleep(1)
    return judge_wikidata(rows, dt.date.today())


def judge_wikidata(rows, today):
    """Apply the evidence rule to SPARQL rows [(kind, binding)]. Pure: tested."""
    last = lambda r, k: r.get(k, {}).get("value", "").rsplit("/", 1)[-1]
    items = {}
    for kind, r in rows:
        key = (kind, r["ia"]["value"] if kind == "ia" else last(r, "item"))
        e = items.setdefault(key, {"item": r["item"]["value"], "st": {}, "country": set(), "lic": False})
        if "country" in r: e["country"].add(last(r, "country"))
        if "lic" in r: e["lic"] = True
        s = e["st"].setdefault(r["st"]["value"], {"status": last(r, "status"), "jur": set(),
                                                  "ended": False, "refs": set(), "urls": set()})
        if "jur" in r: s["jur"].add(last(r, "jur"))
        if "end" in r:
            try:
                s["ended"] = dt.date.fromisoformat(r["end"]["value"][:10]) <= today
            except ValueError:
                s["ended"] = True
        if "r" in r: s["refs"].add(r["r"]["value"])
        if "url" in r: s["urls"].add(r["url"]["value"])
    out = {}
    for key, e in items.items():
        if e["lic"]:
            continue
        live = [s for s in e["st"].values() if not s["ended"]]
        if any(s["status"] == PUBLIC_DOMAIN and (not s["jur"] or US in s["jur"]) for s in live):
            continue   # the record disagrees with itself: ambiguous, stays
        for s in live:
            if s["status"] != COPYRIGHTED or not s["refs"]:
                continue
            us = US in s["jur"] or WORLDWIDE in s["jur"] or (not s["jur"] and US in e["country"])
            if us:
                out[key] = {"source": sorted(s["urls"])[0] if s["urls"] else e["item"],
                            "via": "wikidata P6216 copyrighted (" +
                                   (", ".join(sorted(s["jur"])) or "US film, no jurisdiction") + ")",
                            "item": e["item"]}
                break
    return out


def film_year(it):
    """The year to ask under: its own, else the release date a match gave it.
    Thirty-three titles with a release date and no year were never asked."""
    y = it.get("year")
    if isinstance(y, int):
        return y
    m = re.match(r"(\d{4})", str(it.get("releaseDate") or ""))
    return int(m.group(1)) if m else None


def _asked(it):
    return f"{it.get('title')}|{film_year(it)}"


def targets(items, today):
    cutoff = today - dt.timedelta(days=RECHECK_DAYS)
    out = []
    for it in items:
        # A title hidden only for want of a year is judged the moment a year
        # arrives, so it must be asked before that build un-hides it: eleven
        # renewed films (Scrooge 1970, Esther and the King) were one publish
        # from the screen unchecked (2026-09-30).
        if it.get("copyrightClaimEvidence") or (
                it.get("excluded") and it.get("rightsAudit") not in YEARLESS_HIDES):
            continue
        y = film_year(it)
        if not isinstance(y, int) or y < AR.PD_BY_AGE - 1:
            continue
        b = AR.bucket(it)[0]
        cl = set(it.get("collections") or [])
        prelinger_only = b == "safe_gov" and not (cl & (AR.GOV - AR.CURATED_PD))
        below_line = y < AR.PD_BY_AGE and b == "safe_pd_age"
        if b not in CHECKED_BUCKETS and not prelinger_only and not below_line:
            continue
        seen = it.get("copyrightChecked")
        if seen and BLIND_FROM <= seen <= BLIND_TO:
            seen = None
        # The match is by title AND year, so a verdict belongs to the pair it was
        # made for: a corrected year or title is a new question (2026-09-29, the
        # 356 borrowed silent-era years remediate now replaces).
        asked = it.get("copyrightCheckedFor")
        if asked and asked != _asked(it):
            seen = None
        # Checked before the pair was recorded, and a person has since
        # corrected the title or year: ask again rather than wait 90 days.
        if not asked and "agent-reviewed" in (it.get("titleSource"), it.get("yearSource")):
            seen = None
        if y <= PRINTED_LAST_YEAR and (it.get("copyrightRule") or 1) < CCE_RULE:
            seen = None
        if wants_notice(it) and (it.get("noticeRule") or 0) < NOTICE_RULE:
            seen = None
        if seen and (it.get("copyrightRule") or 1) >= RULE:
            try:
                if dt.date.fromisoformat(seen) >= cutoff:
                    continue
            except ValueError:
                pass
        out.append(it)
    return out


def main():
    args = sys.argv[1:]
    dry = "--dry-run" in args
    limit = int(args[args.index("--limit") + 1]) if "--limit" in args else 0
    budget = float(args[args.index("--budget-min") + 1]) * 60 if "--budget-min" in args else 150 * 60
    start = time.time()
    today = dt.date.today()
    canary = office_answers_as_expected()
    if canary is False:
        print("::error::the Copyright Office search no longer matches a known renewal: "
              "refusing to record anyone as clear")
        return 1
    if canary is None:
        print("::warning::the Copyright Office could not be asked; nothing recorded")
        return 0
    cat = json.loads(CATALOG.read_text(encoding="utf-8"))
    n_tidy = tidy_claims(cat["items"])
    todo = targets(cat["items"], today)
    if limit:
        todo = todo[:limit]
    now = today.isoformat()
    n_usco = n_wd = n_none = n_err = n_cce = 0

    wd = wikidata_claims(sorted({it["wikidataQID"] for it in todo if it.get("wikidataQID")}),
                         sorted({it["archiveID"] for it in todo}))
    usco_todo = []
    for it in todo:
        below = film_year(it) < AR.PD_BY_AGE
        # A Wikidata claim carries no year, so it says nothing below the line.
        e = None if below else wd.get(("item", it.get("wikidataQID"))) or wd.get(("ia", it["archiveID"]))
        printed = None if e or film_year(it) > PRINTED_LAST_YEAR else \
            renewal_below_line(it, AR.PD_BY_AGE) if below else cce_renewal_any(it)
        if e:
            it["copyrightClaimEvidence"] = {**e, "at": now}
            n_wd += 1
        elif printed:
            it["copyrightClaimEvidence"] = {**printed, "at": now}
            n_cce += 1
        elif film_year(it) >= USCO_FIRST_YEAR or (not below and wants_notice(it)):
            usco_todo.append(it)
        else:
            it["copyrightChecked"] = now
            it["copyrightRule"] = CCE_RULE
            it["copyrightCheckedFor"] = _asked(it)
            n_none += 1

    def check(it):
        if time.time() - start > budget:
            return it, "skipped", None
        recs = usco_search(it["title"])
        if recs is None:
            return it, "error", None
        ev = renewal_in(recs, it["title"], film_year(it)) if film_year(it) >= USCO_FIRST_YEAR else None
        if not ev and wants_notice(it) and film_year(it) >= AR.PD_BY_AGE:
            for name in notice_names(it):
                found = recs if name == it["title"] else usco_search(name)
                if found is None:
                    return it, "error", None
                ev = notice_in(found, name, it)
                if ev:
                    break
        return it, "done", ev

    with cf.ThreadPoolExecutor(2) as ex:        # polite: two in flight
        for it, state, ev in ex.map(check, usco_todo):
            if state == "done":
                if ev:
                    it["copyrightClaimEvidence"] = {**ev, "at": now}
                    n_usco += 1
                else:
                    it["copyrightChecked"] = now
                    it["copyrightRule"] = CCE_RULE if film_year(it) <= PRINTED_LAST_YEAR else RULE
                    it["copyrightCheckedFor"] = _asked(it)
                    if wants_notice(it):
                        it["noticeRule"] = NOTICE_RULE
                    n_none += 1
            elif state == "error":
                n_err += 1
    if (n_tidy or n_usco or n_wd or n_cce or n_none) and not dry:
        CATALOG.write_text(json.dumps(cat, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"[copyright] {len(todo):,} kept titles checked: {n_usco} renewed or restored (Copyright Office), "
          f"{n_wd} copyrighted (Wikidata), {n_cce} renewed (Catalog of Copyright Entries), {n_none} no claim found, {n_err} could not be checked"
          f"{' (dry run)' if dry else ''}", flush=True)


if __name__ == "__main__":
    main()
