import Foundation

/// 0.7, after the run (his picks 14, 15, 16, 42, 43, 44, 45, 46, 47, 49, 50 of 28 Dec 2026). Rules only, no screens.
public enum After {
    /// "Ask again in a week": how many days the question about the old videos waits.
    public static let laterDays = 7
    /// How long Photos keeps a removed video in Recently Deleted.
    public static let photosDays = 30
    /// The history holds this many runs, the list of removed old videos this many.
    public static let runsKept = 400, goneKept = 400
}

// MARK: One name for a whole run (45)

public enum NamePattern {
    /// What follows the name: a number in the order of the videos, or the day each video was made.
    public enum Then: String, Codable, Sendable, CaseIterable { case number, day }

    /// The names for the videos of a run, in the order given (oldest first): "Boat 1", "Boat 2" (with ten or more: "Boat 01"),
    /// or "Boat 2026-08-12" (the day sorts in every list). Two videos of the same day: the second is "Boat 2026-08-12 2".
    /// A video without a date gets the name alone, numbered the same way. No name twice.
    public static func names(_ base: String, days: [Date?], then: Then, calendar: Calendar = .current) -> [String] {
        let base = base.trimmingCharacters(in: .whitespaces).isEmpty ? "Video" : base.trimmingCharacters(in: .whitespaces)
        switch then {
        case .number:
            let width = String(days.count).count
            return days.indices.map { "\(base) " + String(format: "%0\(width)d", $0 + 1) }
        case .day:
            // `next`: the number to try next for a name that was given before (0.9). Counting up from 2 again for every video
            // took almost a minute when 20 000 videos were made on one day.
            var used = Set<String>(), out: [String] = [], next: [String: Int] = [:]
            for d in days {
                var stem = base
                if let d {
                    let c = calendar.dateComponents([.year, .month, .day], from: d)
                    stem += String(format: " %04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
                }
                var n = stem, k = next[stem] ?? 1
                while used.contains(n.lowercased()) { k += 1; n = "\(stem) \(k)" }
                next[stem] = k
                used.insert(n.lowercased()); out.append(n)
            }
            return out
        }
    }
}

// MARK: History of runs (42)

/// One new video of a past run.
public struct PastVideo: Codable, Sendable, Identifiable, Equatable {
    /// The job it was.
    public var id: UUID
    public var name: String
    /// The size word ("iPhone").
    public var word: String
    public var oldBytes: Int64, newBytes: Int64
    /// Where the new video was saved.
    public var made: Place?
    /// The old videos it was made from.
    public var olds: [Place]
    /// When its old videos were removed through the app; nil = they were kept.
    public var oldRemoved: Date?
    /// The path of its second copy (49).
    public var second: String?
    /// A test minute.
    public var test: Bool?
    public init(id: UUID, name: String, word: String, oldBytes: Int64, newBytes: Int64, made: Place?, olds: [Place], oldRemoved: Date? = nil, second: String? = nil, test: Bool? = nil) {
        self.id = id; self.name = name; self.word = word; self.oldBytes = oldBytes; self.newBytes = newBytes; self.made = made; self.olds = olds
        self.oldRemoved = oldRemoved; self.second = second; self.test = test
    }
}

/// One run of the queue: everything that was added together, with the sizes of it that were tried again.
public struct Past: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var day: Date
    public var videos: [PastVideo]
    public init(id: UUID, day: Date, videos: [PastVideo]) { self.id = id; self.day = day; self.videos = videos }
    /// What the old videos weighed: each old video once, also when two sizes were made of it. A test minute is not counted.
    public var oldBytes: Int64 {
        var seen = Set<[String]>(), sum: Int64 = 0
        for v in videos where v.test != true { if seen.insert(v.olds.map(\.key)).inserted { sum += v.oldBytes } }
        return sum
    }
    public var newBytes: Int64 { videos.filter { $0.test != true }.reduce(0) { $0 + $1.newBytes } }
    /// How many old videos were made smaller.
    public var olds: Int { Set(videos.filter { $0.test != true }.map { $0.olds.map(\.key) }).count }
}

