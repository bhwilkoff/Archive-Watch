import XCTest

/// The tap tier of docs/IPHONE-12-AUDIT.md (T2), and the only tier that can
/// reach a surface living behind a control: Settings, a Library sub-tab, a
/// pushed person browse. `tools/ios_scenario.py` covers everything a cold
/// launch can reach; this covers the rest.
///
/// Discipline, inherited from the Apple TV harness: a control PASSES when the
/// tap produces an observable change — a new screen, a flipped state, a
/// different query result. `exists` is never the assertion, because a button
/// that draws and does nothing is exactly the defect worth finding. Every
/// check also files a screenshot, so the layout tier gets a second sweep for
/// free.
@MainActor
final class AuditUITests: XCTestCase {

    var app: XCUIApplication!
    /// Every launch of a test that plays: silent, and off the owner's cloud.
    private var baseEnv: [String: String] = [:]

    override func setUpWithError() throws {
        continueAfterFailure = true          // one dead button must not end the audit
        app = XCUIApplication(bundleIdentifier: "app.archivewatch.tvos")
    }

    // MARK: - helpers

    private func launch(_ env: [String: String] = [:]) {
        app.launchEnvironment = baseEnv.merging(env) { _, new in new }
        app.launch()
        // The full catalog swaps in after the seed; shelves are only real once
        // it has (Decision 053).
        _ = app.staticTexts.firstMatch.waitForExistence(timeout: 30)
        sleep(4)
        // Screen Time's limit covers the app, whose own elements still answer queries:
        // two tests passed behind it without a page being seen (2026-12-17).
        let shield = XCUIApplication(bundleIdentifier: "com.apple.springboard").staticTexts["Time Limit"]
        if shield.exists || app.staticTexts["Time Limit"].exists {
            continueAfterFailure = false
            XCTFail("Screen Time covers the app: nothing here was tested")
        }
    }

    private func snap(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// Tap and require the screen to CHANGE — the whole point of the tier.
    @discardableResult
    private func tapAndExpect(_ el: XCUIElement, _ label: String,
                              appears: XCUIElement, timeout: TimeInterval = 12) -> Bool {
        guard el.waitForExistence(timeout: 8) else {
            XCTFail("MISSING \(label)"); return false
        }
        el.tap()
        let ok = appears.waitForExistence(timeout: timeout)
        snap(label)
        XCTAssertTrue(ok, "DEAD \(label) — tap produced no change")
        return ok
    }

    /// Bring an element into the SAFE middle of the screen before tapping it.
    ///
    /// `isHittable` cannot be trusted for this: a Settings switch sitting at
    /// y=837.7 on an 844pt screen reported hittable=true, and the tap landed
    /// off the bottom edge — which reads exactly like a dead control
    /// (measured 2026-08-28, and it cost a false "DEAD toggle" report).
    @discardableResult
    private func scrollIntoView(_ el: XCUIElement, maxSwipes: Int = 12) -> Bool {
        let win = app.windows.element(boundBy: 0).frame
        // Preferred band, then a wider one. Insisting on the middle made the
        // helper fail on rows that simply cannot be centred (near the ends of
        // a short list), which reads as "UNREACHABLE" for a perfectly
        // tappable control.
        let top = win.minY + 140, bottom = win.maxY - 140
        let okTop = win.minY + 60, okBottom = win.maxY - 60
        for _ in 0..<maxSwipes {
            guard el.exists else { app.swipeUp(); usleep(700_000); continue }
            let f = el.frame
            if f.midY > top && f.midY < bottom { return true }
            if f.midY >= bottom { app.swipeUp() } else { app.swipeDown() }
            usleep(700_000)
        }
        guard el.exists else { return false }
        let m = el.frame.midY
        return m > okTop && m < okBottom
    }

    private func back() {
        let b = app.navigationBars.buttons.element(boundBy: 0)
        if b.exists { b.tap(); sleep(1) }
    }

    // MARK: - 2.1 tab bar

    /// John Howard, 2026-10-27 and 10-29: tapping a TV Special "seemingly
    /// failed to reveal its catalog", and pressing Home revealed everything he
    /// had tapped. A tile must open its page on the screen being looked at.
    func test_31_tvSpecialOpensWhereItWasTapped() {
        launch()
        app.tabBars.buttons["Browse"].tap()
        sleep(1)
        let tvChip = app.buttons["TV"].firstMatch
        if tvChip.waitForExistence(timeout: 5) { tvChip.tap() }
        sleep(2)
        snap("31-browse-tv")
        let specials = app.buttons.matching(NSPredicate(format: "label CONTAINS 'TV Specials'")).firstMatch
        XCTAssertTrue(specials.waitForExistence(timeout: 8), "TV Specials entry")
        specials.tap()
        sleep(3)
        snap("31-specials-grid")
        for round in 0..<3 {
            let tile = app.scrollViews.buttons.element(boundBy: round + 1)
            XCTAssertTrue(tile.waitForExistence(timeout: 8), "a tile")
            let label = tile.label
            let tapped = Date()
            tile.tap()
            // A second tap as soon as the first seems to have done nothing: the
            // viewer's own move. It must not stack a second page.
            let again = app.scrollViews.buttons.element(boundBy: round + 2)
            if again.exists, again.isHittable { again.tap() }
            let play = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Play' OR label BEGINSWITH 'Resume'")).firstMatch
            XCTAssertTrue(play.waitForExistence(timeout: 10), "Detail opened for \(label)")
            snap("31-open-\(Int(Date().timeIntervalSince(tapped) * 1000))ms")
            sleep(1)
            app.navigationBars.buttons.element(boundBy: 0).tap()
            sleep(2)
        }
        app.tabBars.buttons["Home"].tap()
        sleep(2)
        snap("31-home-after")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Play' OR label BEGINSWITH 'Resume'")).firstMatch.exists,
                       "Home is at its root: nothing was stacked there")
    }

    /// John Howard, 2026-11-01: the player's capsules were cut off in portrait,
    /// sat over the film in landscape and never hid; and captions came back on
    /// for every episode. The capsule must clear the notch, fade, return on a tap.
    func test_32_playerControlsAndCaptionMemory() {
        launch(["AW_START_ITEM": "his_girl_friday"])
        let play = app.buttons.matching(NSPredicate(format:
            "label BEGINSWITH[c] 'Play' OR label BEGINSWITH[c] 'Resume'")).firstMatch
        guard play.waitForExistence(timeout: 12) else { XCTFail("no Play"); return }
        play.tap()
        let captions = app.buttons["Captions"].firstMatch
        XCTAssertTrue(captions.waitForExistence(timeout: 15), "caption control")
        snap("32-portrait-shown")
        XCTAssertGreaterThan(captions.frame.minY, 40, "clear of the notch")
        sleep(7)
        snap("32-portrait-faded")
        XCTAssertFalse(captions.isHittable, "faded after a few seconds")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(1)
        snap("32-portrait-tapped")
        XCTAssertTrue(captions.isHittable, "a tap brings it back")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(1)
        snap("32-landscape")
        sleep(7)
        snap("32-landscape-faded")
        XCUIDevice.shared.orientation = .portrait
    }

    /// The last caption choice holds for the next title, across launches. Puts
    /// the viewer's setting back and asserts that it did.
    func test_33_captionChoiceIsRemembered() {
        func openPlayer(_ id: String) -> XCUIElement {
            launch(["AW_START_ITEM": id])
            let play = app.buttons.matching(NSPredicate(format:
                "label BEGINSWITH[c] 'Play' OR label BEGINSWITH[c] 'Resume'")).firstMatch
            XCTAssertTrue(play.waitForExistence(timeout: 12), "Play")
            play.tap()
            let c = app.buttons["Captions"].firstMatch
            XCTAssertTrue(c.waitForExistence(timeout: 15), "caption control")
            return c
        }
        func choose(_ c: XCUIElement, _ name: String) {
            if !c.isHittable { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(1) }
            c.tap(); sleep(1)
            app.buttons[name].firstMatch.tap(); sleep(2)
        }
        var c = openPlayer("his_girl_friday")
        let before = c.value as? String ?? ""
        snap("33-start-\(before)")
        let other = before == "Off" ? "Automatic" : "Off"
        choose(c, other)
        app.terminate()
        c = openPlayer("Shadows_on_the_Stairs_1941")
        snap("33-next-film")
        XCTAssertEqual(c.value as? String == "Off" ? "Off" : "On",
                       other == "Off" ? "Off" : "On", "the choice held for another title")
        choose(c, "Off")
        app.terminate()
        c = openPlayer("his_girl_friday")
        XCTAssertEqual(c.value as? String, "Off", "restored to Off")
    }

