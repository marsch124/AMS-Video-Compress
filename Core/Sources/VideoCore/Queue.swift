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
    public static func == (a: Place, b: Place) -> Bool { a.key == b.key }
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
    /// The user wants this one made even when it does not get smaller.
    public var isCutOrJoined: Bool { clips.count > 1 || clips.contains { $0.from > 0 || $0.to != nil } }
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

    /// The oldest run that is finished and still has a question open.
    public static func runToAsk(_ jobs: [Job]) -> [Job] {
        var seen = Set<UUID>()
        for j in jobs where seen.insert(j.run).inserted {
            let run = jobs.filter { $0.run == j.run }
            let over = run.allSatisfy { [.done, .failed, .skipped].contains($0.state) }
            if over, run.contains(where: { $0.asked < 2 }) { return run }
        }
        return []
    }

    /// Old videos that may be removed: every copy made from them must be finished, in this run and in any other.
    public static func removable(_ run: [Job], all: [Job]) -> [Place] {
        var out: [Place] = []
        for clip in run.flatMap(\.clips) where !out.contains(clip.place) && !clip.place.isCopy {
            let uses = { (j: Job) in j.clips.contains { $0.place == clip.place } }
            let users = all.filter(uses), mine = run.filter(uses)
            if !mine.isEmpty, mine.allSatisfy({ $0.state == .done && $0.made != nil }), users.allSatisfy({ [.done, .failed, .skipped].contains($0.state) }) { out.append(clip.place) }
        }
        return out
    }
    /// The app's own copies of shared videos that nobody needs any more: all made, and no job left with them.
    public static func spentCopies(_ run: [Job], left: [Job]) -> [Place] {
        var out: [Place] = []
        for p in run.flatMap(\.clips).map(\.place) where p.isCopy && !out.contains(p) {
            let uses = { (j: Job) in j.clips.contains { $0.place == p } }
            if run.filter(uses).allSatisfy({ $0.state == .done && $0.made != nil }), !left.contains(where: uses) { out.append(p) }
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
