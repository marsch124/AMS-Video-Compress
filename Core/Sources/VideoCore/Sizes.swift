import Foundation

/// The nine choices, the heaviest first. `under` keeps each video below a number of megabytes the user sets.
/// Keep everything, Action and drone, Light Full HD and Send came with 0.4 (his picks 28 Dec 2026).
public enum SizeChoice: String, Codable, CaseIterable, Sendable, Identifiable, Hashable {
    case keep, action, best, ipad, iphone, light, memory, send, under
    public var id: String { rawValue }

    /// The longest allowed short side of the picture (a 4K video is 2160). Keep everything never makes the picture smaller.
    var maxShortSide: Double {
        switch self {
        case .keep: 100_000
        case .action, .best, .under: 2160
        case .ipad: 1440
        case .iphone, .light: 1080
        case .memory: 720
        case .send: 540
        }
    }
    /// The choice that really decides the data rate for a picture of this size: the smallest of Best, iPad and iPhone it fits in.
    /// Light Full HD on a picture that is no bigger than Memory's is Memory: it must never come out lighter than Memory.
    func tier(side: Double) -> SizeChoice {
        if self == .light { return side <= SizeChoice.memory.maxShortSide ? .memory : .light }
        guard [.best, .ipad, .iphone].contains(self) else { return self }
        return side <= SizeChoice.iphone.maxShortSide ? .iphone : side <= SizeChoice.ipad.maxShortSide ? .ipad : .best
    }
    /// Bits per second for a full-size picture at 30 pictures a second (measured 28 Dec 2026: 116, 61, 38 and 15 MB a minute;
    /// the four of 0.4 are set between and around them: 211, 151, 23 and 9 MB a minute).
    var fullRate: Double {
        switch self {
        case .keep: 28_000_000
        case .action: 20_000_000
        case .best, .under: 15_000_000
        case .ipad: 8_000_000
        case .iphone: 5_000_000
        case .light: 3_000_000
        case .memory: 2_000_000
        case .send: 1_000_000
        }
    }
    /// The short side `fullRate` is meant for.
    var fullSide: Double { self == .keep ? 2160 : maxShortSide }
}

/// What the rules need to know about a video.
public struct VideoFacts: Codable, Sendable, Equatable {
    public var width: Double
    public var height: Double
    public var fps: Double
    public var seconds: Double
    public var bytes: Int64
    public var hasSound: Bool
    /// How the picture is packed ("H.264") and in what kind of file ("MOV"); nil while not known.
    public var codec: String?
    public var wrap: String?
    public init(width: Double, height: Double, fps: Double, seconds: Double, bytes: Int64, hasSound: Bool = true, codec: String? = nil, wrap: String? = nil) {
        self.codec = codec; self.wrap = wrap
        self.width = width; self.height = height; self.fps = fps; self.seconds = seconds; self.bytes = bytes; self.hasSound = hasSound
    }
    /// The size of the part that is kept when the ends are cut.
    public func cut(to kept: Double) -> VideoFacts {
        guard seconds > 0, kept > 0, kept < seconds else { return self }
        var f = self
        f.bytes = Int64(Double(bytes) * kept / seconds); f.seconds = kept
        return f
    }
}

public enum Refusal: String, Codable, Sendable, Equatable {
    /// The copy would hardly be smaller: at least 10 % must be won.
    case alreadySmall
    /// The limit is too low for the length of the video: the picture would fall apart.
    case limitTooLow
    case unreadable
}

public struct Plan: Codable, Sendable, Equatable {
    public var width: Int
    public var height: Int
    public var videoRate: Int
    public var soundRate: Int
    public var bytes: Int64
    /// "30 pictures a second": only every second (third, fourth) picture is kept. nil = all of them.
    public var every: Int? = nil
}

public enum Rules {
    public static let soundRate = 160_000.0
    /// The poorest picture that is still worth keeping: bits per second at 480 lines.
    static let floorRate = 350_000.0

    /// How many pictures of a fast video make one that is kept: 60 a second → every 2nd (30), 50 → every 2nd (25), 120 → every 4th.
    /// From 45 a second on: a video of 40 would fall to 20, which is too few.
    public static func every(fps: Double) -> Int { fps >= 45 && fps.isFinite ? max(2, Int((fps / 30).rounded())) : 1 }

