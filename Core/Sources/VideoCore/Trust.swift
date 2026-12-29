import Foundation

/// 0.6, queue and trust (his picks 32, 33, 38, 39, 40, 72, 73, 74, 75 of 28 Dec 2026). Rules only, no screens.

/// What a new video kept of its old one, read from the two videos themselves after it was made.
public struct Kept: Codable, Sendable, Equatable {
    /// The day and time, and the place. nil = the old video had none, so there was nothing to keep.
    public var date: Bool?, place: Bool?
    public var length: Bool
    /// How much of the old picture's fine detail the new one still shows, both looked at in the same small size:
    /// 1 = all of it. nil = not measured (a joined video).
    public var detail: Double?
    public init(date: Bool? = nil, place: Bool? = nil, length: Bool = true, detail: Double? = nil) { self.date = date; self.place = place; self.length = length; self.detail = detail }
    /// Something the old video had is missing in the new one.
    public var lost: Bool { date == false || place == false || !length }
    /// The new one looks clearly less sharp than the old one.
    public var worse: Bool { (detail ?? 1) < Trust.worseBelow }
}

public enum Trust {
    /// Below this share of the old picture's detail the app warns. Measured 29 Dec 2026 on nine invented clips: every size
    /// the app makes kept 0.72 to 1.0 of it (pictures full of grain the least); pure noise made into the smallest size fell
    /// well under the limit. So the warning is rare: it means the picture was really smeared.
    public static let worseBelow = 0.55
    /// The battery level at which the queue waits for the charger.
    public static let lowBattery = 0.20
    /// How long a test piece is, and how long a video must be for one to make sense.
    public static let testSeconds = 60.0, testFrom = 90.0
    /// How long the app keeps old files before they go to the Trash (Mac).
    public static let keepDays = 30

    /// Waiting for the charger ends: the charger is in, there is no battery, or the level is well over the limit again
    /// (it was charged while the app slept). Ten points over, so a level that creeps up by one does not start and stop the queue.
    public static func mayGoOn(level: Double?, plugged: Bool) -> Bool {
        guard let level, !plugged else { return true }
        return (level * 100).rounded() >= ((lowBattery + 0.10) * 100).rounded()
    }
    /// The queue waits: there is a battery, the charger is not in, and the level is at or under the limit.
    public static func mustWait(level: Double?, plugged: Bool) -> Bool {
        guard let level, !plugged else { return false }
        // In whole percents: an iPhone gives the level as a short number, where 20 % is a hair over 0.20.
        return (level * 100).rounded() <= (lowBattery * 100).rounded()
    }

    /// 0.9, "Pause when hot" (his pick 4 of 29 Dec 2026). The device says how hot it is in four steps:
    /// 0 normal, 1 warm, 2 hot, 3 very hot. From "hot" on the queue waits; back at "warm" or cooler it goes on.
    /// (At "hot" the system already slows everything down, so making videos gains little and heats more.)
    public static let hotFrom = 2
    public static func tooHot(_ heat: Int) -> Bool { heat >= hotFrom }
    /// The word for a heat step on the waiting card.
    public static func heatWord(_ heat: Int) -> String { heat >= 3 ? "very hot" : heat == 2 ? "hot" : heat == 1 ? "warm" : "cool" }

    /// 0.9, his pick 5: may a new video of this weight land on this disk? `free` = the room on it, `biggest` = the
    /// biggest file its format takes (an old-style disk: 4 GB less one byte); nil = not known, which never refuses.
    /// The same 50 MB of air as the second copy asks for.
    public enum Landing: Equatable, Sendable { case fine, full, tooBigForDisk }
    public static let landingAir: Int64 = 50_000_000
    public static func landing(bytes: Int64, free: Int64?, biggest: Int64?) -> Landing {
        if let biggest, biggest > 0, bytes > biggest { return .tooBigForDisk }
        if let free, free > 0, free < bytes + landingAir { return .full }
        return .fine
    }

