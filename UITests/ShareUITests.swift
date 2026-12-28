import XCTest

/// Share › Compress from Photos. Runs only with TEST_RUNNER_SHARE=1 on a simulator whose Photos holds one invented video:
/// it drives Apple's own Photos app, so it is a check by hand, not part of every run.
final class ShareUITests: XCTestCase {
    func testShareFromPhotos() throws {
        #if os(iOS)
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SHARE"] == "1")
        continueAfterFailure = false
        func pic(_ n: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a) }
        let app = XCUIApplication(); app.launch(); app.terminate()
        let photos = XCUIApplication(bundleIdentifier: "com.apple.mobileslideshow"); photos.launch()
        for w in ["Continue", "Not Now", "Continue"] { let b = photos.buttons[w]; if b.waitForExistence(timeout: 3) { b.tap() } }
        pic("photos")
        let video = photos.images.matching(NSPredicate(format: "label CONTAINS[c] 'Video'")).firstMatch
        let share = photos.buttons["Share"].firstMatch
        // Photos may come back with the video still open, its buttons hidden: a tap shows them.
        if video.waitForExistence(timeout: 8) { video.tap() } else if !share.exists { photos.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        XCTAssertTrue(share.waitForExistence(timeout: 10), photos.debugDescription); share.tap()
        let ours = photos.cells["Compress"].firstMatch
        if !ours.waitForExistence(timeout: 10) { pic("sheet"); XCTFail(photos.debugDescription) }
        ours.tap()
        let open = photos.buttons["share-open"].firstMatch
        if !open.waitForExistence(timeout: 30) { pic("extension"); XCTFail(photos.debugDescription) }
        pic("ready"); open.tap()
        sleep(3); pic("after-open")
        if app.state != .runningForeground { app.activate() }
        XCTAssertTrue(app.buttons["drop-copy"].waitForExistence(timeout: 20), app.debugDescription); pic("app")
        XCTAssertTrue(app.buttons["next"].exists)
        app.buttons["drop-copy"].tap(); XCTAssertTrue(app.buttons["drop-copy"].waitForNonExistence(timeout: 5))
        #endif
    }

    /// A name given before queueing; the file name in Photos is read afterwards from the simulator's Photos store. Same conditions, and Photos allowed (simctl privacy).
    func testNameInPhotos() throws {
        #if os(iOS)
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SHARE"] == "1")
        continueAfterFailure = false
        func pic(_ n: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a) }
        let app = XCUIApplication(); app.launch()
        let video = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video-'")).firstMatch
        XCTAssertTrue(video.waitForExistence(timeout: 20), app.debugDescription); video.tap()
        app.buttons["next"].tap(); app.buttons["size-memory"].tap()
        XCTAssertTrue(app.buttons["tool-name"].waitForExistence(timeout: 5)); app.buttons["tool-name"].tap()
        let f = app.textFields["name-field"]; XCTAssertTrue(f.waitForExistence(timeout: 5)); f.tap(); f.press(forDuration: 1); if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
        f.typeText("Harbour morning"); app.buttons["sheet-save"].tap()
        app.buttons["add-to-queue"].tap()
        XCTAssertTrue(app.staticTexts["question-show"].waitForExistence(timeout: 90), app.debugDescription); pic("asked")
        app.buttons["show-no"].tap(); app.buttons["remove-no"].tap()
        #endif
    }
}
