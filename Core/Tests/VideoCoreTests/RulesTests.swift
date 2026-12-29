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

    func testEachVideoIsOneCardAndMovesWhole() {
        func j(_ n: String, _ c: SizeChoice, _ run: UUID, _ s: JobState = .waiting) -> Job { var j = Job(run: run, clips: [Clip(id: n, place: .photos(id: n))], name: n + c.rawValue, tags: [], choice: c, limitMB: 500, oldBytes: 9, planBytes: 1); j.state = s; return j }
        let r = UUID(), a1 = j("a", .best, r, .running), a2 = j("a", .iphone, r), b1 = j("b", .best, r), b2 = j("b", .iphone, r), c = j("c", .best, UUID())
        let all = [a1, a2, b1, b2, c], g = Queue.groups(all)
        XCTAssertEqual(g.map(\.count), [2, 2, 1]); XCTAssertEqual(g.map(Queue.state), [.running, .waiting, .waiting])
        XCTAssertEqual(Queue.move(all, c.id, onto: b2.id).map(\.id), [a1, a2, c, b1, b2].map(\.id))
        XCTAssertEqual(Queue.move(all, c.id, onto: a2.id), all); XCTAssertEqual(Queue.move(all, b1.id, onto: b2.id), all)
        XCTAssertEqual(Queue.groups([a1, b1, a2]).flatMap { $0 }.map(\.id), [a1, a2, b1].map(\.id))
    }

    func testRenameInTheQueueReachesOnlyWhatIsNotSaved() {
        let run = UUID(), clip = Clip(id: "a", place: .photos(id: "a"))
        var j = [SizeChoice.best, .iphone, .memory].map { Job(run: run, clips: [clip], name: "Lake \($0.rawValue)", tags: [], choice: $0, limitMB: 1, oldBytes: 1, planBytes: 1) }
        j[0].state = .done; j[1].state = .running
        var r = Queue.rename(j, j[0].id, to: "Boat", tags: ["Travel"], saving: []) { $0.rawValue }
        XCTAssertEqual(r.jobs.map(\.name), ["Lake best", "Boat iphone", "Boat memory"]); XCTAssertEqual(r.jobs[2].tags, ["Travel"]); XCTAssertEqual([r.changed, r.late], [2, 1])
        r = Queue.rename(j, j[0].id, to: "Boat", tags: [], saving: [j[1].id]) { $0.rawValue }
        XCTAssertEqual(r.jobs.map(\.name), ["Lake best", "Lake iphone", "Boat memory"]); XCTAssertEqual([r.changed, r.late], [1, 2])
        XCTAssertEqual(Queue.leader(r.jobs).name, "Boat memory")
        XCTAssertEqual(Queue.rename(j, UUID(), to: "x", tags: [], saving: [], word: { $0.rawValue }).changed, 0)
    }
    func testFormatWords() throws {
        XCTAssertEqual(Words.format(VideoFacts(width: 2160, height: 3840, fps: 30, seconds: 1, bytes: 1, codec: Words.codec(0x61766331), wrap: Words.wrap("a.mov"))), "4K · H.264 · MOV")
        XCTAssertEqual(Words.format(VideoFacts(width: 1920, height: 1080, fps: 30, seconds: 1, bytes: 1, wrap: "MP4")), "Full HD · MP4")
        XCTAssertEqual(Words.codec(0x68766331), "HEVC"); XCTAssertEqual(Words.picture(1920, 1440), "1440p"); XCTAssertEqual(Words.picture(0, 0), "")
        XCTAssertEqual(Words.newFormat(plan(lake, .iphone)), "Full HD · HEVC · MOV"); XCTAssertEqual(Words.newFormat(nil), "HEVC · MOV")
        // A queue saved by 0.1 has no formats and must still open.
        let j = Job(run: UUID(), clips: [Clip(id: "a", place: .photos(id: "a"))], name: "n", tags: [], choice: .best, limitMB: 1, oldBytes: 1, planBytes: 1)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(j), as: UTF8.self).contains("before")); XCTAssertEqual(try JSONDecoder().decode(Job.self, from: JSONEncoder().encode(j)), j)
    }

    // MARK: 0.3

    /// A Full HD video is the same video in Best, iPad and iPhone: one figure, not three that differ by a few MB.
    func testSamePictureIsTheSameVideo() {
        let hd = VideoFacts(width: 1920, height: 1080, fps: 30, seconds: 900, bytes: 2_000_000_000)
        XCTAssertEqual(plan(hd, .best), plan(hd, .iphone)); XCTAssertEqual(plan(hd, .ipad), plan(hd, .iphone)); XCTAssertNotEqual(plan(hd, .memory), plan(hd, .iphone))
        let mid = VideoFacts(width: 2560, height: 1440, fps: 30, seconds: 900, bytes: 3_000_000_000)
        XCTAssertEqual(plan(mid, .best), plan(mid, .ipad)); XCTAssertNotEqual(plan(mid, .ipad), plan(mid, .iphone))
        XCTAssertNotEqual(plan(lake, .best), plan(lake, .ipad))
    }
    /// 0.4: the four new sizes stand in order of weight for every picture size, and Light never comes out lighter than Memory.
    func testNewSizesStandInOrder() {
        for (w, h) in [(3840.0, 2160.0), (2560, 1440), (1920, 1080), (1920, 816), (1440, 800), (1280, 720), (854, 480)] {
            let v = VideoFacts(width: w, height: h, fps: 30, seconds: 600, bytes: 50_000_000_000)
            let b = [SizeChoice.keep, .action, .best, .ipad, .iphone, .light, .memory, .send].map { plan(v, $0)?.bytes ?? 0 }
            XCTAssertEqual(b, b.sorted(by: >), "\(Int(h))"); XCTAssertGreaterThan(b[0], b[1]); XCTAssertGreaterThan(b[1], b[2]); XCTAssertGreaterThanOrEqual(b[5], b[6]); XCTAssertGreaterThan(b[6], b[7])
        }
        let k = VideoFacts(width: 3840, height: 2160, fps: 30, seconds: 60, bytes: 5_000_000_000)
        func mb(_ c: SizeChoice) -> Int { Int((plan(k, c)?.bytes ?? 0) / 1_000_000) }
        XCTAssertEqual([mb(.keep), mb(.action), mb(.light), mb(.send)], [211, 151, 23, 8])
        let hd = VideoFacts(width: 1280, height: 720, fps: 30, seconds: 600, bytes: 5_000_000_000)
        XCTAssertEqual(plan(hd, .light), plan(hd, .memory))
        let big = VideoFacts(width: 7680, height: 4320, fps: 30, seconds: 60, bytes: 50_000_000_000)
        XCTAssertEqual(plan(big, .keep)?.height, 4320); XCTAssertEqual(plan(big, .action)?.height, 2160); XCTAssertEqual(plan(k, .send)?.height, 540)
    }
    /// 0.4: "30 pictures a second" keeps every second picture of a fast video and makes it lighter; a normal video is untouched.
    func testThirtyPicturesASecond() {
        let fast = VideoFacts(width: 1920, height: 1080, fps: 60, seconds: 600, bytes: 5_000_000_000)
        let all = try! Rules.plan(fast, .iphone).get(), half = try! Rules.plan(fast, .iphone, thirty: true).get()
        XCTAssertNil(all.every); XCTAssertEqual(half.every, 2); XCTAssertLessThan(Double(half.bytes), Double(all.bytes) * 0.8)
        let calm = VideoFacts(width: 1920, height: 1080, fps: 30, seconds: 600, bytes: 5_000_000_000)
        XCTAssertEqual(Rules.plan(calm, .iphone, thirty: true), Rules.plan(calm, .iphone))
        XCTAssertEqual([24, 30, 40, 48, 50, 59.94, 60, 120, 240].map { Rules.every(fps: $0) }, [1, 1, 1, 2, 2, 2, 2, 4, 8])
        XCTAssertEqual(Words.newFormat(half), "Full HD · HEVC · MOV · half the pictures")
    }
    /// 0.4: Recommended keeps the picture as big as it is; when that wins less than a third, the next lighter one.
    func testRecommended() {
        let k = VideoFacts(width: 3840, height: 2160, fps: 30, seconds: 600, bytes: 3_400_000_000)      // 45 Mbit: Best wins two thirds
        XCTAssertEqual(Rules.recommended([k]), .best)
        let hd = VideoFacts(width: 1920, height: 1080, fps: 30, seconds: 600, bytes: 1_300_000_000)
        XCTAssertEqual(Rules.recommended([hd]), .iphone)
        let lean = VideoFacts(width: 1920, height: 1080, fps: 30, seconds: 600, bytes: 450_000_000)    // 6 Mbit: iPhone wins a sixth
        XCTAssertEqual(Rules.recommended([lean]), .light)
        let small = VideoFacts(width: 1280, height: 720, fps: 30, seconds: 600, bytes: 300_000_000)    // 4 Mbit HD: Light is Memory here
        XCTAssertEqual(Rules.recommended([small]), .memory)
        let slim = VideoFacts(width: 1280, height: 720, fps: 30, seconds: 600, bytes: 240_000_000)     // 3.2 Mbit HD: nothing wins a third
        XCTAssertEqual(Rules.recommended([slim]), .iphone)
        let tiny = VideoFacts(width: 640, height: 360, fps: 30, seconds: 600, bytes: 20_000_000)
        XCTAssertNil(Rules.recommended([tiny])); XCTAssertNil(Rules.recommended([]))
        // A video a size cannot make smaller counts with its old weight: one big 4K video among lean ones does not carry the mark alone.
        let big = VideoFacts(width: 3840, height: 2160, fps: 30, seconds: 60, bytes: 340_000_000)
        XCTAssertEqual(Rules.recommended([big] + Array(repeating: lean, count: 6)), .light)
    }
    func testCaptionKeywordsAndFreeName() {
        XCTAssertEqual(Words.caption(old: nil), Words.madeBy); XCTAssertEqual(Words.caption(old: "Lake"), "Lake · " + Words.madeBy); XCTAssertEqual(Words.caption(old: Words.caption(old: "Lake")), "Lake · " + Words.madeBy)
        XCTAssertEqual(Words.keywords(old: "Travel, boat"), "Travel, boat, " + Words.madeBy); XCTAssertEqual(Words.keywords(old: Words.keywords(old: " ")), Words.madeBy)
        XCTAssertEqual(Words.freeName("Boat") { _ in false }, "Boat"); XCTAssertEqual(Words.freeName("Boat") { ["Boat", "Boat 2"].contains($0) }, "Boat 3")
    }
    func testSavedSizesAreRenamedToo() {
        let run = UUID(), clip = Clip(id: "a", place: .photos(id: "a"))
        var j = [SizeChoice.best, .iphone, .memory].map { Job(run: run, clips: [clip], name: "Lake \($0.rawValue)", tags: [], choice: $0, limitMB: 1, oldBytes: 1, planBytes: 1) }
        j[0].state = .done; j[0].made = .photos(id: "n0"); j[1].state = .done; j[1].made = .photos(id: "n1"); j[2].state = .failed
        XCTAssertEqual(Queue.saved(j, j[2].id, saving: []).map(\.id), [j[0].id, j[1].id]); XCTAssertEqual(Queue.saved(j, j[0].id, saving: [j[1].id]).map(\.id), [j[0].id]); XCTAssertEqual(Queue.saved(j, UUID(), saving: []), [])
    }

    // MARK: 0.2: the videos on this Mac, and Share

    private func temp() throws -> URL { let d = FileManager.default.temporaryDirectory.appendingPathComponent("vc-" + UUID().uuidString); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); addTeardownBlock { try? FileManager.default.removeItem(at: d) }; return d.resolvingSymlinksInPath() }
    private func file(_ d: URL, _ p: String, _ n: Int) throws { let u = d.appendingPathComponent(p); try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(count: n).write(to: u) }

    func testWalkFindsVideosBiggestFirstAndLeavesLibrariesAlone() throws {
        let d = try temp()
        try file(d, "Movies/a.mov", 300); try file(d, "Desktop/x/b.MP4", 900); try file(d, "Desktop/small.mov", 10); try file(d, "Desktop/c.txt", 900)
        try file(d, "Library/no.mov", 900); try file(d, "Pictures/P.photoslibrary/originals/no.mov", 900); try file(d, ".hidden/no.mov", 900); try file(d, "code/node_modules/no.mov", 900)
        XCTAssertEqual(Walk.find(in: d, atLeast: 100).videos.map(\.url.lastPathComponent), ["b.MP4", "a.mov"])
        XCTAssertEqual(Walk.find(in: d.appendingPathComponent("not there")).videos, [])
    }
    func testBoxGivesWhatWasShared() throws {
        let d = try temp(), box = d.appendingPathComponent("Inbox"), shared = d.appendingPathComponent("AMSVideoCompress/Shared")
        try file(d, "x.mov", 50); let x = d.appendingPathComponent("x.mov")
        try Inbox.put(x, name: "Boat/day", mayMove: false, in: box); XCTAssertTrue(FileManager.default.fileExists(atPath: x.path))
        try Inbox.put(bookmark: Data([1]), in: box)
        XCTAssertThrowsError(try Inbox.put(d.appendingPathComponent("gone.mov"), name: "", mayMove: true, in: box))
        let w = Inbox.waiting(box); XCTAssertEqual(w.count, 2)
        let e = try XCTUnwrap(w.first { $0.file != nil }); XCTAssertEqual(e.file?.lastPathComponent, "Boat-day.mov"); XCTAssertEqual(w.first { $0.file == nil }?.bookmark, Data([1]))
        let kept = try Inbox.keep(e, in: shared); XCTAssertTrue(Inbox.isCopy(kept.path)); XCTAssertEqual(Inbox.copies(shared).count, 1); XCTAssertEqual(Inbox.waiting(box).count, 1)
        Inbox.dropCopy("/somewhere/AMSVideoCompress/Shared/../x.mov", in: shared); XCTAssertEqual(Inbox.copies(shared).count, 1)
        Inbox.dropCopy(kept.path, in: shared); XCTAssertEqual(Inbox.copies(shared).count, 0)
    }
    func testSharedVideoIsFoundInPhotosOnlyWhenSure() {
        let all = [(id: "a", bytes: Int64(100), seconds: 5.0), (id: "b", bytes: 200, seconds: 5), (id: "c", bytes: 200, seconds: 5), (id: "d", bytes: 300, seconds: 9)]
        XCTAssertEqual(Inbox.twin(bytes: 100, seconds: 5.2, in: all), "a"); XCTAssertNil(Inbox.twin(bytes: 200, seconds: 5, in: all)); XCTAssertNil(Inbox.twin(bytes: 300, seconds: 5, in: all)); XCTAssertNil(Inbox.twin(bytes: 0, seconds: 5, in: [("z", 0, 5)]))
        XCTAssertTrue(Inbox.mustCopy("/Users/x/Pictures/P.photoslibrary/originals/1.mov")); XCTAssertFalse(Inbox.mustCopy("/Users/x/Movies/1.mov"))
        let t = URL(fileURLWithPath: "/a/tmp"); XCTAssertTrue(Inbox.isPassing(URL(fileURLWithPath: "/a/tmp/x/1.mov"), temporary: t)); XCTAssertFalse(Inbox.isPassing(URL(fileURLWithPath: "/a/tmp2/1.mov"), temporary: t)); XCTAssertFalse(Inbox.isPassing(URL(fileURLWithPath: "/tmp/1.mov"), temporary: t))
    }
    func testCopiesAreNeverOfferedForRemovalAndSamePathIsSamePlace() {
        let copy = Place.file(bookmark: Data([1]), path: "/old/AMSVideoCompress/Shared/U/a.mov"), moved = Place.file(bookmark: Data([2]), path: "/new/AMSVideoCompress/Shared/U/a.mov")
        XCTAssertEqual(copy, moved); XCTAssertEqual(Set([copy, moved]).count, 1); XCTAssertNotEqual(Place.file(bookmark: Data(), path: "/a"), .file(bookmark: Data(), path: "/b"))
        func j(_ p: Place, _ s: JobState) -> Job { var j = Job(run: UUID(), clips: [Clip(id: "x", place: p)], name: "n", tags: [], choice: .memory, limitMB: 500, oldBytes: 9, planBytes: 1); j.state = s; if s == .done { j.made = .photos(id: "new") }; return j }
        XCTAssertEqual(Queue.removable([j(copy, .done)], all: []), []); XCTAssertEqual(Queue.spentCopies([j(copy, .done)], left: []), [copy])
        XCTAssertEqual(Queue.spentCopies([j(copy, .done)], left: [j(moved, .waiting)]), []); XCTAssertEqual(Queue.spentCopies([j(copy, .failed)], left: []), [])
        // The same Mac file read twice has two bookmarks: still one place, so a waiting job protects it.
        let a = Place.file(bookmark: Data([1]), path: "/m/a.mov"), b = Place.file(bookmark: Data([2]), path: "/m/a.mov")
        XCTAssertEqual(Queue.removable([j(a, .done)], all: [j(a, .done), j(b, .waiting)]), [])
    }

    // MARK: 0.5: finding

    func testQuickFilters() {
        XCTAssertTrue(Find.is4K(lake)); XCTAssertTrue(Find.is4K(VideoFacts(width: 2160, height: 3840, fps: 30, seconds: 9, bytes: 9))); XCTAssertFalse(Find.is4K(VideoFacts(width: 1920, height: 1080, fps: 30, seconds: 9, bytes: 9)))
        XCTAssertFalse(Find.isLong(lake)); XCTAssertTrue(Find.isLong(VideoFacts(width: 1, height: 1, fps: 30, seconds: 300, bytes: 9)))
        XCTAssertTrue(Find.isOldFormat("H.264")); XCTAssertFalse(Find.isOldFormat("HEVC")); XCTAssertFalse(Find.isOldFormat("ProRes")); XCTAssertFalse(Find.isOldFormat(nil))
        XCTAssertTrue(Find.isScreenRecording("Screen Recording 2026-12-28 at 10.00.00.mov")); XCTAssertTrue(Find.isScreenRecording("ScreenRecording_12-28-2026 10-00-00_1.MP4")); XCTAssertTrue(Find.isScreenRecording("RPReplay_Final1700000000.mp4"))
        XCTAssertTrue(Find.isScreenRecording("Skärminspelning 2026-12-28.mov")); XCTAssertFalse(Find.isScreenRecording("IMG_0042.MOV")); XCTAssertFalse(Find.isScreenRecording("My screen recording tips.mov"))
    }
    func testNamesOfThisAppsVideos() {
        let w = ["Keep", "Best", "iPhone", "Memory"]
        XCTAssertTrue(Find.endsInSizeWord("Harbour morning iPhone.mov", words: w)); XCTAssertTrue(Find.endsInSizeWord("Boat iPhone 2.mov", words: w))
        XCTAssertFalse(Find.endsInSizeWord("Boat iPhone 2.mov", words: w, numbered: false)); XCTAssertFalse(Find.endsInSizeWord("IMG_0042.MOV", words: w))
        XCTAssertFalse(Find.endsInSizeWord("iPhone.mov", words: w)); XCTAssertFalse(Find.endsInSizeWord("Holiday 2026.mov", words: w)); XCTAssertFalse(Find.endsInSizeWord("My iphone.mov", words: w))
    }
    func testSearchFindsEveryWordWhateverTheCapitalsAndAccents() {
        XCTAssertTrue(Find.matches("malaga boat", ["Boat trip", "IMG_0042.MOV", "Málaga 2026"])); XCTAssertTrue(Find.matches("  ", ["x"])); XCTAssertTrue(Find.matches("0042", ["Boat", "IMG_0042.MOV"]))
        XCTAssertFalse(Find.matches("boat lake", ["Boat trip"]))
    }
    func testGainIsWhatTheRecommendedSizeFrees() {
        let g = Find.gain(lake), p = plan(lake, Rules.recommended([lake])!)!
        XCTAssertEqual(g, lake.bytes - p.bytes); XCTAssertGreaterThan(g, 0)
        XCTAssertEqual(Find.gain(VideoFacts(width: 1280, height: 720, fps: 30, seconds: 60, bytes: 6_000_000)), 0); XCTAssertEqual(Find.gain(VideoFacts(width: 0, height: 0, fps: 0, seconds: 0, bytes: 0)), 0)
    }
    func testTheSameVideoTwice() {
        let all = [(id: "a", bytes: Int64(500), seconds: 60.0), (id: "b", bytes: 500, seconds: 60.2), (id: "c", bytes: 500, seconds: 90), (id: "d", bytes: 900, seconds: 10), (id: "e", bytes: 900, seconds: 10), (id: "f", bytes: 900, seconds: 10), (id: "g", bytes: 0, seconds: 5), (id: "h", bytes: 0, seconds: 5), (id: "i", bytes: 7, seconds: 5)]
        XCTAssertEqual(Find.twins(all).map { $0.sorted() }, [["d", "e", "f"], ["a", "b"]]); XCTAssertEqual(Find.twins([]).count, 0)
    }
    func testAnOldVideoWithASmallerCopyIsFoundByMomentAndLength() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        func v(_ id: String, _ d: Date?, _ s: Double, _ b: Int64, _ ours: Bool = false) -> Find.Seen { Find.Seen(id: id, date: d, seconds: s, bytes: b, ours: ours) }
        let all = [v("old", t, 60, 900), v("new", t.addingTimeInterval(0.4), 60.1, 200, true), v("other", t, 45, 900), v("later", t.addingTimeInterval(5), 60, 900), v("undated", nil, 60, 900), v("lighter", t, 60, 100)]
        XCTAssertEqual(Find.haveSmallerCopy(all), ["old": ["new"]]); XCTAssertEqual(Find.haveSmallerCopy(all.filter { !$0.ours }), [:])
    }
    func testCameraNames() {
        XCTAssertEqual(Find.camera(make: "Apple", model: "iPhone 15 Pro"), "iPhone 15 Pro"); XCTAssertEqual(Find.camera(make: "GoPro", model: "HERO11 Black"), "GoPro HERO11 Black")
        XCTAssertEqual(Find.camera(make: "DJI", model: "DJI Mini 4 Pro"), "DJI Mini 4 Pro"); XCTAssertEqual(Find.camera(make: " Sony ", model: nil), "Sony"); XCTAssertNil(Find.camera(make: nil, model: " "))
    }
    func testTripsAreRunsOfVideosFarFromHome() {
        let day = 86_400.0, t = Date(timeIntervalSince1970: 1_800_000_000)
        func s(_ d: Double, _ lat: Double, _ lon: Double) -> Find.Spot { Find.Spot(date: t.addingTimeInterval(d * day), lat: lat, lon: lon) }
        // Home: 12 days near Stockholm. A week on the south coast of Spain, one lone video in Oslo, three days in Rome a month later.
        let home = (0..<12).map { s(Double($0) * 9, 59.33, 18.06) }
        let all = home + [s(20, 36.62, -4.50), s(21, 36.63, -4.51), s(24, 36.60, -4.49), s(40, 59.91, 10.75), s(60, 41.90, 12.50), s(61, 41.89, 12.48)]
        let trips = Find.trips(all)
        XCTAssertEqual(trips.map(\.videos), [2, 3]); XCTAssertEqual(trips.last?.lat ?? 0, 36.62, accuracy: 0.01); XCTAssertEqual(trips.first?.from, t.addingTimeInterval(60 * day))
        XCTAssertEqual(Find.trips(home), []); XCTAssertEqual(Find.trips([]), [])
        XCTAssertEqual(Find.km(59.33, 18.06, 36.62, -4.50), 2990, accuracy: 60)
    }
    func testTheLookSaysWhatItLeftOut() throws {
        let d = try temp()
        try file(d, "Movies/a.mov", 300); try file(d, "Desktop/small.mov", 10); try file(d, "Desktop/tiny.mp4", 20); try file(d, "Downloads/film.mkv", 700); try file(d, "Downloads/clip.AVI", 400); try file(d, "Downloads/little.avi", 5)
        try file(d, "Library/no.mov", 900); try file(d, "Pictures/P.photoslibrary/originals/no.mov", 900); try file(d, "Applications/X.app/Contents/no.mov", 900)
        let l = Walk.find(in: d, atLeast: 100).left
        XCTAssertEqual(l.small, 2); XCTAssertEqual(l.smallBytes, 30); XCTAssertEqual(l.foreign, 2); XCTAssertEqual(l.foreignBytes, 1100); XCTAssertTrue(l.library)
        XCTAssertEqual(l.libraries.map { ($0 as NSString).lastPathComponent }, ["P.photoslibrary"]); XCTAssertFalse(l.isEmpty); XCTAssertTrue(Walk.Left().isEmpty)
        XCTAssertEqual((l + l).small, 4); XCTAssertEqual((l + l).libraries.count, 1)
    }
    /// 0.5, after the second reviewer: "Smaller copy made" is never said of another video, of a cut, or when the copy is gone.
    func testTheNoteMarksOnlyTheVideoItWasMadeFrom() {
        func note(_ bytes: Int64, whole: Bool = true, there: Bool = true) -> Find.Note { Find.Note(old: ["file:/a.mov"], oldBytes: [bytes], word: "iPhone", whole: whole, there: there) }
        XCTAssertEqual(Find.madeOf([note(900)], weight: ["file:/a.mov": 900]), ["file:/a.mov": ["iPhone"]])
        XCTAssertEqual(Find.madeOf([note(900)], weight: ["file:/a.mov": 700]), [:], "another video at the same path")
        XCTAssertEqual(Find.madeOf([note(900, whole: false)], weight: ["file:/a.mov": 900]), [:], "a cut is no copy of the whole")
        XCTAssertEqual(Find.madeOf([note(900, there: false)], weight: ["file:/a.mov": 900]), [:], "the copy was removed")
        XCTAssertEqual(Find.madeOf([note(900)], weight: [:]), [:], "the old one is gone")
        XCTAssertEqual(Find.madeOf([note(0)], weight: ["file:/a.mov": 900]), [:], "its weight was not known then")
        XCTAssertTrue(Find.matches("harb mor", folded: Find.fold("Harbour Mörning.mov Movies")))
        XCTAssertFalse(Find.matches("harb lake", folded: Find.fold("Harbour morning.mov Movies")))
    }

    // MARK: 0.6, queue and trust

    func testLowBatteryWaitsOnlyWithoutCharger() {
        XCTAssertTrue(Trust.mustWait(level: 0.20, plugged: false)); XCTAssertTrue(Trust.mustWait(level: 0.05, plugged: false))
        XCTAssertFalse(Trust.mustWait(level: 0.21, plugged: false)); XCTAssertFalse(Trust.mustWait(level: 0.05, plugged: true))
        XCTAssertFalse(Trust.mustWait(level: nil, plugged: false), "a Mac without a battery")
        XCTAssertTrue(Trust.mustWait(level: Double(Float(0.2)), plugged: false), "an iPhone's 20 % is a hair over 0.20")
        // Waiting ends at the charger, or well over the limit (charged while the app slept), not at one point more.
        XCTAssertFalse(Trust.mayGoOn(level: 0.21, plugged: false)); XCTAssertTrue(Trust.mayGoOn(level: 0.30, plugged: false))
        XCTAssertTrue(Trust.mayGoOn(level: 0.05, plugged: true)); XCTAssertTrue(Trust.mayGoOn(level: nil, plugged: false))
    }
    func testTheLineSaysWhatWasKeptAndWhatWasLost() {
        XCTAssertEqual(Trust.line(Kept(date: true, place: true)), "Date, place and length kept")
        XCTAssertEqual(Trust.line(Kept(date: true, place: nil)), "Date and length kept · the old one has no place")
        XCTAssertEqual(Trust.line(Kept(date: true, place: false)), "Place not kept · date and length kept")
        XCTAssertEqual(Trust.line(Kept(date: false, place: false, length: false)), "Date, place and length not kept")
        XCTAssertEqual(Trust.line(Kept(date: nil, place: nil)), "Length kept · the old one has no date or place")
        XCTAssertFalse(Kept(date: true, place: nil).lost); XCTAssertTrue(Kept(date: true, place: false).lost); XCTAssertTrue(Kept(length: false).lost)
        XCTAssertTrue(Kept(detail: 0.3).worse); XCTAssertFalse(Kept(detail: 0.8).worse); XCTAssertFalse(Kept(detail: nil).worse, "not measured is no warning")
    }
    func testTheTestMinuteComesFromTheMiddle() {
        XCTAssertNil(Trust.testPiece(from: 0, to: 89), "too short for a test")
        let whole = Trust.testPiece(from: 0, to: 600)!; XCTAssertEqual(whole.from, 270); XCTAssertEqual(whole.to, 330)
        let cut = Trust.testPiece(from: 100, to: 300)!; XCTAssertEqual(cut.from, 170); XCTAssertEqual(cut.to, 230)
    }
    func testTimeLeft() {
        // Nothing to go by yet.
        XCTAssertNil(Trust.timeLeft(running: [(600, 0.01, 1)], waiting: [], pace: nil, lanes: 1))
        // Half made in 100 seconds: 100 more. Two waiting ones of the same length at the same pace: 200 each.
        XCTAssertEqual(Trust.timeLeft(running: [(600, 0.5, 100)], waiting: [], pace: nil, lanes: 1)!, 100, accuracy: 0.01)
        XCTAssertEqual(Trust.timeLeft(running: [(600, 0.5, 100)], waiting: [600, 600], pace: nil, lanes: 1)!, 500, accuracy: 0.01)
        // Two at once: half the sum, but never less than the longest one still needs.
        XCTAssertEqual(Trust.timeLeft(running: [(600, 0.5, 100), (600, 0.5, 100)], waiting: [600, 600], pace: nil, lanes: 2)!, 300, accuracy: 0.01)
        XCTAssertEqual(Trust.timeLeft(running: [(600, 0.5, 100), (6000, 0.1, 100)], waiting: [], pace: nil, lanes: 2)!, 900, accuracy: 0.01)
        // Just started: the pace of the videos before.
        XCTAssertEqual(Trust.timeLeft(running: [(600, 0, 0)], waiting: [300], pace: 0.5, lanes: 1)!, 450, accuracy: 0.01)
        // A queue from an older version does not know how long its videos are.
        XCTAssertNil(Trust.timeLeft(running: [(600, 0.5, 100)], waiting: [0], pace: 0.3, lanes: 1))
        XCTAssertNil(Trust.timeLeft(running: [], waiting: [], pace: 0.3, lanes: 1))
        XCTAssertEqual(Words.left(20), "less than a minute left"); XCTAssertEqual(Words.left(200), "about 4 min left")
        XCTAssertEqual(Words.left(4800), "about 80 min left"); XCTAssertEqual(Words.left(5400), "about 1 h 30 min left"); XCTAssertEqual(Words.left(7200), "about 2 h left")
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(Words.daysLeft(since: day, now: day.addingTimeInterval(3600)), "30 days")
        XCTAssertEqual(Words.daysLeft(since: day, now: day.addingTimeInterval(29.5 * 86_400)), "1 day"); XCTAssertEqual(Words.daysLeft(since: day, now: day.addingTimeInterval(31 * 86_400)), "today")
    }
    func testWhichOfTheSameVideoTwiceStays() {
        let photo = Find.Twin(id: "photo:1", isPhoto: true, path: nil), movies = Find.Twin(id: "file:/Users/x/Movies/Lake.mov", isPhoto: false, path: "/Users/x/Movies/Lake.mov")
        let down = Find.Twin(id: "file:/Users/x/Downloads/Lake.mov", isPhoto: false, path: "/Users/x/Downloads/Lake.mov"), chat = Find.Twin(id: "file:/Users/x/WhatsApp/a.mov", isPhoto: false, path: "/Users/x/WhatsApp/a.mov")
        XCTAssertEqual(Find.keepOrder([down, movies, photo]), [photo.id, movies.id, down.id])
        XCTAssertEqual(Find.keepOrder([chat, movies]).first, movies.id)
        let deep = Find.Twin(id: "file:/Users/x/Movies/Old/Copies/Lake.mov", isPhoto: false, path: "/Users/x/Movies/Old/Copies/Lake.mov")
        XCTAssertEqual(Find.keepOrder([deep, movies]), [movies.id, deep.id], "among equals the shorter path stays")
    }
    func testTryAgainAndTheTestMinute() {
        func job(_ place: String, _ state: JobState, run: UUID, test: Bool = false) -> Job {
            var j = Job(run: run, clips: [Clip(id: "file:" + place, place: .file(bookmark: Data(), path: place))], name: place, tags: [], choice: .iphone, limitMB: 500, oldBytes: 900, planBytes: 300)
            j.state = state; j.note = state == .failed ? "No room" : ""; j.asked = 2; if test { j.test = true }
            if state == .done { j.made = .file(bookmark: Data(), path: place + ".new") }
            return j
        }
        let one = UUID(), two = UUID(), new = UUID()
        let jobs = [job("/a.mov", .failed, run: one), job("/b.mov", .done, run: one), job("/c.mov", .failed, run: two)]
        let all = Queue.retry(jobs, run: new)
        XCTAssertEqual(all.map(\.name), ["/b.mov", "/a.mov", "/c.mov"]); XCTAssertEqual(all.map(\.state), [.done, .waiting, .waiting])
        XCTAssertEqual(all[1].run, new); XCTAssertEqual(all[1].note, ""); XCTAssertEqual(all[1].asked, 0); XCTAssertEqual(all[0].run, one)
        let some = Queue.retry(jobs, only: [jobs[2].id], run: new)
        XCTAssertEqual(some.map(\.state), [.failed, .done, .waiting]); XCTAssertEqual(Queue.retry([jobs[1]], run: new), [jobs[1]], "nothing failed, nothing changes")
        // A finished test minute never offers its old video for removal; the whole video made after it does.
        let test = job("/d.mov", .done, run: one, test: true), whole = job("/d.mov", .done, run: two)
        XCTAssertEqual(Queue.removable([test], all: [test]), []); XCTAssertEqual(Queue.removable([whole], all: [test, whole]).count, 1)
        // A size that was tried again still belongs to its first run: while it is not made, the old video stays.
        let first = job("/e.mov", .done, run: one), bad = job("/e.mov", .failed, run: one)
        XCTAssertEqual(Queue.removable([first, bad], all: [first, bad]), [])
        var again = Queue.retry([first, bad], run: new)
        XCTAssertEqual(again[1].origin, one); XCTAssertEqual(Queue.removable([first], all: again), [], "it waits")
        again[1].state = .failed
        XCTAssertEqual(Queue.removable([again[0]], all: again), [], "failed a second time: the first card must not offer the old video")
        XCTAssertEqual(Queue.retry(again, run: UUID())[1].origin, one, "a third try still knows its first run")
        again[1].state = .done; again[1].made = .file(bookmark: Data(), path: "/e2.mov")
        XCTAssertEqual(Queue.removable([again[0]], all: again).count, 1); XCTAssertEqual(Queue.removable([again[1]], all: again).count, 1)
        // Removed through one card: not offered by another.
        again[0].oldGone = [again[0].clips[0].place]
        XCTAssertEqual(again[1].family, again[0].family)
        XCTAssertEqual(Queue.removable([again[1]], all: again), [])
        // A test minute of a shared video does not use its copy up.
        func shared(_ test: Bool) -> Job { var j = Job(run: one, clips: [Clip(id: "s", place: .file(bookmark: Data(), path: "/inbox/s.mov"))], name: "s", tags: [], choice: .iphone, limitMB: 500, oldBytes: 9, planBytes: 3); j.state = .done; j.made = .file(bookmark: Data(), path: "/s2.mov"); if test { j.test = true }; return j }
        if shared(false).clips[0].place.isCopy {
            XCTAssertEqual(Queue.spentCopies([shared(true)], left: []), []); XCTAssertEqual(Queue.spentCopies([shared(false)], left: []).count, 1)
        }
    }

    // MARK: 0.7, after the run

    func testNamePattern() {
        let cal = Calendar(identifier: .gregorian)
        func day(_ d: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 8, day: d, hour: 12))! }
        XCTAssertEqual(NamePattern.names("Boat", days: [day(1), day(2), nil], then: .number), ["Boat 1", "Boat 2", "Boat 3"])
        // Ten or more: the numbers have two places, so the names sort.
        XCTAssertEqual(NamePattern.names("Boat", days: Array(repeating: nil, count: 10), then: .number).first, "Boat 01")
        // Two of one day never get the same name; a video without a date gets the name alone.
        XCTAssertEqual(NamePattern.names(" Boat ", days: [day(12), day(12), day(13), nil, nil], then: .day, calendar: cal), ["Boat 2026-08-12", "Boat 2026-08-12 2", "Boat 2026-08-13", "Boat", "Boat 2"])
        XCTAssertEqual(NamePattern.names("  ", days: [nil], then: .number), ["Video 1"])
    }
    func testHistoryNotesAVideoOnceAndCountsEachOldOnce() {
        let run = UUID(), old = Place.file(bookmark: Data(), path: "/v/lake.mov"), day = Date(timeIntervalSince1970: 1_800_000_000)
        func job(_ c: SizeChoice, _ new: Int64, _ path: String) -> Job {
            var j = Job(run: run, clips: [Clip(id: "a", place: old)], name: "Lake \(c.rawValue)", tags: [], choice: c, limitMB: 500, oldBytes: 900, planBytes: new)
            j.state = .done; j.newBytes = new; j.made = .file(bookmark: Data(), path: path); return j
        }
        var a = job(.iphone, 100, "/n/Lake iPhone.mov"), failed = job(.memory, 40, "/n/x.mov"); failed.state = .failed
        var h = History.note([], a, day: day)
        h = History.note(h, failed, day: day)   // not made: not written down
        h = History.note(h, job(.memory, 40, "/n/Lake Memory.mov"), day: day)
        XCTAssertEqual(h.count, 1); XCTAssertEqual(h[0].videos.count, 2)
        // Two sizes of one old video: the old one is weighed once.
        XCTAssertEqual(h[0].oldBytes, 900); XCTAssertEqual(h[0].newBytes, 140); XCTAssertEqual(h[0].olds, 1)
        // A new name: the same line is brought up to date, and what was known of it stays.
        h = History.removed(h, [old], day: day)
        a.name = "Sea iPhone"; a.second = "/disk/Sea iPhone.mov"
        h = History.note(h, a, day: day.addingTimeInterval(99))
        XCTAssertEqual(h[0].videos.count, 2); XCTAssertEqual(h[0].videos[0].name, "Sea iPhone"); XCTAssertEqual(h[0].videos[0].oldRemoved, day); XCTAssertEqual(h[0].videos[0].second, "/disk/Sea iPhone.mov")
        // A size that was tried again went into a run of its own, and still stands with the run it came from.
        var again = job(.send, 9, "/n/Lake Send.mov"); again.origin = run; again.run = UUID()
        XCTAssertEqual(History.note(h, again, day: day).count, 1)
        // Put back: the old one counts as kept again.
        XCTAssertNil(History.back(h, [old])[0].videos[0].oldRemoved)
    }
    func testAskAgainInAWeek() {
        let run = UUID(), now = Date(timeIntervalSince1970: 1_800_000_000), week = now.addingTimeInterval(7 * 86_400)
        var j = Job(run: run, clips: [Clip(id: "a", place: .photos(id: "a"))], name: "A iPhone", tags: [], choice: .iphone, limitMB: 500, oldBytes: 900, planBytes: 100)
        // A video that is still waiting cannot be put off.
        XCTAssertNil(Queue.later([j], run: run, until: week)[0].askAt)
        j.state = .done; j.made = .photos(id: "b")
        let parked = Queue.later([j], run: run, until: week)
        XCTAssertEqual(parked[0].asked, 1)
        XCTAssertTrue(Queue.runToAsk(parked, now: now).isEmpty); XCTAssertEqual(Queue.parked(parked, now: now).count, 1)
        // On its day the question comes back, and the run no longer waits.
        XCTAssertEqual(Queue.runToAsk(parked, now: week).count, 1); XCTAssertTrue(Queue.parked(parked, now: week).isEmpty)
        // Tried again: the new try does not wait for a week.
        var bad = parked[0]; bad.state = .failed
        XCTAssertNil(Queue.retry([bad], run: UUID()).last?.askAt)
    }
    func testWhereARemovedVideoIs() {
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        let p = Gone(name: "Lake", from: "Photos", bytes: 900, day: day, how: .photos), t = Gone(name: "Sea", from: "Films", bytes: 500, day: day, how: .trash)
        XCTAssertEqual(After.line(p, now: day), "In Recently Deleted for 30 more days")
        XCTAssertEqual(After.line(p, now: day.addingTimeInterval(29 * 86_400 + 5)), "In Recently Deleted for 1 more day")
        XCTAssertFalse(After.inPhotos(p, now: day.addingTimeInterval(30 * 86_400 + 5)))
        XCTAssertEqual(After.line(t, now: day.addingTimeInterval(99 * 86_400)), "In the Trash, until it is emptied")
        // Newest first; what Photos let go two months ago leaves the list.
        let l = After.trim([p, Gone(name: "New", from: "Photos", bytes: 1, day: day.addingTimeInterval(80 * 86_400), how: .photos), t], now: day.addingTimeInterval(95 * 86_400))
        XCTAssertEqual(l.map(\.name), ["New", "Sea"])
    }
}
