import Foundation

/// 0.8, edits and Mac (his picks 53, 56, 59, 60, 62, 63, 64, 65, 67 of 28 Dec 2026, and three more of 29 Dec:
/// one line for waiting second copies, the history by month, "Ask again" with a choice of when). Rules only, no screens.
public enum Edits {
    /// Time-lapse: the video runs this many times as fast.
    public static let speeds = [2, 4, 8]
    /// The shortest time-lapse worth making, in seconds.
    public static let shortest = 2.0
    /// The speeds that leave at least two seconds of this video.
    public static func speeds(for seconds: Double) -> [Int] { speeds.filter { seconds / Double($0) >= shortest } }

    /// Quarter turns to the right, 0 to 3, from any number of presses (also to the left: -1 is 3).
    public static func turns(_ n: Int) -> Int { ((n % 4) + 4) % 4 }
    /// "turned right", "upside down", "turned left"; "" when it is not turned.
    public static func turnWord(_ quarters: Int?) -> String {
        switch turns(quarters ?? 0) { case 1: "turned right"; case 2: "upside down"; case 3: "turned left"; default: "" }
    }
    /// "4× time-lapse"; "" at normal speed.
    public static func fastWord(_ speed: Int?) -> String { guard let s = speed, s > 1 else { return "" }; return "\(s)× time-lapse" }
    /// What is said after the format of a video that is turned or runs faster: "turned right · 4× time-lapse".
    public static func words(turn: Int?, fast: Int?) -> String { [turnWord(turn), fastWord(fast)].filter { !$0.isEmpty }.joined(separator: " · ") }

    /// The name of a still picture: the video's name and the moment, "Boat still 1-05" (no colon: it is a file name).
    public static func stillName(_ base: String, at seconds: Double) -> String {
        let s = Int(max(seconds, 0).rounded(.down))
        let time = s >= 3600 ? String(format: "%d-%02d-%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d-%02d", s / 60, s % 60)
        return Words.fileName("\(base) still \(time)")
    }
    /// The two numbers of a place as cameras write it into a video ("+41.9028+012.4964/", "+39.0968-120.0324+1900/"); nil when it is no place.
    public static func coordinate(_ iso: String?) -> (lat: Double, lon: Double)? {
        guard let iso else { return nil }
        var out: [Double] = [], now = ""
        for c in iso {
            if c == "+" || c == "-" { if let d = Double(now) { out.append(d) }; now = String(c) }
            else if c.isNumber || c == "." { now.append(c) }
            else { if let d = Double(now) { out.append(d) }; now = "" }
        }
        if let d = Double(now) { out.append(d) }
        guard out.count >= 2, abs(out[0]) <= 90, abs(out[1]) <= 180 else { return nil }
        return (out[0], out[1])
    }
}

public extension VideoFacts {
    /// A time-lapse of this video: as many times shorter, and without sound.
    func fast(_ speed: Int?) -> VideoFacts {
        guard let s = speed, s > 1, seconds > 0 else { return self }
        var f = self
        f.seconds = seconds / Double(s); f.bytes = max(1, bytes / Int64(s)); f.hasSound = false
        return f
    }
}

// MARK: The history by month (his pick B of 29 Dec 2026)

/// The runs of one month, newest first, with what they add up to.
public struct PastMonth: Identifiable, Equatable, Sendable {
    /// The first moment of the month.
    public var id: Date
    public var runs: [Past]
    /// New videos made in the month (the same count as the sum at the top of the page).
    public var videos: Int { runs.reduce(0) { $0 + $1.videos.count } }
    /// How much lighter the new videos are than the old ones they were made from. A test minute is not counted.
    public var saved: Int64 { runs.reduce(0) { $0 + max(0, $1.oldBytes - $1.newBytes) } }
}

public extension History {
    /// The runs under their months, newest month first; the order of the runs is kept.
    static func months(_ list: [Past], calendar: Calendar = .current) -> [PastMonth] {
        var out: [PastMonth] = []
        for r in list {
            let start = calendar.date(from: calendar.dateComponents([.year, .month], from: r.day)) ?? r.day
            if let i = out.firstIndex(where: { $0.id == start }) { out[i].runs.append(r) } else { out.append(PastMonth(id: start, runs: [r])) }
        }
        return out.sorted { $0.id > $1.id }
    }
    /// "December 2026 · 14 new videos · 2.1 GB saved"; without the last part when nothing got lighter.
    static func heading(_ m: PastMonth, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let f = DateFormatter(); f.calendar = calendar; f.locale = locale; f.timeZone = calendar.timeZone; f.setLocalizedDateFormatFromTemplate("MMMMyyyy")
        var parts = [f.string(from: m.id), "\(m.videos) new \(m.videos == 1 ? "video" : "videos")"]
        if m.saved > 0 { parts.append("\(Words.size(m.saved)) saved") }
        return parts.joined(separator: " · ")
    }
}

// MARK: "Ask again" with a choice of when (his pick C of 29 Dec 2026)

public extension After {
    /// When the question about the old videos comes back.
    enum Later: String, CaseIterable, Sendable, Identifiable {
        case tomorrow, week, month
        public var id: String { rawValue }
        /// The word on its button.
        public var word: String { switch self { case .tomorrow: "Tomorrow"; case .week: "In a week"; case .month: "In a month" } }
        /// How the notice says when the videos were made, on the day the question comes back.
        public var ago: String { switch self { case .tomorrow: "yesterday"; case .week: "a week ago"; case .month: "a month ago" } }
    }
    /// The moment the question comes back: the same time of day, a day, a week or a calendar month later.
    static func day(_ l: Later, from now: Date, calendar: Calendar = .current) -> Date {
        switch l {
        case .tomorrow: calendar.date(byAdding: .day, value: 1, to: now) ?? now.addingTimeInterval(86_400)
        case .week: calendar.date(byAdding: .day, value: laterDays, to: now) ?? now.addingTimeInterval(Double(laterDays) * 86_400)
        case .month: calendar.date(byAdding: .month, value: 1, to: now) ?? now.addingTimeInterval(30 * 86_400)
        }
    }

    // MARK: Second copies that wait for their disk (his pick A of 29 Dec 2026)

    /// The one line at the top of the queue while the place for second copies is away:
    /// "Second copy: 3 waiting · connect “Backup”" for a disk, "… · “Backup” is not there" for a folder.
    static func secondWaits(_ n: Int, name: String, disk: Bool) -> String {
        "Second copy: \(n) waiting · " + (disk ? "connect “\(name)”" : "“\(name)” is not there")
    }
}

// MARK: The app's line in the Finder comment (his pick 65)

public extension Words {
    /// "AMS Video Compress: iPhone · 412 MB → 96 MB · 29 Dec 2026": what the Finder shows as the comment of a new file.
    static func comment(_ size: String, old: Int64, new: Int64, day: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let f = DateFormatter(); f.calendar = calendar; f.locale = locale; f.timeZone = calendar.timeZone; f.setLocalizedDateFormatFromTemplate("dMMMyyyy")
        let sizes = old > 0 && new > 0 ? "\(Words.size(old)) → \(Words.size(new))" : Words.size(max(old, new))
        return "AMS Video Compress: \(size) · \(sizes) · \(f.string(from: day))"
    }
}
