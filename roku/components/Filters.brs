' The Filters panel of Movies, TV, a collection and Search (ROKU-DESIGN §6.3). The page
' that includes this holds m.sel, m.scopeNow, m.page and m.asked, and defines:
'   filterQuery()      what the service is asked, as { scope, type, genre, ... }
'   changed()          ask for the films again
'   pickedOther(id)    a panel of its own (Sort, a year): true when it was that
'   facetsOther(found) the same, for a list the service has counted

function noFilters() as Object
    return { type: "", genre: "", decade: "", length: "", theme: "", studio: "" }
end function

function filterNames() as Object
    ' A series card has no length, theme or studio of its own.
    if m.sel.type = "tv-series" or (m.scopeNow = "tv" and m.sel.type = "") then return ["type", "genre", "decade"]
    return ["type", "genre", "decade", "length", "theme", "studio"]
end function

function filterLabel(f as String) as String
    return { type: "Type", genre: "Genre", decade: "Decade", length: "Length", theme: "Theme", studio: "Studio" }[f]
end function

' On TV, no type chosen is the shows (Decision 036), and the list says so.
function anyLabel(f as String) as String
    if f = "type" and m.scopeNow = "tv" then return "TV Shows"
    return "Any"
end function

sub openFilters(at as String)
    m.page = "filters"
    rows = []
    focus = 0
    for each f in filterNames()
        if f = at then focus = rows.Count()
        v = anyLabel(f)
        if m.sel[f] <> "" then v = valueLabel(f, m.sel[f])
        rows.Push({ id: f, label: filterLabel(f), value: v })
    end for
    if setCount() > 0 then rows.Push({ id: "clear", label: "Clear all" })
    m.top.pickChip = { beside: true, title: "Filters", options: rows, selected: focus }
end sub

' The list opens at once on "Any" and fills when the service has counted.
sub openValues(f as String)
    m.page = f
    showValues([])
    if m.top.service = invalid then return
    m.asked = m.asked + 1
    q = filterQuery()
    q[f] = ""
    m.top.service.facetAsk = { token: m.asked, facet: f, given: q }
end sub

sub showValues(found as Object)
    f = m.page
    rows = [{ id: "v:", label: anyLabel(f), on: (m.sel[f] = "") }]
    focus = 0
    for each o in found
        if o.id = m.sel[f] then focus = rows.Count()
        rows.Push({ id: "v:" + o.id, label: valueLabel(f, o.id), value: AWGroup(o.count), on: (o.id = m.sel[f]) })
    end for
    m.top.pickChip = { beside: true, title: filterLabel(f), options: rows, selected: focus, marks: true }
end sub

sub onFacets()
    a = m.top.service.facetAnswer
    if a = invalid or a.token <> m.asked or a.facet <> m.page then return
    if not facetsOther(a.options) then showValues(a.options)
end sub

' The Scene hands back the row chosen. Choosing a value returns to the filters.
sub picked(id as String)
    if pickedOther(id) then return
    if m.page = "filters"
        if id = "clear"
            m.sel = noFilters()
            changed()
            openFilters("type")
        else
            openValues(id)
        end if
    else if m.page <> "" and Left(id, 2) = "v:"
        f = m.page
        if m.sel[f] <> Mid(id, 3)
            m.sel[f] = Mid(id, 3)
            if m.sel.type = "tv-series" or (m.scopeNow = "tv" and m.sel.type = "")
                m.sel.length = "" : m.sel.theme = "" : m.sel.studio = ""
            end if
            changed()
        end if
        openFilters(f)
    end if
end sub

' Back from a list is the filters; Back from the filters is the films.
sub panelClosed()
    f = m.page
    m.page = ""
    if f <> "" and f <> "filters" and f <> "sort" and f <> "year" then openFilters(f)
end sub

function setCount() as Integer
    n = 0
    for each f in filterNames()
        if m.sel[f] <> "" then n = n + 1
    end for
    return n
end function

' What a stored value is called: CatalogFacet.title, the table every app has.
function valueLabel(f as String, v as String) as String
    if f = "type"
        name = { "feature-film": "Films", "tv-series": "TV Shows", "tv-special": "Specials", "silent-film": "Silent",
                 "short-film": "Shorts", "animation": "Animation", "documentary": "Documentary",
                 "newsreel": "Newsreels", "ephemeral": "Ephemera" }[v]
        if name <> invalid then return name
    else if f = "decade"
        return v + "s"
    else if f = "length"
        if v = "under" then return "Under 60 minutes"
        if v = "hour" then return "60 to 90 minutes"
        return "Over 90 minutes"
    else if f = "genre"
        return UCase(Left(v, 1)) + Mid(v, 2)
    else if f = "theme"
        if Left(v, 10) = "world war " then return "World War " + UCase(Mid(v, 11))
        return UCase(Left(v, 1)) + Mid(v, 2)
    end if
    return v
end function
