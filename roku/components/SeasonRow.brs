sub init()
    m.t = Theme()
    m.pill = AWPillBuild(m.top.FindNode("holder"))
    AWPillLayout(m.pill, 0, 0, 282)
    m.label = m.top.FindNode("label")
    m.label.font = m.t.uItem
    m.label.translation = [30, 0] : m.label.width = 222 : m.label.height = 60
    m.label.vertAlign = "center" : m.label.maxLines = 1
    ' Only now may an observer draw (see PosterTile).
    m.ready = true
    if m.top.itemContent <> invalid then onContent()
    onFocus()
end sub

sub onContent()
    if m.ready <> true or m.top.itemContent = invalid then return
    m.label.text = m.top.itemContent.title
end sub

' Solid while the list has focus; a quiet pill on the season being shown after it
' has moved to the episodes.
sub onFocus()
    if m.ready <> true then return
    here = (m.top.focusPercent > 0.5)
    AWPillVisible(m.pill, here)
    if here and m.top.listHasFocus
        AWPillStyle(m.pill, "focus")
        m.label.color = m.t.canvas
    else
        AWPillStyle(m.pill, "rest")
        m.label.color = m.t.textPri
    end if
end sub
