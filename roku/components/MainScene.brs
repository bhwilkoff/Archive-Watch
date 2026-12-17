sub init()
    m.t = Theme()
    m.rail = m.top.FindNode("rail")
    m.content = m.top.FindNode("content")
    m.loading = m.top.FindNode("loading")

    ' A Label's `font` takes a URI STRING. Assigning a Font NODE that carries
    ' a font: system URI renders NOTHING — no error, no warning, an empty
    ' screen with a healthy console. Proven by a three-way experiment on the
    ' device in tick 2 and the reason half this shell was invisible.

    m.loading.font = m.t.uBody : m.loading.color = m.t.textSec
    ' Clear of the EXPANDED rail, not the collapsed one. The rail holds focus
    ' at launch — something must — so it is 288 wide exactly when this text is
    ' on screen, and at railW + readX the words sat underneath it.
    m.loading.translation = [m.t.railExpandedW + m.t.readX, 480]
    m.loading.text = "Loading the archive…"

    ' The home screen lives in the content column, right of the rail.
    m.home = m.content.CreateChild("HomeScreen")
    m.home.translation = [m.t.railW, 0]
    m.home.ObserveField("exitLeft", "focusRail")
    m.home.ObserveField("chosen", "onChosen")

    m.overlay = m.top.FindNode("overlay")
    m.route = "home"
    m.pendingDeepLink = ""
    m.pendingDetailID = ""
    m.queuedDeepLink = ""
    m.pendingEpisode = invalid
    m.episodeQueue = invalid
    m.pendingMarathon = false
    m.lineup = invalid
    m.chQueue = invalid
    m.userItems = invalid
    m.idLineup = invalid
    m.moreMode = "detail"
    m.autoPlay = false
    m.browseFrom = "home"
    m.cameFromSeries = "home"
    m.cardsBuilt = false
    ' What each outstanding service query was FOR, by queryId. The results
    ' carry the id they answer (awQid, on the node), so a reply is routed by what was
    ' asked rather than by whichever pending flag happens to be set.
    m.qKinds = {}
    ' Where Detail was opened from (Back from Detail), kept apart from
    ' cameFrom (Back from the PLAYER), which a film started on Detail sets to
    ' "detail".
    m.detailFrom = "home"
    m.cameFrom = "home"
    m.wantDetailID = ""
    m.pendingNotice = ""

    m.rail.ObserveField("selected", "onRailSelected")

    m.svc = CreateObject("roSGNode", "CatalogService")
    m.svc.ObserveField("results", "onQueryResults")
    m.svc.ObserveField("lookupResult", "onLookup")
    m.svc.ObserveField("resolvedResult", "onUserItemsResolved")
    m.svc.ObserveField("ready", "onSvcReady")
    m.svc.ObserveField("loadError", "onSvcError")
    m.loadedAt = now()
    m.lastTick = m.loadedAt
    m.ageTick = m.top.FindNode("ageTick")
    m.ageTick.ObserveField("fire", "onAge")
    m.ageTick.control = "start"
    ' NOT STARTED YET. CatalogService downloads and parses the SAME 7 MB index
    ' HomeTask is already fetching, and on a single-core 600 MHz player the two
    ' parses fight for the only CPU there is during the exact window the screen
    ' says "Loading the archive…".
    '
    ' Measured on a Roku 2 XD, 2026-09-11: downloadMs 4,538 / parseMs 6,822 for
    ' 7,059,470 bytes — and "AWSVC ready" printed twice, because both tasks do
    ' the whole job. The parse costs MORE than the download, which is why
    ' trimming bytes alone would not have fixed this.
    '
    ' So it starts once Home has something on screen. Browse and Search need it;
    ' the first paint does not. Same shape as Decision 053 on Apple — first
    ' paint from what you already have, everything else after.

    startHomeTask()

    ' §1.4 / TV-DESIGN §3.1 — something is ALWAYS focused, or the remote does
    ' nothing at all and the viewer thinks the app has hung. Until content
    ' lands, the rail holds focus.
    focusRail()
    applyOverscanInset()
    watchMemory()
    print "AWROKU scene ready"
end sub

' Pull the whole interface inside what an old television actually shows.
'
' THE REPORT (owner, 2026-09-11, on the Roku 2 XD): "the app overscans
' pretty heavily (bleeds off of the screen)". Worth being precise about where
' that happens — NOT in our framebuffer. A screenshot of this channel on that
' box is a correct, complete 1920x1080 image; the TELEVISION then crops
' roughly 5% off every edge, which is ordinary behaviour for a panel of that
' era and is not something the device reports to us. `GetDisplaySafeArea()`
' is not in Roku's current ifDeviceInfo reference, so there is nothing to ask.
'
' What that 5% eats here is the worst possible thing: the nav rail lives at
' x = 0 and is 84 px wide, so on a 1920 design a 96 px crop swallows it
' whole. The viewer loses the app's primary navigation before they lose
' anything else.
'
' So the three content groups — everything except the full-bleed background,
' which SHOULD reach the edges — are scaled and translated inward together.
' Scaling rather than re-laying-out keeps every screen's coordinates intact:
' there is one number here, not a margin threaded through twenty components.
'
' APPLIED ONLY WHERE IT IS NEEDED. A modern 4K Roku on a modern panel does
' not overscan, and stealing 5% from those viewers to help one old box would
' be the wrong trade. The UI resolution is the available proxy: a device
' rendering our FHD layout at HD is the legacy tier. It is a PROXY, not a
' truth — a modern Roku on an old TV overscans too — which is why the real
' answer is a viewer-facing screen-adjust setting, and why this prints what
' it decided so the next person can check it against a real panel.
sub applyOverscanInset()
    if AWCan("edgeToEdge")
        print "AWSAFE no inset (modern tier — assumed no overscan)"
        return
    end if

    ' 3% a side. Broadcast title-safe is 5%, the conservative number for an
    ' unknown panel; 3% keeps the rail and the right-hand column clear on this
    ' TV without visibly shrinking the picture. Revisit against a panel, not a
    ' spreadsheet.
    insetX = 58
    insetY = 32

    sx = (1920.0 - 2 * insetX) / 1920.0
    sy = (1080.0 - 2 * insetY) / 1080.0
    for each id in ["content", "overlay", "rail"]
        n = m.top.FindNode(id)
        if n <> invalid
            n.translation = [insetX, insetY]
            n.scale = [sx, sy]
        end if
    end for
    print "AWSAFE inset "; insetX; ","; insetY; " scale "; sx; ","; sy
end sub

' Roku's memory-pressure signals. Static analysis warns when a channel uses
' none of them, and on this channel the warning is fair rather than a
' formality: a ~7 MB catalog index, hundreds of decoded posters and a video
' node is exactly the shape that gets killed on a low-memory box, and a
' channel that is killed shows the viewer nothing at all.
'
' The events are OBSERVED and reported; nothing is torn down in response. A
' memory warning is not a reason to interrupt somebody's film, and inventing
' a shed-the-caches path that has never been triggered on a real low-memory
' box would be worse than the warning it silences — it is exactly the kind of
' unexercised code that fails the first time it matters. The trace is what
' makes a future decision measurable.
sub watchMemory()
    ' TWO components, not one. `EnableLowGeneralMemoryEvent` is on
    ' roDeviceInfo; the channel-scoped four — EnableMemoryWarningEvent,
    ' GetMemoryLimitPercent, GetChannelMemoryLimit, GetChannelAvailableMemory
    ' — are on roAppMemoryMonitor. Calling the second set on roDeviceInfo
    ' compiles cleanly and dies at runtime with "Member function not found
    ' (&hf4)", which on this Scene meant the beacon below it never fired.
    ' EVERY call below needs firmware this channel deliberately does NOT
    ' require. GetChannelAvailableMemory is Roku OS 12.5+ and
    ' GetChannelMemoryLimit is 13.0+, and on the oldest players
    ' roAppMemoryMonitor does not exist at all — a Roku 2 XD (3050X) is
    ' capped at OS 9.1 and Roku stopped updating it years ago. There,
    ' CreateObject returns invalid and the first dot after it is a runtime
    ' error AT LAUNCH: the whole channel dies on exactly the cheap old box
    ' the manifest goes out of its way to keep supporting (see its
    ' rsg_version note). Roku 4 caps at 11.5 and Roku 2 (Tyler) at 11, so
    ' this was never only about one device.
    '
    ' This block is instrumentation, not a feature. It asks for a firmware
    ' where all of it exists, and says so when it does not.
    '
    ' WHAT IT MEASURED, once (Streaming Stick 4K, Roku OS 15.3.4, 2026-09-11,
    ' via a temporary per-focus sampler since pressure events never fire on a
    ' healthy box): at launch 3% of the channel limit with 332,524 KB
    ' available; after fourteen Downs and fourteen Rights across Home, 12% with
    ' 231,960 KB — **~98 MB consumed by browsing alone**. A Roku 2 XD has
    ' 256 MB for the ENTIRE system, so that is the number to beat before this
    ' channel could live on a legacy player, and `ui_resolutions=fhd` in the
    ' manifest is where most of it goes.
    '
    ' AFTER bounding the tile decode (build 00058), same device, same drive:
    ' peak 10% of the channel limit against 12% before. Modest, and smaller
    ' than the drop in oversized-texture warnings (17 -> 6) would suggest —
    ' many posters were already near tile size, and the decode is not the only
    ' thing allocating. ONE before/after pair, so treat it as a direction, not
    ' a coefficient: absolute availableKB is useless here because the system's
    ' free memory differs between launches (306,420 KB one run, 259,008 the
    ' next), which is why the percentage of the CHANNEL's own limit is the
    ' number quoted.
    ' EXISTENCE, not version. The first attempt gated this on
    ' `roDeviceInfo.GetOSVersion()` — and that method is ITSELF newer than
    ' Roku OS 9.1, so the guard meant to protect old players was the thing
    ' that killed the channel on one: "Member function not found (&hf4)" at
    ' the guard's own line. Only the device said so. Asking whether the
    ' COMPONENT exists needs no version API and cannot repeat the mistake.
    if not AWCan("memoryMonitor")
        print "AWMEM skipped: not available on this tier"
        return
    end if
    m.mem = CreateObject("roAppMemoryMonitor")
    if m.mem = invalid
        print "AWMEM skipped: no roAppMemoryMonitor on this firmware"
        return
    end if

    di = CreateObject("roDeviceInfo")
    m.memPort = CreateObject("roMessagePort")
    di.SetMessagePort(m.memPort)
    di.EnableLowGeneralMemoryEvent(true)
    m.mem.SetMessagePort(m.memPort)
    m.mem.EnableMemoryWarningEvent(true)
    ' GetChannelMemoryLimit answers an ASSOCIATIVE ARRAY whose keys are not
    ' what the docs imply — the first version printed "<Component:
    ' roAssociativeArray>" and the second printed "0MB", both of which look
    ' like readings and are not. It is still CALLED (the limit is the number a
    ' future decision would need), but only the two values that were measured
    ' true on the device are traced: 1% used, 210,108 KB available.
    m.memLimit = m.mem.GetChannelMemoryLimit()
    print "AWMEM used%="; m.mem.GetMemoryLimitPercent();
    print " availableKB="; m.mem.GetChannelAvailableMemory()
    m.top.ObserveField("focusedChild", "onMemoryTick")
end sub

' Polled from an event the Scene already receives rather than a timer, so an
' idle channel costs nothing.
sub onMemoryTick()
    if m.memPort = invalid then return
    msg = m.memPort.GetMessage()
    while msg <> invalid
        if type(msg) = "roDeviceInfoEvent"
            info = msg.GetInfo()
            if info <> invalid and info.Memory <> invalid
                print "AWMEM pressure: "; info.Memory
                if m.mem <> invalid then print "AWMEM available="; m.mem.GetChannelAvailableMemory()
            end if
        end if
        msg = m.memPort.GetMessage()
    end while
end sub

