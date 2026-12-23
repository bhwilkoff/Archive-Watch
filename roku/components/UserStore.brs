' Local user state, in the ONLY durable storage a Roku channel has.
'
' ROKU-DESIGN §7.2: roRegistrySection is capped at 32 KB for the whole app and
' `cachefs:` is evictable, so there is no file store to fall back on. That cap
' is why Library is capacity-bounded by design and says so, rather than
' truncating silently — and why watch progress is the thing we would publish to
' Roku's own Continue Watching rather than hoard here.
'
' Encoding is deliberately terse: ids are ~25 bytes and the budget is small.
'   favorites  "id\nid\nid"
'   progress   "id|posn|dur\nid|posn|dur"   newest first
' NOTE: BrightScript has no `const`. That keyword is BrighterScript, and using
' it here produced four bare "Syntax Error" lines plus a cascading error in the
' next function — none of which name the keyword.
function awMaxFavorites() as Integer : return 200 : end function
function awMaxProgress() as Integer : return 200 : end function

function awSection() as Object
    return CreateObject("roRegistrySection", "archivewatch")
end function

function awReadKey(key as String) as String
    sec = awSection()
    if not sec.Exists(key) then return ""
    v = sec.Read(key)
    if v = invalid then return ""
    return v
end function

' The registry holds 32 KB; the margin is for the small settings keys.
function awMaxStorage() as Integer : return 30000 : end function

' False when the value was not saved, so the caller never says it was. A value
' that shrinks is always written: removing must work on a full library. Only
' the four keys awStorageUsed counts are held to it; the margin is the others'.
function awWriteKey(key as String, value as String) as Boolean
    if key = "fav" or key = "prog" or key = "pl" or key = "uch"
        old = Len(awReadKey(key))
        if Len(value) > old and awStorageUsed() - old + Len(value) > awMaxStorage() then return false
    end if
    return awPutKey(key, value)
end function

' The write itself, with no budget: what the self-test puts back was there before.
function awPutKey(key as String, value as String) as Boolean
    sec = awSection()
    if not sec.Write(key, value) then return false
    return sec.Flush()
end function

function awSplit(s as String, sep as String) as Object
    out = []
    if s = "" then return out
    ' BrightScript's Split is on roString; calling it on a return value is the
    ' error this platform keeps handing us, so the local comes first.
    str = s
    parts = str.Split(sep)
    for each p in parts
        if p <> "" then out.Push(p)
    end for
    return out
end function

' ---------------------------------------------------------------- favorites

function awFavorites() as Object
    return awSplit(awReadKey("fav"), Chr(10))
end function

function awIsFavorite(id as String) as Boolean
    for each f in awFavorites()
        if f = id then return true
    end for
    return false
end function

' Returns TRUE when the item is now a favorite. Returns invalid when the
' library is full, so the caller can say so — §7.2 forbids silent truncation.
function awToggleFavorite(id as String) as Dynamic
    favs = awFavorites()
    out = []
    found = false
    for each f in favs
        if f = id then found = true else out.Push(f)
    end for
    if not found
        if favs.Count() >= awMaxFavorites() then return invalid
        out.Unshift(id)
    end if
    if not awWriteKey("fav", awJoin(out, Chr(10))) then return invalid
    return (not found)
end function

function awJoin(items as Object, sep as String) as String
    out = ""
    for i = 0 to items.Count() - 1
        if i > 0 then out = out + sep
        out = out + items[i]
    end for
    return out
end function

' ----------------------------------------------------------------- progress

