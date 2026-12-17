#!/usr/bin/env python3
"""What an uploader leaves in a title that is not the title.

Owner, 2026-12-16, on the Public Domain Day page: "a lot of the titles ... have
uploader artifacts and other data that shouldn't show like that in the app."
Measured on 50,828 served titles: 756 Periscope Film uploads end in that
library's reel number, 503 Prelinger reels are nothing but a number, 255 open
with a space, some 300 are shouted, and acronyms had been cased as words ("Us
Navy", "Wwii"). Every rule needs evidence on the item itself; a person's own
title (titleSource agent-reviewed) never reaches here.
"""
import re

# Periscope Film's reel number: "... Home Movie 75482", "... XD80845",
# "... (Print 3) 20470a", and its "(see also 46394)".
_REEL = re.compile(r"[\s(]*\b(?:(?:XD|MD|PH|JC)\s?)?\d{4,6}[a-z]?\)?\s*$", re.I)
_SEE = re.compile(r"\s*\(see(?: also)? [A-Za-z]{0,2}\d{4,6}[a-z]?\)", re.I)
_NUMBER_ONLY = re.compile(r"\W*(\d{5,}[A-Za-z]?(?:[ _]\d+)?)\W*(?:\d\s?K)?\W*")

_ACRONYMS = {a.lower(): a for a in (
    "USA USS USAF USN USMC USCG USSR USDA USPS USIA USO NASA NATO NACA NAACP NBC CBS ABC BBC ITV PBS RCA "
    "IBM GE MGM RKO UPA FBI CIA CBI RAF RCAF GI POW UFO DNA ISS JSC NYC NYPD WPA CCC LSD HIV CPR "
    "SS HMS TV UK DC WWI WWII ICBM SAC NORAD DDT TVA YMCA YWCA UN UNICEF AT&T MIT UCLA USC BSA JFK FDR LBJ "
    "MGM-5 II III IV VI VII VIII IX XI XII XIII XIV XV CBS VFW OSS SPCA AFL CIO").split()}
# Words, not letters, in some titles: never forced to capitals outside a shouted one.
_AMBIGUOUS = {"ge", "un", "it", "sac", "ss", "vi", "xi", "mit", "ccc", "uk", "pow", "aids"}
_US = re.compile(r"\bUs(?=[\s/-](?:Navy|Army|Air|Marine|Marines|Coast|Military|Treasury|Government|Government's|"
                 r"Department|Dept|Post|Senate|Congress|Open|Forest|Embassy|Troops|Forces|Soldiers|Space|EVA|Eva)\b)")
_SMALL = {"a", "an", "and", "as", "at", "but", "by", "for", "from", "in", "into", "nor", "of", "on",
          "or", "the", "to", "vs", "vs.", "with", "w/"}
_SHORT_WORDS = set("air all are art bay big boy bus buy can car cat day dog end eye far fly fun gas get gun hat hit hot "
                   "how ice its jet job joe kid law man map men new not now off oil old one our out own red run sea she "
                   "sky son sun ten tip top toy trip try two use war was way who why win you zoo ad do go he if is it "
                   "me my no so up we his her him has had los san las fe ray tom jim bob ben dan sam max mrs mr dr "
                   "few saw led met put ran say see set sit add age ago aid aim arm ask bad bag bat bed bee bet bit bow "
                   "box bug cap cow cry cut dad die dig dry due ear eat egg fan fat fed fig fit fix fox fur god gym ham "
                   "hay hen hid hop ill ink inn jam jar jaw key kit lab lap leg let lie lip log lot low mad mix mob mom "
                   "mud net nut oak odd own pan pat pay pen pet pie pig pin pit pot pub rat raw rid rob rod row rub rug "
                   "rye sad sew sex sin six spy tap tax tea tie tin toe ton tub tug van vet via web wed wet wig wit won "
                   "yes yet zip be us am oh".split())
_LINKS = {"of", "de", "du", "des", "di", "von", "van", "le", "la", "and", "&", "with", "featuring", "starring",
          "the", "mr", "mr.", "mrs.", "dr.", "about", "for", "to", "meet", "meets", "presents", "director",
          "viagens", "d'après", "or"}


def is_periscope(it):
    return any((c or "").lower() == "periscopefilm" for c in it.get("collections") or [])


def is_shouted(t):
    """Most of its longer words in capitals: three of them at least, or every one of two."""
    words = [w for w in re.findall(r"[^\W\d_]+", t) if len(w) > 3 and w.lower() not in _ACRONYMS]
    up = sum(w.isupper() for w in words)
    return len(words) >= 2 and up / len(words) > 0.5 and (up >= 3 or up == len(words))


