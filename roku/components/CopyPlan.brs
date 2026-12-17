' When a copy will not play (tvOS-DESIGN §8.0, Decision 194): which copy of the
' SAME film to try. CopyPlan in Swift and Kotlin, on the same cases
' (awCopyPlanSelfTest, reached by contentId "selftest:copyplan").
'
' A copy here is { url, item, original, other, derived, size, seconds }.

function awCopyMost() as Integer : return 4 : end function

' What to try next, best first. `tried` is keyed by url and holds the failed one.
function awCopyOrder(copies as Object, failed as String, tried as Object) as Object
    bad = invalid
    for each c in copies
        if bad = invalid and c.url = failed then bad = c
    end for
    ours = []
    for each c in copies
        keep = (tried[c.url] = invalid)
        if keep and bad <> invalid and c.item = bad.item
            ' Another original on the same item may be the other reel.
            keep = (c.original = bad.original)
        else if keep and not c.other and (bad = invalid or not bad.other)
            keep = false
        else if keep
            ' Another upload is this film only if it is as long.
            keep = false
            if bad <> invalid and c.seconds > 0 and bad.seconds > 0
                room = bad.seconds * 0.03
                if room < 20 then room = 20
                keep = (Abs(c.seconds - bad.seconds) <= room)
            end if
        end if
        if keep then ours.Push(c)
    end for
    roomy = 1500000000.0#
    if bad <> invalid then roomy = bad.size * 1.25#
    ' About the size of the copy that failed, or lighter, before anything heavier;
    ' then archive.org's own file before an upload's original.
    ranked = []
    for each c in ours
        s = 0.0#
        if c.size > roomy then s = s + 100000000000000.0#
        if not c.derived then s = s + 10000000000000.0#
        if c.size > roomy then s = s + c.size else s = s + (1000000000000.0# - c.size)
        ranked.Push({ s: s, c: c })
    end for
    ranked.SortBy("s")
    first = []
    lighter = invalid
    other = invalid
    for each r in ranked
        c = r.c
        if bad <> invalid and c.item = bad.item
            if c.size < bad.size / 2
                if lighter = invalid then lighter = c
                if c.size > lighter.size then lighter = c
            end if
        else if other = invalid
            other = c
        end if
    end for
    if lighter <> invalid then first.Push(lighter)
    if other <> invalid then first.Push(other)
    for each r in ranked
        dup = false
        for each f in [lighter, other]
            if f <> invalid
                if f.url = r.c.url then dup = true
            end if
        end for
        if not dup then first.Push(r.c)
    end for
    return first
end function

' A file's address on archive.org. The string's own encoder, because a component
' draws on the render thread, where there is no roUrlTransfer; it writes UTF-8.
function AWArchiveUrl(item as String, name as String) as String
    out = "https://archive.org/download/" + item
    for each part in name.Split("/")
        out = out + "/" + part.EncodeUriComponent()
    end for
    return out
end function

' archive.org writes a length as seconds ("5534.12") or as a clock ("1:32:14").
function awCopySeconds(raw as Dynamic) as Float
    if raw = invalid then return 0
    t = 0.0
    for each part in fmt(raw).Split(":")
        t = t * 60 + Val(part)
    end for
    return t
end function

' What worked where `failed` would not, for two weeks on this device: a slow
' server recovers, and the better copy deserves another chance. Eight at most;
' the whole store shares 32 KB.
function awCopyMemory() as Object
    kept = {}
    now = nowSecondsStore()
    for each line in awReadKey("copies").Split(Chr(10))
        p = line.Split(" ")
        if p.Count() = 3
            if now - Int(Val(p[0])) < 14 * 86400 then kept[p[1]] = { at: p[0], works: p[2] }
        end if
    end for
    return kept
end function

function awCopyFor(url as String) as String
    e = awCopyMemory()[url]
    if e = invalid then return url
    return e.works
end function

sub awRememberCopy(failed as String, works as String)
    lines = [fmt(nowSecondsStore()) + " " + failed + " " + works]
    for each line in awReadKey("copies").Split(Chr(10))
        p = line.Split(" ")
        if p.Count() = 3 and p[1] <> failed and lines.Count() < 8 then lines.Push(line)
    end for
    writeCopies(lines)
end sub

' A person's own choice of version starts over.
sub awForgetCopy(url as String)
    lines = []
    for each line in awReadKey("copies").Split(Chr(10))
        p = line.Split(" ")
        if p.Count() = 3 and p[1] <> url then lines.Push(line)
    end for
    writeCopies(lines)
end sub

sub writeCopies(lines as Object)
    out = ""
    for each line in lines
        if out <> "" then out = out + Chr(10)
        out = out + line
    end for
    awWriteKey("copies", out)
end sub

function testCopy(name as String, mb as Integer, orig as String, item as String, secs as Integer) as Object
    return { url: name, item: item, original: orig, other: (item <> "film"), derived: (orig <> name),
             size: mb * 1000000.0#, seconds: secs }
end function

' The cases of tools/test_copy_plan.py and CopyPlanTest.kt.
function awCopyPlanSelfTest() as String
    all = [testCopy("a.mp4", 2000, "a.mp4", "film", 5400), testCopy("reel2.mp4", 1900, "reel2.mp4", "film", 5400),
           testCopy("t.ia.mp4", 900, "t.mp4", "other", 180), testCopy("u.mp4", 900, "u.mp4", "other2", 0),
           testCopy("a.ia.mp4", 800, "a.mp4", "film", 5400), testCopy("b.ia.mp4", 700, "b.mp4", "twin", 5420),
           testCopy("a_512kb.mp4", 300, "a.mp4", "film", 5400)]
    huge = [testCopy("4k.ia.mp4", 3600, "4k.mp4", "uhd", 5400)]
    huge.Append(all)
    twin = [testCopy("b.ia.mp4", 700, "b.mp4", "twin", 5420)]
    cases = [
        { n: "lighter, another upload, the rest", c: all, f: "a.mp4", t: ["a.mp4"], w: "a.ia.mp4 b.ia.mp4 a_512kb.mp4" },
        { n: "a tried copy is not tried again", c: all, f: "a.mp4", t: ["a.mp4", "a.ia.mp4", "b.ia.mp4"], w: "a_512kb.mp4" },
        { n: "a reel is never answered with another reel", c: all, f: "reel2.mp4", t: ["reel2.mp4"], w: "b.ia.mp4" },
        { n: "a far heavier upload comes last", c: huge, f: "a.mp4", t: ["a.mp4"], w: "a.ia.mp4 b.ia.mp4 a_512kb.mp4 4k.ia.mp4" },
        { n: "with no length, another upload is not guessed", c: twin, f: "gone.mp4", t: ["gone.mp4"], w: "" }
    ]
    bad = 0
    for each k in cases
        tried = {}
        for each u in k.t
            tried[u] = true
        end for
        got = ""
        for each c in awCopyOrder(k.c, k.f, tried)
            if got <> "" then got = got + " "
            got = got + c.url
        end for
        if got = k.w
            print "AWCOPY PASS "; k.n
        else
            bad = bad + 1
            print "AWCOPY FAIL "; k.n; " got '"; got; "'"
        end if
    end for
    if Int(awCopySeconds("5534.12")) <> 5534 or awCopySeconds("1:32:14") <> 5534 or awCopySeconds("") <> 0
        bad = bad + 1
        print "AWCOPY FAIL lengths"
    end if
    return "AWCOPY selftest failures=" + fmt(bad)
end function
