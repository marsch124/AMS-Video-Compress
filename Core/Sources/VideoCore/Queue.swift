import Foundation

/// Where a video lives. A file is kept as a bookmark, so the app may still open it after a restart.
public enum Place: Codable, Sendable, Hashable {
    case photos(id: String)
    case file(bookmark: Data, path: String)

    /// The same file is the same place, whatever its bookmark: a bookmark is made new each time a folder is read.
    /// Otherwise an old video could be offered for removal while another job still needs it.
    public var key: String {
        switch self {
        case .photos(let id): "photo:" + id
        case .file(_, let path): "file:" + (Inbox.copyKey(path) ?? path)
        }
    }
    public static func == (a: Place, b: Place) -> Bool {
        // 0.9: the same id or path is settled at once; only two different paths need the longer look at their keys.
        switch (a, b) {
        case (.photos(let x), .photos(let y)): x == y
        case (.file(_, let x), .file(_, let y)): x == y || a.key == b.key
        default: false
        }
    }
    public func hash(into h: inout Hasher) { h.combine(key) }
    /// A shared video the app holds only for the time it needs it.
    public var isCopy: Bool { if case .file(_, let p) = self { Inbox.isCopy(p) } else { false } }
}

/// One piece of a job: a video, or the kept part of it.
public struct Clip: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var place: Place
    public var from: Double
    /// nil = to the end.
    public var to: Double?
    public init(id: String, place: Place, from: Double = 0, to: Double? = nil) { self.id = id; self.place = place; self.from = from; self.to = to }
}

public enum JobState: String, Codable, Sendable { case waiting, running, paused, done, failed, skipped }

/// One new video to be made. More than one clip = joined into one.
public struct Job: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    /// All jobs that were added together. The two questions are asked once for each run.
    public var run: UUID
    public var clips: [Clip]
    public var name: String
    public var tags: [String]
    public var choice: SizeChoice
    public var limitMB: Int
    /// "30 pictures a second" was on when it was added. A queue from before 0.4 has none.
    public var thirty: Bool?
    public var oldBytes: Int64
    public var planBytes: Int64
    public var state: JobState = .waiting
    public var newBytes: Int64 = 0
    public var made: Place?
    /// The format of the old video and of the new one. A queue of 0.1 has none.
    public var before: String?
    public var after: String?
    public var note: String = ""
    /// Something that lives only in the old video (full colours of a joined HDR video, a second sound): said, and not ticked for removal.
    public var onlyOld: String?
    /// The first question was answered, or the second one.
    public var asked: Int = 0
    /// 0.6. The length of the new video in seconds, for "time left". A queue from before has none.
    public var seconds: Double?
    /// What the new video kept of the old one (date, place, length, detail), read after it was made.
    public var kept: Kept?
    /// A test minute: a piece of the video to look at first. Its old video is never offered for removal.
    public var test: Bool?
    /// The exact limit in MB for "Under" when it differs from `limitMB`: a test minute gets its share of the whole limit.
    public var limit: Double?
    /// 0.6: a size that was tried again went into a run of its own; this is the run it came from.
    public var origin: UUID?
    /// 0.6: old videos of this job that were removed (through a card, or as the second of the same video twice): never offered again.
    public var oldGone: [Place]?
    /// 0.6: the weight of other sizes made from the same old video whose card was closed before this one's:
    /// counted when the old video is removed through this card, so "Saved so far" stays right.
    public var siblings: Int64?
    /// 0.7, "Ask again in a week": the question about the old videos of this run waits until this day.
    public var askAt: Date?
    /// 0.7: the path of the second copy of the new video (Settings › Second copy).
    public var second: String?
    /// 0.8: the picture is turned by this many quarters to the right (1, 2, 3); nil = as it is.
    public var turn: Int?
    /// 0.8, time-lapse: the video runs this many times as fast (2, 4, 8), without sound; nil = normal speed.
    public var fast: Int?
    /// A size that was tried again and the run it came from belong together.
    public var family: UUID { origin ?? run }
    /// The user wants this one made even when it does not get smaller.
    public var isCutOrJoined: Bool { clips.count > 1 || clips.contains { $0.from > 0 || $0.to != nil } }
    /// 0.8: cut, joined, turned or a time-lapse: made also when nothing is won.
    public var isEdited: Bool { isCutOrJoined || (turn ?? 0) % 4 != 0 || (fast ?? 1) > 1 }
    /// 0.8: the new video is not the whole old one (cut, or a time-lapse), so its old video is never ticked for removal by the app.
    public var isPartOnly: Bool { (fast ?? 1) > 1 || clips.contains { $0.from > 0 || $0.to != nil } }
    public init(id: UUID = UUID(), run: UUID, clips: [Clip], name: String, tags: [String], choice: SizeChoice, limitMB: Int, oldBytes: Int64, planBytes: Int64) {
        self.id = id; self.run = run; self.clips = clips; self.name = name; self.tags = tags; self.choice = choice
        self.limitMB = limitMB; self.oldBytes = oldBytes; self.planBytes = planBytes
    }
}