def _word(w, first):
    first = first or w[:1] in "\"“'‘"
    core = w.strip("\"'“”‘’().,:;!?")
    low = core.lower()
    if not core or not core.isupper():
        return w                                   # "Japanese", "Marion", "XX"-free mixed words stay
    if low in _ACRONYMS and low not in ("it", "un", "ge"):
        return w
    if re.search(r"\d", core) or "." in core.strip(".") or len(core) == 1 and low != "a":
        return w                                   # B-52, PB2Y-3, U.S., M.I.T., "X"
    if low in _SMALL:
        new = core.capitalize() if first else low
    elif len(core) <= 3 and low not in _SHORT_WORDS:
        return w                                   # unknown short capitals are initials
    else:
        new = re.sub(r"[^\W\d_]+(?:['’][^\W\d_]+)*", lambda m: m[0].capitalize(), low)
    return w.replace(core, new, 1)


def quiet(t):
    """A shouted title in title case; initials and model numbers keep their capitals."""
    out, first = [], True
    for part in re.split(r"(\s+|(?<=[^\W\d_]{2})[/–—-](?=[^\W\d_]{2}))", t):
        if not part or not part.strip() or part in "/–—-":
            out.append(part)
            continue
        out.append(_word(part, first))
        first = part[-1] in ":.?!"
    return "".join(out)


def _acronyms(t):
    def fix(m):
        low = m[0].lower()
        return _ACRONYMS[low] if m[0][1:].islower() and low in _ACRONYMS and low not in _AMBIGUOUS else m[0]
    t = re.sub(r"\b[A-Z][a-z]{1,4}\b", fix, t)
    t = re.sub(r"\bSs (?=[A-Z])", "SS ", t)
    return _US.sub("U.S.", t)


def _quotes(t):
    """`“ ART OF LOVE ”` and `" Far East`: spaces inside a pair go, and so does
    a mark with no partner at the very front."""
    t = re.sub(r"(^|\s)”\s*(?=\S[^“”]*”)", r"\1“", t)          # opened with a closing mark
    t = re.sub(r"“\s+", "“", t)
    t = re.sub(r"\s+”", "”", t)
    if t.count('"') % 2 == 0:
        t = re.sub(r'"\s*([^"]*?)\s*"', r'"\1"', t)
    elif t.startswith('"') and t.count('"') == 1:
        t = t[1:]
    return t.strip()


def _director_tail(t, director):
    """"Le Sang d'un Poète Jean Cocteau", "Harakiri (Fritz Lang)", "Tartuffe by
    F. W. Murnau": the item's own director at the end, with nothing joining the
    name to the title ("Viagens de Cornélio Pires" is the title)."""
    if not director or "," in director or len(director.split()) < 2:
        return t
    name = r"\s*".join(re.escape(p) for p in re.split(r"[\s]+", director.replace(".", ". ").strip()) if p)
    m = re.search(r"^(.{2,}?)(\s+by|\s+cinematographer|\s+directed by)?[\s(:–—-]+" + name + r"\s*\)?$", t, re.I)
    if not m:
        return t
    head = m[1].rstrip(" ,:–—-(")
    last = head.split()[-1].lower() if head.split() else ""
    if not m[2] and last in _LINKS or len(re.sub(r"\W", "", head)) < 3:
        return t
    return head


def clean(title, it):
    """-> the title without what its uploader added."""
    t = re.sub(r"\s+", " ", title or "").strip()
    t = re.sub(r"^[&/)\],;:]+\s*(?=\w)", "", t)   # what a cut left in front: "/ 67th Annual ..."
    n = _NUMBER_ONLY.fullmatch(t)
    if n:
        if any((c or "").lower().startswith("prelinger") for c in it.get("collections") or []):
            return f"Prelinger Archives {n[1].replace('_', ' ')}"
        return t
    if is_periscope(it):
        s = _SEE.sub("", t)
        s = _REEL.sub("", s).rstrip(" -–—,;(")
        s = _SEE.sub("", s)
        if len(re.findall(r"[^\W\d_]", s)) >= 4:
            t = s
    t = _nasa_tail(t, it)
    t = _director_tail(t, it.get("director"))
    t = _FILE_END.sub("", t)
    t = re.sub(r"(?<=[^\W\d_])_+(?=\w)|(?<=\w)_+(?=[^\W\d_])", " ", t)
    if "(" not in t:
        t = _LOOSE_END.sub("", t)
    t = _balance(_quotes(t))
    if is_shouted(t):
        t = quiet(t)
    t = _small_fixes(_acronyms(t))
    return re.sub(r"\s+([,;:])", r"\1", t).strip() or title


