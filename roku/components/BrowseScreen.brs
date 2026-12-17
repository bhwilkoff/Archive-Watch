sub init()
    m.t = Theme()
    m.heading = m.top.FindNode("heading")
    m.chipGroup = m.top.FindNode("chips")
    m.grid = m.top.FindNode("grid")
    m.empty = m.top.FindNode("empty")

    m.heading.font = m.t.uScreen : m.heading.color = m.t.textPri
    m.heading.translation = [42, 66]
    ' The count sits under the heading at Meta — a number in the display
    ' face at heading size competed with the screen's own name.
    m.count = m.top.FindNode("count")
    m.count.font = m.t.uMeta : m.count.color = m.t.textSec
    m.count.translation = [42, 132]

    m.empty.font = m.t.uBody : m.empty.color = m.t.textSec
    m.empty.translation = [42, 400] : m.empty.width = 1200 : m.empty.wrap = true

    m.grid.translation = [42, 282]
    m.grid.itemComponentName = "GridTile"
    m.grid.numColumns = 7
    m.grid.numRows = 3
    ' §13.10 — the cell reserve is the focused poster plus a two-line
    ' caption and nothing more; 393 left 126 px of black between rows.
    ' F10 — the cell reserves two caption lines under the focused 315 px art.
    m.grid.itemSize = [210, 434]
    ' Seven posters fill the width between the margins.
    m.grid.itemSpacing = [36, 12]
    ' The TILE rings its own art (ROKU-DESIGN §5.4a). An explicitly transparent
    ' 9-patch is required: with no bitmap the list draws its own grey box.
    m.grid.focusBitmapUri = "pkg:/images/focus_none.9.png"
    m.grid.focusFootprintBitmapUri = "pkg:/images/focus_none.9.png"
    m.grid.drawFocusFeedbackOnTop = true
    m.grid.vertFocusAnimationStyle = "floatingFocus"
    m.grid.ObserveField("itemSelected", "onSelected")
    m.grid.ObserveField("itemFocused", "onNear")
    m.total = 0 : m.qid = -1 : m.askedFrom = 0

    ' §6.3 — two pills above the grid: Filters, and Sort. Each opens the panel.
    '
    ' These are real Button nodes, not styled Rectangles. A Group is NOT
    ' focusable: setFocus(true) on a Group whose descendants are all Rectangles
    ' and Labels silently does nothing, the Scene keeps focus, and this
    ' component's onKeyEvent never runs — which is exactly how the first build
    ' of this screen came out completely inert while looking correct in a
    ' screenshot.
    m.scopeNow = "movies"
    m.sel = noFilters()
    m.sort = "Popular"
    m.sorts = ["Popular", "Top Rated", "A–Z", "Z–A", "Newest", "Oldest", "Shuffle"]
    m.page = ""
    m.asked = 0
    m.pd = 0            ' the class of Public Domain Day on screen, or 0
    m.heading0 = "Movies"
    m.chips = []
    m.restPills = []
    for i = 0 to 1
        ' §13.5 — the rest state is OURS to draw: a Button only paints its
        ' focus bitmap, so without this the unfocused chips were bare text.
        rest = AWPillBuild(m.chipGroup)
        AWPillLayout(rest, i * 318, 0, 300)
        b = m.chipGroup.CreateChild("Button")
        b.translation = [i * 318, 0]
        b.minWidth = 150
        b.height = 60
        b.textColor = m.t.textPri
        b.focusedTextColor = m.t.canvas
        b.focusBitmapUri = "pkg:/images/pill_focus.9.png"
        b.focusFootprintBitmapUri = "pkg:/images/pill_rest.9.png"
        ' Roku's Button ships a decorative bullet to the left of its text. It
        ' means nothing here and reads as a stray dot; blanking the uri is the
        ' only way to be rid of it.
        b.iconUri = ""
        b.focusedIconUri = ""
        b.ObserveField("buttonSelected", "onChipSelected")
        m.chips.Push(b)
        m.restPills.Push(rest)
    end for
    m.chipGroup.translation = [42, 186]
    if AWIsLegacy()
        AWChipsUseSlices(m.chips)
        m.chipGroup.ObserveField("focusedChild", "onChipFocus")
    end if
    m.focusRow = 0      ' 0 = chips, 1 = grid
    m.focusChip = 0
    m.collectionID = ""
    paintChips()
