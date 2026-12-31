sub init()
    m.t = Theme()
    m.heading = m.top.FindNode("heading")
    m.kb = m.top.FindNode("kb")
    m.doorsLabel = m.top.FindNode("doorsLabel")
    m.doorGroup = m.top.FindNode("doors")
    m.grid = m.top.FindNode("grid")
    m.status = m.top.FindNode("status")

    m.heading.font = m.t.uScreen : m.heading.color = m.t.textPri
    m.heading.translation = [42, 66]
    m.heading.text = "Search"

    ' Roku's focus picture stands 15 px proud of the key, over its neighbours and the
    ' field; ours fills the key. The keyboard shifts its keys by that picture's
    ' padding, so at 48 the field starts under the heading's first letter.
    ' OS 9.1 stretches a 9-patch flat (§7.7), so that Roku keeps its own.
    if AWIsLegacy()
        m.kb.translation = [42, 150]
    else
        m.kb.translation = [48, 150]
        m.kb.focusBitmapUri = "pkg:/images/key_focus.9.png"
    end if
    m.kb.ObserveField("text", "onText")

    m.status.font = m.t.uMeta : m.status.color = m.t.textSec
    ' Below the keyboard, which runs 150..824. At y=624 it printed straight
    ' through the keys.
    m.status.translation = [42, 852] : m.status.width = 570 : m.status.wrap = true
    m.status.text = ""

    m.doorsLabel.font = m.t.uRow : m.doorsLabel.color = m.t.textPri
    m.doorsLabel.translation = [660, 150]
    m.doorsLabel.text = "Or start here"

    ' §6.4 — the doors. Real Button nodes, because a Group is not focusable
    ' and a door nobody can reach is not a door.
    m.doorDefs = [
        { id: "feature-film", label: "Feature Films" },
        { id: "tv-series",    label: "Classic TV" },
        { id: "silent-film",  label: "Silent Era" },
        { id: "animation",    label: "Animation" },
        { id: "surprise",     label: "Surprise Me" }
    ]
    m.doors = []
    m.doorPills = []
    y = 0
    for each d in m.doorDefs
        ' §13.5 — a door is a pill at rest too; a Button paints only its
        ' focus bitmap, so the rest state is ours to draw.
        rest = AWPillBuild(m.doorGroup)
        ' F19 — a door pill fits its label (+ 2 x 36 px), not a fixed 420.
        dw = AWTextWidth(m.doorGroup, m.t.uRow, d.label) + 72
        if dw < 200 then dw = 200
        dw = Int(dw / 3) * 3
        AWPillLayout(rest, 0, y + 3, dw)
        m.doorPills.Push(rest)
        b = m.doorGroup.CreateChild("Button")
        AWChipFont(b)
        b.translation = [0, y]
        b.minWidth = dw
        b.height = 66
        b.text = d.label
        b.textColor = m.t.textPri
        b.focusedTextColor = m.t.marquee
        b.focusBitmapUri = "pkg:/images/pill_focus.9.png"
        b.focusFootprintBitmapUri = "pkg:/images/pill_rest.9.png"
        b.focusedTextColor = m.t.canvas
        b.iconUri = ""
        b.focusedIconUri = ""
        b.ObserveField("buttonSelected", "onDoorSelected")
        m.doors.Push(b)
        y = y + 84
    end for
    if m.fitTimer = invalid
        m.fitTimer = m.top.CreateChild("Timer")
        m.fitTimer.duration = 0.05
        m.fitTimer.ObserveField("fire", "onFitPills")
    end if
    m.fitTimer.control = "start"
    m.doorGroup.translation = [660, 222]
    m.doorIndex = 0

    ' One Filters pill over the results, on the panel Movies and TV have; its lists
    ' count this search's own matches.
    m.chipGroup = m.top.FindNode("chips")
    m.chipGroup.translation = [660, 144]
    m.sel = noFilters()
    m.scopeNow = ""
    m.page = ""
    m.asked = 0
    rest = AWPillBuild(m.chipGroup)
    AWPillLayout(rest, 0, 0, 300)
    b = m.chipGroup.CreateChild("Button")
    AWChipFont(b)
    b.minWidth = 150
    b.height = 60
    b.iconUri = "" : b.focusedIconUri = ""
    b.textColor = m.t.textPri
    b.focusedTextColor = m.t.canvas
    b.focusBitmapUri = "pkg:/images/pill_focus.9.png"
    b.focusFootprintBitmapUri = "pkg:/images/pill_rest.9.png"
    b.ObserveField("buttonSelected", "onChipPressed")
    m.chips = [b]
    m.restPills = [rest]
    if AWIsLegacy()
        AWChipsUseSlices(m.chips)
        m.chipGroup.ObserveField("focusedChild", "onChipFocus")
    end if
    m.chipGroup.visible = false

    m.grid.translation = [660, 240]
    m.grid.itemComponentName = "GridTile"
    m.grid.numColumns = 4
    m.grid.numRows = 3
    ' F10 — the cell reserves two caption lines under the focused 315 px art.
    m.grid.itemSize = [210, 434]
    ' Four posters fill the width between the keyboard and the margin.
    m.grid.itemSpacing = [60, 12]
    ' The TILE rings its own art (ROKU-DESIGN §5.4a). An explicitly transparent
    ' 9-patch is required: with no bitmap the list draws its own grey box.
    m.grid.focusBitmapUri = "pkg:/images/focus_none.9.png"
    m.grid.focusFootprintBitmapUri = "pkg:/images/focus_none.9.png"
    m.grid.drawFocusFeedbackOnTop = true
    ' The lit row stands at the top, as on every shelf. Floating, the second row kept
    ' its place and its titles ran off the screen (§4.3).
    m.grid.vertFocusAnimationStyle = "fixedFocus"
    m.grid.visible = false
    m.grid.ObserveField("itemSelected", "onSelected")

    m.zone = 0        ' 0 = keyboard, 1 = doors, 2 = results
