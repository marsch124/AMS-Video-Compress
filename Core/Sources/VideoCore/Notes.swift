import Foundation

// 0.9, hardening (his 12 picks of 29 Dec 2026). The app's small notes on the device, what is in them, and how they are
// read so that none is ever thrown away unread. Rules and file reading only, no screens.

// MARK: What the notes hold (moved here from the app in 0.9, so a test can open the notes of every old version)

/// A new video whose second copy is still to be made (0.7).
public struct SecondOwed: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var place: Place
    public var name: String
    public var day: Date
    public init(id: UUID, place: Place, name: String, day: Date) { self.id = id; self.place = place; self.name = name; self.day = day }
}

/// The ticks of one run's card after the run, kept between starts: a question that comes back in a week must not tick
/// again what was unticked (0.7).
public struct Ticks: Codable, Sendable, Equatable {
    public var run: UUID
    public var off: [Place]
    public var said: [Place]
    public init(run: UUID, off: [Place], said: [Place]) { self.run = run; self.off = off; self.said = said }
}

/// 0.6, Mac: an old file the app keeps for 30 days instead of sending it to the Trash at once.
/// `from`: the path it had ("" when that is not known). `day`: when it was removed.
public struct KeptOld: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var from: String
    public var bytes: Int64
    public var day: Date
    public init(id: UUID, name: String, from: String, bytes: Int64, day: Date) { self.id = id; self.name = name; self.from = from; self.bytes = bytes; self.day = day }
}

/// One new video this app made on this device, and the old ones it came from (0.5).
/// `oldBytes`: the weight of each old one then, so another video that later lies at the same path is not taken for it.
/// `newBytes`: the weight of the new file. `whole`: false for a cut video, which is no copy of the whole old one.
public struct Made: Codable, Equatable, Sendable {
    public var old: [String]
    public var new: Place
    public var word: String
    public var oldBytes: [Int64]?
    public var newBytes: Int64?
    public var whole: Bool?
    public init(old: [String], new: Place, word: String, oldBytes: [Int64]? = nil, newBytes: Int64? = nil, whole: Bool? = nil) {
        self.old = old; self.new = new; self.word = word; self.oldBytes = oldBytes; self.newBytes = newBytes; self.whole = whole
    }
}

// MARK: Reading a note (his pick 3)

/// Before 0.9 a note that could not be read counted as empty and was written over at the next change, without a word:
/// the waiting questions, the History or the list of kept old files were gone. Now:
/// - a note that was read is copied as its spare ("queue.spare.json"): the note as it was at this start;
/// - a note that cannot be read is set aside ("queue.unreadable-<time>.json", the newest three are kept), never written over;
/// - its spare is read in its place and becomes the note again.
/// The caller tells the user (a line on the screen, and the diary of quiet failures).
public enum NoteFile {
    public enum Came: Equatable, Sendable {
        /// There is no note yet.
        case none
        /// Read as it is.
        case good
        /// The note could not be read; its copy from the last start was used.
        case spare
        /// The note could not be read and there was no copy that could.
        case lost
    }
    /// How many unreadable notes of one kind are kept.
    public static let asideKept = 3