end sub

function noFilters() as Object
    return { type: "", genre: "", decade: "", length: "", theme: "", studio: "" }
end function

' ---- the Filters panel (TV-DESIGN §4.6g, tvOS-DESIGN §5.5): each filter names
' its value and opens its own list in place; every filter combines with every
' other, a list offers only what gives results, with the count, and the films
' change at once. The Scene owns the panel; what is in it is decided here.

sub onChipSelected()
    if m.focusChip = 0 and m.pd > 0
        openYears([])
        m.asked = m.asked + 1
        m.top.service.facetAsk = { token: m.asked, facet: "year", last: pdLast(), given: pdQuery(-1) }
        return
    end if
    if m.focusChip = 0
        openFilters("type")
        return
    end if
    m.page = "sort"
    rows = []
    for each v in m.sorts
        rows.Push({ id: v, label: v, on: (v = m.sort) })
    end for
    m.top.pickChip = { beside: true, title: "Sort", options: rows, marks: true, selected: sortAt() }
end sub

function sortAt() as Integer
    for i = 0 to m.sorts.Count() - 1
        if m.sorts[i] = m.sort then return i
    end for
    return 0
end function

' ---- Public Domain Day (iOS-DESIGN): one class at a time, by the year its films
' were made, newest first to 1923. No class entered by age between 1998 and 2019.
sub applyPublicDomain()
    m.pd = pdLast()
    m.sel = noFilters()
    m.collectionID = ""
    m.scopeNow = "movies"
    m.sort = "Popular"
    m.chipGroup.visible = true
    m.focusRow = 0
    m.focusChip = 0
    m.heading.text = "Public Domain Day"
    paintChips()
    submit()
end sub

function pdLast() as Integer
    d = CreateObject("roDateTime")
    d.ToLocalTime()
    return d.GetYear() - 96
end function

function pdQuery(y as Integer) as Object
    q = filterQuery()
    q.year = y
    return q
end function

sub openYears(found as Object)
    m.page = "year"
    rows = []
    focus = 0
    for each o in found
        if o.id = fmt(m.pd) then focus = rows.Count()
        rows.Push({ id: "y:" + o.id, label: o.id, value: AWGroup(o.count), on: (o.id = fmt(m.pd)) })
    end for
    if rows.Count() = 0 then rows.Push({ id: "y:" + fmt(m.pd), label: fmt(m.pd), on: true })
    m.top.pickChip = { beside: true, title: "Year made", options: rows, selected: focus, marks: true }
end sub

function filterNames() as Object
    ' A series card has no length, theme or studio of its own.
    if m.sel.type = "tv-series" or (m.scopeNow = "tv" and m.sel.type = "") then return ["type", "genre", "decade"]
    return ["type", "genre", "decade", "length", "theme", "studio"]
end function

function filterLabel(f as String) as String
    return { type: "Type", genre: "Genre", decade: "Decade", length: "Length", theme: "Theme", studio: "Studio" }[f]
end function

' On TV, no type chosen is the shows (Decision 036), and the list says so.
function anyLabel(f as String) as String
    if f = "type" and m.scopeNow = "tv" then return "TV Shows"
    return "Any"
end function

sub openFilters(at as String)
    m.page = "filters"
    rows = []
    focus = 0
    for each f in filterNames()
        if f = at then focus = rows.Count()
        v = anyLabel(f)
        if m.sel[f] <> "" then v = valueLabel(f, m.sel[f])
        rows.Push({ id: f, label: filterLabel(f), value: v })
    end for
    if setCount() > 0 then rows.Push({ id: "clear", label: "Clear all" })
    m.top.pickChip = { beside: true, title: "Filters", options: rows, selected: focus }
