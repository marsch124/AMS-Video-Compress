import XCTest
@testable import VideoCore

final class RulesTests: XCTestCase {
    let lake = VideoFacts(width: 3840, height: 2160, fps: 30, seconds: 60, bytes: 340_000_000)
    func plan(_ v: VideoFacts, _ c: SizeChoice, _ mb: Double = 500) -> Plan? { try? Rules.plan(v, c, limitMB: mb).get() }
    func why(_ v: VideoFacts, _ c: SizeChoice, _ mb: Double = 500) -> Refusal? { if case .failure(let e) = Rules.plan(v, c, limitMB: mb) { return e.why }; return nil }

    func testMeasuredSizes() {
        XCTAssertEqual(Double(plan(lake, .best)!.bytes) / 1e6, 114, accuracy: 4)
        XCTAssertEqual(Double(plan(lake, .ipad)!.bytes) / 1e6, 61, accuracy: 3)
        XCTAssertEqual(Double(plan(lake, .iphone)!.bytes) / 1e6, 38, accuracy: 3)
        XCTAssertEqual(Double(plan(lake, .memory)!.bytes) / 1e6, 16, accuracy: 2)
        XCTAssertEqual(plan(lake, .iphone)!.width, 1920); XCTAssertEqual(plan(lake, .iphone)!.height, 1080)
    }
    func testNeverBiggerPicture() {
        let hd = VideoFacts(width: 1080, height: 1920, fps: 30, seconds: 60, bytes: 130_000_000)
        XCTAssertEqual(plan(hd, .best)!.width, 1080); XCTAssertEqual(plan(hd, .best)!.height, 1920)
        XCTAssertEqual(plan(hd, .memory)!.width, 720)
    }
    func testAlreadySmallIsRefused() {
        XCTAssertEqual(why(VideoFacts(width: 1920, height: 1080, fps: 30, seconds: 60, bytes: 20_000_000), .iphone), .alreadySmall)
    }
    func testUnderStaysUnder() {
        let long = VideoFacts(width: 3840, height: 2160, fps: 60, seconds: 600, bytes: 4_000_000_000)
        for mb in [50, 100, 500, 1000] { XCTAssertLessThan(plan(long, .under, Double(mb))!.bytes, Int64(mb) * 1_000_000) }
        XCTAssertEqual(why(long, .under, 10), .limitTooLow)
    }
    func testCutOrJoinedIsMadeButNeverHeavier() {
        let small = VideoFacts(width: 1280, height: 720, fps: 30, seconds: 60, bytes: 6_000_000)
        XCTAssertNil(plan(small, .best))
        let p = try? Rules.plan(small, .best, mustBeSmaller: false).get()
        XCTAssertLessThanOrEqual(p?.bytes ?? .max, 6_000_000)
    }
    /// 25 MB for 10 minutes: the 6-second sample gets its true share, not a whole megabyte.
    func testSampleHasTheRealQuality() {
        let whole = VideoFacts(width: 3840, height: 2160, fps: 30, seconds: 600, bytes: 3_400_000_000), part = whole.cut(to: 6)
        XCTAssertEqual(Double(plan(whole, .under, 45)?.videoRate ?? 0), Double(plan(part, .under, 0.45)?.videoRate ?? 1), accuracy: 2000)
    }
    func testBrokenVideo() { XCTAssertEqual(why(VideoFacts(width: 0, height: 0, fps: 0, seconds: 0, bytes: 0), .best), .unreadable) }
    func testCut() { XCTAssertEqual(lake.cut(to: 30).bytes, 170_000_000) }
    func testWords() {
        XCTAssertEqual(Words.size(2_400_000_000), "2.4 GB"); XCTAssertEqual(Words.size(495_000_000), "495 MB"); XCTAssertEqual(Words.time(380), "6:20")
        XCTAssertEqual(Words.fileName("Boat: day/lake"), "Boat  day lake"); XCTAssertEqual(Words.fileName("  "), "Video")
    }
    func testOldAndBig() {
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        XCTAssertTrue(Rules.isOldAndBig(date: now.addingTimeInterval(-400 * 86400), bytes: 600_000_000, now: now))
        XCTAssertFalse(Rules.isOldAndBig(date: now.addingTimeInterval(-300 * 86400), bytes: 600_000_000, now: now))
    }

    func job(_ run: UUID, _ place: String, _ s: JobState, made: Bool = true) -> Job {
        var j = Job(run: run, clips: [Clip(id: place, place: .photos(id: place))], name: place, tags: [], choice: .iphone, limitMB: 500, oldBytes: 1, planBytes: 1)
        j.state = s; if s == .done, made { j.made = .photos(id: "new") }
        return j
    }
    func testQueueOrderAndRestart() {
        let r = UUID(), a = job(r, "a", .running), b = job(r, "b", .waiting), c = job(r, "c", .waiting)
        XCTAssertEqual(Queue.move([a, b, c], c.id, onto: b.id).map(\.name), ["a", "c", "b"])
        XCTAssertEqual(Queue.move([a, b, c], c.id, onto: a.id).map(\.name), ["a", "b", "c"])
        XCTAssertEqual(Queue.afterRestart([a, b]).map(\.state), [.waiting, .waiting])
    }
    func testOldIsOnlyRemovableWhenEveryCopyIsDone() {
        let r = UUID(), other = UUID()
        let good = [job(r, "a", .done), job(r, "a", .done)]
        XCTAssertEqual(Queue.removable(good, all: good), [.photos(id: "a")])
        let half = [job(r, "a", .done), job(r, "a", .failed)]
        XCTAssertEqual(Queue.removable(half, all: half), [])
        XCTAssertEqual(Queue.removable(good, all: good + [job(other, "a", .waiting)]), [])
        XCTAssertEqual(Queue.removable([job(r, "a", .done, made: false)], all: []), [])
        XCTAssertTrue(Queue.runToAsk([job(r, "a", .done), job(r, "b", .waiting)]).isEmpty)
        XCTAssertEqual(Queue.runToAsk(good).count, 2)
    }
}