' Parsed ONCE per registry value. An episode list asked twice per row and
' every Home paint asked three times over, each a full split of up to 200
' lines; the raw string is the cache key, so a write from any component
' (each has its own `m`) is seen on the next read.
function awProgressRows() as Object
    raw = awReadKey("prog")
    if m.awProgRaw <> invalid and m.awProgRows <> invalid
        if m.awProgRaw = raw then return m.awProgRows
    end if
    rows = []
    byId = {}
    for each line in awSplit(raw, Chr(10))
        parts = awSplit(line, "|")
        if parts.Count() >= 3
            ' A fourth field, added later, names the SERIES an episode belongs
            ' to; a fifth, the EPISODE's own title (an episode is in no index
            ' row, so Continue Watching has nowhere else to read it). Older
            ' rows have three fields and parse exactly as before.
            own = ""
            if parts.Count() >= 4 then own = parts[3]
            ttl = ""
            if parts.Count() >= 5 then ttl = parts[4]
            ' A trailing "w" on the duration says this title has been watched
            ' once, whatever the position says now (awSetProgress). There, not
            ' in a field of its own: awSplit drops empty fields, so a sixth
            ' field would slide left on a film, and Val() reads "66w" as 66.
            r = { id: parts[0], posn: Int(Val(parts[1])), dur: Int(Val(parts[2])), owner: own, title: ttl,
                  seen: (Right(parts[2], 1) = "w") }
            rows.Push(r)
            if byId[r.id] = invalid then byId[r.id] = r
        end if
    end for
    m.awProgRaw = raw
    m.awProgRows = rows
    m.awProgById = byId
    return rows
end function

function awProgressRow(id as String) as Dynamic
    awProgressRows()
    return m.awProgById[id]
end function

function awGetProgress(id as String) as Integer
    r = awProgressRow(id)
    if r = invalid then return 0
    return r.posn
end function

function awGetDuration(id as String) as Integer
    r = awProgressRow(id)
    if r = invalid then return 0
    return r.dur
end function

' A title rides in a "|"- and newline-separated record, so neither may appear
' in it, and it is capped: the whole store shares 32 KB.
function awProgressTitle(t as String) as String
    out = ""
    for i = 1 to Len(t)
        c = Mid(t, i, 1)
        if c = "|" or c = Chr(10) or c = Chr(13) then c = " "
        out = out + c
        if Len(out) >= 60 then exit for
    end for
    return out
end function

function awProgressLine(r as Object) as String
    line = r.id + "|" + fmt(r.posn) + "|" + fmt(r.dur)
    if r.seen = true then line = line + "w"
    line = line + "|" + fmt(r.owner)
    if r.title <> invalid and r.title <> "" then line = line + "|" + r.title
    return line
end function

' Newest first, so the oldest row is the one evicted when the budget runs out.
sub awSetProgress(id as String, posn as Integer, dur as Integer, owner = "" as String, title = "" as String)
    rows = awProgressRows()
    ' An episode carries no poster of its own in the web index — measured:
    ' 26Men-TheRecruit and adam-12.-s-01 both have an EMPTY poster field, so
    ' Continue Watching drew two grey title cards where every other platform
    ' shows the series art. The series slug is remembered here, at ~20 bytes
    ' a row, and Home borrows that series' poster. Written once at the start
    ' of playback; the 5-second bookmark ticks must not erase it.
    own = owner
    ttl = ""
    if own <> "" then ttl = awProgressTitle(title)
    ' Once watched stays watched: restarting a title and leaving early used to
    ' overwrite the 95% bookmark, and it read as never seen. Only "Mark as not
    ' watched" (awClearProgressFor) takes it back.
    seen = (dur > 0 and posn >= (dur * 95) / 100)
    for each r in rows
        if r.id = id
            if own = "" and r.owner <> "" then own = r.owner
            if ttl = "" and r.title <> "" then ttl = r.title
            if awRowWatched(r) then seen = true
        end if
    end for
    ' Only an episode keeps a title: a film's comes from the index.
    if own = "" then ttl = ""
    out = [{ id: id, posn: posn, dur: dur, owner: own, title: ttl, seen: seen }]
    for each r in rows
        if r.id <> id and out.Count() < awMaxProgress() then out.Push(r)
    end for
    lines = []
    for each r in out
        lines.Push(awProgressLine(r))
    end for
    ' On a full library the oldest rows make room for this one, or no bookmark
    ' would be saved again. Never below the space the rows already have.
    old = Len(awReadKey("prog"))
    room = awMaxStorage() - (awStorageUsed() - old)
    if room < old then room = old
    size = Len(awJoin(lines, Chr(10)))
    while size > room and lines.Count() > 1
        size = size - Len(lines.Pop()) - 1
    end while
    awWriteKey("prog", awJoin(lines, Chr(10)))
end sub

' Resumable window matches every other platform: past 10s and short of 95%.
function awIsResumable(posn as Integer, dur as Integer) as Boolean
    if dur <= 0 then return false
    if posn <= 10 then return false
    return posn < (dur * 95) / 100
end function

function awContinueWatching() as Object
    out = []
    for each r in awProgressRows()
        if awIsResumable(r.posn, r.dur) then out.Push(r)
    end for
    return out
end function

' Returns a SET (associative array), not a list: every caller asks "is this id
' watched", and a linear scan per tile across 600 shelf items is work the
' render thread cannot afford.
function awWatchedIds() as Object
    out = {}
    for each r in awProgressRows()
        if awRowWatched(r) then out[r.id] = true
    end for
    return out
end function

function awRowWatched(r as Object) as Boolean
    if r.seen = true then return true
    return r.dur > 0 and r.posn >= (r.dur * 95) / 100
end function

' How full the 32 KB budget is, so Library can tell the truth about it.
function awStorageUsed() as Integer
    return Len(awReadKey("fav")) + Len(awReadKey("prog")) + Len(awReadKey("pl")) + Len(awReadKey("uch"))
end function

' ---- settings -------------------------------------------------------------
' Booleans live as "1"/"0" so a missing key reads as the empty string and the
' caller decides the default — there is no tri-state to get wrong later.
function awGetSetting(key as String, dflt as Boolean) as Boolean
    v = awReadKey("s_" + key)
    if v = "" then return dflt
    return (v = "1")
end function

sub awSetSetting(key as String, on as Boolean)
    if on
        awWriteKey("s_" + key, "1")
    else
        awWriteKey("s_" + key, "0")
    end if
end sub

sub awClearProgress()
    ' "prog" is the key every reader uses. This wrote "progress", a key
    ' nothing reads, so Clear progress cleared nothing.
    awWriteKey("prog", "")
end sub

' Mark a film watched WITHOUT playing it, and un-mark it. Watched is expressed
' as a progress row at >=95% (awIsResumable's own threshold), so the Library,
' the hide-watched filter and the resume label all agree by construction rather
' than by a second flag that could drift out of step with them.
sub awMarkWatched(id as String, dur as Integer)
    d = dur
    if d <= 0 then d = 3600
    awSetProgress(id, d, d)