end sub

' The list opens at once on "Any" and fills when the service has counted.
sub openValues(f as String)
    m.page = f
    showValues([])
    if m.top.service = invalid then return
    m.asked = m.asked + 1
    q = filterQuery()
    q[f] = ""
    m.top.service.facetAsk = { token: m.asked, facet: f, given: q }
end sub

sub showValues(found as Object)
    f = m.page
    rows = [{ id: "v:", label: anyLabel(f), on: (m.sel[f] = "") }]
    focus = 0
    for each o in found
        if o.id = m.sel[f] then focus = rows.Count()
        rows.Push({ id: "v:" + o.id, label: valueLabel(f, o.id), value: AWGroup(o.count), on: (o.id = m.sel[f]) })
    end for
    m.top.pickChip = { beside: true, title: filterLabel(f), options: rows, selected: focus, marks: true }
end sub

sub onFacets()
    a = m.top.service.facetAnswer
    if a = invalid or a.token <> m.asked or a.facet <> m.page then return
    if m.page = "year" then openYears(a.options) else showValues(a.options)
end sub

' The Scene hands back the row chosen. Choosing a value returns to the filters.
sub picked(id as String)
    if m.page = "year"
        m.page = ""
        m.pd = Int(Val(Mid(id, 3)))
        paintChips()
        submit()
    else if m.page = "sort"
        m.page = ""
        m.sort = id
        paintChips()
        submit()
    else if m.page = "filters"
        if id = "clear"
            m.sel = noFilters()
            changed()
            openFilters("type")
        else
            openValues(id)
        end if
    else if m.page <> "" and Left(id, 2) = "v:"
        f = m.page
        if m.sel[f] <> Mid(id, 3)
            m.sel[f] = Mid(id, 3)
            if m.sel.type = "tv-series" or (m.scopeNow = "tv" and m.sel.type = "")
                m.sel.length = "" : m.sel.theme = "" : m.sel.studio = ""
            end if
            changed()
        end if
        openFilters(f)
    end if
end sub

' Back from a list is the filters; Back from the filters is the films.
sub panelClosed()
    f = m.page
    m.page = ""
    if f <> "" and f <> "filters" and f <> "sort" and f <> "year" then openFilters(f)
end sub

sub changed()
    ' A door's own name ("Animation") stops being true once the filters move.
    m.heading.text = m.heading0
    paintChips()
    submit()
end sub

function setCount() as Integer
    n = 0
    for each f in filterNames()
        if m.sel[f] <> "" then n = n + 1
    end for
    return n
end function

' What a stored value is called: CatalogFacet.title, the table every app has.
function valueLabel(f as String, v as String) as String
    if f = "type"
        name = { "feature-film": "Films", "tv-series": "TV Shows", "tv-special": "Specials", "silent-film": "Silent",
                 "short-film": "Shorts", "animation": "Animation", "documentary": "Documentary",
                 "newsreel": "Newsreels", "ephemeral": "Ephemera" }[v]
        if name <> invalid then return name
    else if f = "decade"
        return v + "s"
    else if f = "length"
        if v = "under" then return "Under 60 minutes"
        if v = "hour" then return "60 to 90 minutes"
        return "Over 90 minutes"
    else if f = "genre"
        return UCase(Left(v, 1)) + Mid(v, 2)
    else if f = "theme"
        if Left(v, 10) = "world war " then return "World War " + UCase(Mid(v, 11))
        return UCase(Left(v, 1)) + Mid(v, 2)
    end if
    return v
end function