public enum Queue {
    public static func next(_ jobs: [Job]) -> Job? { jobs.first { $0.state == .waiting } }

    /// The app was closed in the middle: what was running starts again from the beginning.
    public static func afterRestart(_ jobs: [Job]) -> [Job] {
        jobs.map { j in var j = j; if j.state == .running { j.state = .waiting }; return j }
    }

    /// The jobs of one old video in one run (one for each size) belong together: one card in the queue.
    public static func groups(_ jobs: [Job]) -> [[Job]] {
        struct Key: Hashable { let run: UUID, clips: [Clip] }
        var order: [Key] = [], all: [Key: [Job]] = [:]
        for j in jobs { let k = Key(run: j.run, clips: j.clips); if all[k] == nil { order.append(k) }; all[k, default: []].append(j) }
        return order.map { all[$0]! }
    }
    /// The job whose name and tags a card shows: the last one still open, since a new name reaches only those; else the first.
    public static func leader(_ group: [Job]) -> Job { group.last { $0.state == .waiting || $0.state == .running } ?? group[0] }
    /// A new name and tags for every size of the video that is not saved yet; `saving` = being written to its place just now.
    /// Also how many sizes keep the old name because they are saved.
    public static func rename(_ jobs: [Job], _ id: UUID, to base: String, tags: [String], saving: Set<UUID>, word: (SizeChoice) -> String) -> (jobs: [Job], changed: Int, late: Int) {
        guard let g = groups(jobs).first(where: { $0.contains { $0.id == id } }) else { return (jobs, 0, 1) }
        let open = Set(g.filter { ($0.state == .waiting || $0.state == .running) && !saving.contains($0.id) }.map(\.id))
        let late = g.filter { $0.state == .done || saving.contains($0.id) }.count
        return (jobs.map { j in var j = j; if open.contains(j.id) { j.name = "\(base) \(word(j.choice))"; j.tags = tags }; return j }, open.count, late)
    }
    /// The sizes of this video that are made and saved: a new name reaches them by renaming the saved video itself.
    public static func saved(_ jobs: [Job], _ id: UUID, saving: Set<UUID>) -> [Job] {
        (groups(jobs).first { $0.contains { $0.id == id } } ?? []).filter { $0.state == .done && $0.made != nil && !saving.contains($0.id) }
    }
    /// Where a card stands: each video is in exactly one part of the list.
    public static func state(_ group: [Job]) -> JobState {
        if group.contains(where: { $0.state == .running }) { return .running }
        return group.contains { $0.state == .waiting } ? .waiting : .done
    }

    /// The dragged video takes the target's place, with all its sizes; only waiting ones move.
    public static func move(_ jobs: [Job], _ id: UUID, onto target: UUID) -> [Job] {
        var g = groups(jobs)
        let at = { (id: UUID) in g.firstIndex { $0.contains { $0.id == id } } }
        guard let from = at(id), let to = at(target), from != to, state(g[from]) == .waiting, state(g[to]) == .waiting else { return jobs }
        let one = g.remove(at: from)
        g.insert(one, at: to)
        return g.flatMap { $0 }
    }

    /// 0.9: the jobs run by run, in the order in which the runs first appear. Sorted out in one pass: looking through the whole
    /// queue once for each run was slow with hundreds of runs.
    static func runs(_ jobs: [Job]) -> [[Job]] {
        var order: [UUID] = [], all: [UUID: [Job]] = [:]
        for j in jobs { if all[j.run] == nil { order.append(j.run) }; all[j.run, default: []].append(j) }
        return order.map { all[$0]! }
    }
    /// 0.9: for each place the jobs that use it, each job once, in their order.
    static func users(_ jobs: [Job]) -> [Place: [Job]] {
        var out: [Place: [Job]] = [:]
        for j in jobs { for p in Set(j.clips.map(\.place)) { out[p, default: []].append(j) } }
        return out
    }

