import XCTest
@testable import VideoCore

/// 0.9, "Big library" (his pick 12 of 29 Dec 2026): 20 000 invented videos, 400 runs of history, a queue of 500 jobs.
/// Every rule that takes a list is timed. What counts is the work of this one thread, not the clock on the wall, so a
/// Mac that is busy with other things does not make a test fail.
final class BigLibraryTests: XCTestCase {
    /// The same "random" numbers at every run, so a fault can be found again.
    struct Dice: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E37_79B9_7F4A_7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return z ^ (z >> 31) } }
    struct V { let id: String, name: String, folder: String, camera: String, date: Date, facts: VideoFacts, lat: Double, lon: Double, ours: Bool; var hay = "" }
    static let day0 = Date(timeIntervalSince1970: 1_400_000_000)
    static let videos: [V] = {
        var d = Dice(s: 9)
        let sizes: [(Double, Double)] = [(3840, 2160), (1920, 1080), (1080, 1920), (1280, 720)]
        return (0..<20_000).map { n in
            let (w, h) = sizes.randomElement(using: &d)!, away = n % 200 < 12
            // Every tenth has the weight and the length of the one before it: the same video twice.
            let k = n % 10 == 9 ? n - 1 : n, long = Double(k % 900) + 5
            return V(id: "file:/Clips/\(n).mov", name: n % 7 == 0 ? "Harbour morning \(n)" : "Bät \(n) iPhone", folder: "Folder \(n % 40)", camera: "Camera \(n % 9)",
                     date: day0.addingTimeInterval(Double(n) * 15_000), facts: VideoFacts(width: w, height: h, fps: n % 3 == 0 ? 60 : 30, seconds: long, bytes: Int64(k) * 40_000 + 6_000_000, codec: n % 2 == 0 ? "H.264" : "HEVC", wrap: "MOV"),
                     lat: away ? 40 : 59 + Double(n % 5) * 0.01, lon: away ? Double(n / 200 % 50) : 18, ours: n % 4 == 1)
        }
    }()
    static func file(_ s: String) -> Place { .file(bookmark: Data(s.utf8), path: "/Volumes/Boat disk/Clips/\(s).mov") }

    /// Runs it once and says how long this thread worked on it.
    @discardableResult func time<T>(_ what: String, under limit: Double, _ work: () -> T, line: UInt = #line) -> T {
        let a = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID), r = work(), s = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - a) / 1e9
        print("BIG " + String(format: "%8.1f ms", s * 1000) + "  " + what)
        XCTAssertLessThan(s, limit, what, line: line)
        return r
    }

    // MARK: Finding

    func testSearchAndFiltersOver20000Videos() {
        let l = Self.videos
        let hay = time("text for the search, folded once", under: 3) { l.map { Find.fold([$0.name, $0.folder, $0.camera].joined(separator: " ")) } }
        XCTAssertEqual(time("one letter typed", under: 1.5) { hay.filter { Find.matches("h", folded: $0) }.count }, 20_000, "every invented video has an h: iPhone or Harbour")
        XCTAssertEqual(time("two words typed", under: 2) { hay.filter { Find.matches("harbour morn", folded: $0) }.count }, 2_858)
        time("two words, not folded before", under: 5) { l.filter { Find.matches("harbour morn", [$0.name, $0.folder, $0.camera]) }.count }
        time("4K, long, old format", under: 1) { l.filter { Find.is4K($0.facts) || Find.isLong($0.facts) || Find.isOldFormat($0.facts.codec) }.count }
        let now = Self.day0.addingTimeInterval(9e8)
        time("old and big", under: 2) { l.filter { Rules.isOldAndBig(date: $0.date, bytes: $0.facts.bytes, now: now) }.count }
        time("screen recordings", under: 3) { l.filter { Find.isScreenRecording($0.name) }.count }
        let words = ["iPhone", "iPad", "Best", "Memory"]
        XCTAssertEqual(time("name ends in a size", under: 3) { l.filter { Find.endsInSizeWord($0.name + ".mov", words: words) }.count }, 20_000 - 2_858)
        time("camera names", under: 3) { Set(l.compactMap { Find.camera(make: "Maker", model: $0.camera) }).count }
    }
    func testWhatCouldBeFreedOver20000Videos() {
        let l = Self.videos
        let sum = time("could free: every video at its recommended size", under: 5) { l.reduce(Int64(0)) { $0 + Find.gain($1.facts) } }
        XCTAssertGreaterThan(sum, 0)
        time("recommended for 200 ticked videos", under: 1) { Rules.recommended(Array(l.prefix(200).map(\.facts))) }
        time("heaviest first", under: 2) { l.sorted { $0.facts.bytes > $1.facts.bytes }.count }
    }
    func testTwinsCopiesTripsOver20000Videos() {
        let l = Self.videos
        XCTAssertEqual(time("the same video twice", under: 2) { Find.twins(l.map { ($0.id, $0.facts.bytes, $0.facts.seconds) }) }.count, 2_000)
        // The worst case: one weight for all, every length different.
        XCTAssertEqual(time("twice, all with one weight", under: 2) { Find.twins(l.enumerated().map { ($1.id, 7_000_000, Double($0)) }) }.count, 0)
        time("which of 20 000 to keep", under: 5) { Find.keepOrder(l.map { Find.Twin(id: $0.id, isPhoto: false, path: $0.id) }).count }
        let seen = l.enumerated().map { n, v in Find.Seen(id: v.id, date: v.ours ? l[n - 1].date : v.date, seconds: v.ours ? l[n - 1].facts.seconds : v.facts.seconds, bytes: v.ours ? 5 : v.facts.bytes, ours: v.ours) }
        XCTAssertEqual(time("old videos with a smaller copy", under: 2) { Find.haveSmallerCopy(seen) }.count, 5_000)
        // The worst case: a card copied in one go gives every file the same moment.
        let one = l.enumerated().map { n, v in Find.Seen(id: v.id, date: Self.day0, seconds: Double(n / 4), bytes: v.ours ? 5 : 9, ours: v.ours) }
        XCTAssertEqual(time("smaller copies, all of one moment", under: 3) { Find.haveSmallerCopy(one) }.count, 15_000)
        XCTAssertGreaterThan(time("trips", under: 3) { Find.trips(l.map { Find.Spot(date: $0.date, lat: $0.lat, lon: $0.lon) }) }.count, 50)
        let notes = l.prefix(5_000).map { Find.Note(old: [$0.id], oldBytes: [$0.facts.bytes], word: "iPhone", whole: true, there: true) }
        let weight = Dictionary(uniqueKeysWithValues: l.map { ($0.id, $0.facts.bytes) })
        XCTAssertEqual(time("5 000 notes of what was made", under: 1) { Find.madeOf(notes, weight: weight) }.count, 5_000)
        time("is a shared video in Photos too", under: 1) { Inbox.twin(bytes: 5, seconds: 5, in: l.map { ($0.id, $0.facts.bytes, $0.facts.seconds) }) }
        let places = l.map { Self.file($0.name) }, gone = places[19_999]
        XCTAssertEqual(time("one place looked for among all", under: 2) { places.filter { $0 == gone }.count }, 1)
        XCTAssertEqual(time("all places as a set", under: 2) { Set(places).count }, 20_000)
    }
    func testNamesFor20000Videos() {
        let l = Self.videos
        XCTAssertEqual(Set(time("names with a number", under: 2) { NamePattern.names("Boat", days: l.map(\.date), then: .number) }).count, 20_000)
        XCTAssertEqual(Set(time("names with the day", under: 5) { NamePattern.names("Boat", days: l.map(\.date), then: .day) }).count, 20_000)
        XCTAssertEqual(time("names, all of one day", under: 5) { NamePattern.names("Boat", days: l.map { _ in Self.day0 }, then: .day) }.last?.hasSuffix(" 20000"), true)
    }

    // MARK: The queue and the history

    /// 500 jobs. `runs`: in how many runs. Some are done, some copies of shared videos, some joined.
    static func queue(_ n: Int, runs: Int, seed: UInt64, done: Bool = false) -> [Job] {
        var d = Dice(s: seed)
        func id() -> UUID { let a = d.next(), b = d.next(); return withUnsafeBytes(of: (a, b)) { UUID(uuid: $0.load(as: uuid_t.self)) } }
        let run = (0..<runs).map { _ in id() }
        return (0..<n).map { i in
            let from = Int.random(in: 0..<max(1, n / 2), using: &d)
            func place(_ k: Int) -> Place { k % 11 == 0 ? .file(bookmark: Data(), path: "/App\(i % 2)/AMSVideoCompress/Shared/\(k)/a.mov") : k % 3 == 0 ? .photos(id: "\(k)") : file("\(k)") }
            var clips = [Clip(id: "\(from)", place: place(from))]
            if i % 17 == 0 { clips.append(Clip(id: "x", place: place(from + 1))) }
            var j = Job(id: id(), run: run[i % runs], clips: clips, name: "Boat \(i)", tags: [], choice: SizeChoice.allCases[i % 9], limitMB: 500, oldBytes: 900, planBytes: 100)
            j.state = done || Int.random(in: 0..<8, using: &d) > 0 ? .done : [.waiting, .failed, .skipped, .running].randomElement(using: &d)!
            if j.state == .done, done || i % 23 != 0 { j.made = file("new \(i)") }
            j.asked = Int.random(in: 0...2, using: &d); if done { j.asked = 2 }
            if !done { if i % 13 == 0 { j.askAt = Date(timeIntervalSince1970: i % 2 == 0 ? 0 : 4e9) }; if i % 19 == 0 { j.test = true }; if i % 7 == 0 { j.origin = run.randomElement(using: &d) }; if i % 29 == 0 { j.oldGone = [clips[0].place] } }
            return j
        }
    }
    func testAQueueOf500Jobs() {
        let one = Self.queue(500, runs: 1, seed: 1, done: true), many = Self.queue(500, runs: 500, seed: 2, done: true), now = Date()
        for (what, q) in [("one run", one), ("500 runs", many)] {
            XCTAssertGreaterThan(time("cards of the queue, \(what)", under: 1) { Queue.groups(q) }.count, 100)
            XCTAssertGreaterThan(time("old videos that may go, \(what)", under: 0.3) { Queue.removable(q, all: q) }.count, 100)
            time("copies nobody needs, \(what)", under: 1) { Queue.spentCopies(q, left: q) }
            XCTAssertTrue(time("run to ask, \(what)", under: 1) { Queue.runToAsk(q, now: now) }.isEmpty)
            time("parked runs, \(what)", under: 1) { Queue.parked(q, now: now) }
            time("rename one, \(what)", under: 1) { Queue.rename(q, q[250].id, to: "Sail", tags: [], saving: [], word: \.rawValue).changed }
            time("drag one, \(what)", under: 1) { Queue.move(q, q[400].id, onto: q[3].id) }
            var bad = q; for i in bad.indices { bad[i].state = .failed }
            XCTAssertEqual(time("try all again, \(what)", under: 1) { Queue.retry(bad, run: UUID()) }.count, 500)
        }
    }
    func testAHistoryOf400Runs() {
        let l = Self.videos
        let past = (0..<400).map { r in Past(id: UUID(), day: Self.day0.addingTimeInterval(Double(400 - r) * 400_000), videos: (0..<8).map { i in
            let v = l[r * 8 + i]; return PastVideo(id: UUID(), name: v.name, word: "iphone", oldBytes: 900, newBytes: 100, made: Self.file("new \(v.name)"), olds: [Self.file(v.name)]) }) }
        XCTAssertGreaterThan(time("history by month, with its sums", under: 1) { History.months(past).filter { $0.saved > 0 } }.count, 50)
        var j = Self.queue(1, runs: 1, seed: 3, done: true)[0]; j.fast = 2
        XCTAssertEqual(time("one more in the history", under: 1) { History.note(past, j, day: Date()) }.count, 400)
        let gone = l.prefix(3_200).map { Self.file($0.name) }
        let after = time("3 200 old videos removed", under: 2) { History.removed(past, gone, day: Date()) }
        XCTAssertTrue(after.allSatisfy { $0.videos.allSatisfy { $0.oldRemoved != nil } })
        XCTAssertEqual(time("and put back", under: 2) { History.back(after, gone) }, past)
        let out = l.enumerated().map { Gone(name: $1.name, from: "Photos", bytes: 5, day: Date().addingTimeInterval(Double(-$0)), how: .trash) }
        XCTAssertEqual(time("removed old videos, trimmed", under: 2) { After.trim(out) }.count, After.goneKept)
    }

    // MARK: The faster rules say the same as the slow ones they replaced (0.9)

    func testTheFasterQueueRulesSayTheSame() {
        var found = 0
        for seed in 0..<60 as Range<UInt64> {
            let q = Self.queue(120, runs: Int(seed % 40) + 1, seed: 100 + seed), now = Date()
            XCTAssertEqual(Queue.runToAsk(q, now: now), Slow.runToAsk(q, now: now)); XCTAssertEqual(Queue.parked(q, now: now), Slow.parked(q, now: now))
            for r in Set(q.map(\.run)).prefix(6) {
                let run = q.filter { $0.run == r }, left = q.filter { $0.run != r }, may = Queue.removable(run, all: q), spent = Queue.spentCopies(run, left: left)
                XCTAssertEqual(may, Slow.removable(run, all: q)); XCTAssertEqual(spent, Slow.spentCopies(run, left: left)); found += may.count + spent.count
            }
            XCTAssertEqual(Queue.removable(q, all: q), Slow.removable(q, all: q)); XCTAssertEqual(Queue.spentCopies(q, left: []), Slow.spentCopies(q, left: []))
        }
        XCTAssertGreaterThan(found, 50, "the invented queues must have something to find")
    }
    func testTheFasterFindingRulesSayTheSame() {
        var pairs = 0, copies = 0, d = Dice(s: 77)
        for _ in 0..<60 {
            let all = (0..<300).map { n in Find.Seen(id: "\(n)", date: n % 31 == 0 ? nil : Self.day0.addingTimeInterval(Double.random(in: 0..<12, using: &d)), seconds: (Double.random(in: 0..<20, using: &d) * 5).rounded() / 5, bytes: .random(in: 0..<9, using: &d), ours: .random(using: &d)) }
            let a = Find.haveSmallerCopy(all), b = Find.twins(all.map { ($0.id, $0.bytes, $0.seconds) })
            XCTAssertEqual(a, Slow.haveSmallerCopy(all)); XCTAssertEqual(b, Slow.twins(all.map { ($0.id, $0.bytes, $0.seconds) })); copies += a.count; pairs += b.count
            var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Stockholm")!
            // Names that look like the numbered or dated names of others are given too.
            for base in ["Boat", " BÅT 2 ", "", "Boat 2014-05-13"] {
                let days = (0..<120).map { _ in Int.random(in: 0..<4, using: &d) == 0 ? nil : Self.day0.addingTimeInterval(Double.random(in: 0..<9, using: &d).rounded() * 86_400) }
                for then in NamePattern.Then.allCases { XCTAssertEqual(NamePattern.names(base, days: days, then: then, calendar: cal), then == .day ? Slow.names(base, days: days, calendar: cal) : NamePattern.names(base, days: days, then: .number)) }
            }
            // The same place: by its key, as before.
            let p = all.prefix(60).map { v in Int(v.bytes) % 3 == 0 ? Place.photos(id: "\(v.bytes)") : Place.file(bookmark: Data(v.id.utf8), path: (Int(v.bytes) % 3 == 1 ? "/A\(v.id)/AMSVideoCompress/Shared/" : v.ours ? "" : "/B/") + "\(v.bytes)") }
            for x in p { for y in p { XCTAssertEqual(x == y, x.key == y.key) } }
        }
        XCTAssertGreaterThan(pairs, 50); XCTAssertGreaterThan(copies, 50)
    }
}

