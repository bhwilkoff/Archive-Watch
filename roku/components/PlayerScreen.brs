sub init()
    m.t = Theme()
    m.video = m.top.FindNode("video")
    m.hudScrim = m.top.FindNode("hudScrim")
    m.hudTitle = m.top.FindNode("hudTitle")
    m.hudMeta = m.top.FindNode("hudMeta")
    m.diag = m.top.FindNode("diag")
    m.dog = m.top.FindNode("watchdog")

    m.video.translation = [0, 0]
    m.video.width = 1920 : m.video.height = 1080
    m.video.enableTrickPlay = true

    ' §5.3 — the trick bar is the one piece of the platform transport we are
    ' allowed to colour, so it carries marquee orange and nothing else changes.
    if m.video.trickPlayBar <> invalid
        m.video.trickPlayBar.filledBarBlendColor = m.t.marquee
        m.video.trickPlayBar.trackBlendColor = "0x66666680"
    end if

    ' §6.6 (amended) — Roku's Video node draws its OWN transport overlay on OK,
    ' carrying the title, a progress bar and trick play. Drawing a second one
    ' on top of it is not "our design", it is a duplicate the platform already
    ' provides better — measured on the device, where the system overlay
    ' rendered "The Clairvoyant" and a clock straight over ours.
    '
    ' What remains is the one thing the system CANNOT say: that this film has
    ' subtitles the viewer's own device setting is suppressing. It sits at the
    ' bottom, clear of the system overlay, and only when there is something to
    ' say.
    m.hudScrim.visible = false
    m.hudTitle.visible = false
    m.hudMeta.font = m.t.uBody : m.hudMeta.color = m.t.textPri
    m.hudMeta.translation = [m.t.readX, 906]
    m.hudMeta.width = 1500 : m.hudMeta.maxLines = 1
    m.diag.font = m.t.uMeta : m.diag.color = m.t.textSec
    m.diag.translation = [42, 981]
    m.diag.visible = false

    hideHud()
    m.video.ObserveField("state", "onState")
    m.dog.ObserveField("fire", "onWatchdog")
    m.again = m.top.FindNode("again")
    m.again.ObserveField("fire", "playAgain")
    m.lastPosn = -1
    m.capReported = false
    m.bookID = ""
    m.bookTicks = 0
end sub

' A bookmark is a registry write, and the registry is flushed to flash on every
' write. Every 30 s (six watchdog ticks), on pause, at the end and on stop is
' what Roku asks for; every 5 s was six times the flash wear for nothing.
' The id is the one captured when THIS film started: a lineup reuses the node,
' and by the time the next url lands archiveID already names the next film.
sub writeBookmark(why as String)
    if m.bookID = "" then return
    posn = m.video.position
    if posn <= 0 then return
    d = Int(m.video.duration)
    if d <= 0 then return
    awSetProgress(m.bookID, Int(posn), d, m.bookOwner, m.bookTitle)
    ' Printed so an external audit can SEE the bookmark being written. The
    ' registry cannot be read over ECP, so the console is the only account of
    ' it that does not come from the app asking itself.
    print "AWPLAY bookmark"; why; " "; m.bookID; " "; Int(posn); "/"; d
end sub

sub onUrl()
    url = m.top.playUrl
    if url = invalid or url = "" then return
    ' The film this replaces keeps its last few seconds (a lineup advancing,
    ' an Up/Down move) before the node forgets which film it was.
    if m.video.content <> invalid then writeBookmark("-final")
    m.bookID = m.top.archiveID
    m.bookOwner = m.top.progressOwner
    m.bookTitle = m.top.progressTitle
    m.bookTicks = 0
    m.didFail = false
    ' Whatever the last film said about itself does not apply to this one.
    m.diag.visible = false
    ' A url with a raw space is not a url, and the Video node will not open
    ' one. The spines are repaired at the source now, but this is the single
    ' place EVERY playback path passes through — films, episodes, channels,
    ' Party Play — so it is the cheapest place to be certain. Idempotent: an
    ' already-encoded url contains no spaces to replace.
    url = AWEncodeSpaces(url)
    ' tvOS-DESIGN §8.0 — the viewer asked for the film, not the file. `wanted` is
    ' the copy the catalog names; `src` the one that is playing.
    dropRescue()
    m.wanted = url
    m.tried = {}
    m.from = m.top.startAt
    m.quiet = false
    playSource(awCopyFor(url))
