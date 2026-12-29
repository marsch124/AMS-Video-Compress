import Foundation

/// 0.5, finding the videos worth making smaller (his picks 17–31, 28 Dec 2026). Rules only, no screens.
public enum Find {
    // MARK: Quick filters

    /// 4K and bigger, by the shorter side, so an upright video counts too.
    public static func is4K(_ f: VideoFacts) -> Bool { min(f.width, f.height) >= 2000 }
    /// "Long": five minutes or more.
    public static let longSeconds = 300.0
    public static func isLong(_ f: VideoFacts) -> Bool { f.seconds >= longSeconds }
    /// Packed the way cameras did before HEVC: about twice the weight for the same picture. Unknown does not count.
    public static func isOldFormat(_ codec: String?) -> Bool { ["H.264", "MPEG-4", "Motion JPEG"].contains(codec ?? "") }
    /// A recording of a screen, by the name the system gives it (iPhone, iPad, Mac; English, German, Swedish).
    public static func isScreenRecording(_ fileName: String) -> Bool {
        let n = fold(fileName)
        return ["screen recording", "screenrecording", "rpreplay", "simulator screen recording", "bildschirmaufnahme", "skarminspelning"].contains { n.hasPrefix($0) }
    }
    /// A name this app gives its new videos: it ends in the word of a size ("Boat iPhone", on a taken name "Boat iPhone 2").
    /// `numbered`: files only. In Photos a new video never gets a number at its end.
    public static func endsInSizeWord(_ fileName: String, words: [String], numbered: Bool = true) -> Bool {
        var parts = (fileName as NSString).deletingPathExtension.split(separator: " ").map(String.init)
        if numbered, parts.count > 2, let l = parts.last, Int(l) != nil { parts.removeLast() }
        guard parts.count > 1, let last = parts.last else { return false }
        return words.contains(last)
    }
    /// Every word typed is somewhere in the name, the file name or the folder; capitals and accents do not matter.
    public static func matches(_ text: String, _ fields: [String]) -> Bool {
        let hay = fold(fields.joined(separator: " "))
        return text.split(whereSeparator: \.isWhitespace).allSatisfy { hay.contains(fold(String($0))) }
    }
    /// The same, against a text that was folded before (once for each video, not at every letter typed).
    public static func matches(_ text: String, folded hay: String) -> Bool { text.split(whereSeparator: \.isWhitespace).allSatisfy { hay.contains(fold(String($0))) } }
    public static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    // MARK: The note of what was made

    /// One new video the app noted: the keys of its old ones and their weights then, the size word,
    /// whether it holds the whole of each old one (a cut video does not), and whether it is still there.
    public struct Note: Sendable {
        public var old: [String], oldBytes: [Int64], word: String, whole: Bool, there: Bool
        public init(old: [String], oldBytes: [Int64], word: String, whole: Bool, there: Bool) { self.old = old; self.oldBytes = oldBytes; self.word = word; self.whole = whole; self.there = there }
    }
    /// Old video (by key) → the sizes made of it. A note counts only while its new video is there and holds the whole old one,
    /// and only for a video that still has the weight it had: another video that lies at the same path later is not marked.
    public static func madeOf(_ notes: [Note], weight: [String: Int64]) -> [String: [String]] {
        var out: [String: [String]] = [:]
        for m in notes where m.there && m.whole {
            for (i, o) in m.old.enumerated() where !(out[o] ?? []).contains(m.word) {
                // A weight that was not known then proves nothing: no mark.
                guard i < m.oldBytes.count, m.oldBytes[i] > 0, weight[o] == m.oldBytes[i] else { continue }
                out[o, default: []].append(m.word)
            }
        }
        return out
    }

    // MARK: What a video could free

    /// The old weight minus the new one at the size the app would recommend for this video alone. 0 = nothing to win.
    public static func gain(_ f: VideoFacts) -> Int64 {
        guard let c = Rules.recommended([f]), case .success(let p) = Rules.plan(f, c) else { return 0 }
        return max(0, f.bytes - p.bytes)
    }

    // MARK: The same video twice