' A Roku left open behind a television that is off shows yesterday's Home and guide
' for as long as it is left. Reopening the channel always starts it afresh; this
' is for the one that was never closed. After six hours it fetches everything again,
' when nobody has pressed a key for ten minutes, or the moment someone is back:
' Roku's screen saver stops this clock (measured: ten minutes in, then one tick with
' the key that ended it), so a late tick means the viewer was away. Not on the legacy
' tier, where two catalogs do not fit in memory at once.
sub onAge()
    t = now()
    slept = (t - m.lastTick > 360)
    m.lastTick = t
    if t - m.loadedAt < 6 * 3600 or m.route = "player" or AWIsLegacy() then return
    if not slept and CreateObject("roDeviceInfo").TimeSinceLastKeypress() < 600 then return
    refreshAll()
end sub

sub refreshAll()
    print "AWAGE refreshing after "; now() - m.loadedAt; "s"
    m.loadedAt = now()
    m.refreshing = true
    startHomeTask()
    ' The guide: at once if it is on screen, at its next visit if not.
    if m.route = "channels"
        retryChannels()
    else
        m.chtask = invalid
    end if
end sub

function now() as Integer
    d = CreateObject("roDateTime")
    return d.AsSeconds()
end function

' A finished Task cannot be run twice, so a retry is a new one.
sub startHomeTask()
    if m.task <> invalid then m.task.UnobserveField("status")
    m.task = CreateObject("roSGNode", "HomeTask")
    m.task.ObserveField("status", "onStatus")
    m.task.control = "RUN"
end sub

' OK on Home (or choosing Home from the rail) after the index could not be
' fetched asks again. Until now the error line was the end of the session.
sub retryHome()
    print "AWROKU home retry"
    m.loading.text = "Loading the archive…"
    m.loading.visible = true
    startHomeTask()
end sub

function homeFailed() as Boolean
    if m.task = invalid then return false
    return (m.task.status = "error")
end function

sub onStatus()
    s = m.task.status
    print "AWROKU home status="; s
    if s = "ready"
        m.loading.visible = false
        ' Roku certification 3.2. Static analysis reports a MISSING
        ' AppLaunchComplete as an ERROR, not a warning, and it is the one
        ' finding that fails the submission outright.
        '
        ' Fired HERE and not in init(): the requirement is the moment the
        ' viewer can act, and until the catalog task reports "ready" the
        ' screen says "Loading the archive…" and no tile exists to press.
        ' Guarded because onStatus runs again on every later catalog swap and
        ' the beacon must be signalled exactly once per launch.
        if m.launchSignalled <> true
            m.launchSignalled = true
            m.top.signalBeacon("AppLaunchComplete")
            print "AWROKU AppLaunchComplete"
            ' Home is painted; the catalog service may now have the CPU.
            if m.svc <> invalid and m.svcStarted <> true
                m.svcStarted = true
                m.svc.control = "RUN"
                print "AWROKU catalog service started (after first paint)"
            end if
        end if
        m.home.rowsContent = filteredRows(m.task.rows)
        m.home.heroContent = m.task.hero
        if m.refreshing = true
            m.refreshing = false
            m.svc.reload = true
        end if
        ' Only claim focus if the viewer is still ON Home. A cold-start deep
        ' link opens Detail and can reach the PLAYER before the catalog
        ' finishes parsing, and this used to yank focus out of the running film
        ' the moment Home was ready.
        if m.route = "home" then focusContent()
        requestUserItems()
    else if s = "error" and m.refreshing = true
        ' What is on screen still works; ask again at a later tick.
        m.refreshing = false
        m.loadedAt = now() - 6 * 3600 + 900
    else if s = "error"
        m.loading.text = "Could not reach the archive. Check the network and try again."
    end if
end sub

sub focusRail()
    refocus(m.rail)
    m.home.focusOn = false
    m.rail.setFocus(true)
    print "AWFOCUS rail"
end sub

sub focusContent()
    if m.homeStale = true
        m.homeStale = false
        reapplyHomeFilter()
        requestUserItems()
    end if
    m.rail.focusOn = false
    refocus(m.home)
    m.home.setFocus(true)
    print "AWFOCUS content"
end sub

sub onRailSelected()
    onRailSelectedID(m.rail.selected)
end sub

sub onRailSelectedID(id as String)
    ' Whatever opened this surface, the rail says so (NavRail.syncID).
    if m.rail <> invalid then m.rail.syncID = id
    ' Navigating away from a playing film stops it. startDeepLink already does
    ' this for a content id; the rail path did not, so a `go:` link arriving
    ' mid-playback left the player running and every later key went to it.
    if m.route = "player" then closePlayer()
        print "AWROKU rail-select "; id
    if id = "home"
        ' Home is a SURFACE like any other, and choosing it from the rail has
        ' to clear whatever is painted over the content column. This closed
        ' Browse only, so picking Home from a Detail screen left Detail on
        ' screen and focused: the audit's own report came back `route=detail`
        ' and read every Home shelf as missing.
        hideAllSurfaces()
        m.content.visible = true
        if m.home <> invalid
            m.home.onScreen = true
            ' Choosing Home from the rail is the one time the TOP is right;
            ' Back into Home keeps the row the viewer left (F8).
            m.home.callFunc("resetTop")
        end if
        m.route = "home"
        focusContent()
        if homeFailed() then retryHome()
    else if id = "movies" or id = "tv"
        openBrowse(id)
    else if id = "search"
        openSearch()
    else if id = "library"
        openLibrary()
    else if id = "collections"
        openCollections()
    else if id = "channels"
        openChannels()
    else if id = "surprise"
        openSurprise()
    else
        ' A surface that does not exist yet SAYS so rather than swallowing the
        ' press — an inert rail item reads as a broken app.
        ' Every rail id IS implemented, so this is only reachable from a
        ' malformed harness deep link. It used to paint the LOADING label and
        ' leave it there — the message then bled through every later surface,
        ' drawn over the Detail synopsis. Say it to the console instead.
        print "AWROKU rail-select UNKNOWN id="; id
        closeBrowse()
        focusContent()
    end if
end sub

sub openBrowse(scope as String)
    m.browseFrom = "home"
    if m.browse = invalid
        m.browse = m.overlay.CreateChild("BrowseScreen")
        m.browse.translation = [m.t.railW, 0]
        m.browse.service = m.svc
        m.browse.ObserveField("chosen", "onBrowseChosen")
        m.browse.ObserveField("exitLeft", "focusRail")
        m.browse.ObserveField("pickChip", "onBrowsePickChip")
    end if
    hideAllSurfaces()
    m.browse.visible = true
    ' openScope, not `scope = `: writing the scope it already holds fires no
    ' onChange, so a tab left on a collection (chips hidden, the collection's
    ' members) reopened as that collection.
    m.browse.callFunc("openScope", scope)
    m.rail.focusOn = false
    ' Do NOT setFocus on the BrowseScreen Group here. Setting focusOn hands
    ' focus to a real Button inside it; taking it back to the Group afterwards
    ' is why every chip press was swallowed — the Button never saw an OK, so
    ' buttonSelected never fired and the screen looked inert while rendering
    ' perfectly.
    refocus(m.browse)
    m.route = "browse"
    print "AWFOCUS browse "; scope
end sub

sub closeBrowse()
    if m.browse <> invalid
        m.browse.visible = false
        m.browse.focusOn = false
    end if
    m.content.visible = true
    if m.home <> invalid then m.home.onScreen = true
end sub

' Hide-watched is applied HERE rather than in the task: the task's rows are the
' catalog and must stay whole, because the setting can change at any time and
' re-fetching 6 MB to honour a toggle would be absurd.
' Continue Watching LEADS Home when there is anything in it — the same place
' tvOS puts it, and for the same reason: the most likely thing a viewer wants
' is the film they did not finish. Built from the registry against the rows the
' task already holds, so it costs a lookup and no fetch.
' The viewer's OWN items, resolved against the whole index rather than against
' Home's shelves. Requested once per launch and refreshed whenever the registry
' changes under a surface that shows them.
' Library resolves against BOTH: the shelves it already has, and the viewer's
' own resolved items. Wrapping them in one node keeps LibraryScreen's lookup
' unchanged.
' The two places a saved id can be found, handed over as-is. No synthetic
' tree: cloning 26 shelves plus the resolved items into one node dropped all
' but three of them, and Library then showed its empty state while its own
' budget line said "2 in progress".
' Library's rows, built HERE where every source already lives: the registry,
' the resolved user items, and Home's shelves. The screen only draws them.
function libraryPayload() as Object
    root = CreateObject("roSGNode", "ContentNode")
    meta = []
    cw = awContinueWatching()
    favs = awFavorites()

    addCWRow(root, meta, cw)
    addLibRow(root, meta, "Favorites", favs, "")
    for each p in awPlaylists()
        addLibRow(root, meta, p.name, p.ids, p.id)
    end for
    watched = []
    for each r in awProgressRows()
        if awRowWatched(r) then watched.Push(r.id)
    end for
    ' Watched last: a record, not a recommendation, and it must not bury the
    ' playlists the viewer made.
    addLibRow(root, meta, "History", watched, "")

    ' "121 bytes of 32 KB used" was on this screen. That is the registry
    ' budget (§7.2) and it matters — but as a FULL state with a Remove
    ' affordance, not as a byte counter under the title. The line says what
    ' the viewer has.
    budget = ""
    if awStorageUsed() > 29000 then budget = "Library nearly full"
    ' The rows repaint again as user items resolve; a failure must outlast that.
    if m.libNotice <> invalid and m.libNotice <> "" then budget = m.libNotice
    return { rows: root, meta: meta, budget: budget }
end function

sub addLibRow(root as Object, meta as Object, title as String, ids as Object, plID as String)
    if ids.Count() = 0 then return
    items = []
    films = 0
    for each id in ids
        src = findAnywhere(fmt(id))
        if src <> invalid
            items.Push(src)
            if Left(fmt(id), 7) <> "series:" then films = films + 1
        end if
    end for
    if items.Count() = 0 then return
    row = root.CreateChild("ContentNode")
    row.title = title
    ' A playlist plays (iOS-DESIGN 4.3b, ROKU-DESIGN 6.9b): its verbs are the
    ' head of its own row, not a line in the `*` panel.
    if plID <> ""
        if films >= 1 then addListTile(row, "Play", "listplay:" + plID)
        if films >= 2 then addListTile(row, "Shuffle", "listshuffle:" + plID)
    end if
    for each src in items
        row.AppendChild(src.Clone(false))
    end for
    meta.Push(plID)
end sub

sub addListTile(row as Object, label as String, id as String)
    c = row.CreateChild("ContentNode")
    c.id = id
    c.title = label
end sub

' What a playlist's Play and Shuffle run through: the row as drawn, less the
' series cards, which have no file of their own for the lineup to resolve.
function playlistFilms(plID as String) as Object
    out = { ids: [], names: [] }
    for each p in awPlaylists()
        if p.id = plID
            for each x in p.ids
                a = fmt(x)
                if Left(a, 7) <> "series:"
                    src = findAnywhere(a)
                    if src <> invalid
                        out.ids.Push(a)
                        out.names.Push(fmt(src.title))
                    end if
                end if
            end for
        end if
    end for
    return out
end function

sub startPlaylist(plID as String, shuffled as Boolean)
    m.libNotice = ""
    f = playlistFilms(plID)
    if f.ids.Count() = 0 then return
    if shuffled
        ids = [] : names = []
        for each i in awShuffledOrder(f.ids.Count())
            ids.Push(f.ids[i])
            names.Push(f.names[i])
        end for
        print "AWLIST shuffle "; FormatJson(ids)
        startIDLineup(ids, "library", "playlist", names)
    else
        first = awFirstUnwatched(f.ids)
        print "AWLIST play from "; first; " of "; FormatJson(f.ids)
        startIDLineup(f.ids, "library", "playlist", f.names, first)
    end if
end sub

' Continue Watching in Library, built by the same rule as Home's row (cwItem):
' an episode is in no index row, so its card is its series'.
sub addCWRow(root as Object, meta as Object, cw as Object)
    if cw.Count() = 0 then return
    byId = knownItems()
    row = root.CreateChild("ContentNode")
    row.title = "Continue Watching"
    used = {}
    for each e in cw
        it = cwItem(e, byId)
        if it <> invalid
            if used[fmt(it.id)] = invalid
                used[fmt(it.id)] = true
                row.AppendChild(it)
            end if
        end if
    end for
    if row.GetChildCount() = 0
        root.RemoveChild(row)
        return
    end if
    meta.Push("")
end sub

' Every item this scene can name without asking the service: Home's shelves,
' then the viewer's own resolved items over them.
function knownItems() as Object
    byId = {}
    if m.task <> invalid and m.task.rows <> invalid
        rows = m.task.rows
        for i = 0 to rows.GetChildCount() - 1
            row = rows.GetChild(i)
            for j = 0 to row.GetChildCount() - 1
                it = row.GetChild(j)
                byId[it.id] = it
            end for
        end for
    end if
    if m.userItems <> invalid
        for i = 0 to m.userItems.GetChildCount() - 1
            it = m.userItems.GetChild(i)
            byId[it.id] = it
        end for
    end if
    return byId
end function

' One Continue Watching card. A film is its own card. An EPISODE is in no
' index row (build_web_details' gate excludes tv-episode), so it was simply
' missing from the row: its card is the SERIES card, titled with the episode
' the progress row remembered, and Select opens the series, where the
' episode's own resume bar is.
function cwItem(e as Object, byId as Object) as Object
    sp = invalid
    if e.owner <> invalid and e.owner <> "" then sp = byId["series:" + e.owner]
    src = byId[e.id]
    if src <> invalid
        it = src.Clone(false)
        ' An episode carries no artwork in the web index, so it borrows the
        ' spine's — the item stays the EPISODE, only the picture is borrowed.
        if it.HDPOSTERURL = "" and sp <> invalid
            if sp.HDPOSTERURL <> "" then it.HDPOSTERURL = sp.HDPOSTERURL
        end if
        return it
    end if
    if sp = invalid then return invalid
    it = sp.Clone(false)
    if e.title <> invalid and e.title <> ""
        it.SHORTDESCRIPTIONLINE1 = sp.title
        it.title = e.title
    end if
    return it
end function

' The viewer's own resolved items first — they cover the whole 26,965-row
' index — then Home's shelves.
function findAnywhere(id as String) as Object
    if m.userItems <> invalid
        for i = 0 to m.userItems.GetChildCount() - 1
            it = m.userItems.GetChild(i)
            if it.id = id then return it
        end for
    end if
    if m.task <> invalid and m.task.rows <> invalid
        rows = m.task.rows
        for i = 0 to rows.GetChildCount() - 1
            row = rows.GetChild(i)
            for j = 0 to row.GetChildCount() - 1
                it = row.GetChild(j)
                if it.id = id then return it
            end for
        end for
    end if
    return invalid
end function

sub requestUserItems()
    ids = []
    for each e in awContinueWatching()
        ids.Push(e.id)
        ' Resolve the SERIES too, so an episode with no poster of its own can
        ' borrow the spine's.
        if e.owner <> invalid and e.owner <> ""
            ids.Push("series:" + e.owner)
            print "AWCW owner "; e.id; " -> series:"; e.owner
        else
            print "AWCW no owner for "; e.id
        end if
    end for
    for each f in awFavorites()
        ids.Push(f)
    end for
    for each p in awPlaylists()
        for each a in p.ids
            ids.Push(a)
        end for
    end for
    ' Watched too: a finished film that sits on no Home shelf could never be
    ' drawn in Library's Watched row, because nothing resolved its id. Found
    ' when Party Play's "Remember this film" wrote a film there and the row
    ' stayed empty.
    for each w in awWatchedIds()
        ids.Push(w)
    end for
    if ids.Count() = 0 then return
    ' Its OWN field, never the query bag: a resolve coalesced with a search
    ' keystroke or a Browse submit was answered as that query, and Continue
    ' Watching never resolved.
    m.svc.resolveIds = ids
end sub

sub onUserItemsResolved()
    res = m.svc.resolvedResult
    if res = invalid then return
    m.userItems = res
    ' Home was painted before these arrived, so repaint it now that the row can
    ' actually be built.
    if m.task <> invalid and m.task.status = "ready"
        m.home.rowsContent = filteredRows(m.task.rows)
    end if
    if m.route = "library" and m.library <> invalid
        ' showRows, NOT "reload" — LibraryScreen has never had a `reload`, in
        ' its code or its interface, so this callFunc was a SILENT NO-OP and
        ' the repaint it exists for never once ran. The screen is a pure
        ' renderer (LibraryScreen §showRows), so the payload is rebuilt here
        ' now that m.userItems can actually resolve the saved ids.
        '
        ' What it looked like on the glass: a cold launch straight into Library
        ' drew "Nothing here yet" under a header that counted "2 in progress ·
        ' 1 playlist" — the ids were resolved (AWSVC resolveIds asked=12
        ' found=12) and nothing ever asked the screen to draw them again.
        m.library.callFunc("showRows", libraryPayload())
    end if
end sub

function withContinueWatching(rows as Object) as Object
    if rows = invalid then return rows
    cw = awContinueWatching()
    if cw.Count() = 0 then return rows
    ' Anything resolved from the full index wins: it is the same item, and it
    ' is present for films Home's shelves never name.
    byId = knownItems()
    out = CreateObject("roSGNode", "ContentNode")
    lead = out.CreateChild("ContentNode")
    lead.title = "Continue Watching"
    n = 0
    used = {}
    for each e in cw
        it = cwItem(e, byId)
        if it <> invalid
            ' Two episodes of one series are one series card.
            if used[fmt(it.id)] = invalid
                used[fmt(it.id)] = true
                lead.AppendChild(it)
                n = n + 1
            end if
        end if
    end for
    ' A row of one is still worth showing here: it is THE film they left.
    if n = 0
        out.RemoveChild(lead)
    end if
    ' The shelves below must not repeat what the lead row is already showing.
    ' HomeTask's dedup runs before this row exists, so Continue Watching was
    ' the one place a film could appear twice on Home — the owner saw
    ' Dishonored Lady in Continue Watching and again in Public-Domain Canon.
    ' Same rule as dedupeRows: the row that claims a film first keeps it, and
    ' Continue Watching is first by construction.
    inLead = {}
    for j = 0 to lead.GetChildCount() - 1
        inLead[fmt(lead.GetChild(j).id)] = true
    end for
    for i = 0 to rows.GetChildCount() - 1
        src = rows.GetChild(i)
        row = src.Clone(true)
        hit = false
        k = row.GetChildCount() - 1
        while k >= 0
            if inLead[fmt(row.GetChild(k).id)] <> invalid
                row.RemoveChildIndex(k)
                hit = true
            end if
            k = k - 1
        end while
        ' And a shelf culled below the floor is dropped, not shown short —
        ' the same re-check HomeTask makes after its own dedup. Navigation
        ' tile rows are doors, not shelves, and are never culled.
        isNav = false
        if row.GetChildCount() > 0 then isNav = (Left(fmt(row.GetChild(0).id), 7) = "browse:")
        if hit and not isNav and row.GetChildCount() < 7
            print "AWROWS thin after Continue Watching: "; row.title
        else
            out.AppendChild(row)
        end if
    end for
    return out
end function

function filteredRows(rows as Object) as Object
    if rows = invalid then return rows
    if not awGetSetting("hidewatched", false) then return withContinueWatching(rows)
    watched = awWatchedIds()
    if watched.Count() = 0 then return withContinueWatching(rows)
    out = CreateObject("roSGNode", "ContentNode")
    for i = 0 to rows.GetChildCount() - 1
        src = rows.GetChild(i)
        row = out.CreateChild("ContentNode")
        row.title = src.title
        kept = 0
        for j = 0 to src.GetChildCount() - 1
            it = src.GetChild(j)
            if not watched.DoesExist(it.id)
                row.AppendChild(it.Clone(false))
                kept = kept + 1
            end if
        end for
        ' A shelf emptied by the filter is removed, not shown as a bare label.
        if kept < 3 then out.RemoveChild(row)
    end for
    return withContinueWatching(out)
end function

sub reapplyHomeFilter()
    if m.task <> invalid and m.task.status = "ready"
        m.home.rowsContent = filteredRows(m.task.rows)
    end if
end sub

' The More button's menu. Built fresh each time because every entry depends on
' the CURRENT state of this film — a menu that offers "Mark as watched" for a
' film already watched is the same dead control in a new costume.
' Add-to-playlist, in two steps because Roku has no menu-with-inline-text:
' pick an existing list, or open the platform keyboard to name a new one.
' `*` in Library is contextual: it acts on the row the viewer is standing in.
' Roku reserves `*` for options, and the option a viewer wants here is about
' THIS playlist, not about the app.
' Roku has no place for a "create" form, and a KeyboardDialog per field would
' be four dialogs deep. Two option lists — a type, then an era — name the
' channel themselves: "Silent films from the 1920s".
sub openChannelOptions()
    if m.more = invalid
        m.more = m.top.FindNode("options").CreateChild("OptionsList")
        m.more.ObserveField("chosen", "onMorePicked")
        m.more.ObserveField("closed", "onMoreClosed")
    end if
    opts = [{ id: "chnew", label: "Create Channel…" }]
    if m.channels.focusedUserChannel <> ""
        opts.Push({ id: "chdel", label: "Delete this channel" })
    end if
    opts.Push({ id: "settings", label: "App settings…" })
    opts.Push({ id: "cancel", label: "Done" })
    m.moreMode = "channel"
    m.more.callFunc("open", { title: "Channels", options: opts })
end sub

sub onChannelOptionPicked(pick as String)
    if pick = "chnew"
        m.newChType = ""
        opts = [
            { id: "ct:feature-film", label: "Feature films" },
            { id: "ct:silent-film",  label: "Silent films" },
            { id: "ct:animation",    label: "Animation" },
            { id: "ct:short-film",   label: "Short films" },
            { id: "ct:newsreel",     label: "Newsreels" },
            { id: "ct:documentary",  label: "Documentaries" },
            { id: "ct:ephemeral",    label: "Ephemeral films" },
            { id: "ct:",             label: "Anything" }
        ]
        m.moreMode = "chtype"
        m.more.callFunc("open", { title: "What plays on it?", options: opts })
        return
    else if pick = "chdel"
        awDeleteUserChannel(m.channels.focusedUserChannel)
        reloadChannels()
    else if pick = "settings"
        openOptions()
        return
    end if
    refocus(m.channels)
end sub

sub onChannelTypePicked(pick as String)
    if Left(pick, 3) <> "ct:"
        refocus(m.channels)
        return
    end if
    m.newChType = Mid(pick, 4)
    opts = []
    for d = 1900 to 1970 step 10
        opts.Push({ id: "cd:" + fmt(d), label: "The " + fmt(d) + "s" })
    end for
    opts.Push({ id: "cd:0", label: "Any era" })
    m.moreMode = "chdecade"
    m.more.callFunc("open", { title: "From when?", options: opts })
end sub