end sub

sub awClearProgressFor(id as String)
    rows = awProgressRows()
    out = []
    for each r in rows
        if r.id <> id then out.Push(awProgressLine(r))
    end for
    awWriteKey("prog", awJoin(out, Chr(10)))
end sub

' "Start from the beginning" moves the bookmark; it says nothing about whether
' the title has been seen.
sub awRestartProgress(id as String)
    if awIsWatched(id) then awSetProgress(id, 0, awGetDuration(id)) else awClearProgressFor(id)
end sub

function awIsWatched(id as String) as Boolean
    r = awProgressRow(id)
    if r = invalid then return false
    return awRowWatched(r)
end function

' Where Play starts (iOS-DESIGN 4.3b): the first title not marked watched, or
' the top when all of them are.
function awFirstUnwatched(ids as Object) as Integer
    for i = 0 to ids.Count() - 1
        if not awIsWatched(ids[i]) then return i
    end for
    return 0
end function

' A fresh random order of 0..n-1, each index once (Fisher-Yates).
function awShuffledOrder(n as Integer) as Object
    out = []
    for i = 0 to n - 1
        out.Push(i)
    end for
    for i = n - 1 to 1 step -1
        j = Rnd(i + 1) - 1
        t = out[i] : out[i] = out[j] : out[j] = t
    end for
    return out
end function

' ---- playlists ------------------------------------------------------------
'
' One registry key, one line per playlist: id <TAB> name <TAB> id,id,id
' Tab is the field separator because a film title can contain almost anything
' else and a viewer naming a playlist can type almost anything at all — the
' name is sanitised on the way in rather than trusted on the way out.
function awMaxPlaylists() as Integer : return 20 : end function
function awMaxPlaylistItems() as Integer : return 100 : end function