end sub

sub onChipFocus()
    AWChipsPaint(m.chips, m.restPills)
end sub

sub onText()
    q = m.kb.text
    if q = invalid then q = ""
    if m.top.service = invalid then return
    if Len(q) < 2
        ' Below two characters the results are noise; the doors stay.
        showDoors()
        return
    end if
    ask()
end sub

' One record in one write (AWQuerySpec): a Browse tab's scope, genre or length
' must not narrow a search.
sub ask()
    svc = m.top.service
    svc.UnobserveField("facetAnswer")
    svc.ObserveField("facetAnswer", "onFacets")
    svc.setFields(AWQuerySpec({ qText: m.kb.text, qSort: "popular", qType: m.sel.type, qGenre: m.sel.genre,
                                qDecade: Int(Val(m.sel.decade)), qLength: m.sel.length, qTheme: m.sel.theme,
                                qStudio: m.sel.studio }))
    svc.queryId = svc.queryId + 1
    m.status.text = "Searching for “" + m.kb.text + "”…"
    if fmt(svc.loadError) <> "" then showUnavailable()
end sub

function filterQuery() as Object
    q = { scope: "", text: m.kb.text }
    for each f in m.sel
        q[f] = m.sel[f]
    end for
    return q
end function

sub changed()
    paintChips()
    ask()
end sub

function pickedOther(id as String) as Boolean
    return false
end function

function facetsOther(found as Object) as Boolean
    return false
end function

sub showDoors()
    m.grid.visible = false
    m.chipGroup.visible = false
    m.sel = noFilters()
    m.doorGroup.visible = true
    m.doorsLabel.visible = true
    m.status.text = ""
end sub

sub showResults(root as Object, total as Integer)
    if Len(m.kb.text) < 2 then return
    m.grid.content = root
    m.grid.visible = (total > 0)
    ' The pill stays when its own filters emptied the list, or nothing could undo them.
    m.chipGroup.visible = (total > 0 or setCount() > 0)
    paintChips()
    m.doorGroup.visible = not m.chipGroup.visible
    m.doorsLabel.visible = m.doorGroup.visible
    if total = 0
        if setCount() > 0
            m.status.text = "Nothing matches “" + m.kb.text + "” with these filters."
        else
            m.status.text = "Nothing matches “" + m.kb.text + "”. Try fewer letters."
        end if
        if m.zone = 2 and m.top.focusOn
            if m.chipGroup.visible then m.zone = 3 else m.zone = 0
            focusHere()
        end if
        return
    end if
    ' Search stops one past what it draws (sxSearch).
    if total > AWSearchLimit() and setCount() = 0
        line = "More than " + fmt(AWSearchLimit()) + " titles match “" + m.kb.text + "”"
    else
        line = AWPlural(total, "title") + " match “" + m.kb.text + "”"
        if total = 1 then line = "1 title matches “" + m.kb.text + "”"
    end if
    for each f in filterNames()
        if m.sel[f] <> "" then line = line + "  ·  " + valueLabel(f, m.sel[f])
    end for
    m.status.text = line