sub onChannelDecadePicked(pick as String)
    if Left(pick, 3) <> "cd:"
        refocus(m.channels)
        return
    end if
    dec = Int(Val(Mid(pick, 4)))
    ' Name it from the facets rather than asking for one: a viewer who wanted
    ' to type a name has a keyboard in Playlists, and a channel described by
    ' what it plays needs no other name.
    label = prettyChTypeLabel(m.newChType)
    if dec > 0 then label = label + " · " + fmt(dec) + "s"
    if awCreateUserChannel(label, m.newChType, dec) = invalid
        ' Nothing was made, so there is nothing to check: say so, rather than
        ' reporting a match count for a channel that does not exist.
        print "AWCH channel limit reached"
        refocus(m.channels)
        m.channels.callFunc("sayNoMatch", "You have the most channels Roku can keep. Delete one to make another.")
        return
    end if
    reloadChannels()
    ' Check it can actually play something, now, while the viewer is still
    ' here to change it — rather than letting them discover it on Play.
    ask("chcheck", { qType: m.newChType, qDecade: dec, qSort: "popular" })
    refocus(m.channels)
end sub

function prettyChTypeLabel(t as String) as String
    if t = "feature-film" then return "Feature films"
    if t = "silent-film" then return "Silent films"
    if t = "animation" then return "Animation"
    if t = "short-film" then return "Short films"
    if t = "newsreel" then return "Newsreels"
    if t = "documentary" then return "Documentaries"
    if t = "ephemeral" then return "Ephemeral"
    return "Anything"
end function

sub reloadChannels()
    if m.chtask <> invalid and m.chtask.status = "ready"
        m.channels.callFunc("showChannels", m.chtask.channels)
    end if
end sub

' The Cartoon Marathon left the Surprise doors (twelve fit the screen); it
' lives on Cartoon Mode's own options, where the cartoons are.
sub openCartoonOptions()
    if m.more = invalid
        m.more = m.top.FindNode("options").CreateChild("OptionsList")
        m.more.ObserveField("chosen", "onMorePicked")
        m.more.ObserveField("closed", "onMoreClosed")
    end if
    opts = [{ id: "marathon", label: "Shuffle Cartoons" }]
    opts.Push({ id: "settings", label: "App settings…" })
    opts.Push({ id: "cancel", label: "Done" })
    m.moreMode = "cartoons"
    m.more.callFunc("open", { title: "Cartoon Mode", options: opts })
end sub

sub onCartoonOptionPicked(pick as String)
    if pick = "marathon"
        startCartoonMarathon()
        return
    else if pick = "settings"
        openOptions()
        return
    end if
    refocus(m.collections)
end sub

sub openSeriesOptions()
    if m.more = invalid
        m.more = m.top.FindNode("options").CreateChild("OptionsList")
        m.more.ObserveField("chosen", "onMorePicked")
        m.more.ObserveField("closed", "onMoreClosed")
    end if
    sid = m.series.seriesID
    opts = []
    if awIsFavorite(sid)
        opts.Push({ id: "sunsave", label: "Remove from Favorites" })
    else
        opts.Push({ id: "ssave", label: "Add to Favorites" })
    end if
    ' A playlist stores ids, and a series id is an id — the same `series:` slug
    ' Library already resolves into a series card. Nothing about the store had
    ' to change; the verb was simply never offered here.
    opts.Push({ id: "splaylist", label: "Add this series to a playlist" })
    opts.Push({ id: "settings", label: "App settings…" })
    opts.Push({ id: "cancel", label: "Done" })
    m.moreMode = "series"
    print "AWPANEL open series n="; opts.Count()
    m.more.callFunc("open", { title: "Options", options: opts })
end sub

sub onSeriesOptionPicked(pick as String)
    sid = m.series.seriesID
    if pick = "ssave" or pick = "sunsave"
        r = awToggleFavorite(sid)
        if r = invalid then print "AWSER library full"
        requestUserItems()
    else if pick = "splaylist"
        m.plTargetID = sid
        m.plFrom = "series"
        openAddToPlaylist()
        return
    else if pick = "settings"
        openOptions()
        return
    end if
    refocus(m.series)
end sub

sub openLibraryOptions()
    if m.more = invalid
        m.more = m.top.FindNode("options").CreateChild("OptionsList")
        m.more.ObserveField("chosen", "onMorePicked")
        m.more.ObserveField("closed", "onMoreClosed")
    end if
    plID = m.library.focusedPlaylist
    opts = []
    if plID = "" then opts.Push({ id: "playall", label: "Play all in this row" })
    if plID <> ""
        ' Not on the legacy tier: a playlist code is v23-v27 and the encode
        ' blocks the render thread for seconds on a 2014 box (AWCan).
        if AWCan("shareList") then opts.Push({ id: "sharelist", label: "Share this playlist" })
        if not AWIsListTile(fmt(m.library.focusedItem))
            opts.Push({ id: "moveup", label: "Move this film earlier" })
            opts.Push({ id: "movedown", label: "Move this film later" })
            opts.Push({ id: "removeitem", label: "Remove this film from the playlist" })
        end if
        opts.Push({ id: "renamelist", label: "Rename this playlist…" })
        opts.Push({ id: "deletelist", label: "Delete this playlist…" })
    end if
    ' Watch Together: JOIN a friend's room (SHAREPLAY §11.9, ROKU-DESIGN §8a).
    ' A Roku cannot host — rooms serve a live stream, and hosting is the Mac.
    opts.Push({ id: "joinroom", label: "Join a Room…" })
    opts.Push({ id: "settings", label: "App settings…" })
    opts.Push({ id: "cancel", label: "Done" })
    m.moreMode = "library"
    print "AWPANEL open library n="; opts.Count()
    m.more.callFunc("open", { title: "Options", options: opts })
end sub

sub onLibraryOptionPicked(pick as String)
    plID = m.library.focusedPlaylist
    if pick = "playall"
        ids = m.library.callFunc("focusedRowIDs")
        ' A saved SERIES is a card, not a film: the id lineup resolves each id
        ' through a detail shard, which has no `series:` rows, so a playlist
        ' holding one stopped there. Films only; the titles ride along.
        films = [] : names = []
        if ids <> invalid
            for each x in ids
                if Left(fmt(x), 7) <> "series:"
                    films.Push(fmt(x))
                    src = findAnywhere(fmt(x))
                    if src <> invalid then names.Push(fmt(src.title)) else names.Push("")
                end if
            end for
        end if
        if films.Count() > 0 then startIDLineup(films, "library", "playlist", names)
        return
    else if pick = "sharelist" and plID <> ""
        sh = awPlaylistShareURL(plID)
        name = playlistName(plID)
        ' Say WHAT is being shared when the list was clipped. A viewer who put
        ' 70 films in a playlist and scans a code holding 50 must be told here,
        ' not left to discover it on their phone.
        head = "Share this playlist"
        if sh.total > sh.shown
            head = "Sharing the first " + fmt(sh.shown) + " of " + fmt(sh.total)
        end if
        print "AWSHARE playlist id="; plID; " shown="; sh.shown; " total="; sh.total; " len="; Len(sh.url)
        openShareLink(sh.url, name, head, "library")
        return
    else if pick = "removeitem" and plID <> ""
        awRemoveFromPlaylist(plID, m.library.focusedItem)
        m.library.callFunc("showRows", libraryPayload())
    else if (pick = "moveup" or pick = "movedown") and plID <> ""
        film = fmt(m.library.focusedItem)
        delta = 1
        if pick = "moveup" then delta = -1
        if awMoveInPlaylist(plID, film, delta)
            m.library.callFunc("showRows", libraryPayload())
            m.library.callFunc("focusFilm", film)
        end if
    else if pick = "renamelist" and plID <> ""
        m.renameID = plID
        m.renamer = openEntry("Rename this playlist", ["Save", "Cancel"], "onRenameButton", "onRenameClosed", playlistName(plID))
        return
    else if pick = "deletelist" and plID <> ""
        m.moreMode = "library"
        m.more.callFunc("open", { title: "Delete " + playlistName(plID) + "?", options: [{ id: "deleteyes", label: "Delete this playlist" }, { id: "cancel", label: "Keep it" }] })
        return
    else if pick = "deleteyes" and plID <> ""
        awDeletePlaylist(plID)
        m.library.callFunc("showRows", libraryPayload())
    else if pick = "settings"
        openOptions()
        return
    else if pick = "joinroom"
        openRoomCode()
        return
    end if
    refocus(m.library)
end sub

function playlistName(plID as String) as String
    for each pl in awPlaylists()
        if pl.id = plID then return pl.name
    end for
    return ""
end function

sub onRenameClosed()
    closeEntry(m.renamer)
    m.renamer = invalid
    refocus(m.library)
end sub

sub onRenameButton()
    k = m.renamer
    if k = invalid then return
    if k.buttonSelected = 0 then awRenamePlaylist(m.renameID, k.text)
    closeEntry(k)
    m.renamer = invalid
    m.library.callFunc("showRows", libraryPayload())
    refocus(m.library)
end sub

' ---- Watch Together: join a room (ROKU-DESIGN §8a). The same two dialog
' traps as openNamer: StandardKeyboardDialog, and wasClosed observed.
sub openRoomCode()
    m.roomKeyboard = openEntry("Enter the room code", ["Join", "Cancel"], "onRoomCodeButton", "onRoomCodeClosed")
end sub

sub onRoomCodeClosed()
    closeEntry(m.roomKeyboard)
    closeEntry(m.roomNotice)
    m.roomKeyboard = invalid
    m.roomNotice = invalid
    refocus(m.library)
end sub

sub onRoomCodeButton()
    k = m.roomKeyboard
    if k = invalid then return
    typed = k.text
    picked = k.buttonSelected
    closeEntry(k)
    m.roomKeyboard = invalid
    if picked <> 0
        refocus(m.library)
        return
    end if
    lookUpRoom(typed)
end sub

' A launch with `awRoom=<code>` (ECP /launch/dev?awRoom=ABCD) joins the way
' the keyboard's OK does, so a room can be proved without counting key presses.
sub onLaunchRoom()
    typed = m.top.launchRoomCode
    if typed = invalid or typed = "" then return
    print "AWROOM launch door "; typed
    lookUpRoom(typed)
end sub

sub lookUpRoom(typed as String)
    code = awRoomNormalize(typed)
    if code = ""
        showRoomProblem("That is not a room code. They are four characters — ask the host to read it again.")
        return
    end if
    m.roomLookup = CreateObject("roSGNode", "TogetherTask")
    m.roomLookup.code = code
    m.roomLookup.lookupOnly = true
    m.roomLookup.ObserveField("room", "onRoomFound")
    m.roomLookup.ObserveField("problem", "onRoomLookupProblem")
    m.roomLookup.control = "RUN"
    m.roomJoinCode = code
    print "AWROOM looking up "; code
end sub

sub onRoomLookupProblem()
    if m.roomLookup = invalid then return
    showRoomProblem(m.roomLookup.problem)
    m.roomLookup = invalid
end sub

sub showRoomProblem(text as String)
    d = CreateObject("roSGNode", "StandardMessageDialog")
    if d = invalid
        d = entryPanel("Could not join", text, ["OK"])
    else
        d.title = "Could not join"
        d.message = [text]
        d.buttons = ["OK"]
        m.top.dialog = d
    end if
    d.ObserveField("buttonSelected", "onRoomCodeClosed")
    d.ObserveField("wasClosed", "onRoomCodeClosed")
    m.roomNotice = d
end sub

