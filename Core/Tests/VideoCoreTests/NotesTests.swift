import XCTest
@testable import VideoCore

/// 0.9: notes that cannot be read are set aside and never thrown away, the diary of quiet failures, heat and full disks.
final class NotesTests: XCTestCase {
    var dir: URL!, f: URL!
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); f = dir.appendingPathComponent("queue.json") }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }
    func bytes(_ u: URL) -> Data? { try? Data(contentsOf: u) }
    var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted() }
    let good = try! JSONEncoder().encode([Totals(bytes: 5, videos: 1), Totals(bytes: 9, videos: 2)])
    /// Cut off in the middle, empty, and a good note of another shape.
    var damaged: [Data] { [good.dropLast(7), Data(), Data(#"{"bytes":5}"#.utf8)].map { Data($0) } }

    // MARK: Reading a note

    func testNoNote() {
        let r = NoteFile.read([Totals].self, at: f)
        XCTAssertNil(r.value); XCTAssertEqual(r.came, .none); XCTAssertEqual(names, [])
        // A folder that is not there is no fault either.
        XCTAssertEqual(NoteFile.read([Totals].self, at: dir.appendingPathComponent("away/queue.json")).came, .none)
    }
    func testAGoodNoteGetsASpare() throws {
        try good.write(to: f)
        let r = NoteFile.read([Totals].self, at: f)
        XCTAssertEqual(r.came, .good); XCTAssertEqual(r.value?.map(\.videos), [1, 2]); XCTAssertEqual(names, ["queue.json", "queue.spare.json"]); XCTAssertEqual(bytes(NoteFile.spare(f)), good); XCTAssertEqual(bytes(f), good)
        // The spare follows the note at the next start.
        let next = try JSONEncoder().encode([Totals(bytes: 1, videos: 7)]); try next.write(to: f)
        XCTAssertEqual(NoteFile.read([Totals].self, at: f).came, .good); XCTAssertEqual(bytes(NoteFile.spare(f)), next)
    }
    func testADamagedNoteIsSetAsideAndItsSpareTakesItsPlace() throws {
        for (n, bad) in damaged.enumerated() {
            f = dir.appendingPathComponent("note\(n).json")
            try good.write(to: NoteFile.spare(f)); try bad.write(to: f)
            let r = NoteFile.read([Totals].self, at: f, now: Date(timeIntervalSince1970: 1_800_000_000))
            XCTAssertEqual(r.came, .spare); XCTAssertEqual(r.value?.map(\.videos), [1, 2]); XCTAssertEqual(bytes(f), good)
            let aside = NoteFile.aside(f)
            XCTAssertEqual(aside.map(\.lastPathComponent), ["note\(n).unreadable-001800000000.json"]); XCTAssertEqual(aside.first.flatMap(bytes), bad)
            // The next start is an ordinary one.
            XCTAssertEqual(NoteFile.read([Totals].self, at: f).came, .good); XCTAssertEqual(NoteFile.aside(f).count, 1)
        }
    }
    func testADamagedNoteWithoutASpareIsSetAside() throws {
        for (n, bad) in damaged.enumerated() {
            f = dir.appendingPathComponent("note\(n).json"); try bad.write(to: f)
            let r = NoteFile.read([Totals].self, at: f)
            XCTAssertNil(r.value); XCTAssertEqual(r.came, .lost); XCTAssertNil(bytes(f), "its place is empty, so nothing writes over it"); XCTAssertEqual(NoteFile.aside(f).map(bytes), [bad])
            XCTAssertEqual(NoteFile.read([Totals].self, at: f).came, .none)
        }
    }
    func testADamagedSpareIsLostToo() throws {
        try damaged[0].write(to: f); try damaged[2].write(to: NoteFile.spare(f))
        let r = NoteFile.read([Totals].self, at: f)
        XCTAssertNil(r.value); XCTAssertEqual(r.came, .lost); XCTAssertNil(bytes(f)); XCTAssertEqual(NoteFile.aside(f).map(bytes), [damaged[0]]); XCTAssertEqual(bytes(NoteFile.spare(f)), damaged[2])
    }
    func testOnlyTheNewestThreeStay() throws {
        // Another note's own ones are left alone.
        let other = dir.appendingPathComponent("queue-demo.unreadable-000000000001.json"); try good.write(to: other)
        // One day after the other, and four in the same second.
        for step in [86_400.0, 0] {
            for old in NoteFile.aside(f) { try FileManager.default.removeItem(at: old) }
            for n in 1...4 { try Data("bad \(n)".utf8).write(to: f); XCTAssertEqual(NoteFile.read([Totals].self, at: f, now: Date(timeIntervalSince1970: 1_800_000_000 + Double(n) * step)).came, .lost) }
            XCTAssertEqual(NoteFile.aside(f).compactMap(bytes).map { String(decoding: $0, as: UTF8.self) }, ["bad 2", "bad 3", "bad 4"])
        }
        // The clock was put back: the one set aside just now stays all the same.
        try Data("bad 5".utf8).write(to: f); _ = NoteFile.read([Totals].self, at: f, now: Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(NoteFile.aside(f).count, 3); XCTAssertTrue(NoteFile.aside(f).compactMap(bytes).contains(Data("bad 5".utf8)))
        XCTAssertEqual(bytes(other), good)
    }

    // MARK: The diary

    let t0 = Date(timeIntervalSince1970: 1_798_573_260)   // 29 Dec 2026, 20:41 in Stockholm
    var stockholm: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Stockholm")!; return c }
    func testTheDiaryCountsWhatRepeats() {
        var l = Diary.add([], "The queue could not be kept", day: t0)
        l = Diary.add(l, "The disk was away", day: t0 + 60)
        XCTAssertEqual(l.map(\.what), ["The disk was away", "The queue could not be kept"]); XCTAssertNil(l[1].times)
        // The same within the hour: counted, and first again.
        l = Diary.add(l, " The queue could not be kept\n", day: t0 + 3_599)
        XCTAssertEqual(l.map(\.what), ["The queue could not be kept", "The disk was away"]); XCTAssertEqual(l[0].times, 2); XCTAssertEqual(l[0].day, t0 + 3_599)
        // An hour later: a line of its own.
        l = Diary.add(l, "The queue could not be kept", day: t0 + 3_599 + 3_600)
        XCTAssertEqual(l.count, 3); XCTAssertNil(l[0].times); XCTAssertEqual(l[1].times, 2)
        XCTAssertEqual(Diary.add(l, "", day: t0), l); XCTAssertEqual(Diary.add(l, " \n ", day: t0), l)
    }
    func testTheDiaryHoldsFiftyLines() {
        var l: [Trouble] = []; for n in 1...60 { l = Diary.add(l, "Fault \(n)", day: t0 + Double(n)) }
        XCTAssertEqual(l.count, 50); XCTAssertEqual(l.first?.what, "Fault 60"); XCTAssertEqual(l.last?.what, "Fault 11")
    }
    func testTheDiaryInWords() {
        let one = Trouble(day: t0, what: "The disk was away"), three = Trouble(day: t0, what: "The History could not be kept", times: 3)
        XCTAssertEqual(Diary.line(one, calendar: stockholm), "29 Dec 2026, 20:41 · The disk was away"); XCTAssertEqual(Diary.line(three, calendar: stockholm), "29 Dec 2026, 20:41 · The History could not be kept (3 times)")
        XCTAssertEqual(Diary.line(Trouble(day: t0, what: "A", times: 1), calendar: stockholm), "29 Dec 2026, 20:41 · A")
        XCTAssertEqual(Diary.text([three, one], version: "0.9 (10)", device: "Mac", calendar: stockholm),
                       "AMS Video Compress 0.9 (10) · Mac · what went wrong\n29 Dec 2026, 20:41 · The History could not be kept (3 times)\n29 Dec 2026, 20:41 · The disk was away")
        XCTAssertEqual(Diary.text([], version: "0.9 (10)", device: "Mac"), "AMS Video Compress 0.9 (10) · Mac · what went wrong\nNothing so far.")
    }

    // MARK: Heat and full disks

    func testHeat() {
        XCTAssertEqual([0, 1, 2, 3, 4].map(Trust.tooHot), [false, false, true, true, true]); XCTAssertEqual([0, 1, 2, 3, 4].map(Trust.heatWord), ["cool", "warm", "hot", "very hot", "very hot"])
    }
    func testLanding() {
        let four: Int64 = 4_294_967_295, air = Trust.landingAir
        XCTAssertEqual(Trust.landing(bytes: 100, free: 100 + air, biggest: four), .fine); XCTAssertEqual(Trust.landing(bytes: 100, free: 99 + air, biggest: four), .full)
        XCTAssertEqual(Trust.landing(bytes: four, free: nil, biggest: four), .fine); XCTAssertEqual(Trust.landing(bytes: four + 1, free: nil, biggest: four), .tooBigForDisk)
        // Too big for the disk is said first: making room would not help.
        XCTAssertEqual(Trust.landing(bytes: four + 1, free: 5, biggest: four), .tooBigForDisk)
        // Not known (also a nought, which some disks give) never refuses.
        XCTAssertEqual(Trust.landing(bytes: .max / 2, free: nil, biggest: nil), .fine); XCTAssertEqual(Trust.landing(bytes: 9_000_000_000, free: 0, biggest: 0), .fine)
    }
}
