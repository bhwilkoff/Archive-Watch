sub init()
    m.top.functionName = "run"
end sub

sub run()
    ' The field starts at 0, and 0 is nobody's question.
    m.served = 0
    port = CreateObject("roMessagePort")
    ' queryId is the ONLY trigger. Observing every query field separately would
    ' recompute once per field on a multi-field change; the caller sets the
    ' fields and then bumps queryId exactly once.
    m.top.ObserveField("queryId", port)
    ' A single-id lookup rides its own field so it can never be coalesced
    ' into (or answered by) a query. Served from the EVENT's data, not the
    ' field: two ids set back to back are two answers.
    m.top.ObserveField("lookupId", port)
    ' The viewer's own ids (Continue Watching, Library) ride their own field
    ' for the same reason lookupId does: merged into the query bag they were
    ' answered as whatever search or Browse submit landed beside them.
    m.top.ObserveField("resolveIds", port)
    m.top.ObserveField("facetAsk", port)
    m.top.ObserveField("moreAsk", port)
    m.top.ObserveField("reload", port)

    ' ONE download per launch. HomeTask has already fetched these exact bytes
    ' for the first paint and left them in tmp:/ (HomeTask.saveIndex); reading
    ' them back costs the parse, not a second 7 MB transfer.
    idx = invalid
    body = ReadAsciiFile("tmp:/catalog-index.json")
    if body <> ""
        DeleteFile("tmp:/catalog-index.json")
        idx = ParseJson(body)
        body = ""
        print "AWSVC index from HomeTask's copy ok="; (idx <> invalid)
    end if
    ' A fetch that fails is asked again, backing off, for as long as the
    ' channel is open. It used to `return`, which ended this task for the
    ' session: Browse, Search, Collections and every deep link sat empty with
    ' nothing on screen saying why. `error` says it to the Scene.
    waitMs = 2000
    while not indexUsable(idx)
        idx = fetchIndex()
        if not indexUsable(idx)
            print "AWSVC index unavailable; retrying in "; waitMs; "ms"
            m.top.loadError = "index"
            sleep(waitMs)
            waitMs = waitMs * 2
            if waitMs > 60000 then waitMs = 60000
        end if
    end while
    m.top.loadError = ""
    m.items = idx.items
    m.collections = idx.collections
    m.facets = idx.facets
    if m.facets = invalid then m.facets = {}
    m.facets.collections = idx.collectionIds
    ' The curated titles and blurbs ride in the package (see tools/roku.py),
    ' the MEMBERSHIP rides in the index. Neither is fetched twice.
    m.colMeta = []
    cm = ReadAsciiFile("pkg:/data/collections.json")
    if cm <> ""
        parsed = ParseJson(cm)
        if parsed <> invalid and parsed.collections <> invalid then m.colMeta = parsed.collections
    end if
    print "AWSVC ready items="; m.items.Count(); " collections="; m.colMeta.Count()
    m.top.ready = true
    ' A query issued BEFORE this task started is not in the port: the observer
    ' above is attached inside run(), so a queryId bump from a deep link that
    ' opened Library during the first paint was simply lost, and Library sat
    ' on "Nothing here yet" under a header counting its own rows. Serve the
    ' newest such query now; `served` keeps a queued duplicate from answering
    ' twice, which would misroute the second result in the Scene.
    sxStart()
    if m.top.queryId > m.served then runQuery()
    ' An id set between the observer above and this line is BOTH in the field
    ' and in the port; serve it once and let its event pass.
    caughtUp = m.top.lookupId
    if caughtUp <> "" then lookupOne(caughtUp)
    ' The newest resolve set before this line; its event (if any) carries the
    ' same list and answers it again, which repaints nothing new.
    pendingIds = m.top.resolveIds
    if pendingIds <> invalid
        if pendingIds.Count() > 0 then resolveIds(pendingIds)
    end if
    sxStart()
    while true
        ' Idle time builds the search text; a query that arrives first finishes it.
        if m.sx.next < m.items.Count()
            msg = wait(20, port)
            if msg = invalid then sxBuild(96)
        else
            msg = wait(0, port)
        end if
        if type(msg) = "roSGNodeEvent"
            f = msg.GetField()
            if f = "queryId" and m.top.queryId > m.served then runQuery()
            if f = "lookupId"
                if msg.GetData() = caughtUp
                    caughtUp = ""
                else
                    lookupOne(msg.GetData())
                end if
            end if
            if f = "facetAsk" then countFacet(msg.GetData())
            if f = "moreAsk" then moreRows(msg.GetData())
            if f = "reload" then reloadIndex()
            if f = "resolveIds"
                ids = msg.GetData()
                if ids <> invalid
                    if ids.Count() > 0 then resolveIds(ids)
                end if
            end if
        end if
    end while
end sub

' The copy HomeTask just left in tmp:/. Nothing on screen is repainted: the next
' question is answered from the new catalog.
sub reloadIndex()
    body = ReadAsciiFile("tmp:/catalog-index.json")
    if body = "" then return
    DeleteFile("tmp:/catalog-index.json")
    idx = ParseJson(body)
    body = ""
    if not indexUsable(idx) then return
    m.items = idx.items
    m.collections = idx.collections
    m.facets = idx.facets
    if m.facets = invalid then m.facets = {}
    m.facets.collections = idx.collectionIds
    m.toons = invalid
    m.kept = invalid : m.keptKey = "" : m.textKey = "" : m.shown = invalid : m.rowByID = invalid
    m.sx = invalid
    sxStart()
    print "AWSVC reloaded items="; m.items.Count()
end sub

function indexUsable(idx as Dynamic) as Boolean
    if idx = invalid then return false
    if GetInterface(idx, "ifAssociativeArray") = invalid then return false
    return (idx.items <> invalid)
end function

function fetchIndex() as Object
    x = CreateObject("roUrlTransfer")
    ' A per-launch cache-buster: the Pages CDN holds the index for ten
    ' minutes per variant, and a device that fetches ONCE per launch was
    ' reading a copy from before the mature-content republish (measured:
    ' 9 hits on the device against 7 in the fresh file). The origin serves
    ' the current file for any query string.
    dt = CreateObject("roDateTime")
    x.SetUrl("https://archivewatch.org/catalog-index.json?t=" + fmt(dt.AsSeconds()))
    x.SetCertificatesFile("common:/certs/ca-bundle.crt")
    x.InitClientCertificates()
    x.AddHeader("User-Agent", "ArchiveWatch-Roku/0.4 (+https://archivewatch.org)")
    x.EnableEncodings(true)
    body = x.GetToString()
    if m.global.HasField("awOffline")
        if m.global.awOffline then body = ""      ' selftest:offline
    end if
    if body = ""
        print "AWSVC index fetch failed"
        return invalid
    end if
    idx = ParseJson(body)
    body = ""
    if idx = invalid then print "AWSVC index parse failed"
    return idx
end function

' Every reply carries the queryId it answers and its own total ON THE NODE.
' Read off the service's fields instead, both could already belong to the
' next query by the time the Scene's observer ran.
sub publish(root as Object, total as Integer)
    root.AddField("awQid", "integer", false)
    root.AddField("awTotal", "integer", false)
    root.awQid = m.served
    root.awTotal = total
    m.top.total = total
    m.top.results = root
end sub