    /// Groups of videos that are the same file: the same weight to the byte and the same length. Biggest group first.
    public static func twins(_ all: [(id: String, bytes: Int64, seconds: Double)]) -> [[String]] {
        var byWeight: [Int64: [(id: String, seconds: Double)]] = [:]
        for v in all where v.bytes > 0 { byWeight[v.bytes, default: []].append((v.id, v.seconds)) }
        var out: [(Int64, [String])] = []
        for (bytes, l) in byWeight where l.count > 1 {
            // What is left is a part of the sorted list: nothing is moved, also when thousands weigh the same (0.9).
            var left = l.sorted { $0.seconds < $1.seconds }[...]
            while let first = left.first {
                let same = left.prefix { abs($0.seconds - first.seconds) < 0.5 }
                if same.count > 1 { out.append((bytes, same.map(\.id))) }
                left = left.dropFirst(same.count)
            }
        }
        return out.sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1[0] < $1.1[0] }.map(\.1)
    }

    // MARK: Old videos whose smaller copy exists

    public struct Seen: Sendable {
        public let id: String, date: Date?, seconds: Double, bytes: Int64
        /// Made by this app.
        public let ours: Bool
        public init(id: String, date: Date?, seconds: Double, bytes: Int64, ours: Bool) { self.id = id; self.date = date; self.seconds = seconds; self.bytes = bytes; self.ours = ours }
    }
    /// A new video keeps the day, the time and the length of its old one. So an old video has a smaller copy when a video
    /// made by this app has the same moment and the same length, and is lighter. Works on every device, with no list kept.
    /// Gives each such old video the videos that are its smaller copies.
    public static func haveSmallerCopy(_ all: [Seen]) -> [String: [String]] {
        // Sorted by the second and by the length (0.9): files that were copied in one go may all have the same moment, and
        // then every old video was held against every new one.
        struct Slot: Hashable { let second: Int, length: Double }
        var made: [Slot: [(n: Int, v: Seen)]] = [:]
        for (n, v) in all.enumerated() where v.ours { if let d = v.date { made[Slot(second: Int(d.timeIntervalSince1970.rounded()), length: v.seconds.rounded()), default: []].append((n, v)) } }
        guard !made.isEmpty else { return [:] }
        var out: [String: [String]] = [:]
        for v in all where !v.ours {
            guard let d = v.date else { continue }
            let t = Int(d.timeIntervalSince1970.rounded()), length: Double = v.seconds.rounded()
            // In small typed steps: GitHub's Mac could not work out the one long line.
            var near: [Seen] = []
            for s in [t - 1, t, t + 1] {
                var same: [(n: Int, v: Seen)] = []
                for x in [length - 1, length, length + 1] { if let m = made[Slot(second: s, length: x)] { same.append(contentsOf: m) } }
                same.sort { $0.n < $1.n }
                for m in same { near.append(m.v) }
            }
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

    // MARK: Cameras

    /// "iPhone 15 Pro", "GoPro HERO11 Black": the maker is said only when the model's name does not carry it.
    public static func camera(make: String?, model: String?) -> String? {
        let mk = (make ?? "").trimmingCharacters(in: .whitespacesAndNewlines), md = (model ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if md.isEmpty { return mk.isEmpty ? nil : mk }
        if mk.isEmpty || mk == "Apple" || fold(md).hasPrefix(fold(mk)) { return md }
        return mk + " " + md
    }

    // MARK: Trips

    public struct Spot: Sendable {
        public let date: Date, lat: Double, lon: Double
        public init(date: Date, lat: Double, lon: Double) { self.date = date; self.lat = lat; self.lon = lon }
    }
    public struct Trip: Sendable, Equatable, Hashable, Identifiable, Codable {
        /// The first and the last video of it.
        public let from: Date, to: Date
        /// Where it began, for its name.
        public let lat: Double, lon: Double
        public let videos: Int
        public var id: Double { from.timeIntervalSince1970 }
    }
    /// Home is where videos were made on the most days. A trip is a run of videos far from home (75 km) with no gap of more
    /// than three days, at least two videos. Newest first.
    public static func trips(_ all: [Spot], farKm: Double = 75, gapDays: Double = 3, calendar: Calendar = .current) -> [Trip] {
        struct Cell: Hashable { let a: Int, b: Int }
        var days: [Cell: Set<Date>] = [:], sums: [Cell: (Double, Double, Int)] = [:]
        for s in all where s.lat.isFinite && s.lon.isFinite {
            let c = Cell(a: Int((s.lat * 2).rounded()), b: Int((s.lon * 2).rounded()))
            days[c, default: []].insert(calendar.startOfDay(for: s.date))
            let o = sums[c] ?? (0, 0, 0); sums[c] = (o.0 + s.lat, o.1 + s.lon, o.2 + 1)
        }
        guard let home = days.max(by: { $0.value.count != $1.value.count ? $0.value.count < $1.value.count : (sums[$0.key]?.2 ?? 0) < (sums[$1.key]?.2 ?? 0) })?.key, let h = sums[home] else { return [] }
        let hLat = h.0 / Double(h.2), hLon = h.1 / Double(h.2)
        let away = all.filter { $0.lat.isFinite && $0.lon.isFinite && km($0.lat, $0.lon, hLat, hLon) > farKm }.sorted { $0.date < $1.date }
        var out: [Trip] = [], run: [Spot] = []
        func close() { if run.count > 1, let a = run.first, let b = run.last { out.append(Trip(from: a.date, to: b.date, lat: a.lat, lon: a.lon, videos: run.count)) }; run = [] }
        for s in away {
            if let last = run.last, s.date.timeIntervalSince(last.date) > gapDays * 86_400 { close() }
            run.append(s)
        }
        close()
        return out.reversed()
    }
    /// Kilometres between two places on the globe.
    static func km(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = Double.pi / 180, a = sin((lat2 - lat1) * r / 2), b = sin((lon2 - lon1) * r / 2)
        let x = a * a + cos(lat1 * r) * cos(lat2 * r) * b * b
        return 6371 * 2 * atan2(sqrt(x), sqrt(1 - x))
    }
}
