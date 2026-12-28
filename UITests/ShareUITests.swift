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
        XCTAssertTrue(video.waitForExistence(timeout: 15), photos.debugDescription); video.tap()
        let share = photos.buttons["Share"].firstMatch; XCTAssertTrue(share.waitForExistence(timeout: 10), photos.debugDescription); share.tap()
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
}