' Index row order (build_catalog_index.py fields):
'   0 id  1 title  2 year  3 contentType  4 poster  5 pro  6 search  7 backdrop
'   8 playable  9 documentary  10 rating10  11 votes  12 director  13 genres
'   ... 18 noRecommend  19 ratingRank100 (schema 16, Decision 171)
'
' Columns 10-13 arrived at schema 10. EVERY read of them is guarded, because a
' device that has cached an older index must keep working — the catalog is
' fetched at launch and a client is not entitled to assume today's schema.
' One pass over 26,965 rows collecting only the ~3,100 ids the 26 curated
' collections name — the same shape HomeTask uses, and for the same reason:
' scanning once per collection would be 26 passes on the wrong thread.
' Cartoon Mode's rows: the characters and themes every app has (KidsContent.swift,
' CartoonMode.kt). A character is matched anywhere in the title and search text, a
' theme's words only whole: "car" is in "Oscar".
function cartoonGroups() as Object
    return [
        { name: "Popeye", any: ["popeye"] },
        { name: "Betty Boop", any: ["betty boop"] },
        { name: "Porky Pig", any: ["porky"] },
        { name: "Mr. Magoo", any: ["magoo"] },
        { name: "Looney Tunes", any: ["looney"] },
        { name: "Felix the Cat", any: ["felix"] },
        { name: "Daffy Duck", any: ["daffy"] },
        { name: "Bosko", any: ["bosko"] },
        { name: "Mighty Mouse", any: ["mighty mouse"] },
        { name: "Casper", any: ["casper"] },
        { name: "Mickey Mouse", any: ["mickey mouse"] },
        { name: "Superman", any: ["superman"] },
        { name: "Little Lulu", any: ["little lulu"] },
        { name: "Gulliver", any: ["gulliver"] },
        { name: "Gerald McBoing-Boing", any: ["mcboing"] },
        { name: "Bimbo", any: ["bimbo"] },
        { name: "Funny Animals", words: ["mouse", "cat", "dog", "rabbit", "bear", "duck", "pig", "fox", "squirrel"] },
        { name: "Sing-Along", words: ["song", "music", "sing", "musical", "jazz", "band", "melody"] },
        { name: "Fairy Tales", words: ["fairy", "tale", "prince", "princess", "king", "queen", "castle", "giant", "witch"] },
        { name: "Under the Sea", words: ["sea", "ocean", "fish", "underwater", "mermaid", "whale", "pirate", "sailor"] },
        { name: "Space & Robots", words: ["space", "rocket", "planet", "moon", "robot", "mars", "martian", "future"] },
        { name: "Spooky Fun", words: ["ghost", "spooky", "haunted", "skeleton", "goblin"] },
        { name: "Holidays", words: ["christmas", "santa", "holiday", "new year", "easter", "halloween"] },
        { name: "Things That Go", words: ["car", "auto", "airplane", "plane", "train", "truck", "race"] },
        { name: "Big Adventures", words: ["adventure", "jungle", "island", "treasure", "explorer", "safari"] },
        { name: "1930s Toons", decade: 1930 },
        { name: "1940s Toons", decade: 1940 },
        { name: "1950s Toons", decade: 1950 }
    ]
end function

' Cartoons fit for a children's page (KidsRules): professional art, may be recommended,
' nothing frightening, none of archive.org's health and sex-education films, which are
' typed as animation too. The words of all of them stand in one string, a mark between
' films, so a word is looked for once and not once a film.
function cartoonPool() as Object
    if m.toons <> invalid then return m.toons
    ' Film by film: the same expression over one long string took 80 s on the XD.
    letters = CreateObject("roRegex", "[^a-z]+", "")
    p = { rows: [], starts: [], text: "" }
    part = ""
    at = 1
    for each r in m.items
        if r[3] = "animation" and r[5] = 1 and not noRec(r)
            t = " " + letters.ReplaceAll(LCase(fmt(r[1]) + " " + fmt(r[6]) + " " + fmt(r[13])), " ") + " |"
            p.rows.Push(r)
            p.starts.Push(at)
            at = at + Len(t)
            part = part + t
            if Len(part) > 4000
                p.text = p.text + part
                part = ""
            end if
        end if
    end for
    p.text = p.text + part
    never = []
    for each w in [" horror ", " war ", " wars ", " nightmare", " death", " ghost story", " macabre", " sex ", " contracept", " birth control", " reproduction", " venereal", " puberty", " menstruat"]
        toonsHolding(p, w, never)
    end for
    p.never = {}
    for each n in never
        p.never[n.ToStr()] = true
    end for
    m.toons = p
    return p
end function

' The place of each film whose words hold `w`, added to `out`.
sub toonsHolding(p as Object, w as String, out as Object)
    at = Instr(1, p.text, w)
    while at > 0
        lo = 0 : hi = p.starts.Count() - 1
        while lo < hi
            half = Int((lo + hi + 1) / 2)
            if p.starts[half] <= at then lo = half else hi = half - 1
        end while
        out.Push(lo)
        if lo + 1 >= p.starts.Count() then return
        at = Instr(p.starts[lo + 1], p.text, w)
    end while
end sub

' Party Play: a shuffled lineup that LEANS colour. Decision 084 measured the
' colour reading as a coin flip near its threshold, so black and white is
' de-emphasised, never excluded — a wrong reading must not hide Casablanca
' from a party.
sub buildParty()
    colour = []
    rest = []
    for each r in m.items
        awSkip = (r[5] <> 1) or noRec(r)
        if not awSkip then awSkip = (Left(fmt(r[0]), 7) = "series:")
        if not awSkip
            t = LCase(fmt(r[3]))
            awSkip = (t <> "feature-film" and t <> "animation" and t <> "short-film")
        end if
        if not awSkip
            cm = ""
            if r.Count() > 14 and r[14] <> invalid then cm = LCase(fmt(r[14]))
            if cm = "b"
                rest.Push(r)
            else
                colour.Push(r)
            end if
        end if
    end for
    pool = []
    for each r in colour
        pool.Push(r)
    end for
    for each r in rest
        pool.Push(r)
    end for
    root = CreateObject("roSGNode", "ContentNode")
    n = 0
    used = {}
    guard = 0
    ' Draw from the COLOUR half first by sampling its range before the tail.
    span = colour.Count()
    if span < 40 then span = pool.Count()
    while n < 40 and guard < 600
        guard = guard + 1
        i = Rnd(span) - 1
        if used[fmt(i)] = invalid and i < pool.Count()
            used[fmt(i)] = true
            appendRow(root, pool[i])
            n = n + 1
        end if
    end while
    print "AWSVC party color="; colour.Count(); " bw="; rest.Count(); " picked="; n
    publish(root, n)
end sub

' Cover Art Wall: as many professionally-presented posters as the wall needs.
sub buildWall()
    pool = []
    for each r in m.items
        if r[5] = 1 and r[4] <> invalid and Left(fmt(r[0]), 7) <> "series:" and not noRec(r)
            ' Film posters only, as on Apple TV: the other sources hold stills too.
            u = r[4]
            if Instr(1, u, "image.tmdb.org") > 0 or Instr(1, u, "m.media-amazon.com") > 0 or Instr(1, u, "fanart.tv") > 0 then pool.Push(r)
        end if
    end for
    root = CreateObject("roSGNode", "ContentNode")
    n = 0
    used = {}
    guard = 0
    while n < 120 and guard < 2000
        guard = guard + 1
        i = Rnd(pool.Count()) - 1
        if used[fmt(i)] = invalid
            used[fmt(i)] = true
            appendRow(root, pool[i])
            n = n + 1
        end if
    end while
    print "AWSVC wall pool="; pool.Count(); " picked="; n
    publish(root, n)
end sub

sub buildCartoons()
    span = CreateObject("roTimespan")
    pool = cartoonPool()
    root = CreateObject("roSGNode", "ContentNode")
    shown = 0
    for each g in cartoonGroups()
        hits = []
        if g.any <> invalid
            for each w in g.any
                toonsHolding(pool, w, hits)
            end for
        else if g.words <> invalid
            for each w in g.words
                toonsHolding(pool, " " + w + " ", hits)
                toonsHolding(pool, " " + w + "s ", hits)
            end for
        else
            for i = 0 to pool.rows.Count() - 1
                y = pool.rows[i][2]
                if y <> invalid
                    if y >= g.decade and y < g.decade + 10 then hits.Push(i)
                end if
            end for
        end if
        hits.Sort()
        found = []
        last = -1
        for each i in hits
            if i <> last and found.Count() < 20 and pool.never[i.ToStr()] = invalid then found.Push(pool.rows[i])
            last = i
        end for
        least = 6
        if g.any <> invalid then least = 3
        if found.Count() >= least
            row = root.CreateChild("ContentNode")
            row.title = g.name
            for each r in found
                appendRow(row, r)
            end for
            shown = shown + 1
        end if
    end for
    print "AWSVC cartoons rows="; shown; " of "; pool.rows.Count(); " in "; span.TotalMilliseconds(); "ms"
    publish(root, shown)
end sub

' Play All: shuffled, mostly color, as on every app (KidsContent.colorEmphasized).
sub buildCartoonLineup()
    color = []
    rest = []
    pool = cartoonPool()
    for i = 0 to pool.rows.Count() - 1
        r = pool.rows[i]
        old = false
        if r[2] <> invalid then old = (r[2] < 1930)
        if pool.never[i.ToStr()] = invalid
            if fmt(r[14]) = "c" or (fmt(r[14]) <> "b" and not old) then color.Push(r) else rest.Push(r)
        end if
    end for
    root = CreateObject("roSGNode", "ContentNode")
    for n = 1 to 60
        from = color
        if rest.Count() > 0 and (color.Count() = 0 or Rnd(100) <= 13) then from = rest
        if from.Count() = 0 then exit for
        i = Rnd(from.Count()) - 1
        appendRow(root, from[i])
        from.Delete(i)
    end for
    publish(root, root.GetChildCount())
end sub


' F16 — the Collections landing is a grid of CARDS, one per curated
' collection (the tvOS CollectionsView shape): title, blurb, accent, a count
' and three posters for a composite. One pass over the index, as
' buildCollections does; the membership lists cap at 120 in the published
' index, so a count at the cap is stated as "120+".
sub buildCollectionCards()
    span = CreateObject("roTimespan")
    span.Mark()
    root = CreateObject("roSGNode", "ContentNode")
    if m.collections = invalid or m.colMeta.Count() = 0
        publish(root, 0)
        return
    end if
    want = {}
    for each c in m.colMeta
        ids = m.collections[c.id]
        if ids <> invalid
            for each aid in ids
                want[aid] = true
            end for
        end if
    end for
    found = {}
    sets = {}
    for each r in m.items
        aid = fmt(r[0])
        if want[aid] <> invalid then found[aid] = r
        g = r[20]
        if g <> invalid
            if sets[g] = invalid then sets[g] = 1 else sets[g] = sets[g] + 1
        end if
    end for
    ' How many films each collection holds: the lists above stop at 120.
    counts = {}
    if m.facets.collections <> invalid
        for each g in sets
            for each part in g.Split("|")
                if part <> ""
                    name = m.facets.collections[Int(Val(part))]
                    if counts[name] = invalid then counts[name] = sets[g] else counts[name] = counts[name] + sets[g]
                end if
            end for
        end for
    end if
    shown = 0
    for each c in m.colMeta
        ids = m.collections[c.id]
        ' `continue for` needs newer firmware than this channel's floor.
        if ids <> invalid
            n = 0
            pro = []
            anyArt = []
            for each aid in ids
                r = found[aid]
                if r <> invalid
                    n = n + 1
                    ' Decision 149: a card's faces are CHOSEN; the film still counts.
                    if r[4] <> invalid and fmt(r[4]) <> "" and not noRec(r)
                        if r[5] = 1 and pro.Count() < 3 then pro.Push(fmt(r[4]))
                        if anyArt.Count() < 3 then anyArt.Push(fmt(r[4]))
                    end if
                end if
            end for
            ' Thinner than a screenful is a gap in the data, not a collection.
            ' (`continue for` needs newer firmware than this channel's floor.)
            if n >= 6
                if pro.Count() < 3 then pro = anyArt
                card = root.CreateChild("ContentNode")
                card.id = c.id
                card.title = c.title
                card.AddField("awBlurb", "string", false)
                card.AddField("awAccent", "string", false)
                card.AddField("awCount", "integer", false)
                card.AddField("awPosters", "array", false)
                if c.blurb <> invalid then card.awBlurb = c.blurb
                if c.accent <> invalid then card.awAccent = BroadcastSafe(c.accent)
                if counts[c.id] <> invalid then card.awCount = counts[c.id] else card.awCount = n
                card.awPosters = pro
                shown = shown + 1
            end if
        end if
    end for
    print "AWSVC collection cards="; shown; " of "; m.colMeta.Count(); " in "; span.TotalMilliseconds(); "ms"
    publish(root, shown)
