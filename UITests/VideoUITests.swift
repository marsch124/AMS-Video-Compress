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
