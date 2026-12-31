sub init()
    m.t = Theme()
    m.heading = m.top.FindNode("heading")
    m.empty = m.top.FindNode("empty")
    m.grid = m.top.FindNode("grid")

    m.heading.font = m.t.uScreen : m.heading.color = m.t.textPri
    m.heading.translation = [42, 66]
    m.heading.text = "Collections"

    m.empty.font = m.t.uBody : m.empty.color = m.t.textSec
    m.empty.translation = [42, 165] : m.empty.width = 1200 : m.empty.wrap = true
    m.grid.visible = false

    ' Two cards across the 1740 px content column, 36 between; two rows and
    ' the top of the next.
    m.grid.translation = [42, 165]
    m.grid.itemComponentName = "CollectionCard"
    m.grid.numColumns = 2
    m.grid.numRows = 3
    m.grid.itemSize = [852, 324]
    m.grid.itemSpacing = [36, 24]
    ' The CARD rings itself (§13.3); the grid's own bitmap would be a second,
    ' concentric one.
    m.grid.focusBitmapUri = "pkg:/images/focus_none.9.png"
    m.grid.focusFootprintBitmapUri = "pkg:/images/focus_none.9.png"
    m.grid.drawFocusFeedbackOnTop = false
    ' Floating, the third row was lit with its words below the screen (§4.3).
    m.grid.vertFocusAnimationStyle = "fixedFocus"
    m.grid.ObserveField("itemSelected", "onSelected")
end sub

sub waiting(down as Boolean)
    m.grid.visible = false
    m.empty.visible = true
    if down then m.empty.text = AWUnreachable() else m.empty.text = "Loading collections…"
end sub

sub showCards(root as Object, total as Integer)
    m.grid.content = root
    m.grid.visible = (total > 0)
    m.empty.visible = (total = 0)
    m.empty.text = "Collections could not be loaded. Try again later."
end sub

sub onSelected()
    if m.grid.content = invalid then return
    it = m.grid.content.GetChild(m.grid.itemSelected)
    if it = invalid then return
    ' Title first: the Scene reads it when `chosen` fires.
    m.top.chosenTitle = it.title
    m.top.chosen = it.id
end sub

sub onFocusOn()
    if not m.top.focusOn then return
    if m.grid.visible
        m.grid.setFocus(true)
    else
        m.top.setFocus(true)
    end if
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if not m.top.focusOn then return false
    if key = "left"
        if m.grid.itemFocused mod m.grid.numColumns = 0
            m.top.exitLeft = true
            return true
        end if
    end if
    return false
end function
