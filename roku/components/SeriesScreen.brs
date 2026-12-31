sub init()
    m.t = Theme()
    m.wash = m.top.FindNode("wash")
    m.field = m.top.FindNode("field")
    m.scrim = m.top.FindNode("scrim")
    m.title = m.top.FindNode("title")
    m.meta = m.top.FindNode("meta")
    m.overview = m.top.FindNode("overview")
    m.seasons = m.top.FindNode("seasons")
    m.episodes = m.top.FindNode("episodes")
    m.empty = m.top.FindNode("empty")

    ' §13.7 — the backdrop is the scene, at full brightness under the tvOS
    ' gradient. It was a 0.10 wash behind an opaque scrim: a ghost of the
    ' title card that read as a rendering fault.
    m.wash.translation = [-150, 0]
    m.wash.width = 2070 : m.wash.height = 648
    m.wash.loadDisplayMode = "scaleToZoom"
    m.wash.opacity = 1.0
    ' The field occupies the same band as the wash and carries the Classic TV
    ' accent (Decision 013) over black, so a spine with no backdrop still
    ' reads as television rather than as a blank rectangle.
    m.field.translation = [-150, 0]
    m.field.width = 2070 : m.field.height = 648
    m.field.color = Left(AccentFor("tv-series"), 8) + "3D"
    m.fade = m.top.FindNode("fade")
    m.fade.uri = "pkg:/images/hero_scrim_v.png"
    m.fade.translation = [-150, 0]
    m.fade.width = 2070 : m.fade.height = 648
    m.fade.loadDisplayMode = "scaleToFill"

    ' The copy stands at the top of the picture, so its side is darkened too.
    m.side = m.top.FindNode("side")
    m.side.uri = "pkg:/images/hero_scrim_h.png"
    m.side.translation = [-150, 0]
    m.side.width = 2070 : m.side.height = 648
    m.side.loadDisplayMode = "scaleToFill"
    m.scrim.translation = [-150, 0]
    m.scrim.width = 2070 : m.scrim.height = 648
    m.scrim.color = "0x0A0A0A66"

    ' Decision 097 — fitted at the art's OWN aspect, never cropped into a box.
    m.art = m.top.FindNode("art")
    m.art.translation = [42, 66]
    m.art.width = 288 : m.art.height = 432
    m.art.loadDisplayMode = "scaleToFit"
    m.art.visible = false
    m.artFrame = AWFrameBuild(m.top.FindNode("artFrame"))
    m.art.ObserveField("loadStatus", "onArtLoaded")

    m.title.font = m.t.uTitle : m.title.color = m.t.textPri
    m.title.translation = [378, 57] : m.title.width = 1362
    m.title.maxLines = 1 : m.title.ellipsizeOnBoundary = true

    m.meta.font = m.t.uMeta : m.meta.color = m.t.textSec
    m.meta.translation = [378, 141]

    m.overview.font = m.t.uBody : m.overview.color = m.t.textPri
    m.overview.translation = [378, 186] : m.overview.width = 1302
    m.overview.wrap = true : m.overview.maxLines = 3 : m.overview.lineSpacing = 6
    m.overview.ellipsizeOnBoundary = true

    ' Play leads (tvOS-DESIGN §3.4b): the episode left part way, the one after the
    ' last finished, or the first. One orange button, as on a film.
    m.btns = m.top.FindNode("btns")
    m.btns.translation = [378, 342]
    m.buttons = []
    for each b in [["play", "Play"], ["fav", "Favorite"], ["more", "More"]]
        g = m.btns.CreateChild("Group")
        pill = AWPillBuild(g)
        l = g.CreateChild("Label")
        l.font = m.t.uRow
        l.text = b[1]
        m.buttons.Push({ id: b[0], group: g, pill: pill, label: l })
    end for
    m.btn = 0

    m.seasons.translation = [378, 450]
    m.seasons.itemComponentName = "SeasonRow"
    m.seasons.itemSize = [282, 60]
    m.seasons.itemSpacing = [0, 12]
    ' Seven rows fit; an eighth, cut, says there are more.
    m.seasons.numRows = 8
    m.seasons.focusBitmapUri = "pkg:/images/focus_none.9.png"
    m.seasons.focusFootprintBitmapUri = "pkg:/images/focus_none.9.png"
    m.seasons.vertFocusAnimationStyle = "floatingFocus"
    m.seasons.ObserveField("itemFocused", "onSeasonFocused")

    m.episodes.translation = [708, 450]
    m.episodes.itemComponentName = "EpisodeRow"
    m.episodes.itemSize = [1020, 141]
    m.episodes.itemSpacing = [0, 12]
    m.episodes.numRows = 4
    m.episodes.focusBitmapUri = "pkg:/images/focus_none.9.png"
    m.episodes.focusFootprintBitmapUri = "pkg:/images/focus_none.9.png"
    m.episodes.vertFocusAnimationStyle = "floatingFocus"
    m.episodes.ObserveField("itemSelected", "onEpisodeSelected")

    m.empty.font = m.t.uBody : m.empty.color = m.t.textSec
    ' Between the buttons and the lists, so it never covers the rows.
    m.empty.translation = [378, 396] : m.empty.width = 1200 : m.empty.wrap = true
    m.empty.maxLines = 1

    ' Where focus is: 0 the buttons, 1 the seasons, 2 the episodes.
    m.zone = 0
    m.next = invalid
    m.series = invalid