end sub

' The catalog could not be fetched (the service keeps asking).
sub showUnavailable()
    if Len(m.kb.text) < 2 then return
    m.grid.visible = false
    m.status.text = AWUnreachable()
end sub

sub paintChips()
    n = setCount()
    if n = 0 then m.chips[0].text = "Filters" else m.chips[0].text = "Filters (" + fmt(n) + ")"
    layoutChips()
end sub

sub onChipPressed()
    openFilters("type")
end sub

sub onDoorSelected()
    m.top.door = m.doorDefs[m.doorIndex].id
end sub

sub onSelected()
    if m.grid.content = invalid then return
    it = m.grid.content.GetChild(m.grid.itemSelected)
    if it <> invalid then m.top.chosen = it.id
end sub

sub onFocusOn()
    if m.top.focusOn then focusHere()
end sub

sub focusHere()
    if m.zone = 3 and m.chipGroup.visible
        m.chips[0].setFocus(true)
    else if m.zone = 2 and m.grid.visible
        m.grid.setFocus(true)
    else if m.zone = 1
        m.doors[m.doorIndex].setFocus(true)
    else
        m.zone = 0
        m.kb.setFocus(true)
    end if
end sub

' §3.5 / §6.4 — Right leaves the keyboard for whatever is on the right: the
' doors when there is no query, the results when there is one. Left from the
' keyboard's first column reaches the rail (§2.1).
function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if not m.top.focusOn then return false

    if m.zone = 0
        ' Right reaches here only once the MiniKeyboard has run out of columns
        ' — it owns its own arrows and consumes every Right until then. Roku
        ' does not deliver Fwd to a non-video screen (measured; see onResults).
        if key = "right"
            if m.grid.visible then m.zone = 2 else m.zone = 1
            focusHere()
            return true
        end if
        return false     ' the keyboard owns its own arrows
    else if m.zone = 1
        if key = "down"
            if m.doorIndex < m.doors.Count() - 1
                m.doorIndex = m.doorIndex + 1 : focusHere()
            end if
            return true
        else if key = "up"
            if m.doorIndex > 0
                m.doorIndex = m.doorIndex - 1 : focusHere()
            end if
            return true
        else if key = "left"
            m.zone = 0 : focusHere() : return true
        end if
    else if m.zone = 3
        if key = "right"
            return true
        else if key = "left"
            m.zone = 0 : focusHere() : return true
        else if key = "down"
            if m.grid.visible then m.zone = 2 else m.zone = 0
            focusHere() : return true
        end if
    else
        if key = "left"
            if m.grid.itemFocused mod m.grid.numColumns = 0
                m.zone = 0 : focusHere() : return true
            end if
        else if key = "up"
            ' Top row of results -> the chips above them.
            if m.grid.itemFocused < m.grid.numColumns and m.chipGroup.visible
                m.zone = 3 : focusHere() : return true
            end if
        end if
    end if
    return false
end function

' Entering Search from the nav starts a fresh query. Without this the previous
' query survives inside the MiniKeyboard for the life of the channel, so
' reopening Search silently resumes someone else's search.
sub resetSearch()
    m.kb.text = ""
    m.zone = 0
    m.doorIndex = 0
    showDoors()
    focusHere()
end sub

' F9/F19 — search chips fit their value, laid left to right (see BrowseScreen).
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
    if m.fitTimer = invalid
        m.fitTimer = m.top.CreateChild("Timer")
        m.fitTimer.duration = 0.05
        m.fitTimer.ObserveField("fire", "onFitPills")
    end if
    m.fitTimer.control = "start"
end sub

sub onFitPills()
    AWFitPillRow(m.chips, m.restPills, 18)
    AWFitPillColumn(m.doors, m.doorPills)
end sub