    /// §4.3b: a playlist plays through in the order shown, with its place on
    /// screen. Makes its own two-film list, and asserts it is gone afterward:
    /// lists sync to the owner's devices. A device with no list must not read
    /// as a pass, so nothing here may skip.
    func test_34_playlistPlaysThrough() {
        baseEnv = ["AW_MUTE": "1", "AW_NO_SYNC": "1"]
        let name = "Play audit \(Int(Date().timeIntervalSince1970) % 10000)"
        launch()
        app.buttons["Library"].firstMatch.tap(); sleep(2)
        let lists = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlists'")).firstMatch
        if lists.waitForExistence(timeout: 8) { lists.tap(); sleep(2); sweepTestPlaylists() }
        app.terminate()
        createPlaylistWithHisGirlFriday(name)

        // The second film, added to the same list.
        app.terminate()
        launch(["AW_START_TAB": "search"])
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 12), "search field")
        search.tap(); search.typeText("Shadows on the Stairs"); sleep(5)
        let hit = app.staticTexts["Shadows on the Stairs"].firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 12), "second film in Search")
        hit.tap(); sleep(3)
        openAddToPlaylist()
        let existing = app.staticTexts[name].firstMatch
        XCTAssertTrue(existing.waitForExistence(timeout: 8), "the list in the sheet")
        existing.tap(); sleep(2)
        if app.buttons["Done"].firstMatch.exists { app.buttons["Done"].firstMatch.tap(); sleep(1) }

        app.buttons["Library"].firstMatch.tap(); sleep(2)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlists'")).firstMatch.tap(); sleep(2)
        let row = app.staticTexts[name].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "the list just made")
        row.tap(); sleep(3)
        snap("34-playlist")
        let play = app.buttons["Play"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 6), "Play at the head of the list")
        XCTAssertTrue(app.buttons["Shuffle"].firstMatch.exists, "Shuffle beside it")
        play.tap()
        let next = app.buttons["Next"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 20), "Next in the player")
        sleep(1)
        snap("34-playing")
        let position = app.staticTexts.matching(NSPredicate(format: "label MATCHES '[0-9]+ of 2'")).firstMatch
        XCTAssertTrue(position.exists, "the player says where it is")
        let first = position.label
        func reveal() {
            if !next.isHittable { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(1) }
        }
        reveal()
        if first == "1 of 2" {
            next.tap(); sleep(4); reveal()
            XCTAssertEqual(position.label, "2 of 2", "Next moved on")
            snap("34-next")
            XCTAssertFalse(next.isEnabled, "nothing after the last title")
        }
        let close = app.buttons.matching(NSPredicate(format: "label == 'Close' OR label == 'Done'")).firstMatch
        if !close.isHittable { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(1) }
        close.tap(); sleep(2)

        // Shuffle opens the same player on the same list.
        app.buttons["Shuffle"].firstMatch.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 20), "Shuffle plays")
        snap("34-shuffle")
        if !close.isHittable { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(1) }
        close.tap(); sleep(2)

        app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(1)
        deletePlaylist(row)
        sweepTestPlaylists()
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Play audit '")).firstMatch.exists,
                       "CLEANUP FAILED: a test playlist is still in the Library")

        playlistRunsByItself()
    }

    /// The half of §4.3b that needs a title to END: two films under a minute,
    /// nothing pressed between them. Watch history is what the rule reads, so
    /// this starts from none for these two and leaves none.
    private func playlistRunsByItself() {
        let first = "LaSortieDeLUsineLumireLyon", second = "silent-the-kiss"
        let sweep = ["AW_TEST_SWEEP": "\(first),\(second)"]
        let name = "Play audit \(Int(Date().timeIntervalSince1970) % 10000)b"

        app.terminate()
        launch(sweep.merging(["AW_START_ITEM": first]) { a, _ in a })
        openAddToPlaylist()
        let field = app.textFields["Name"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "MISSING playlist name field")
        field.tap(); field.typeText(name + "\n"); sleep(2)
        if app.buttons["Done"].firstMatch.exists { app.buttons["Done"].firstMatch.tap(); sleep(1) }
        app.terminate()
        launch(["AW_START_ITEM": second])
        openAddToPlaylist()
        let existing = app.staticTexts[name].firstMatch
        XCTAssertTrue(existing.waitForExistence(timeout: 8), "the list in the sheet")
        existing.tap(); sleep(2)
        if app.buttons["Done"].firstMatch.exists { app.buttons["Done"].firstMatch.tap(); sleep(1) }

        app.buttons["Library"].firstMatch.tap(); sleep(2)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlists'")).firstMatch.tap(); sleep(2)
        let row = app.staticTexts[name].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "the list just made")
        row.tap(); sleep(3)

        let play = app.buttons["Play"].firstMatch
        let next = app.buttons["Next"].firstMatch
        let position = app.staticTexts.matching(NSPredicate(format: "label MATCHES '[0-9]+ of 2'")).firstMatch
        /// The position, bringing the controls back if they have faded.
        func place() -> String? {
            if !position.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(1) }
            return position.exists ? position.label : nil
        }
        func close() {
            let done = app.buttons.matching(NSPredicate(format: "label == 'Close' OR label == 'Done'")).firstMatch
            if !done.exists || !done.isHittable {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(1)
            }
            done.tap(); sleep(2)
        }

        XCTAssertTrue(play.waitForExistence(timeout: 6), "Play at the head of the list")
        play.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 20), "Next in the player")
        XCTAssertEqual(place(), "1 of 2", "nothing watched: the list starts at the top")
        snap("34-ends-first")

        var moved = false
        for _ in 0..<30 where !moved {
            sleep(5)
            moved = place() == "2 of 2"
        }
        XCTAssertTrue(moved, "the first title ended and the second did not start")
        sleep(8)
        _ = place()
        snap("34-ended-next-playing")
        close()

        XCTAssertTrue(play.waitForExistence(timeout: 6), "back on the list")
        play.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 20), "Next in the player")
        XCTAssertEqual(place(), "2 of 2", "Play starts at the first title not watched")
        snap("34-first-unwatched")

        // The last title ends: playing stops and the viewer is back on the list.
        // Hittable, not exists: Play stays in the tree behind the player.
        var back = false
        for _ in 0..<30 where !back {
            sleep(3)
            back = play.isHittable
        }
        XCTAssertTrue(back, "the list ended and left the player open")
        snap("34-list-ended")

        play.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 20), "Next in the player")
        XCTAssertEqual(place(), "1 of 2", "all watched: Play starts at the top")
        close()

        app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(1)
        deletePlaylist(row)
        sweepTestPlaylists()
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Play audit '")).firstMatch.exists,
                       "CLEANUP FAILED: a test playlist is still in the Library")

        app.terminate()
        launch(sweep.merging(["AW_START_ITEM": first]) { a, _ in a })
        let more = app.buttons["detail.more"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 20), "MISSING More on Detail")
        sleep(2)
        more.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Mark as Watched"].firstMatch.waitForExistence(timeout: 4),
                      "CLEANUP FAILED: the test left this title marked watched")
    }

    /// PlayerChrome's other tenant, photographed the way a playlist's capsule
    /// was: both orientations, and its controls inside the screen.
    func test_35_episodeCapsule() {
        baseEnv = ["AW_MUTE": "1", "AW_NO_SYNC": "1"]
        launch(["AW_START_ITEM": "the-lone-ranger-1949-s-01-e-02-the-lone-ranger-fights-on"])
        let play = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Play' OR label BEGINSWITH 'Resume'")).firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 20), "Play on the episode")
        play.tap()
        let next = app.buttons["Next"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 25), "the episode capsule")
        // Frames after a rotation read in the old orientation, so a frame
        // check says nothing here: hit-testing is the device's own answer.
        func onScreen(_ orientation: String) {
            if !next.isHittable { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(1) }
            snap("35-capsule-\(orientation)")
            for b in [app.buttons["Previous"].firstMatch, next] {
                XCTAssertTrue(b.isHittable, "\(b.label) cannot be pressed in \(orientation)")
            }
        }
        sleep(10)   // the picture is up, or the photograph shows only the capsule
        onScreen("portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        onScreen("landscape")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        app.terminate()
    }

    /// iOS-DESIGN 2.5d-a: the channel controls say what they do, Arrange
    /// opens every channel in edit mode, and Create offers a playlist. Saves
    /// nothing: Arrange is dismissed by a swipe (only Done saves) and Create
    /// by Cancel, so the owner's guide is untouched.
    func test_40_channelOptionsArrangeAndPlaylistSource() {
        launch(["AW_START_TAB": "channels", "AW_CHANNELS_MODE": "onNow"])
        let options = app.navigationBars.buttons["Channel Options"]
        tapAndExpect(options, "channel options menu", appears: app.buttons["Arrange Channels…"])
        XCTAssertTrue(app.switches["Commercial Breaks"].exists
                      || app.buttons["Commercial Breaks"].exists,
                      "the commercial-break toggle is in words")
        tapAndExpect(app.buttons["Arrange Channels…"], "arrange sheet",
                     appears: app.navigationBars["Arrange Channels"])
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'")).count > 3,
                      "every channel carries a reorder handle")
        app.navigationBars["Arrange Channels"].swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(app.navigationBars["Arrange Channels"].waitForNonExistence(timeout: 6))
        tapAndExpect(app.navigationBars.buttons["Create Channel"], "create sheet",
                     appears: app.navigationBars["Create a Channel"])
        let plays = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plays'")).firstMatch
        if plays.waitForExistence(timeout: 4) {
            tapAndExpect(plays, "plays picker", appears: app.buttons["Titles That Match"])
            app.buttons["Titles That Match"].tap()
        } else {
            snap("create sheet without playlists")
        }
        app.navigationBars["Create a Channel"].buttons["Cancel"].tap()
    }

    /// A channel made from a playlist airs that playlist, and a swipe deletes
    /// it. Off the owner's cloud (AW_NO_SYNC); the sweep launch at the end
    /// takes the list and the channel away again, and the Create sheet
    /// proves it: with no playlist left there is no "Plays" choice.
    func test_41_playlistChannelAirsAndSwipeDeletes() {
        let ids = "bb_minnie_the_moocher,steamboat-willie_1928"
        baseEnv = ["AW_NO_SYNC": "1"]
        launch(["AW_START_TAB": "channels", "AW_CHANNELS_MODE": "onNow",
                "AW_TEST_LIST": "Play audit channel|\(ids)"])
        tapAndExpect(app.navigationBars.buttons["Create Channel"], "create sheet with a playlist",
                     appears: app.navigationBars["Create a Channel"])
        let plays = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plays'")).firstMatch
        tapAndExpect(plays, "plays picker", appears: app.buttons["Play audit channel"])
        app.buttons["Play audit channel"].tap()
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Genre'")).firstMatch.exists,
                       "a playlist channel hides the filters")
        snap("playlist chosen")
        app.navigationBars["Create a Channel"].buttons["Create"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Play audit channel'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 12), "the playlist channel is in On Now")
        XCTAssertTrue(row.label.contains("Minnie") || row.label.contains("Steamboat"),
                      "it airs a title from the playlist: \(row.label)")
        snap("playlist channel on now")
        row.swipeLeft()
        tapAndExpect(app.buttons["Delete"], "swipe delete", appears: app.navigationBars.firstMatch)
        XCTAssertTrue(row.waitForNonExistence(timeout: 8), "the swipe deleted the channel")

        app.terminate()
        launch(["AW_START_TAB": "channels", "AW_TEST_SWEEP": ids])
        app.navigationBars.buttons["Create Channel"].tap()
        XCTAssertTrue(app.navigationBars["Create a Channel"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plays'")).firstMatch
                        .waitForExistence(timeout: 3), "the sweep removed the test playlist")
        app.navigationBars["Create a Channel"].buttons["Cancel"].tap()
    }

    /// In an arranged guide a new channel joins the end, off the page: the app
    /// goes to it, in both of the phone's views. Swept afterwards.
    func test_54_newChannelIsShown() {
        let ids = "bb_minnie_the_moocher,steamboat-willie_1928"
        baseEnv = ["AW_NO_SYNC": "1", "AW_ARRANGED": "1"]
        for mode in ["onNow", "guide"] {
            launch(["AW_START_TAB": "channels", "AW_CHANNELS_MODE": mode, "AW_TEST_LIST": "Play audit channel|\(ids)"])
            let create = app.navigationBars.buttons["Create Channel"]
            XCTAssertTrue(create.waitForExistence(timeout: 12)); create.tap()
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plays'")).firstMatch.tap()
            app.buttons["Play audit channel"].tap(); sleep(1)
            app.navigationBars["Create a Channel"].buttons["Create"].tap(); sleep(4)
            snap("made-\(mode)")
            let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Play audit channel'")).firstMatch
            XCTAssertTrue(row.exists && app.frame.insetBy(dx: 0, dy: 60).contains(CGPoint(x: row.frame.midX, y: row.frame.midY)),
                          "\(mode): the new channel is on the page")
            app.terminate()
            launch(["AW_START_TAB": "channels", "AW_TEST_SWEEP": ids]); sleep(2)
            XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Play audit channel'"))
                            .firstMatch.exists, "CLEANUP FAILED")
            app.terminate()
        }
    }

    func test_01_everyTabOpens() {
        launch()
        // Search LAST: on iOS 26 the search tab REPLACES the tab bar with a
        // search field (verified on the device), so visiting it mid-loop makes
        // every later tab unreachable — a harness artifact that reads exactly
        // like a missing tab.
        for tab in ["Home", "Browse", "Channels", "Library", "Search"] {
            let button = app.tabBars.buttons[tab]
            XCTAssertTrue(button.waitForExistence(timeout: 10), "MISSING tab \(tab)")
            button.tap()
            sleep(3)
            snap("tab-\(tab)")
            // A tab that draws nothing is a tab that failed to load.
            XCTAssertGreaterThan(app.staticTexts.count, 1, "EMPTY tab \(tab)")
        }
    }

    // MARK: - 2.3 Settings, and every toggle in it

    func test_02_settingsAndToggles() {
        launch()
        let gear = app.buttons["Settings"].firstMatch
        let gearAlt = app.images["gearshape"].firstMatch
        let target = gear.exists ? gear : gearAlt
        _ = tapAndExpect(target, "settings-open",
                         appears: app.navigationBars["Settings"])
        snap("settings-top")

        // Two passes, because a Form renders lazily AND re-renders when a
        // toggle flips: FIRST collect every switch's label by scrolling to the
        // bottom, THEN flip each one by label. Iterating by index breaks the
        // moment a flip rebuilds the tree ("no matches for element at index 2").
        var labels: [String] = []
        for _ in 0..<12 {
            for i in 0..<app.switches.count {
                let sw = app.switches.element(boundBy: i)
                guard sw.exists else { continue }
                let n = sw.label
                if !n.isEmpty && !labels.contains(n) { labels.append(n) }
            }
            app.swipeUp(); usleep(700_000)
        }
        snap("settings-bottom")
        XCTAssertGreaterThan(labels.count, 3,
                             "Settings exposed only \(labels.count) toggles")

        var dead: [String] = []
        var unreachable: [String] = []
        // One Settings session for the whole walk: since the sheet stopped
        // being torn down on every flip (the .id fix in HomeView), the scroll
        // position survives, so relaunching the app per toggle is no longer
        // needed — and the walk is a truer picture of a viewer editing several
        // preferences in a row.
        for name in labels {
            let sw = app.switches[name].firstMatch
            var reached = false
            for attempt in 0..<3 {
                if !sw.exists {
                    // Sweep the whole page: the row may be above or below.
                    for _ in 0..<8 where !sw.exists {
                        attempt == 0 ? app.swipeUp() : app.swipeDown()
                        usleep(700_000)
                    }
                }
                if sw.exists, scrollIntoView(sw) { reached = true; break }
            }
            guard reached else { unreachable.append(name); continue }

            let before = sw.value as? String
            let t0 = Date()
            // Trailing edge, NOT the row centre: XCUITest exposes a SwiftUI
            // Toggle as the whole 358pt row, so .tap() lands on the label and
            // does nothing. Nine toggles read as "dead" that way before
            // test_13 proved by EFFECT that they all work.
            sw.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            let back = app.switches[name].firstMatch.waitForExistence(timeout: 20)
            let settle = Date().timeIntervalSince(t0)
            print("[AWAUDIT] \(name): settled in \(String(format: "%.1f", settle))s")
            XCTAssertTrue(back, "toggle \(name) never came back after tapping")
            // 12s catches a HANG, not slowness: ~4s of this is XCUITest's own
            // accessibility snapshot on an A14, proven by the internal control
            // — "Transcribe films with no subtitles" touches no catalog data
            // at all and still measures 3.8s, so a full catalog re-query costs
            // only ~1.2s on top. Asserting near the floor measures the harness.
            XCTAssertLessThan(settle, 12.0,
                "HUNG toggle \(name) — \(String(format: "%.1f", settle))s to redraw")
            let after = app.switches[name].firstMatch.value as? String
            if before == after {
                dead.append(name)
                snap("dead-toggle-\(name.prefix(20))")
            } else {
                app.switches[name].firstMatch
                    .coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
                _ = app.switches[name].firstMatch.waitForExistence(timeout: 20)
            }
        }
        XCTAssertTrue(dead.isEmpty, "DEAD toggles: \(dead.joined(separator: ", "))")
        XCTAssertTrue(unreachable.isEmpty,
                      "UNREACHABLE toggles: \(unreachable.joined(separator: ", "))")
        print("[AWAUDIT] settings toggles exercised: \(labels.count)")
    }

    // MARK: - 2.4/2.5 Home discovery

    func test_03_homeShelvesAndTiles() {
        launch()
        snap("home-top")
        for i in 1...5 {                 // every shelf, for posters and clipping
            app.swipeUp(velocity: .slow); sleep(2); snap("home-scroll-\(i)")
        }
    }

    func test_04_categoryTileOpensGrid() {
        launch()
        let tile = app.buttons.matching(NSPredicate(format:
            "label CONTAINS[c] 'Feature Films' OR label CONTAINS[c] 'Classic TV'")).firstMatch
        guard tile.waitForExistence(timeout: 12) else {
            XCTFail("MISSING category tile"); return
        }
        tile.tap(); sleep(4)
        snap("category-grid")
        XCTAssertTrue(app.navigationBars.count > 0, "DEAD category tile")
    }

    // MARK: - 2.6-2.15 Detail's controls

    func test_05_detailControls() {
        launch(["AW_START_ITEM": "his_girl_friday"])
        snap("detail-top")

        // Favourite must FLIP, not merely exist. Its label is state-describing,
        // so match on either half.
        let heart = app.buttons.matching(NSPredicate(format:
            "label CONTAINS[c] 'favorites'")).firstMatch
        if heart.waitForExistence(timeout: 8) {
            let before = heart.label
            heart.tap(); sleep(2); snap("detail-favorited")
            let after = app.buttons.matching(NSPredicate(format:
                "label CONTAINS[c] 'favorites'")).firstMatch.label
            XCTAssertNotEqual(before, after, "DEAD favourite — label never changed")
            app.buttons.matching(NSPredicate(format:
                "label CONTAINS[c] 'favorites'")).firstMatch.tap()   // restore
            sleep(1)
        } else {
            XCTFail("MISSING favourite button")
        }

        // The rest of the actions live in the More menu (iPhone Detail redesign,
        // v1.42.772): every one must be IN it. Opened by id — the synopsis's
        // "More" link shares the word.
        let more = app.buttons["detail.more"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 10), "MISSING More on Detail")
        _ = scrollIntoView(more)
        for label in ["Add to Playlist", "Subtitles", "Create a Clip", "Choose Version", "Share Link…"] {
            if !app.buttons[label].firstMatch.exists { more.tap(); sleep(2) }
            if !app.buttons[label].firstMatch.waitForExistence(timeout: 4) {
                XCTFail("MISSING action in More: \(label)")
            }
        }
        snap("detail-more-menu")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap(); sleep(1)
        snap("detail-after-actions")
    }

    func test_06_detailScrolledForClipping() {
        launch(["AW_START_ITEM": "his_girl_friday"])
        for i in 1...4 { app.swipeUp(); sleep(2); snap("detail-scroll-\(i)") }
    }

    // MARK: - 2.16 Browse facets and sort

    func test_07_browseFacetsAndSort() {
        launch(["AW_START_TAB": "browse"])
        snap("browse-top")
        for chip in ["Films", "TV", "Collections"] {
            let b = app.buttons[chip].firstMatch
            if b.waitForExistence(timeout: 6) {
                b.tap(); sleep(3); snap("browse-\(chip)")
            }
        }
    }

    // MARK: - 2.17 Search actually searches

    func test_08_searchReturnsResults() {
        launch(["AW_START_TAB": "search"])
        let field = app.searchFields.firstMatch
        guard field.waitForExistence(timeout: 12) else {
            XCTFail("MISSING search field"); return
        }
        field.tap()
        field.typeText("chaplin")
        sleep(5)
        snap("search-results")
        // The empty-state copy must be GONE — that is the observable change.
        XCTAssertFalse(app.staticTexts["Search the archive"].exists,
                       "DEAD search — empty state still showing after a query")
    }

    // MARK: - 2.19 Library sub-tabs

    func test_09_librarySubTabs() {
        launch(["AW_START_TAB": "library"])
        for t in ["Favorites", "History", "Playlists", "Clips"] {
            let b = app.buttons[t].firstMatch
            if b.waitForExistence(timeout: 6) {
                b.tap(); sleep(2); snap("library-\(t)")
            }
        }
    }

    /// Favorites was a blank page for anyone who HAD favorites, from 1.47.2 to 1.52.13:
    /// test_09 opened it on a phone with none. Saves one, sees it, takes it off again.
    func test_58_favoritesShowsWhatWasSaved() {
        let heart = NSPredicate(format: "label CONTAINS[c] 'favorites'")
        func press(_ want: String) {
            launch(["AW_START_ITEM": "his_girl_friday"])
            let b = app.buttons.matching(heart).firstMatch
            XCTAssertTrue(b.waitForExistence(timeout: 12), "no favorite button")
            if b.label.lowercased().contains(want) { b.tap(); sleep(2) }
            XCTAssertFalse(app.buttons.matching(heart).firstMatch.label.lowercased().contains(want), "the press did nothing")
        }
        press("add to")
        launch(["AW_START_TAB": "library"])
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Favorites'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 12), "no Favorites row")
        row.tap(); sleep(3); snap("favorites-page")
        XCTAssertTrue(app.navigationBars["Favorites"].exists, "Favorites did not open")
        let film = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'His Girl Friday'")).firstMatch
        XCTAssertTrue(film.waitForExistence(timeout: 8), "Favorites is blank with a film saved")
        press("remove from")
        let after = app.buttons.matching(heart).firstMatch.label
        XCTAssertTrue(after.lowercased().contains("add to"), "the film is still saved: \(after)")
    }

    /// The owner, on the live 1.42.94: "I don't see any way to share
    /// playlists." There was one — a LEADING SWIPE on the Library row and
    /// nothing else. This test asserts the two visible routes that replaced
    /// it: a Share icon in the playlist's own toolbar, and a long-press menu
    /// on the row. It creates its own playlist first, because the test rig's
    /// library is empty, and removes it at the end.
    func test_12_playlistShareIsVisible() {
        let name = "Share audit \(Int(Date().timeIntervalSince1970) % 10000)"
        createPlaylistWithHisGirlFriday(name)

        // Library → Playlists → the row.
        app.buttons["Library"].firstMatch.tap(); sleep(2)
        let playlists = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlists'")).firstMatch
        XCTAssertTrue(playlists.waitForExistence(timeout: 8)); playlists.tap(); sleep(2)
        let row = app.staticTexts[name].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "MISSING the playlist row just created")
        snap("playlist-row")

        // Route 1: long-press → "Share playlist" in a context menu.
        row.press(forDuration: 1.2)
        let menuShare = app.buttons["Share Playlist"].firstMatch
        let menuOK = menuShare.waitForExistence(timeout: 6)
        snap("playlist-row-menu")
        XCTAssertTrue(menuOK, "MISSING Share playlist in the row's long-press menu")
        if menuOK { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap(); sleep(1) }

        // Route 2: open the playlist → a Share icon in its toolbar → the sheet.
        row.tap(); sleep(2)
        let nav = app.navigationBars[name]
        XCTAssertTrue(nav.waitForExistence(timeout: 8), "playlist screen did not open")
        // Exactly "Share": the list's own name ("Share audit …") is the title
        // menu's button and contains the word too.
        let share = nav.buttons.matching(NSPredicate(format: "label ==[c] 'share'")).firstMatch
        let shareOK = share.waitForExistence(timeout: 6)
        snap("playlist-screen")
        XCTAssertTrue(shareOK, "MISSING a visible Share button on the playlist screen")
        if shareOK {
            share.tap()
            let sheet = app.otherElements["ActivityListView"].firstMatch
            let sheetOK = sheet.waitForExistence(timeout: 10)
            snap("playlist-share-sheet")
            XCTAssertTrue(sheetOK, "DEAD Share — no share sheet appeared")
            if sheetOK {
                let close = app.buttons["Close"].firstMatch
                if close.waitForExistence(timeout: 4) { close.tap() } else { app.swipeDown() }
                sleep(1)
            }
        }

        // Cleanup: back to the list, swipe-to-delete the playlist we made. A
        // delete is confirmed since 2026-10-27 (iOS-DESIGN §4.3a), and the
        // cleanup ASSERTS the list is gone — it syncs to the owner's devices.
        app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(1)
        deletePlaylist(row)
        snap("playlist-cleanup")
    }

    /// Search → His Girl Friday → More → Add to Playlist → a new list of it.
    /// By Search, not a Home tile: Home's shelves rotate daily.
    private func createPlaylistWithHisGirlFriday(_ name: String) {
        launch(["AW_START_TAB": "search"])
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 12), "MISSING search field")
        search.tap(); search.typeText("His Girl Friday"); sleep(5)
        let hit = app.staticTexts["His Girl Friday"].firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 12), "MISSING His Girl Friday in Search")
        hit.tap(); sleep(3)
        openAddToPlaylist()
        let field = app.textFields["Name"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "MISSING playlist name field")
        field.tap(); field.typeText(name + "\n"); sleep(2)   // Return = Create (onSubmit)
        if app.buttons["Done"].firstMatch.exists { app.buttons["Done"].firstMatch.tap(); sleep(1) }
    }

    /// Detail → More → Add to Playlist (it moved into the action row's More
    /// menu; the tests still looked for a top-level button).
    private func openAddToPlaylist() {
        // By id: the synopsis's "More" link shares the label, and which of the
        // two a label query found first decided whether this helper worked.
        let more = app.buttons["detail.more"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 20), "MISSING More on Detail")
        sleep(2)   // Detail settles (its artwork and More Like This load) before a menu opens
        let add = app.buttons["Add to Playlist"].firstMatch
        for _ in 0..<2 where !add.exists {
            more.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            _ = add.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(add.exists, "MISSING Add to Playlist in Detail's More menu")
        add.tap()
    }

    /// Lists only these tests ever name ("Share audit …", "Edit audit …"), left
    /// by a run that failed before its cleanup: never anything else of the
    /// owner's. Run on the Playlists screen, before and after a test.
    private func sweepTestPlaylists() {
        for prefix in ["Share audit ", "Edit audit ", "Play audit "] {
            for _ in 0..<12 {
                let stray = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
                guard stray.exists else { break }
                deletePlaylist(stray)
            }
        }
    }

    /// Swipe → Delete → confirm, then assert the row is gone.
    private func deletePlaylist(_ row: XCUIElement) {
        guard row.waitForExistence(timeout: 6) else { return }
        // Assert on THIS row's name: a query re-resolves to the next match.
        let label = row.label
        row.swipeLeft()
        let del = app.buttons["Delete"].firstMatch
        if del.waitForExistence(timeout: 4) { del.tap() }
        let confirm = app.buttons["Delete Playlist"].firstMatch
        if confirm.waitForExistence(timeout: 4) { confirm.tap() }
        sleep(2)
        XCTAssertFalse(app.staticTexts[label].exists, "CLEANUP FAILED: \(label) is still in the Library")
    }

    /// iOS-DESIGN §4.3a, from a viewer's emails (docs/USER-FEEDBACK-2026-10.md):
    /// a film leaves a playlist from the playlist, a list renames, and Delete
    /// is in the row's menu, not only a swipe. Makes and removes its own list.
    func test_30_playlistEditing() {
        let stamp = Int(Date().timeIntervalSince1970) % 10000
        let name = "Edit audit \(stamp)", renamed = "Edit audit renamed \(stamp)"
        // First, any list an earlier failed run left behind.
        launch()
        app.buttons["Library"].firstMatch.tap(); sleep(2)
        let lists = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlists'")).firstMatch
        if lists.waitForExistence(timeout: 8) { lists.tap(); sleep(2); sweepTestPlaylists() }
        app.terminate()
        createPlaylistWithHisGirlFriday(name)

        app.buttons["Library"].firstMatch.tap(); sleep(2)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlists'")).firstMatch.tap(); sleep(2)
        let row = app.staticTexts[name].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "MISSING the playlist row just created")
        XCTAssertTrue(app.buttons["Sort"].firstMatch.exists, "MISSING the playlist list's Sort menu")

        // The row's menu: Rename… and Delete Playlist…, not only swipes.
        row.press(forDuration: 1.2)
        let renameItem = app.buttons["Rename…"].firstMatch
        XCTAssertTrue(renameItem.waitForExistence(timeout: 6), "MISSING Rename… in the row's menu")
        XCTAssertTrue(app.buttons["Delete Playlist…"].firstMatch.exists, "MISSING Delete Playlist… in the row's menu")
        snap("playlist-row-menu-edit")
        renameItem.tap()
        let nameField = app.alerts.textFields.firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 6), "MISSING the rename field")
        nameField.tap()
        nameField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: name.count + 4) + renamed)
        sleep(1)   // the keyboard settles its suggestion first; a tap before it is swallowed
        app.alerts.buttons["Rename"].tap(); sleep(2)
        let renamedRow = app.staticTexts[renamed].firstMatch
        XCTAssertTrue(renamedRow.waitForExistence(timeout: 6), "DEAD Rename — the new name did not appear")
        snap("playlist-renamed")

        // Inside: long-press the film → Remove from Playlist → empty.
        (renamedRow.exists ? renamedRow : row).tap(); sleep(2)
        let poster = app.staticTexts["His Girl Friday"].firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 8), "MISSING the film inside the playlist")
        poster.press(forDuration: 1.2)
        let removeItem = app.buttons["Remove from Playlist"].firstMatch
        XCTAssertTrue(removeItem.waitForExistence(timeout: 6), "MISSING Remove from Playlist on a film's long-press")
        snap("playlist-film-menu")
        if removeItem.exists { removeItem.tap(); sleep(2) }
        XCTAssertTrue(app.staticTexts["Empty playlist"].firstMatch.waitForExistence(timeout: 6),
                      "DEAD Remove from Playlist — the film is still listed")
        snap("playlist-emptied")

        app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(1)
        deletePlaylist(renamedRow.exists ? renamedRow : row)
        sweepTestPlaylists()
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Share audit ' OR label BEGINSWITH 'Edit audit '")).firstMatch.exists,
                       "CLEANUP FAILED: a test playlist is still in the Library")
        snap("playlist-edit-cleanup")
    }

    /// Isolates the "dead toggle" report: which switch, by LABEL, and does it
    /// flip when tapped on its own row rather than by index? An index says
    /// nothing about which control was hit, and a control scrolled under the
    /// keyboard or a section header is not the same finding as a dead one.
    func test_11_settingsToggleDiagnostic() {
        launch()
        let gear = app.buttons["Settings"].firstMatch
        let target = gear.exists ? gear : app.images["gearshape"].firstMatch
        _ = tapAndExpect(target, "diag-settings-open",
                         appears: app.navigationBars["Settings"])

        for i in 0..<app.switches.count {
            let sw = app.switches.element(boundBy: i)
            guard sw.exists else { continue }
            print("[AWSWITCH] #\(i) label=\(sw.label) value=\(sw.value as? String ?? "nil") " +
                  "hittable=\(sw.isHittable) frame=\(sw.frame)")
        }

        // Tap each by label, scrolling it into view first.
        for i in 0..<app.switches.count {
            let sw = app.switches.element(boundBy: i)
            guard sw.exists else { continue }
            let name = sw.label
            if !sw.isHittable { app.swipeUp(); sleep(1) }
            guard sw.isHittable else {
                print("[AWSWITCH] SKIP unreachable \(name)"); continue
            }
            let before = sw.value as? String
            sw.tap(); sleep(2)
            let after = app.switches.element(boundBy: i).value as? String
            print("[AWSWITCH] TAP \(name): \(before ?? "nil") -> \(after ?? "nil")")
            if before == after {
                snap("dead-toggle-\(name.prefix(24))")
            } else {
                sw.tap(); sleep(1)      // restore
            }
        }
        snap("diag-settings-end")
    }

    /// Decisive experiment for the 9-of-9 "dead toggle" report. XCUITest
    /// exposes a SwiftUI Toggle as an element spanning the WHOLE ROW (358pt
    /// wide), so `.tap()` lands on the label, not the switch. This tries the
    /// row centre and then the switch itself, and judges by the PIXELS in the
    /// control's own frame — the reported `value` is what is in doubt.
    func test_12_toggleTapStrategies() {
        launch()
        let gear = app.buttons["Settings"].firstMatch
        let target = gear.exists ? gear : app.images["gearshape"].firstMatch
        _ = tapAndExpect(target, "strategy-settings", appears: app.navigationBars["Settings"])

        let name = "Show Mature Collections"
        let sw = app.switches[name].firstMatch
        // A Form renders lazily: the row does not EXIST in the tree until it
        // is scrolled near, so waiting for it without scrolling never resolves.
        for _ in 0..<10 where !sw.exists { app.swipeUp(); sleep(1) }
        guard sw.exists, scrollIntoView(sw) else {
            XCTFail("could not reach \(name)"); return
        }
        print("[AWSWITCH] frame=\(sw.frame) value=\(sw.value as? String ?? "nil")")

        snap("strategy-0-before")
        sw.tap(); sleep(2)
        print("[AWSWITCH] after ROW-CENTRE tap: \(sw.value as? String ?? "nil")")
        snap("strategy-1-after-row-centre")

        // The switch control itself lives at the trailing edge of the row.
        sw.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        sleep(2)
        print("[AWSWITCH] after TRAILING tap: \(sw.value as? String ?? "nil")")
        snap("strategy-2-after-trailing")
    }

    /// Settings judged by EFFECT, not by the value XCUITest reports. Turning
    /// a category off must remove its tile from Home — that is what the
    /// viewer actually experiences, and it cannot be faked by an element's
    /// self-description. Also settles which tap lands on a SwiftUI Toggle.
    func test_13_settingsToggleChangesHome() {
        launch()
        // Baseline: the Feature Films tile is on Home.
        let tile = app.buttons.matching(NSPredicate(format:
            "label CONTAINS[c] 'Feature Films'")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 15),
                      "no Feature Films tile to begin with")
        snap("effect-0-home-before")

        func openSettings() {
            let gear = app.buttons["Settings"].firstMatch
            let t = gear.exists ? gear : app.images["gearshape"].firstMatch
            t.tap()
            _ = app.navigationBars["Settings"].waitForExistence(timeout: 10)
        }
        func closeSettings() {
            let done = app.buttons["Done"].firstMatch
            if done.exists { done.tap() } else { app.swipeDown() }
            sleep(3)
        }
        /// Tap the switch CONTROL at the row's trailing edge, not the row centre.
        func flip(_ name: String) {
            let sw = app.switches[name].firstMatch
            for _ in 0..<12 where !sw.exists { app.swipeUp(); sleep(1) }
            XCTAssertTrue(sw.exists, "missing toggle \(name)")
            _ = scrollIntoView(sw)
            sw.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            sleep(2)
        }

        openSettings()
        flip("Feature Films")
        snap("effect-1-toggled-off")
        closeSettings()
        snap("effect-2-home-after")

        let stillThere = app.buttons.matching(NSPredicate(format:
            "label CONTAINS[c] 'Feature Films'")).firstMatch.waitForExistence(timeout: 6)
        XCTAssertFalse(stillThere,
            "DEAD Settings toggle — Feature Films still on Home after hiding it")

        // Restore, and prove the restore worked too.
        openSettings()
        flip("Feature Films")
        closeSettings()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:
            "label CONTAINS[c] 'Feature Films'")).firstMatch.waitForExistence(timeout: 10),
            "category did not come back — the audit must leave no trace")
        snap("effect-3-home-restored")
    }

    /// Characterises the mature-content toggle's cost. It is the one control
    /// that changes what EVERY query returns, so it invalidates the whole
    /// catalog view (`dbVersion`) — on an A14 that showed as 24.6s with the
    /// row absent from the tree. Frozen, or merely re-rendering?
    func test_14_matureToggleCost() {
        launch()
        let gear = app.buttons["Settings"].firstMatch
        (gear.exists ? gear : app.images["gearshape"].firstMatch).tap()
        _ = app.navigationBars["Settings"].waitForExistence(timeout: 10)

        let name = "Show Mature Collections"
        let sw = app.switches[name].firstMatch
        for _ in 0..<12 where !sw.exists { app.swipeUp(); usleep(700_000) }
        guard sw.exists, scrollIntoView(sw) else { XCTFail("unreachable"); return }

        let t0 = Date()
        sw.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()

        // Poll a control that does NOT depend on the catalog. If Done stays
        // resolvable the app is alive and only the list is rebuilding; if it
        // vanishes too, the main thread is blocked.
        var doneAliveThroughout = true
        var switchBackAt: Double? = nil
        for i in 0..<30 {
            let dt = Date().timeIntervalSince(t0)
            let doneAlive = app.buttons["Done"].firstMatch.exists
            let swAlive = app.switches[name].firstMatch.exists
            if !doneAlive { doneAliveThroughout = false }
            if swAlive && switchBackAt == nil { switchBackAt = dt }
            print("[AWCOST] t=\(String(format: "%.1f", dt))s done=\(doneAlive) switch=\(swAlive)")
            if swAlive { break }
            if i % 4 == 0 { snap("cost-t\(Int(dt))") }
            usleep(900_000)
        }
        print("[AWCOST] RESULT settled=\(switchBackAt.map { String(format: "%.1f", $0) } ?? "never") " +
              "mainThreadAliveThroughout=\(doneAliveThroughout)")
        snap("cost-end")

        // Leave the device as we found it.
        if app.switches[name].firstMatch.exists {
            app.switches[name].firstMatch
                .coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            _ = app.switches[name].firstMatch.waitForExistence(timeout: 40)
        }
    }

    // MARK: - remaining surfaces (T1.9-1.11, T2.14/2.15/2.18/2.20/2.22)

    /// A series spine: card -> season -> episode. TV is the surface most
    /// likely to differ from film, and it has never been shot on this device.
    func test_15_seriesDetail() {
        launch(["AW_START_ITEM": "series:four-star-playhouse-1952"])
        snap("series-top")
        XCTAssertTrue(app.staticTexts.count > 2, "series Detail drew nothing")
        for i in 1...3 { app.swipeUp(); sleep(2); snap("series-scroll-\(i)") }
    }

    /// Collections, reached the way a viewer reaches them.
    func test_16_collections() {
        launch(["AW_START_TAB": "browse"])
        let chip = app.buttons["Collections"].firstMatch
        guard chip.waitForExistence(timeout: 12) else {
            XCTFail("MISSING Collections chip"); return
        }
        chip.tap(); sleep(4); snap("collections-grid")
        let first = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Film Noir'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 8), "MISSING collection cards")
        first.tap(); sleep(4); snap("collection-opened")
        XCTAssertTrue(app.staticTexts["Film Noir"].firstMatch.exists, "the collection did not open")
    }

    /// Cast bubble -> that person's other films, and More Like This. Both are
    /// pushes from Detail, so both prove navigation as well as the control.
    func test_17_castAndRelated() {
        launch(["AW_START_ITEM": "his_girl_friday"])
        // Scroll to the cast row.
        for _ in 0..<4 { app.swipeUp(); sleep(1) }
        snap("detail-cast-row")
        let bubble = app.buttons.matching(NSPredicate(format:
            "label CONTAINS[c] 'Cary Grant' OR label CONTAINS[c] 'Howard Hawks'")).firstMatch
        if bubble.waitForExistence(timeout: 6), scrollIntoView(bubble) {
            bubble.tap(); sleep(4); snap("person-browse")
            XCTAssertTrue(app.navigationBars.count > 0, "DEAD cast bubble")
            back()
        } else {
            snap("cast-bubble-not-found")
        }
        for _ in 0..<3 { app.swipeUp(); sleep(1) }
        snap("detail-more-like-this")
    }

    /// Back must return from every pushed screen — a trap here strands the
    /// viewer, and it is the cheapest thing in the app to get wrong.
    func test_18_backNavigation() {
        launch()
        let tile = app.buttons.matching(NSPredicate(format:
            "label CONTAINS[c] 'Feature Films'")).firstMatch
        guard tile.waitForExistence(timeout: 12) else { XCTFail("no tile"); return }
        tile.tap(); sleep(4)
        XCTAssertTrue(app.navigationBars.count > 0, "no push happened")
        back(); sleep(2); snap("back-to-home")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:
            "label CONTAINS[c] 'Feature Films'")).firstMatch.waitForExistence(timeout: 10),
            "Back did not return to Home")
    }

    /// Channels: tune in and confirm something plays.
    func test_19_channelsTuneIn() {
        launch(["AW_START_TAB": "channels"])
        snap("channels-guide")
        let cell = app.buttons.element(boundBy: 2)
        guard cell.exists, cell.isHittable else {
            XCTFail("no tappable channel cell"); return
        }
        cell.tap(); sleep(12); snap("channel-tuned")
    }

    /// Search filters, which exist only once results are on screen.
    func test_20_searchFilters() {
        launch(["AW_START_TAB": "search"])
        let field = app.searchFields.firstMatch
        guard field.waitForExistence(timeout: 12) else { XCTFail("no field"); return }
        field.tap(); field.typeText("chaplin"); sleep(5)
        snap("search-before-filter")
        // The type/decade menus appear above the results.
        let filter = app.buttons.matching(NSPredicate(format:
            "label CONTAINS[c] 'Type' OR label CONTAINS[c] 'Decade' OR label CONTAINS[c] 'filter'")).firstMatch
        if filter.waitForExistence(timeout: 6) {
            filter.tap(); sleep(2); snap("search-filter-menu")
        } else {
            snap("search-no-filter-control")
        }
    }

    /// Is the Search Filter menu REACHABLE? It is a top-bar toolbar item, and
    /// iOS 26 replaces the bar's trailing items with Cancel while the search
    /// field has focus — so a control that only exists there could be
    /// unreachable in practice. Dismiss the keyboard and look again.
    func test_21_searchFilterReachable() {
        launch(["AW_START_TAB": "search"])
        let field = app.searchFields.firstMatch
        guard field.waitForExistence(timeout: 12) else { XCTFail("no field"); return }
        field.tap(); field.typeText("chaplin"); sleep(5)

        func filterExists() -> Bool { app.buttons["Filters"].firstMatch.exists }
        let whileTyping = filterExists()
        app.typeText("\n"); sleep(2)
        snap("search-keyboard-dismissed")
        XCTAssertTrue(whileTyping || filterExists(), "UNREACHABLE Search filter")

        // The whole search is filtered, not the first 200 hits of it.
        func titles() -> Int {
            let t = app.staticTexts.matching(NSPredicate(format: "label MATCHES '[0-9,]+ titles?'")).firstMatch
            return Int(t.label.filter(\.isNumber)) ?? -1
        }
        let all = titles()
        app.buttons["Filters"].firstMatch.tap(); sleep(2)
        app.buttons["Type, Any"].firstMatch.tap(); sleep(2)
        snap("search-type-list")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Documentary,'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6), "Documentary is offered for chaplin")
        let promised = Int(row.label.filter(\.isNumber)) ?? -2
        row.tap(); sleep(2)
        closeFilters()
        XCTAssertEqual(titles(), promised, "the results are what the list promised")
        XCTAssertLessThan(promised, all)
        snap("search-documentary")
        app.buttons["Remove Documentary"].firstMatch.tap(); sleep(2)
        XCTAssertEqual(titles(), all, "removing the filter brings the search back")
    }

    /// Archive.org reviews were clamped to six lines with no way to read the
    /// rest, so a long one ended mid-sentence (owner, 2026-08-28). The test is
    /// by EFFECT: the visible text must actually GROW when expanded — a
    /// "Show more" button that changes its own label proves nothing.
    func test_25_reviewsExpand() {
        launch(["AW_START_ITEM": "his_girl_friday"])
        // Reviews live below the synopsis, cast and facts.
        var found = false
        for i in 0..<10 {
            if app.buttons["Show more"].firstMatch.exists { found = true; break }
            app.swipeUp(); sleep(1)
            snap("reviews-scroll-\(i)")
        }
        guard found else {
            XCTFail("no expandable review found — is the clamp affordance missing?")
            return
        }
        let more = app.buttons["Show more"].firstMatch
        guard scrollIntoView(more) else { XCTFail("Show more unreachable"); return }

        // Measure the review belonging to THIS button — the long text directly
        // above it. Taking the tallest text on screen measured the synopsis
        // instead, which never changes, and reported a working expander as
        // dead (306pt -> 306pt).
        let anchorY = more.frame.minY
        let before = reviewHeight(above: anchorY)
        snap("reviews-collapsed")
        more.tap(); sleep(2)
        let after = reviewHeight(above: anchorY)
        snap("reviews-expanded")
        print("[AWREVIEW] tallest review text: \(Int(before))pt -> \(Int(after))pt")

        XCTAssertGreaterThan(after, before,
            "DEAD review expander — the text did not grow (\(Int(before)) -> \(Int(after)))")
        XCTAssertTrue(app.buttons["Show less"].firstMatch.exists,
                      "expanded, but the control still offers to expand")
    }

    /// Height of the long text whose bottom sits just above `y` — the review
    /// body belonging to the control at that position.
    private func reviewHeight(above y: CGFloat) -> CGFloat {
        var best = CGFloat(0)
        var bestGap = CGFloat.greatestFiniteMagnitude
        for t in app.staticTexts.allElementsBoundByIndex {
            guard let snap = try? t.snapshot(), snap.label.count > 80 else { continue }
            let gap = y - snap.frame.maxY
            if gap >= -2, gap < bestGap { bestGap = gap; best = snap.frame.height }
        }
        return best
    }

    /// A save that fails says why and offers Settings; it had said "Saved".
    /// The clip it makes is deleted.
    func test_53_clipSaveTellsTheTruth() {
        baseEnv = ["AW_NO_SYNC": "1", "AW_MUTE": "1", "AW_FAIL_SAVE": "1"]
        let rows = app.buttons.matching(NSPredicate(format: "label == 'Share Clip'"))
        func openClips() {
            goTab("Library")
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Clips'")).firstMatch.tap(); sleep(2)
        }
        launch(); openClips()
        let before = rows.count
        launch(["AW_START_ITEM": "steamboat-willie_1928"])
        let more = app.buttons["detail.more"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 20)); more.tap()
        app.buttons["Create a Clip"].firstMatch.tap()
        let create = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Create ' AND label != 'Create a Clip'")).firstMatch
        XCTAssertTrue(create.waitForExistence(timeout: 30))
        for _ in 0..<40 where !(create.exists && create.isEnabled) { sleep(1) }
        _ = scrollIntoView(create)
        create.tap()
        let save = app.buttons["Save"].firstMatch
        guard save.waitForExistence(timeout: 150) else { XCTFail("the clip was not made"); return }
        save.tap(); sleep(2)
        snap("clip-save-refused")
        XCTAssertFalse(app.buttons["Saved"].exists, "a refused save is not called Saved")
        XCTAssertTrue(app.buttons["Open Settings"].exists && save.isEnabled, "the reason, the way out, and another try")
        launch(); openClips()
        guard rows.count == before + 1 else { XCTFail("the test clip's row"); return }
        app.cells.containing(NSPredicate(format: "label CONTAINS 'Steamboat Willie'")).firstMatch.press(forDuration: 1.3)
        app.buttons["Delete Clip"].firstMatch.tap(); sleep(2)
        XCTAssertEqual(rows.count, before, "CLEANUP FAILED: the test clip is still in the Library")
        app.terminate()
    }

    /// The first copy is not there (AW_FAIL_COPIES): another copy of the same film
    /// plays, with no error shown (tvOS-DESIGN §8.0).
    func test_55_aDeadCopyIsAnswered() {
        baseEnv = ["AW_NO_SYNC": "1", "AW_MUTE": "1", "AW_FAIL_COPIES": "1"]
        launch(["AW_START_ITEM": "his_girl_friday"])
        let play = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'Play' OR label BEGINSWITH[c] 'Resume'")).firstMatch
        guard play.waitForExistence(timeout: 12) else { XCTFail("MISSING Play button"); return }
        play.tap()
        sleep(40)
        snap("dead-copy-answered")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS \"couldn't be played\"")).firstMatch.exists)
        app.terminate()
    }

    private func startFilm(_ env: [String: String]) -> Bool {
        launch(env.merging(["AW_START_ITEM": "his_girl_friday"]) { a, _ in a })
        let play = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'Play' OR label BEGINSWITH[c] 'Resume'")).firstMatch
        guard play.waitForExistence(timeout: 12) else { XCTFail("MISSING Play button"); return false }
        play.tap()
        return true
    }

    /// Eight minutes away with a film paused, then Play (tvOS-DESIGN §16): the film
    /// goes on. The system takes the local server's socket meanwhile. Nothing is
    /// photographed until the app is back in front.
    func test_56_backAfterEightMinutes() {
        baseEnv = ["AW_NO_SYNC": "1", "AW_MUTE": "1"]
        guard startFilm([:]) else { return }
        sleep(15)
        app.tap(); sleep(1)
        let pause = app.buttons["Pause"].firstMatch
        if pause.waitForExistence(timeout: 4) { pause.tap() }
        XCUIDevice.shared.press(.home)
        sleep(480)
        app.activate()
        guard app.wait(for: .runningForeground, timeout: 15) else { return XCTFail("did not come back") }
        sleep(3)
        if !app.buttons["Play"].firstMatch.exists { app.tap(); sleep(1) }
        let again = app.buttons["Play"].firstMatch
        if again.exists { again.tap() }
        sleep(12)
        guard app.state == .runningForeground else { return XCTFail("closed on return") }
        snap("back-playing")
        sleep(6); snap("back-playing-on")
        app.terminate()
    }

    /// Play pressed with no network: the film waits for it, at its place, and no
    /// other copy is blamed (tvOS-DESIGN §8.0).
    func test_57_playBeforeTheNetwork() {
        baseEnv = ["AW_NO_SYNC": "1", "AW_MUTE": "1"]
        guard startFilm([:]) else { return }      // a place to come back to
        sleep(8)
        app.tap(); sleep(1)
        let ahead = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'forward'")).firstMatch
        if ahead.waitForExistence(timeout: 4) { for _ in 0..<12 { ahead.tap() } }
        sleep(14)
        app.terminate()
        guard startFilm(["AW_NET_DOWN": "0,55"]) else { return }
        sleep(38)
        snap("no-network-yet")
        sleep(40)
        snap("network-came-back")
        app.terminate()
    }

    // MARK: - T3 playback depth (resume, captions, PiP) on A14

    /// Resume: play, leave, come back. Continue Watching is the shelf that
    /// proves the position was written AND read back.
    func test_22_resumeAfterLeaving() {
        launch(["AW_START_ITEM": "his_girl_friday"])
        let play = app.buttons.matching(NSPredicate(format:
            "label BEGINSWITH[c] 'Play' OR label BEGINSWITH[c] 'Resume'")).firstMatch
        guard play.waitForExistence(timeout: 12) else { XCTFail("no Play"); return }
        play.tap()
        sleep(45)                       // watch long enough to be worth resuming
        snap("resume-1-watching")
        // Leave via the player's close control.
        app.tap(); sleep(2)
        let close = app.buttons.matching(NSPredicate(format:
            "label CONTAINS[c] 'close' OR label CONTAINS[c] 'done'")).firstMatch
        if close.exists { close.tap() } else { app.swipeDown() }
        sleep(3); snap("resume-2-back-on-detail")

        // Cold relaunch: the position must survive the process, not just the view.
        launch()
        sleep(6)
        snap("resume-3-home-after-relaunch")
        let cw = app.staticTexts.matching(NSPredicate(format:
            "label CONTAINS[c] 'Continue' OR label CONTAINS[c] 'Keep watching'")).firstMatch
        XCTAssertTrue(cw.waitForExistence(timeout: 20),
                      "NO Continue Watching shelf after watching 45s of a film")

        // And the Detail must offer to resume rather than restart.
        launch(["AW_START_ITEM": "his_girl_friday"])
        let resumeLabel = app.buttons.matching(NSPredicate(format:
            "label BEGINSWITH[c] 'Play' OR label BEGINSWITH[c] 'Resume'")).firstMatch
        _ = resumeLabel.waitForExistence(timeout: 12)
        print("[AWRESUME] play button reads: \(resumeLabel.label)")
        snap("resume-4-detail")
    }

    /// Captions on the A14: a film with a published subtitle file must show
    /// text, and the choice control must offer File / Automatic / Off.
    func test_23_captionsRender() {
        launch(["AW_START_ITEM": "his_girl_friday"])
        let subs = app.buttons["Get subtitles"].firstMatch
        guard subs.waitForExistence(timeout: 12), scrollIntoView(subs) else {
            XCTFail("MISSING subtitles control"); return
        }
        subs.tap(); sleep(4); snap("captions-sheet")
        for choice in ["Subtitle File", "Automatic", "Off"] {
            XCTAssertTrue(app.buttons[choice].firstMatch.exists ||
                          app.staticTexts[choice].firstMatch.exists,
                          "caption choice missing: \(choice)")
        }
        // Choose Automatic, then play and look for text on the glass.
        let auto = app.buttons["Automatic"].firstMatch
        if auto.exists { auto.tap(); sleep(2); snap("captions-automatic-chosen") }
        // Dismiss and CONFIRM dismissal. This sheet carries a grabber and no
        // Cancel button (standard iOS), so it must be DRAGGED down from its
        // own top edge — a swipeDown in the middle just scrolls its content,
        // leaving Play covered and reading like a broken Play button.
        for _ in 0..<4 {
            let cancel = app.buttons["Cancel"].firstMatch
            if cancel.exists && cancel.isHittable {
                cancel.tap()
            } else {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.52))
                   .press(forDuration: 0.1,
                          thenDragTo: app.coordinate(
                            withNormalizedOffset: CGVector(dx: 0.5, dy: 0.99)))
            }
            sleep(2)
            if app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'Play' " +
                "OR label BEGINSWITH[c] 'Resume'")).firstMatch.isHittable { break }
        }
        let play = app.buttons.matching(NSPredicate(format:
            "label BEGINSWITH[c] 'Play' OR label BEGINSWITH[c] 'Resume'")).firstMatch
        guard play.waitForExistence(timeout: 8), play.isHittable else {
            XCTFail("Play unreachable after the subtitles sheet"); return
        }
        play.tap()
        // The engine transcribes AHEAD of playback (Decision 058) but needs a
        // warm-up; sample the glass rather than assuming a fixed latency.
        for t in [40, 70, 100, 130] {
            sleep(30); snap("captions-t\(t)")
        }
    }

    /// PiP: the control must exist in the player chrome and engage.
    func test_24_pictureInPicture() {
        launch(["AW_START_ITEM": "his_girl_friday"])
        let play = app.buttons.matching(NSPredicate(format:
            "label BEGINSWITH[c] 'Play' OR label BEGINSWITH[c] 'Resume'")).firstMatch
        guard play.waitForExistence(timeout: 12) else { XCTFail("no Play"); return }
        play.tap(); sleep(25)
        app.tap(); sleep(3); snap("pip-controls")
        // AVKit's transport is its own hierarchy; dump what is actually there
        // rather than guessing the label.
        for i in 0..<app.buttons.count {
            let b = app.buttons.element(boundBy: i)
            guard b.exists else { continue }
            print("[AWPLAYER] button \(i): label='\(b.label)' id='\(b.identifier)' " +
                  "hittable=\(b.isHittable)")
        }
        for i in 0..<min(app.otherElements.count, 40) {
            let e = app.otherElements.element(boundBy: i)
            guard e.exists, !e.label.isEmpty else { continue }
            print("[AWPLAYER] other \(i): label='\(e.label)' id='\(e.identifier)'")
        }
        let pip = app.buttons.matching(NSPredicate(format:
            "label CONTAINS[c] 'picture' OR label CONTAINS[c] 'pip' " +
            "OR identifier CONTAINS[c] 'pip' OR identifier CONTAINS[c] 'picture'")).firstMatch
        XCTAssertTrue(pip.exists, "MISSING Picture in Picture control")
        if pip.exists { pip.tap(); sleep(6); snap("pip-engaged") }
    }

    /// A tap on the tab itself. AW_START_TAB selects a tab without the Duo's
    /// strip knowing, and the next push lands on Home's hidden stack (§2.8).
    private func goTab(_ title: String) {
        let b = app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 15), "MISSING tab \(title)")
        b.tap(); sleep(3)
    }

    /// The window, not the main screen: an open Duo's main screen is dark.
    private func snapWindow(_ name: String) {
        let win = app.windows.allElementsBoundByIndex.first { $0.frame.width > 0 }
        let a = XCTAttachment(screenshot: win?.screenshot() ?? XCUIScreen.main.screenshot())
        a.name = name; a.lifetime = .keepAlways
        add(a)
    }

    /// iOS-DESIGN §2.6: both Animation lists lead with a way into Cartoon Mode.
    func test_42_animationListsOpenCartoonMode() {
        func cartoonModeOpens(_ from: String) {
            snapWindow("animation-\(from)")
            tapAndExpect(app.buttons["Cartoon Mode"].firstMatch, "cartoon mode from \(from)",
                         appears: app.buttons["Play a Cartoon Marathon"])
            XCTAssertTrue(app.staticTexts["Popeye"].waitForExistence(timeout: 10)
                          || app.staticTexts["Betty Boop"].exists, "Cartoon Mode has its shelves")
            snapWindow("cartoon-\(from)")
            app.terminate()
        }
        launch()
        goTab("Browse")
        app.buttons["Filters"].firstMatch.tap(); sleep(2)
        app.buttons["Type, Any"].firstMatch.tap(); sleep(1)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Animation'")).firstMatch.tap(); sleep(2)
        closeFilters()
        cartoonModeOpens("browse")
        launch(["AW_OPEN_CATEGORY": "animation"])
        cartoonModeOpens("category")
    }

    /// The panel closes with Done, the phone's sheet with its Show button.
    private func closeFilters() {
        let show = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Show '")).firstMatch
        let button = show.exists ? show : app.buttons["Done"].firstMatch
        button.tap(); sleep(2)
        XCTAssertFalse(button.exists, "the filters close")
    }

    /// iOS-DESIGN §4.2a: filters combine, a list's count is the grid it opens,
    /// and a set filter is removed by its own chip.
    /// Public Domain Day: one page on every app. Remind Me is seen and not
    /// pressed: its permission prompt is the phone's owner's to answer.
    func test_51_publicDomainDay() {
        launch(["AW_NO_SYNC": "1"])
        goTab("Home")
        app.buttons["Surprise Me"].firstMatch.tap(); sleep(2)
        let tile = app.buttons["Public Domain Day"].firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 10)); tile.tap(); sleep(3)
        snap("pdday-1")
        XCTAssertTrue(app.buttons["Remind Me"].exists || app.buttons["Turn Off"].exists, "the reminders are offered")
        app.buttons["1926"].firstMatch.tap(); sleep(2)
        snap("pdday-2")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'January 1, 2022'")).firstMatch.exists,
                      "1926's films entered in 2022")
        XCTAssertFalse(app.buttons["1922"].exists, "no class before 1923 entered on a January 1")
    }

    /// The launch, end to end (owner, 2026-12-16: "Yes. You can tap remind me"):
    /// Home's row in its two weeks, the page, Remind Me, the permission, the
    /// reminder itself and its tap. Ends with the reminders off.
    func test_52_publicDomainLaunch() {
        launch(["AW_NO_SYNC": "1", "AW_PD_SEASON": "1", "AW_REMIND_NOW": "20"])
        goTab("Home"); sleep(2)
        snap("launch-1-home")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Public Domain Day'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the row is on Home's first screen"); row.tap(); sleep(2)
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if app.buttons["Turn Off"].exists { app.buttons["Turn Off"].tap(); sleep(1) }
        app.buttons["Remind Me"].tap(); sleep(2)
        if board.buttons["Allow"].waitForExistence(timeout: 4) { board.buttons["Allow"].tap() }
        XCTAssertTrue(app.buttons["Turn Off"].waitForExistence(timeout: 6), "the page says it is set")
        snap("launch-2-set")
        XCUIDevice.shared.press(.home)     // nothing is photographed until our app is back
        let banner = board.otherElements.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Two days to Public Domain Day'")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 35), "the reminder arrives in the owner's words")
        banner.tap()
        guard app.wait(for: .runningForeground, timeout: 10) else {
            return XCTFail("the tap did not bring the app back")   // and photograph nothing
        }
        sleep(3)
        guard app.state == .runningForeground else { return XCTFail("the app closed after the tap") }
        XCTAssertTrue(app.navigationBars["Public Domain Day"].exists, "its tap opens the page")
        snap("launch-3-tapped")
        app.buttons["Turn Off"].firstMatch.tap(); sleep(1)
        XCTAssertTrue(app.buttons["Remind Me"].firstMatch.waitForExistence(timeout: 5), "the phone is left with none set")
    }

    /// The guide grid: later programs stand further right, and the view the
    /// phone was left on is put back.
    func test_50_guideKeepsTime() {
        launch(["AW_NO_SYNC": "1", "AW_EMPTY_CHANNEL": "1"])
        goTab("Channels")
        let guide = app.buttons["Guide"].firstMatch, onNow = app.buttons["On Now"].firstMatch
        XCTAssertTrue(guide.waitForExistence(timeout: 20))
        let wasGuide = guide.isSelected
        defer {
            (wasGuide ? guide : onNow).tap(); sleep(1)
            XCTAssertEqual(guide.isSelected, wasGuide, "the phone's own view is restored")
        }
        onNow.tap(); sleep(2)
        snap("guide-0-now")
        guide.tap(); sleep(2)
        // A channel with nothing to play is shown, and tapping it asks.
        app.buttons["Nothing to play"].firstMatch.tap(); sleep(1)
        snap("guide-0-ask")
        let ask = app.alerts.firstMatch
        XCTAssertTrue(ask.exists && ask.label.contains("Emptied Channel"), "it asks before deleting")
        ask.buttons["Cancel"].tap(); sleep(1)
        snap("guide-1")
        app.swipeUp(); sleep(1)
        snap("guide-2")
    }

    func test_49_filtersCombine() {
        func titles() -> Int {
            let t = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH ' titles'")).firstMatch
            return Int(t.label.filter(\.isNumber)) ?? -1
        }
        /// Choose a value and return the count its row promised.
        func choose(_ facet: String, _ value: String) -> Int {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", facet + ",")).firstMatch.tap(); sleep(1)
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", value + ",")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 6), "\(value) is offered")
            let promised = Int(row.label.filter(\.isNumber)) ?? -2
            snap("filters-\(facet)-list")
            row.tap(); sleep(2)
            return promised
        }
        launch(["AW_NO_SYNC": "1"])
        goTab("Browse")
        let all = titles()
        snap("filters-0-browse")
        app.buttons["Filters"].firstMatch.tap(); sleep(2)
        snap("filters-1-open")
        let drama = choose("Genre", "Drama")
        snap("filters-2-drama")
        // The panel once put its own bar over Browse and opened its lists behind itself.
        XCTAssertTrue(app.navigationBars["Browse"].exists, "Browse keeps its own title")
        XCTAssertFalse(app.navigationBars["Filters"].exists, "the panel has no bar on the page")
        let both = choose("Theme", "Pre-code")
        XCTAssertLessThan(both, drama, "the Theme list is counted under Drama")
        closeFilters()
        XCTAssertEqual(titles(), both, "the grid holds what its list promised")
        snap("filters-3-both")
        app.buttons["Remove Drama"].firstMatch.tap(); sleep(2)
        XCTAssertGreaterThan(titles(), both, "removing a filter widens the grid")
        snap("filters-4-removed")
        app.buttons["Remove Pre-code"].firstMatch.tap(); sleep(2)
        XCTAssertEqual(titles(), all, "with nothing set, everything is back")
        XCTAssertGreaterThan(all, 20_000)
    }

    /// iOS-DESIGN §8.7b. Needs one finished download (AW_DOWNLOAD_AUDIT=prepare).
    /// Opens the share sheet and the Files picker; saves nothing.
    func test_43_downloadCanLeaveTheApp() {
        launch()
        goTab("Library")
        let share = app.buttons["Save or Share File"].firstMatch
        tapAndExpect(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Downloads'")).firstMatch,
                     "downloads", appears: share)
        snapWindow("downloads-list")
        guard share.exists else { return }
        share.tap(); sleep(8)          // it once closed itself after two seconds
        snapWindow("share-sheet")
        let save = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Save to Files'")).firstMatch
        XCTAssertTrue(save.exists, "the share sheet offers Save to Files")
        guard save.exists else { return }
        save.tap(); sleep(6)
        snapWindow("save-to-files")
        print("[AWSAVE] \(app.debugDescription.components(separatedBy: "\n").filter { $0.contains(".mp4") || $0.contains("(19") }.prefix(8))")
        app.terminate()
    }

    /// The channel menu where the pose has room for it (the Duo's strip, iPad).
    func test_44_commercialBreaksLabel() {
        launch()
        goTab("Channels")
        let options = app.buttons["Channel Options"].firstMatch
        guard options.waitForExistence(timeout: 12) else { XCTFail("MISSING Channel Options"); return }
        options.tap(); sleep(2)
        snapWindow("channel-options")
        XCTAssertTrue(app.descendants(matching: .any)["Commercial Breaks"].exists, "the toggle says Commercial Breaks")
        app.terminate()
    }

    // MARK: - share sheets (Decision 190)

    private var shareSheetIsUp: Bool { app.otherElements["ActivityListView"].firstMatch.exists }

    /// A share sheet must still be there eight seconds later: a ShareLink in a
    /// Library row closed itself after two (2026-12-09). Opens and closes the
    /// sheet; shares nothing.
    private func expectSheetStays(_ name: String, _ button: XCUIElement) {
        guard button.waitForExistence(timeout: 12) else {
            snapWindow("missing-\(name)"); print("[AWSHARE] \(name) MISSING"); XCTFail("MISSING \(name)"); return
        }
        button.tap()
        var seen: [String] = []
        for t in 1...8 { sleep(1); seen.append(shareSheetIsUp ? "\(t)" : "-") }
        print("[AWSHARE] \(name) open at: \(seen.joined(separator: " "))")
        snapWindow("share-\(name)")
        XCTAssertTrue(shareSheetIsUp, "\(name): the share sheet is not open after 8 s")
        XCTAssertTrue(shareSheetIsUp && !seen.suffix(5).contains("-"), "\(name): the share sheet closed or reopened")
        guard shareSheetIsUp else { return }
        let close = app.buttons["Close"].firstMatch
        if close.waitForExistence(timeout: 4) { close.tap() }
        for _ in 0..<6 where shareSheetIsUp { sleep(1) }
        XCTAssertFalse(shareSheetIsUp, "\(name): the share sheet closes when asked")
    }

    func test_45_shareFromFilmSeriesAndPoster() {
        launch(["AW_START_ITEM": "his_girl_friday"])
        let more = app.buttons["detail.more"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 20), "MISSING More on Detail")
        more.tap()
        expectSheetStays("film", app.buttons["Share Link…"].firstMatch)

        launch(["AW_START_ITEM": "series:four-star-playhouse-1952"])
        let menu = app.buttons["Share and more"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 20), "MISSING Share on a series")
        menu.tap()
        expectSheetStays("series", app.buttons["Share link…"].firstMatch)

        launch(["AW_OPEN_CATEGORY": "animation"])
        sleep(3)
        let tile = app.scrollViews.buttons.element(boundBy: 3)
        XCTAssertTrue(tile.waitForExistence(timeout: 12), "a poster")
        tile.press(forDuration: 1.3)
        expectSheetStays("poster", app.buttons["Share…"].firstMatch)
        app.terminate()
    }

    /// The film page's button, reached by tapping: the sheet held on Home
    /// and closed itself in Library (2026-12-10).
    func test_48_shareFromBrowseAndHome() {
        func shareFirstFilm(_ name: String) {
            let more = app.buttons["detail.more"].firstMatch
            guard more.waitForExistence(timeout: 15) else { snapWindow("no-detail-\(name)"); XCTFail("no film page from \(name)"); return }
            more.tap()
            expectSheetStays("film from \(name)", app.buttons["Share Link…"].firstMatch)
        }
        launch(); goTab("Browse")
        app.scrollViews.buttons.matching(NSPredicate(format: "label MATCHES '.*, (19|20)[0-9]{2}.*'")).firstMatch.tap()
        shareFirstFilm("browse")
        launch(); goTab("Browse"); goTab("Home")
        app.scrollViews.buttons.matching(NSPredicate(format: "label MATCHES '.*, (19|20)[0-9]{2}.*'")).firstMatch.tap()
        shareFirstFilm("home")
        app.terminate()
    }

    /// Off the owner's cloud; the sweep at the end takes the list away again.
    func test_46_shareFromPlaylists() {
        let name = "Play audit share", ids = "bb_minnie_the_moocher,steamboat-willie_1928"
        baseEnv = ["AW_NO_SYNC": "1"]
        func openPlaylists() -> XCUIElement {
            goTab("Library")
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlists'")).firstMatch.tap()
            sleep(2)
            let row = app.staticTexts[name].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10), "MISSING the test playlist")
            return row
        }
        launch(["AW_START_TAB": "channels", "AW_TEST_LIST": "\(name)|\(ids)"])
        let row = openPlaylists()
        if row.exists {
            row.press(forDuration: 1.3)
            expectSheetStays("playlist menu", app.buttons["Share Playlist"].firstMatch)
            row.swipeRight()
            expectSheetStays("playlist swipe", app.buttons["Share"].firstMatch)
            row.tap(); sleep(2)
            expectSheetStays("playlist page", app.buttons.matching(NSPredicate(format: "label == 'Share'")).firstMatch)
            let poster = app.scrollViews.buttons.matching(NSPredicate(format: "label CONTAINS 'Steamboat Willie'")).firstMatch
            poster.press(forDuration: 1.3)
            expectSheetStays("poster in playlist", app.buttons["Share…"].firstMatch)
            poster.tap(); sleep(3)
            app.buttons["detail.more"].firstMatch.tap()
            expectSheetStays("film from playlist", app.buttons["Share Link…"].firstMatch)
        }
        app.terminate()
        launch(["AW_START_TAB": "channels", "AW_TEST_SWEEP": ids])
        goTab("Library")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlists'")).firstMatch.tap(); sleep(2)
        XCTAssertFalse(app.staticTexts[name].exists, "CLEANUP FAILED: \(name) is still in the Library")
        app.terminate()
    }

    /// Makes one clip, shares it nowhere, and deletes it.
    func test_47_shareFromClips() {
        baseEnv = ["AW_NO_SYNC": "1", "AW_MUTE": "1"]
        let rows = app.buttons.matching(NSPredicate(format: "label == 'Share Clip'"))
        func openClips() {
            goTab("Library")
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Clips'")).firstMatch.tap(); sleep(2)
        }
        launch(); openClips()
        let before = rows.count
        launch(["AW_START_ITEM": "steamboat-willie_1928"])
        let more = app.buttons["detail.more"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 20), "MISSING More on Detail")
        more.tap()
        let clip = app.buttons["Create a Clip"].firstMatch
        guard clip.waitForExistence(timeout: 6) else { XCTFail("MISSING Create a Clip"); return }
        clip.tap()
        let create = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Create ' AND label != 'Create a Clip'")).firstMatch
        XCTAssertTrue(create.waitForExistence(timeout: 30), "MISSING Create in Clip Studio")
        for _ in 0..<40 where !(create.exists && create.isEnabled) { sleep(1) }
        _ = scrollIntoView(create)
        create.tap()
        let share = app.buttons.matching(NSPredicate(format: "label == 'Share'")).firstMatch
        guard share.waitForExistence(timeout: 150) else { snapWindow("clip-not-made"); XCTFail("the clip was not made"); return }
        expectSheetStays("new clip", share)
        launch(); openClips()
        XCTAssertEqual(rows.count, before + 1, "the new clip is in the Library")
        if rows.count == before + 1 {
            expectSheetStays("clip row", rows.firstMatch)
            let row = app.cells.containing(NSPredicate(format: "label CONTAINS 'Steamboat Willie'")).firstMatch
            XCTAssertTrue(row.exists, "the test clip's row")
            guard row.exists else { return }
            row.press(forDuration: 1.3)
            expectSheetStays("clip menu", app.buttons["Share…"].firstMatch)
            row.press(forDuration: 1.3)
            app.buttons["Delete Clip"].firstMatch.tap(); sleep(2)
            XCTAssertEqual(rows.count, before, "CLEANUP FAILED: the test clip is still in the Library")
        }
        app.terminate()
    }

    // MARK: - T3 playback

    func test_10_playbackStartsAndChromeIsClean() {
        launch(["AW_START_ITEM": "his_girl_friday"])
        let play = app.buttons.matching(NSPredicate(format:
            "label BEGINSWITH[c] 'Play' OR label BEGINSWITH[c] 'Resume'")).firstMatch
        guard play.waitForExistence(timeout: 12) else {
            XCTFail("MISSING Play button"); return
        }
        play.tap()
        // Decision 077: a film starts within 30 seconds or falls back.
        sleep(30)
        snap("player-30s")
        app.tap()               // reveal transport
        sleep(2); snap("player-controls")
        sleep(8); snap("player-controls-faded")   // no PERSISTENT overlay
    }
}