    /// The line under a finished video: "Date, place and length kept"; what the old one never had is said, what was lost comes first.
    public static func line(_ k: Kept) -> String {
        var kept: [String] = [], lost: [String] = [], none: [String] = []
        func sort(_ x: Bool?, _ w: String) { if x == true { kept.append(w) } else if x == false { lost.append(w) } else { none.append(w) } }
        sort(k.date, "date"); sort(k.place, "place"); sort(k.length, "length")
        func list(_ l: [String]) -> String { l.count < 2 ? l.joined() : l.dropLast().joined(separator: ", ") + " and " + l[l.count - 1] }
        func capital(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
        var parts: [String] = []
        if !lost.isEmpty { parts.append(capital(list(lost)) + " not kept") }
        if !kept.isEmpty { parts.append((parts.isEmpty ? capital(list(kept)) : list(kept)) + " kept") }
        if !none.isEmpty { parts.append("the old one has no " + none.joined(separator: " or ")) }
        return parts.joined(separator: " · ")
    }

    /// The minute a test piece takes: from the middle of the kept part. nil when the video is too short for a test.
    public static func testPiece(from: Double, to: Double) -> (from: Double, to: Double)? {
        guard to - from >= testFrom else { return nil }
        let start = from + ((to - from) - testSeconds) / 2
        return (start, start + testSeconds)
    }

    /// How long the queue still needs, in seconds; nil while that cannot be said honestly.
    /// `running`: for each video being made its length, how far it is (0…1) and how long it has really been worked on.
    /// `waiting`: the lengths of those that wait. `pace`: seconds of work for one second of video, from the videos finished before.
    /// `lanes`: how many are made at once.
    public static func timeLeft(running: [(seconds: Double, part: Double, worked: Double)], waiting: [Double], pace: Double?, lanes: Int) -> Double? {
        var left: [Double] = [], paces: [Double] = []
        for r in running {
            guard r.seconds > 0 else { return nil }
            if r.part >= 0.03, r.worked >= 3 {
                // From what this very video did so far.
                left.append(r.worked * (1 - min(r.part, 1)) / r.part); paces.append(r.worked / (r.part * r.seconds))
            } else if let pace { left.append(r.seconds * (1 - min(max(r.part, 0), 1)) * pace) }
            else { return nil }
        }
        var sum = left.reduce(0, +)
        if !waiting.isEmpty {
            guard waiting.allSatisfy({ $0 > 0 }) else { return nil }
            // The videos running now tell best how fast this run is; else the ones before.
            guard let p = paces.isEmpty ? pace : paces.reduce(0, +) / Double(paces.count) else { return nil }
            sum += waiting.reduce(0, +) * p
        }
        guard !left.isEmpty || !waiting.isEmpty else { return nil }
        return max(left.max() ?? 0, sum / Double(max(lanes, 1)))
    }
}

public extension Words {
    /// "less than a minute left", "about 4 min left", "about 1 h 20 min left".
    static func left(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 50 else { return "less than a minute left" }
        let m = Int((seconds / 60).rounded(.up))
        if m < 90 { return "about \(m) min left" }
        let five = Int((Double(m) / 5).rounded()) * 5
        return five % 60 == 0 ? "about \(five / 60) h left" : "about \(five / 60) h \(five % 60) min left"
    }
    /// "29 days", "1 day", "today": how long an old file is still kept.
    static func daysLeft(since day: Date, now: Date = Date()) -> String {
        let d = Trust.keepDays - Int(now.timeIntervalSince(day) / 86_400)
        return d <= 0 ? "today" : d == 1 ? "1 day" : "\(d) days"
    }
}

public extension Find {
    /// One of the same video twice.
    struct Twin: Sendable {
        public let id: String, isPhoto: Bool, path: String?
        public init(id: String, isPhoto: Bool, path: String?) { self.id = id; self.isPhoto = isPhoto; self.path = path }
    }
    /// Which of the same video twice is the one to keep, best first: the one in Photos; then a file;
    /// a file in Downloads or from WhatsApp last, since that is where forgotten copies lie. Among equals the shorter path.
    static func keepOrder(_ group: [Twin]) -> [String] {
        func rank(_ t: Twin) -> Int {
            if t.isPhoto { return 0 }
            let p = fold(t.path ?? "")
            return p.contains("/downloads/") || p.contains("whatsapp") ? 2 : 1
        }
        return group.sorted { a, b in
            let x = rank(a), y = rank(b)
            if x != y { return x < y }
            let l = (a.path ?? "").count, m = (b.path ?? "").count
            return l != m ? l < m : a.id < b.id
        }.map(\.id)
    }
}
