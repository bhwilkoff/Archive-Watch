#!/usr/bin/env python3
"""Titles as uploaders left them, seen in the app, and as they should read."""
import uploader_titles as U

P = {"collections": ["PeriscopeFilm", "ephemera"]}
CASES = [
    ("1930's Fort Bragg U.S. Army Exercise Home Movie 75482", P, "1930's Fort Bragg U.S. Army Exercise Home Movie"),
    ("1930’S Home Silent Movie “Trip to Bahamas” Nassau 60914", P, "1930’s Home Silent Movie “Trip to Bahamas” Nassau"),
    ("1930’s JERUSALEM PALESTINE / ISRAEL TRAVELOGUE FILM “PORT O’ CALL, CITY OF DAVID” (see also 46394) XD80845", P,
     "1930’s Jerusalem Palestine / Israel Travelogue Film “Port O’ Call, City of David”"),
    ("CHEVROLET PROMOTIONAL FILM w/ STUNT DRIVER JOIE CHITWOOD 87644", P, "Chevrolet Promotional Film w/ Stunt Driver Joie Chitwood"),
    ("60s EGYPTIAN FAMILY HOME MOVIES MILITARY PARADE MIG-15 FIGHTERS CAIRO AMMAN, JORDAN XD3155", P,
     "60s Egyptian Family Home Movies Military Parade MIG-15 Fighters Cairo Amman, Jordan"),
    ("Us Navy Training Film “Ambibious Warfare” 27524", P, "U.S. Navy Training Film “Ambibious Warfare”"),
    ("Home Movie Trip Through Panama Canal on Ss Santa Paula 56214", P, "Home Movie Trip Through Panama Canal on SS Santa Paula"),
    ('" Far East', {}, "Far East"),
    (" True College Love Story", {}, "True College Love Story"),
    ('" Life in Hollywood " Film Studios', {}, '"Life in Hollywood" Film Studios'),
    ("1920s FORD TRIMOTOR FLIGHT OVER MANHATTAN & CHICAGO AIR RACES", {}, "1920s Ford Trimotor Flight Over Manhattan & Chicago Air Races"),
    ("HARVARD - YALE FOOTBALL GAME", {}, "Harvard - Yale Football Game"),
    ("WWII in CHINA & BURMA", {}, "WWII in China & Burma"),
    ("Le Sang d'un Poète Jean Cocteau", {"director": "Jean Cocteau"}, "Le Sang d'un Poète"),
    ("Harakiri (Fritz Lang)", {"director": "Fritz Lang"}, "Harakiri"),
    ("Tartuffe by F. W. Murnau", {"director": "F.W. Murnau"}, "Tartuffe"),
    ("000714", {"collections": ["prelinger"]}, "Prelinger Archives 000714"),
    ("Royal Navy Review at Spithead by King George Vi 23144", P, "Royal Navy Review at Spithead by King George VI"),
    ("Wwii German Newsreel 2Nd Battle of Kharkov", {}, "WWII German Newsreel 2nd Battle of Kharkov"),
    ("” Caribbean Picture Treasures ”", {}, "“Caribbean Picture Treasures”"),
    ("GERMAN NEWSREEL EXCERPTS of 2)", {}, "German Newsreel Excerpts"),
    (" The Return of Sherlock Holmes 20201214 0740", {}, "The Return of Sherlock Holmes"),
    ("Eisenhower years. ", {}, "Eisenhower years"),
    ("PRIVATE SNAFU WWII CARTOON \" A FEW QUICK FACTS ABOUT FEAR \" 95904a", P, "Private Snafu WWII Cartoon \"A Few Quick Facts About Fear\""),
    ("Fundamentals of Radioactivity “ the Radioisotope Part 1 ” 88744", P, "Fundamentals of Radioactivity “The Radioisotope Part 1”"),
    ("Home Movies: Croft Collection: : In Church", {}, "Home Movies: Croft Collection: In Church"),
    ("/ 67th Annual Tournament of Roses Parade Home Movie", {}, "67th Annual Tournament of Roses Parade Home Movie"),
    (") Comercial oficial do Icegurt", {}, "Comercial oficial do Icegurt"),
    ("THE REMARKABLE MRS HAWK", {}, "The Remarkable Mrs Hawk"),
    ("US EVA 47-1 of 5 610345", {"collections": ["nasa"], "archiveID": "US_EVA_47-1_of_5_610345.mxf"}, "US EVA 47-1 of 5"),
    ("ISS-Downlink-Video Tingle-working-on-LMM-Test-Target DL-5 2018 017 1018 608281",
     {"collections": ["nasa"], "archiveID": "ISS-Downlink-Video_Tingle-working-on-LMM_608281"},
     "ISS Downlink Video: Tingle working on LMM Test Target"),
    ("Going Straight , Drama)", {}, "Going Straight, Drama"),
    ("Looping The Loop (Arthur Robison", {"director": "Arthur Robison"}, "Looping The Loop"),
    ("Terror on the Midway (1942", {}, "Terror on the Midway"),
    ("Snow Use (Lantz, 1929", {}, "Snow Use"),
    ("A&E Commercials (November", {}, "A&E Commercials"),
    ("Cop Shop (5th segment", {}, "Cop Shop (5th segment)"),
    ("The Little Princess ( Shirley Temple", {}, "The Little Princess (Shirley Temple)"),
    ("[Armistice Day in Paris", {}, "Armistice Day in Paris"),
    ('Home Movies: Can 10879: "Trips South', {}, 'Home Movies: Can 10879: "Trips South"'),
    ('Hawaiian Native Life " 43774', P, "Hawaiian Native Life"),
    ('“Canadian American Challenge Cup" Times Grand Prix', {}, "“Canadian American Challenge Cup” Times Grand Prix"),
    ("End of an ERA_Part1", {}, "End of an ERA Part1"),
    ("Key To Our Horizons.mov", {}, "Key To Our Horizons"),
    ("Operations in Wwii", {}, "Operations in WWII"),
]
KEEP = [  # the controls: a title's own words, numbers and capitals
    ("Let Us Be Gay", {}), ("The Creature Walks Among Us", {}), ("13 Washington Square", {}), ("M", {}), ("UFO", {}),
    ("$50,000 Reward", {}), ("THX 1138", {}), ("2001: A Space Odyssey", {}), ("NASA SCI Files: LIDAR", {}),
    ("Apollo 11", P), ("Trip to Japan 1953", {}), ("Spitzer Exoplanet Observation of HD 80606b", {}),
    ("Brasil Pitoresco: Viagens de Cornélio Pires", {"director": "Cornélio Pires"}),
    ("Art Of Cake Decorating With Norman Wilton", {"director": "Norman Wilton"}),
    ("Orson Welles", {"director": "Orson Welles"}), ("\"Ten Pretty Girls\" and \"I'll Make You Mine\"", {}),
    ("1900-1909", {}), ("Aids to Navigation", {}), ("DOA", {}), ("RX Murder", {}),
    ("Sherlock Jr.", {}), ("Home Movie: 004389", {"collections": ["prelingerhomemovies"]}),
    ("Obnoxious, Offensive Egomaniac Etc.", {}),
    ("(500) Days", {}), ("G.I. Joe 12\" Action Figure", {}), ("Duck Soup (Part 1 of 2)", {}), ("Meet Mr. X.", {}),
]
bad = [f"{t!r}\n   got  {U.clean(t, i)!r}\n   want {w!r}" for t, i, w in CASES if U.clean(t, i) != w]
bad += [f"changed {t!r} -> {U.clean(t, i)!r}" for t, i in KEEP if U.clean(t, i) != t]
bad += [f"not idempotent {w!r}" for t, i, w in CASES if U.clean(w, i) != w]
assert not bad, "\n".join(bad)
assert U.is_untitled({"title": "Prelinger Archives 000714"}) and not U.is_untitled({"title": "1984"})