end sub

' An episode that cannot be resolved must SAY so. Pressing Select and having
' nothing happen is the single most expensive failure on this platform, and it
' is what a missing detail shard produced: the task set status="error" and the
' scene observed only `detail`, so the error reached nobody.
sub showNotice(msg as String)
    ' Back to the inline position — showSeries moves it when the whole page
    ' is empty, and a notice must not inherit that.
    m.empty.translation = [378, 396]
    m.empty.visible = (msg <> "")
    m.empty.text = msg
end sub

sub onArtLoaded()
    if m.art.loadStatus = "ready" then AWFramePlace(m.artFrame, m.art, false)
end sub

' Nothing of the last show, while the next one is fetched or when it cannot be.
sub blank()
    m.series = invalid
    m.next = invalid
    m.top.seriesID = ""
    m.title.text = "" : m.meta.text = "" : m.overview.text = ""
    m.art.uri = "" : m.art.visible = false
    m.wash.uri = "" : m.field.visible = false
    m.scrim.visible = false : m.side.visible = false
    for each p in m.artFrame.corners
        p.visible = false
    end for
    m.seasons.content = CreateObject("roSGNode", "ContentNode")
    m.episodes.content = CreateObject("roSGNode", "ContentNode")
    m.btns.visible = false
    m.empty.visible = false
    m.zone = 0
end sub

