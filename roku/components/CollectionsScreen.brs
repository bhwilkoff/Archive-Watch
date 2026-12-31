' Cartoon Mode: a row for each character and theme, and one button that plays them
' all (tvOS KidsModeView).
sub init()
    m.t = Theme()
    m.heading = m.top.FindNode("heading")
    m.empty = m.top.FindNode("empty")
    m.rows = m.top.FindNode("rows")

    m.heading.font = m.t.uScreen : m.heading.color = m.t.textPri
    m.heading.translation = [42, 66]
    m.heading.text = "Cartoon Mode"

    m.play = m.top.FindNode("play")
    m.play.translation = [42, 144]
    m.pill = AWPillBuild(m.play)
    m.playLabel = m.play.CreateChild("Label")
    m.playLabel.font = m.t.uRow : m.playLabel.color = m.t.textPri
    m.playLabel.text = "Play All"
    m.play.visible = false
    m.zone = 0       ' 0 = Play All, 1 = the rows

    m.empty.font = m.t.uBody : m.empty.color = m.t.textSec
    m.empty.translation = [42, 165] : m.empty.width = 1200 : m.empty.wrap = true

    m.rows.translation = [42, 240]
    m.rows.itemComponentName = "PosterTile"
    m.rows.numRows = 2
    m.rows.rowFocusAnimationStyle = "floatingFocus"
    m.rows.vertFocusAnimationStyle = "fixedFocus"
    m.rows.itemSize = [1740, m.t.posterFH + 232]
    m.rows.rowItemSize = [[m.t.posterFW, m.t.posterFH]]
    m.rows.rowItemSpacing = [[m.t.gutter, 0]]
    m.rows.rowSpacings = [24]
    m.rows.rowLabelOffset = [[0, 12]]
    m.rows.showRowLabel = [true]
    m.rows.rowLabelFont = m.t.uRow
    m.rows.rowLabelColor = m.t.textPri
    ' The TILE draws the ring, around the art. Without an explicit bitmap the
    ' list falls back to its own grey box at CELL size — the very thing the
    ' owner reported as "much bigger than the poster".
    m.rows.focusBitmapUri = "pkg:/images/focus_none.9.png"
    m.rows.focusFootprintBitmapUri = "pkg:/images/focus_none.9.png"
    m.rows.drawFocusFeedbackOnTop = false
    m.rows.ObserveField("rowItemSelected", "onSelected")
end sub

sub waiting(down as Boolean)
    if m.rows.visible and m.rows.content <> invalid
        if m.rows.content.GetChildCount() > 0 then return
    end if
    m.rows.visible = false
    m.play.visible = false
    m.empty.visible = true
    if down then m.empty.text = AWUnreachable() else m.empty.text = "Loading cartoons…"
end sub

sub showResults(root as Object, total as Integer)
    m.rows.content = root
    m.rows.visible = (total > 0)
    m.play.visible = (total > 0)
    m.empty.visible = (total = 0)
    if total = 0 then m.empty.text = "Cartoons could not be loaded. Try again later."
    paintPlay()
end sub

sub paintPlay()
    tw = Int(m.playLabel.boundingRect().width)
    if tw <= 0 then tw = 120
    w = Int((tw + 72) / 3) * 3
    AWPillLayout(m.pill, 0, 0, w)
    m.playLabel.translation = [Int((w - tw) / 2), 12]
    if m.zone = 0 and m.top.focusOn then AWPillStyle(m.pill, "marquee") else AWPillStyle(m.pill, "outline")
end sub

sub onSelected()
    idx = m.rows.rowItemSelected
    if m.rows.content = invalid then return
    row = m.rows.content.GetChild(idx[0])
    if row = invalid then return
    it = row.GetChild(idx[1])
    if it <> invalid then m.top.chosen = it.id
end sub

' With no rows the Group itself takes focus, so Back and Left still reach this
' screen and not the one underneath.
sub onFocusOn()
    if m.top.focusOn
        if m.rows.visible and m.zone = 1 then m.rows.setFocus(true) else m.top.setFocus(true)
    end if
    paintPlay()
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if not m.top.focusOn then return false
    at = m.rows.rowItemFocused
    if m.zone = 0
        if key = "left"
            m.top.exitLeft = true
            return true
        else if key = "down" and m.rows.visible
            m.zone = 1
            onFocusOn()
            return true
        else if key = "OK" and m.play.visible
            m.top.playAll = true
            return true
        end if
    else if key = "up"
        m.zone = 0
        onFocusOn()
        return true
    else if key = "left"
        if at <> invalid and at.Count() > 1 and at[1] = 0
            m.top.exitLeft = true
            return true
        end if
    end if
    return false
end function