import clean_series_titles as C  # noqa: E402
SHOWS = [("Thriller S01", True, "Thriller"), ("Way Out – Season 1", True, "Way Out"), ("Baretta Season 3;", True, "Baretta"),
         ("5. Microbes & Men", True, "Microbes & Men"), ("James at 15 S01", True, "James at 15"),
         ("Series 10 - The Jackie Gleason Show Season 6", False, "The Jackie Gleason Show Season 6"),
         ("The Jackie Gleason Show Season 8", False, "The Jackie Gleason Show Season 8"),
         ("26 Men", True, "26 Men"), ("77 Sunset Strip", True, "77 Sunset Strip"), ("Studio One", True, "Studio One"),
         ("Open Season", True, "Open Season")]
bad = [f"show {t!r} -> {C.show_title(t, alone)!r}, want {w!r}" for t, alone, w in SHOWS if C.show_title(t, alone) != w]
assert not bad, "\n".join(bad)
_d = {"seriesID": "x", "seasons": [{"episodes": [{"stillURL": "https://a/w500/bad.jpg"}, {"stillURL": "https://a/w500/good.jpg"}]}]}
assert C.drop_rejected_stills(_d, {"series:x": {"url": "https://b/original/bad.jpg"}}) == 1
assert [e["stillURL"] for e in _d["seasons"][0]["episodes"]] == [None, "https://a/w500/good.jpg"]
_d = {"seasons": [{"episodes": [{"archiveID": a, "stillURL": u} for a, u in
      (("one", "S"), ("two", "S"), ("three", None), ("four", "mine"), ("box@e1", None), ("twice", None), ("twice", None))]}]}
assert C.own_pictures(_d) == 3 and C.own_pictures(_d) == 0
assert [e["stillURL"] for e in _d["seasons"][0]["episodes"]] == [
    *(f"https://archive.org/services/img/{a}" for a in ("one", "two", "three")), "mine", None, None, None]
_d = {"seasons": [{"episodes": [{"archiveID": "box@s1e1", "videoFile": {"name": "S 1/a.ia.mp4"}}, {"archiveID": "box@s1e2", "videoFile": {"name": "b.mp4"}},
      {"archiveID": "alone", "videoFile": {"name": "c.mp4"}}, {"archiveID": "box@s1e3", "videoFile": {"name": "d.mp4"}, "stillURL": "mine"}]}]}
assert C.bundle_pictures(_d, {"box": {"files": ["F"]}}, lambda f, i, n: f"{i}/{n}" if f and n != "b.mp4" else None) == 1
assert [e.get("stillURL") for e in _d["seasons"][0]["episodes"]] == ["box/S 1/a.ia.mp4", None, None, "mine"]
print(f"PASS: {len(CASES)} cleaned, {len(KEEP)} left alone")
