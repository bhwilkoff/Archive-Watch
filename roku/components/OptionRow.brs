sub init()
    m.t = Theme()
    m.pill = m.top.FindNode("pill")
    m.label = m.top.FindNode("label")
    ' A pill pre-rendered at the row's size: a plain Poster keeps a 9-patch's
    ' guide pixels (§13.3), and OS 9.1 stretches one as a flat bitmap anyway.
    ' Loaded synchronously: 3 KB, and the first row focused after the panel
    ' opens otherwise lit its text before its pill had arrived (XD, 2026-09-17).
    m.pill.loadSync = true
    m.pill.uri = "pkg:/images/pill_focus_822x60.png"
    m.pill.width = 822 : m.pill.height = 60
    m.pill.opacity = 0
    ' Text inset from the end cap, the button rule (§13.5): 30 px, the same
    ' inset the action tiles use; vertically centred in the pill.
    m.label.translation = [30, 0]
    m.label.width = 762 : m.label.height = 60
    m.label.vertAlign = "center"
    m.label.font = m.t.uItem
    m.label.color = m.t.textPri
    m.label.maxLines = 1 : m.label.ellipsizeOnBoundary = true
    ' A filter's value, or how many titles a choice gives, at the right.
    m.value = m.top.FindNode("value")
    m.value.translation = [402, 0]
    m.value.width = 390 : m.value.height = 60
    m.value.horizAlign = "right" : m.value.vertAlign = "center"
    m.value.font = m.t.uMeta
    m.value.color = m.t.textSec
    m.value.maxLines = 1 : m.value.ellipsizeOnBoundary = true
    m.quiet = m.t.textSec
    m.check = m.top.FindNode("check")
    m.check.uri = "pkg:/images/check.png"
    m.check.width = 27 : m.check.height = 27
    m.check.translation = [27, 16]
    m.check.visible = false
    ' Only now may an observer draw (see PosterTile).
    m.ready = true
    if m.top.itemContent <> invalid then onContent()
    onFocus()
end sub

sub onContent()
    if m.ready <> true then return
    c = m.top.itemContent
    if c = invalid then return
    m.label.text = c.title
    marks = false
    if c.HasField("awMarks")
        marks = c.awMarks
        m.value.text = c.awValue
        m.check.visible = c.awOn
        ' A filter that is set reads brighter than one that is not.
        if marks or c.awValue = "Any" then m.quiet = m.t.textSec else m.quiet = m.t.textPri
    end if
    if marks then m.label.translation = [69, 0] else m.label.translation = [30, 0]
    x = m.label.translation[0]
    room = 792 - x
    if m.value.text <> "" then room = room - AWTextWidth(m.top, m.t.uMeta, m.value.text) - 24
    m.label.width = room
    onFocus()
end sub

sub onFocus()
    if m.ready <> true then return
    lit = (m.top.focusPercent > 0.5 and m.top.listHasFocus)
    if lit
        m.pill.opacity = 1
        m.label.color = m.t.canvas
        m.value.color = m.t.canvas
        m.check.blendColor = m.t.canvas
    else
        m.pill.opacity = 0
        m.label.color = m.t.textPri
        m.value.color = m.quiet
        m.check.blendColor = m.t.textPri
    end if
end sub