function awSanitizeName(s as String) as String
    out = ""
    for i = 0 to Len(s) - 1
        c = Mid(s, i + 1, 1)
        if c <> Chr(9) and c <> Chr(10) and c <> Chr(13) then out = out + c
    end for
    if Len(out) > 40 then out = Left(out, 40)
    return out
end function

function awPlaylists() as Object
    out = []
    for each line in awSplit(awReadKey("pl"), Chr(10))
        if line <> ""
            f = awSplit(line, Chr(9))
            if f.Count() >= 2
                ids = []
                if f.Count() >= 3 and f[2] <> ""
                    for each a in awSplit(f[2], ",")
                        if a <> "" then ids.Push(a)
                    end for
                end if
                out.Push({ id: f[0], name: f[1], ids: ids })
            end if
        end if
    end for
    return out
end function

function awWritePlaylists(lists as Object) as Boolean
    rows = []
    for each p in lists
        rows.Push(p.id + Chr(9) + p.name + Chr(9) + awJoin(p.ids, ","))
    end for
    return awWriteKey("pl", awJoin(rows, Chr(10)))
end function

' Returns the new playlist id, or invalid when the cap is reached — the caller
' must be able to SAY the library is full rather than silently doing nothing.
function awCreatePlaylist(name as String) as Dynamic
    lists = awPlaylists()
    if lists.Count() >= awMaxPlaylists() then return invalid
    clean = awSanitizeName(name)
    if clean = "" then clean = "Playlist " + fmt(lists.Count() + 1)
    ' A monotonic id from the clock: the registry has no autoincrement and two
    ' playlists sharing an id would silently merge.
    id = "p" + fmt(nowSecondsStore())
    for each p in lists
        if p.id = id then id = id + "x"
    end for
    lists.Push({ id: id, name: clean, ids: [] })
    if not awWritePlaylists(lists) then return invalid
    return id
end function

function nowSecondsStore() as Integer
    dt = CreateObject("roDateTime")
    return dt.AsSeconds()
end function

function awAddToPlaylist(plID as String, aid as String) as Boolean
    lists = awPlaylists()
    for each p in lists
        if p.id = plID
            for each a in p.ids
                if a = aid then return true      ' already there; not an error
            end for
            if p.ids.Count() >= awMaxPlaylistItems() then return false
            p.ids.Push(aid)
            return awWritePlaylists(lists)
        end if
    end for
    return false
end function

sub awRenamePlaylist(plID as String, name as String)
    clean = awSanitizeName(name)
    if clean = "" then return
    lists = awPlaylists()
    for each p in lists
        if p.id = plID then p.name = clean
    end for
    awWritePlaylists(lists)
end sub

' Moves one title one place; false when it is already at that end.
function awMoveInPlaylist(plID as String, aid as String, delta as Integer) as Boolean
    lists = awPlaylists()
    for each p in lists
        if p.id = plID
            for i = 0 to p.ids.Count() - 1
                if p.ids[i] = aid
                    j = i + delta
                    if j < 0 or j >= p.ids.Count() then return false
                    t = p.ids[j] : p.ids[j] = p.ids[i] : p.ids[i] = t
                    return awWritePlaylists(lists)
                end if
            end for
        end if
    end for
    return false
end function

sub awRemoveFromPlaylist(plID as String, aid as String)
    lists = awPlaylists()
    for each p in lists
        if p.id = plID
            keep = []
            for each a in p.ids
                if a <> aid then keep.Push(a)
            end for
            p.ids = keep
        end if
    end for
    awWritePlaylists(lists)
end sub

sub awDeletePlaylist(plID as String)
    keep = []
    for each p in awPlaylists()
        if p.id <> plID then keep.Push(p)
    end for
    awWritePlaylists(keep)
end sub

