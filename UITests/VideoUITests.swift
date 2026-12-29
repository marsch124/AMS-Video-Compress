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
}