end sub

' Start one copy of the film at m.from. Everything about the FILM (its id, its
' bookmark, its subtitles) stays; only the file changes.
sub playSource(url as String)
    m.src = url
    m.tried[url] = true
    m.didFail = false
    m.moved = false
    m.ownAgain = false
    m.good = m.from
    m.movedAt = nowSeconds()
    ' Harness: the first copies are not there ("selftest:failcopies=2").
    if m.global.HasField("awFailCopies")
        if m.tried.Count() <= m.global.awFailCopies then url = url + ".missing"
    end if

    c = CreateObject("roSGNode", "ContentNode")
    c.title = m.top.playTitle
    ' Roku's own transport prints this, so OK always answers "where am I?".
    if m.top.lineupPlace <> "" then c.title = m.top.playTitle + "  ·  " + m.top.lineupPlace
    c.url = url
    ' archive.org serves progressive MP4 behind a 302 to a storage node.
    c.streamFormat = "mp4"
    if m.from > 0
        c.playStart = m.from
        print "AWPLAY resume at "; m.from
    end if

    ' The coarse resilience that Roku DOES give us (§6.6b). Both are guarded:
    ' a field that does not exist on this OS must not take the channel down.
    ' Side-loaded captions. Roku documents SRT for SubtitleUrl and only accepts
    ' WebVTT inside HLS/DASH — our catalog publishes VTT — so this is set and
    ' then MEASURED: the track count is printed once the item is ready, and
    ' the answer decides whether a VTT-to-SRT conversion is needed rather than
    ' a guess about it.
    if m.top.captionUrl <> ""
        c.SubtitleUrl = m.top.captionUrl
        c.SubtitleConfig = { TrackName: "eng:1:English" }
        print "AWCAP offering "; m.top.captionUrl
    end if
    if m.top.bifUrl <> ""
        ' The HD field serves FHD too; SD would be a 240 px file.
        c.HDBifUrl = m.top.bifUrl
        c.SDBifUrl = m.top.bifUrl
        print "AWBIF offering "; m.top.bifUrl
    end if
    if c.HasField("StreamStickyHttpRedirects") then c.StreamStickyHttpRedirects = true
    if m.video.HasField("ignoreStreamErrors") then m.video.ignoreStreamErrors = true

    meta = ""
    ' Roku owns the caption setting GLOBALLY and an app must not override it —
    ' but a viewer whose device is set to "Off" or "Instant replay" would
    ' otherwise conclude this film simply has no subtitles. Say that it does,
    ' and name the key that reaches the setting (which is `*`, the key Roku
    ' reserves during playback for exactly this).
    if m.top.captionUrl <> ""
        mode = CreateObject("roDeviceInfo").GetCaptionsMode()
        print "AWCAP device captions mode="; mode
        if LCase(fmt(mode)) <> "on"
            meta = "Subtitles available for this film — press * to turn captions on"
        end if
    end if
    ' An ephemeral lineup says how to reach its three verbs, once, up front —
    ' the owner spent a whole Party Play unable to find out what was playing.
    if m.top.ephemeral and meta = "" then meta = "Press Up for sound, this film's page, and more"
    if meta = "" and m.top.lineupPlace <> ""
        meta = m.top.lineupPlace
        if m.top.lineupHint then meta = meta + "  ·  Up and Down move through the list"
    end if
    ' Said once, not again for each copy.
    if m.quiet = true then meta = ""
    print "AWLIST hud '"; meta; "' title '"; c.title; "'"
    m.hudMeta.text = meta
    m.hasNotice = (meta <> "")
    m.capReported = false
    m.video.content = c
    m.video.mute = (m.top.muted or m.global.HasField("awMute"))
    m.video.control = "play"
    m.video.setFocus(true)
    showHud()
    m.hudHideAt = nowSeconds() + 9
    m.dog.control = "start"
    print "AWPLAY start "; url
end sub