end sub

' Reservoir sampling: one pass, one row kept, no second array of 26,965
' candidates built only to throw all but one of them away.
sub pickRandom(spec as String)
    want = LCase(spec)
    anyType = (want = "" or want = "any")
    rnd = CreateObject("roDeviceInfo").GetRandomUUID()
    seen = 0
    keep = invalid
    ' F17 — "tv-series" asks for a SHOW: the series spines are the only rows
    ' of that type, so they are admitted here and nowhere else.
    wantSeries = (want = "tv-series")
    for each r in m.items
        awSkip = false
        if not anyType
            t = LCase(fmt(r[3]))
            awSkip = (t <> want)
        end if
        ' Professional artwork only: a random pick is a RECOMMENDATION, and
        ' Decision 097 keeps frame grabs off surfaces that recommend.
        if not awSkip then awSkip = (r[5] <> 1) or noRec(r)
        if not awSkip then awSkip = (Left(fmt(r[0]), 7) = "series:" and not wantSeries)
        if not awSkip
            seen = seen + 1
            if Rnd(seen) = 1 then keep = r
        end if
    end for
    root = CreateObject("roSGNode", "ContentNode")
    if keep <> invalid then appendRow(root, keep)
    print "AWSVC random type='"; want; "' pool="; seen; " picked="; root.GetChildCount()
    publish(root, seen)
end sub

