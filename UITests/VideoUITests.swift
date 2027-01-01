import XCTest

/// The whole path on invented videos: tick, size, queue, both questions. Everything is found by its identifier.
final class VideoUITests: XCTestCase {
    func start(_ more: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let a = XCUIApplication()
        a.launchArguments = ["-demo:" + (ProcessInfo.processInfo.environment["DEMO"] ?? "/tmp/ams-video-demo"), "-look:light"] + more
        a.launch(); return a
    }
    func see(_ e: XCUIElement, _ t: TimeInterval = 15) { XCTAssertTrue(e.waitForExistence(timeout: t), e.description) }

    func testQueueThenBothQuestions() {
        let a = start(["-open:queue", "-sizes:memory"])
        see(a.staticTexts["question-show"], 90); a.buttons["show-yes"].tap()
        see(a.buttons["player-done"], 10); sleep(2); XCTAssertEqual(a.state, .runningForeground); a.buttons["player-done"].tap()
        see(a.staticTexts["question-remove"])
        a.buttons.matching(identifier: "old-row").element(boundBy: 0).tap()
        XCTAssertTrue(a.buttons["remove-yes"].label.contains("2"))
        a.buttons["remove-no"].tap()
        XCTAssertTrue(a.staticTexts["question-remove"].waitForNonExistence(timeout: 5))
    }
    /// 0.3: the name is given after the run, on the card of the two questions; the saved file gets it.
    func testNameAfterTheRun() {
        let a = start(["-open:queue", "-sizes:memory"])
        see(a.staticTexts["question-show"], 90)
        see(a.staticTexts["saved-where"].firstMatch)
        a.buttons.matching(identifier: "after-name").element(boundBy: 0).tap()
        let f = a.textFields["name-field"]; see(f); f.tap()
        #if os(macOS)
        f.typeKey("a", modifierFlags: .command)
        #else
        // The cursor stands at the end: the old name is rubbed out letter by letter (the Select All bubble does not always come).
        f.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 60))
        #endif
        f.typeText("Boat trip"); a.buttons["sheet-save"].tap()
        // An earlier run may have left "Boat trip Memory" in the folder: then the name gets a number ("Boat trip 2 Memory").
        see(a.staticTexts["question-show"]); see(a.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Boat trip' AND label ENDSWITH 'Memory'")).firstMatch)
    }
    /// 0.7: after the run: the buttons of the new video, one name for all, "Ask again in a week" and back, and the History page.
    func testAfterTheRun() {
        let a = start(["-open:queue", "-sizes:memory"])
        see(a.staticTexts["question-show"], 360)
        for id in ["after-name", "after-compare", "after-show", "after-share"] { see(a.buttons.matching(identifier: id).firstMatch) }
        a.buttons["after-name-all"].tap()
        let f = a.textFields["run-name-field"]; see(f); f.tap(); f.typeText("Summer")
        see(a.staticTexts.matching(NSPredicate(format: "identifier == 'run-new-name' AND label == 'Summer 1'")).firstMatch)
        a.buttons["run-day"].tap()
        see(a.staticTexts.matching(NSPredicate(format: "identifier == 'run-new-name' AND label BEGINSWITH 'Summer 20'")).firstMatch)
        a.buttons["run-number"].tap(); a.buttons["sheet-save"].tap()
        see(a.staticTexts["question-show"], 20); // (An earlier run may have left "Summer 1 Memory" in the folder: then the name gets a number.)
        see(a.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Summer 1' AND label ENDSWITH 'Memory'")).firstMatch, 30)
        a.buttons["show-no"].tap()
        see(a.staticTexts["question-remove"]); a.buttons["remove-later"].tap()
        XCTAssertTrue(a.staticTexts["question-remove"].waitForNonExistence(timeout: 5))
        #if os(iOS)
        if a.tabBars.buttons["Queue"].exists { a.tabBars.buttons["Queue"].tap() }
        #endif
        see(a.buttons["later-now"]); a.buttons["later-now"].tap()
        see(a.staticTexts["question-remove"]); see(a.staticTexts["asked-again"]); a.buttons["remove-no"].tap()
        XCTAssertTrue(a.staticTexts["question-remove"].waitForNonExistence(timeout: 5))
        a.buttons["open-history"].tap()
        see(a.staticTexts["history-sum"].firstMatch); see(a.buttons.matching(identifier: "history-show").firstMatch)
        a.buttons["history-done"].tap()
    }
    /// 0.8: turn and time-lapse on the size page, the three days of "Ask again", and History by month.
    func testEditsAndAskAgain() {
        let a = start(["-open:size", "-sizes:memory"])
        let turn = a.buttons["tool-turn"]; see(turn); XCTAssertEqual(turn.label, "Turn")
        turn.tap(); XCTAssertEqual(a.buttons["tool-turn"].label, "Turned right")
        XCTAssertTrue(a.staticTexts["format-now"].label.contains("turned right"))
        for _ in 0..<3 { a.buttons["tool-turn"].tap() }
        XCTAssertEqual(a.buttons["tool-turn"].label, "Turn")
        see(a.buttons["tool-fast"]); see(a.buttons["tool-still"])
        a.buttons["tool-turn"].tap(); a.buttons["add-to-queue"].tap()
        see(a.staticTexts["question-show"], 360); a.buttons["show-no"].tap()
        see(a.staticTexts["question-remove"])
        for id in ["remove-later-tomorrow", "remove-later", "remove-later-month"] { see(a.buttons[id]) }
        a.buttons["remove-later-month"].tap()
        XCTAssertTrue(a.staticTexts["question-remove"].waitForNonExistence(timeout: 5))
        #if os(iOS)
        if a.tabBars.buttons["Queue"].exists { a.tabBars.buttons["Queue"].tap() }
        #endif
        see(a.buttons["later-now"])
        a.buttons["open-history"].tap()
        see(a.descendants(matching: .any).matching(identifier: "history-month").firstMatch); a.buttons["history-done"].tap()
    }
    /// 0.5: the search narrows the list, one button ticks what is listed, Clear brings everything back, and a sorting is chosen.
    func testSearchTickAllAndFilters() {
        let a = start(["-none"])
        let rows = a.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video-'"))
        see(rows.firstMatch, 30)
        let word = String(rows.firstMatch.identifier.dropFirst(6).split(separator: " ").first ?? "")
        let f = a.textFields["search"]; see(f); f.tap(); f.typeText("zqzq")
        see(a.buttons["find-clear-empty"]); a.buttons["find-clear-empty"].tap()
        see(rows.firstMatch)
        f.tap(); f.typeText(word)
        see(a.staticTexts["found"]); a.buttons["tick-all"].tap()
        see(a.buttons["untick-all"]); XCTAssertTrue(rows.firstMatch.isSelected)
        a.buttons["untick-all"].tap(); see(a.buttons["tick-all"]); XCTAssertFalse(rows.firstMatch.isSelected)
        a.buttons["search-clear"].tap()
        // On iPhone the filters are on their own page.
        let page = a.buttons["open-filters"].exists
        if page { a.buttons["open-filters"].tap() }
        see(a.buttons["find-gain"]); a.buttons["find-gain"].tap()
        XCTAssertTrue(a.buttons["find-gain"].isSelected)
        if page { a.buttons["filters-done"].tap() }
        see(rows.firstMatch)
    }
    /// 0.6: "Tick all" is there without a search or a filter; a test minute is made, says what it kept and that the old video stays.
    func testTickAllAndTestMinute() {
        var a = start(["-none"])
        see(a.buttons["tick-all"], 30); a.buttons["tick-all"].tap(); see(a.buttons["untick-all"])
        a.terminate()
        a = start(["-open:test", "-sizes:memory"])
        see(a.staticTexts["question-show"], 360); see(a.staticTexts["test-note"]); see(a.descendants(matching: .any)["kept"].firstMatch)
    }
    /// 0.9: "Check this iPhone" takes its invented video through the whole path and says that every step passed.
    func testCheckThisDevice() {
        let a = start(["-none"])
        see(a.buttons["open-settings"], 30); a.buttons["open-settings"].tap()
        see(a.buttons["settings-check"]); a.buttons["settings-check"].tap()
        see(a.buttons["check-run"]); a.buttons["check-run"].tap()
        let sum = a.staticTexts["check-summary"]; see(sum, 180)
        XCTAssertTrue(sum.label.hasPrefix("All "), sum.label); XCTAssertTrue(sum.label.contains("passed"), sum.label)
        see(a.buttons["check-copy"]); a.buttons["check-done"].tap()
        XCTAssertTrue(sum.waitForNonExistence(timeout: 5))
    }
    /// 0.9.2: "Year or trip" and the tags are lists with a search field: type, pick, see the result.
    func testSearchInTheLists() {
        var a = start(["-none"])
        let rows = a.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video-'"))
        see(rows.firstMatch, 30)
        if a.buttons["open-filters"].exists { a.buttons["open-filters"].tap() }
        let when = a.buttons["find-when"]; see(when); when.tap()
        let year = String(Calendar.current.component(.year, from: Date()))
        let field = a.textFields["find-when-search"]; see(field); field.typeText(String(year.suffix(2)))
        let row = a.buttons["find-when-row-" + year]; see(row); shot("when"); row.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5)); XCTAssertTrue(when.label.contains(year), when.label)
        a.buttons["find-clear"].tap()
        a.terminate()
        a = start(["-open:size", "-sizes:memory"])
        see(a.buttons["tool-name"]); a.buttons["tool-name"].tap()
        let tags = a.buttons["tags"]; see(tags); tags.tap()
        // A name of its own for each run: the tags are remembered.
        let word = "Boat \(Int(Date().timeIntervalSince1970) % 100000)"
        let f = a.textFields["tags-search"]; see(f); f.typeText(word)
        see(a.buttons["tags-add"]); a.buttons["tags-add"].tap()
        let made = a.buttons["tags-row-" + word]; see(made); XCTAssertTrue(made.isSelected)
        shot("tags"); a.buttons["tags-cancel"].tap()
        see(a.buttons["tag-" + word]); shot("name-page")
        a.buttons["sheet-cancel"].tap()
    }
    private func shot(_ name: String) {
        let x = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); x.name = name; x.lifetime = .keepAlways; add(x)
    }
    func testCompareChangesTheSize() {
        let a = start(["-open:size", "-sizes:iphone"])
        see(a.buttons["tool-compare"]); a.buttons["tool-compare"].tap()
        see(a.buttons["compare-memory"]); a.buttons["compare-memory"].tap()
        let play = a.buttons["compare-play"]; see(play)
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: play); waitForExpectations(timeout: 60)
        play.tap(); a.buttons["compare-side"].tap(); a.buttons["compare-use"].tap()
        see(a.buttons["size-memory"]); XCTAssertTrue(a.buttons["size-memory"].isSelected)
        a.buttons["add-to-queue"].tap()
        see(a.staticTexts["question-show"], 90)
    }
    #if os(macOS)
    /// 0.9, the main path on the Mac by its real buttons: tick, size, queue, both questions. It opens the app on the screen, so it runs
    /// on GitHub only (the job `mac-screen` in tests.yml), on the two videos that Tools/make-demo-videos.swift draws.
    func testMacMainPath() throws {
        let demo = ProcessInfo.processInfo.environment["DEMO"] ?? "/tmp/ams-video-demo", made = demo + "-new"
        func files(_ d: String) -> Set<String> { Set(((try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []).filter { !$0.hasPrefix(".") }) }
        let old = files(demo), before = files(made)
        XCTAssertTrue(old.contains("Harbour morning.mov"), "The invented videos are not in \(demo): \(old)")
        // Nothing is ticked and no size is chosen at the start: the test does both itself.
        let a = start(["-none", "-sizes:", "-ApplePersistenceIgnoreState", "YES"])
        /// Waits for it; when it does not come, the log shows everything that was on the screen instead.
        func need(_ e: XCUIElement, _ t: TimeInterval = 20) { if !e.waitForExistence(timeout: t) { print(a.debugDescription) }; see(e, 1) }
        func on(_ e: XCUIElement, _ t: TimeInterval = 20) {
            let w = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: e)
            if XCTWaiter().wait(for: [w], timeout: t) != .completed { print(a.debugDescription); XCTFail("Still grey: \(e)") }
        }
        // 1. Both videos are listed; nothing can go to the queue yet.
        let video = a.buttons["video-Harbour morning"]; need(video, 60); need(a.buttons["video-Birthday dinner"])
        let add = a.buttons["add-to-queue"]; need(add); XCTAssertFalse(add.isEnabled)
        // 2. One video ticked, the size Memory chosen, into the queue.
        video.click(); need(a.staticTexts["sum"]); XCTAssertFalse(add.isEnabled)
        let memory = a.buttons["size-memory"]; need(memory); memory.click()
        on(add); add.click()
        // 3. The new video is made; the first question: show it. The player opens and is closed again.
        need(a.staticTexts["question-show"], 300); a.buttons["show-yes"].click()
        let done = a.buttons["player-done"]; need(done); sleep(2); XCTAssertEqual(a.state, .runningForeground); done.click()
        XCTAssertTrue(done.waitForNonExistence(timeout: 10))
        // 4. The second question: the old one is kept.
        need(a.staticTexts["question-remove"]); need(a.buttons["remove-yes"]); a.buttons["remove-no"].click()
        XCTAssertTrue(a.staticTexts["question-remove"].waitForNonExistence(timeout: 10))
        // 5. On the disk: exactly one new video, smaller than the old one, and both old ones are still there.
        let new = files(made).subtracting(before)
        XCTAssertEqual(new.count, 1, "\(new)"); let name = try XCTUnwrap(new.first); XCTAssertTrue(name.hasPrefix("Harbour morning Memory"), name)
        func bytes(_ p: String) throws -> Int { try XCTUnwrap(FileManager.default.attributesOfItem(atPath: p)[.size] as? Int) }
        let (small, big) = (try bytes(made + "/" + name), try bytes(demo + "/Harbour morning.mov"))
        XCTAssertGreaterThan(small, 0); XCTAssertLessThan(small, big); XCTAssertEqual(files(demo), old)
    }
    #endif
}