' F16 — a collection browsed as a grid, under its own name.
sub applyCollection(spec as Object)
    if spec = invalid or spec.id = invalid then return
    m.pd = 0
    m.collectionID = spec.id
    m.heading0 = fmt(spec.title)
    m.heading.text = m.heading0
    m.sel = noFilters()
    ' Films and shows alike, on the same panel as Movies and TV.
    m.scopeNow = ""
    m.sort = "Popular"
    m.chipGroup.visible = true
    m.focusRow = 1
    m.focusChip = 0
    paintChips()
    submit()
end sub

sub paintChips()
    n = setCount()
    if m.pd > 0
        m.chips[0].text = fmt(m.pd)
    else if n = 0
        m.chips[0].text = "Filters"
    else
        m.chips[0].text = "Filters (" + fmt(n) + ")"
    end if
    m.chips[1].text = "Sort: " + m.sort
    layoutChips()
end sub

' F9 — a pill fits its words; the rest pill under it is re-drawn to match.
sub layoutChips()
    x = 0
    for i = 0 to m.chips.Count() - 1
        b = m.chips[i]
        w = AWTextWidth(m.chipGroup, m.t.uRow, b.text) + 72
        if w < 150 then w = 150
        w = Int(w / 3) * 3
        b.minWidth = w
        b.translation = [x, 0]
        AWPillLayout(m.restPills[i], x, 0, w)
        x = x + w + 18
    end for
    ' The Button's own font decides the real width; fit after one layout pass.
    if m.fitTimer = invalid
        m.fitTimer = m.top.CreateChild("Timer")
        m.fitTimer.duration = 0.05
        m.fitTimer.ObserveField("fire", "onFitChips")
    end if
    m.fitTimer.control = "start"
end sub

sub onFitChips()
    AWFitPillRow(m.chips, m.restPills, 18)
end sub

' Open Browse already scoped — used by the Surprise doors, where "a decade" is
' a place to wander rather than one film.
sub applyFilter(spec as Object)
    m.pd = 0
    m.collectionID = ""
    m.chipGroup.visible = true
    m.focusRow = 0
    m.focusChip = 0
    ' A door opens on ITS filter and nothing else.
    m.sel = noFilters()
    head = m.heading0
    if spec.type <> invalid and spec.type <> ""
        if not (m.scopeNow = "tv" and spec.type = "tv-series") then m.sel.type = spec.type
        head = KindHeading(spec.type)
    end if
    if spec.decade <> invalid and spec.decade > 0
        m.sel.decade = fmt(spec.decade)
        head = "The " + m.sel.decade + "s"
    end if
    m.heading.text = head
    paintChips()
    submit()
end sub

' The heading a door gives the grid, in the words the Home tiles use.
function KindHeading(t as String) as String
    if t = "feature-film" then return "Feature Films"
    if t = "tv-series" then return "Classic TV"
    if t = "tv-special" then return "TV Specials"
    if t = "silent-film" then return "Silent Era"
    if t = "animation" then return "Animation"
    if t = "short-film" then return "Short Films"
    if t = "newsreel" then return "Newsreels"
    if t = "documentary" then return "Documentary"
    if t = "ephemeral" then return "Ephemeral"
    return "Movies"
end function

sub onScope()
    applyScope(m.top.scope)
end sub

' The Scene's way in. Writing the scope the field already holds fires no
' onChange, so the tab a collection was browsed on reopened as that
' collection — chips hidden, its members still on the grid.
sub openScope(s as String)
    if s <> m.top.scope
        m.top.scope = s
    else if m.collectionID <> "" or m.pd > 0
        applyScope(s)
    end if
end sub

