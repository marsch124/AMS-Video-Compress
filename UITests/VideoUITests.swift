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