    public static func spare(_ f: URL) -> URL { f.deletingPathExtension().appendingPathExtension("spare.json") }
    static func asidePrefix(_ f: URL) -> String { f.deletingPathExtension().lastPathComponent + ".unreadable-" }
    /// The unreadable notes of this kind that were set aside, oldest first.
    public static func aside(_ f: URL) -> [URL] {
        let dir = f.deletingLastPathComponent(), p = asidePrefix(f)
        return ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix(p) && $0.hasSuffix(".json") }.sorted().map { dir.appendingPathComponent($0) }
    }

    /// Reads a note. `value` is nil for `.none` and `.lost`.
    public static func read<T: Decodable>(_ type: T.Type, at f: URL, now: Date = Date()) -> (value: T?, came: Came) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: f.path) else {
            // 0.9 (second reviewer): the note is not there but its spare is. That is the moment after an unreadable note
            // was set aside and before the spare stood in its place (the app was closed, or the disk was full). The spare
            // is used and put in its place; without this the app started empty without a word. The app itself never
            // removes one of its notes.
            if let s = try? Data(contentsOf: spare(f)), let v = try? JSONDecoder().decode(T.self, from: s) { try? s.write(to: f, options: .atomic); return (v, .spare) }
            return (nil, .none)
        }
        // A note that is there but gives no bytes is asked twice more, a moment apart: a passing fault of the disk must
        // not make a good note count as damaged.
        var d = try? Data(contentsOf: f)
        for _ in 0..<2 where d == nil { Thread.sleep(forTimeInterval: 0.15); d = try? Data(contentsOf: f) }
        if let d, let v = try? JSONDecoder().decode(T.self, from: d) {
            keepSpare(d, of: f)
            return (v, .good)
        }
        // Set aside under a name of its own; a second one in the same second gets a letter.
        var to = f.deletingLastPathComponent().appendingPathComponent(asidePrefix(f) + String(format: "%012d", Int(now.timeIntervalSince1970)) + ".json")
        var n = 0
        while fm.fileExists(atPath: to.path), n < 26 {
            to = f.deletingLastPathComponent().appendingPathComponent(asidePrefix(f) + String(format: "%012d", Int(now.timeIntervalSince1970)) + String(UnicodeScalar(UInt8(97 + n))) + ".json"); n += 1
        }
        // It must leave its place, or the next change would write over it. When it cannot be moved it is copied.
        if (try? fm.moveItem(at: f, to: to)) == nil { try? fm.copyItem(at: f, to: to) }
        // The one set aside just now always stays, also when the device's clock was put back and older ones sort after it.
        for old in aside(f).filter({ $0.lastPathComponent != to.lastPathComponent }).dropLast(asideKept - 1) { try? fm.removeItem(at: old) }
        if let s = try? Data(contentsOf: spare(f)), let v = try? JSONDecoder().decode(T.self, from: s) {
            try? s.write(to: f, options: .atomic)
            return (v, .spare)
        }
        return (nil, .lost)
    }

    /// The spare is written only when the note differs from it.
    private static func keepSpare(_ d: Data, of f: URL) {
        let s = spare(f)
        if let was = try? Data(contentsOf: s), was == d { return }
        try? d.write(to: s, options: .atomic)
    }
}

// MARK: The diary of quiet failures (his pick 7)

/// One thing that failed without a message on the screen.
public struct Trouble: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    /// When it happened last.
    public var day: Date
    public var what: String
    /// How often in a row; nil = once.
    public var times: Int?
    public init(id: UUID = UUID(), day: Date, what: String, times: Int? = nil) { self.id = id; self.day = day; self.what = what; self.times = times }
}

public enum Diary {
    /// The diary holds this many lines.
    public static let kept = 50
    /// Newest first. The same thing again within an hour is counted on its line and not listed anew: a disk that is
    /// full fails at every note, and fifty times the same line would push everything else out.
    public static func add(_ l: [Trouble], _ what: String, day: Date) -> [Trouble] {
        let what = what.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !what.isEmpty else { return l }
        var l = l
        if let i = l.firstIndex(where: { $0.what == what && abs(day.timeIntervalSince($0.day)) < 3600 }) {
            var t = l.remove(at: i); t.times = (t.times ?? 1) + 1; t.day = day; l.insert(t, at: 0)
        } else { l.insert(Trouble(day: day, what: what), at: 0) }
        return Array(l.prefix(kept))
    }
    /// One line of the diary: "29 Dec 2026, 20:41 · The History could not be kept (3 times)".
    public static func line(_ t: Trouble, calendar: Calendar = .current, locale: Locale = Locale(identifier: "en_GB")) -> String {
        let f = DateFormatter(); f.calendar = calendar; f.timeZone = calendar.timeZone; f.locale = locale; f.dateFormat = "d MMM yyyy, HH:mm"
        return f.string(from: t.day) + " · " + t.what + ((t.times ?? 1) > 1 ? " (\(t.times ?? 1) times)" : "")
    }
    /// What "Copy" puts on the clipboard: the app, its version, the device, then every line, newest first.
    public static func text(_ l: [Trouble], version: String, device: String, calendar: Calendar = .current) -> String {
        (["AMS Video Compress \(version) · \(device) · what went wrong"] + (l.isEmpty ? ["Nothing so far."] : l.map { line($0, calendar: calendar) })).joined(separator: "\n")
    }
}