' The room names the film and where it is: play THAT film from THERE, then
' follow. Resolved through the same DetailTask every other id-play uses.
sub onRoomFound()
    r = m.roomLookup.room
    m.roomLookup = invalid
    if r = invalid then return
    print "AWROOM found film="; r.filmID; " at "; r.position; " copy="; r.copy
    m.pendingEpisode = { id: r.filmID, title: "", meta: "Watch Together  ·  the host controls the film",
                         queue: [r.filmID], queueTitles: [""], index: 0, fromLibrary: false,
                         origin: "library", ephemeral: true, muted: false,
                         roomCode: m.roomJoinCode, roomStart: r.position }
    ' SHAREPLAY §11.14: the host chooses the copy, and every guest plays THAT
    ' file. A guest on the title's default copy is on another timeline (two
    ' Scarecrows are 55 s apart), so every correction lands on the wrong
    ' frame. A host that predates `copy` gets the title's default.
    url = ""
    if r.copy <> invalid then url = awRoomCopyURL(fmt(r.copy))
    if url <> ""
        print "AWROOMCOPY "; r.filmID; " plays the room's copy "; url
        playPendingEpisode({ url: url })
        return
    end if
    runDetail(r.filmID)
end sub

' Every detail fetch is a NEW task. A Task that is still running ignores a
' second RUN, so reusing one node dropped the newer request: open a film while
' the last one's shard was in flight and Detail painted the OLD film's record.
' The old task is unobserved and left to finish into nothing.
sub runDetail(id as String)
    if m.dtask <> invalid
        m.dtask.UnobserveField("detail")
        m.dtask.UnobserveField("status")
    end if
    m.wantDetailID = id
    m.dtask = CreateObject("roSGNode", "DetailTask")
    m.dtask.ObserveField("detail", "onDetailLoaded")
    m.dtask.ObserveField("status", "onDetailTaskStatus")
    m.dtask.archiveID = id
    m.dtask.control = "RUN"
end sub

' Play All over a list of archiveIDs. Each url is resolved one at a time as the
' queue advances, because a playlist of 100 films must not fetch 100 shards to
' start the first one.
function idsOf(q as Object) as Object
    out = []
    for each x in q
        out.Push(x.id)
    end for
    return out
end function

' `origin` is the surface Back returns to when the lineup ends or is left;
' `kind` names it. A party is a CLOCK, like a channel (F17): it never writes
' resume progress — the owner's Continue Watching was filling with cartoons
' a party had shown the room — and it plays MUTED, as tvOS's does.
sub startIDLineup(ids as Object, origin as String, kind as String, titles = invalid as Dynamic, first = 0 as Integer)
    ' The titles travel with the ids, so the player names each film from the
    ' first frame rather than printing its archive.org id.
    names = []
    for i = 0 to ids.Count() - 1
        t = ""
        if titles <> invalid
            if i < titles.Count() then t = fmt(titles[i])
        end if
        names.Push(t)
    end for
    m.idLineup = { ids: ids, titles: names, index: first, origin: origin, kind: kind, told: false,
                   dir: 1, from: first, moving: false }
    playIDLineup()
end sub

' A title that will not play is passed in the direction of travel: Previous
' keeps going back. True when the lineup went on; false when it has run out.
' Run out on a key press and the film still playing stays where it is. Run out
' going back and a dead film has already replaced it: return to the one left.
function skipLineupItem() as Boolean
    l = m.idLineup
    if l = invalid then return false
    nxt = l.index + l.dir
    if nxt >= 0 and nxt < l.ids.Count()
        print "AWSER lineup skips "; l.index; " -> "; nxt
        l.index = nxt
        playIDLineup()
        return true
    end if
    if l.moving
        print "AWSER lineup move ran out, staying on "; l.from
        l.index = l.from
        l.moving = false
        l.dir = 1
        m.pendingEpisode = invalid
        if m.player <> invalid then m.player.callFunc("showNotice", "That title would not play.")
        return true
    end if
    if l.dir < 0
        print "AWSER lineup back to "; l.from
        l.dir = 1
        l.index = l.from
        playIDLineup()
        return true
    end if
    return false
end function

sub playIDLineup()
    l = m.idLineup
    if l = invalid or l.index >= l.ids.Count()
        m.idLineup = invalid
        closePlayer()
        return
    end if
    label = "Playlist"
    if l.kind = "party" then label = "Party Play"
    if l.kind = "channel" then label = "Channel"
    ephemeral = (l.kind = "party" or l.kind = "channel")
    t = ""
    if l.titles <> invalid
        if l.index < l.titles.Count() then t = fmt(l.titles[l.index])
    end if
    place = ""
    hint = false
    if l.kind = "playlist"
        place = fmt(l.index + 1) + " of " + fmt(l.ids.Count())
        hint = (l.told = false and l.ids.Count() > 1)
    end if
    m.pendingEpisode = { id: l.ids[l.index], title: t, meta: label + "  ·  " + fmt(l.index + 1) + " of " + fmt(l.ids.Count()),
                         queue: l.ids, queueTitles: l.titles, index: l.index, fromLibrary: (l.kind = "playlist"),
                         origin: l.origin, ephemeral: ephemeral, muted: (l.kind = "party"),
                         place: place, hint: hint }
    runDetail(l.ids[l.index])
end sub

' The item's real files, fetched on demand. Not prefetched with the shard:
' most viewers press Play, and a metadata call per Detail open would storm
' archive.org's main host for a choice almost nobody makes (the -1004 lesson
' from the macOS Creation Studio).
sub openVersions()
    if m.detail = invalid then return
    if m.detail.item = invalid then return
    ' A new task per lookup, for the same reason as runDetail.
    if m.vtask <> invalid then m.vtask.UnobserveField("status")
    m.vtask = CreateObject("roSGNode", "VersionsTask")
    m.vtask.ObserveField("status", "onVersionsLoaded")
    m.detail.toast = "Looking for versions on archive.org…"
    m.vtask.archiveID = m.detail.item.id
    m.vtask.fileName = episodeFileName()
    m.vtask.control = "RUN"
end sub

' The file an `@` episode plays, from the url the episode index gave it.
function episodeFileName() as String
    it = m.detail.item
    if it = invalid then return ""
    u = ""
    for each src in [it, m.detail.detail]
        if u = "" and src <> invalid
            if src.url <> invalid then u = fmt(src.url)
        end if
    end for
    if u = "" or Instr(1, it.id, "@") = 0 then return ""
    parts = u.Split("/")
    last = parts[parts.Count() - 1]
    return last.DecodeUriComponent()
end function

sub onVersionsLoaded()
    if m.vtask.status = "loading" then return
    n = 0
    if m.vtask.status = "ready"
        if m.vtask.versions <> invalid then n = m.vtask.versions.Count()
    end if
    if n = 0
        m.detail.toast = "No versions could be read from archive.org. Try again later."
        return
    end if
    m.versionList = m.vtask.versions
    opts = []
    n = 0
    for each v in m.versionList
        opts.Push({ id: "ver:" + fmt(n), label: v.label })
        n = n + 1
        if n >= 8 then exit for
    end for
    opts.Push({ id: "cancel", label: "Done" })
    m.moreMode = "versions"
    m.more.callFunc("open", { title: "Choose Version", options: opts })
end sub

sub onVersionPicked(pick as String)
    if Left(pick, 4) = "ver:"
        i = Int(Val(Mid(pick, 5)))
        if i >= 0 and i < m.versionList.Count()
            v = m.versionList[i]
            ' A merged upload's file lives on ITS item, not the title's.
            if m.detail.item = invalid
                refocus(m.detail)
                return
            end if
            vItem = m.detail.item.id
            if v.item <> invalid and v.item <> "" then vItem = v.item
            url = AWArchiveUrl(vItem, v.name)
            awForgetCopy(url)
            m.chosenURL = url
            m.detail.toast = "Playing " + v.label
            m.detail.play = url
            return
        end if
    end if
    refocus(m.detail)
end sub

' The three verbs an ephemeral lineup owes the viewer (ROKU-DESIGN §6.9): a
' film chosen by nobody raises "give it sound", "what IS this?" and "keep
' this". The owner sat through a Party Play film they could not identify
' and could not hear — this is the panel that was missing. Up in the player
' opens it; the list is the same OptionsList every other `*` panel uses.
sub openPlayerOptions()
    if m.player = invalid or m.player.menuRequested <> true then return
    if m.more = invalid
        m.more = m.top.FindNode("options").CreateChild("OptionsList")
        m.more.ObserveField("chosen", "onMorePicked")
        m.more.ObserveField("closed", "onMoreClosed")
    end if
    opts = []
    if m.player.muted
        opts.Push({ id: "sound", label: "Play with sound" })
    else
        opts.Push({ id: "sound", label: "Mute" })
    end if
    opts.Push({ id: "open", label: "Open this film's page" })
    opts.Push({ id: "remember", label: "Remember this film" })
    opts.Push({ id: "cancel", label: "Back to the film" })
    ' The film's NAME is the heading — the answer to "what is this?" is the
    ' whole reason the panel exists, and a row would ellipsize it.
    t = m.player.playTitle
    if t = invalid or t = "" then t = "Now playing"
    m.moreMode = "player"
    print "AWPANEL open player id="; m.player.currentID
    m.more.callFunc("open", { title: t, options: opts })
end sub

sub onPlayerOptionPicked(pick as String)
    if m.player = invalid then return
    if pick = "sound"
        m.player.muted = not m.player.muted
        m.player.setFocus(true)
    else if pick = "remember"
        m.player.callFunc("rememberFilm")
        m.player.setFocus(true)
    else if pick = "open"
        id = m.player.currentID
        ' Leave the lineup for the film's own page. closePlayer() lands on the
        ' lineup's origin surface first, so Back from Detail returns there.
        closePlayer()
        if id <> invalid and id <> "" then openDetail(id)
    else
        m.player.setFocus(true)
    end if
end sub

sub openAddToPlaylist()
    if m.more = invalid
        m.more = m.top.FindNode("options").CreateChild("OptionsList")
        m.more.ObserveField("chosen", "onMorePicked")
        m.more.ObserveField("closed", "onMoreClosed")
    end if
    opts = []
    for each p in awPlaylists()
        opts.Push({ id: "pl:" + p.id, label: p.name + "   (" + fmt(p.ids.Count()) + ")" })
    end for
    opts.Push({ id: "pl:new", label: "New playlist…" })
    opts.Push({ id: "cancel", label: "Done" })
    m.moreMode = "playlist"
    print "AWPANEL open playlist n="; opts.Count()
    m.more.callFunc("open", { title: "Add to playlist", options: opts })
end sub

' Roku's own keyboard. TWO things are not optional and neither is obvious:
'
'  * A dialog is presented by assigning it to the SCENE's `dialog` field.
'    Declaring a <KeyboardDialog> child and setting visible = true renders
'    nothing at all — no error, no dialog, and the press that opened it looks
'    like a dead control.
'  * Without `buttons` there is a keyboard to type into and NOTHING to confirm
'    with: `buttonSelected` never fires and the only exit is Back.
sub openNamer()
    m.namer = openEntry("Name this playlist", ["Save", "Cancel"], "onNamerButton", "onNamerClosed")
end sub

' StandardKeyboardDialog, not KeyboardDialog: certification 4.12 rejects the
' older node for voice entry, and static analysis flags the NODE, not what it
' collects. OS 9.1 has no Standard dialogs at all: CreateObject answers invalid
' and the first field written halted the channel (Roku 2 XD, 2026-11-04). There
' EntryPanel stands in, on the MiniKeyboard Search already ships with.
function openEntry(title as String, buttons as Object, onButton as String, onClosed as String, text = "" as String) as Object
    k = CreateObject("roSGNode", "StandardKeyboardDialog")
    if k = invalid
        print "AWENTRY no StandardKeyboardDialog on this firmware: EntryPanel"
        k = entryPanel(title, invalid, buttons, text)
    else
        k.title = title
        k.buttons = buttons
        k.text = text
        m.top.dialog = k
    end if
    k.ObserveField("buttonSelected", onButton)
    ' A dialog dismissed with Back closes itself; without this the Scene keeps
    ' a dead dialog assigned and every later key goes to it.
    k.ObserveField("wasClosed", onClosed)
    return k
end function

function entryPanel(title as String, message as Dynamic, buttons as Object, text = "" as String) as Object
    k = m.top.FindNode("options").CreateChild("EntryPanel")
    k.callFunc("open", { title: title, message: message, buttons: buttons, text: text })
    return k
end function

sub closeEntry(k as Dynamic)
    m.top.dialog = invalid
    if k = invalid then return
    if k.subtype() <> "EntryPanel" then return
    p = k.getParent()
    if p <> invalid then p.removeChild(k)
end sub

sub onNamerClosed()
    closeEntry(m.namer)
    m.namer = invalid
    if m.plFrom = "series" then refocus(m.series) else refocus(m.detail)
end sub

sub onNamerButton()
    k = m.namer
    if k = invalid then return
    print "AWPL namer button="; k.buttonSelected; " text='"; k.text; "'"
    ' Button 0 is OK, 1 is Cancel on Roku's own dialog.
    if k.buttonSelected = 0
        ' Same target rule as the picker: whoever opened it. A new playlist
        ' created from a series used to receive the film on the Detail screen
        ' behind it.
        tid = m.plTargetID
        if tid = invalid then tid = ""
        if tid = "" and m.detail <> invalid
            if m.detail.item <> invalid then tid = m.detail.item.id
        end if
        id = invalid
        if tid <> "" then id = awCreatePlaylist(k.text)
        if tid = ""
            print "AWPL namer: nothing to add"
        else if id = invalid
            if m.plFrom = "series"
                print "AWSER playlist limit reached"
            else
                m.detail.toast = "You have the maximum number of playlists. Delete one in Library first."
            end if
        else
            awAddToPlaylist(id, tid)
            if m.plFrom = "series"
                print "AWSER created playlist and added the series"
            else
                m.detail.toast = "Added to " + awSanitizeName(k.text) + "."
            end if
        end if
    end if
    closeEntry(k)
    m.namer = invalid
    if m.plFrom = "series"
        refocus(m.series)
    else
        refocus(m.detail)
    end if
end sub

' F9 — a filter chip opens the options panel ON its current value
' (ROKU-DESIGN §6.3: "a chip opens a dialog, never a pushed screen").
sub onBrowsePickChip()
    spec = m.browse.pickChip
    if spec = invalid or spec.options = invalid then return
    moreNode()
    m.chipTarget = m.browse
    m.moreMode = "filters"
    m.more.callFunc("open", spec)
end sub

' The right-hand panel, made once.
sub moreNode()
    if m.more <> invalid then return
    m.more = m.top.FindNode("options").CreateChild("OptionsList")
    m.more.ObserveField("chosen", "onMorePicked")
    m.more.ObserveField("closed", "onMoreClosed")
end sub

sub onSearchPickChip()
    openChipPicker(m.search.pickChip, m.search)
end sub

sub openChipPicker(spec as Object, target as Object)
    if spec = invalid or spec.values = invalid then return
    if m.more = invalid
        m.more = m.top.FindNode("options").CreateChild("OptionsList")
        m.more.ObserveField("chosen", "onMorePicked")
        m.more.ObserveField("closed", "onMoreClosed")
    end if
    opts = []
    for i = 0 to spec.values.Count() - 1
        opts.Push({ id: "cv:" + fmt(i), label: spec.values[i] })
    end for
    m.chipTarget = target
    m.chipSpecIndex = spec.index
    m.moreMode = "chip"
    print "AWPANEL open chip "; spec.title; " n="; opts.Count(); " current="; spec.current
    m.more.callFunc("open", { title: spec.title, options: opts, selected: spec.current })
end sub

sub onChipPicked(pick as String)
    if Left(pick, 3) = "cv:" and m.chipTarget <> invalid
        m.chipTarget.callFunc("applyChip", { index: m.chipSpecIndex, value: Int(Val(Mid(pick, 4))) })
    end if
    refocus(m.chipTarget)
end sub

sub onWantLike()
    spec = m.detail.wantLike
    if spec = invalid then return
    if spec.id = invalid then return
    ask("like:" + fmt(spec.id), { qLike: spec })
end sub

' One query to the service: the WHOLE record (AWQuerySpec), then one bump,
' and what it was for remembered by its id.
function ask(kind as String, spec as Object) as Integer
    m.svc.setFields(AWQuerySpec(spec))
    id = m.svc.queryId + 1
    m.qKinds[fmt(id)] = kind
    m.svc.queryId = id
    return id
end function

' Selecting from "more like this" opens that film — which means Detail replaces
' itself. cameFrom is left alone so Back still returns where the viewer
' originally came from rather than walking a chain of Details.
sub onDetailChosen()
    id = m.detail.chosen
    if id <> invalid and id <> "" then openDetail(id)
end sub

sub onDetailMore()
    if m.more = invalid
        m.more = m.top.FindNode("options").CreateChild("OptionsList")
        m.more.ObserveField("chosen", "onMorePicked")
        m.more.ObserveField("closed", "onMoreClosed")
    end if
    ' A Detail whose id resolved to nothing has no film to act on: every
    ' entry below reads the item, and one read crashed the channel.
    if m.detail.item = invalid
        m.detail.toast = "This title could not be loaded."
        return
    end if
    id = m.detail.item.id
    opts = []
    ' F12 — a synopsis the page had to cut is read from here, in the §13.12
    ' reading block; Down on the page goes to More Like This instead.
    if m.detail.callFunc("synopsisCut") = true
        opts.Push({ id: "read", label: "Read the full synopsis" })
    end if
    if awIsWatched(id)
        opts.Push({ id: "unwatch", label: "Mark as not watched" })
    else
        opts.Push({ id: "watch", label: "Mark as watched" })
    end if
    if awGetProgress(id) > 0
        opts.Push({ id: "restart", label: "Start from the beginning" })
    end if
    if awIsFavorite(id)
        opts.Push({ id: "unsave", label: "Remove from Favorites" })
    else
        opts.Push({ id: "save", label: "Add to Favorites" })
    end if
    opts.Push({ id: "playlist", label: "Add to playlist" })
    opts.Push({ id: "versions", label: "Choose Version…" })
    opts.Push({ id: "share", label: "Watch this on another device" })
    opts.Push({ id: "report", label: "Something wrong with this film?" })
    opts.Push({ id: "cancel", label: "Done" })
    m.moreMode = "detail"
    print "AWPANEL open more n="; opts.Count()
    m.more.callFunc("open", { title: "More", options: opts })
end sub

sub onMoreClosed()
    if m.moreMode = "player"
        if m.player <> invalid then m.player.setFocus(true)
        return
    end if
    if m.moreMode = "filters"
        m.chipTarget.callFunc("panelClosed")
        if not m.more.visible then refocus(m.chipTarget)
    else if m.moreMode = "chip"
        refocus(m.chipTarget)
    else if m.moreMode = "cartoons"
        refocus(m.collections)
    else if m.moreMode = "library"
        refocus(m.library)
    else if m.moreMode = "series"
        refocus(m.series)
    else if m.moreMode = "channel" or m.moreMode = "chtype" or m.moreMode = "chdecade"
        refocus(m.channels)
    else
        refocus(m.detail)
    end if
end sub

sub onPlaylistPicked(pick as String)
    if pick = "pl:new"
        openNamer()
        return
    end if
    if Left(pick, 3) = "pl:"
        plID = Mid(pick, 4)
        ' The target is whoever OPENED the picker. This used to read
        ' m.detail.item.id unconditionally, which is why a playlist could only
        ' ever hold films: a series had no way to name itself as the subject.
        tid = m.plTargetID
        if tid = invalid then tid = ""
        if tid = "" and m.detail <> invalid
            if m.detail.item <> invalid then tid = m.detail.item.id
        end if
        if tid = ""
            refocus(m.detail)
            return
        end if
        ok = awAddToPlaylist(plID, tid)
        if m.plFrom = "series"
            if ok then print "AWSER added to playlist "; plID else print "AWSER playlist full"
            refocus(m.series)
            return
        end if
        if ok
            m.detail.toast = "Added to your playlist."
        else
            m.detail.toast = "That playlist is full."
        end if
    end if
    refocus(m.detail)
end sub

sub onMorePicked()
    pick = m.more.chosen
    if m.moreMode = "filters"
        m.chipTarget.callFunc("picked", pick)
        if not m.more.visible then refocus(m.chipTarget)
        return
    end if
    if m.moreMode = "chip"
        onChipPicked(pick)
        return
    end if
    if m.moreMode = "player"
        onPlayerOptionPicked(pick)
        return
    end if
    if m.moreMode = "cartoons"
        onCartoonOptionPicked(pick)
        return
    end if
    if m.moreMode = "playlist"
        onPlaylistPicked(pick)
        return
    end if
    if m.moreMode = "versions"
        onVersionPicked(pick)
        return
    end if
    if m.moreMode = "series"
        onSeriesOptionPicked(pick)
        return
    end if
    if m.moreMode = "channel"
        onChannelOptionPicked(pick)
        return
    end if
    if m.moreMode = "chtype"
        onChannelTypePicked(pick)
        return
    end if
    if m.moreMode = "chdecade"
        onChannelDecadePicked(pick)
        return
    end if
    if m.moreMode = "library"
        onLibraryOptionPicked(pick)
        return
    end if
    if m.detail = invalid then return
    if m.detail.item = invalid
        refocus(m.detail)
        return
    end if
    id = m.detail.item.id
    if pick = "read"
        refocus(m.detail)
        m.detail.callFunc("readSynopsis")
        return
    end if
    if pick = "playlist"
        m.plTargetID = id
        m.plFrom = "detail"
        openAddToPlaylist()
        return
    end if
    if pick = "versions"
        openVersions()
        return
    end if
    if pick = "share"
        ' F5 — the QR sheet every other platform draws. The encoder is ours
        ' (QR.brs): Roku has no QR API.
        openShareCard(id, m.detail.item.title)
        return
    end if
    if pick = "report"
        ' "Something wrong with this film?" (2026-09-26): the same pre-filled
        ' issue form every platform opens; a television hands it to a phone.
        m.shareFrom = "detail"
        shareCardNode().callFunc("open", { link: filmProblemURL(id), title: m.detail.item.title, head: "Something wrong with this film?", scanOnly: true })
        return
    end if
    if pick = "watch"
        awMarkWatched(id, m.detail.runtimeSeconds)
        m.detail.toast = "Marked as watched."
    else if pick = "unwatch"
        awClearProgressFor(id)
        m.detail.toast = "Marked as not watched."
    else if pick = "restart"
        awRestartProgress(id)
        m.detail.toast = "Next play starts from the beginning."
    else if pick = "save" or pick = "unsave"
        r = awToggleFavorite(id)
        if r = invalid
            m.detail.toast = "Your library is full. Remove something in Library first."
        else if r
            m.detail.toast = "Added to Favorites."
        else
            m.detail.toast = "Removed from Favorites."
        end if
    end if
    m.detail.callFunc("refresh")
    refocus(m.detail)
end sub

' The URL every platform builds (FilmProblem): only the film and where it was
' seen. Well under QR.brs's 271-byte ceiling for any catalog id.
function filmProblemURL(id as String) as String
    where = "Roku " + CreateObject("roAppInfo").GetVersion()
    return "https://archivewatch.org/report.html?film=" + id.EncodeUriComponent() + "&where=" + where.EncodeUriComponent()
end function

sub openShareCard(id as String, title as String)
    m.shareFrom = "detail"
    shareCardNode().callFunc("open", { id: id, title: title })
end sub

' The library's share: the whole LINK is passed, because a shared playlist is
' not addressed by an id — the list travels inside the URL itself.
sub openShareLink(link as String, title as String, head as String, from as String)
    m.shareFrom = from
    shareCardNode().callFunc("open", { link: link, title: title, head: head })
end sub

function shareCardNode() as Object
    if m.share = invalid
        m.share = m.top.FindNode("options").CreateChild("ShareCard")
        m.share.ObserveField("closed", "onShareClosed")
    end if
    return m.share
end function

sub onShareClosed()
    ' Back from the card returns to the screen that opened it. Without this the
    ' library's share dropped the viewer onto Detail, which they never visited.
    if m.shareFrom = "library"
        refocus(m.library)
    else
        refocus(m.detail)
    end if
end sub

sub openOptions()
    if m.options = invalid
        m.options = m.top.FindNode("options").CreateChild("OptionsPanel")
        m.options.ObserveField("closed", "onOptionsClosed")
        m.options.ObserveField("changed", "onOptionsChanged")
    end if
    m.options.callFunc("open")
end sub

' A screen claims focus through its focusOn field, and onChange only fires on
' a CHANGE — so writing true to a field that is already true does nothing at
' all. After an overlay steals focus, the field is still true while the actual
' focus is gone, and every key then falls through to the Scene: the remote goes
' dead with no error anywhere. Always toggle.
' Setting `focusOn = true` on a node whose field is ALREADY true fires no
' onChange, so the screen never claims focus and the press goes to whatever
' was focused before it. That is not theoretical: a sweep found Select on
' Collections opening a film, and Select on Library starting a channel,
' because the previous surface still held focus. Every surface entry goes
' through here.
sub refocus(node as Object)
    if node = invalid then return
    node.focusOn = false
    node.focusOn = true
end sub

sub onOptionsClosed()
    ' Hand focus back to whatever the viewer was on — an overlay that closes
    ' onto nothing focused is the same dead remote as one that never opened.
    if m.route = "home"
        m.rail.focusOn = false
        refocus(m.home)
        print "AWFOCUS content"
    else if m.route = "detail"
        refocus(m.detail)
    else if m.route = "browse"
        refocus(m.browse)
    else if m.route = "search"
        refocus(m.search)
    else if m.route = "library"
        refocus(m.library)
    else if m.route = "collections"
        refocus(m.collections)
    else if m.route = "colcards"
        refocus(m.colCards)
    else if m.route = "channels"
        refocus(m.channels)
    else if m.route = "series"
        refocus(m.series)
    else if m.route = "surprise"
        refocus(m.surprise)
    else
        focusRail()
    end if
end sub

sub onOptionsChanged()
    ' Clearing progress while Library is open must be visible immediately,
    ' not on the next visit.
    if m.options.changed = "hidewatched" then reapplyHomeFilter()
    ' Continue Watching leads Home, so clearing progress repaints it too.
    if m.options.changed = "progress" then reapplyHomeFilter()
    if m.options.changed = "progress" and m.route = "library" and m.library <> invalid
        m.library.callFunc("showRows", libraryPayload())
    end if
end sub

' Every surface hidden in ONE place. Adding the eighth screen to seven separate
' open* functions is how a stale surface ends up composited under a new one —
' it already happened twice in this build.
' ONE place that hides every surface. Written two ticks ago with the note that
' maintaining eight separate hide-lists is how a stale screen ends up
' composited under a new one — and then used in only one of the eight. The
' result was Collections drawing straight over a still-visible Channels, both
' headings and both lists on screen at once. Every open* goes through here now.
sub hideAllSurfaces()
    if m.player <> invalid then m.player.visible = false
    if m.surprise <> invalid then m.surprise.visible = false
    ' focusOn too: a hidden wall kept swapping posters (and decoding them).
    if m.wall <> invalid
        m.wall.visible = false
        m.wall.focusOn = false
    end if
    closeBrowse()
    closeSearch()
    closeLibrary()
    closeCollections()
    closeChannels()
    closeSeries()
    if m.surprise <> invalid then m.surprise.visible = false
    if m.colCards <> invalid then m.colCards.visible = false
    m.content.visible = false
    if m.home <> invalid then m.home.onScreen = false
    m.loading.visible = false
    if m.detail <> invalid then m.detail.visible = false
end sub

sub openBrowseFiltered(wantType as String, decade as Integer)
    from = m.route
    ' Classic TV is a TELEVISION door: on the Movies tab the scope refuses
    ' every series, so the tile opened "All films".
    if wantType = "tv-series"
        openBrowse("tv")
    else
        openBrowse("movies")
    end if
    m.browse.callFunc("applyFilter", { type: wantType, decade: decade })
    ' Back returns where the viewer actually came from — Home for a tile,
    ' Surprise for a door — not to whichever caller was written first.
    m.cameFrom = from
    m.browseFrom = from
end sub

' F8 — Back returns to the surface the viewer was on, with that surface's
' focus intact: the screens keep their own state while hidden, so showing
' one again is enough. Unknown destinations land on Home.
sub returnTo(dest as String)
    if dest = "colcards" and m.colCards <> invalid
        openCollections()
        return
    end if
    if dest = "surprise" and m.surprise <> invalid
        openSurprise()
        return
    end if
    if dest = "library" and m.library <> invalid
        openLibrary()
        return
    end if
    if dest = "search" and m.search <> invalid
        hideAllSurfaces()
        m.search.visible = true
        if m.rail <> invalid then m.rail.syncID = "search"
        refocus(m.search)
        m.route = "search"
        return
    end if
    if dest = "browse" and m.browse <> invalid
        hideAllSurfaces()
        m.browse.visible = true
        refocus(m.browse)
        m.route = "browse"
        return
    end if
    if dest = "collections" and m.collections <> invalid
        hideAllSurfaces()
        m.collections.visible = true
        if m.rail <> invalid then m.rail.syncID = "surprise"
        refocus(m.collections)
        m.route = "collections"
        return
    end if
    if dest = "channels" and m.channels <> invalid
        hideAllSurfaces()
        m.channels.visible = true
        if m.rail <> invalid then m.rail.syncID = "channels"
        refocus(m.channels)
        m.route = "channels"
        return
    end if
    hideAllSurfaces()
    m.content.visible = true
    if m.home <> invalid then m.home.onScreen = true
    if m.rail <> invalid then m.rail.syncID = "home"
    focusContent()
    m.route = "home"
end sub

' A marathon is a QUEUE, not a channel: it starts at the beginning of the first
' cartoon rather than joining one in progress, and it never writes resume
' progress — the same rule Channels follows, for the same reason.
sub startCartoonMarathon()
    if m.chtask = invalid
        m.chtask = CreateObject("roSGNode", "ChannelsTask")
        m.chtask.ObserveField("status", "onChannelsLoaded")
        m.pendingMarathon = true
        m.chtask.control = "RUN"
        return
    end if
    buildMarathon()
end sub

sub buildMarathon()
    data = m.chtask.channels
    if data = invalid or data.list = invalid then return
    pool = invalid
    for each c in data.list
        if LCase(fmt(c.id)) = "cartoon" then pool = c.programs
    end for
    if pool = invalid or pool.Count() = 0
        print "AWSURP no cartoon pool"
        return
    end if
    urls = [] : titles = []
    ' Shuffled so a marathon is different every time it is started.
    idx = []
    for i = 0 to pool.Count() - 1
        idx.Push(i)
    end for
    for i = idx.Count() - 1 to 1 step -1
        j = Rnd(i + 1) - 1
        t = idx[i] : idx[i] = idx[j] : idx[j] = t
    end for
    n = 0
    for each i in idx
        p = pool[i]
        if p[3] <> invalid and p[3] <> ""
            urls.Push(fmt(p[3]))
            titles.Push(fmt(p[1]))
            n = n + 1
            if n >= 40 then exit for
        end if
    end for
    if urls.Count() = 0 then return
    m.lineup = { urls: urls, titles: titles, index: 0 }
    m.surpriseLineup = true
    playLineup()
end sub

sub playLineup()
    l = m.lineup
    if l = invalid or l.index >= l.urls.Count()
        m.lineup = invalid
        closePlayer()
        return
    end if
    if m.player = invalid
        m.player = m.overlay.CreateChild("PlayerScreen")
        m.player.translation = [0, 0]
        m.player.ObserveField("ended", "onPlaybackEnded")
        m.player.ObserveField("failed", "onPlaybackFailed")
        m.player.ObserveField("menuRequested", "openPlayerOptions")
    end if
    hideAllSurfaces()
    m.player.visible = true
    m.player.archiveID = ""
    m.player.ephemeral = false : m.player.currentID = ""   ' urls only, no id to open
    m.player.progressOwner = "" : m.player.progressTitle = ""
    m.player.muted = false : m.player.roomCode = ""
    m.player.bifUrl = ""
    m.player.startAt = 0
    m.player.playTitle = l.titles[l.index]
    m.player.playMeta = "Cartoon Mode  ·  " + fmt(l.index + 1) + " of " + fmt(l.urls.Count())
    m.player.captionUrl = ""
    setChromeVisible(false)
    m.player.playUrl = l.urls[l.index]
    showPendingNotice()
    m.player.setFocus(true)
    m.cameFrom = "surprise"
    m.route = "player"
    print "AWSURP marathon "; l.index + 1; "/"; l.urls.Count()
end sub

sub openSurprise()
    if m.surprise = invalid
        m.surprise = m.overlay.CreateChild("SurpriseScreen")
        m.surprise.translation = [m.t.railW, 0]
        m.surprise.ObserveField("action", "onSurpriseAction")
        m.surprise.ObserveField("exitLeft", "focusRail")
    end if
    hideAllSurfaces()
    m.surprise.visible = true
    m.rail.focusOn = false
    m.route = "surprise"
    refocus(m.surprise)
    print "AWFOCUS surprise"
end sub

sub closeSurprise()
    if m.surprise <> invalid
        m.surprise.visible = false
        m.surprise.focusOn = false
    end if
    m.content.visible = true
    if m.home <> invalid then m.home.onScreen = true
end sub

sub onSurpriseAction()
    a = m.surprise.action
    if a = invalid or a = "" then return
    print "AWSURP "; a
    if Left(a, 5) = "type:"
        ' The service picks; the results observer routes. A door that re-rolls
        ' has to go back to the service every press, which is why this is not
        ' cached anywhere.
        ask("random", { qRandomType: Mid(a, 6) })
    else if a = "browse:decade"
        ' A decade is a place to wander, not a single film. Rnd(8) is 1..8,
        ' so without the -1 this never chose the 1900s and could choose the
        ' 1980s, which no chip offers.
        d = 1900 + (Rnd(8) - 1) * 10
        openBrowseFiltered("", d)
    else if a = "cartoons"
        startCartoonMarathon()
    else if a = "cartoonmode"
        openCartoonMode()
    else if a = "party"
        ask("party", { qParty: true })
    else if a = "wall"
        openWall()
    else if a = "publicdomain"
        openPublicDomain()
    end if
end sub

' The init() block that was pasted in here reset every pending request and
' threw away the viewer's resolved items (m.userItems), so a Surprise pick
' emptied Continue Watching's lookup table until the next resolve.
sub onRandomPicked(res as Object)
    n = 0
    if res <> invalid then n = res.GetChildCount()
    if n = 0
        print "AWSURP nothing matched"
        return
    end if
    it = res.GetChild(0)
    m.deepLinkItem = it
    openDetail(it.id)
end sub

sub openSeries(slug as String)
    if m.series = invalid
        m.series = m.overlay.CreateChild("SeriesScreen")
        m.series.translation = [m.t.railW, 0]
        m.series.ObserveField("playEpisode", "onPlayEpisode")
        m.series.ObserveField("exitLeft", "focusRail")
        m.series.ObserveField("showMore", "openSeriesOptions")
    end if
    m.cameFromSeries = m.route
    hideAllSurfaces()
    m.series.callFunc("blank")
    m.series.visible = true
    m.rail.focusOn = false
    m.route = "series"
    print "AWFOCUS series "; slug

    if m.stask = invalid
        m.stask = CreateObject("roSGNode", "SeriesTask")
        m.stask.ObserveField("status", "onSeriesLoaded")
    end if
    m.stask.slug = slug
    m.stask.control = "RUN"
end sub

sub onSeriesLoaded()
    if m.stask.status = "ready"
        m.series.callFunc("showSeries", m.stask.series)
        if m.route = "series" then refocus(m.series)
    else
        m.series.callFunc("showSeries", invalid)
    end if
end sub

sub closeSeries()
    if m.series <> invalid
        m.series.visible = false
        m.series.focusOn = false
    end if
    m.content.visible = true
    if m.home <> invalid then m.home.onScreen = true
end sub

' An episode's playable url lives in its own detail shard, exactly like a film's
' — the series spine carries identity and artwork, never a file.
sub onPlayEpisode()
    e = m.series.playEpisode
    if e = invalid or e.id = invalid then return
    startEpisode(e)
end sub

' An episode plays from the SPINE's own url when it has one, and only falls
' back to the detail shard when it does not.
'
' The shard can never answer for an episode: build_web_details applies the
' same gate as the index, which excludes tv-episode, so all 4,702 episodes in
' the 489 spines were asking a file that does not carry them and being told
' "not in the catalog yet". The url was in hand the whole time — the spine the
' Series screen had already loaded carries downloadURL for 100% of them.
sub startEpisode(e as Object)
    m.pendingEpisode = e
    if e.url <> invalid and e.url <> ""
        print "AWSER play from spine "; e.id
        playPendingEpisode({ url: e.url })
        return
    end if
    runDetail(e.id)
end sub

' The queue entry at position i, carrying everything the queue carries — the
' series it belongs to included, so a bookmark names its owner whichever
' screen happens to be behind the player.
function queueStep(q as Object, i as Integer) as Object
    t = ""
    if q.queueTitles <> invalid
        if i < q.queueTitles.Count() then t = fmt(q.queueTitles[i])
    end if
    return { id: q.queue[i], title: t,
             url: queueURLAt(q, i), meta: q.meta, owner: q.owner,
             queue: q.queue, queueTitles: q.queueTitles,
             queueUrls: q.queueUrls, index: i }
end function

' The url the queue holds for position i, or "" when the queue predates them.
function queueURLAt(q as Object, i as Integer) as String
    if q = invalid or q.queueUrls = invalid then return ""
    if i < 0 or i >= q.queueUrls.Count() then return ""
    return fmt(q.queueUrls[i])
end function

sub playPendingEpisode(d as Object)
    e = m.pendingEpisode
    m.pendingEpisode = invalid
    if e = invalid then return
    u = ""
    if d <> invalid
        if d.url <> invalid then u = fmt(d.url)
    end if
    if u = ""
        print "AWSER queued item has no playable url: "; e.id
        if e.roomCode <> invalid
            showRoomProblem("That room is watching a film this Roku cannot play.")
            return
        end if
        ' A dead item must not end the whole queue — skip to the next.
        if m.chQueue <> invalid
            m.chQueue.index = m.chQueue.index + 1
            playChannelItem()
            return
        end if
        if m.idLineup <> invalid
            if skipLineupItem() then return
            m.idLineup.index = m.idLineup.ids.Count()
            playIDLineup()
            noticeOnRoute("That title would not play.")
            return
        end if
        if m.series <> invalid then m.series.visible = true
        return
    end if
    if m.player = invalid
        m.player = m.overlay.CreateChild("PlayerScreen")
        m.player.translation = [0, 0]
        m.player.ObserveField("ended", "onPlaybackEnded")
        m.player.ObserveField("failed", "onPlaybackFailed")
        m.player.ObserveField("menuRequested", "openPlayerOptions")
    end if
    m.episodeQueue = e
    if m.idLineup <> invalid
        m.idLineup.moving = false
        ' A skip's notice takes the same line (showPendingNotice), so the hint waits.
        if e.hint = true and fmt(m.pendingNotice) = "" then m.idLineup.told = true
    end if
    ' F31 — "Party play... plays things with the surprise tiles in the
    ' foreground". This path is shared by episodes, playlists, user channels,
    ' Channels and Party Play, and it hid only the SERIES screen — so every
    ' other origin left its own surface composited over the video. Hide them
    ' all, then show the player: the set of surfaces grows, and naming them
    ' one at a time is how this was missed.
    hideAllSurfaces()
    m.player.visible = true
    ' An ephemeral lineup (a party, a channel) writes NO bookmark.
    if e.ephemeral = true then m.player.archiveID = "" else m.player.archiveID = e.id
    ' The node is REUSED across launches: both fields are written at every
    ' launch site, or a Party's menu would follow the next film.
    m.player.ephemeral = (e.ephemeral = true)
    m.player.currentID = e.id
    m.player.muted = (e.muted = true)
    m.player.bifUrl = ""
    ' The spine this episode belongs to, so Continue Watching can borrow its
    ' poster — an episode has none of its own in the web index. It rides in
    ' the request: reading it off m.series named whatever series screen was
    ' last built, so a playlist's film was filed under an unrelated show.
    own = ""
    if e.owner <> invalid then own = fmt(e.owner)
    m.player.progressOwner = own
    t = fmt(e.title)
    if t = "" and d.canonicalTitle <> invalid then t = fmt(d.canonicalTitle)
    if own <> "" then m.player.progressTitle = t else m.player.progressTitle = ""
    ' Resume only a bookmark that is RESUMABLE. A finished episode (>= 95%)
    ' started at its credits, which then ended it at once and skipped on.
    posn = awGetProgress(e.id)
    if awIsResumable(posn, awGetDuration(e.id)) then m.player.startAt = posn else m.player.startAt = 0
    ' A ROOM starts where the room is, not where this viewer left off.
    if e.roomCode <> invalid then m.player.startAt = Int(e.roomStart)
    if t = "" then t = e.id
    m.player.playTitle = t
    m.player.playMeta = e.meta
    m.player.captionUrl = ""
    m.player.lineupPlace = fmt(e.place)
    m.player.lineupHint = (e.hint = true)
    setChromeVisible(false)
    m.player.playUrl = u
    if e.roomCode <> invalid then m.player.roomCode = e.roomCode else m.player.roomCode = ""
    showPendingNotice()
    m.player.setFocus(true)
    if e.origin <> invalid and e.origin <> ""
        m.cameFrom = e.origin
    else if e.fromLibrary = true
        m.cameFrom = "library"
    else
        m.cameFrom = "series"
    end if
    m.route = "player"
    print "AWFOCUS player (queued "; e.id; " from "; m.cameFrom; " ephemeral="; (e.ephemeral = true); ")"
end sub

' Weaves the pool's vintage commercials between programmes. One or two per
' break, never more: this is a period detail, not a revenue model, and a
' viewer who wanted three minutes of adverts would not be here.
function weaveBreaks(t as Object) as Object
    items = [{ url: t.url, title: t.title, meta: t.meta, startAt: t.startAt, isAd: false }]
    if t.queue = invalid then return items
    ads = []
    if m.chtask <> invalid and m.chtask.channels <> invalid and m.chtask.channels.ads <> invalid
        ads = m.chtask.channels.ads
    end if
    wantAds = awGetSetting("breaks", true)
    for each q in t.queue
        if wantAds and ads.Count() > 0
            n = 1
            if Rnd(2) = 2 then n = 2
            for k = 1 to n
                a = ads[Rnd(ads.Count()) - 1]
                if a[3] <> invalid and a[3] <> ""
                    items.Push({ url: fmt(a[3]), title: fmt(a[1]),
                                 meta: t.channel + "  ·  break", startAt: 0, isAd: true })
                end if
            end for
        end if
        items.Push({ url: q.url, title: q.title, meta: t.channel + "  ·  live", startAt: 0, isAd: false })
    end for
    return items
end function

sub playChannelItem()
    q = m.chQueue
    if q = invalid or q.index >= q.items.Count()
        m.chQueue = invalid
        closePlayer()
        return
    end if
    it = q.items[q.index]
    if m.player = invalid
        m.player = m.overlay.CreateChild("PlayerScreen")
        m.player.translation = [0, 0]
        m.player.ObserveField("ended", "onPlaybackEnded")
        m.player.ObserveField("failed", "onPlaybackFailed")
        m.player.ObserveField("menuRequested", "openPlayerOptions")
    end if
    hideAllSurfaces()
    m.player.visible = true
    ' A channel NEVER writes resume progress — not the programme and certainly
    ' not the advert.
    m.player.archiveID = ""
    m.player.ephemeral = false : m.player.currentID = ""   ' urls only, no id to open
    m.player.progressOwner = "" : m.player.progressTitle = ""
    m.player.muted = false : m.player.roomCode = ""
    m.player.bifUrl = ""
    m.player.startAt = it.startAt
    m.player.playTitle = it.title
    m.player.playMeta = it.meta
    m.player.captionUrl = ""
    setChromeVisible(false)
    m.player.playUrl = it.url
    showPendingNotice()
    m.player.setFocus(true)
    m.cameFrom = "channels"
    m.route = "player"
    print "AWCH play "; q.index + 1; "/"; q.items.Count(); " ad="; it.isAd; " "; it.title
end sub

sub openChannels()
    if m.channels = invalid
        m.channels = m.overlay.CreateChild("ChannelsScreen")
        m.channels.translation = [m.t.railW, 0]
        m.channels.ObserveField("tune", "onTune")
        m.channels.ObserveField("chosen", "onChannelItemChosen")
        m.channels.ObserveField("exitLeft", "focusRail")
        m.channels.ObserveField("retry", "retryChannels")
    end if
    hideAllSurfaces()
    m.channels.visible = true
    m.rail.focusOn = false
    m.route = "channels"
    print "AWFOCUS channels"
    if m.chtask = invalid or m.chtask.status = "error"
        retryChannels()
    else if m.chtask.status = "ready"
        ' Painted on EVERY visit: the guide is a clock, and a task that had
        ' only ever fed a Cartoon Marathon had never painted it at all, so
        ' Channels opened empty for the rest of the session.
        m.channels.callFunc("showChannels", m.chtask.channels)
        refocus(m.channels)
    else
        refocus(m.channels)
    end if
end sub

' A guide that could not load asks again on the next visit or on OK; the task
' is rebuilt because a finished Task node cannot be run twice.
sub retryChannels()
    m.chtask = CreateObject("roSGNode", "ChannelsTask")
    m.chtask.ObserveField("status", "onChannelsLoaded")
    m.chtask.control = "RUN"
end sub

sub onChannelsLoaded()
    if m.chtask.status = "loading" or m.chtask.status = "" then return
    if m.pendingMarathon = true
        m.pendingMarathon = false
        if m.chtask.status = "ready" then buildMarathon()
        ' The guide was never painted from this task; Channels paints it on
        ' its next visit (openChannels).
        return
    end if
    if m.channels = invalid then return
    if m.chtask.status = "ready"
        m.channels.callFunc("showChannels", m.chtask.channels)
        if m.route = "channels" then refocus(m.channels)
    else
        m.channels.callFunc("showChannels", invalid)
    end if
end sub

sub closeChannels()
    if m.channels <> invalid
        m.channels.visible = false
        m.channels.focusOn = false
    end if
    m.content.visible = true
    if m.home <> invalid then m.home.onScreen = true
end sub

sub onChannelItemChosen()
    id = m.channels.chosen
    if id <> invalid and id <> "" then openDetail(id)
end sub

' A channel plays through the SAME player, but it must never write a resume
' position: a channel is a clock, and "continue watching" a clock is nonsense.
sub onTune()
    t = m.channels.tune
    if t = invalid then return
    if t.userChannel = true
        ask("userch", { qType: fmt(t.type), qDecade: Int(t.decade), qSort: "shuffle" })
        return
    end if
    if t.url = invalid or t.url = "" then return
    ' The channel becomes a queue: this programme, then a commercial break, then
    ' the next programme, and so on. The ads have shipped in channel-pools.json
    ' since the guide was built and nothing had ever played one.
    m.chQueue = { items: weaveBreaks(t), index: 0, channel: t.channel }
    ' Print the shape of the woven lineup. Waiting for a 43-minute programme to
    ' end is not a test; the composition is what can actually be checked.
    shape = ""
    nAds = 0
    for i = 0 to m.chQueue.items.Count() - 1
        if m.chQueue.items[i].isAd
            shape = shape + "a"
            nAds = nAds + 1
        else
            shape = shape + "P"
        end if
    end for
    print "AWCH lineup "; m.chQueue.items.Count(); " items, "; nAds; " ads: "; shape
    playChannelItem()
end sub

' Cartoon Mode reuses the Collections surface — same shape, different rows.
sub openWall()
    if m.wall = invalid
        m.wall = m.overlay.CreateChild("WallScreen")
        m.wall.translation = [m.t.railW, 0]
        m.wall.ObserveField("exit", "closeWall")
    end if
    hideAllSurfaces()
    m.wall.visible = true
    m.rail.focusOn = false
    setChromeVisible(false)
    m.route = "wall"
    ask("wall", { qWall: true })
    print "AWFOCUS wall"
end sub

sub closeWall()
    if m.wall <> invalid
        m.wall.visible = false
        m.wall.focusOn = false
    end if
    setChromeVisible(true)
    m.content.visible = true
    if m.home <> invalid then m.home.onScreen = true
    openSurprise()
end sub

sub openCartoonMode()
    ' A Surprise door, so the rail says Surprise — it was left marking
    ' whatever surface came before (Channels, on the glass).
    if m.rail <> invalid then m.rail.syncID = "surprise"
    openShelfSurface()
    m.collections.callFunc("setHeading", { title: "Cartoon Mode",
        empty: "No cartoon characters have enough films for a shelf yet." })
    m.lastShelf = "cartoons"
    ask("shelves", { qCartoons: true })
end sub

' Shows the shelf surface WITHOUT deciding what goes in it. Collections and
' Cartoon Mode both use it; each then runs its own query. Sharing the whole
' function meant Cartoon Mode fired a collections query first, and that
' result cleared the cartoon flag before its own query ever ran — two
' requests in flight, one set of pending flags.
sub openShelfSurface()
    if m.collections = invalid
        m.collections = m.overlay.CreateChild("CollectionsScreen")
        m.collections.translation = [m.t.railW, 0]
        m.collections.ObserveField("chosen", "onCollectionChosen")
        m.collections.ObserveField("exitLeft", "focusRail")
    end if
    hideAllSurfaces()
    m.collections.visible = true
    m.rail.focusOn = false
    m.route = "collections"
    print "AWFOCUS collections"
    ' The caller asks for the rows (Cartoon Mode is the only one now). This
    ' used to fire a collections query of its own, which the cartoon query
    ' then had to outrun on the same shared record.
    refocus(m.collections)
end sub

' F16 — Collections is a grid of curated CARDS (ROKU-DESIGN §6.8, amended
' 2026-09-05), the tvOS CollectionsView shape. The shelf-per-collection
' surface duplicated Home almost row for row and now serves Cartoon Mode only.
sub openCollections()
    if m.colCards = invalid
        m.colCards = m.overlay.CreateChild("CollectionCardsScreen")
        m.colCards.translation = [m.t.railW, 0]
        m.colCards.ObserveField("chosen", "onCollectionCardChosen")
        m.colCards.ObserveField("exitLeft", "focusRail")
    end if
    hideAllSurfaces()
    m.colCards.visible = true
    m.rail.focusOn = false
    if m.rail <> invalid then m.rail.syncID = "collections"
    m.route = "colcards"
    print "AWFOCUS collections"
    ' Built once per session: 26 cards over a 27,000-row index is a real
    ' scan, and the membership cannot change while the channel is open.
    if m.cardsBuilt = true
        refocus(m.colCards)
    else
        ask("cards", { qCollectionCards: true })
    end if
end sub

sub onCollectionCardChosen()
    id = m.colCards.chosen
    if id = invalid or id = "" then return
    openCollectionBrowse(id, m.colCards.chosenTitle)
end sub

' A collection opens as the Browse grid with the collection as its heading
' and no chips — the membership is the filter. Back returns to the cards.
sub openCollectionBrowse(id as String, title as String)
    showBrowse()
    m.browse.callFunc("applyCollection", { id: id, title: title })
    refocus(m.browse)
    m.browseFrom = "colcards"
    print "AWFOCUS browse collection "; id
end sub

' The films of one Public Domain Day, from Surprise or Home's row.
sub openPublicDomain()
    from = m.route
    showBrowse()
    m.browse.callFunc("applyPublicDomain")
    refocus(m.browse)
    m.cameFrom = from
    m.browseFrom = from
    print "AWFOCUS browse public domain day"
end sub

sub showBrowse()
    if m.browse = invalid
        m.browse = m.overlay.CreateChild("BrowseScreen")
        m.browse.translation = [m.t.railW, 0]
        m.browse.service = m.svc
        m.browse.ObserveField("chosen", "onBrowseChosen")
        m.browse.ObserveField("exitLeft", "focusRail")
        m.browse.ObserveField("pickChip", "onBrowsePickChip")
    end if
    hideAllSurfaces()
    m.browse.visible = true
    m.rail.focusOn = false
    m.route = "browse"
end sub

sub closeCollections()
    if m.collections <> invalid
        m.collections.visible = false
        m.collections.focusOn = false
    end if
    if m.colCards <> invalid
        m.colCards.visible = false
        m.colCards.focusOn = false
    end if
    m.content.visible = true
    if m.home <> invalid then m.home.onScreen = true
end sub

sub onCollectionChosen()
    id = m.collections.chosen
    if id <> invalid and id <> "" then openDetail(id)
end sub

sub openLibrary()
    if m.library = invalid
        m.library = m.overlay.CreateChild("LibraryScreen")
        m.library.translation = [m.t.railW, 0]
        m.library.ObserveField("chosen", "onLibraryChosen")
        m.library.ObserveField("exitLeft", "focusRail")
    end if
    hideAllSurfaces()
    m.library.visible = true
    ' Rebuilt on every entry: the registry may have changed while the viewer
    ' was somewhere else in the app, and a stale Library is a lie about their
    ' own saves.
    requestUserItems()
    m.library.callFunc("showRows", libraryPayload())
    m.rail.focusOn = false
    refocus(m.library)
    m.route = "library"
    print "AWFOCUS library"
end sub

sub closeLibrary()
    m.libNotice = ""
    if m.library <> invalid
        m.library.visible = false
        m.library.focusOn = false
    end if
    m.content.visible = true
    if m.home <> invalid then m.home.onScreen = true
end sub

sub onLibraryChosen()
    id = m.library.chosen
    if id = invalid or id = "" then return
    if Left(id, 9) = "listplay:"
        startPlaylist(Mid(id, 10), false)
        return
    end if
    if Left(id, 12) = "listshuffle:"
        startPlaylist(Mid(id, 13), true)
        return
    end if
    ' openDetail already forwards a `series:` id to the series screen.
    openDetail(id)
end sub

sub openSearch()
    ' Choosing Search while ON Search keeps the query: the rail's own
    ' re-select (and a `go:search` door) used to wipe what was typed.
    if m.route = "search" and m.search <> invalid
        if m.search.visible
            m.rail.focusOn = false
            refocus(m.search)
            return
        end if
    end if
    if m.search = invalid
        m.search = m.overlay.CreateChild("SearchScreen")
        m.search.translation = [m.t.railW, 0]
        m.search.service = m.svc
        m.search.ObserveField("chosen", "onSearchChosen")
        m.search.ObserveField("door", "onSearchDoor")
        m.search.ObserveField("exitLeft", "focusRail")
        m.search.ObserveField("pickChip", "onSearchPickChip")
    end if
    hideAllSurfaces()
    m.search.visible = true
    m.rail.focusOn = false
    refocus(m.search)
    m.search.callFunc("resetSearch")
    m.route = "search"
    print "AWFOCUS search"
end sub

sub closeSearch()
    if m.search <> invalid
        m.search.visible = false
        m.search.focusOn = false
    end if
    m.content.visible = true
    if m.home <> invalid then m.home.onScreen = true
end sub

sub onSearchChosen()
    id = m.search.chosen
    if id <> invalid and id <> "" then openDetail(id)
end sub

' §6.4 — the doors. Four open Browse already scoped; Surprise opens a film.
sub onSearchDoor()
    d = m.search.door
    if d = invalid or d = "" then return
    print "AWROKU door "; d
    if d = "surprise"
        id = randomArchiveID()
        if id <> "" then openDetail(id)
        return
    end if
    ' Each door opens Browse ON its kind, not on the unfiltered tab.
    openBrowseFiltered(d, 0)
end sub

' Surprise picks from the rows Home already holds, which are the professionally
' presented titles — a random pick that lands on a blank card is a bad door.
function randomArchiveID() as String
    rows = m.task.rows
    if rows = invalid or rows.GetChildCount() = 0 then return ""
    r = rows.GetChild(Rnd(rows.GetChildCount()) - 1)
    if r = invalid or r.GetChildCount() = 0 then return ""
    it = r.GetChild(Rnd(r.GetChildCount()) - 1)
    if it = invalid then return ""
    return it.id
end function

sub onQueryResults()
    ' Routed by WHAT WAS ASKED. The results name the queryId they answer, and
    ' every request this scene makes recorded its purpose under its id (ask).
    ' The pending flags this replaces were cleared in each other's branches
    ' (lines pasted from init), so one reply could be taken by the wrong
    ' handler and the next consumed by none.
    res = m.svc.results
    if res = invalid then return
    if not res.HasField("awQid") then return
    rid = res.awQid
    ' One notification can arrive after its node has already been replaced
    ' by the next reply; that reply is handled once, by whichever runs first.
    if m.lastResultsId <> invalid
        if rid <= m.lastResultsId then return
    end if
    m.lastResultsId = rid
    total = res.awTotal
    kind = m.qKinds[fmt(rid)]
    ' Anything older was served as part of this one, or superseded by it, and
    ' will never be answered on its own.
    stale = []
    for each k in m.qKinds
        if Int(Val(k)) <= rid then stale.Push(k)
    end for
    for each k in stale
        m.qKinds.Delete(k)
    end for
    if kind = invalid then kind = ""
    if kind = "chcheck"
        if m.channels = invalid then return
        if total = 0
            m.channels.callFunc("sayNoMatch", "Nothing in the catalog matches that combination — a wider one will.")
        else
            m.channels.callFunc("sayNoMatch", "Channel created — " + fmt(total) + " films match.")
        end if
        return
    end if
    if kind = "wall"
        if m.wall = invalid or m.route <> "wall" then return
        m.wall.callFunc("showWall", res)
        refocus(m.wall)
        return
    end if
    if kind = "party"
        ids = []
        names = []
        if res <> invalid
            for i = 0 to res.GetChildCount() - 1
                ids.Push(res.GetChild(i).id)
                names.Push(res.GetChild(i).title)
            end for
        end if
        if ids.Count() > 0
            m.surpriseLineup = true
            m.cameFrom = "surprise"
            startIDLineup(ids, "surprise", "party", names)
        end if
        return
    end if
    if kind = "userch"
        q = []
        names = []
        if res <> invalid
            for i = 0 to res.GetChildCount() - 1
                it = res.GetChild(i)
                q.Push(it.id)
                names.Push(it.title)
                if q.Count() >= 20 then exit for
            end for
        end if
        if q.Count() = 0
            print "AWCH user channel matched nothing"
            if m.channels = invalid then return
            ' refocus FIRST: it repaints the focused channel, which would
            ' overwrite the message with the default description a frame later.
            refocus(m.channels)
            m.channels.callFunc("sayNoMatch", "Nothing in the catalog matches this channel — a wider combination will.")
            return
        end if
        ' Urls are resolved as the queue advances, the same way a playlist does
        ' — 20 shard fetches to start one film would be absurd.
        startIDLineup(q, "channels", "channel", names)
        return
    end if
    if Left(kind, 5) = "like:"
        ' Only for the film still on Detail: a slow reply must not fill the
        ' next film's shelf with the last one's neighbours.
        if m.detail = invalid then return
        if m.detail.item = invalid then return
        if m.detail.item.id <> Mid(kind, 6) then return
        m.detail.callFunc("showLike", res)
        return
    end if
    if kind = "random"
        onRandomPicked(res)
        return
    end if
    if kind = "cards"
        m.cardsBuilt = true
        if m.colCards <> invalid
            m.colCards.callFunc("showCards", res, total)
            if m.route = "colcards" then refocus(m.colCards)
        end if
        return
    end if
    if kind = "shelves"
        if m.collections = invalid then return
        m.collections.callFunc("showResults", res, total)
        if m.route = "collections" then refocus(m.collections)
        return
    end if
    if kind <> "" then return
    ' Not one of the scene's: Browse's or Search's own submit.
    if m.browse <> invalid and m.browse.visible
        m.browse.callFunc("showResults", res, total)
    end if
    if m.search <> invalid and m.search.visible
        m.search.callFunc("showResults", res, total)
    end if
end sub

sub onBrowseChosen()
    id = m.browse.chosen
    if id <> invalid and id <> "" then openDetail(id)
end sub

' §2.5 — depth is at most 2: rail → surface → item. Detail and the player are
' overlays over the shell rather than a growing stack, which is what keeps
' Back's meaning simple (§2.6).
' Home's last two rows are DOORS, not films: their ids carry the filter to
' apply rather than an archive.org identifier.
function routeTile(id as String) as Boolean
    if Left(id, 12) = "browse:type:"
        openBrowseFiltered(Mid(id, 13), 0)
        return true
    end if
    if id = "browse:publicdomain"
        openPublicDomain()
        return true
    end if
    if Left(id, 14) = "browse:decade:"
        openBrowseFiltered("", Int(Val(Mid(id, 15))))
        return true
    end if
    return false
end function

sub onChosen()
    id = m.home.chosen
    if id = invalid or id = "" then return
    if routeTile(id) then return
    openDetail(id)
end sub

' A `series:` id names a show, not a file. Routing one to the film Detail
' screen produced a page with no url and a Play button that could not work —
' the TV surface dead-ended there for its whole existence.
sub openDetail(archiveID as String)
    if Left(archiveID, 7) = "series:"
        openSeries(Mid(archiveID, 8))
        return
    end if
    ' Only a NEW Detail records where it came from. Detail replacing itself
    ' (More Like This) kept cameFrom but reset cameFromBrowse, so Back from
    ' the second film skipped the Browse grid the first was opened from.
    if m.route <> "detail"
        m.detailFrom = m.route
        m.cameFromBrowse = (m.route = "browse")
    end if
    ' A deep link arms autoplay AFTER this call (startDeepLink); every other
    ' open is a page the viewer browses to.
    m.autoPlay = false
    m.surpriseLineup = false
    ' A surface that paints over the whole content column must clear the
    ' status label, or a stale line sits under the synopsis forever.
    m.loading.visible = false
    it = findItem(archiveID)
    if it = invalid and m.deepLinkItem <> invalid and m.deepLinkItem.id = archiveID
        it = m.deepLinkItem
    end if
    ' Still nothing? Ask the SERVICE, which holds the whole index in memory.
    '
    ' findItem walks the surfaces this app happens to have built — the hero
    ' pool, Home's shelves, the last query's results — so every new SOURCE of
    ' ids arrives as the same bug: Detail opens with no film, and Play has
    ' nothing to play. It was the channel guide (F28), then More Like This,
    ' then the hero row, and now the channel guide again from a third source,
    ' channel-pools.json, which findItem was never going to see either.
    ' Patching it per source is how it kept coming back; resolving the id is
    ' the fix. The lookup is one pass over an already-parsed array.
    if it = invalid
        m.pendingDetailID = archiveID
        m.svc.lookupId = archiveID
        print "AWDETAIL resolving "; archiveID; " from the index"
    end if
    if m.detail = invalid
        m.detail = m.overlay.CreateChild("DetailScreen")
        m.detail.translation = [m.t.railW, 0]
        m.detail.ObserveField("play", "onPlay")
        m.detail.ObserveField("showMore", "onDetailMore")
        m.detail.ObserveField("wantLike", "onWantLike")
        m.detail.ObserveField("chosen", "onDetailChosen")
        m.detail.ObserveField("exitLeft", "focusRail")
    end if
    ' The overlay must actually COVER: with Home still composited beneath it,
    ' Home's own hero title and rows read through the scrim as ghosts.
    m.content.visible = false
    if m.browse <> invalid then m.browse.visible = false
    if m.search <> invalid then m.search.visible = false
    if m.library <> invalid then m.library.visible = false
    if m.collections <> invalid then m.collections.visible = false
    if m.channels <> invalid then m.channels.visible = false
    if m.series <> invalid then m.series.visible = false
    if m.surprise <> invalid then m.surprise.visible = false
    if m.colCards <> invalid then m.colCards.visible = false
    if m.wall <> invalid
        m.wall.visible = false
        m.wall.focusOn = false
    end if
    m.detail.visible = true
    m.detail.item = it
    m.detail.detail = {}
    ' The hero kept rotating (and fetching art) under Detail, so a viewer
    ' came back to a different film than they left. Measured in the trace:
    ' AWHERO index advanced 8 s after Detail opened.
    m.home.onScreen = false
    m.home.focusOn = false
    m.rail.focusOn = false
    ' refocus(), never `focusOn = true`. On the SECOND visit the field is
    ' already true, onChange does not fire, and `setFocus` on a Group does
    ' nothing — so Detail draws with its buttons unreachable and every press
    ' falls through to the Scene. Silent failure #18, in a path that predates
    ' the helper.
    refocus(m.detail)
    m.route = "detail"
    print "AWFOCUS detail "; archiveID

    ' An episode or lineup request still pending is abandoned: this Detail is
    ' what the viewer asked for last.
    m.pendingEpisode = invalid
    runDetail(archiveID)
end sub

' The shard lookup can fail — a spine can name an episode the detail shards
' do not carry (13 Demon Street does). Nothing observed `status`, so the
' viewer pressed Select on an episode and NOTHING happened, with the reason
' sitting in a console they cannot read.
sub onDetailTaskStatus()
    if m.dtask.status <> "error" then return
    print "AWROKU detail task error for "; m.dtask.archiveID
    m.autoPlay = false
    e = m.pendingEpisode
    m.pendingEpisode = invalid
    if e <> invalid
        if e.roomCode <> invalid
            showRoomProblem("That room is watching a film this Roku cannot play.")
            return
        end if
    end if
    ' An id lineup (a playlist, a party, a user channel) skips its dead film.
    ' It used to fall through to the episode queue below, which only exists
    ' once something has played, so a lineup whose FIRST film was dead
    ' simply stopped.
    if e <> invalid and m.idLineup <> invalid
        if skipLineupItem() then return
        ' The lineup ran out on a dead film: leave the finished one too.
        m.idLineup = invalid
        if m.route = "player" then closePlayer()
        noticeOnRoute("That title would not play.")
        return
    end if
    q = m.episodeQueue
    if e <> invalid and q <> invalid
        if q.queue <> invalid and e.index <> invalid
            ' Inside a queue a dead item skips rather than ending the run — the
            ' rule the channel queue already follows.
            nxt = e.index + 1
            if nxt < q.queue.Count()
                print "AWSER skipping unresolvable episode, advancing to "; nxt
                startEpisode(queueStep(q, nxt))
                return
            end if
        end if
    end if
    if m.route = "series" and m.series <> invalid
        m.series.callFunc("showNotice", "This episode would not play. Try again later.")
        refocus(m.series)
    else if m.detail <> invalid and m.route = "detail"
        ' "Try another copy from More" only where More has a film to act on.
        if m.detail.item = invalid
            m.detail.toast = "This title could not be loaded."
        else
            m.detail.toast = "This title could not be loaded. Try another version from More."
        end if
    end if
end sub

sub onDetailLoaded()
    d = m.dtask.detail
    if d = invalid then return
    ' The record names the id it is for (DetailTask). Anything but the id
    ' asked for LAST is a reply to a request the viewer has moved on from.
    if d.id = invalid or d.id <> m.wantDetailID
        print "AWDETAIL stale shard ignored for "; d.id
        return
    end if
    ' The episode path borrows the same task, so it is claimed FIRST and
    ' consumed — otherwise an episode's payload would repaint the film Detail
    ' screen sitting behind it.
    if m.pendingEpisode <> invalid
        if m.pendingEpisode.id = d.id then playPendingEpisode(d)
        return
    end if
    if m.detail <> invalid then m.detail.detail = d
    tryAutoPlay()
end sub

' Direct-to-Play. Roku certification wants a deep link to land ON the content,
' not next to it. That needs BOTH halves: the shard (the url) and the index row
' (the item the player is named from). A cold-start link now fetches the shard
' at once instead of waiting for the index, so whichever arrives second plays.
sub tryAutoPlay()
    if m.autoPlay <> true then return
    if m.detail = invalid then return
    d = m.detail.detail
    if d = invalid then return
    if d.id = invalid then return
    it = m.detail.item
    if it = invalid
        ' The index lookup is still out: it calls back here when it lands.
        if m.pendingDetailID <> "" then return
        m.autoPlay = false
        print "AWDEEP autoplay ABANDONED — "; d.id; " is not in the index"
        return
    end if
    m.autoPlay = false
    if d.url <> invalid and d.url <> ""
        print "AWDEEP autoplay "; d.id
        m.detail.play = d.url
    else
        print "AWDEEP autoplay ABANDONED — no playable url for "; d.id
    end if
end sub

' ---- deep links -----------------------------------------------------------
'
' The catalog may not be parsed yet on a cold start, and a link that arrives
' first must not be dropped: it waits for the service and runs from onSvcReady.
sub onDeepLink()
    id = m.top.deepLinkContentId
    if id = invalid or id = "" then return
    if id = "selftest:store"
        print awStoreSelfTest()
        return
    end if
    ' Jump straight to a surface. Every test so far has had to walk the rail
    ' with counted key presses, and a miscount looks exactly like a bug —
    ' twice it sent me hunting defects that were only my own choreography.
    ' A viewer never sees this; a harness needs it.
    if id = "go:cartoonmode"
        openCartoonMode()
        return
    end if
    if id = "go:wall"
        openWall()
        return
    end if
    ' Harness: `selftest:bif=<url>` attaches a BIF to the next film played,
    ' so a generated trick-play file can be measured on the glass.
    if Left(id, 13) = "selftest:bif="
        m.devBif = Mid(id, 14)
        print "AWBIF armed "; m.devBif
        return
    end if
    if Left(id, 3) = "go:"
        onRailSelectedID(Mid(id, 4))
        return
    end if
    ' Home as it is from December 26 to January 8.
    if id = "selftest:season"
        if not m.global.HasField("awSeason") then m.global.AddField("awSeason", "boolean", false)
        refreshAll()
        return
    end if
    ' As if the channel had been left open for a day: refreshed at once, as after
    ' sleep, or by the clock once nobody has pressed a key for ten minutes.
    if id = "selftest:old"
        m.loadedAt = now() - 86400
        return
    end if
    if id = "selftest:stale"
        m.loadedAt = now() - 86400
        m.lastTick = m.loadedAt
        onAge()
        return
    end if
    if id = "selftest:copyplan"
        print awCopyPlanSelfTest()
        return
    end if
    ' Every player this session is silent: a test may not be heard in the house.
    if id = "selftest:mute"
        if not m.global.HasField("awMute") then m.global.AddField("awMute", "boolean", false)
        m.global.awMute = true
        print "AWPLAY muted for this session"
        return
    end if
    ' The first N copies of every film played are not there, until set to 0.
    if Left(id, 20) = "selftest:failcopies="
        if not m.global.HasField("awFailCopies") then m.global.AddField("awFailCopies", "integer", false)
        m.global.awFailCopies = Int(Val(Mid(id, 21)))
        if m.global.awFailCopies = 0 then awWriteKey("copies", "")
        print "AWCOPY first copies to fail: "; m.global.awFailCopies
        return
    end if
    ' Every copy stops moving N seconds in.
    if Left(id, 16) = "selftest:freeze="
        if not m.global.HasField("awFreeze") then m.global.AddField("awFreeze", "integer", false)
        m.global.awFreeze = Int(Val(Mid(id, 17)))
        print "AWCOPY freeze at "; m.global.awFreeze
        return
    end if
    ' A test's own bookmark, taken back.
    if Left(id, 16) = "selftest:forget="
        awClearProgressFor(Mid(id, 17))
        print "AWPLAY forgot "; Mid(id, 17)
        return
    end if
    if id = "selftest:report"
        print awReport(m.top, m.route)
        return
    end if
    if id = "selftest:layout"
        ' Audits whatever is on screen right now, so the harness can walk the
        ' app and measure each surface as it arrives at it.
        print awAuditLayout(m.top, m.route)
        return
    end if
    print "AWDEEP contentId="; id; " mediaType="; m.top.deepLinkMediaType
    ' Straight to Detail. The shard fetch starts NOW, beside the index load,
    ' rather than after it: on a Roku 2 XD the index alone is 13 s, and a
    ' certification deep link waited all of it before asking for the url.
    ' openDetail resolves the row from the index on its own (lookupId is
    ' answered as soon as the service has parsed it), and tryAutoPlay plays
    ' once both halves are in.
    m.deepLinkItem = invalid
    startDeepLink(id)
end sub

' The service could not fetch the index; it keeps trying (CatalogService),
' and a surface waiting on it says so instead of sitting empty.
sub onSvcError()
    e = m.svc.loadError
    if e = invalid or e = "" then return
    print "AWSVC error "; e
    if m.browse <> invalid
        if m.browse.visible then m.browse.callFunc("showUnavailable")
    end if
    if m.search <> invalid
        if m.search.visible then m.search.callFunc("showUnavailable")
    end if
end sub

sub onSvcReady()
    if m.queuedDeepLink <> invalid and m.queuedDeepLink <> ""
        id = m.queuedDeepLink
        m.queuedDeepLink = ""
        m.pendingDeepLink = id
        m.svc.lookupId = id
    end if
end sub

' A single-id lookup answers on its OWN field, never through the query bag.
' The query fields are one shared record served once per queryId, and the
' service runs only the NEWEST id — so a deep link that arrived on a cold
' start alongside Continue Watching's resolveIds was merged into one query,
' dispatched as the ids branch, and its answer consumed by the user-items
' handler. Roku certification saw exactly that: "redirects to the channel's
' home screen instead of playing the video" (Search Beta, 2026-09-17).
sub onLookup()
    root = m.svc.lookupResult
    if root = invalid then return
    id = root.id
    found = invalid
    if root.GetChildCount() > 0 then found = root.GetChild(0)
    if m.pendingDeepLink <> invalid and m.pendingDeepLink = id
        m.pendingDeepLink = ""
        m.deepLinkItem = found
        startDeepLink(id)
        return
    end if
    if m.pendingDetailID <> invalid and m.pendingDetailID = id
        m.pendingDetailID = ""
        if found = invalid
            print "AWDETAIL could not resolve "; id
            ' Decision 085: a merged-away id forwards to its survivor. Asked
            ' only on a miss, so aliases.json (~470 KB) is fetched by the few
            ' launches that need it. Autoplay waits for the answer.
            if m.route = "detail" and m.wantDetailID = id
                askAlias(id)
                return
            end if
        else if m.detail <> invalid and m.route = "detail" and m.detail.item = invalid and m.wantDetailID = id
            ' Only if the viewer is still on the film they asked for — a slow
            ' lookup must never repaint a Detail they have already left.
            m.detail.item = found
            print "AWDETAIL resolved "; id
        end if
        tryAutoPlay()
    end if
end sub

sub askAlias(id as String)
    if m.atask <> invalid then m.atask.UnobserveField("target")
    m.aliasFor = id
    m.aliasPlay = (m.autoPlay = true)
    ' Held, not abandoned, while the alias is asked.
    m.pendingDetailID = id
    m.atask = CreateObject("roSGNode", "AliasTask")
    m.atask.ObserveField("target", "onAliasAnswered")
    m.atask.archiveID = id
    m.atask.control = "RUN"
end sub

sub onAliasAnswered()
    target = m.atask.target
    id = m.aliasFor
    if m.pendingDetailID = id then m.pendingDetailID = ""
    if m.route <> "detail" or m.wantDetailID <> id
        m.autoPlay = false
        return
    end if
    if target = invalid or target = "" or target = id
        if m.detail.item = invalid and m.dtask.status = "error" then m.detail.callFunc("showMissing")
        tryAutoPlay()
        return
    end if
    print "AWDETAIL "; id; " was merged into "; target
    replay = m.aliasPlay
    openDetail(target)
    m.autoPlay = replay
end sub

sub startDeepLink(id as String)
    ' A link can arrive at any moment, including mid-film. Tearing the player
    ' down first also writes the final bookmark, so the abandoned film is
    ' resumable rather than silently losing the last few seconds.
    if m.route = "player" then closePlayer()
    ' A film Roku has never heard of still opens: the shard is fetched by id,
    ' and an unknown id fails on the Detail screen with a reason rather than
    ' on a blank one.
    mt = LCase(m.top.deepLinkMediaType)
    openDetail(id)
    ' Roku sends tvSpecial for a one-off programme and requires it to play
    ' directly, exactly like a movie ("Deep linking", MediaType behavior).
    ' The search feed emits that type once this build is the one in the
    ' store (build_roku_search_feed.py --tv-specials). Armed AFTER openDetail,
    ' which disarms it for every ordinary open.
    m.autoPlay = (mt = "movie" or mt = "episode" or mt = "shortformvideo" or mt = "tvspecial")
end sub

' Walk the rows we already hold rather than re-querying: the Home content tree
' IS the model, and Detail is opened from it.
function findItem(archiveID as String) as Object
    ' The HERO POOL FIRST. It is a separate tree from the shelves
    ' (m.task.hero, not m.task.rows), and since F24 the hero is drawn from
    ' 843 popular films rather than from the curated shelves — so most hero
    ' films are NOT on any Home row and this function returned invalid for them.
    ' DetailScreen.onItem returns early on an invalid item, so Detail kept
    ' whatever was on it: no poster, no backdrop, and a Play button carrying
    ' no film. That is both of the owner's reports, from one cause.
    if m.task <> invalid and m.task.hero <> invalid
        hero = m.task.hero
        for i = 0 to hero.GetChildCount() - 1
            it = hero.GetChild(i)
            if it.id = archiveID then return it
        end for
    end if
    rows = m.task.rows
    if rows = invalid then return invalid
    for i = 0 to rows.GetChildCount() - 1
        row = rows.GetChild(i)
        for j = 0 to row.GetChildCount() - 1
            it = row.GetChild(j)
            if it.id = archiveID then return it
        end for
    end for
    if m.svc <> invalid and m.svc.results <> invalid
        res = m.svc.results
        for i = 0 to res.GetChildCount() - 1
            it = res.GetChild(i)
            if it.id = archiveID then return it
        end for
    end if
    return invalid
end function

' The film owns the screen. Leaving the rail and the overhang composited over
' playback is the same defect Decision 103 records on Android, where the tab
' bar rode into the PiP tile: chrome that is right for browsing is never right
' over a picture.
sub setChromeVisible(on as Boolean)
    m.rail.visible = on
end sub

sub onPlay()
    url = m.detail.play
    if url = invalid or url = "" then return
    ' Detail can raise play with no item behind it (1.0.77, MainScene.brs(2794)).
    if m.detail.item = invalid then return
    if m.player = invalid
        m.player = m.overlay.CreateChild("PlayerScreen")
        ' Full-bleed: the player is NOT inset by the rail, because the rail is
        ' not on screen while it plays.
        m.player.translation = [0, 0]
        m.player.ObserveField("ended", "onPlaybackEnded")
        m.player.ObserveField("failed", "onPlaybackFailed")
        m.player.ObserveField("menuRequested", "openPlayerOptions")
    end if
    m.player.visible = true
    m.detail.visible = false
    m.player.archiveID = m.detail.item.id
    m.player.ephemeral = false : m.player.currentID = m.detail.item.id
    m.player.progressOwner = "" : m.player.progressTitle = ""
    m.player.muted = false : m.player.roomCode = ""
    ' Trick-play thumbnails by convention: a film the index flags (`bif`,
    ' column 15, schema 12+) has `archivewatch-bifs/<id>.bif` on archive.org.
    ' The flag exists so no play ever pays a HEAD probe for a file that is
    ' not there. The harness door overrides it for measurement.
    m.player.bifUrl = ""
    it = m.detail.item
    if it <> invalid and it.HasField("awBif")
        if it.awBif = true then m.player.bifUrl = "https://archive.org/download/archivewatch-bifs/" + it.id + ".bif"
    end if
    if m.devBif <> invalid and m.devBif <> "" then m.player.bifUrl = m.devBif
    m.player.startAt = m.detail.playFrom
    m.player.playTitle = m.detail.item.title
    m.player.playMeta = m.detail.item.SHORTDESCRIPTIONLINE1
    m.player.captionUrl = m.detail.captionUrl
    setChromeVisible(false)
    m.player.playUrl = url
    m.player.setFocus(true)
    ' Back from a film started HERE is this Detail, wherever Detail itself
    ' came from. A Detail opened from Library used to send Back from the film
    ' straight past the Detail to Library.
    m.cameFrom = "detail"
    m.route = "player"
    print "AWFOCUS player"
end sub

' §6.6 / §2.6 — the end of a film returns the viewer where they came from.
' Stranded on a dead screen is not a state.
sub onPlaybackFailed()
    msg = m.player.failed
    if msg = invalid or msg = "" then return
    print "AWPLAY failed-notice "; msg
    ' Inside a lineup a copy that will not play SKIPS, the rule a dead id
    ' already follows; the next film carries a line saying why it began.
    skipped = "The last film would not play — archive.org would not serve it."
    if m.lineup <> invalid
        if m.lineup.index + 1 < m.lineup.urls.Count()
            m.lineup.index = m.lineup.index + 1
            m.pendingNotice = skipped
            playLineup()
            return
        end if
    end if
    if m.chQueue <> invalid
        if m.chQueue.index + 1 < m.chQueue.items.Count()
            m.chQueue.index = m.chQueue.index + 1
            m.pendingNotice = skipped
            playChannelItem()
            return
        end if
    end if
    if m.idLineup <> invalid
        ' The hint went to a title that never played.
        if m.player.lineupHint then m.idLineup.told = false
        m.pendingNotice = skipped
        if skipLineupItem() then return
        m.pendingNotice = ""
    end if
    q = m.episodeQueue
    if q <> invalid and m.idLineup = invalid and m.lineup = invalid and m.chQueue = invalid
        if q.queue <> invalid and q.index <> invalid
            if q.index + 1 < q.queue.Count()
                m.pendingNotice = skipped
                startEpisode(queueStep(q, q.index + 1))
                return
            end if
        end if
    end if
    closePlayer()
    noticeOnRoute(msg)
end sub

' The notice goes to the surface the viewer LANDS on. It went to Detail
' always, so a film failing from a series, a channel or a playlist told
' nobody: Detail was hidden behind wherever Back had gone.
sub noticeOnRoute(msg as String)
    if m.route = "detail" and m.detail <> invalid
        m.detail.toast = msg
    else if m.route = "series" and m.series <> invalid
        m.series.callFunc("showNotice", msg)
    else if m.route = "channels" and m.channels <> invalid
        m.channels.callFunc("sayNoMatch", msg)
    else if m.route = "library" and m.library <> invalid
        m.libNotice = msg
        m.library.callFunc("showRows", libraryPayload())
    else
        print "AWPLAY notice with nowhere to show it (route="; m.route; "): "; msg
    end if
end sub

' A skip's notice, on the film that replaced the one that failed. Written
' after playUrl, because a new url resets the player's notice line.
sub showPendingNotice()
    if m.pendingNotice = invalid or m.pendingNotice = "" then return
    if m.player <> invalid then m.player.callFunc("showNotice", m.pendingNotice)
    m.pendingNotice = ""
end sub

sub onPlaybackEnded()
    if m.player = invalid or not m.player.ended then return
    if m.lineup <> invalid
        m.lineup.index = m.lineup.index + 1
        playLineup()
        return
    end if
    if m.chQueue <> invalid
        m.chQueue.index = m.chQueue.index + 1
        playChannelItem()
        return
    end if
    if m.idLineup <> invalid
        m.idLineup.dir = 1
        m.idLineup.index = m.idLineup.index + 1
        playIDLineup()
        return
    end if
    q = m.episodeQueue
    if q <> invalid and awGetSetting("autoplay", true)
        nxt = q.index + 1
        if nxt < q.queue.Count()
            print "AWSER autoplay next episode "; q.queue[nxt]
            startEpisode(queueStep(q, nxt))
            return
        end if
    end if
    closePlayer()
end sub

sub closePlayer()
    if m.player = invalid then return
    m.episodeQueue = invalid
    m.lineup = invalid
    m.idLineup = invalid
    m.chQueue = invalid
    m.player.callFunc("stopPlayback")
    m.player.visible = false
    ' The node is reused by every launch site. A Party's mute and a room's
    ' code outlived the film they belonged to: the next film chosen on
    ' Detail started silent, and a guest who left a room kept following it.
    m.player.muted = false
    m.player.roomCode = ""
    m.player.lineupPlace = ""
    ' Cleared because `playUrl` only fires on a CHANGE: pressing Play on the
    ' same film again would otherwise start nothing.
    m.player.playUrl = ""
    m.pendingEpisode = invalid
    m.pendingNotice = ""
    setChromeVisible(true)
    ' Continue Watching has changed, but Home is drawn again when it is next
    ' shown: done here, behind the film's own page, it took 6 to 9 s on a Roku 2
    ' XD and at times ended the channel.
    m.homeStale = true

    ' A channel has no Detail screen to go back to. Returning to one anyway
    ' left the viewer on a BLANK screen with the rail focused — nothing hidden
    ' was ever shown again. Where the player was entered from decides where
    ' Back lands, which is the same rule every other surface here follows.
    if m.cameFrom = "library" and m.library <> invalid
        requestUserItems()
        m.library.visible = true
        m.library.callFunc("showRows", libraryPayload())
        refocus(m.library)
        m.route = "library"
        return
    end if
    if m.cameFrom = "series" and m.series <> invalid
        m.series.visible = true
        m.series.callFunc("refreshProgress")
        refocus(m.series)
        m.route = "series"
        print "AWFOCUS series (from player)"
        return
    end if
    if m.cameFrom = "channels" and m.channels <> invalid
        m.channels.visible = true
        refocus(m.channels)
        m.route = "channels"
        print "AWFOCUS channels (from player)"
        return
    end if
    ' A party or marathon started from a Surprise door has no Detail under
    ' it: it returns to the doors. A film opened from a door still returns
    ' to its Detail (surpriseLineup is cleared when a Detail opens).
    if m.cameFrom = "surprise" and m.surpriseLineup = true and m.surprise <> invalid
        m.surpriseLineup = false
        openSurprise()
        print "AWFOCUS surprise (from player)"
        return
    end if

    if m.detail = invalid
        focusContent()
        m.route = "home"
        print "AWFOCUS home (from player, no detail)"
        return
    end if
    m.detail.visible = true
    m.detail.callFunc("refresh")
    refocus(m.detail)
    m.route = "detail"
    print "AWFOCUS detail (from player)"
end sub

sub closeDetail()
    if m.detail <> invalid
        m.detail.visible = false
        m.detail.focusOn = false
    end if
    ' Back returns to the screen the viewer CAME FROM (§2.6), which is Browse
    ' when Detail was opened from a grid.
    ' detailFrom, not cameFrom: cameFrom is where the PLAYER returns, and a
    ' film started on this Detail sets it to "detail".
    if m.surprise <> invalid and m.detailFrom = "surprise"
        m.surprise.visible = true
        refocus(m.surprise)
        m.route = "surprise"
        return
    end if
    if m.channels <> invalid and m.detailFrom = "channels"
        m.channels.visible = true
        refocus(m.channels)
        m.route = "channels"
        return
    end if
    if m.collections <> invalid and m.detailFrom = "collections"
        m.collections.visible = true
        refocus(m.collections)
        m.route = "collections"
        return
    end if
    if m.colCards <> invalid and m.detailFrom = "colcards"
        openCollections()
        return
    end if
    if m.library <> invalid and m.detailFrom = "library"
        m.library.visible = true
        m.library.callFunc("showRows", libraryPayload())
        refocus(m.library)
        m.route = "library"
        return
    end if
    if m.series <> invalid and m.detailFrom = "series"
        m.series.visible = true
        refocus(m.series)
        m.route = "series"
        return
    end if
    if m.search <> invalid and m.detailFrom = "search"
        m.search.visible = true
        refocus(m.search)
        m.route = "search"
        return
    end if
    if m.browse <> invalid and m.cameFromBrowse = true
        m.browse.visible = true
        refocus(m.browse)
        m.browse.setFocus(true)
        m.route = "browse"
        return
    end if
    m.content.visible = true
    if m.home <> invalid then m.home.onScreen = true
    focusContent()
    m.route = "home"
end sub

function titleFor(id as String) as String
    if id = "movies" then return "Movies"
    if id = "tv" then return "TV"
    if id = "channels" then return "Channels"
    if id = "collections" then return "Collections"
    if id = "search" then return "Search"
    if id = "library" then return "Library"
    return "Home"
end function

function nowString() as String
    d = CreateObject("roDateTime")
    d.ToLocalTime()
    h = d.GetHours()
    ampm = "AM"
    if h >= 12 then ampm = "PM"
    if h > 12 then h = h - 12
    if h = 0 then h = 12
    mn = d.GetMinutes()
    mm = fmt(mn)
    if mn < 10 then mm = "0" + mm
    return fmt(h) + ":" + mm + " " + ampm
end function

' §2.6 — Back is sacred. It is NOT trapped here: returning false lets Roku
' close the channel from Home, which is the platform convention and a
' certification requirement.
' §2.6 — Back is sacred. It pops one level; from Home it is NOT consumed, so
' Roku closes the channel, which is the platform convention and a
' certification requirement.
function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    print "AWKEY "; key; " route="; m.route
    ' `*` opens Options everywhere EXCEPT playback, where Roku reserves the
    ' key for its own transport overlay (ROKU-DESIGN §3.1) — a channel that
    ' takes it there fails certification.
    if key = "options" and m.route = "library" and m.library <> invalid
        openLibraryOptions()
        return true
    end if
    if key = "options" and m.route = "channels" and m.channels <> invalid
        openChannelOptions()
        return true
    end if
    if key = "options" and m.route = "series" and m.series <> invalid
        openSeriesOptions()
        return true
    end if
    if key = "options" and m.route = "collections" and m.lastShelf = "cartoons" and m.collections <> invalid
        openCartoonOptions()
        return true
    end if
    if key = "options" and m.route <> "player"
        openOptions()
        return true
    end if
    ' Previous / next inside a queue, during playback. Roku's Video node owns
    ' Left, Right, Rev and Fwd for trick play, and the transport keys are not
    ' delivered outside video at all — Up and Down are the only pair free for
    ' this, and several Roku channels use them the same way. tvOS puts prev and
    ' next on screen; here they are keys, and the player says so once.
    if m.route = "player" and (key = "up" or key = "down")
        ' An id lineup (a playlist, a party, a user channel) moves through
        ' ITSELF. It used to fall to the episode queue below, which rebuilt
        ' each step as a bare episode: a party lost its mute and its menu,
        ' and the lineup's own index never moved, so the next film to end
        ' jumped back.
        l = m.idLineup
        if l <> invalid
            delta = 1
            if key = "up" then delta = -1
            nxt = l.index + delta
            if nxt >= 0 and nxt < l.ids.Count()
                print "AWSER lineup move "; l.index; " -> "; nxt
                l.dir = delta
                if not l.moving then l.from = l.index
                l.moving = true
                l.index = nxt
                playIDLineup()
            else
                print "AWSER lineup move refused at edge "; l.index
            end if
            return true
        end if
        q = m.episodeQueue
        hasQueue = false
        if q <> invalid
            if q.queue <> invalid and q.index <> invalid then hasQueue = true
        end if
        if hasQueue
            ' `step` is reserved (ROKU-PARITY lesson 44) — written down two
            ' ticks ago and repeated here anyway.
            delta = 1
            if key = "up" then delta = -1
            nxt = q.index + delta
            if nxt >= 0 and nxt < q.queue.Count()
                print "AWSER queue move "; q.index; " -> "; nxt
                startEpisode(queueStep(q, nxt))
                return true
            end if
            print "AWSER queue move refused at edge "; q.index
            return true
        end if
        return false
    end if
    ' The index could not be fetched: OK on Home asks again.
    if key = "OK" and m.route = "home" and homeFailed()
        retryHome()
        return true
    end if
    if key = "back"
        if m.route = "player"
            closePlayer()
            return true
        else if m.route = "detail"
            closeDetail()
            return true
        else if m.route = "browse"
            ' F8 — a grid opened from a Surprise door, a Home tile or a
            ' collection card returns THERE, not to the top of Home.
            closeBrowse()
            returnTo(m.browseFrom)
            return true
        else if m.route = "search"
            closeSearch()
            focusContent()
            m.route = "home"
            return true
        else if m.route = "library"
            closeLibrary()
            focusContent()
            m.route = "home"
            return true
        else if m.route = "collections"
            ' Cartoon Mode is a Surprise door.
            closeCollections()
            if m.lastShelf = "cartoons" and m.surprise <> invalid
                openSurprise()
            else
                focusContent()
                m.route = "home"
            end if
            return true
        else if m.route = "colcards"
            closeCollections()
            focusContent()
            m.route = "home"
            return true
        else if m.route = "channels"
            closeChannels()
            focusContent()
            m.route = "home"
            return true
        else if m.route = "series"
            ' F8 — a series opened from Browse → TV goes back to that grid.
            closeSeries()
            returnTo(m.cameFromSeries)
            return true
        else if m.route = "wall"
            closeWall()
            return true
        else if m.route = "surprise"
            closeSurprise()
            focusContent()
            m.route = "home"
            return true
        end if
        return false
    end if
    return false
end function
