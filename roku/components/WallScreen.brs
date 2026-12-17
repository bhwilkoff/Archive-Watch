' The cover-art wall (tvOS-DESIGN §9.4). A cell only ever takes a poster that has
' already loaded, so none is empty; any press leaves.
sub init()
    m.t = Theme()
    m.ground = m.top.FindNode("ground")
    m.tilesG = m.top.FindNode("tiles")
    m.swap = m.top.FindNode("swap")

    ' Full-bleed, behind the rail as well: the wall IS the screen.
    m.ground.translation = [-84, 0]
    m.ground.width = 1920 : m.ground.height = 1080
    m.ground.color = "0x000000FF"

    cols = 9 : rows = 3
    tw = 195 : th = 294 : gap = 18
    m.tilesG.translation = [-84 + Int((1920 - cols * tw - (cols - 1) * gap) / 2), Int((1080 - rows * th - (rows - 1) * gap) / 2)]
    m.cells = []
    m.frames = []
    for r = 0 to rows - 1
        for c = 0 to cols - 1
            p = wallPoster(tw, th)
            p.translation = [c * (tw + gap), r * (th + gap)]
            p.ObserveField("loadStatus", "placeFrames")
            m.cells.Push(p)
        end for
    end for
    for i = 0 to m.cells.Count() - 1
        m.frames.Push(AWFrameBuild(m.tilesG))
    end for
    ' Three posters off the screen do the loading, at the cells' own size, so the
    ' cell finds the picture already decoded.
    m.loaders = []
    for i = 0 to 2
        p = wallPoster(tw, th)
        p.translation = [0, 2400]
        p.ObserveField("loadStatus", "onLoaded")
        m.loaders.Push(p)
    end for
    m.ready = []
    m.filled = 0
    m.pool = invalid
    m.cursor = 0
    m.swap.ObserveField("fire", "onSwap")
end sub

function wallPoster(w as Integer, h as Integer) as Object
    p = m.tilesG.CreateChild("Poster")
    p.width = w : p.height = h
    ' Decision 097: fitted, never cropped, even on a wall.
    p.loadDisplayMode = "scaleToFit"
    p.loadWidth = w : p.loadHeight = h
    return p
end function

sub showWall(items as Object)
    if items = invalid or items.GetChildCount() = 0 then return
    m.pool = items
    m.cursor = 0
    m.filled = 0
    m.ready = []
    for each p in m.cells
        p.uri = ""
    end for
    for each p in m.loaders
        loadNext(p)
    end for
    m.swap.control = "start"
end sub

sub loadNext(p as Object)
    if m.pool = invalid then return
    p.uri = m.pool.GetChild(m.cursor).HDPOSTERURL
    m.cursor = (m.cursor + 1) mod m.pool.GetChildCount()
end sub

' The first pictures fill the wall as they arrive; after that three wait their turn.
sub onLoaded(event as Object)
    p = event.getRoSGNode()
    st = event.GetData()
    if st = "failed"
        loadNext(p)
    else if st = "ready"
        if m.filled < m.cells.Count()
            m.cells[m.filled].uri = p.uri
            m.filled = m.filled + 1
            loadNext(p)
        else
            m.ready.Push(p)
        end if
    end if
end sub

' Three every four seconds: the whole wall at once reads as a page change.
sub onSwap()
    waiting = m.ready
    m.ready = []
    for each p in waiting
        m.cells[Rnd(m.cells.Count()) - 1].uri = p.uri
        loadNext(p)
    end for
end sub

sub onFocusOn()
    if m.top.focusOn
        m.top.setFocus(true)
        m.swap.control = "start"
    else
        m.swap.control = "stop"
    end if
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press or not m.top.focusOn then return false
    m.swap.control = "stop"
    m.top.exit = true
    return true
end function

sub placeFrames()
    for i = 0 to m.frames.Count() - 1
        AWFramePlace(m.frames[i], m.cells[i], false)
    end for
end sub