sub onState()
    s = m.video.state
    print "AWPLAY state="; s; " posn="; m.video.position
    if s = "playing" and m.capReported <> true
        m.capReported = true
        tracks = m.video.availableSubtitleTracks
        n = 0
        if tracks <> invalid then n = tracks.Count()
        print "AWCAP availableSubtitleTracks="; n; " currentIndex="; m.video.currentSubtitleTrack
        if tracks <> invalid
            for each t in tracks
                print "AWCAP track: "; FormatJson(t)
            end for
        end if
    end if
    if s = "playing"
        ' The HUD behaves like the transport: it appears on interaction and
        ' leaves once the film is actually running.
        m.hudHideAt = nowSeconds() + 4
    else if s = "paused"
        writeBookmark("-pause")
    else if s = "finished"
        ' The node reports `finished` straight after `error`. Read as an ending,
        ' it moved a queue on a second time, past the good title that follows.
        if m.didFail = true then return
        m.dog.control = "stop"
        writeBookmark("-end")
        m.top.ended = true
    else if s = "error"
        ' Say WHY. A silent failure here is the single most expensive thing on
        ' this platform, and the error fields are the only account we get.
        print "AWPLAY error code="; m.video.errorCode; " msg="; m.video.errorMsg
        m.didFail = true
        ' The code goes to the CONSOLE, never the screen. The comment below
        ' has always said so; the line above it did the opposite, and left
        ' "Playback error -5" sitting in the bottom-left corner. It was set
        ' visible on error and cleared NOWHERE, so the first failure of a
        ' session pinned it there over every film that played afterwards —
        ' which is what the owner saw survive Party Play.
        m.diag.visible = false
        ' Hand it up so the viewer is TOLD. A film that dies silently and drops
        ' the viewer back on the same Detail screen looks like a broken remote,
        ' not like a film archive.org will not serve.
        m.dog.control = "stop"
        ' The CODE stays in the console. Roku answers -1 for every HTTP failure,
        ' so putting it on screen tells the viewer nothing and reads like a
        ' crash; what they can act on is that this copy is the problem.
        rescue()
    end if
end sub

' This copy will not play: the next copy of the same film, at the same place,
' four at most, with nothing said (Decision 194). One that had been playing gets
' its own file back once first.
sub rescue()
    if m.src = "" or m.vtask <> invalid then return
    m.dog.control = "stop"
    ' A room plays the host's copy (Decision 143).
    if m.top.roomCode <> ""
        giveUp()
        return
    end if
    if m.moved then m.from = m.good
    if m.moved and not m.ownAgain
        print "AWCOPY the same copy again at "; m.from
        m.nextSrc = ""
        m.again.control = "start"
        return
    end if
    if m.tried.Count() >= awCopyMost()
        giveUp()
        return
    end if
    if m.copies <> invalid and m.copiesOf = m.wanted
        nextCopy()
        return
    end if
    parts = m.wanted.Split("/")
    n = parts.Count()
    if n < 3
        giveUp()
        return
    end if
    item = parts[n - 2]
    id = m.top.currentID
    ' A url with folders in it: the item is the part after /download/.
    at = Instr(1, m.wanted, "/download/")
    if at > 0 then item = Mid(m.wanted, at + 10).Split("/")[0]
    if id = "" then id = item
    last = parts[n - 1]
    m.vtask = CreateObject("roSGNode", "VersionsTask")
    m.vtask.ObserveField("status", "onCopies")
    m.vtask.archiveID = id
    m.vtask.fileName = last.DecodeUriComponent()
    m.vtask.control = "RUN"
    print "AWCOPY asking for the copies of "; id
end sub

sub onCopies()
    if m.vtask = invalid or m.vtask.status = "loading" then return
    list = m.vtask.versions
    dropRescue()
    m.copies = []
    m.copiesOf = m.wanted
    if list <> invalid
        for each v in list
            ' Under 5 MB is a stub or a sample.
            if v.size > 5000000
                u = AWArchiveUrl(v.item, v.name)
                if sameFile(u, m.wanted) then u = m.wanted
                m.copies.Push({ url: u, item: v.item, original: v.root, other: v.other,
                                derived: (v.source = "derivative"), size: v.size, seconds: v.seconds })
            end if
        end for
    end if
    nextCopy()