    public static func plan(_ v: VideoFacts, _ choice: SizeChoice, limitMB: Double = 500, mustBeSmaller: Bool = true, thirty: Bool = false) -> Result<Plan, PlanError> {
        guard v.width > 0, v.height > 0, v.seconds > 0, v.bytes > 0, v.width.isFinite, v.height.isFinite, v.seconds.isFinite else { return .failure(PlanError(.unreadable)) }
        // With "30 pictures a second" a fast video is counted, and made, as a normal one.
        let every = thirty ? Rules.every(fps: v.fps) : 1
        var v = v; if every > 1 { v.fps /= Double(every) }
        let sound = v.hasSound ? soundRate : 0
        var side = min(min(v.width, v.height), choice.maxShortSide)
        var rate: Double
        if choice == .under {
            // 4 % is kept back, so the file really ends below the limit.
            let limit = max(limitMB, 0.01) * 1_000_000 * 0.96
            rate = limit * 8 / v.seconds - sound
            guard rate >= floorRate else { return .failure(PlanError(.limitTooLow)) }
            // The biggest picture the rate can carry.
            let wanted: Double = rate >= 9_000_000 ? 2160 : rate >= 5_500_000 ? 1440 : rate >= 2_500_000 ? 1080 : rate >= 1_000_000 ? 720 : 480
            side = min(side, wanted)
            rate = min(rate, normalRate(v, side: side, full: SizeChoice.best.fullRate, fullSide: 2160))
        } else {
            // Best, iPad and iPhone differ only in how big the picture may be. Where they give the same picture
            // (a Full HD video in all three), they give exactly the same video, and the screen says so.
            let by = choice.tier(side: side)
            rate = normalRate(v, side: side, full: by.fullRate, fullSide: by.fullSide)
            // Light Full HD never comes out lighter than Memory (a picture of 800 lines would, by the curve alone).
            if by == .light { rate = max(rate, normalRate(v, side: min(side, SizeChoice.memory.maxShortSide), full: SizeChoice.memory.fullRate, fullSide: SizeChoice.memory.fullSide)) }
        }
        let scale = side / min(v.width, v.height)
        // Cut or joined videos are made even when nothing is won, but never heavier than they were.
        if !mustBeSmaller { rate = min(rate, max(Double(v.bytes) * 8 / v.seconds - sound, 250_000)) }
        let bytes = Int64((rate + sound) * v.seconds / 8)
        guard !mustBeSmaller || Double(bytes) <= Double(v.bytes) * 0.9 else { return .failure(PlanError(.alreadySmall)) }
        return .success(Plan(width: even(v.width * scale), height: even(v.height * scale), videoRate: Int(rate), soundRate: Int(sound), bytes: bytes, every: every > 1 ? every : nil))
    }

    /// The size the app marks "Recommended" for these videos: the one that keeps every picture as big as it is.
    /// When that wins less than a third of the whole selection, the next lighter one that does (Light Full HD, then Memory);
    /// Send and Under are never recommended. When none wins a third, the one that keeps the picture. nil when nothing can be made smaller.
    /// A video a size cannot make smaller counts with its old weight: it would stay as it is.
    public static func recommended<V>(_ videos: [V], old: (V) -> Int64, plan: (V, SizeChoice) -> Result<Plan, PlanError>) -> SizeChoice? {
        guard !videos.isEmpty else { return nil }
        func same(_ a: SizeChoice, _ b: SizeChoice) -> Bool { videos.allSatisfy { plan($0, a) == plan($0, b) } }
        // Best, iPad and iPhone keep the picture; where they give the same video, the smallest of them carries the mark.
        let keeps: SizeChoice = [.iphone, .ipad].first { same($0, .best) } ?? .best
        let order: [SizeChoice] = [keeps] + (same(.light, .memory) ? [] : [.light]) + [.memory]
        let all = videos.reduce(Int64(0)) { $0 + old($1) }
        let made: [(SizeChoice, Int64)] = order.compactMap { c in
            var new: Int64 = 0, any = false
            for v in videos { if case .success(let x) = plan(v, c) { new += x.bytes; any = true } else { new += old(v) } }
            return any ? (c, new) : nil
        }
        return (made.first { Double($0.1) <= Double(all) * 0.67 } ?? made.first)?.0
    }
    public static func recommended(_ videos: [VideoFacts], thirty: Bool = false) -> SizeChoice? {
        recommended(videos, old: { $0.bytes }) { plan($0, $1, thirty: thirty) }
    }

    /// A smaller picture needs less (a little more than its share of points); more than 30 pictures a second need more.
    static func normalRate(_ v: VideoFacts, side: Double, full: Double, fullSide: Double) -> Double {
        let wide = max(v.width, v.height) / min(v.width, v.height)
        let points = side * side * wide / (fullSide * fullSide * 16 / 9)
        let speed = v.fps > 35 ? min(pow(v.fps / 30, 0.45), 1.9) : 1
        return max(full * pow(points, 0.8) * speed, 250_000)
    }
    public static func evenSide(_ x: Double) -> Int { even(x) }
    static func even(_ x: Double) -> Int { max(2, Int((x / 2).rounded()) * 2) }