sub applyScope(s as String)
    m.pd = 0
    ' F14 — "the filters should reset when you go from films to tv".
    m.sel = noFilters()
    m.focusChip = 0
    m.collectionID = ""
    m.chipGroup.visible = true
    m.focusRow = 0
    if s = "tv" then m.scopeNow = "tv" else m.scopeNow = "movies"
    if s = "tv" then m.heading0 = "TV" else m.heading0 = "Movies"
    m.heading.text = m.heading0
    ' The sort is the TAB's own, remembered (owner, 2026-10-27: "A-Z sorting
    ' by default makes sense with the ability to change and have it
    ' remember"): TV starts A–Z, Movies Popular. F14 still holds: a Movies
    ' sort never carries into TV.
    m.sort = sortFor(bsReadSort(sortKey()), m.scopeNow = "tv")
    paintChips()
    submit()
end sub

' The filters as the service reads them.
function filterQuery() as Object
    q = { scope: m.scopeNow, collection: m.collectionID }
    for each f in m.sel
        q[f] = m.sel[f]
    end for
    return q
end function

sub submit()
    svc = m.top.service
    if svc = invalid
        print "AWBROWSE submit ABORTED — no service node"
        return
    end if
    svc.UnobserveField("facetAnswer")
    svc.ObserveField("facetAnswer", "onFacets")
    svc.UnobserveField("moreResult")
    svc.ObserveField("moreResult", "onMore")
    ' The WHOLE query record in one write (AWQuerySpec), so nothing another
    ' request left set (a Wall flag, a Like spec) rides along with this one.
    q = {}
    q.qCollection = m.collectionID
    q.qScope = m.scopeNow
    q.qType = m.sel.type
    q.qDecade = Int(Val(m.sel.decade))
    q.qGenre = m.sel.genre
    q.qLength = m.sel.length
    q.qTheme = m.sel.theme
    q.qStudio = m.sel.studio
    q.qYear = m.pd
    ' Shuffle is a request for this visit, not a preference.
    if m.collectionID = "" and m.pd = 0 and m.sort <> "Shuffle" then bsWriteSort(sortKey(), m.sort)
    q.qSort = { "Popular": "popular", "Top Rated": "rating", "A–Z": "alpha", "Z–A": "alpha_desc",
                "Newest": "newest", "Oldest": "oldest", "Shuffle": "shuffle" }[m.sort]
    svc.setFields(AWQuerySpec(q))
    ' One bump, after every field is set — the service triggers on this alone.
    print "AWBROWSE submit sort="; q.qSort; " qid="; svc.queryId
    svc.queryId = svc.queryId + 1
    ' Most answers are quicker than this; a slow one must not leave the old
    ' films standing under the new words.
    if m.slow = invalid
        m.slow = m.top.CreateChild("Timer")
        m.slow.duration = 0.4
        m.slow.ObserveField("fire", "onSlow")
    end if
    m.slow.control = "start"
end sub

sub onSlow()
    m.grid.opacity = 0.3
    m.empty.visible = false
    m.count.text = "Looking…"
end sub

' The same key names as every other platform: browseSort.tv | browseSort.browse.
function sortKey() as String
    if m.scopeNow = "tv" then return "browseSort.tv"
    return "browseSort.browse"
end function

function sortFor(label as String, isTV as Boolean) as String
    ' Saved by versions that spelled them with a hyphen.
    if label = "A-Z" then label = "A–Z"
    if label = "Z-A" then label = "Z–A"
    for each v in m.sorts
        if v = label then return v
    end for
    if isTV then return "A–Z"
    return "Popular"
end function

function bsReadSort(key as String) as String
    sec = CreateObject("roRegistrySection", "archivewatch")
    if not sec.Exists(key) then return ""
    v = sec.Read(key)
    if v = invalid then return ""
    return v
end function

sub bsWriteSort(key as String, label as String)
    if bsReadSort(key) = label then return
    sec = CreateObject("roRegistrySection", "archivewatch")
    sec.Write(key, label)
    sec.Flush()
end sub

sub showResults(root as Object, total as Integer)
    ' An empty Top Rated is an empty RESULT like any other: the rank
    ' (Decision 171) and the vote-floor fallback both rate every index this
    ' channel can read, so "ratings are not in this catalog yet" was false.
    if m.slow <> invalid then m.slow.control = "stop"
    m.grid.opacity = 1
    m.grid.content = root
    m.total = total : m.qid = root.awQid : m.askedFrom = 0
    ' The grid hides when empty. Left visible after a filter emptied it, it
    ' kept focus on nothing and the empty line drew under the last results.
    m.grid.visible = (total > 0)
    m.empty.visible = (total = 0)
    if total = 0
        m.empty.text = "No titles match these filters."
    end if
    noun = "title"
    if m.scopeNow = "tv" and m.sel.type = "" and m.collectionID = "" then noun = "show"
    line = AWPlural(total, noun)
    for each f in filterNames()
        if m.sel[f] <> "" then line = line + "  ·  " + valueLabel(f, m.sel[f])
    end for
    ' PublicDomainDay.sentence, the words every app has.
    if m.pd > 0 then line = "The Class of " + fmt(m.pd) + " — works that entered the U.S. public domain on January 1, " + fmt(m.pd + 96) + ".  ·  " + line
    m.count.text = line
    if total = 0 and m.focusRow = 1 and m.top.focusOn
        if m.chipGroup.visible
            m.focusRow = 0
            focusHere()
        end if
    end if
end sub

' The catalog could not be fetched (the service keeps asking).
sub showUnavailable()
    if m.slow <> invalid then m.slow.control = "stop"
    m.grid.content = invalid
    m.grid.visible = false
    m.empty.visible = true
    m.empty.text = "The catalog could not be reached. Check the network; it will keep trying."
    m.count.text = ""
end sub

' The next films, asked for ten rows before the last one held.
sub onNear()
    if m.grid.content = invalid or m.top.service = invalid then return
    n = m.grid.content.GetChildCount()
    if n >= m.total or m.askedFrom = n then return
    if m.grid.itemFocused < n - 70 then return
    m.askedFrom = n
    m.top.service.moreAsk = { qid: m.qid, start: n }
end sub

sub onMore()
    root = m.top.service.moreResult
    if root = invalid or m.grid.content = invalid then return
    if root.awQid <> m.qid or root.awStart <> m.grid.content.GetChildCount() then return
    m.grid.content.appendChildren(root.getChildren(-1, 0))
end sub

sub onSelected()
    idx = m.grid.itemSelected
    if m.grid.content = invalid then return
    it = m.grid.content.GetChild(idx)
    if it <> invalid then m.top.chosen = it.id
end sub

sub onFocusOn()
    if m.top.focusOn then focusHere()
end sub

sub onChipFocus()
    AWChipsPaint(m.chips, m.restPills)
end sub

sub focusHere()
    print "AWBROWSE focusHere row="; m.focusRow; " chip="; m.focusChip
    if m.focusRow = 1 or not m.chipGroup.visible
        m.grid.setFocus(true)
    else
        m.chips[m.focusChip].setFocus(true)
    end if
end sub

' Key events reach a component from the FOCUSED node upward, so this runs
' because a Button (chips) or the MarkupGrid (results) actually holds focus.
function onKeyEvent(key as String, press as Boolean) as Boolean
    if press then print "AWBROWSE key="; key; " focusOn="; m.top.focusOn; " row="; m.focusRow
    if not press then return false
    if not m.top.focusOn then return false

    if m.focusRow = 0
        if key = "right"
            if m.focusChip < m.chips.Count() - 1
                m.focusChip = m.focusChip + 1 : focusHere()
            end if
            return true
        else if key = "left"
            if m.focusChip > 0
                m.focusChip = m.focusChip - 1 : focusHere() : return true
            end if
            m.top.exitLeft = true
            return true
        else if key = "down"
            m.focusRow = 1 : focusHere() : return true
        end if
    else
        if key = "up"
            if m.grid.itemFocused < m.grid.numColumns and m.chipGroup.visible
                m.focusRow = 0 : focusHere() : return true
            end if
        else if key = "left"
            if m.grid.itemFocused mod m.grid.numColumns = 0
                m.top.exitLeft = true
                return true
            end if
        end if
    end if
    return false
end function