end sub

sub nextCopy()
    found = awCopyOrder(m.copies, m.wanted, m.tried)
    if found.Count() = 0
        giveUp()
        return
    end if
    print "AWCOPY copy "; m.tried.Count() + 1; " at "; m.from; " "; found[0].url
    m.nextSrc = found[0].url
    m.again.control = "start"
end sub

' Two spellings of one address: ours is escaped, the catalog's as its builder left it.
function sameFile(a as String, b as String) as Boolean
    return a.DecodeUriComponent() = b.DecodeUriComponent()
end function

' Half a second on: the node's late `finished` for the copy that failed must
' land first, or it reads as the end of the one that follows.
sub playAgain()
    if m.src = "" then return
    m.quiet = true
    if m.nextSrc <> ""
        playSource(m.nextSrc)
    else
        playSource(m.src)
        m.ownAgain = true
    end if
end sub

sub giveUp()
    print "AWCOPY nothing left after "; m.tried.Count()
    m.src = ""
    m.top.failed = "No copy of this film on archive.org would play. Try again later."
end sub

sub dropRescue()
    m.again.control = "stop"
    if m.vtask <> invalid then m.vtask.UnobserveField("status")
    m.vtask = invalid
end sub

' Every five seconds: is the film moving? One that stops for ten is asked for
' again where it stopped; one that has not started in 25, or stops again, is
' answered with another copy. Every recovery is a visible cold re-buffer, the
' honest cost of having no control over the HTTP layer (§6.6b).
sub onWatchdog()
    st = m.video.state
    posn = m.video.position
    now = nowSeconds()
    if st = "playing" or st = "buffering"
        frozen = false
        if m.global.HasField("awFreeze") then frozen = (m.global.awFreeze > 0 and posn >= m.global.awFreeze)
        if posn > 0 and posn <> m.lastPosn and st = "playing" and not frozen
            if posn > m.from or m.from = 0 then m.moved = true
            m.movedAt = now
            m.good = Int(posn)
            ' The picture has held: play this copy first next time, and a later
            ' stop is a new one.
            if posn - m.from >= 30
                m.ownAgain = false
                if m.src <> m.wanted and m.told <> m.src
                    m.told = m.src
                    awRememberCopy(m.wanted, m.src)
                    print "AWCOPY held, remembered "; m.src
                end if
            end if
        else
            waited = now - m.movedAt
            if waited >= 25 or (waited >= 10 and m.moved and not m.ownAgain)
                print "AWPLAY no picture for "; waited; "s at "; posn
                m.didFail = true
                if m.moved and posn > 0 then m.good = Int(posn)
                m.video.control = "stop"
                rescue()
                return
            end if
        end if
    else
        m.movedAt = now
    end if
    m.lastPosn = posn

    ' Bookmark on the watchdog's own tick, so playback costs one timer rather
    ' than two. Roku wants bookmarks for VOD over 15 minutes retained 30 days;
    ' the registry keeps them until it is full.
    m.bookTicks = m.bookTicks + 1
    if m.bookTicks >= 6 and st = "playing"
        m.bookTicks = 0
        writeBookmark("")
    end if

    if m.hudHideAt <> invalid and nowSeconds() >= m.hudHideAt
        hideHud()
        m.hudHideAt = invalid
    end if
end sub

sub showHud()
    if m.hasNotice = true then m.hudMeta.visible = true
end sub

' The lineup's mute toggle, mid-film. `muted` was only read at launch before,
' so a Party Play could never be given sound without leaving it.
sub onMuted()
    if m.video <> invalid then m.video.mute = (m.top.muted or m.global.HasField("awMute"))
    print "AWPLAY muted="; m.top.muted
end sub

' A transient line in the HUD slot (the same label the caption notice uses),
' for the options list to confirm what it did without a dialog over the film.
sub showNotice(text as String)
    m.hudMeta.text = text
    m.hasNotice = (text <> "")
    showHud()
    m.hudHideAt = nowSeconds() + 4
end sub