/// The rules as they were in 0.8.1, word for word: slow with thousands of videos, kept only to compare with.
private enum Slow {
    static func runToAsk(_ jobs: [Job], now: Date) -> [Job] {
        var seen = Set<UUID>()
        for j in jobs where seen.insert(j.run).inserted {
            let run = jobs.filter { $0.run == j.run }
            let over = run.allSatisfy { [.done, .failed, .skipped].contains($0.state) }
            if over, run.contains(where: { $0.asked < 2 }), !run.contains(where: { ($0.askAt ?? .distantPast) > now }) { return run }
        }
        return []
    }
    static func parked(_ jobs: [Job], now: Date) -> [[Job]] {
        var seen = Set<UUID>(), out: [[Job]] = []
        for j in jobs where seen.insert(j.run).inserted {
            let run = jobs.filter { $0.run == j.run }
            if run.contains(where: { $0.asked < 2 }), run.contains(where: { ($0.askAt ?? .distantPast) > now }) { out.append(run) }
        }
        return out
    }
    static func removable(_ run: [Job], all: [Job]) -> [Place] {
        var out: [Place] = []
        let whole = run.filter { $0.test != true }, runs = Set(whole.map(\.run)), ids = Set(whole.map(\.id))
        for clip in whole.flatMap(\.clips) where !out.contains(clip.place) && !clip.place.isCopy {
            let uses = { (j: Job) in j.clips.contains { $0.place == clip.place } }
            let users = all.filter(uses)
            if users.contains(where: { $0.oldGone?.contains(clip.place) == true }) { continue }
            let mine = whole.filter(uses) + users.filter { !ids.contains($0.id) && $0.test != true && $0.origin.map(runs.contains) == true }
            if !mine.isEmpty, mine.allSatisfy({ $0.state == .done && $0.made != nil }), users.allSatisfy({ [.done, .failed, .skipped].contains($0.state) }) { out.append(clip.place) }
        }
        return out
    }
    static func spentCopies(_ run: [Job], left: [Job]) -> [Place] {
        var out: [Place] = []
        for p in run.flatMap(\.clips).map(\.place) where p.isCopy && !out.contains(p) {
            let uses = { (j: Job) in j.clips.contains { $0.place == p } }
            let mine = run.filter { uses($0) && $0.test != true }
            if !mine.isEmpty, mine.allSatisfy({ $0.state == .done && $0.made != nil }), !left.contains(where: uses) { out.append(p) }
        }
        return out
    }
    static func names(_ base: String, days: [Date?], calendar: Calendar) -> [String] {
        let base = base.trimmingCharacters(in: .whitespaces).isEmpty ? "Video" : base.trimmingCharacters(in: .whitespaces)
        var used = Set<String>(), out: [String] = []
        for d in days {
            var stem = base
            if let d {
                let c = calendar.dateComponents([.year, .month, .day], from: d)
                stem += String(format: " %04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
            }
            let n = Words.freeName(stem) { used.contains($0.lowercased()) }
            used.insert(n.lowercased()); out.append(n)
        }
        return out
    }
    static func twins(_ all: [(id: String, bytes: Int64, seconds: Double)]) -> [[String]] {
        var byWeight: [Int64: [(id: String, seconds: Double)]] = [:]
        for v in all where v.bytes > 0 { byWeight[v.bytes, default: []].append((v.id, v.seconds)) }
        var out: [(Int64, [String])] = []
        for (bytes, l) in byWeight where l.count > 1 {
            var left = l.sorted { $0.seconds < $1.seconds }
            while let first = left.first {
                let same = left.prefix { abs($0.seconds - first.seconds) < 0.5 }
                if same.count > 1 { out.append((bytes, same.map(\.id))) }
                left.removeFirst(same.count)
            }
        }
        return out.sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1[0] < $1.1[0] }.map(\.1)
    }
    static func haveSmallerCopy(_ all: [Find.Seen]) -> [String: [String]] {
        var made: [Int: [Find.Seen]] = [:]
        for v in all where v.ours { if let d = v.date { made[Int(d.timeIntervalSince1970.rounded()), default: []].append(v) } }
        guard !made.isEmpty else { return [:] }
        var out: [String: [String]] = [:]
        for v in all where !v.ours {
            guard let d = v.date else { continue }
            let t = Int(d.timeIntervalSince1970.rounded())
            var near: [Find.Seen] = []
            for s in [t - 1, t, t + 1] { near.append(contentsOf: made[s] ?? []) }
            var copies: [String] = []
            for c in near {
                let sameLength: Bool = abs(c.seconds - v.seconds) < 0.6
                let lighter: Bool = c.bytes < v.bytes
                let apart: TimeInterval = abs((c.date ?? d).timeIntervalSince(d))
                if sameLength && lighter && apart < 1.5 { copies.append(c.id) }
            }
            if !copies.isEmpty { out[v.id] = copies }
        }
        return out
    }
}