public enum History {
    /// A finished and saved video is written down, or brought up to date (a new name, another place, a second copy).
    /// Newest run first. Nothing is written for a video that was not made.
    public static func note(_ list: [Past], _ j: Job, day: Date) -> [Past] {
        guard j.state == .done, let made = j.made else { return list }
        var list = list
        let was = list.lazy.flatMap(\.videos).first { $0.id == j.id }
        // (0.8: a time-lapse counts with its share of the old weight, as a cut video does: its old video stays, so the
        // month's "saved" must not count the whole of it.)
        let v = PastVideo(id: j.id, name: j.name, word: j.choice.rawValue, oldBytes: j.oldBytes / Int64(max(1, j.fast ?? 1)), newBytes: j.newBytes, made: made, olds: j.clips.map(\.place),
                          oldRemoved: was?.oldRemoved, second: j.second ?? was?.second, test: j.test)
        if let r = list.firstIndex(where: { $0.videos.contains { $0.id == j.id } }) {
            if let i = list[r].videos.firstIndex(where: { $0.id == j.id }) { list[r].videos[i] = v }
        } else if let r = list.firstIndex(where: { $0.id == j.family }) { list[r].videos.append(v) }
        else { list.insert(Past(id: j.family, day: day, videos: [v]), at: 0) }
        return Array(list.prefix(After.runsKept))
    }
    /// An old video came back (Mac: "Put back"): the new videos made from it say "kept" again.
    public static func back(_ list: [Past], _ back: [Place]) -> [Past] {
        let keys = Set(back.map(\.key))
        return list.map { r in var r = r; for i in r.videos.indices where r.videos[i].olds.contains(where: { keys.contains($0.key) }) { r.videos[i].oldRemoved = nil }; return r }
    }
    /// Old videos were removed through the app: every new video made from one of them says so.
    public static func removed(_ list: [Past], _ gone: [Place], day: Date) -> [Past] {
        let keys = Set(gone.map(\.key))
        guard !keys.isEmpty else { return list }
        return list.map { r in
            var r = r
            for i in r.videos.indices where r.videos[i].oldRemoved == nil && r.videos[i].test != true && r.videos[i].olds.contains(where: { keys.contains($0.key) }) { r.videos[i].oldRemoved = day }
            return r
        }
    }
}

// MARK: Ask again in a week (47)

public extension Queue {
    /// The runs whose question about the old videos waits for its day, oldest first.
    static func parked(_ jobs: [Job], now: Date) -> [[Job]] {
        runs(jobs).filter { run in run.contains { $0.asked < 2 } && run.contains { ($0.askAt ?? .distantPast) > now } }
    }
    /// "Ask again in a week": the run's question waits until `day`. Only a run whose videos are all finished can wait.
    static func later(_ jobs: [Job], run: UUID, until day: Date) -> [Job] {
        guard jobs.filter({ $0.run == run }).allSatisfy({ [.done, .failed, .skipped].contains($0.state) }) else { return jobs }
        return jobs.map { j in var j = j; if j.run == run { j.askAt = day; j.asked = max(j.asked, 1) }; return j }
    }
}

// MARK: Removed old videos, and how to get them back (50)

/// One old video that was removed through the app, and where it went.
public struct Gone: Codable, Sendable, Identifiable, Equatable {
    public enum How: String, Codable, Sendable { case photos, trash }
    public var id: UUID
    public var name: String
    /// Where it was: "Photos", or its folder.
    public var from: String
    public var bytes: Int64
    public var day: Date
    public var how: How
    public init(id: UUID = UUID(), name: String, from: String, bytes: Int64, day: Date, how: How) { self.id = id; self.name = name; self.from = from; self.bytes = bytes; self.day = day; self.how = how }
}

public extension After {
    /// Photos still has it in Recently Deleted. (What lies in the Trash stays until the Trash is emptied.)
    static func inPhotos(_ g: Gone, now: Date = Date()) -> Bool { g.how == .photos && daysLeft(g, now: now) > 0 }
    static func daysLeft(_ g: Gone, now: Date = Date()) -> Int { photosDays - Int(max(0, now.timeIntervalSince(g.day)) / 86_400) }
    /// Where a removed old video is now, in a few words.
    static func line(_ g: Gone, now: Date = Date()) -> String {
        switch g.how {
        case .trash: return "In the Trash, until it is emptied"
        case .photos:
            let d = daysLeft(g, now: now)
            return d <= 0 ? "The \(photosDays) days are over: Photos has let it go" : d == 1 ? "In Recently Deleted for 1 more day" : "In Recently Deleted for \(d) more days"
        }
    }
    /// Newest first; a Photos video that Photos let go two months ago leaves the list, and so does what is over the limit.
    static func trim(_ l: [Gone], now: Date = Date()) -> [Gone] {
        Array(l.filter { $0.how == .trash ? now.timeIntervalSince($0.day) < 180 * 86_400 : now.timeIntervalSince($0.day) < Double(photosDays + 60) * 86_400 }.sorted { $0.day > $1.day }.prefix(goneKept))
    }
}