' "Remember this film" from an ephemeral lineup. Roku's Library has no
' history row; its record of what was seen is the WATCHED row, which is
' derived from a progress entry at >= 95% — so remembering a film writes it
' as watched (position = duration). It cannot land in Continue Watching:
' awIsResumable refuses a completed entry.
sub rememberFilm()
    id = m.top.currentID
    if id = invalid or id = "" then return
    d = Int(m.video.duration)
    if d <= 0 then d = 1
    awSetProgress(id, d, d, m.top.progressOwner, m.top.progressTitle)
    print "AWPLAY remembered "; id; " as watched "; d; "/"; d
    showNotice("Added to Watched in your Library")
end sub

sub hideHud()
    m.hudMeta.visible = false
end sub

sub stopPlayback()
    ' Write the final position BEFORE tearing the player down — the tick may be
    ' up to five seconds stale, and the last thing a viewer did is the thing
    ' they most expect to be remembered.
    writeBookmark("-final")
    m.bookID = ""
    m.src = ""
    dropRescue()
    m.dog.control = "stop"
    stopRoom()
    m.video.control = "stop"
    m.video.content = invalid
end sub

' ---- Watch Together (SHAREPLAY §11): FOLLOW a room. The task polls off the
' render thread and hands back a verb; this applies it, silently (§11.2a).
sub onRoomCode()
    stopRoom()
    code = m.top.roomCode
    if code = invalid or code = "" then return
    m.room = CreateObject("roSGNode", "TogetherTask")
    m.room.code = code
    m.room.ObserveField("verb", "onRoomVerb")
    m.room.ObserveField("problem", "onRoomProblem")
    m.roomTick = m.top.FindNode("roomTick")
    m.roomTick.ObserveField("fire", "onRoomTick")
    m.roomTick.control = "start"
    onRoomTick()
    m.room.control = "RUN"
    print "AWROOM following "; code
end sub

' The task needs where THIS film is, each second, to compute a correction.
sub onRoomTick()
    if m.room = invalid then return
    m.room.localPosition = m.video.position
    m.room.localPaused = (m.video.state = "paused")
end sub

sub onRoomVerb()
    v = m.room.verb
    if v = invalid then return
    if v.kind = "seek"
        m.video.seek = v.to
        print "AWROOM seek "; v.to
    else if v.kind = "paused"
        if v.paused = true then m.video.control = "pause" else m.video.control = "resume"
        print "AWROOM paused="; v.paused
    end if
end sub

' The host ended the room: the film keeps playing — it is this viewer's now —
' and they are told they are no longer in step.
sub onRoomProblem()
    if m.room = invalid then return
    showNotice(m.room.problem)
    stopRoom()
end sub

sub stopRoom()
    if m.room <> invalid
        m.room.running = false
        m.room.control = "STOP"
        m.room = invalid
    end if
    if m.roomTick <> invalid then m.roomTick.control = "stop"
end sub

' §3.1 — OK reveals the HUD. Instant Replay rewinds 15s, inside Roku's
' required 10–25s band. Back exits playback and returns to the referring
' screen; the Scene pops, so it is not consumed here.
function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    ' OK is NOT consumed: it belongs to Roku's transport overlay, and taking it
    ' would replace a native control with a worse one.
    ' Up opens the lineup's options (sound / open title / remember) — the key
    ' Google TV uses for its player options, and one the Video node does not
    ' consume. Only for an ephemeral lineup: a chosen film has Detail behind
    ' Back and needs none of this.
    if key = "up" and m.top.ephemeral
        m.top.menuRequested = true
        return true
    end if
    if key = "instantreplay"
        p = m.video.position - 15
        if p < 0 then p = 0
        m.video.seek = p
        print "AWPLAY replay to "; p
        return true
    end if
    return false
end function

' BrightScript will not accept a method call on a function's RETURN VALUE:
' CreateObject("roDateTime").AsSeconds() is a compile error ("Builtin function
' call expected"), which is why this exists rather than being inlined.
function nowSeconds() as Integer
    dt = CreateObject("roDateTime")
    return dt.AsSeconds()
end function

' NOTE: `pos` is a BrightScript builtin; a variable of that name fails to
' compile with "Builtin function call expected". Hence `posn`.