sub showSeries(d as Object)
    if d = invalid or d.seasons = invalid or d.seasons.Count() = 0
        ' CLEAR before saying so. This returned with the PREVIOUS show still
        ' painted — its title, poster, seasons and episodes — so the error
        ' read as a warning about a series that was plainly right there. It
        ' matters more now that 203 spines were removed for rights: a stale
        ' index or a cached card can still ask for one, and what the viewer
        ' must see then is the message, not the last show they opened.
        blank()
        ' This label does double duty: an inline NOTICE under the episode list
        ' (showNotice) and this full-screen failure. Its resting place is the
        ' bottom of the page, which is right for a notice sitting under
        ' content and wrong for a screen with nothing else on it — the message
        ' read as an afterthought in the corner. Put it where the title goes.
        m.empty.translation = [378, 141]
        m.empty.visible = true
        m.empty.text = "This series' episode list could not be loaded. Check the network, then open it again."
        return
    end if
    m.empty.visible = false
    m.btns.visible = true
    m.series = d
    m.top.seriesID = "series:" + fmt(d.seriesID)
    m.title.text = fmt(d.title)
    if d.posterURL <> invalid and fmt(d.posterURL) <> ""
        m.art.uri = fmt(d.posterURL)
        m.art.visible = true
    else
        m.art.visible = false
    end if

    bits = []
    if d.yearStart <> invalid
        span = fmt(d.yearStart)
        if d.yearEnd <> invalid and d.yearEnd <> d.yearStart then span = span + "–" + fmt(d.yearEnd)
        bits.Push(span)
    end if
    if d.networks <> invalid and d.networks.Count() > 0 then bits.Push(fmt(d.networks[0]))
    ' A rating names its crowd (Decision 171); IMDb's is the star, as on Detail.
    if d.imdbRating <> invalid and d.imdbRating > 0
        bits.Push(AWStar() + " " + AWRating(d.imdbRating))
    else if d.tvmazeRating <> invalid and d.tvmazeRating > 0
        bits.Push("TVmaze " + AWRating(d.tvmazeRating))
    end if
    ' The HONEST episode count: how many we can actually play, against how many
    ' the show has. A series page that claims 39 and holds 18 is a promise the
    ' archive cannot keep.
    have = 0
    for each s in d.seasons
        if s.episodes <> invalid then have = have + s.episodes.Count()
    end for
    total = have
    if d.canonicalEpisodesCount <> invalid then total = Int(d.canonicalEpisodesCount)
    if total > have
        bits.Push(fmt(have) + " of " + fmt(total) + " episodes here")
    else
        bits.Push(AWPlural(have, "episode"))
    end if
    m.meta.text = joinStr(bits, "   ·   ")
    if d.overview <> invalid then m.overview.text = StripHTML(fmt(d.overview)) else m.overview.text = ""
    ' F27 — the owner: this page "looks extremely poorly designed". The
    ' background was the POSTER, zoomed by scaleToZoom across a 2070x648 band:
    ' a 2:3 image cropped to 3.2:1 and upscaled, which on One Step Beyond left
    ' a single eye filling the screen. It is the same defect F29 fixed on
    ' Detail, and this screen never got the fix.
    '
    ' A real 16:9 backdrop is the scene. Anything else gets the designed
    ' accent field — sharp, because it is not a bitmap — with the poster
    ' beside the copy as the inset, where a poster belongs (Decision 097).
    if d.backdropURL <> invalid and d.backdropURL <> ""
        m.wash.uri = fmt(d.backdropURL)
        m.wash.opacity = 1.0
        m.field.visible = false
        m.scrim.visible = true
        m.side.visible = true
    else
        m.wash.uri = ""
        m.field.visible = true
        m.scrim.visible = false
        m.side.visible = false
    end if

    root = CreateObject("roSGNode", "ContentNode")
    ' The tvOS label for an unnumbered season (Catalog.swift): "More Episodes"
    ' when it sits beside numbered seasons, and — Roku's own touch, cleaner
    ' for the many shows here that are ENTIRELY unnumbered — just "Episodes"
    ' when it is the only group. "Unsorted" read as a system word, not a shelf.
    only = (d.seasons.Count() = 1)
    for each s in d.seasons
        n = root.CreateChild("ContentNode")
        if s.seasonNumber = invalid or fmt(s.seasonNumber) = "" or Int(s.seasonNumber) = 0
            if only then n.title = "Episodes" else n.title = "More Episodes"
        else
            n.title = "Season " + fmt(s.seasonNumber)
        end if
    end for
    m.seasons.content = root
    ' One season needs no list of seasons.
    m.seasons.visible = not only
    if only then m.episodes.translation = [378, 450] else m.episodes.translation = [708, 450]
    m.zone = 0
    m.btn = 0
    findNext()
    at = 0
    if m.next <> invalid then at = m.next.s
    m.seasons.jumpToItem = at
    paintSeason(at)
    if m.next <> invalid then m.episodes.jumpToItem = m.next.e
    paintButtons()
    if m.top.focusOn then onFocusOn()
end sub

function joinStr(items as Object, sep as String) as String
    out = ""
    for i = 0 to items.Count() - 1
        if i > 0 then out = out + sep
        out = out + items[i]
    end for
    return out
end function

sub onSeasonFocused()
    paintSeason(m.seasons.itemFocused)
end sub

' An unanchored episode usually carries the SERIES title verbatim, so a
' season reads as the same line repeated and the viewer cannot tell one
' episode from another. The archive id is the only thing that distinguishes
' them, and it is usually the episode name: 13_demon_street_fever_1959 ->
' "Fever". Falls back to the original title when nothing is left over.
function episodeTitle(e as Object) as String
    t = StripHTML(fmt(e.title))
    aid = fmt(e.archiveID)
    ' A bundle episode's id is "<item>@<token>" (Decision 166).
    at = Instr(1, aid, "@")
    if at > 0 then aid = Left(aid, at - 1)
    if aid = "" then return t
    ' Only intervene when the title tells the viewer nothing.
    seriesT = ""
    if m.series <> invalid then seriesT = LCase(StripHTML(fmt(m.series.title)))
    if LCase(t) <> seriesT then return t

    words = []
    cur = ""
    for i = 1 to Len(aid)
        c = Mid(aid, i, 1)
        if c = "_" or c = "-" or c = "."
            if cur <> "" then words.Push(cur)
            cur = ""
        else
            cur = cur + c
        end if
    end for
    if cur <> "" then words.Push(cur)

    ' Drop the leading tokens the series title already accounts for, and a
    ' trailing year.
    seriesWords = {}
    cw = ""
    for i = 1 to Len(seriesT)
        c = Mid(seriesT, i, 1)
        if c = " " or c = "-" or c = ":"
            if cw <> "" then seriesWords[cw] = true
            cw = ""
        else
            cw = cw + c
        end if
    end for
    if cw <> "" then seriesWords[cw] = true

    kept = []
    for each w in words
        lw = LCase(w)
        ' `continue for` does not compile below Roku OS 11 and took the whole
        ' component with it on a Roku 2 XD (OS 9.1). The condition is kept
        ' VERBATIM behind a skip flag rather than inverted, so no De Morgan
        ' mistake can hide in the rewrite.
        awSkip = (kept.Count() = 0 and seriesWords[lw] = true)
        if not awSkip
            kept.Push(w)
        end if
    end for
    if kept.Count() > 1
        last = kept[kept.Count() - 1]
        if Len(last) = 4 and Val(last) > 1870 and Val(last) < 2100 then kept.Pop()
    end if
    if kept.Count() = 0 then return t

    outStr = ""
    for each w in kept
        head = UCase(Left(w, 1))
        tail = Mid(w, 2)
        if outStr = "" then outStr = head + tail else outStr = outStr + " " + head + tail
    end for
    return outStr
