sub init()
    m.t = Theme()
    m.w = 852 : m.h = 324
    m.plate = m.top.FindNode("plate")
    m.plate.width = m.w : m.plate.height = m.h
    m.plate.color = "0x1C1C22FF"

    ' Three posters side by side, each a third of the card, crop-filled: a
    ' composite is a MONTAGE, the one place the tvOS app itself crops a
    ' poster (CollectionCard.posterStack uses .fill). The middle one leads.
    m.posters = []
    third = 284
    for i = 0 to 2
        p = m.top.FindNode("p" + fmt(i))
        p.translation = [i * third, 0]
        p.width = third : p.height = m.h
        p.loadDisplayMode = "scaleToZoom"
        p.loadWidth = third : p.loadHeight = m.h
        if i = 1 then p.opacity = 1.0 else p.opacity = 0.75
        m.posters.Push(p)
    end for

    ' The §13.3 gradient over the montage so the copy sits on darkness.
    m.fade = m.top.FindNode("fade")
    m.fade.uri = "pkg:/images/hero_scrim_v.png"
    m.fade.width = m.w : m.fade.height = m.h
    m.fade.loadDisplayMode = "scaleToFill"
    ' Twice: the copy is four lines now, and its first sat on bright posters.
    m.fade2 = m.top.FindNode("fade2")
    m.fade2.uri = m.fade.uri
    m.fade2.translation = [0, 60]
    m.fade2.width = m.w : m.fade2.height = m.h - 60
    m.fade2.loadDisplayMode = "scaleToFill"

    m.rule = m.top.FindNode("rule")
    m.rule.translation = [30, 174] : m.rule.width = 48 : m.rule.height = 6

    m.count = m.top.FindNode("count")
    m.count.font = m.t.uMeta : m.count.color = m.t.textPri
    m.count.translation = [90, 165]

    m.title = m.top.FindNode("title")
    m.title.font = m.t.uScreen : m.title.color = m.t.textPri
    m.title.translation = [30, 192] : m.title.width = m.w - 60
    m.title.maxLines = 1 : m.title.ellipsizeOnBoundary = true

    m.blurb = m.top.FindNode("blurb")
    m.blurb.font = m.t.uBody : m.blurb.color = m.t.textSec
    m.blurb.translation = [30, 249] : m.blurb.width = m.w - 60
    m.blurb.wrap = true : m.blurb.maxLines = 2 : m.blurb.lineSpacing = 0
    m.blurb.ellipsizeOnBoundary = true

    ' §13.3 / §13.4 — rounded, and the ring lights on focus.
    m.frame = AWFrameBuild(m.top.FindNode("frame"))
    AWFramePlace(m.frame, m.plate, false)
    ' itemContent can land before init() has found the nodes (the GridTile
    ' crash, 1.0.77); onContent refuses until then, so replay it here.
    if m.top.itemContent <> invalid then onContent()
    onFocus()
end sub

sub onContent()
    c = m.top.itemContent
    if c = invalid then return
    if m.title = invalid or m.posters = invalid or m.blurb = invalid or m.count = invalid then return
    m.title.text = c.title
    acc = m.t.marquee
    if c.awAccent <> invalid and c.awAccent <> "" then acc = c.awAccent
    m.rule.color = acc
    ' With no art at all the card carries its accent at ~20%, never a bare
    ' grey plate.
    m.plate.color = Left(acc, 8) + "33"
    if c.awBlurb <> invalid then m.blurb.text = c.awBlurb else m.blurb.text = ""
    n = 0
    if c.awCount <> invalid then n = c.awCount
    m.count.text = AWPlural(n, "title")
    arts = c.awPosters
    for i = 0 to 2
        p = m.posters[i]
        p.uri = ""
        if arts <> invalid and i < arts.Count()
            p.uri = fmt(arts[i])
            p.visible = true
        else
            p.visible = false
        end if
    end for
end sub

sub onFocus()
    if m.frame = invalid or m.plate = invalid then return
    lit = (m.top.focusPercent > 0.5)
    ' No rings on the legacy tier (AWFrameBuild): the others stand back instead.
    if AWIsLegacy()
        if lit then m.top.opacity = 1.0 else m.top.opacity = 0.6
    end if
    AWFramePlace(m.frame, m.plate, lit)
end sub