' ---- self-test ------------------------------------------------------------
'
' A round-trip over the registry, triggered by the deep link
' `contentId=selftest:store`. There is no offline BrightScript runner and the
' registry cannot be read by any external tool, so this is the ONLY way to
' prove the persistence layer from outside the app — the same reason tvOS
' carries FunctionalAudit and Sched carries its known-answer vectors.
'
' It writes to REAL keys and restores what it found, because a test against a
' different key proves the test works and nothing else.
function awStoreSelfTest() as String
    savedFav = awReadKey("fav")
    savedProg = awReadKey("prog")
    savedPl = awReadKey("pl")
    fails = []

    awWriteKey("fav", "")
    awWriteKey("prog", "")
    awWriteKey("pl", "")

    if awToggleFavorite("aw_test_a") <> true then fails.Push("toggleFavorite did not add")
    if not awIsFavorite("aw_test_a") then fails.Push("favorite did not persist")
    if awToggleFavorite("aw_test_a") <> false then fails.Push("toggleFavorite did not remove")
    if awIsFavorite("aw_test_a") then fails.Push("favorite survived removal")

    awSetProgress("aw_test_b", 300, 1200)
    if awGetProgress("aw_test_b") <> 300 then fails.Push("progress position wrong")
    if awGetDuration("aw_test_b") <> 1200 then fails.Push("progress duration wrong")
    if awIsWatched("aw_test_b") then fails.Push("25% counted as watched")
    awMarkWatched("aw_test_b", 1200)
    if not awIsWatched("aw_test_b") then fails.Push("markWatched did not stick")
    awSetProgress("aw_test_b", 300, 1200)
    if not awIsWatched("aw_test_b") then fails.Push("leaving a rewatch early lost watched")
    if awGetProgress("aw_test_b") <> 300 then fails.Push("a rewatch lost its place")
    awSetProgress("aw_test_b", 320, 1200, "aw-show", "An episode")
    if not awIsWatched("aw_test_b") then fails.Push("watched did not survive an owner and title")
    awRestartProgress("aw_test_b")
    if not awIsWatched("aw_test_b") or awGetProgress("aw_test_b") <> 0 then fails.Push("Start from the beginning lost watched")
    awSetProgress("aw_test_h", 300, 1200)
    awRestartProgress("aw_test_h")
    if awGetDuration("aw_test_h") <> 0 then fails.Push("restart left an unwatched row")
    if awFirstUnwatched(["aw_test_b", "aw_test_g"]) <> 1 then fails.Push("Play did not skip a watched title")
    if awFirstUnwatched(["aw_test_b"]) <> 0 then fails.Push("Play did not return to the top of a watched list")
    awClearProgressFor("aw_test_b")
    if awGetProgress("aw_test_b") <> 0 then fails.Push("clearProgressFor left a row")
    if awIsWatched("aw_test_b") then fails.Push("Mark as not watched left it watched")

    order = awShuffledOrder(12)
    seen = {}
    for each o in order
        seen[fmt(o)] = true
    end for
    if seen.Count() <> 12 then fails.Push("shuffle did not hold each title exactly once")
    if FormatJson(order) = FormatJson(awShuffledOrder(12)) then fails.Push("two shuffles came back identical")

    id = awCreatePlaylist("Test " + Chr(9) + "List")
    if id = invalid
        fails.Push("createPlaylist refused")
    else
        lists = awPlaylists()
        if lists.Count() <> 1 then fails.Push("expected 1 playlist, got " + fmt(lists.Count()))
        ' The tab MUST be stripped: it is the field separator, and a name
        ' carrying one would split the record and corrupt every playlist after
        ' it in the file.
        if Instr(1, lists[0].name, Chr(9)) > 0 then fails.Push("tab survived sanitize — record separator corrupted")
        if not awAddToPlaylist(id, "aw_test_c") then fails.Push("addToPlaylist failed")
        if not awAddToPlaylist(id, "aw_test_c") then fails.Push("re-adding the same id should be a no-op, not a failure")
        if awPlaylists()[0].ids.Count() <> 1 then fails.Push("duplicate id was stored twice")
        awAddToPlaylist(id, "aw_test_d")
        if awPlaylists()[0].ids.Count() <> 2 then fails.Push("second id not stored")
        awAddToPlaylist(id, "aw_test_e")
        if not awMoveInPlaylist(id, "aw_test_e", -1) then fails.Push("move refused")
        if awPlaylists()[0].ids[1] <> "aw_test_e" then fails.Push("move did not move")
        if awMoveInPlaylist(id, "aw_test_c", -1) then fails.Push("move ran past the top")
        awRemoveFromPlaylist(id, "aw_test_e")
        awRenamePlaylist(id, "Renamed")
        if awPlaylists()[0].name <> "Renamed" then fails.Push("rename did not stick")
        awRemoveFromPlaylist(id, "aw_test_c")
        if awPlaylists()[0].ids.Count() <> 1 then fails.Push("removeFromPlaylist did not remove")
        awDeletePlaylist(id)
        if awPlaylists().Count() <> 0 then fails.Push("deletePlaylist did not delete")
    end if

    savedUch = awReadKey("uch")
    awWriteKey("uch", "")

    ' A full library: a new favorite is refused and says so, a bookmark still
    ' saves (the oldest row goes), and a setting still saves.
    awWriteKey("prog", "")
    awSetProgress("aw_test_1", 300, 1200)
    awSetProgress("aw_test_2", 300, 1200)
    awPutKey("pl", String(awMaxStorage() - awStorageUsed(), "x"))
    if awToggleFavorite("aw_test_full") <> invalid then fails.Push("a full library took a favorite")
    awSetProgress("aw_test_3", 300, 1200)
    if awGetProgress("aw_test_3") <> 300 then fails.Push("a full library lost the bookmark")
    if awGetProgress("aw_test_2") <> 300 then fails.Push("a newer bookmark went before the oldest")
    if awGetProgress("aw_test_1") <> 0 then fails.Push("the oldest bookmark did not make room")
    awSetSetting("aw_test_flag", true)
    if not awGetSetting("aw_test_flag", false) then fails.Push("a full library refused a setting")
    awWriteKey("pl", "")
    awWriteKey("prog", "")
    uid = awCreateUserChannel("Test " + Chr(9) + "Channel", "silent-film", 1920)
    if uid = invalid
        fails.Push("createUserChannel refused")
    else
        ch = awUserChannels()
        if ch.Count() <> 1 then fails.Push("expected 1 user channel, got " + fmt(ch.Count()))
        if Instr(1, ch[0].name, Chr(9)) > 0 then fails.Push("tab survived sanitize in a channel name")
        if ch[0].type <> "silent-film" then fails.Push("channel type not stored")
        if ch[0].decade <> 1920 then fails.Push("channel decade not stored")
        awDeleteUserChannel(uid)
        if awUserChannels().Count() <> 0 then fails.Push("deleteUserChannel did not delete")
    end if
    awPutKey("uch", savedUch)

    if AWFold("château élysée ñandú") <> "chateau elysee nandu" then fails.Push("fold: " + AWFold("château élysée ñandú"))
    if AWFold(LCase("MÉLIÈS")) <> "melies" then fails.Push("fold of capitals")
    if AWFold("Blacksmith") <> "Blacksmith" then fails.Push("fold touched plain text")
    if AWSearchRank("Georges Méliès", "", true, "melies") <> 4 then fails.Push("rank did not fold the title")
    if AWSearchRank("Le Voyage", "Georges Méliès", true, "melies") <> 4 then fails.Push("rank did not fold the director")
    if AWSearchRank("Kane", "", true, "kane") <> 0 then fails.Push("exact title is not first")
    if AWSearchRank("The Kane Mutiny", "", false, "kane") <> 3 then fails.Push("the + query is not a prefix")
    if AWSearchRank("Citizen Kane", "", true, "kane") <> 4 then fails.Push("title containing the query")
    if AWSearchRank("Onibaba", "Kaneto Shindo", true, "kane") <> 4 then fails.Push("director containing the query")
    if AWSearchRank("Onibaba", "", false, "kane") <> 7 then fails.Push("a blob match ranks last")

    awSetSetting("aw_test_flag", true)
    if not awGetSetting("aw_test_flag", false) then fails.Push("setting did not persist")
    awSetSetting("aw_test_flag", false)
    if awGetSetting("aw_test_flag", true) then fails.Push("setting false read back as default")

    awPutKey("fav", savedFav)
    awPutKey("prog", savedProg)
    awPutKey("pl", savedPl)

    if fails.Count() = 0 then return "AWPL selftest PASS (52 assertions)"
    out = "AWPL selftest FAIL:"
    for each f in fails
        out = out + Chr(10) + "   - " + f
    end for
    return out