    /// "Old and big": older than a year and more than 500 MB.
    public static func isOldAndBig(date: Date?, bytes: Int64, now: Date = Date()) -> Bool {
        guard let date, let year = Calendar.current.date(byAdding: .year, value: -1, to: now) else { return false }
        return date < year && bytes > 500_000_000
    }
}

public struct PlanError: Error, Equatable, Sendable {
    public let why: Refusal
    public init(_ why: Refusal) { self.why = why }
}

public enum Words {
    /// "2.4 GB", "495 MB", "0.4 MB": decimal, as Photos and the Finder count.
    public static func size(_ bytes: Int64) -> String {
        let mb = Double(max(bytes, 0)) / 1_000_000
        // 0.9: a very big library adds up to terabytes ("14.2 TB", not "14244 GB").
        if mb >= 999_500 { return String(format: "%.1f TB", mb / 1_000_000) }
        if mb >= 99_950 { return String(format: "%.0f GB", mb / 1000) }
        if mb >= 999.5 { return String(format: "%.1f GB", mb / 1000) }
        if mb >= 9.95 || mb == 0 { return String(format: "%.0f MB", mb) }
        return String(format: "%.1f MB", max(mb, 0.1))
    }
    public static func time(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let s = Int(max(seconds, 0).rounded())
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
    /// "4K", "Full HD": by the shorter side, so an upright video has the same word. In between: the figure itself.
    public static func picture(_ width: Double, _ height: Double) -> String {
        let s = Int(min(width, height).rounded())
        switch s {
        case ..<1: return ""
        case 4320...: return "8K"
        case 2000..<4320: return "4K"
        case 1080: return "Full HD"
        case 720: return "HD"
        default: return "\(s)p"
        }
    }
    /// "4K · H.264 · MOV"; what is not known is left out.
    public static func format(_ f: VideoFacts, codec: String? = nil) -> String { [picture(f.width, f.height), codec ?? f.codec ?? "", f.wrap ?? ""].filter { !$0.isEmpty }.joined(separator: " · ") }
    /// What every new video is.
    public static func newFormat(_ p: Plan?) -> String { [p.map { picture(Double($0.width), Double($0.height)) } ?? "", "HEVC", "MOV", fewer(p?.every)].filter { !$0.isEmpty }.joined(separator: " · ") }
    /// "half the pictures" for a fast video made with "30 pictures a second".
    public static func fewer(_ every: Int?) -> String { guard let e = every, e > 1 else { return "" }; return e == 2 ? "half the pictures" : "1 of \(e) pictures" }
    /// The word for a four-letter code of the system.
    public static func codec(_ code: UInt32) -> String {
        let t = String(decoding: [24, 16, 8, 0].map { UInt8((code >> $0) & 0xFF) }, as: UTF8.self)
        switch t {
        case "avc1", "avc3": return "H.264"
        case "hvc1", "hev1", "dvh1", "dvhe": return "HEVC"
        case "mp4v": return "MPEG-4"
        case "jpeg", "mjpa", "mjpb": return "Motion JPEG"
        case "av01": return "AV1"
        case _ where t.hasPrefix("ap"): return "ProRes"
        default: return t.trimmingCharacters(in: .whitespaces).uppercased()
        }
    }
    /// Written into every new video, so it can be found again: the caption in Photos, and on the Mac a keyword.
    public static let madeBy = "Compressed with AMS Video Compress"
    /// The caption of a new video: what the old one said, then the app's line, once.
    public static func caption(old: String?) -> String {
        let o = (old ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return o.isEmpty ? madeBy : o.contains(madeBy) ? o : o + " · " + madeBy
    }
    /// The keywords of a new video: those of the old one, then the app's, none twice.
    public static func keywords(old: String?) -> String {
        var all: [String] = []
        for k in (old ?? "").split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) + [madeBy] where !k.isEmpty && !all.contains(where: { $0.caseInsensitiveCompare(k) == .orderedSame }) { all.append(k) }
        return all.joined(separator: ", ")
    }
    /// A file name that is not taken yet: "Boat", then "Boat 2", "Boat 3".
    public static func freeName(_ base: String, taken: (String) -> Bool) -> String {
        if !taken(base) { return base }
        var n = 2; while taken("\(base) \(n)") { n += 1 }
        return "\(base) \(n)"
    }
    /// "MOV", "MP4" from a file's name.
    public static func wrap(_ fileName: String) -> String? { let e = (fileName as NSString).pathExtension.uppercased(); return e.isEmpty ? nil : e == "QT" ? "MOV" : e }
    /// A name that is safe as a file name on every device.
    public static func fileName(_ wanted: String, fallback: String = "Video") -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters).union(.newlines)
        var s = wanted.components(separatedBy: bad).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        while s.hasPrefix(".") { s.removeFirst() }
        s = String(s.prefix(120)).trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? fallback : s
    }
}
