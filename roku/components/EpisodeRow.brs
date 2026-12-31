sub init()
    m.t = Theme()
    m.card = m.top.FindNode("card")
    m.cardText = m.top.FindNode("cardText")
    m.still = m.top.FindNode("still")
    m.num = m.top.FindNode("num")
    m.title = m.top.FindNode("title")
    m.blurb = m.top.FindNode("blurb")
    m.bar = m.top.FindNode("bar")

    ' 16:9 still, never reshaped (Decision 097 applies to episode art too).
    m.still.width = 208 : m.still.height = 117
    m.still.translation = [12, 12]
    m.still.loadDisplayMode = "scaleToFit"
    m.stillFrame = AWFrameBuild(m.top.FindNode("stillFrame"))
    m.still.ObserveField("loadStatus", "onStillLoaded")

    m.card.translation = [12, 12]
    m.card.width = 208 : m.card.height = 117
    m.card.color = "0x1C1C22FF"
    m.cardText.translation = [12, 30]
    m.cardText.width = 208 : m.cardText.height = 80
    m.cardText.horizAlign = "center" : m.cardText.vertAlign = "center"
    m.cardText.font = m.t.uScreen
    m.cardText.color = "0x54545EFF"

    m.num.font = m.t.uMeta : m.num.color = m.t.textSec
    m.num.translation = [240, 12]

    ' The copy must END INSIDE the row, or the LIST clips it before the
    ' label's own ellipsis can run and a blurb stops mid-word ("drowning in
    ' t"). The row is 1020 wide, the copy starts at 240, and 30 px of right
    ' padding keeps the text off the focus ring: 1020 - 240 - 30 = 750.
    m.title.font = m.t.uBody : m.title.color = m.t.textPri
    m.title.translation = [240, 42] : m.title.width = 750
    m.title.maxLines = 1 : m.title.ellipsizeOnBoundary = true

    m.blurb.font = m.t.uMeta : m.blurb.color = m.t.textSec
    m.blurb.translation = [240, 84] : m.blurb.width = 750
    m.blurb.maxLines = 1 : m.blurb.ellipsizeOnBoundary = true

    ' Resume progress for THIS episode — the shelf-level answer to "where was I"
    ' that a series with 39 episodes needs more than a film does.
    ' Clear of the blurb's descenders — at 132 it read as an underline of the
    ' text above it rather than as progress.
    m.bar.translation = [240, 126] : m.bar.height = 5 : m.bar.color = m.t.marquee
    m.edge = m.top.FindNode("edge")
    m.edge.width = 1020 : m.edge.height = 141
    m.rowFrame = AWFrameBuild(m.top.FindNode("rowFrame"))
    ' Only now may an observer draw (see PosterTile).
    m.ready = true
    if m.top.itemContent <> invalid then onContent()
    onFocus()
end sub

sub onStillLoaded()
    if m.still.loadStatus <> "ready" then return
    AWSeatArt(m.still, 12, 12, 208, 117, "left")
    AWFramePlace(m.stillFrame, m.still, false)
end sub

sub onContent()
    if m.ready <> true then return
    c = m.top.itemContent
    if c = invalid then return
    art = fmt(c.HDPOSTERURL)
    m.still.uri = art
    ' Most spines here publish no episode stills. Rather than leave a hole,
    ' the card carries the episode number — and where the spine was never
    ' anchored and has no number either, the first letters of the episode
    ' name, which is the same title-card idiom the poster tiles use.
    m.card.visible = (art = "")
    m.cardText.visible = (art = "")
    if art = ""
        ' A monogram, not the title. The card sat LEFT of the title label, so
        ' rendering the (uppercased, width-truncated) title inside it —
        ' "BLACK HA..." beside "Black Hand" — said the same thing twice and
        ' the truncation read as broken. One clean initial is a placeholder,
        ' not a duplicate; the episode number already sits in `num`.
        t = fmt(c.title)
        if t <> "" then m.cardText.text = UCase(Left(t, 1)) else m.cardText.text = ""
    end if
    m.num.text = c.SHORTDESCRIPTIONLINE1
    m.title.text = c.title
    m.blurb.text = c.SHORTDESCRIPTIONLINE2
    posn = awGetProgress(c.id)
    dur = awGetDuration(c.id)
    if posn > 0 and dur > 0
        m.bar.visible = true
        w = Int(720 * posn / dur)
        if w < 6 then w = 6
        if w > 720 then w = 720
        m.bar.width = w
    else
        m.bar.visible = false
    end if
end sub

' The row draws its own ring, at its own size (§13.3): the list's reached into the
' row below.
sub onFocus()
    if m.ready <> true then return
    lit = (m.top.focusPercent > 0.5 and m.top.listHasFocus)
    ' The legacy tier draws no rings (AWFrameBuild), so there the row lights.
    if AWIsLegacy()
        m.edge.color = "0x2A2A34FF"
        m.edge.visible = lit
    end if
    AWFramePlace(m.rowFrame, m.edge, lit)
    for each c in m.rowFrame.corners
        c.visible = false
    end for
end sub
