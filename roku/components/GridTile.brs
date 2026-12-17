sub init()
    m.t = Theme()
    m.frame = AWFrameBuild(m.top.FindNode("frame"))
    m.focused = false
    m.plate = m.top.FindNode("plate")
    m.plate.color = "0x121215FF"
    m.art = m.top.FindNode("art")
    m.caption = m.top.FindNode("caption")
    m.caption.font = m.t.uMeta
    m.caption.color = m.t.textPri
    ' F10 — "titles should always show and never abbreviate": two full lines,
    ' visible at rest, no ellipsis. The cell reserves the height (BrowseScreen).
    m.caption.width = 210
    m.caption.maxLines = 3
    m.caption.ellipsizeOnBoundary = false
    m.caption.wrap = true
    m.caption.lineSpacing = 2
    m.art.ObserveField("loadStatus", "onArtLoaded")
    m.tileRule = m.top.FindNode("tileRule")
    m.tileLabel = m.top.FindNode("tileLabel")
    m.tileLabel.font = m.t.uItem
    m.tileLabel.color = m.t.textPri
    m.tileLabel.wrap = true
    m.tileLabel.maxLines = 5
    m.tileLabel.lineSpacing = 2
    setSize(192, 288)
    onFocusChanged()
    if m.top.itemContent <> invalid then onContent()
end sub

sub onArtLoaded()
    ready = (m.art.loadStatus = "ready")
    m.plate.visible = not ready
    ' The card is a PLACEHOLDER: once the picture is up it goes, or the title
    ' reads straight across the artwork.
    m.tileLabel.visible = not ready
    m.tileRule.visible = not ready
    AWFramePlace(m.frame, m.art, m.focused)
end sub

sub setSize(w as Integer, h as Integer)
    m.plate.width = w : m.plate.height = h
    m.art.width = w : m.art.height = h
    m.art.loadDisplayMode = "scaleToFit"   ' Decision 097 — never reshape art
    ' Decode at the FOCUSED size (210x315) whatever the current display size,
    ' so the bitmap is bounded and focus never triggers a re-decode. See
    ' PosterTile for the measurement this came from.
    m.art.loadWidth = 210
    m.art.loadHeight = 315
    ' Under the FOCUSED height always, so a row's titles stand on one line.
    m.caption.translation = [0, 321]
    m.tileRule.translation = [18, 30]
    m.tileRule.width = 60 : m.tileRule.height = 6
    m.tileLabel.translation = [18, 54]
    m.tileLabel.width = w - 36
end sub

sub onContent()
    c = m.top.itemContent
    if c = invalid then return
    ' itemContent can arrive before init() has found the nodes (1.0.77,
    ' GridTile.brs(60)); init() replays it at its end.
    if m.plate = invalid or m.art = invalid or m.caption = invalid or m.tileLabel = invalid then return
    m.plate.visible = true
    m.plate.color = "0x1C1C22FF"
    ' Clear FIRST: a recycled tile keeps the previous film's bitmap until the
    ' new one lands, so the card is what shows in between.
    m.art.uri = ""
    kind = ""
    if c.HasField("awType") then kind = fmt(c.awType)
    if kind = "" then kind = "feature-film"
    m.tileRule.color = AccentFor(kind)
    m.tileRule.visible = true
    m.tileLabel.text = c.title
    m.tileLabel.visible = true
    if c.HDPOSTERURL <> invalid and c.HDPOSTERURL <> "" then m.art.uri = c.HDPOSTERURL
    m.caption.text = c.title
    ' F10 — the XML starts the caption hidden and only the focus handler showed
    ' it, so a grid at rest had NO titles at all.
    m.caption.visible = true
end sub

sub onFocusChanged()
    ' Before init() the nodes do not exist (1.0.75: GridTile.brs(40), setSize
    ' on an invalid plate). init() calls this once at its end.
    if m.t = invalid or m.plate = invalid then return
    ' §13.3 — one lit thing at a time. A tile that stays ringed after focus
    ' moves to the chips above it is a second lit thing; MarkupGrid keeps
    ' itemHasFocus on the last item, so the grid's OWN focus must gate it.
    f = m.top.itemHasFocus and m.top.gridHasFocus
    m.focused = f
    if f then setSize(210, 315) else setSize(192, 288)
    m.caption.visible = true
    m.caption.color = iif(f, m.t.textPri, m.t.textSec)
    AWFramePlace(m.frame, m.art, f)
end sub