' One pass, results returned in the ORDER ASKED — a Continue Watching row is
' newest-first and must not be re-sorted into catalog order on the way back.
sub moreLike(spec as Object)
    want = LCase(fmt(spec.contentType))
    year = 0
    if spec.year <> invalid then year = Int(spec.year)
    hits = []
    for each r in m.items
        awSkip = (fmt(r[0]) = spec.id) or noRec(r)
        if not awSkip then awSkip = (r[5] <> 1)
        if not awSkip then awSkip = (Left(fmt(r[0]), 7) = "series:")
        if not awSkip then awSkip = (want <> "" and LCase(fmt(r[3])) <> want)
        if not awSkip and year > 0
            y = r[2]
            if y = invalid then awSkip = true
            if not awSkip
                d = y - year
                if d < 0 then d = -d
                awSkip = (d > 15)
            end if
        end if
        if not awSkip then hits.Push(r)
    end for
    root = CreateObject("roSGNode", "ContentNode")
    ' Decision 139: the pipeline's ranking (shared series, director, cast,
    ' writer, keywords) leads, in order; the sample below fills the rest.
    ' Only rows this index carries with designed art, like the sample.
    ranked = {}
    if spec.related <> invalid and GetInterface(spec.related, "ifArray") <> invalid
        if m.rowByID = invalid
            m.rowByID = {}
            for each r in m.items
                m.rowByID[fmt(r[0])] = r
            end for
        end if
        for each rid in spec.related
            r = m.rowByID[fmt(rid)]
            if r <> invalid and r[5] = 1 and not noRec(r) and root.GetChildCount() < 12
                appendRow(root, r)
                ranked[fmt(rid)] = true
            end if
        end for
    end if
    ' Sampled, not sliced: taking the first 12 of a type would show the same
    ' twelve films on every 1950s drama in the catalog.
    n = hits.Count()
    take = 12 - root.GetChildCount()
    if n < take then take = n
    used = {}
    got = 0
    guard = 0
    while got < take and guard < 400
        guard = guard + 1
        i = Rnd(n) - 1
        if used[fmt(i)] = invalid
            used[fmt(i)] = true
            if ranked[fmt(hits[i][0])] = invalid
                appendRow(root, hits[i])
                got = got + 1
            end if
        end if
    end while
    print "AWSVC moreLike type='"; want; "' ranked="; ranked.Count(); " pool="; n; " shown="; root.GetChildCount()
    publish(root, n)
end sub

' Normalised for matching: letters and digits only, lower case. "Adam 12
' Season 1" -> "adam12season1"; the series "Adam-12" -> "adam12".
' Decision 149: index column 18 marks a film no surface may CHOOSE for the
' viewer (propaganda). Search and Browse still reach it. Older rows lack it.
function noRec(r as Object) as Boolean
    return r.Count() > 18 and r[18] = 1
end function

function normKey(t as String) as String
    out = ""
    low = LCase(t)
    for i = 1 to Len(low)
        c = Mid(low, i, 1)
        if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") then out = out + c
    end for
    return out
end function

' A deep link asks for ONE id and must not pay for a full scan-and-sort.
' The answer names the id it is for (root.id), so the Scene can match it to
' the request it still holds and ignore one it has moved on from.
sub lookupOne(wantId as String)
    if wantId = invalid or wantId = "" then return
    root = CreateObject("roSGNode", "ContentNode")
    root.id = wantId
    for each r in m.items
        if fmt(r[0]) = wantId
            appendRow(root, r)
            exit for
        end if
    end for
    print "AWSVC lookup "; wantId; " found="; root.GetChildCount()
    m.top.lookupResult = root
end sub

sub resolveIds(ids as Object)
    want = {}
    for each i in ids
        want[fmt(i)] = true
    end for
    found = {}
    ' Series rows, indexed by normalised title, so a poster-less TV item can
    ' borrow its spine's artwork. An EPISODE carries no art of its own in this
    ' index — measured: adam-12.-s-01 and 26Men-TheRecruit both have an empty
    ' poster field AND no backdrop in their detail shard, so the series is the
    ' only source there is. Continue Watching drew blank cards without this.
    seriesByKey = {}
    for each r in m.items
        aid = fmt(r[0])
        if want[aid] <> invalid then found[aid] = r
        if fmt(r[3]) = "tv-series" and r[4] <> invalid and fmt(r[4]) <> ""
            k = normKey(fmt(r[1]))
            ' Short keys match too loosely — "tv", "men" would sweep up
            ' unrelated titles.
            ' Five, not six: "26 Men" normalises to "26men" and was excluded,
            ' so its episode drew a placeholder in Library while Home (which
            ' borrows by the recorded owner) showed the poster. The prefix
            ' rule already requires the EPISODE title to start with it.
            if Len(k) >= 5 and seriesByKey[k] = invalid then seriesByKey[k] = r
        end if
    end for
    root = CreateObject("roSGNode", "ContentNode")
    for each i in ids
        r = found[fmt(i)]
        if r <> invalid
            if (r[4] = invalid or fmt(r[4]) = "") and Left(fmt(r[3]), 2) = "tv"
                r = withSeriesArt(r, seriesByKey)
            end if
            appendRow(root, r)
        end if
    end for
    print "AWSVC resolveIds asked="; ids.Count(); " found="; root.GetChildCount()
    m.top.resolvedResult = root
end sub

' A copy of the row with the spine's poster attached. The ITEM stays the
' episode — only the picture comes from its series, matched on the episode
' title STARTING WITH the series title once both are normalised.
function withSeriesArt(r as Object, seriesByKey as Object) as Object
    k = normKey(fmt(r[1]))
    if k = "" then return r
    for each sk in seriesByKey
        if Len(sk) <= Len(k)
            if Left(k, Len(sk)) = sk
                out = []
                for each v in r
                    out.Push(v)
                end for
                out[4] = seriesByKey[sk][4]
                print "AWSVC borrowed series art for "; r[0]; " from "; seriesByKey[sk][0]
                return out
            end if
        end if
    end for
    return r
end function

sub appendRow(root as Object, r as Object)
    ' Three calls, not twelve: a node call costs more here than anything else in
    ' this sub. `id` is its own write: setFields does not reach it on OS 9.1, and a
    ' row with no id opens nothing and resolves no Library item.
    it = root.CreateChild("ContentNode")
    it.id = r[0]
    it.setFields({ title: StripHTML(fmt(r[1])), HDPOSTERURL: r[4], SHORTDESCRIPTIONLINE1: metaFor(r) })
    extra = { awBif: false, awBackdrop: "", awType: "", awRating: 0 }
    if r.Count() > 15 then extra.awBif = (r[15] = 1)
    if r[7] <> invalid then extra.awBackdrop = r[7]
    if r[3] <> invalid then extra.awType = r[3]
    if r.Count() > 11 and r[10] <> invalid and r[11] <> invalid
        if r[11] >= 100 then extra.awRating = r[10]
    end if
    it.AddFields(extra)
end sub

sub runQuery()
    ' ONE read of the whole record. Field by field, a request the Scene made
    ' between two reads was half-served: the flags of one query and the text
    ' of the next. Every requester writes every field (AWQuerySpec), so
    ' nothing a previous query set can leak into this one — which is also why
    ' nothing here clears a field after reading it: a clear from this thread
    ' could land after the NEXT request's write and erase it.
    q = m.top.getFields()
    m.served = q.queryId
    span = CreateObject("roTimespan")
    span.Mark()
    print "AWSVC query #"; m.served; " party="; q.qParty; " wall="; q.qWall; " cartoons="; q.qCartoons; " random="; q.qRandomType; " cards="; q.qCollectionCards

    if q.qParty = true
        buildParty()
        return
    end if

    if q.qWall = true
        buildWall()
        return
    end if

    if q.qCartoons = true
        if fmt(q.qRandomType) <> "" then buildCartoonLineup() else buildCartoons()
        return
    end if

    rt = fmt(q.qRandomType)
    if rt <> ""
        pickRandom(rt)
        return
    end if

    lk = q.qLike
    if lk <> invalid
        if lk.id <> invalid
            if fmt(lk.id) <> ""
                moreLike(lk)
                return
            end if
        end if
    end if

    if q.qCollectionCards = true
        buildCollectionCards()
        return
    end if

    wantType = LCase(fmt(q.qType))
    ' This one function serves Browse, Search, Collections and the Surprise
    ' doors; the scope is the TAB the grid belongs to, written by every
    ' request ("" when it has none).
    wantScope = LCase(fmt(q.qScope))
    decade = 0
    if q.qDecade <> invalid then decade = q.qDecade
    text = AWFold(LCase(fmt(q.qText)))
    wantGenre = fmt(q.qGenre)
    sort = fmt(q.qSort)
    wantLength = fmt(q.qLength)

    terms = []
    ads = false
    if text <> ""
        terms = sxTerms(text)
        text = sxJoin(terms)
        for each t in terms
            if Left(t, 10) = "commercial" then ads = true
        end for
        ' Search asks for exactly this. The filtered and commercial cases are rare
        ' and take the row-by-row rule below, which is the same rule, slowly.
        if not ads and wantScope = "" and (wantType = "" or wantType = "all") and decade = 0 and wantGenre = "" and wantLength = "" and fmt(q.qTheme) = "" and fmt(q.qStudio) = "" and sort = "popular"
            found = sxSearch(terms, text, AWSearchLimit())
            ' The viewer has typed on: drawing this one only delays that one.
            if m.top.queryId > m.served then return
            root = CreateObject("roSGNode", "ContentNode")
            for each i in found.rows
                appendRow(root, m.items[i])
            end for
            print "AWSVC query text='"; text; "' hits="; found.total; " scan "; found.ms; "ms, all "; span.TotalMilliseconds(); "ms"
            publish(root, found.total)
            return
        end if
    end if

    hits = matching({ scope: wantScope, type: wantType, genre: wantGenre, length: wantLength, decade: fmt(decade),
                      theme: fmt(q.qTheme), studio: fmt(q.qStudio), year: q.qYear, collection: fmt(q.qCollection), text: iif(ads, "", text) })
    if text <> "" and not ads
        ' Already in the search's own order.
        m.shown = { qid: m.served, rows: hits }
        print "AWSVC query text='"; text; "' filtered hits="; hits.Count(); " in "; span.TotalMilliseconds(); "ms"
        publish(rowsFrom(hits, 0), hits.Count())
        return
    end if
    if text <> ""
        ' Title, the search text and the director, folded: the web's rule.
        found = []
        for each r in hits
            awSkip = (r[3] = "commercial" and not ads)
            if not awSkip
                hay = AWFold(LCase(fmt(r[1]))) + " " + AWFold(LCase(fmt(r[6]))) + " " + AWFold(LCase(fmt(r[12])))
                for each t in terms
                    if Instr(1, hay, t) = 0 then awSkip = true
                end for
            end if
            if not awSkip then found.Push(r)
        end for
        hits = found
    end if

    ' Whether this index carries the rank (schema 16). Decided before the
    ' chain: an empty result has no first row to ask.
    hasRank = false
    if hits.Count() > 0
        if hits[0].Count() > 19 then hasRank = true
    end if
    ' §6.2 — professional posters lead. This is the Home gate (Decision 097)
    ' relaxed into an ORDERING for Browse, where hiding a film the viewer
    ' explicitly filtered for would be worse than showing a plain card.
    if sort = "popular"
        sorted = []
        for each r in hits
            if r[5] = 1 then sorted.Push(r)
        end for
        for each r in hits
            if r[5] <> 1 then sorted.Push(r)
        end for
        hits = sorted
    else if sort = "newest" or sort = "oldest"
        hits = sortByYear(hits, sort = "oldest")
    else if sort = "rating" and hasRank
        ' Top Rated by the pipeline's rank, index column 19 (Decision 171): the
        ' largest crowd's rating against that crowd's own average, discounted
        ' for a small crowd, so a single 10/10 cannot outrank Citizen Kane and
        ' no vote floor is needed. Unrated titles stay at the tail, as in the
        ' apps, in the order they arrived.
        rated = []
        rest = []
        for each r in hits
            if r[19] <> invalid
                rated.Push({ s: Int(r[19]), r: r })
            else
                rest.Push(r)
            end if
        end for
        rated.SortBy("s", "r")
        hits = []
        for each w in rated
            hits.Push(w.r)
        end for
        for each r in rest
            hits.Push(r)
        end for
    else if sort = "rating"
        ' Top Rated on an index from before the rank. A vote floor is not
        ' optional: without it a single 10/10 rating outranks Citizen Kane,
        ' which is the exact bug Decision 050 records on the apps.
        ' A series has no IMDb votes; its rating is TVmaze's (2026-10-27), a
        ' different scale's average, so the floor that keeps a dozen-vote film
        ' below Citizen Kane does not apply to it.
        rated = []
        for each r in hits
            if r.Count() > 11 and r[10] <> invalid
                isSeries = (r[3] = "tv-series")
                floorOK = isSeries
                if not floorOK and r[11] <> invalid then floorOK = (Int(r[11]) >= 1000)
                if floorOK then rated.Push({ s: Int(r[10]), r: r })
            end if
        end for
        rated.SortBy("s", "r")
        hits = []
        for each w in rated
            hits.Push(w.r)
        end for
    else if sort = "alpha"
        ' A-Z was in the chip list and in NO branch of this chain, so it fell
        ' through and returned popularity order under an alphabetical label.
        hits = sortByTitle(hits, false)
    else if sort = "alpha_desc"
        hits = sortByTitle(hits, true)
    else if sort = "shuffle"
        ' Fisher-Yates over the HITS, not the catalog: shuffling 26,965 rows to
        ' show 300 of them would be most of a second on the wrong thread.
        ' On a copy: `matching` keeps these rows.
        mixed = []
        mixed.Append(hits)
        hits = mixed
        for i = hits.Count() - 1 to 1 step -1
            j = Rnd(i + 1) - 1
            tmp = hits[i] : hits[i] = hits[j] : hits[j] = tmp
        end for
    end if

    ' A TEXT search ranks the title and director above the rest of the blob
    ' (keywords, cast), which still appears, after them.
    '
    ' The order is every platform's (watch.js searchRank, CatalogDB.search), in
    ' buckets so popularity keeps breaking ties: BrightScript has no stable sort
    ' for arrays of arrays.
    if text <> ""
        buckets = [[], [], [], [], [], [], [], []]
        for each r in hits
            buckets[AWSearchRank(fmt(r[1]), fmt(r[12]), r[5] = 1, text)].Push(r)
        end for
        hits = []
        for each b in buckets
            hits.Append(b)
        end for
    end if

    total = hits.Count()
    ' The first films now, the rest as the viewer nears them.
    m.shown = { qid: m.served, rows: hits }
    root = rowsFrom(hits, 0)
    print "AWSVC query type="; wantType; " decade="; decade; " genre='"; wantGenre; "' sort="; sort; " text='"; text; "' hits="; total; " in "; span.TotalMilliseconds(); "ms"
    publish(root, total)
end sub

' A grid's films come 280 at a time (forty rows of seven): a node per title for
' 39,716 of them is more than any Roku holds.
function rowsFrom(rows as Object, start as Integer) as Object
    root = CreateObject("roSGNode", "ContentNode")
    last = start + 279
    if last > rows.Count() - 1 then last = rows.Count() - 1
    for i = start to last
        appendRow(root, rows[i])
    end for
    return root
end function

sub moreRows(ask as Object)
    if ask = invalid or m.shown = invalid then return
    if ask.qid <> m.shown.qid then return
    root = rowsFrom(m.shown.rows, ask.start)
    root.AddField("awQid", "integer", false)
    root.AddField("awStart", "integer", false)
    root.awQid = ask.qid
    root.awStart = ask.start
    print "AWSVC more from "; ask.start; " n="; root.GetChildCount()
    m.top.moreResult = root
end sub

' The rows a set of filters leaves: the one rule for a grid and for every count in
' a filter's list, so a count is always what choosing it shows (CatalogFacets.where).
' The last answer is kept: a list asks about the films already on screen.
function matching(f as Object) as Object
    key = FormatJson([f.scope, f.type, f.genre, f.length, f.decade, f.theme, f.studio, f.year, f.collection, f.text])
    if m.keptKey = key then return m.kept
    scope = f.scope
    wantType = f.type
    if wantType = "all" then wantType = ""
    decade = Int(Val(f.decade))
    genre = ""
    if f.genre <> "" then genre = "|" + f.genre + "|"
    theme = facetMark("keywords", f.theme)
    studio = facetMark("studios", f.studio)
    collection = ""
    if f.collection <> invalid then collection = facetMark("collections", f.collection)
    length = f.length
    docs = (wantType = "documentary")
    year = 0
    if f.year <> invalid then year = f.year
    rows = m.items
    if f.text <> invalid and f.text <> "" then rows = textRows(f.text)
    hits = []
    for each r in rows
        t = r[3]
        ' Every test is written out, cheapest first: 43,000 rows, and a call to a
        ' function costs more than most of them. (`continue for` does not
        ' compile under Roku OS 11, hence the flag.)
        keep = true
        if scope <> ""
            isTV = (t = "tv-series" or t = "tv-special" or t = "tv-episode")
            ' F25 — a type narrows within its tab and never crosses out of it.
            if scope = "tv"
                ' Shows, unless something else was asked for (Decision 036).
                keep = (isTV and (wantType <> "" or t = "tv-series"))
            else
                ' A commercial is a film only to someone who asked for commercials.
                keep = not isTV and (t <> "commercial" or wantType = "commercial")
            end if
        end if
        if scope = "" and wantType = "tv-series"
            ' Outside the TV tab (Search, a collection) television is all of it.
            keep = (t = "tv-series" or t = "tv-special" or t = "tv-episode")
        else if keep and wantType <> ""
            if docs
                ' Documentary is a subject, so it is the index's flag (column 9): a
                ' dozen titles are typed as one and over a thousand are. A cartoon
                ' is never one.
                keep = (t = "documentary" or (r[9] = 1 and t <> "animation"))
            else
                keep = (t = wantType)
            end if
        end if
        ' A class of Public Domain Day recommends, so never a film marked not to be.
        ' -1 is every class, for the count beside each.
        if keep and year <> 0
            if r[2] = invalid or r[18] = 1
                keep = false
            else if year > 0
                keep = (r[2] = year)
            end if
        end if
        if keep and decade > 0
            y = r[2]
            if y = invalid then keep = false else keep = (y >= decade and y <= decade + 9)
        end if
        if keep and genre <> ""
            g = r[13]
            if g = invalid then keep = false else keep = (Instr(1, "|" + g + "|", genre) > 0)
        end if
        if keep and length <> ""
            ' RuntimeBand: an unknown running time matches no length.
            mins = r[17]
            if mins = invalid then mins = 0
            if length = "under"
                keep = (mins > 0 and mins < 60)
            else if length = "hour"
                keep = (mins >= 60 and mins <= 90)
            else
                keep = (mins > 90)
            end if
        end if
        if keep and collection <> ""
            g = r[20]
            if g = invalid then keep = false else keep = (Instr(1, g, collection) > 0)
        end if
        if keep and theme <> ""
            g = r[21]
            if g = invalid then keep = false else keep = (Instr(1, g, theme) > 0)
        end if
        if keep and studio <> ""
            g = r[22]
            if g = invalid then keep = false else keep = (Instr(1, g, studio) > 0)
        end if
        if keep then hits.Push(r)
    end for
    m.keptKey = key
    m.kept = hits
    return hits
end function

' Every title a search finds, best first, kept for the lists that count them.
function textRows(text as String) as Object
    terms = sxTerms(AWFold(LCase(text)))
    fq = sxJoin(terms)
    if m.textKey = fq and m.textKept <> invalid then return m.textKept
    out = []
    for each i in sxSearch(terms, fq, 1000000).rows
        out.Push(m.items[i])
    end for
    m.textKey = fq
    m.textKept = out
    return out
end function

' A theme or a studio as its rows carry it: its place in the published list.
function facetMark(list as String, name as String) as String
    if name = "" then return ""
    names = m.facets[list]
    if names <> invalid
        for i = 0 to names.Count() - 1
            if names[i] = name then return "|" + fmt(i) + "|"
        end for
    end if
    return "|none|"
end function

' What one filter could be, under all the others, with how many titles each gives.
sub countFacet(ask as Object)
    if ask = invalid or ask.given = invalid then return
    span = CreateObject("roTimespan")
    f = ask.facet
    given = ask.given
    kept = m.kept
    keptKey = m.keptKey
    rows = matching(given)
    ' The grid's own rows stay the kept ones.
    if kept <> invalid
        m.kept = kept
        m.keptKey = keptKey
    end if
    n = {}
    n.SetModeCaseSensitive()
    ids = []
    if f = "type"
        if given.scope = "tv"
            given.type = "tv-special"
            rows = matching(given)
            if kept <> invalid
                m.kept = kept
                m.keptKey = keptKey
            end if
        end if
        docs = 0
        for each r in rows
            t = r[3]
            if n[t] = invalid then n[t] = 1 else n[t] = n[t] + 1
            if t = "documentary" or (r[9] = 1 and t <> "animation") then docs = docs + 1
        end for
        n["documentary"] = docs
        if given.scope = ""
            tv = 0
            for each k in ["tv-series", "tv-special", "tv-episode"]
                if n[k] <> invalid then tv = tv + n[k]
            end for
            n["tv-series"] = tv
            n["tv-special"] = invalid
        end if
        ' "Any" on TV is its shows, so the list adds only what is not one.
        ids = ["feature-film", "tv-series", "tv-special", "silent-film", "short-film", "animation", "documentary", "newsreel", "ephemeral"]
        if given.scope = "tv" then ids = ["tv-special"]
    else if f = "year"
        for each r in rows
            y = r[2].ToStr()
            if n[y] = invalid then n[y] = 1 else n[y] = n[y] + 1
        end for
        for y = ask.last to 1923 step -1
            ids.Push(y.ToStr())
        end for
    else if f = "length"
        n = { under: 0, hour: 0, over: 0 }
        for each r in rows
            mins = r[17]
            if mins <> invalid
                if mins > 90
                    n.over = n.over + 1
                else if mins >= 60
                    n.hour = n.hour + 1
                else if mins > 0
                    n.under = n.under + 1
                end if
            end if
        end for
        ids = ["under", "hour", "over"]
    else if f = "decade"
        for each r in rows
            y = r[2]
            if y <> invalid
                if y >= 1890 and y <= 2029
                    d = (Int(y / 10) * 10).ToStr()
                    if n[d] = invalid then n[d] = 1 else n[d] = n[d] + 1
                end if
            end if
        end for
        for d = 1890 to 2020 step 10
            ids.Push(d.ToStr())
        end for
    else
        col = 13
        names = invalid
        if f = "theme"
            col = 21 : names = m.facets.keywords
        else if f = "studio"
            col = 22 : names = m.facets.studios
        end if
        ' Titles repeat a few thousand combinations, so those are counted first and
        ' taken apart once each.
        sets = {}
        sets.SetModeCaseSensitive()
        for each r in rows
            g = r[col]
            if g <> invalid
                if sets[g] = invalid then sets[g] = 1 else sets[g] = sets[g] + 1
            end if
        end for
        for each g in sets
            for each part in g.Split("|")
                if part <> ""
                    if names <> invalid then part = names[Int(Val(part))]
                    if n[part] = invalid then n[part] = sets[g] else n[part] = n[part] + sets[g]
                end if
            end for
        end for
        most = []
        for each g in n
            most.Push({ c: n[g], g: g })
        end for
        most.SortBy("c", "r")
        for each w in most
            if ids.Count() < 40 then ids.Push(w.g)
        end for
    end if
    out = []
    for each id in ids
        if n[id] <> invalid
            if n[id] > 0 then out.Push({ id: id, count: n[id] })
        end if
    end for
    print "AWSVC facet "; f; " of "; rows.Count(); " titles, "; out.Count(); " choices in "; span.TotalMilliseconds(); "ms"
    m.top.facetAnswer = { token: ask.token, facet: f, options: out }
end sub

' A to Z files a title at its first word: past quotation marks and past The, A or
' An, with numbers and other alphabets after Z both ways (iOS-DESIGN §4.2d, the
' rule of CatalogDB.titleOrder). Written out in the loop: a call per row costs
' more than the test, and nearly every title takes the first branch.
function sortByTitle(rows as Object, descending as Boolean) as Object
    letters = []
    tail = []
    for each r in rows
        k = r[1]
        if k = invalid then k = ""
        k = LCase(k)
        c = Asc(k)
        if c < 97 or c > 122
            k = pastMarks(k)
            c = Asc(k)
        end if
        if c = 116 or c = 97
            rest = ""
            if Left(k, 4) = "the "
                rest = pastMarks(Mid(k, 5))
            else if Left(k, 3) = "an "
                rest = pastMarks(Mid(k, 4))
            else if Left(k, 2) = "a "
                rest = pastMarks(Mid(k, 3))
            end if
            if rest <> ""
                k = rest
                c = Asc(k)
            end if
        end if
        if c >= 97 and c <= 122
            letters.Push({ t: k, r: r })
        else
            tail.Push({ t: k, r: r })
        end if
    end for
    flags = ""
    if descending then flags = "r"
    letters.SortBy("t", flags)
    tail.SortBy("t", flags)
    out = []
    for each w in letters
        out.Push(w.r)
    end for
    for each w in tail
        out.Push(w.r)
    end for
    return out
end function

function pastMarks(k as String) as String
    marks = " '" + Chr(34) + Chr(8220) + Chr(8221) + Chr(8216) + Chr(8217) + Chr(171) + Chr(187) + "([" + Chr(161) + Chr(191) + "." + Chr(8230) + ",#!*-"
    i = 1
    while i <= Len(k)
        if Instr(1, marks, Mid(k, i, 1)) = 0 then exit while
        i = i + 1
    end while
    return Mid(k, i)
end function

' ---- Search text (ROKU-DESIGN §6.4a). Measured on the Roku 2 XD: a call into
' the firmware costs ~30 us whatever it does, so LCase and Instr on each of 41,795
' rows took 10-14 s, while one Instr runs through a string at 130 MB/s. So the text
' is built once, folded and lower-cased, into strings of 64 records, and a query
' is a few native calls per string.
'
'   C  ^A title ^B director ^C search blob ^D nnnn    the web's haystack
'   T  ^A title ^B director ^D nnnn                   what the rank looks at
'
' nnnn is the row, in control characters like the separators: a query cannot
' contain them, where digits would match "19" in every record. So
' ^A + query finds a title's start and query + ^B its end. Professional art and
' the rest are kept apart, which makes AWSearchRank's eight buckets eight passes
' in order, stopping once the rows to draw are in hand. Position is not free (Mid and Instr
' walk from the start of the string at ~30 ns a character), which is why the
' strings are short. Commercials are left out: search skips them unless asked.
sub sxStart()
    if m.sx <> invalid then return
    m.sx = { next: 0, cp: [], cn: [], tp: [], tn: [], acp: "", acn: "", atp: "", atn: "", np: 0, nn: 0, ms: 0, shows: [],
             c1: Chr(1), c2: Chr(2), c3: Chr(3), c4: Chr(4), enc: [], dec: {} }
    for a = 0 to 17
        for b = 0 to 17
            pair = Chr(14 + a) + Chr(14 + b)
            m.sx.dec[pair] = m.sx.enc.Count()
            m.sx.enc.Push(pair)
        end for
    end for
end sub

sub sxBuild(rows as Integer)
    span = CreateObject("roTimespan")
    s = m.sx
    last = s.next + rows - 1
    if last > m.items.Count() - 1 then last = m.items.Count() - 1
    c1 = s.c1 : c2 = s.c2 : c3 = s.c3 : c4 = s.c4
    enc = s.enc
    for i = s.next to last
        r = m.items[i]
        if r[3] <> "commercial"
            ' Each string is written out: a call to fmt costs more than the test.
            head = r[1]
            if head = invalid then head = ""
            d = r[12]
            if d = invalid then d = ""
            head = c1 + head + c2 + d
            blob = r[6]
            if blob = invalid then blob = ""
            tail = c4 + enc[Int(i / 324)] + enc[i mod 324]
            if r[3] = "tv-series" and r[2] <> invalid
                if r[2] >= 1946 then s.shows.Push(i)
            end if
            if r[5] = 1
                ' Short strings first: every + copies all that is to its left.
                rec = head + c3 + blob + tail
                t = head + tail
                s.acp = s.acp + rec
                s.atp = s.atp + t
                s.np = s.np + 1
                if s.np >= 64 then sxFlush(true)
            else
                rec = head + c3 + blob + tail
                t = head + tail
                s.acn = s.acn + rec
                s.atn = s.atn + t
                s.nn = s.nn + 1
                if s.nn >= 64 then sxFlush(false)
            end if
        end if
    end for
    s.next = last + 1
    s.ms = s.ms + span.TotalMilliseconds()
    if s.next >= m.items.Count()
        sxFlush(true)
        sxFlush(false)
        print "AWSVC search text ready strings="; s.cp.Count() + s.cn.Count(); " work "; s.ms; "ms"
    end if
end sub

sub sxFlush(pro as Boolean)
    s = m.sx
    if pro
        if s.np = 0 then return
        s.cp.Push(AWFoldLong(LCase(s.acp)))
        s.tp.Push(AWFoldLong(LCase(s.atp)))
        s.acp = "" : s.atp = "" : s.np = 0
    else
        if s.nn = 0 then return
        s.cn.Push(AWFoldLong(LCase(s.acn)))
        s.tn.Push(AWFoldLong(LCase(s.atn)))
        s.acn = "" : s.atn = "" : s.nn = 0
    end if
end sub

function sxTerms(text as String) as Object
    out = []
    str = text
    for each t in str.Split(" ")
        if t <> "" then out.Push(t)
    end for
    return out
end function

function sxJoin(terms as Object) as String
    out = ""
    for each t in terms
        if out <> "" then out = out + " "
        out = out + t
    end for
    return out
end function

' Every term must be in the record, as on the web; the rank judges the whole
' query, `fq`, and a title holding the phrase holds each term.
function sxSearch(terms as Object, fq as String, limit as Integer) as Object
    span = CreateObject("roTimespan")
    while m.sx.next < m.items.Count()
        sxBuild(1024)
    end while
    s = m.sx
    out = { rows: [], seen: {}, total: 0, ms: 0, limit: limit }
    if terms.Count() = 0 then return out
    ' Exact and prefix hits are title hits: only strings holding the query count.
    tp = sxHolding(s.tp, fq)
    tn = sxHolding(s.tn, fq)
    ' A show stands before the loose clips named after it (CatalogDB.search): a word of
    ' its title starts with the query, and it is television, not a serial.
    if Len(fq) >= 4
        for each i in s.shows
            r = m.items[i]
            if Instr(1, " " + AWFold(LCase(r[1])), " " + fq) > 0 then sxAdd(i, out)
        end for
    end if
    exact = s.c1 + fq + s.c2
    sxWalk(tp, exact, "", out)
    sxWalk(tn, exact, "", out)
    sxWalk(tp, s.c1 + fq, s.c1 + "the " + fq, out)
    sxWalk(tn, s.c1 + fq, s.c1 + "the " + fq, out)
    sxWalk(tp, fq, "", out)
    sxWalk(tn, fq, "", out)
    if terms.Count() = 1
        sxWalk(s.cp, fq, "", out)
        sxWalk(s.cn, fq, "", out)
    else
        sxEvery(s.cp, terms, out)
        sxEvery(s.cn, terms, out)
    end if
    ' One past the rows drawn says "more than". An exact count cost 2-3 s on the
    ' Roku 2 XD to print a number nobody acts on.
    out.total = out.rows.Count()
    if out.total > out.limit then out.rows.Pop()
    out.ms = span.TotalMilliseconds()
    return out
end function

function sxHolding(chunks as Object, term as String) as Object
    out = []
    for each c in chunks
        if Instr(1, c, term) > 0 then out.Push(c)
    end for
    return out
end function

' Adds the rows holding `a` or `b` in index order, until one past the limit.
sub sxWalk(chunks as Object, a as String, b as String, out as Object)
    c4 = m.sx.c4
    dec = m.sx.dec
    for each c in chunks
        p = Instr(1, c, a)
        q = 0
        if b <> "" then q = Instr(1, c, b)
        if p > 0 or q > 0
            got = []
            while p > 0
                e = Instr(p, c, c4)
                got.Push(dec[Mid(c, e + 1, 2)] * 324 + dec[Mid(c, e + 3, 2)])
                p = Instr(e + 5, c, a)
            end while
            if b <> ""
                while q > 0
                    e = Instr(q, c, c4)
                    got.Push(dec[Mid(c, e + 1, 2)] * 324 + dec[Mid(c, e + 3, 2)])
                    q = Instr(e + 5, c, b)
                end while
                got.Sort()
            end if
            for each i in got
                sxAdd(i, out)
            end for
            if out.rows.Count() > out.limit then return
        end if
    end for
end sub

' Several terms can sit anywhere in a record, so a string that holds them all is
' cut into its records. A piece starts with the row of the record BEFORE it.
sub sxEvery(chunks as Object, terms as Object, out as Object)
    c4 = m.sx.c4
    dec = m.sx.dec
    for each c in chunks
        if out.rows.Count() > out.limit then return
        held = true
        for each t in terms
            if held and Instr(1, c, t) = 0 then held = false
        end for
        if held
            str = c
            parts = str.Split(c4)
            for j = 0 to parts.Count() - 2
                rec = parts[j]
                if Instr(1, rec, terms[0]) > 0
                    if j > 0 then rec = Mid(rec, 5)
                    every = true
                    for each t in terms
                        if every and Instr(1, rec, t) = 0 then every = false
                    end for
                    if every
                        n = parts[j + 1]
                        sxAdd(dec[Left(n, 2)] * 324 + dec[Mid(n, 3, 2)], out)
                    end if
                end if
            end for
        end if
    end for
end sub

sub sxAdd(i as Integer, out as Object)
    if out.rows.Count() > out.limit then return
    k = fmt(i)
    if out.seen.DoesExist(k) then return
    out.seen[k] = true
    out.rows.Push(i)
end sub

' Insertion sort is fine here: the filtered set is what gets sorted, not the
' whole catalog, and BrightScript has no stable sort for arrays of arrays.
function sortByYear(rows as Object, ascending as Boolean) as Object
    ' A year-less row sorts LAST either way. SQLite's NULL-first default is
    ' exactly the bug the Android TV audit found in Browse's "Oldest", where
    ' page one was year-less modern uploads instead of the oldest films.
    '
    ' This WAS an insertion sort. On a 9,035-hit result that is ~40 million
    ' comparisons on the Task thread — it never crashed and it never finished
    ' either, so "Newest" and "Oldest" simply stopped responding and every
    ' later query queued behind them. A sort that is quietly O(n^2) looks
    ' exactly like a dead thread from the outside.
    '
    ' roArray.SortBy sorts an array of ASSOCIATIVE ARRAYS by a field, natively,
    ' so the rows are wrapped, sorted and unwrapped.
    withYear = []
    without = []
    for each r in rows
        if r[2] = invalid
            without.Push(r)
        else
            withYear.Push({ y: r[2], r: r })
        end if
    end for
    if ascending
        withYear.SortBy("y")
    else
        withYear.SortBy("y", "r")
    end if
    out = []
    for each w in withYear
        out.Push(w.r)
    end for
    for each r in without
        out.Push(r)
    end for
    return out
end function

function metaFor(r as Object) as String
    ' Year, then up to two genres. The content KIND is the eyebrow above the
    ' title on every hero and Detail (§13.7), so repeating it here put the
    ' same word twice within sixty pixels; genres are what the eyebrow does
    ' not say. The year stays FIRST — Detail parses it from this string.
    out = ""
    if r[2] <> invalid then out = fmt(r[2])
    g = ""
    if r.Count() > 13 and r[13] <> invalid then g = fmt(r[13])
    added = 0
    if g <> ""
        for each part in g.Split("|")
            ' The index mixes CANONICAL genres (Drama, Comedy, Film Noir —
            ' Title-Case) with lowercase TMDb descriptor tags ("comedy drama",
            ' "romantic comedy", "comedy of remarriage"). The descriptors read
            ' as clutter beside the real genre and duplicate it; keep only the
            ' Title-Case canon, at most two.
            if part <> "" and added < 2
                c0 = Left(part, 1)
                if c0 = UCase(c0) and c0 <> LCase(c0)
                    if out <> "" then out = out + "  ·  "
                    out = out + part
                    added = added + 1
                end if
            end if
        end for
    end if
    if added = 0 and r[3] <> invalid and r[3] <> "" and r[2] = invalid
        out = prettyType(fmt(r[3]))
    end if
    return out
end function

function prettyType(t as String) as String
    if t = "feature-film" then return "Feature Film"
    if t = "silent-film" then return "Silent Era"
    if t = "short-film" then return "Short Film"
    if t = "tv-series" then return "Classic TV"
    if t = "tv-special" then return "Television"
    if t = "tv-episode" then return "Episode"
    if t = "animation" then return "Animation"
    if t = "newsreel" then return "Newsreel"
    if t = "documentary" then return "Documentary"
    if t = "ephemeral" then return "Ephemeral"
    if t = "commercial" then return "Commercial"
    if t = "home-movie" then return "Home Movie"
    return t
end function