end function

' ---- user channels --------------------------------------------------------
'
' A channel the viewer defined: a name plus the two facets the web index can
' actually answer (content type and decade). One line each, tab separated, in
' the same registry the rest of this file uses.
function awMaxUserChannels() as Integer : return 10 : end function

function awUserChannels() as Object
    out = []
    for each line in awSplit(awReadKey("uch"), Chr(10))
        if line <> ""
            f = awSplit(line, Chr(9))
            if f.Count() >= 4
                out.Push({ id: f[0], name: f[1], type: f[2], decade: Int(Val(f[3])) })
            end if
        end if
    end for
    return out
end function

function awCreateUserChannel(name as String, chType as String, decade as Integer) as Dynamic
    lists = awUserChannels()
    if lists.Count() >= awMaxUserChannels() then return invalid
    id = "u" + fmt(nowSecondsStore())
    for each c in lists
        if c.id = id then id = id + "x"
    end for
    lists.Push({ id: id, name: awSanitizeName(name), type: chType, decade: decade })
    rows = []
    for each c in lists
        rows.Push(c.id + Chr(9) + c.name + Chr(9) + c.type + Chr(9) + fmt(c.decade))
    end for
    if not awWriteKey("uch", awJoin(rows, Chr(10))) then return invalid
    return id
