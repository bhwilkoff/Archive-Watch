sub init()
    m.t = Theme()
    m.dim = m.top.FindNode("dim")
    m.plate = m.top.FindNode("plate")
    m.title = m.top.FindNode("title")
    m.rowsG = m.top.FindNode("rows")
    m.note = m.top.FindNode("note")

    m.dim.width = 1920 : m.dim.height = 1080 : m.dim.color = "0x000000BB"

    ' The same panel and rows as every other list (OptionsList).
    pw = 906
    px = 1920 - pw
    m.plate.translation = [px, 0]
    m.plate.width = pw : m.plate.height = 1080
    m.plate.color = "0x121216FF"

    m.title.font = m.t.uScreen : m.title.color = m.t.textPri
    m.title.translation = [px + 42, 78]
    m.title.text = "Settings"

    m.rowsG.translation = [px + 42, 186]
    m.rowsG.itemComponentName = "OptionRow"
    m.rowsG.itemSize = [822, 60]
    m.rowsG.itemSpacing = [0, 24]
    m.rowsG.numRows = 5
    m.rowsG.drawFocusFeedback = false
    m.rowsG.vertFocusAnimationStyle = "floatingFocus"
    m.rowsG.ObserveField("itemSelected", "onRow")

    m.note.font = m.t.uMeta : m.note.color = m.t.textSec
    m.note.translation = [px + 72, 636]
    m.note.width = pw - 144 : m.note.wrap = true
    m.note.text = "This product uses the TMDB API but is not endorsed or certified by TMDB." + Chr(10) + Chr(10) + "Metadata: TMDb, OMDb, TheTVDB, Wikidata, Wikimedia Commons, Library of Congress. Films: archive.org." + Chr(10) + Chr(10) + "Type: Fraunces and Inter, SIL Open Font License 1.1." + Chr(10) + Chr(10) + "Archive Watch is free. The Internet Archive is not — support it at archive.org/donate."

    m.defs = [
        { id: "hidewatched", label: "Hide watched titles", dflt: false },
        { id: "autoplay", label: "Autoplay next episode", dflt: true },
        { id: "breaks",   label: "Commercial breaks on Channels", dflt: true },
        { id: "clearcw",  label: "Clear Continue Watching" },
        { id: "close",    label: "Done" }
    ]
    m.idx = 0
end sub

sub open()
    m.top.visible = true
    m.idx = 0
    paint()
    m.rowsG.jumpToItem = 0
    m.rowsG.setFocus(true)
    print "AWFOCUS options"
end sub

sub paint()
    ' No mature-content switch: the list this reads is built without mature titles
    ' (Decision 105), so it would turn on nothing.
    root = CreateObject("roSGNode", "ContentNode")
    for each d in m.defs
        n = root.CreateChild("ContentNode")
        n.title = d.label
        v = ""
        if d.dflt <> invalid
            if awGetSetting(d.id, d.dflt) then v = "On" else v = "Off"
        end if
        n.AddFields({ awValue: v, awOn: false, awMarks: false })
    end for
    at = m.idx
    m.rowsG.content = root
    m.rowsG.jumpToItem = at
end sub

sub onRow()
    m.idx = m.rowsG.itemSelected
    d = m.defs[m.idx]
    if d.id = "close"
        closePanel()
    else if d.id = "clearcw"
        awClearProgress()
        m.rowsG.content.GetChild(m.idx).title = "Continue Watching cleared"
        m.top.changed = "progress"
    else
        awSetSetting(d.id, not awGetSetting(d.id, d.dflt))
        paint()
        m.top.changed = d.id
    end if
end sub

sub closePanel()
    m.top.visible = false
    m.top.closed = true
end sub

sub onFocusOn()
    if m.top.focusOn and m.top.visible then m.rowsG.setFocus(true)
end sub

' Up/Down walk the rows; `*` and Back both close, which is what every Roku
' overlay does and therefore what the viewer already expects.
function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if not m.top.visible then return false
    if key = "back" or key = "options" or key = "left"
        closePanel()
        return true
    end if
    return false
end function
