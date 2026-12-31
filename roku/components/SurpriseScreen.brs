' Two kinds of thing, and they look it: the places (a button each, as on Android
' TV) and the random picks (a card each, in its category's color). A `type:` card
' lands on a random film's page; Random Decade opens Movies there, because a decade
' is a place to wander.
function surprisePlaces() as Object
    return [
        { id: "publicdomain", label: "Public Domain Day" },
        { id: "party",        label: "Party Play" },
        { id: "cartoonmode",  label: "Cartoon Mode" },
        { id: "wall",         label: "Cover Art Wall" }
    ]
end function

function surpriseDoors() as Object
    ' F17 — all on screen: a row below the fold is never found. "Random Film" is a
    ' FEATURE, and TV is a random show, never a loose episode.
    return [
        { id: "type:feature-film", label: "Random Film",       cat: "feature-film" },
        { id: "type:tv-series",    label: "Random TV Show",    cat: "tv-series" },
        { id: "type:silent-film",  label: "Random Silent",     cat: "silent-film" },
        { id: "type:animation",    label: "Random Animation",  cat: "animation" },
        { id: "type:short-film",   label: "Random Short",      cat: "short-film" },
        { id: "type:newsreel",     label: "Random Newsreel",   cat: "newsreel" },
        { id: "type:ephemeral",    label: "Random Ephemera",   cat: "ephemeral" },
        { id: "type:commercial",   label: "Random Commercial", cat: "commercial" },
        { id: "browse:decade",     label: "Random Decade",     cat: "feature-film" }
    ]
end function

sub init()
    m.t = Theme()
    m.heading = m.top.FindNode("heading")
    m.places = m.top.FindNode("places")
    m.grid = m.top.FindNode("grid")

    m.heading.font = m.t.uScreen : m.heading.color = m.t.textPri
    m.heading.translation = [42, 66]
    m.heading.text = "Surprise"

    m.chips = []
    m.restPills = []
    m.placeIds = []
    for each p in surprisePlaces()
        rest = AWPillBuild(m.places)
        AWPillLayout(rest, 0, 0, 300)
        b = m.places.CreateChild("Button")
        AWChipFont(b)
        b.minWidth = 150
        b.height = 60
        b.text = p.label
        b.textColor = m.t.textPri
        b.focusedTextColor = m.t.canvas
        b.focusBitmapUri = "pkg:/images/pill_focus.9.png"
        b.focusFootprintBitmapUri = "pkg:/images/pill_rest.9.png"
        b.iconUri = ""
        b.focusedIconUri = ""
        b.ObserveField("buttonSelected", "onPlace")
        m.chips.Push(b)
        m.restPills.Push(rest)
        m.placeIds.Push(p.id)
    end for
    m.places.translation = [42, 165]
    if AWIsLegacy()
        AWChipsUseSlices(m.chips)
        m.places.ObserveField("focusedChild", "onChipFocus")
    end if
    x = 0
    for i = 0 to m.chips.Count() - 1
        w = Int((AWTextWidth(m.places, m.t.uRow, m.chips[i].text) + 72) / 3) * 3
        m.chips[i].minWidth = w
        m.chips[i].translation = [x, 0]
        AWPillLayout(m.restPills[i], x, 0, w)
        x = x + w + 18
    end for
    ' The Button's own font decides the real width; fit after one layout pass.
    m.fitTimer = m.top.CreateChild("Timer")
    m.fitTimer.duration = 0.05
    m.fitTimer.ObserveField("fire", "onFit")
    m.fitTimer.control = "start"

    m.grid.translation = [42, 282]
    m.grid.itemComponentName = "ActionTile"
    m.grid.numColumns = 3
    m.grid.numRows = 3
    m.grid.itemSize = [549, 168]
    m.grid.itemSpacing = [24, 24]
    ' The TILE draws its own ring (§13.3); the grid's bitmap would be a
    ' second, concentric one — which is what the glass showed.
    m.grid.focusBitmapUri = "pkg:/images/focus_none.9.png"
    m.grid.focusFootprintBitmapUri = "pkg:/images/focus_none.9.png"
    m.grid.drawFocusFeedbackOnTop = true
    m.grid.vertFocusAnimationStyle = "floatingFocus"
    m.grid.ObserveField("itemSelected", "onSelected")

    m.doors = surpriseDoors()
    root = CreateObject("roSGNode", "ContentNode")
    for each d in m.doors
        n = root.CreateChild("ContentNode")
        n.title = d.label
        n.SHORTDESCRIPTIONLINE2 = d.cat
    end for
    m.grid.content = root
    ' The page opens on the picks: they are what it is for.
    m.row = 1
    m.chip = 0
end sub

sub onFit()
    AWFitPillRow(m.chips, m.restPills, 18)
end sub

sub onChipFocus()
    AWChipsPaint(m.chips, m.restPills)
end sub

sub onPlace()
    m.top.action = m.placeIds[m.chip]
end sub

sub onSelected()
    i = m.grid.itemSelected
    if i >= 0 and i < m.doors.Count() then m.top.action = m.doors[i].id
end sub

sub onFocusOn()
    if m.top.focusOn then focusHere()
end sub

sub focusHere()
    if m.row = 0 then m.chips[m.chip].setFocus(true) else m.grid.setFocus(true)
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if not m.top.focusOn then return false
    if m.row = 0
        if key = "down"
            m.row = 1 : focusHere()
            return true
        else if key = "right"
            if m.chip < m.chips.Count() - 1
                m.chip = m.chip + 1 : focusHere()
            end if
            return true
        else if key = "left"
            if m.chip = 0
                m.top.exitLeft = true
            else
                m.chip = m.chip - 1 : focusHere()
            end if
            return true
        end if
    else if key = "up" and m.grid.itemFocused < m.grid.numColumns
        m.row = 0 : focusHere()
        return true
    else if key = "left" and m.grid.itemFocused mod m.grid.numColumns = 0
        m.top.exitLeft = true
        return true
    end if
    return false
end function