    /// The oldest run that is finished and still has a question open.
    /// 0.7: a run whose question waits for its day ("Ask again in a week") is left out until then.
    public static func runToAsk(_ jobs: [Job], now: Date = Date()) -> [Job] {
        for run in runs(jobs) {
            let over = run.allSatisfy { [.done, .failed, .skipped].contains($0.state) }
            if over, run.contains(where: { $0.asked < 2 }), !run.contains(where: { ($0.askAt ?? .distantPast) > now }) { return run }
        }
        return []
    }

    /// Old videos that may be removed: every copy made from them must be finished, in this run and in any other.
    public static func removable(_ run: [Job], all: [Job]) -> [Place] {
        var out: [Place] = []
        // A test minute is only a piece to look at: it never lets its old video go.
        let whole = run.filter { $0.test != true }, runs = Set(whole.map(\.run)), ids = Set(whole.map(\.id))
        // 0.9: who uses which video is worked out once, not anew for every video: a queue of 500 took half a second at every redraw.
        let usesHere = Queue.users(whole), usesAll = Queue.users(all)
        var seen = Set<Place>()
        for clip in whole.flatMap(\.clips) where !clip.place.isCopy && seen.insert(clip.place).inserted {
            let users = usesAll[clip.place] ?? []
            // The old video was already removed through another card.
            if users.contains(where: { $0.oldGone?.contains(clip.place) == true }) { continue }
            // A size that was tried again still belongs to the run it came from: while it is not made, that run's old video stays.
            let mine = (usesHere[clip.place] ?? []) + users.filter { !ids.contains($0.id) && $0.test != true && $0.origin.map(runs.contains) == true }
            if !mine.isEmpty, mine.allSatisfy({ $0.state == .done && $0.made != nil }), users.allSatisfy({ [.done, .failed, .skipped].contains($0.state) }) { out.append(clip.place) }
        }
        return out
    }
    /// "Try again": every failed size (of `only`, or of the whole queue) waits once more, at the end, as a run of its own,
    /// so its two questions are asked when it is made. What it said about the failure is wiped.
    public static func retry(_ jobs: [Job], only: Set<UUID>? = nil, run: UUID) -> [Job] {
        let again = jobs.filter { $0.state == .failed && (only?.contains($0.id) ?? true) }
        guard !again.isEmpty else { return jobs }
        let ids = Set(again.map(\.id))
        return jobs.filter { !ids.contains($0.id) } + again.map { j in
            var j = j; j.state = .waiting; j.note = ""; j.newBytes = 0; j.made = nil; j.asked = 0; j.kept = nil; j.onlyOld = nil; j.askAt = nil; j.second = nil; j.origin = j.origin ?? j.run; j.run = run; return j
        }
    }

    /// The app's own copies of shared videos that nobody needs any more: all made, and no job left with them.
    public static func spentCopies(_ run: [Job], left: [Job]) -> [Place] {
        var out: [Place] = []
        let usesHere = users(run), usesLeft = users(left)
        var seen = Set<Place>()
        for p in run.flatMap(\.clips).map(\.place) where p.isCopy && seen.insert(p).inserted {
            // A test minute never uses a copy up: the whole video is still to be made from it.
            let mine = (usesHere[p] ?? []).filter { $0.test != true }
            if !mine.isEmpty, mine.allSatisfy({ $0.state == .done && $0.made != nil }), usesLeft[p] == nil { out.append(p) }
        }
        return out
    }
}

/// "Saved so far". Each device counts for itself and the figures are added, so two devices never overwrite each other.
public struct Totals: Codable, Sendable, Equatable {
    public var bytes: Int64
    public var videos: Int
    public init(bytes: Int64 = 0, videos: Int = 0) { self.bytes = bytes; self.videos = videos }
    public static func sum(_ all: [Totals]) -> Totals { all.reduce(Totals()) { Totals(bytes: $0.bytes + max($1.bytes, 0), videos: $0.videos + max($1.videos, 0)) } }
}