end function

sub paintSeason(idx as Integer)
    if m.series = invalid or idx < 0 or idx >= m.series.seasons.Count() then return
    s = m.series.seasons[idx]
    root = CreateObject("roSGNode", "ContentNode")
    if s.episodes <> invalid
        for each e in s.episodes
            n = root.CreateChild("ContentNode")
            n.id = fmt(e.archiveID)
            n.title = episodeTitle(e)
            ' A spine whose episodes were never anchored carries no season or
            ' episode number, and printing "S · E" with the numbers missing is
            ' noise pretending to be information. Say nothing instead — the
            ' honest answer, and the one the rest of this app already gives.
            if e.seasonNumber <> invalid and e.episodeNumber <> invalid
                n.SHORTDESCRIPTIONLINE1 = "S" + fmt(e.seasonNumber) + " · E" + fmt(e.episodeNumber)
            else
                n.SHORTDESCRIPTIONLINE1 = ""
            end if
            if e.overview <> invalid then n.SHORTDESCRIPTIONLINE2 = StripHTML(fmt(e.overview))
            if e.stillURL <> invalid then n.HDPOSTERURL = fmt(e.stillURL)
            ' The spine ALREADY carries the playable url for every episode.
            ' Carrying it here is what lets an episode play at all: the detail
            ' shards are built from the same gate as the index, which excludes
            ' episodes, so the shard lookup could never resolve one — measured
            ' 2026-09-06, 4,702 episodes across all 489 spines, none of them in
            ' a shard. Every one of them answered "not in the catalog yet".
            if e.downloadURL <> invalid then n.url = fmt(e.downloadURL)
        end for
    end if
    m.episodes.content = root
    m.episodes.jumpToItem = 0
end sub

' SeriesUpNext, the rule every app has: the episode left part way, the one after the
' last finished, or the first numbered one (season 0 holds the specials).
sub findNext()
    m.next = invalid
    if m.series = invalid then return
    all = []
    at = {}
    first = invalid
    for i = 0 to m.series.seasons.Count() - 1
        eps = m.series.seasons[i].episodes
        if eps <> invalid
            for j = 0 to eps.Count() - 1
                e = eps[j]
                if e.downloadURL <> invalid and fmt(e.downloadURL) <> ""
                    at[fmt(e.archiveID)] = all.Count()
                    all.Push({ s: i, e: j, ep: e })
                    if first = invalid and fmt(e.seasonNumber) <> "0" then first = all.Count() - 1
                end if
            end for
        end if
    end for
    if all.Count() = 0 then return
    if first = invalid then first = 0
    m.next = all[first]
    m.verb = "Play"
    ' Newest first, so the first of this show's is the last one watched.
    for each row in awProgressRows()
        i = at[row.id]
        if i <> invalid
            if awIsResumable(row.posn, row.dur)
                m.next = all[i]
                m.verb = "Resume"
                return
            else if awRowWatched(row)
                if i + 1 < all.Count()
                    m.next = all[i + 1]
                    m.verb = "Next"
                end if
                return
            end if
            ' Opened for a moment: the one before it still counts.
        end if
    end for
end sub