end function

sub awDeleteUserChannel(chID as String)
    rows = []
    for each c in awUserChannels()
        if c.id <> chID
            rows.Push(c.id + Chr(9) + c.name + Chr(9) + c.type + Chr(9) + fmt(c.decade))
        end if
    end for
    awWriteKey("uch", awJoin(rows, Chr(10)))
end sub

' ---- sharing a playlist ---------------------------------------------------
'
' The share format is one link that CARRIES the playlist — there is no server,
' so the list travels in the URL itself (docs/PLAYLIST-SHARING.md). Every other
' platform deflates the payload before base64; BrightScript has base64 on
' roByteArray and no deflate at all, which is precisely why the format defines
' a '0'-prefixed UNCOMPRESSED variant. Every decoder takes both; only encoders
' choose, and this is the one encoder that cannot compress.
'
' The cost of that is real and is the reason for the cap below: an uncompressed
' payload is roughly 2.5x the deflated one, so a Roku's link is the longest any
' platform emits and it is the one most likely to exceed what a QR can hold.
function awPlaylistShareLimit() as Integer : return 50 : end function

' The largest byte-mode payload a version-40 QR at EC level L can hold. Past
' this AWQRPng returns "" and the share card has nothing to draw, so the caller
' is told BEFORE it builds a card it cannot fill.
function awQRByteCeiling() as Integer : return 2953 : end function

' Returns { url, shown, total, tooLong } — never invalid, so the caller always
' has something honest to put on screen.
function awPlaylistShareURL(plID as String) as Object
    name = ""
    ids = []
    for each p in awPlaylists()
        if p.id = plID
            name = p.name
            ids = p.ids
        end if
    end for
    total = ids.Count()
    keep = []
    for each a in ids
        if keep.Count() < awPlaylistShareLimit() then keep.Push(a)
    end for

    payload = FormatJSON({ n: name, i: keep })
    ba = CreateObject("roByteArray")
    ba.FromAsciiString(payload)
    ' base64url, unpadded — the same alphabet every other platform emits, so a
    ' link made here decodes in watch.js without a special case.
    b64 = ba.ToBase64String()
    out = ""
    for i = 0 to Len(b64) - 1
        c = Mid(b64, i + 1, 1)
        if c = "+"
            out = out + "-"
        else if c = "/"
            out = out + "_"
        else if c <> "="
            out = out + c
        end if
    end for

    ' the PATH is /list/ and the playlist rides the FRAGMENT: a browser never
    ' sends a fragment to a server, so the list stays off ours, while the path
    ' is what a native app can match (an Android intent filter cannot see a
    ' fragment at all).
    ' /list/ is also a real 200 page, and several crawlers decline to preview
    ' a 404 — which matters for a link made to be posted.
    url = "https://archivewatch.org/list/#0" + out
    return {
        url: url,
        shown: keep.Count(),
        total: total,
        tooLong: (Len(url) > awQRByteCeiling())
    }
end function