# "1930’S", "2Nd", "9Th"; a file's time stamp; "Excerpts of 2)", "with score and".
_ORDINAL = re.compile(r"\b(\d+)(?:(St|Nd|Rd|Th)|([’'])S)\b")
_STAMP = re.compile(r"\s+20\d{6}(?:[ _]\d{4,6})?$")
_LOOSE_END = re.compile(r"\s+(?:of \d{1,2}\)|with score and)$")
_ABBREVIATED = re.compile(r"\b(?:[A-Za-z]|Jr|Sr|Dr|Mr|Mrs|Ms|St|Inc|Co|Corp|Ltd|Dept|No|Vol|Pt|Ep|etc|vs|Bros|Ave|Mt|Ft)\.$", re.I)


_MONTH = r"(?:January|February|March|April|May|June|July|August|September|October|November|December)"
_DATE_ONLY = re.compile(r"[(\[]\s*(?:(?:[A-Z][\w.'’]*(?: [A-Z][\w.'’]*)?, )?(?:1[89]|20)\d\d|(?:\d{1,2}(?:st|nd|rd|th)? )?"
                        + _MONTH + r"(?: \d{1,2})?|TV|born)?\s*$")


def _balance(t):
    """Half a bracket or half a pair of quotes, left where a year or a name was cut."""
    for a, b in ("()", "[]"):
        if t.count(a) == t.count(b) + 1:
            m = re.search(r"\s*" + re.escape(a) + "[^" + re.escape(b) + "]{0,30}$", t)
            if m and m.start() > 2:
                # Only a date goes; "Cop Shop (5th segment" is told apart by it.
                t = t[:m.start()] if _DATE_ONLY.search(m[0]) else t.replace(a + " ", a) + b
            elif t.startswith(a):
                t = t[1:].strip()
        elif t.count(b) == t.count(a) + 1 and t.endswith(b):
            t = re.sub(r"[\s,]*$", "", t[:-1])
    t = re.sub(r'“([^“”"]+)"', r"“\1”", t)
    t = re.sub(r'(^|[\s(])"\s*([^“”"]+)”', r"\1“\2”", t)
    if t.count('"') == 1:
        if re.search(r'\s"$', t):
            t = t[:-1].rstrip()
        elif re.search(r'[\s:]"\s*\w', t):
            t = re.sub(r'"\s+(?=\w)', '"', t) + '"'
    if t.count("“") == 1 and "”" not in t:
        t = t[1:] if t.startswith("“") else t + "”"
    return t


_FILE_END = re.compile(r"\.(?:mov|mp4|avi|mxf|mkv|mpe?g|wmv)\b\.?(?=\s|$)", re.I)

# NASA's downlink files: "ISS-Downlink-Video Tingle-working-on-LMM DL-5 2018 017 1018 608281".
_DOWNLINK = re.compile(r"^ISS-Downlink-Video[ _-]+(.+?)(?:\s+DL-\d+)?(?:\s+\d{4}\s\d{3}\s\d{4})?$")


def _nasa_tail(t, it):
    """The asset number at the end, when the item's own id carries it too."""
    if not any((c or "").lower() in ("nasa", "jsc-pao-video-collection") for c in it.get("collections") or []):
        return t
    m = re.search(r"\s(\d{6,7})$", t)
    if m and m[1] in (it.get("archiveID") or ""):
        t = t[:m.start()]
    m = _DOWNLINK.match(t)
    return f"ISS Downlink Video: {m[1].replace('-', ' ')}" if m else t


def _small_fixes(t):
    # `"the Radioisotope` and `“a Day`: a quoted name opens with a capital.
    t = re.sub(r"(^|[\s(])([\"“])([a-z])(?=[a-z]*\s+[A-Z])", lambda m: m[1] + m[2] + m[3].upper(), t)
    t = re.sub(r":\s*:", ":", t)
    t = _ORDINAL.sub(lambda m: m[1] + (m[2].lower() if m[2] else m[3] + "s"), t)
    t = _STAMP.sub("", t)
    t = re.sub(r"\b(King|Queen|George|Henry|Edward|Louis|Pope|Paul|Pius|Olympics) Vi\b", r"\1 VI", t)
    # A library's catalog entry ends in a period; a sentence or an initial keeps its own.
    if t.endswith(".") and t.count(".") == 1 and not _ABBREVIATED.search(t):
        t = t[:-1]
    return t


def is_untitled(it):
    """Footage nobody has named: findable, never recommended."""
    return bool(re.fullmatch(r"Prelinger Archives \d{5,}.*", it.get("title") or "")
                or _NUMBER_ONLY.fullmatch(it.get("title") or ""))