sub paintButtons()
    label = "Play"
    if m.next <> invalid
        label = m.verb
        e = m.next.ep
        if e.episodeNumber <> invalid
            if e.seasonNumber <> invalid and Int(e.seasonNumber) > 0
                label = label + " S" + fmt(e.seasonNumber) + ", E" + fmt(e.episodeNumber)
            else
                label = label + " Episode " + fmt(e.episodeNumber)
            end if
        end if
    end if
    m.buttons[0].label.text = label
    if awIsFavorite(m.top.seriesID) then m.buttons[1].label.text = "Favorited" else m.buttons[1].label.text = "Favorite"
    x = 0
    for i = 0 to 2
        b = m.buttons[i]
        tw = b.label.boundingRect().width
        if tw <= 0 then tw = 120
        w = Int((Int(tw) + 72) / 3) * 3
        if w < 150 then w = 150
        AWPillLayout(b.pill, 0, 0, w)
        b.group.translation = [x, 0]
        b.label.translation = [Int((w - tw) / 2), 12]
        x = x + w + 18
        lit = (m.zone = 0 and m.btn = i and m.top.focusOn)
        b.label.color = m.t.textPri
        if b.id = "play"
            if lit then AWPillStyle(b.pill, "marquee") else AWPillStyle(b.pill, "outline")
        else if lit
            AWPillStyle(b.pill, "focus")
            b.label.color = m.t.canvas
        else
            AWPillStyle(b.pill, "rest")
        end if
    end for
end sub

' Back from an episode: its bar, and what Play does next.
sub refreshProgress()
    i = m.episodes.itemFocused
    paintSeason(m.seasons.itemFocused)
    if i > 0 then m.episodes.jumpToItem = i
    findNext()
    paintButtons()
end sub

sub onEpisodeSelected()
    playAt(m.seasons.itemFocused, m.episodes.itemSelected)
end sub

' The whole season travels with the request, so the player can go on to the next
' episode without coming back here for it.
sub playAt(sIdx as Integer, i as Integer)
    if m.series = invalid then return
    if sIdx < 0 then sIdx = 0
    eps = m.series.seasons[sIdx].episodes
    if eps = invalid or i < 0 or i >= eps.Count() then return
    ids = []
    titles = []
    urls = []
    for each e in eps
        ids.Push(fmt(e.archiveID))
        titles.Push(episodeTitle(e))
        if e.downloadURL <> invalid then urls.Push(fmt(e.downloadURL)) else urls.Push("")
    end for
    ' The series slug rides in the request, so the player files the bookmark
    ' under THIS show whatever screen is behind it later.
    own = ""
    sid = fmt(m.top.seriesID)
    if Left(sid, 7) = "series:" then own = Mid(sid, 8)
    e = eps[i]
    num = ""
    if e.seasonNumber <> invalid and e.episodeNumber <> invalid then num = "  ·  S" + fmt(e.seasonNumber) + " · E" + fmt(e.episodeNumber)
    m.top.playEpisode = { id: ids[i], title: titles[i], url: urls[i],
                          meta: fmt(m.series.title) + num, owner: own,
                          queue: ids, queueTitles: titles, queueUrls: urls, index: i }
end sub

sub onFocusOn()
    if m.top.focusOn
        if m.zone = 2
            m.episodes.setFocus(true)
        else if m.zone = 1
            m.seasons.setFocus(true)
        else
            m.top.setFocus(true)
        end if
    end if
    paintButtons()
end sub

sub moveFocus(zone as Integer)
    m.zone = zone
    onFocusOn()
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if not m.top.focusOn then return false
    if m.zone = 0
        if key = "right"
            if m.btn < 2 then m.btn = m.btn + 1
            paintButtons()
            return true
        else if key = "left"
            if m.btn = 0
                m.top.exitLeft = true
            else
                m.btn = m.btn - 1
                paintButtons()
            end if
            return true
        else if key = "down"
            if m.series = invalid then return true
            if m.seasons.visible then moveFocus(1) else moveFocus(2)
            return true
        else if key = "OK"
            b = m.buttons[m.btn]
            if b.id = "play" and m.next <> invalid
                playAt(m.next.s, m.next.e)
            else if b.id = "fav"
                if awToggleFavorite(m.top.seriesID) = invalid then showNotice("Your library is full. Remove something in Library first.")
                paintButtons()
            else if b.id = "more"
                m.top.showMore = true
            end if
            return true
        end if
        return false
    end if
    if key = "up"
        moveFocus(0)
        return true
    end if
    if m.zone = 1
        if key = "right" or key = "OK"
            if m.episodes.content <> invalid and m.episodes.content.GetChildCount() > 0 then moveFocus(2)
            return true
        else if key = "left"
            m.top.exitLeft = true
            return true
        end if
    else if key = "left"
        if m.seasons.visible then moveFocus(1) else m.top.exitLeft = true
        return true
    end if
    return false
end function
