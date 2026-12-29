import AVFoundation
import CoreLocation
import Photos
import SwiftUI
import VideoCore
import VideoEngine
#if canImport(UIKit)
import UIKit
#endif

struct Edit: Equatable {
    var name: String?; var tags: [String] = []; var from: Double = 0; var to: Double?
    /// 0.8: quarter turns to the right (0 to 3), and how many times as fast it runs (1 = normal, a time-lapse is 2, 4 or 8).
    var turn = 0
    var fast = 1
}

/// What the list shows and in what order (0.5). Kept from one start of the app to the next since 0.6.
struct Finding: Equatable, Codable {
    enum Source: String, CaseIterable, Identifiable, Codable { case all, files, photos; var id: String { rawValue } }
    enum Sort: String, Codable { case biggest, gain }
    /// Places where videos are often forgotten.
    enum Spot: String, Codable { case downloads, whatsapp }
    var source = Source.all, sort = Sort.biggest, text = ""
    var oldAndBig = false, fourK = false, long = false, oldFormat = false, screen = false, twice = false
    /// The smaller copies this app made are listed too. Off: they are left out.
    var copies = false
    var camera: String?, album: Album?, year: Int?, trip: Find.Trip?, spot: Spot?
    /// How many things narrow the list.
    var count: Int { [oldAndBig, fourK, long, oldFormat, screen, twice, camera != nil, album != nil, year != nil, trip != nil, spot != nil, source != .all].filter { $0 }.count }
    var narrowed: Bool { count > 0 || !text.trimmingCharacters(in: .whitespaces).isEmpty }
}

@MainActor @Observable
final class AppModel {
    enum Sheet: Identifiable { case name(String), nameJob(UUID), join, settings, player([Job]), limit, filters, leftOut, kept, history, nameRun(UUID), compareJob(UUID), look(String), keys, check, diary; var id: String { switch self { case .look(let i): "l" + i; case .keys: "keys"; case .check: "check"; case .diary: "diary"; case .history: "history"; case .nameRun(let i): "r" + i.uuidString; case .compareJob(let i): "c" + i.uuidString; case .name(let i): "n" + i; case .nameJob(let i): "j" + i.uuidString; case .join: "join"; case .settings: "settings"; case .player: "player"; case .limit: "limit"; case .filters: "filters"; case .leftOut: "leftOut"; case .kept: "kept" } } }

    var photoItems: [VideoItem] = [] { didSet { reindex() } }
    var fileItems: [VideoItem] = [] { didSet { reindex() } }
    /// Found in the folders of this Mac the user allowed (Mac only).
    var macItems: [VideoItem] = [] { didSet { reindex() } }
    var macLoading = false
    /// Later looks go on quietly behind the list.
    private(set) var macFirst = true
    /// Folders below the allowed ones that the system did not let the app read.
    var macUnread: [String] = []
    /// Videos on a disk that gave no answer: left out this time.
    var macSilent = 0
    /// The allowed folders, open for as long as the app runs; and those that are not there now.
    private(set) var macFolders: [MacFolder] = []
    var macMissing: [String] { macFolders.filter { $0.url == nil }.map(\.name) }
    struct MacFolder: Codable, Equatable { var name: String, path: String, mark: Data; var url: URL?; enum CodingKeys: CodingKey { case name, path, mark } }
    var loading = false
    var photoAccess = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    /// The search, the sorting and the filters of the list.
    var finding = Finding() { didSet { if finding != oldValue { relist(); keepFinding() } } }
    /// 0.6: the search, the sorting and the filters are there again at the next start. Tests and pictures start fresh.
    private static let keepsFinding = !LaunchArg.has("-demo") || LaunchArg.has("-keepfinding")
    private func keepFinding() { if AppModel.keepsFinding { UserDefaults.standard.set(try? JSONEncoder().encode(finding), forKey: "finding") } }
    /// Everything was read once since the start: only then may a kept choice be dropped because its videos are gone.
    private var photosRead = false
    private var macReadOnce = false
    private var settled: Bool {
        let photos = photoAccess == .authorized || photoAccess == .limited
        return !loading && !macLoading && (photosRead || !photos || AppModel.isDemo) && (macReadOnce || macFolders.allSatisfy { $0.url == nil })
    }
    /// The rows in order, and every video by its id: made once per change, not at every redraw.
    private(set) var shown: [VideoItem] = []
    private var index: [String: VideoItem] = [:]
    private var placeNames: [String: String] = [:]
    var selected: [String] = []
    /// The video the tools (Compare, Cut, Name) act on.
    var focus: String?
    var edits: [String: Edit] = [:] { didSet { hay = [:] } }
    var sizes: Set<SizeChoice> = [.iphone]
    /// "30 pictures a second": fast videos (50, 60 and more) keep every second picture. Off at every start.
    var thirty = false
    /// The size marked "Recommended" for the ticked videos.
    var recommended: SizeChoice? { Rules.recommended(picked, old: { self.facts($0).bytes }) { self.plan($0, $1) } }
    /// The switch is shown while it can do something: a ticked video is fast (45 pictures a second or more), or is a Photos video
    /// whose rate is not known yet (it lies in iCloud), or the switch is on (so it is never on unseen).
    var hasFast: Bool { thirty || picked.contains { v in Rules.every(fps: facts(v).fps) > 1 || (rates[v.id] == nil && { if case .photos = v.place { true } else { false } }()) } }
    var limitMB = UserDefaults.standard.object(forKey: "limitMB") as? Int ?? 500 { didSet { UserDefaults.standard.set(limitMB, forKey: "limitMB") } }
    var jobs: [Job] = [] { didSet { saveJobs() } }
    /// How far each size is that is being made just now (0…1), and how far its fetch from iCloud is.
    private(set) var parts: [UUID: Double] = [:]
    private(set) var fetchings: [UUID: Double] = [:]
    var paused = false
    /// The system took the time away, not the user: goes on by itself when the app is open again.
    var pausedBySystem = false
    /// 0.6: the battery is low and the charger is not in. Goes on by itself at the charger.
    private(set) var pausedByPower = false
    /// The battery in percent when the queue stopped for it.
    private(set) var batteryAt = 0
    /// "Go on anyway" was pressed: the low battery is not asked about again until the charger was in.
    private var powerOverride = false
    /// 0.9: the device is hot. Goes on by itself when it has cooled down.
    private(set) var pausedByHeat = false
    /// How hot it was when the queue stopped for it (2 hot, 3 very hot).
    private(set) var heatAt = 0
    /// "Go on anyway" was pressed: the heat is not asked about again until the device has cooled down.
    private var heatOverride = false
    @ObservationIgnored private var heatTold = false
    /// 0.9: the new videos are being opened once more, before their old ones go.
    private(set) var looking: (done: Int, of: Int)?
    var checkingNew: Bool { looking != nil }
    /// "Looking at the new videos… 37 of 500"
    var lookingWord: String { guard let l = looking else { return "" }; return "Looking at the new videos…" + (l.of > 1 ? " \(l.done + 1) of \(l.of)" : "") }
    /// The switches of the queue (0.6). Tests and pictures set them by launch words and keep nothing.
    var twoAtOnce = AppModel.setting("twoAtOnce", false, "-two") { didSet { AppModel.keep("twoAtOnce", twoAtOnce); go() } }
    var stopOnLowBattery = AppModel.setting("lowBattery", true, nil) { didSet { AppModel.keep("lowBattery", stopOnLowBattery); checkPower() } }
    var pauseWhenHot = AppModel.setting("pauseHot", true, nil) { didSet { AppModel.keep("pauseHot", pauseWhenHot); checkPower() } }
    var noticeWhenDone = AppModel.setting("notice", true, nil) { didSet { AppModel.keep("notice", noticeWhenDone); if noticeWhenDone, !AppModel.isDemo { Notice.ask() } } }
    /// Mac: old files that are removed wait 30 days in the app before they go to the Trash.
    var keepOld = AppModel.setting("keepOld", true, "-keepold") { didSet { AppModel.keep("keepOld", keepOld) } }
    /// 0.8, Mac. A new file goes into the folder of its old video (when the app may write there), not into the folder for new files.
    var besideOld = AppModel.setting("besideOld", false, "-beside") { didSet { AppModel.keep("besideOld", besideOld) } }
    /// 0.8, Mac. Every new file gets the Finder tag "Compressed".
    var tagNew = AppModel.setting("finderTag", true, "-tag") { didSet { AppModel.keep("finderTag", tagNew) } }
    /// 0.8, Mac. Every new file gets the app's line as its Finder comment.
    var commentNew = AppModel.setting("finderComment", true, "-comment") { didSet { AppModel.keep("finderComment", commentNew) } }
    private static func setting(_ key: String, _ normal: Bool, _ word: String?) -> Bool {
        LaunchArg.has("-demo") ? (word.map(LaunchArg.has) ?? normal) : (UserDefaults.standard.object(forKey: key) as? Bool) ?? normal
    }
    private static func keep(_ key: String, _ on: Bool) { if !isDemo { UserDefaults.standard.set(on, forKey: key) } }
    var comparing: String?
    var sheet: Sheet?
    var message: String?
    var totals = Totals()
    var knownTags: [String] = []
    var tab = 0

    // After the run (0.7). What these do is in After.swift.
    /// Every run that made a video, newest first (42).
    /// 0.8: read away from the screen at the start (a long history held the first picture up); see `changeHistory`.
    var history: [Past] = []
    /// What was to be written into the history before it was read; nil once it is read.
    @ObservationIgnored var historyWaits: [([Past]) -> [Past]]? = AppModel.fresh ? nil : []
    /// Which new videos of the history are still where they were saved; nil until the page has looked.
    var historyThere: Set<UUID>?
    /// New videos of the history of which the app cannot tell now whether they are there (Photos may not be asked, a disk is away).
    var historyUnsure: Set<UUID> = []
    /// Old videos removed through the app that went to Photos' Recently Deleted or to the Trash (50).
    var goneLog: [Gone] = AppModel.fresh ? [] : Library.goneList()
    /// The name of the folder or disk for second copies (49); nil = off.
    var secondName: String? = Library.secondName()
    /// New videos whose second copy is still to be made, the one being copied just now, and why the last one failed.
    var secondOwed: [SecondOwed] = AppModel.fresh ? [] : Library.owedList()
    var secondBusy: UUID?
    var secondFault: String?
    /// 0.8: the folder or disk for second copies is not there now: one line at the top of the queue says so.
    var secondAway = false
    /// The video the arrow keys and the space bar act on (Mac, 0.8).
    var cursor: String?
    /// The cursor was last moved by the arrow keys: only then the list draws its frame (a click or a tap leaves none).
    var cursorByKeys = false
    /// The still picture that is being saved just now (the button shows it), and what was last saved.
    var stillBusy = false
    var stillSaved: String?
    /// The newest model, for what reaches the app from outside its windows (the Finder's right-click, 0.8).
    @ObservationIgnored static weak var current: AppModel?
    @ObservationIgnored var secondTask: Task<Void, Never>?
    @ObservationIgnored var secondSwept = false
    /// Counted up when a day may have passed, so the card of a run that waited a week comes back (47).
    var clock = 0
    @ObservationIgnored var laterTask: Task<Void, Never>?
    /// The new video being made ready for the Share window (43).
    var sharing: Place?
    /// 0.7: the old videos unticked on the card after a run, per run. They live here, not in the card: the card is drawn anew
    /// when another run's card comes first, and the ticks must not come back by themselves.
    var tickOff: [UUID: Set<Place>] = [:]
    /// The old videos that were unticked once by the app itself (cut, not everything kept, less sharp): never a second time.
    @ObservationIgnored var tickSaid: [UUID: Set<Place>] = [:]
    #if os(macOS)
    /// Kept files that were put back: they did not go to the Trash.
    @ObservationIgnored var putBackIDs = Set<UUID>()
    #endif

    private var handles: [UUID: Handle] = [:]
    /// The sizes being made just now, each with its own piece of work.
    private var live: [UUID: Task<Void, Never>] = [:]
    private var loader: Task<Void, Never>?
    private var openers: [UUID: Task<OpenVideo, Error>] = [:]
    /// How long each running size has really been worked on (pauses not counted), and when it last moved.
    private var worked: [UUID: (time: Double, last: Date?)] = [:]
    /// Seconds of work for one second of video, from the videos made since the app started.
    private var pace: Double?
    /// The sizes worked on since the queue last stood still: what the notice at the end counts.
    private var stretch = Set<UUID>()
    private var powerTask: Task<Void, Never>?
    private var breaks = 0
    private var photosChanged = true
    private var watch: PhotosWatch?
    private var activity: NSObjectProtocol?
    private let jobsFile = Library.support.appendingPathComponent(LaunchArg.has("-demo") ? "queue-demo.json" : "queue.json")
    static let isDemo = LaunchArg.has("-demo")
    /// Tests and pictures start without the notes of an earlier run. Not with `-keepqueue` (0.9, the pull-the-plug test):
    /// then a test copy starts as the real app does. It reads its own notes again (the queue, the new videos it made, the old
    /// files it keeps, the removed ones, the second copies still owed, the ticks, the History) and clears half-made files away.
    static let fresh = isDemo && !LaunchArg.has("-keepqueue")
    private var cloud: NSUbiquitousKeyValueStore? { AppModel.isDemo ? nil : .default }

    init() {
        #if os(macOS)
        openMacFolders()   // before the queue: its files may lie in them
        #endif
        var found: [UUID] = [], renamed: [(id: UUID, was: Place)] = []
        // 0.9: a queue that cannot be read is set aside, never written over, and its copy from the last start is used.
        // (`-keepqueue` with `-demo`: tests that end the app in the middle read their own queue again, as the real app does.)
        let note = AppModel.fresh ? (value: nil, came: NoteFile.Came.none) : Library.open([Job].self, jobsFile, "the queue")
        if let j = note.value {
            // Finished and asked: no need to keep it.
            jobs = Queue.afterRestart(j.map { x in
                // Saved just before the app was closed: do not make it twice.
                guard x.state == .running, let p = Library.saved(x.id) else { return x }
                var x = x; x.state = .done; x.made = p; x.newBytes = Library.bytes(p); found.append(x.id); return x
            }).filter { !([.done, .failed, .skipped].contains($0.state) && $0.asked >= 2) }
            jobs = Queue.groups(jobs).flatMap { $0 }   // a queue of 0.1 may have its sizes apart
            // The copy is from the last start: what was made since may wait in it once more. Nothing runs until the user has looked.
            if note.came == .spare, Queue.next(jobs) != nil { paused = true; queueFromSpare = true }
            // 0.9 (pull-the-plug test): a new video got its new name in the moment the app was ended. The file has the name,
            // the queue did not know yet. The queue takes the name and the place the file really has (the app's own mark
            // on the file follows it), so the card, the History and the file say the same again.
            // (Second review round: the folder for new files is opened once, not for every video; a video on a disk that is
            // not connected is left alone; and no disk or share is connected for this look.)
            var door: URL?, held = false, opened = false
            defer { if held { door?.stopAccessingSecurityScopedResource() } }
            for i in jobs.indices where jobs[i].state == .done {
                guard case .file(let b, let path)? = jobs[i].made, !b.isEmpty, !Library.diskAway(path) else { continue }
                if !opened { opened = true; door = try? Library.newFolder(); held = door?.startAccessingSecurityScopedResource() ?? false }
                guard !FileManager.default.fileExists(atPath: path), let u = Library.quietURL(b) else { continue }
                guard u.path != path, FileManager.default.fileExists(atPath: u.path), !Library.inTrash(u) else { continue }
                let stem = u.deletingPathExtension().lastPathComponent
                renamed.append((jobs[i].id, .file(bookmark: b, path: path)))
                jobs[i].made = .file(bookmark: b, path: u.path)
                if stem.hasSuffix(" " + jobs[i].choice.word) { jobs[i].name = stem }
            }
            // 0.9: what the restart changed is written down at once, not only with the next change of the queue.
            if jobs != j { saveJobs() }
        }
        // (The system tells of a change only after the heat was asked once.)
        _ = ProcessInfo.processInfo.thermalState
        NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPower() }
        }
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.readCloud() }
        }
        if !AppModel.fresh { Library.sweep() }
        if AppModel.keepsFinding, let d = UserDefaults.standard.data(forKey: "finding"), let f = try? JSONDecoder().decode(Finding.self, from: d) { finding = f }
        #if os(macOS)
        let was = AppModel.fresh && !LaunchArg.has("-keepold") ? [] : Library.keptList()
        keptOld = Library.sweepKept(); noteKeptGone(was)
        #endif
        if !AppModel.fresh { readTicks() }
        settleLater()
        // 0.7: a video saved in the moment the app was closed still gets its line in the history and its second copy;
        // and second copies that waited are made now, not only when the app comes to the front.
        // 0.9 (pull-the-plug test): the same for a video the queue knows as made while its mark "being saved" is still there:
        // the app was ended after the queue was written and before the other notes were. And each of them is also written
        // into the note of new videos, which was forgotten here: its old video says "Smaller copy made" again.
        // (Not the mark of a video that waits to be made again: its own saving sets and clears that mark anew.)
        staleMarks = Library.savingMarks().filter { id in !jobs.contains { $0.id == id && $0.state == .waiting } }
        for j in jobs where j.state == .done && staleMarks.contains(j.id) && !found.contains(j.id) { found.append(j.id) }
        for j in jobs where found.contains(j.id) { if let m = j.made { noteMade(j, m); notePast(j); if j.second == nil { owe(j, m) } } }
        for r in renamed { if let j = jobs.first(where: { $0.id == r.id }), let m = j.made { noteMoved(r.was, to: m); notePast(j) } }
        settleSecond()
        cloud?.synchronize(); readCloud()
        readPhotoFacts(); checkMade(now: true)
        loadHistory(); AppModel.current = self
        tellUnread()
        Plug.tap(self)   // (the pull-the-plug test only; nothing without `-die`)
    }
    /// The queue of this start is the copy from the last start (its note could not be read).
    private var queueFromSpare = false
    /// 0.9: the marks "being saved" an earlier run left. They go when the notes they stand for are written (`loadHistory`).
    @ObservationIgnored var staleMarks: [UUID] = []
    /// 0.9 (his pick 3): notes of the app could not be read. Said once, in plain words; the diary has a line for each.
    func tellUnread() {
        let l = Library.takeUnread()
        guard !l.isEmpty else { return }
        var s = l.map { n in
            let cap = n.name.prefix(1).uppercased() + n.name.dropFirst()
            return n.spare ? "\(cap) could not be read, so the app uses its copy from the last start. What happened since then may be missing there."
                           : "\(cap) could not be read and there was no copy of it, so it starts empty."
        }
        if queueFromSpare, paused { s.append("The queue is paused: look through it, then press Go on.") }
        s.append("None of your videos was touched. The unreadable \(l.count == 1 ? "note is" : "notes are") kept; Settings › What went wrong says more.")
        let all = s.joined(separator: " ")
        if sheet != nil { late = [late, all].compactMap { $0 }.joined(separator: "\n\n") } else { message = [message, all].compactMap { $0 }.joined(separator: "\n\n") }
    }

    // MARK: The list

    private(set) var all: [VideoItem] = []
    /// What the listed videos could free at the size recommended for each of them, and how many of them it is.
    private(set) var could: Int64 = 0
    private(set) var couldVideos = 0
    private(set) var shownBytes: Int64 = 0
    /// How many videos each filter would show: a filter that would show nothing is not offered.
    struct Counts: Equatable { var oldAndBig = 0, fourK = 0, long = 0, oldFormat = 0, screen = 0, twice = 0, files = 0, photos = 0, copies = 0, downloads = 0, whatsapp = 0; var downloadsBytes: Int64 = 0, whatsappBytes: Int64 = 0 }
    private(set) var counts = Counts()
    struct Named: Identifiable, Equatable { let name: String, videos: Int; var id: String { name } }
    private(set) var cameraList: [Named] = []
    struct Year: Identifiable, Equatable { let year: Int, videos: Int; var id: Int { year } }
    private(set) var yearList: [Year] = []
    private(set) var trips: [Find.Trip] = []
    private var tripNames: [Double: String] = [:]
    private(set) var albums: [Album] = []
    private var albumIDs = Set<String>()
    private var whatsappIDs = Set<String>()
    /// What the look through the Mac left out, and why.
    private(set) var macLeft = Walk.Left()
    /// The smaller copies this app made; old videos that have one (with its sizes); the same video twice.
    private var oursIDs = Set<String>()
    /// Photos videos whose own line was read: true = made by this app, false = not, whatever the name says.
    private var oursRead: [String: Bool] = [:]
    @ObservationIgnored private var hay: [String: String] = [:]
    private var copyOf: [String: String] = [:]
    private var twinOf: [String: [String]] = [:]
    /// Under "Twice": the pairs stand together, the one to keep first. And those that are not the one to keep.
    private var twinOrder: [String: (group: Int, rank: Int)] = [:]
    private var spareTwins = Set<String>()
    private var gains: [String: (bytes: Int64, fps: Double, gain: Int64)] = [:]
    /// What this app made on this device, and which of it is still where it was saved.
    // Pictures and tests start without the note of an earlier run.
    private var made = AppModel.fresh ? [] : Library.madeList()
    private var madeThere = Set<String>()
    private var madeChecked = Date.distantPast

    func isOurs(_ v: VideoItem) -> Bool { oursIDs.contains(v.id) }
    /// The sizes of this old video's smaller copies ("iPhone"); "" when there is a copy of unknown size; nil when there is none.
    func copyMade(_ v: VideoItem) -> String? { copyOf[v.id] }
    /// Where the same video lies once more.
    func twins(_ v: VideoItem) -> [VideoItem] { (twinOf[v.id] ?? []).compactMap { index[$0] } }
    /// What this video could free. Nothing for a video that is left as it is, is a smaller copy itself, or has one.
    func gain(_ v: VideoItem) -> Int64 { v.special != nil || oursIDs.contains(v.id) || copyOf[v.id] != nil ? 0 : gains[v.id]?.gain ?? 0 }
    func camera(_ v: VideoItem) -> String? { v.camera ?? cameras[v.id] }
    func codec(_ v: VideoItem) -> String? { codecs[v.id] ?? v.facts.codec }
    /// Where a video lives, in one word: Photos, its folder on the Mac, Files, Shared.
    func home(_ v: VideoItem) -> String {
        if v.place.isCopy { return "Shared" }
        guard let p = v.path else { return "Photos" }
        #if os(macOS)
        return URL(fileURLWithPath: p).deletingLastPathComponent().lastPathComponent
        #else
        return "Files"
        #endif
    }
    private func inSpot(_ v: VideoItem, _ s: Finding.Spot) -> Bool {
        switch s {
        case .downloads: return v.path?.contains("/Downloads/") == true
        case .whatsapp: return (v.path ?? v.fileName ?? "").localizedCaseInsensitiveContains("whatsapp") || whatsappIDs.contains(v.id)
        }
    }

    /// 0.9 (big library): while several of the three lists change in one go, the whole is worked out once, at the end.
    @ObservationIgnored private var indexHeld = false
    /// 0.9: videos that arrive in portions (500 from Photos, or every half second on the Mac) are worked in at most once a second.
    /// With 20 000 videos every portion used to work the whole list through again: 40 times, over 8 seconds in all.
    @ObservationIgnored private var indexedAt = Date.distantPast
    @ObservationIgnored private var indexOwed = false
    /// A portion arrived: `change` puts it into its list. The last portion of a look never comes this way, so it always counts at once.
    private func portion(_ change: () -> Void) {
        if Date().timeIntervalSince(indexedAt) >= 1 { change(); return }
        indexHeld = true; change(); indexHeld = false
        guard !indexOwed else { return }
        indexOwed = true
        // Should no further portion come for a while (a slow disk), what arrived is still listed a second later.
        Task { @MainActor [weak self] in try? await Task.sleep(for: .seconds(1)); guard let self, self.indexOwed else { return }; self.reindex() }
    }
    /// Where each video lies, for the rows that know only the place (old videos to remove, removed ones).
    @ObservationIgnored private var byPlace: [String: VideoItem] = [:]
    func item(at p: Place) -> VideoItem? { byPlace[p.key] }
    /// For the big-library check (`-many`): a portion as the real looks hand it in.
    func arrive(_ change: () -> Void) { portion(change) }

    /// The videos changed: everything that is worked out from all of them together, once.
    private func reindex() {
        if indexHeld { return }
        indexedAt = Date(); indexOwed = false
        let added = Set(fileItems.map(\.id))
        all = fileItems + macItems.filter { !added.contains($0.id) } + photoItems
        index = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        byPlace = Dictionary(all.map { ($0.place.key, $0) }, uniquingKeysWith: { a, _ in a })
        // The smaller copies this app made: the video says so itself, or it was noted here when it was made.
        // Only a noted video that is still there counts; and what a Photos video says itself goes before its name.
        // A file says it itself (its caption line is always read), so the note is asked for Photos videos only:
        // another file that lies at a noted path later is never taken for a copy.
        let noted = Set(made.map(\.new.key)).intersection(madeThere)
        let ours = Set(all.filter { ($0.isPhoto && noted.contains($0.place.key)) || (oursRead[$0.id] ?? $0.ours) }.map(\.id))
        oursIDs = ours
        // Old videos whose smaller copy exists: by that note, and by the same moment and length (a copy made on another device).
        // A cut video is no copy of the whole old one; and the old one must still be the video it was (same weight), not another at its path.
        var weight: [String: Int64] = [:]
        if !made.isEmpty { for v in all { weight[v.place.key] = v.facts.bytes } }
        let byOld = Find.madeOf(made.map { Find.Note(old: $0.old, oldBytes: $0.oldBytes ?? [], word: $0.word, whole: $0.whole != false, there: madeThere.contains($0.new.key)) }, weight: weight)
        let found = Find.haveSmallerCopy(all.map { Find.Seen(id: $0.id, date: $0.date, seconds: $0.facts.seconds, bytes: $0.facts.bytes, ours: ours.contains($0.id)) })
        let words = SizeChoice.allCases.map(\.word)
        var copies: [String: String] = [:]
        if !byOld.isEmpty || !found.isEmpty {
            for v in all where !ours.contains(v.id) {
                var w = byOld[v.place.key] ?? []
                for id in found[v.id] ?? [] {
                    // The size is the last size word in the copy's name ("Boat iPhone 2").
                    let name = (index[id]?.fileName).map { ($0 as NSString).deletingPathExtension } ?? ""
                    if let last = name.split(separator: " ").map(String.init).last(where: words.contains), !w.contains(where: { $0.hasPrefix(last) }) { w.append(last) }
                }
                if !w.isEmpty || found[v.id] != nil { copies[v.id] = w.joined(separator: ", ") }
            }
        }
        copyOf = copies
        // The same video twice. A copy the app holds of a shared video is not counted: it goes by itself.
        let plain = all.filter { !ours.contains($0.id) }
        var tw: [String: [String]] = [:], order: [String: (group: Int, rank: Int)] = [:], spare = Set<String>()
        for (n, g) in Find.twins(plain.filter { !$0.place.isCopy }.map { (id: $0.id, bytes: $0.facts.bytes, seconds: $0.facts.seconds) }).enumerated() {
            for id in g { tw[id] = g.filter { $0 != id } }
            // 0.6: which of them is the one to keep; the others carry the Remove button under Twice.
            let kept = Find.keepOrder(g.compactMap { id in index[id].map { Find.Twin(id: id, isPhoto: $0.isPhoto, path: $0.path) } })
            for (i, id) in kept.enumerated() { order[id] = (n, i); if i > 0 { spare.insert(id) } }
        }
        twinOf = tw; twinOrder = order; spareTwins = spare
        var g: [String: (bytes: Int64, fps: Double, gain: Int64)] = [:]
        for v in all { let f = known(v); if let o = gains[v.id], o.bytes == f.bytes, o.fps == f.fps { g[v.id] = o } else { g[v.id] = (f.bytes, f.fps, Find.gain(f)) } }
        gains = g
        var c = Counts(), cams: [String: Int] = [:], years: [Int: Int] = [:]
        let cal = Calendar.current
        c.copies = ours.count
        for v in plain {
            if Rules.isOldAndBig(date: v.date, bytes: v.facts.bytes) { c.oldAndBig += 1 }
            if Find.is4K(v.facts) { c.fourK += 1 }
            if Find.isLong(v.facts) { c.long += 1 }
            if Find.isOldFormat(codec(v)) { c.oldFormat += 1 }
            if v.screen { c.screen += 1 }
            if tw[v.id] != nil { c.twice += 1 }
            if v.isPhoto { c.photos += 1 } else { c.files += 1 }
            if inSpot(v, .downloads) { c.downloads += 1; c.downloadsBytes += v.facts.bytes }
            if inSpot(v, .whatsapp) { c.whatsapp += 1; c.whatsappBytes += v.facts.bytes }
            if let n = camera(v) { cams[n, default: 0] += 1 }
            if let d = v.date { years[cal.component(.year, from: d), default: 0] += 1 }
        }
        counts = c
        cameraList = cams.map { Named(name: $0.key, videos: $0.value) }.sorted { $0.videos != $1.videos ? $0.videos > $1.videos : $0.name < $1.name }
        yearList = years.map { Year(year: $0.key, videos: $0.value) }.sorted { $0.year > $1.year }
        let t = Find.trips(photoItems.filter { !ours.contains($0.id) }.compactMap { v in v.date.flatMap { d in v.coordinate.map { Find.Spot(date: d, lat: $0.latitude, lon: $0.longitude) } } })
        if t != trips { trips = t; nameTrips() }
        hay = [:]
        // A choice that is no longer there (its last video went) must not leave the list empty for no visible reason.
        // 0.6: the choices are kept between starts, so nothing is dropped before every video was read once.
        var f = finding
        let settled = settled
        if settled, let x = f.camera, cams[x] == nil { f.camera = nil }
        if settled, let x = f.year, years[x] == nil { f.year = nil }
        // The same trip with one video more or fewer is still that trip.
        // If its first video went, the trip that covers the same days; and if none does, the choice stays: the list then says why it is empty.
        if let x = f.trip { f.trip = t.first { $0.id == x.id } ?? t.first { $0.from <= x.to && $0.to >= x.from } ?? x }
        if settled, f.source == .files, c.files == 0 { f.source = .all }
        if settled, f.source == .photos, c.photos == 0 { f.source = .all }
        if f != finding { finding = f } else { relist() }
    }
    /// The search or a filter changed: which videos are listed, in what order, and what they add up to.
    private func relist() {
        let f = finding, cal = Calendar.current, text = f.text.trimmingCharacters(in: .whitespaces)
        let days: ClosedRange<Date>? = f.trip.map { cal.startOfDay(for: $0.from)...(cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: $0.to)) ?? $0.to) }
        var l = all.filter { v in
            if !f.copies, oursIDs.contains(v.id) { return false }
            if f.source == .files, v.isPhoto { return false }
            if f.source == .photos, !v.isPhoto { return false }
            if f.oldAndBig, !Rules.isOldAndBig(date: v.date, bytes: v.facts.bytes) { return false }
            if f.fourK, !Find.is4K(v.facts) { return false }
            if f.long, !Find.isLong(v.facts) { return false }
            if f.oldFormat, !Find.isOldFormat(codec(v)) { return false }
            if f.screen, !v.screen { return false }
            if f.twice, twinOf[v.id] == nil { return false }
            if let x = f.camera, camera(v) != x { return false }
            if f.album != nil, !albumIDs.contains(v.id) { return false }
            if let x = f.year, v.date.map({ cal.component(.year, from: $0) }) != x { return false }
            if let days, v.date.map(days.contains) != true { return false }
            if let x = f.spot, !inSpot(v, x) { return false }
            if !text.isEmpty, !Find.matches(text, folded: searchText(v)) { return false }
            return true
        }
        if f.twice { l.sort { let a = twinOrder[$0.id] ?? (.max, 0), b = twinOrder[$1.id] ?? (.max, 0); return a.group != b.group ? a.group < b.group : a.rank != b.rank ? a.rank < b.rank : $0.id < $1.id } }
        else if f.sort == .gain { l.sort { let a = gain($0), b = gain($1); return a != b ? a > b : $0.facts.bytes > $1.facts.bytes } }
        else { l.sort { $0.facts.bytes > $1.facts.bytes } }
        shown = l
        var sum: Int64 = 0, n = 0, bytes: Int64 = 0
        for v in l { bytes += v.facts.bytes; let x = gain(v); if x > 0 { sum += x; n += 1 } }
        could = sum; couldVideos = n; shownBytes = bytes
    }

    // MARK: Finding (0.5)

    /// Up to this many are ticked in one go: more would make the row of ticked videos above the sizes too long to use.
    static let tickLimit = 200
    /// What "Tick all" ticks: not a smaller copy of this app, not a video that has one already, and of the same video twice only the first.
    var tickable: [VideoItem] {
        var seen = Set(selected)
        return shown.filter { v in
            guard v.special == nil, !oursIDs.contains(v.id), copyOf[v.id] == nil else { return false }
            if let t = twinOf[v.id] { if !seen.isDisjoint(with: t) { return false }; seen.insert(v.id) }
            return true
        }
    }
    /// What the search looks through for one video, folded once and kept until the videos or a name change.
    private func searchText(_ v: VideoItem) -> String {
        if let h = hay[v.id] { return h }
        let h = Find.fold([title(v), v.fileName ?? "", v.path.map { _ in home(v) } ?? "", camera(v) ?? ""].joined(separator: " "))
        hay[v.id] = h; return h
    }
    func tickAll() {
        for v in tickable where !selected.contains(v.id) { guard selected.count < AppModel.tickLimit else { break }; selected.append(v.id) }
        if focus == nil { focus = selected.first }
    }
    func untickAll() { let here = Set(shown.map(\.id)); selected.removeAll(where: here.contains); if let f = focus, !selected.contains(f) { focus = selected.first } }
    func clearFinding() { albumIDs = []; finding = Finding() }

    // MARK: The same video twice: removing the one that is not needed (0.6)

    /// Under "Twice": this is not the one to keep, so its row has the Remove button.
    func isSpare(_ v: VideoItem) -> Bool { spareTwins.contains(v.id) && v.special == nil && v.facts.seconds > 0 }
    /// The row whose Remove button was pressed: the app asks first.
    var removeAsk: VideoItem?
    /// Where removed videos go, said before anything is removed.
    func whereGoes(_ p: [Place]) -> String {
        let photos = p.filter { if case .photos = $0 { true } else { false } }.count, files = p.count - photos
        var s: [String] = []
        if photos > 0 { s.append("Photos asks once more, and keeps \(photos == 1 ? "it" : "them") 30 days in Recently Deleted.") }
        if files > 0 {
            #if os(macOS)
            // Only a file on this Mac's own disk can be kept: the app's folder is there.
            let away = p.contains { if case .file(_, let path) = $0 { path.hasPrefix("/Volumes/") } else { false } }
            s.append(keepOld ? "Files are kept \(Trust.keepDays) days in the app, then go to the Trash." + (away ? " A file on another disk goes to the Trash at once." : "") : "Files go to the Trash.")
            #else
            s.append("Files go to Recently Deleted in the Files app.")
            #endif
        }
        return s.joined(separator: " ")
    }
    func removeWords(_ v: VideoItem) -> String {
        let stays = twins(v).first { !spareTwins.contains($0.id) } ?? twins(v).first
        return "“\(title(v))” in \(home(v)), \(Words.size(v.facts.bytes)). The same video stays in \(stays.map(home) ?? "its other place"). " + whereGoes([v.place])
    }
    /// Removes the second of the same video twice, after the question. Not before the app has made sure, in this very moment,
    /// that the other one is there, has the same weight and (two files) the same content, and is not the very same file.
    func removeTwin(_ v: VideoItem) async {
        // One at a time: two checks side by side could each lean on the video the other is about to remove.
        guard twinBusy == nil, !removingOld, isSpare(v), index[v.id] != nil else { return }
        twinBusy = v.id; defer { twinBusy = nil }
        if jobs.contains(where: { j in [.waiting, .running].contains(j.state) && j.clips.contains { $0.place == v.place } }) { message = "This video is still in the queue."; return }
        let others = twins(v).map(\.place), bytes = v.facts.bytes, place = v.place
        let same = await Task.detached(priority: .userInitiated) { () -> Place? in
            guard Library.exists(place), Library.bytes(place) == bytes else { return nil }
            for o in others where Library.exists(o) && Library.bytes(o) == bytes { if await Library.isOtherCopy(place, o) { return o } }
            return nil
        }.value
        // Comparing can take a while: looked at once more, in this moment.
        if jobs.contains(where: { j in [.waiting, .running].contains(j.state) && j.clips.contains { $0.place == place } }) { message = "This video is still in the queue."; return }
        let safe = same.map { Library.exists($0) && Library.bytes($0) == bytes } ?? false
        guard safe else {
            let cloud = ([place] + others).contains { if case .photos = $0 { true } else { Library.isCloudOnly($0) } }
            message = "Nothing was removed: the app could not make sure that the same video is still in the other place." + (cloud ? " It compares the two videos themselves; one that is only in iCloud cannot be read here." : "")
            photosChanged = true; loadPhotos(); return
        }
        let who = teller([place])
        let took = await Library.removeTelling([place], keep: keepOld), gone = took.map(\.place)
        guard !gone.isEmpty else { message = "Nothing was removed."; return }
        count(Totals(bytes: bytes, videos: 1))
        noteGone(took, who); forget(gone); refreshKept()
        changeHistory { History.removed($0, gone, day: Date()) }
    }
    /// 0.7, "Back to the new videos" at the question about the old ones: the card shows the new videos with their buttons again.
    func lookAgain(_ run: [Job]) {
        let ids = Set(run.map(\.id))
        jobs = jobs.map { j in var j = j; if ids.contains(j.id), j.asked == 1 { j.asked = 0 }; return j }
    }
    /// The video whose second copy is being checked and removed right now: its button says so.
    private(set) var twinBusy: String?
    /// Removed videos leave the lists at once, and no card offers them again.
    func forget(_ gone: [Place]) {
        // 0.9 (big library): asked from a table, and the list worked out once. With 20 000 videos, 200 leaving took over 2 seconds.
        let gone = Set(gone)
        for i in jobs.indices {
            let mine = jobs[i].clips.map(\.place).filter { gone.contains($0) && jobs[i].oldGone?.contains($0) != true }
            if !mine.isEmpty { jobs[i].oldGone = (jobs[i].oldGone ?? []) + mine }
        }
        #if os(macOS)
        macGone.formUnion(macItems.filter { gone.contains($0.place) }.map(\.id))
        #endif
        indexHeld = true
        fileItems.removeAll { gone.contains($0.place) }; macItems.removeAll { gone.contains($0.place) }; photoItems.removeAll { gone.contains($0.place) }
        indexHeld = false; reindex()
        tidySelection()
    }
    #if os(macOS)
    // MARK: Old files kept 30 days (0.6, Mac)

    private(set) var keptOld: [KeptOld] = []
    var keptBytes: Int64 { keptOld.reduce(0) { $0 + $1.bytes } }
    /// Also sends to the Trash what was kept for 30 days: at the start, when the app comes to the front, and when the page opens.
    func refreshKept() { let was = keptOld; keptOld = Library.sweepKept(); noteKeptGone(was) }
    /// Back to its folder. Says where it is when that was not possible, or why it failed; nil = it is back where it was.
    func putBack(_ k: KeptOld) -> String? {
        do {
            let u = try Library.putBack(k); putBackIDs.insert(k.id); refreshKept(); macRead = .distantPast; lookThroughMac()
            if !k.from.isEmpty { let from = k.from; changeHistory { History.back($0, [.file(bookmark: Data(), path: from)]) } }
            let was = URL(fileURLWithPath: k.from).deletingLastPathComponent().path
            return k.from.isEmpty || u.deletingLastPathComponent().path != was ? "Its old folder could not be used. “\(u.lastPathComponent)” is now in the folder \(u.deletingLastPathComponent().lastPathComponent)." : nil
        } catch { return "“\(k.name)” could not be put back. \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)" }
    }
    /// "Remove now": to the Trash.
    func removeKept(_ l: [KeptOld]) -> String? {
        let stuck = Library.dropKept(l); refreshKept()
        return stuck.isEmpty ? nil : stuck.count == 1 ? "“\(stuck[0].name)” could not be moved to the Trash." : "\(stuck.count) videos could not be moved to the Trash."
    }
    #else
    func refreshKept() {}
    #endif
    /// An album as filter: its videos are read once, when it is chosen.
    func pick(album a: Album?) { albumIDs = a.map { Library.albumVideos($0.id) } ?? []; finding.album = a; relist() }
    /// "Lisbon · 20 – 27 Dec 2026"; without a name while Apple has not been asked, or does not know the place.
    func word(_ t: Find.Trip) -> String {
        let cal = Calendar.current, same = cal.isDate(t.from, inSameDayAs: t.to)
        let days = same ? t.from.formatted(.dateTime.day().month(.abbreviated).year()) : (t.from..<t.to).formatted(.interval.day().month(.abbreviated).year())
        return [tripNames[t.id], days].compactMap { $0 }.joined(separator: " · ")
    }
    private var naming = false
    /// Asks Apple for the place of each trip, one after the other, newest first; what was asked once is kept.
    private func nameTrips() {
        guard !naming, !AppModel.isDemo else { return }
        naming = true
        let asked = trips.map(\.id)
        Task { [weak self] in
            for t in (self?.trips ?? []).prefix(30) {
                guard let self else { return }
                if self.tripNames[t.id] != nil { continue }
                let key = String(format: "%.2f,%.2f", t.lat, t.lon)
                if let n = self.placeCache[key] { self.tripNames[t.id] = n; continue }
                if let p = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: t.lat, longitude: t.lon)).first, let n = p.locality ?? p.name {
                    self.placeCache[key] = n; self.hay = [:]; UserDefaults.standard.set(self.placeCache, forKey: "places"); self.tripNames[t.id] = n
                }
            }
            self?.naming = false
            // Trips that came while this ran are named next; without internet it is tried again when the app comes to the front.
            if let self, self.trips.prefix(30).contains(where: { self.tripNames[$0.id] == nil }), self.trips.map(\.id) != asked { self.nameTrips() }
        }
    }
    private func loadAlbums() {
        guard photoAccess == .authorized || photoAccess == .limited else { return }
        Task.detached(priority: .utility) { [weak self] in
            let l = Library.albums()
            let wa = l.filter { $0.title.localizedCaseInsensitiveContains("whatsapp") }.reduce(into: Set<String>()) { $0.formUnion(Library.albumVideos($1.id)) }
            let chosen = await self?.finding.album, now = chosen.map { Library.albumVideos($0.id) }
            await MainActor.run {
                guard let self else { return }
                self.albums = l; self.whatsappIDs = wa
                // The chosen album may have got or lost videos, or be gone.
                if let chosen, self.finding.album == chosen { if l.contains(where: { $0.id == chosen.id }) { self.albumIDs = now ?? [] } else { self.albumIDs = []; self.finding.album = nil } }
                self.reindex()
            }
        }
    }
    /// A new video was saved: noted, so it is left out of the list and its old one says "Smaller copy made".
    private func noteMade(_ j: Job, _ place: Place) {
        made.removeAll { $0.new == place }
        var weight: [String: Int64] = [:]
        for v in all { weight[v.place.key] = v.facts.bytes }
        let cut = j.isPartOnly
        made.append(Made(old: j.clips.map(\.place.key), new: place, word: j.choice.word + (j.clips.count > 1 ? " (joined)" : ""),
                         oldBytes: j.clips.map { c in weight[c.place.key].flatMap { $0 > 0 ? $0 : nil } ?? Library.bytes(c.place) }, newBytes: Library.bytes(place), whole: !cut))
        madeThere.insert(place.key); Library.keep(made: made); reindex()
    }
    /// A saved video got a new name: in Photos it is another video now, a file has another path.
    private func noteMoved(_ old: Place, to new: Place) {
        guard old != new, let i = made.firstIndex(where: { $0.new == old }) else { return }
        made[i].new = new; madeThere.insert(new.key); Library.keep(made: made); reindex()
    }
    /// Which noted videos are still where they were saved (one may have been removed in Photos or the Finder). At most every five minutes.
    private func checkMade(now: Bool = false) {
        let l = made
        guard !l.isEmpty, now || Date().timeIntervalSince(madeChecked) > 20 else { return }
        madeChecked = Date()
        Task.detached(priority: .utility) { [weak self] in
            let there = Library.stillThere(l)
            await MainActor.run {
                guard let self else { return }
                // Noted while the check ran: still counted as there.
                let now = there.union(self.made.filter { !l.contains($0) }.map(\.new.key))
                if now != self.madeThere { self.madeThere = now; self.reindex() }
            }
        }
    }

    // MARK: Formats and cameras of Photos videos (0.5)

    private struct PhotoFact: Codable { var codec: String?; var fps: Double?; var camera: String?; var ours: Bool? }
    private let photoFactsFile = Library.support.appendingPathComponent("photo-facts.json")
    private func readPhotoFacts() {
        guard !AppModel.isDemo, let d = try? Data(contentsOf: photoFactsFile), let l = try? JSONDecoder().decode([String: PhotoFact].self, from: d) else { return }
        for (id, f) in l { if let c = f.codec { codecs[id] = c }; if let r = f.fps { rates[id] = r }; if let c = f.camera { cameras[id] = c }; if let o = f.ours { oursRead[id] = o } }
    }
    private func keepPhotoFacts() {
        guard !AppModel.isDemo else { return }
        // Everything known is kept, also while the Photos videos are not all read yet (a queue that goes on right after the start).
        var l: [String: PhotoFact] = [:]
        for id in Set(codecs.keys).union(cameras.keys).union(oursRead.keys) where id.hasPrefix("photo:") { l[id] = PhotoFact(codec: codecs[id], fps: rates[id], camera: cameras[id], ours: oursRead[id]) }
        let file = photoFactsFile
        Task.detached(priority: .utility) { do { try JSONEncoder().encode(l).write(to: file, options: .atomic) } catch { Library.notKept("what the app read of your Photos videos", error) } }
    }
    /// How far the app is with reading the format and camera of every Photos video; nil when it is not reading.
    private(set) var learning: (done: Int, of: Int)?
    private var learner: Task<Void, Never>?
    private var askedAll = Set<String>()
    /// Photos does not say how a video is packed or which camera made it: each video that lies on this device is opened once,
    /// quietly, one after the other, and what it says is kept. Old format and Camera then know every video, not only those seen.
    private func learnAll() {
        guard learner == nil, !AppModel.isDemo else { return }
        let todo = photoItems.filter { codecs[$0.id] == nil && !askedAll.contains($0.id) }
        guard !todo.isEmpty else { return }
        learner = Task(priority: .utility) { [weak self] in
            var n = 0, fresh = false, told = Date()
            for v in todo {
                guard let self, !Task.isCancelled else { return }
                self.askedAll.insert(v.id); n += 1
                if self.codecs[v.id] == nil, case .photos(let id) = v.place {
                    let f = await Library.format(photo: id)
                    if let c = f.codec { self.codecs[v.id] = c; fresh = true }
                    if let r = f.fps { self.rates[v.id] = r }
                    if let c = f.camera { self.cameras[v.id] = c }
                    if let o = f.ours { self.oursRead[v.id] = o }
                }
                if n % 100 == 0 { self.learning = (n, todo.count) }
                // The list is brought up to date now and then, not at every video: with a big library each time costs a moment.
                if fresh, Date().timeIntervalSince(told) > 6 { fresh = false; told = Date(); self.keepPhotoFacts(); self.reindex() }
            }
            guard let self else { return }
            self.learning = nil; self.learner = nil
            if fresh { self.keepPhotoFacts(); self.reindex() }
        }
    }

    func item(_ id: String) -> VideoItem? { index[id] }
    var picked: [VideoItem] { selected.compactMap { index[$0] } }
    func title(_ v: VideoItem) -> String { edits[v.id]?.name ?? ownTitle(v) }
    /// A place name that was asked for once is known for every video made there.
    func ownTitle(_ v: VideoItem) -> String { placeNames[v.id] ?? v.coordinate.flatMap { placeCache[String(format: "%.2f,%.2f", $0.latitude, $0.longitude)] } ?? v.title }
    private var placeCache = (UserDefaults.standard.dictionary(forKey: "places") as? [String: String]) ?? [:]

    func toggle(_ v: VideoItem) {
        if v.special == Library.cloudWord {
            #if os(macOS)
            if fetchingFiles[v.id] != nil { message = "This video is being fetched. You can tick it as soon as it is on this Mac." } else { fetchAsk = v }
            #else
            message = "This video is only in the cloud. Open it once in Files; then it can be made smaller here."
            #endif
            return
        }
        if let why = v.special { message = "\(why) videos lose what makes them special when they are made smaller, so the app leaves them as they are."; return }
        if let i = selected.firstIndex(of: v.id) { selected.remove(at: i); if focus == v.id { focus = selected.first } }
        else { selected.append(v.id); focus = v.id }
    }
    func askForPhotos() async {
        photoAccess = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        loadPhotos()
    }
    func loadPhotos() {
        guard !AppModel.isDemo else { return }
        photoAccess = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard photoAccess == .authorized || photoAccess == .limited, !loading, photosChanged else { return }
        loading = true; photosChanged = false
        if watch == nil { watch = PhotosWatch { [weak self] in Task { @MainActor in self?.photosChanged = true } } }
        let first = photoItems.isEmpty
        loader = Task.detached(priority: .userInitiated) { [weak self] in
            await Library.photos { items, over in
                guard let self else { return }
                if over { self.photoItems = items } else if first { self.portion { self.photoItems += items } }
                if over {
                    self.loading = false; self.photosRead = true
                    self.tidySelection()
                    self.loadAlbums(); self.learnAll(); self.checkMade(now: true)
                }
            }
        }
    }
    #if os(macOS)
    // MARK: The videos on this Mac

    private var macKeys: [String: VideoItem] = [:]
    private var macTask: Task<Void, Never>?
    private var macRead = Date.distantPast
    /// Removed while a look was under way: it must not come back with that look.
    private var macGone = Set<String>()
    static var home: URL { getpwuid(getuid()).flatMap { $0.pointee.pw_dir }.map { URL(fileURLWithPath: String(cString: $0), isDirectory: true) } ?? .homeDirectory }

    /// Opens the kept folders. One that is not there now (a disk not connected) stays in the list and is named.
    private func openMacFolders() {
        for f in macFolders { f.url?.stopAccessingSecurityScopedResource() }
        if AppModel.isDemo { macFolders = (LaunchArg.value("-mac")?.split(separator: ";") ?? []).map { let u = URL(fileURLWithPath: String($0), isDirectory: true); return MacFolder(name: u.lastPathComponent, path: u.path, mark: Data(), url: AppModel.there(u) ? u : nil) }; return }
        var renewed = false
        macFolders = ((UserDefaults.standard.data(forKey: "macFolders")).flatMap { try? JSONDecoder().decode([MacFolder].self, from: $0) } ?? []).map { f in
            var f = f, stale = false
            if let u = try? URL(resolvingBookmarkData: f.mark, options: [.withSecurityScope, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale), u.startAccessingSecurityScopedResource() {
                if AppModel.there(u) { f.url = u } else { u.stopAccessingSecurityScopedResource() }
                // 0.9: the Mac says this folder's permission is ageing: it is written anew while the folder still opens.
                if f.url != nil, let d = Library.renewed(u, stale: stale, "“\(f.name)”") { f.mark = d; renewed = true }
            }
            return f
        }
        if renewed { UserDefaults.standard.set(try? JSONEncoder().encode(macFolders), forKey: "macFolders") }
    }
    private static func there(_ u: URL) -> Bool { (try? u.checkResourceIsReachable()) == true }
    private func keepMacFolders(_ l: [MacFolder]) {
        if !AppModel.isDemo { UserDefaults.standard.set(try? JSONEncoder().encode(l), forKey: "macFolders") }
        macTask?.cancel(); macLoading = false; macFirst = true; openMacFolders(); macRead = .distantPast
    }
    /// One window of the system: the home folder is already chosen, one click is enough. Another folder or disk is added to it.
    /// `start`: the folder the window opens at (the place where WhatsApp keeps its videos).
    func chooseMacFolder(at start: URL? = nil) {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.allowsMultipleSelection = true
        p.directoryURL = start ?? (macFolders.isEmpty ? AppModel.home : URL(fileURLWithPath: "/Volumes")); p.prompt = "Show Videos"; p.showsHiddenFiles = start != nil
        p.message = macFolders.isEmpty ? "Click Show Videos to list every video in your home folder. Or choose another folder or disk first." : "Choose one more folder or disk to look through."
        guard p.runModal() == .OK, !p.urls.isEmpty else { return }
        let new = p.urls.compactMap { u in (try? u.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)).map { MacFolder(name: u.path == AppModel.home.path ? "Home folder" : u.lastPathComponent, path: u.path, mark: $0) } }
        if new.count < p.urls.count { message = "The app was not allowed to remember that folder. Please choose it again." }
        guard !new.isEmpty else { return }
        keepMacFolders(macFolders.filter { f in !new.contains { $0.path == f.path } } + new); lookThroughMac()
    }
    func dropMacFolder(_ f: MacFolder) {
        keepMacFolders(macFolders.filter { $0.path != f.path })
        macItems.removeAll { v in if case .file(_, let p) = v.place { !macFolders.contains { p.hasPrefix($0.path == "/" ? "/" : $0.path + "/") } } else { false } }
        macUnread = []; macLeft = Walk.Left(); tidySelection(); lookThroughMac()
    }
    /// A disk was connected or taken away. Only then are missing folders tried again: asking for a sleeping network disk could hold up the app.
    func disksChanged() {
        settleSecond(); if case .history = sheet { lookAtHistory() }
        guard !macFolders.isEmpty else { return }
        let before = macFolders.map { $0.url != nil }; openMacFolders()
        if before != macFolders.map({ $0.url != nil }) { macTask?.cancel(); macLoading = false; macRead = .distantPast; macFirst = true; lookThroughMac() }
    }
    /// Again when the app comes to the front, at most every five minutes, or at once when a folder came or went.
    func lookThroughMac() {
        guard !macFolders.isEmpty, !macLoading else { return }
        guard Date().timeIntervalSince(macRead) > 300 else { return }
        macLoading = true; macRead = Date(); macGone = []
        let roots = macFolders.compactMap(\.url), have = macKeys; if macItems.isEmpty { macFirst = true }
        macTask = Task.detached(priority: .userInitiated) { [weak self] in
            await Library.mac(roots, have: have) { items, over, keys, unread, silent, left in
                guard let self, !Task.isCancelled else { return }
                let items = items.filter { !Library.isKept($0.place) }
                if over { self.macLeft = left; self.macItems = items.filter { !self.macGone.contains($0.id) }.map { v in v.special == Library.cloudWord ? self.fetched[v.id].flatMap { Library.isCloudOnly($0.place) ? nil : $0 } ?? v : v }; self.macKeys = keys; self.macUnread = Array(Set(unread)).sorted(); self.macSilent = silent; self.macLoading = false; self.macFirst = false; self.macReadOnce = true; self.tidySelection(); self.reindex() }
                else { let there = Set(self.macItems.map(\.id)); let new = items.filter { !there.contains($0.id) && !self.macGone.contains($0.id) }; if !new.isEmpty { self.portion { self.macItems += new } } }
            }
        }
    }

    // MARK: A video that is only in the cloud

    private var fetchTasks: [String: Task<Void, Never>] = [:]
    /// Loads the video onto this Mac; then its row is like any other and can be ticked.
    func fetch(_ v: VideoItem) {
        guard v.special == Library.cloudWord, fetchTasks[v.id] == nil, case .file(let b, let path) = v.place else { return }
        let u = Library.url(b, path: path)
        guard Library.hasRoom(toFetch: v.facts.bytes, at: u) else { message = "There is not enough free space on this Mac to fetch this video (\(Words.size(v.facts.bytes)))."; return }
        fetchingFiles[v.id] = 0
        fetchTasks[v.id] = Task { [weak self] in
            var fault: String?
            do { try await Library.fetch(v.place) { p in Task { @MainActor in if self?.fetchingFiles[v.id] != nil { self?.fetchingFiles[v.id] = p } } } }
            catch { fault = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
            guard let self else { return }
            self.fetchingFiles[v.id] = nil; self.fetchTasks[v.id] = nil
            if Task.isCancelled { return }
            if let fault { self.message = "The video could not be fetched. \(fault)"; return }
            // Now it can be read: its length, picture size and format.
            guard let fresh = await Library.item(file: u) else { self.message = "The video is on this Mac now, but it cannot be read as a video."; return }
            self.fetched[v.id] = fresh
            if let i = self.macItems.firstIndex(where: { $0.id == v.id }) { self.macItems[i] = fresh }
        }
    }
    /// Fetched while the app runs: a look through the Mac that began before must not show them as "in the cloud" again.
    private var fetched: [String: VideoItem] = [:]
    func stopFetch(_ v: VideoItem) { fetchTasks[v.id]?.cancel() }
    #endif
    /// How far each fetch from the cloud is (Mac): 0 = no figure yet.
    var fetchingFiles: [String: Double] = [:]
    /// The row of a cloud video was clicked: the app asks before it loads gigabytes.
    var fetchAsk: VideoItem?
    private func tidySelection() {
        selected.removeAll { index[$0] == nil }; if let f = focus, index[f] == nil { focus = selected.first }
    }

    // MARK: Shared from another app

    private var taking = false
    private var takeAgain = false
    /// Takes what the Share button left in the box. A video that is also in Photos is taken from there, so its old one can be removed.
    func takeShared() async {
        guard let box = Library.inbox else { return }
        if taking { takeAgain = true; return }
        taking = true; defer { taking = false }
        Inbox.sweep(box)
        repeat {
            takeAgain = false
            let entries = Inbox.waiting(box)
            if entries.isEmpty { continue }
            if photoAccess == .authorized || photoAccess == .limited { loadPhotos(); await loader?.value }
            var ids: [String] = [], bad = 0, shut = 0
            for e in entries {
                if let b = e.bookmark {
                    var stale = false
                    if let u = try? URL(resolvingBookmarkData: b, bookmarkDataIsStale: &stale) {
                        if let v = await Library.item(file: u) { if u.startAccessingSecurityScopedResource() { heldFolders.append(u) }; take(v); ids.append(v.id) } else { shut += 1 }
                    } else { shut += 1 }
                    try? FileManager.default.removeItem(at: e.folder)
                } else if let f = e.file, let v = await Library.item(file: f) {
                    if let t = Inbox.twin(bytes: v.facts.bytes, seconds: v.facts.seconds, in: photoItems.map { ($0.id, $0.facts.bytes, $0.facts.seconds) }) {
                        ids.append(t); try? FileManager.default.removeItem(at: e.folder)
                    } else if let kept = try? Inbox.keep(e, in: Library.shared), let k = await Library.item(file: kept) { take(k); ids.append(k.id) }
                    else { message = "The shared video could not be taken over. It is tried again the next time the app opens."; }
                } else { bad += 1; try? FileManager.default.removeItem(at: e.folder) }
            }
            if !ids.isEmpty { clearFinding(); tab = 0 }
            for id in ids {
                guard let v = item(id) else { continue }
                if v.special != nil { toggle(v) } else if !selected.contains(id) { selected.append(id); focus = id }
            }
            if shut > 0 { message = "\(shut == 1 ? "One shared video" : "\(shut) shared videos") could not be opened. Choose \(shut == 1 ? "it" : "them") with Add videos instead." }
            if bad > 0 { message = [shut > 0 ? message : nil, bad == 1 ? "One shared file could not be read as a video." : "\(bad) shared files could not be read as videos."].compactMap { $0 }.joined(separator: " ") }
        } while takeAgain
    }
    private func take(_ v: VideoItem) { if !fileItems.contains(where: { $0.id == v.id }) { fileItems.append(v) } }
    /// Shared videos that were not made smaller yet are still there after a restart.
    func listCopies() async {
        for u in Inbox.copies(Library.shared) { if let v = await Library.item(file: u) { take(v) } }
    }
    /// The cross on a shared video: only the app's own copy goes.
    func dropCopy(_ v: VideoItem) {
        guard case .file(_, let path) = v.place, v.place.isCopy else { return }
        if jobs.contains(where: { j in [.waiting, .running].contains(j.state) && j.clips.contains { $0.place == v.place } }) { message = "This video is still in the queue."; return }
        Inbox.dropCopy(path, in: Library.shared); fileItems.removeAll { $0.id == v.id }; tidySelection()
    }

    func add(files urls: [URL], tick: Bool = true) async {
        var found: [URL] = []
        for u in urls {
            let held = u.startAccessingSecurityScopedResource()
            if (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                found += await Task.detached {
                    var l: [URL] = []; let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants])
                    while let f = e?.nextObject() as? URL { if Library.isVideo(f) { l.append(f) } }
                    return l
                }.value
            } else { found.append(u) }
            if held, !found.contains(u) { heldFolders.append(u) } else if held { heldFolders.append(u) }
        }
        var bad = 0, new: [VideoItem] = [], have = Set(fileItems.map(\.id))
        for u in found {
            let id = "file:" + u.path
            if have.insert(id).inserted { if let v = await Library.item(file: u) { new.append(v) } else { bad += 1; continue } }
        }
        let there = Set(fileItems.map(\.id)); fileItems += new.filter { !there.contains($0.id) }
        if tick, found.count <= 20 { for u in found { let id = "file:" + u.path; if let v = item(id), v.special == nil, !selected.contains(id) { selected.append(id); focus = id } } }
        if bad > 0 { message = bad == 1 ? "One file could not be read as a video." : "\(bad) files could not be read as videos." }
        else if found.isEmpty { message = "There are no videos in that folder." }
    }
    private var heldFolders: [URL] = []

    /// The place name of a Photos video, asked for only when its row is seen, one at a time.
    private var asking = Set<String>()
    func nameByPlace(_ v: VideoItem) async {
        guard let c = v.coordinate, edits[v.id]?.name == nil, asking.count < 40, asking.insert(v.id).inserted else { return }
        let key = String(format: "%.2f,%.2f", c.latitude, c.longitude)
        var name = placeCache[key]
        if name == nil, let p = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: c.latitude, longitude: c.longitude)).first {
            name = p.locality ?? p.name; if let name { placeCache[key] = name; hay = [:]; UserDefaults.standard.set(placeCache, forKey: "places") }
        }
        if let name { placeNames[v.id] = name; hay[v.id] = nil }
        asking.remove(v.id)
    }

    /// Formats of Photos videos, learned when their rows are seen.
    private var codecs: [String: String] = [:]
    private var askedCodec = Set<String>()
    /// Pictures a second of Photos videos (Photos itself does not say): learned with the format, and when a video is made.
    private var rates: [String: Double] = [:]
    /// The cameras of Photos videos, learned the same way.
    private var cameras: [String: String] = [:]
    func learnFormat(_ v: VideoItem) async {
        guard case .photos(let id) = v.place, codecs[v.id] == nil else { return }
        // Rows that only fly past ask nothing, and only a few ask at a time.
        repeat { try? await Task.sleep(for: .milliseconds(300)); if Task.isCancelled { return } } while askedCodec.count >= 4
        guard askedCodec.insert(v.id).inserted else { return }
        let f = await Library.format(photo: id)
        if let c = f.codec { codecs[v.id] = c }
        if let r = f.fps { rates[v.id] = r }
        if let c = f.camera { cameras[v.id] = c }
        if let o = f.ours { oursRead[v.id] = o }
        if f.codec != nil || f.camera != nil { indexSoon() }
        askedCodec.remove(v.id)
    }
    /// Something was learned about single videos (a row was seen, a video was made): the filters, the camera list and the search
    /// are brought up to date a moment later, once for all of them, and what was learned is kept.
    @ObservationIgnored private var indexing: Task<Void, Never>?
    private func indexSoon() {
        guard indexing == nil else { return }
        indexing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self else { return }
            self.indexing = nil; self.keepPhotoFacts(); self.reindex()
        }
    }
    func format(_ v: VideoItem) -> String { Words.format(v.facts, codec: codecs[v.id]) }
    /// What the ticked videos become in this size, when it is the same for all of them.
    func newFormat(_ c: SizeChoice) -> String? {
        let all = Set(picked.map { (try? plan($0, c).get()).map(Words.newFormat) }); return all.count == 1 ? all.first! : all.isEmpty ? nil : (c == .under ? "" : c.line + " · ") + Words.newFormat(nil)
    }

    // MARK: Sizes

    /// The whole video with what the app has learned about it (the rate of a Photos video).
    func known(_ v: VideoItem) -> VideoFacts { var f = v.facts; if let r = rates[v.id] { f.fps = r }; return f }
    func facts(_ v: VideoItem) -> VideoFacts { readFacts(v).fast(edits[v.id]?.fast) }
    /// The part of the old video that is read: cut, at its own speed. This is the old weight a job carries: the engine
    /// counts the speed of a time-lapse itself, and a joined video has no time-lapse.
    func readFacts(_ v: VideoItem) -> VideoFacts {
        let f = known(v)
        guard let e = edits[v.id] else { return f }
        return f.cut(to: (e.to ?? f.seconds) - e.from)
    }
    /// 0.8: cut, turned or a time-lapse: made also when nothing is won.
    func isEdited(_ v: VideoItem) -> Bool { clip(v).from > 0 || clip(v).to != nil || turn(v) != nil || fast(v) != nil }
    /// Quarter turns to the right and the speed of a time-lapse for this video; nil = as it is.
    func turn(_ v: VideoItem) -> Int? { let t = Edits.turns(edits[v.id]?.turn ?? 0); return t == 0 ? nil : t }
    func fast(_ v: VideoItem) -> Int? { let f = edits[v.id]?.fast ?? 1; return f > 1 ? f : nil }
    /// The speeds a time-lapse of this video may have: at least two seconds must be left of the kept part.
    func speeds(_ v: VideoItem) -> [Int] { let k = known(v), e = edits[v.id]; return Edits.speeds(for: (e?.to ?? k.seconds) - (e?.from ?? 0)) }
    /// One quarter turn to the right.
    func turnRight(_ id: String) { var e = edits[id] ?? Edit(); e.turn = Edits.turns(e.turn + 1); edits[id] = e }
    func setFast(_ id: String, _ speed: Int) { var e = edits[id] ?? Edit(); e.fast = max(1, speed); edits[id] = e }
    /// "turned right · 4× time-lapse, 0:30 without sound" for this video; "" when it is as it was.
    func editWords(_ v: VideoItem) -> String {
        var w = [Edits.turnWord(turn(v))]
        if let f = fast(v) { w.append("\(Edits.fastWord(f)), \(Words.time(facts(v).seconds)) without sound") }
        return w.filter { !$0.isEmpty }.joined(separator: " · ")
    }
    func plan(_ v: VideoItem, _ c: SizeChoice, thirty t: Bool? = nil) -> Result<Plan, PlanError> { Rules.plan(facts(v), c, limitMB: Double(limitMB), mustBeSmaller: !isEdited(v), thirty: t ?? thirty) }
    func total(_ c: SizeChoice) -> Int64 { picked.reduce(0) { $0 + ((try? plan($1, c).get().bytes) ?? 0) } }
    var oldTotal: Int64 { picked.reduce(0) { $0 + $1.facts.bytes } }
    /// Two ticked sizes that give the same video count once: only one of them is made.
    var newTotal: Int64 {
        picked.reduce(0) { sum, v in
            var seen: [Plan] = []
            for c in SizeChoice.allCases where sizes.contains(c) { if let p = try? plan(v, c).get(), !seen.contains(p) { seen.append(p) } }
            return sum + seen.reduce(0) { $0 + $1.bytes }
        }
    }
    /// Best, iPad and iPhone only limit how big the picture may be. For the ticked videos this size gives exactly the same new video as that smaller one.
    func sameAs(_ c: SizeChoice) -> SizeChoice? {
        let lower: [SizeChoice] = c == .best ? [.iphone, .ipad] : c == .ipad ? [.iphone] : c == .light ? [.memory] : []
        guard !lower.isEmpty, !picked.isEmpty else { return nil }
        let mine = picked.map { try? plan($0, c).get() }
        guard mine.contains(where: { $0 != nil }) else { return nil }
        return lower.first { l in picked.map { try? plan($0, l).get() } == mine }
    }
    func toggle(_ c: SizeChoice) {
        if sizes.contains(c) { sizes.remove(c) }
        else if let twin = sizes.first(where: { sameAs(c) == $0 || sameAs($0) == c || (sameAs(c) != nil && sameAs(c) == sameAs($0)) }) { message = "\(c.word) and \(twin.word) give exactly the same video here, because the picture of the old one is not bigger. One of them is enough." }
        else if sizes.count < 2 { sizes.insert(c) }
        else { message = "Two sizes at most. Take one off first." }
    }
    var canAdd: Bool { !picked.isEmpty && !sizes.isEmpty && newTotal > 0 }

    // MARK: The queue

    func clip(_ v: VideoItem) -> Clip { Clip(id: v.id, place: v.place, from: edits[v.id]?.from ?? 0, to: edits[v.id]?.to) }

    func addToQueue() {
        let (new, left, same) = newJobs(for: picked, sizes: sizes)
        guard !new.isEmpty else { return }
        put(new)
        if left > 0 { message = "\(left) \(left == 1 ? "copy was" : "copies were") left out: already small enough, or the limit is too low." }
        else if same > 0 { message = "\(same) \(same == 1 ? "copy was" : "copies were") left out: both sizes would give the same video." }
    }
    /// The jobs for these videos in these sizes, as one run; and how many copies were left out (nothing to win, or twice the same video).
    private func newJobs(for videos: [VideoItem], sizes: Set<SizeChoice>) -> (jobs: [Job], left: Int, same: Int) {
        let run = UUID(); var new: [Job] = [], left = 0, same = 0
        for v in videos { var before: [Plan] = []; for c in SizeChoice.allCases where sizes.contains(c) {
            guard case .success(let p) = plan(v, c) else { left += 1; continue }
            // Two sizes that come out the same: once is enough.
            if before.contains(p) { same += 1; continue }; before.append(p)
            new.append(Job(run: run, clips: [clip(v)], name: name(title(v), c), tags: edits[v.id]?.tags ?? [], choice: c, limitMB: limitMB, oldBytes: readFacts(v).bytes, planBytes: p.bytes))
            let n = new.count - 1
            new[n].before = format(v); new[n].after = after(p, turn(v), fast(v)); new[n].thirty = thirty; new[n].turn = turn(v); new[n].fast = fast(v)
            // (For "time left" a time-lapse counts with the length that is read, not the short one that is written.)
            new[n].seconds = facts(v).seconds * Double(fast(v) ?? 1)
        } }
        return (new, left, same)
    }
    /// What a new video will be, with its turn and speed: "Full HD · HEVC · MOV · turned right".
    private func after(_ p: Plan?, _ turn: Int?, _ fast: Int?) -> String { [Words.newFormat(p), Edits.words(turn: turn, fast: fast)].filter { !$0.isEmpty }.joined(separator: " · ") }
    /// 0.8, the Finder's right-click "Make Video Smaller": these files (and the videos in these folders) go into the queue
    /// in this size at once; with no size they are ticked in the list, so the size is chosen in the app.
    /// What is ticked in the window stays as it is.
    func take(fromFinder urls: [URL], size: SizeChoice?) async {
        await add(files: urls, tick: size == nil)
        let sent = fileItems.filter { v in
            guard case .file(_, let p) = v.place else { return false }
            return urls.contains { p == $0.path || p.hasPrefix($0.path + "/") }
        }.filter { $0.special == nil }
        guard let size else {
            tab = 0
            // (More than 20 are not ticked for him: the list shows them all, without search or filter, and this says so.)
            clearFinding()
            if !sent.isEmpty, message == nil, !sent.contains(where: { selected.contains($0.id) }) { message = "\(sent.count) videos from the Finder are in the list. Tick the ones to make smaller." }
            return
        }
        // As "Tick all": not a smaller copy of this app, not a video that has one already, the same video only once;
        // and not one that waits or runs in this size already (the right-click chosen twice).
        let busy = Set((running + waiting).filter { $0.choice == size && $0.test != true && $0.clips.count == 1 }.flatMap { $0.clips.map(\.id) })
        var seen = busy
        let mine = sent.filter { v in
            guard !oursIDs.contains(v.id), copyOf[v.id] == nil, !busy.contains(v.id) else { return false }
            if let t = twinOf[v.id] { if !seen.isDisjoint(with: t) { return false }; seen.insert(v.id) }
            return true
        }
        let (new, left, _) = newJobs(for: mine, sizes: [size])
        if !new.isEmpty { jobs += new; askForNotices(); go() }
        if sent.isEmpty { message = "The Finder sent no video the app can make smaller." }
        else if mine.isEmpty { message = "Nothing went into the queue: \(sent.count == 1 ? "the video is" : "the videos are") a smaller copy, or made smaller already, or waiting in \(size.word)." }
        else if new.isEmpty { message = "Nothing went into the queue: \(mine.count == 1 ? "the video is" : "the videos are") already small enough for \(size.word)." }
        else if left > 0 || mine.count < sent.count {
            let out = left + sent.count - mine.count
            message = "\(out) of \(sent.count) videos stayed out of the queue: a smaller copy, made smaller already, waiting, or small enough for \(size.word)."
        }
    }
    private func name(_ base: String, _ c: SizeChoice) -> String { "\(base) \(c.word)" }

    /// 0.8: the picture at this moment of the video, saved as a photo: a Photos video gets it in Photos, with its date and
    /// place; a file gets a HEIC file in the folder for new files. Turned the way the video is turned here.
    func saveStill(_ v: VideoItem, at seconds: Double, turn: Int? = nil) async {
        guard !stillBusy else { return }
        stillBusy = true; defer { stillBusy = false }
        do {
            let o = try await Library.open(v.place)
            let picture = try await Compressor.still(o.asset, at: seconds, turn: turn ?? self.turn(v) ?? 0)
            let made = await Compressor.madeAt(o.asset)
            let date = (v.date ?? made).map { $0.addingTimeInterval(seconds) }
            let spot = v.coordinate.map { (lat: $0.latitude, lon: $0.longitude) }
            let place = spot == nil ? await Compressor.coordinate(o.asset) : spot
            stillSaved = try await Library.save(still: picture, of: v.place, name: Edits.stillName(title(v), at: seconds), date: date, place: place)
        } catch { message = "The still picture could not be saved: " + ((error as? LocalizedError)?.errorDescription ?? error.localizedDescription) }
    }
    /// A new name and tags for a video in the queue: for every size of it that is not saved yet.
    func rename(_ id: UUID, _ base: String, tags: [String]) { rename([(id, base, tags)]) }
    /// 0.7: several videos at once (one name for a whole run). `tags` nil = each video keeps its tags.
    /// The saved ones are renamed together, so Photos asks once for all of them.
    func rename(_ all: [(id: UUID, base: String, tags: [String]?)]) {
        var todo: [(ids: [UUID], base: String, tags: [String]?)] = [], tooLate = false
        // 0.8: the queue is written down once for all of them, not once for every video (hundreds took a while).
        var now = jobs
        for x in all {
            let done = Queue.saved(now, x.id, saving: saving)
            let group = Queue.groups(now).first { $0.contains { $0.id == x.id } } ?? []
            let r = Queue.rename(now, x.id, to: x.base, tags: x.tags ?? (group.isEmpty ? [] : Queue.leader(group).tags), saving: saving) { $0.word }
            now = r.jobs
            // Finished and being written to its place in this very moment: too late for now.
            if r.late > done.count { tooLate = true }
            if !done.isEmpty { todo.append((done.map(\.id), x.base, x.tags)); for j in done where lastKnown[j.id] == nil { lastKnown[j.id] = j } }
        }
        if now != jobs { jobs = now }
        if tooLate { late = "One size is being saved just now, under the old name. Give the name once more when it is done." }
        guard !todo.isEmpty else { return }
        // One after the other: a second name given quickly must find what the first one left, not save the same video twice.
        let before = renameTask
        renames += 1; renaming = true
        renameTask = Task { [weak self] in
            await before?.value
            await self?.renameSaved(todo)
            guard let self else { return }
            self.renames -= 1; self.renaming = self.renames > 0
            if self.renames == 0 { self.lastKnown = [:] }
        }
    }
    private var renameTask: Task<Void, Never>?
    private var renames = 0
    /// The jobs being renamed, as last known: the card may be closed while the names are still given.
    private var lastKnown: [UUID: Job] = [:]
    /// First copies in Photos that still wait to be removed after a rename; kept, so a closed app does not forget them.
    private var spareOwed: [String] {
        get { UserDefaults.standard.stringArray(forKey: "spareOwed") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "spareOwed") }
    }
    /// At the start: the app was closed while it gave a new name, and the copy with the old name is still in Photos.
    func settleSpares() async {
        guard !AppModel.isDemo, photoAccess == .authorized || photoAccess == .limited else { return }
        let left = spareOwed.filter { Library.photo($0) != nil }; spareOwed = []
        guard !left.isEmpty else { return }
        let gone = await Library.remove(left.map { .photos(id: $0) })
        if gone.count < left.count { await say(left.count - gone.count == 1 ? "A copy with the old name is still in Photos, from the last time a name was given." : "\(left.count - gone.count) copies with the old name are still in Photos, from the last time a name was given.") }
    }
    /// A message for the user; with a page open it waits until the page is gone (the system refuses an alert under a page).
    func say(_ text: String) async {
        if sheet != nil { late = [late, text].compactMap { $0 }.joined(separator: " "); return }
        try? await Task.sleep(for: .milliseconds(700))
        if sheet != nil { late = [late, text].compactMap { $0 }.joined(separator: " ") } else { message = [message, text].compactMap { $0 }.joined(separator: " ") }
    }
    #if os(macOS)
    /// Mac: the keyword on a new video in Photos, and (0.7) its name as the title and its tags as keywords.
    /// On its own, so a question of the system never holds up the queue. `dropped`: tags that were taken off.
    private func keyword(_ job: UUID?, _ place: Place?, dropped: [String] = []) {
        guard !AppModel.isDemo, case .photos(let id)? = place else { return }
        // Written down first: if the app is closed before Photos answered, it is asked again at the next start.
        let j = job.flatMap { id in jobs.first { $0.id == id } ?? lastKnown[id] }
        PhotosKeyword.owe(id, title: j?.name, tags: j?.tags ?? [], dropped: dropped)
        // One after the other: each asks Photos on the main thread, and a Photos that does not answer is not asked again in this run.
        let before = keywordTask
        keywordTask = Task { [weak self] in
            await before?.value
            if await PhotosKeyword.give(id, dropped: dropped) {
                guard let self else { return }
                for j in self.jobs where j.made == place && j.note == "Saved, without the keyword" { self.set(j.id) { $0.note = "" } }
                return
            }
            // Renamed meanwhile: this copy is gone, and the new one is asked for on its own.
            if let job { self?.set(job) { if $0.made == place, $0.note.isEmpty { $0.note = "Saved, without the keyword" } } }
            if let a = PhotosKeyword.takeAdvice() { await self?.say(a) }
        }
    }
    private var keywordTask: Task<Void, Never>?
    /// At the start: videos whose keyword Photos has not taken yet, and first copies a rename left behind.
    func settleKeywords() {
        guard !AppModel.isDemo, photoAccess == .authorized || photoAccess == .limited else { return }
        for id in PhotosKeyword.owed() { if Library.photo(id) == nil { PhotosKeyword.settle(id) } else { keyword(nil, .photos(id: id)) } }
    }
    #endif
    /// Saved videos are being renamed: their card waits.
    var renaming = false
    /// A new name after the run: the saved video itself is renamed, each size of it.
    private func renameSaved(_ todo: [(ids: [UUID], base: String, tags: [String]?)]) async {
        var notes: [String] = [], spare: [Place] = []
        for (ids, base, wanted) in todo { for id in ids {
            // As it is now, not as it was when the name was typed.
            // The card may be closed meanwhile: the name is still given, from what was last known of the video.
            guard var j = jobs.first(where: { $0.id == id }) ?? lastKnown[id], j.state == .done, let made = j.made else { continue }
            let new = name(base, j.choice), tags = wanted ?? j.tags
            guard new != j.name || tags != j.tags else { continue }
            let dropped = j.tags.filter { t in !tags.contains { $0.caseInsensitiveCompare(t) == .orderedSame } }
            do {
                let r = try await Library.rename(made, base: base, word: j.choice.word, nameChanged: new != j.name, tags: tags, dropped: dropped, tagsChanged: tags != j.tags)
                set(id) { $0.name = r.name ?? new; $0.tags = tags; $0.made = r.place; if r.spare != nil, $0.note == "Saved, without the keyword" { $0.note = "" } }
                noteMoved(made, to: r.place)
                j.name = r.name ?? new; j.tags = tags; j.made = r.place
                // 0.7: its second copy gets the name too, or waits under the new name.
                // (Its second copy may have been finished while the video was renamed: read once more.)
                if let now = jobs.first(where: { $0.id == id }) { j.second = now.second }
                // (After the card was closed the copy is written down only in the history.)
                else if let s = history.lazy.flatMap(\.videos).first(where: { $0.id == id })?.second { j.second = s }
                await moveSecond(&j, from: made, notes: &notes)
                lastKnown[id] = j; notePast(j)
                if let s = r.spare { spare.append(s); if case .photos(let old) = s { spareOwed.append(old) } }
                if !r.note.isEmpty, !notes.contains(r.note) { notes.append(r.note) }
                #if os(macOS)
                // 0.7: the title and the keywords in Photos follow the name and the tags.
                keyword(id, r.place, dropped: r.spare == nil ? dropped : [])
                #endif
            } catch { notes.append("\(j.name) keeps its name: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)") }
        } }
        // The first copies in Photos go, all in one question of Photos. A no leaves both, and the app says so.
        if !spare.isEmpty {
            let gone = await Library.remove(spare)
            // Answered, yes or no: nothing is owed any more.
            let asked = spare.compactMap { if case .photos(let id) = $0 { id } else { nil } }
            spareOwed.removeAll { asked.contains($0) }
            #if os(macOS)
            for case .photos(let id) in gone { PhotosKeyword.settle(id) }
            #endif
            if gone.count < spare.count { notes.append(spare.count - gone.count == 1 ? "The copy with the old name is still in Photos" : "\(spare.count - gone.count) copies with the old name are still in Photos") }
        }
        photosChanged = true
        if !notes.isEmpty { await say(notes.map { $0.hasSuffix(".") ? $0 : $0 + "." }.joined(separator: " ")) }
    }
    /// Where a new video was saved, in words for its row.
    func whereSaved(_ j: Job) -> String? {
        switch j.made {
        case .photos?:
            let day = j.clips.first.flatMap { item($0.id)?.date }?.formatted(.dateTime.day().month(.abbreviated).year())
            return day.map { "In Photos, beside the old one: \($0)" } ?? "In Photos, beside the old one"
        case .file(_, let p)?:
            #if os(macOS)
            return "In the folder " + URL(fileURLWithPath: p).deletingLastPathComponent().lastPathComponent
            #else
            return "In Files, in Compress"
            #endif
        case nil: return nil
        }
    }
    /// Told when the name sheet is gone: an alert under an open sheet is refused by the system.
    var late: String?
    /// Being written to its place just now: too late for another name.
    private var saving = Set<UUID>()

    func addJoined(_ order: [VideoItem], name n: String) {
        // (Turn and time-lapse are for one video: a joined one is counted, and made, without them.)
        let run = UUID(); let old = order.reduce(Int64(0)) { $0 + readFacts($1).bytes }
        let planned = { (v: VideoItem, c: SizeChoice) -> Int64 in
            let cut = self.clip(v).from > 0 || self.clip(v).to != nil
            return (try? Rules.plan(self.readFacts(v), c, limitMB: Double(self.limitMB), mustBeSmaller: !cut, thirty: false).get().bytes) ?? self.readFacts(v).bytes
        }
        var tags: [String] = []; for v in order { for t in edits[v.id]?.tags ?? [] where !tags.contains(t) { tags.append(t) } }
        let new = SizeChoice.allCases.filter(sizes.contains).map { c in
            Job(run: run, clips: order.map(clip), name: name(n, c), tags: tags, choice: c, limitMB: limitMB, oldBytes: old, planBytes: min(order.reduce(Int64(0)) { $0 + planned($1, c) }, old, c == .under ? Int64(limitMB) * 1_000_000 : .max))
        }.map { j in var j = j; j.before = "\(order.count) videos joined"; j.after = Words.newFormat(nil); j.seconds = order.reduce(0) { $0 + readFacts($1).seconds }; return j }   // joined videos keep all pictures: their rates may differ
        put(new)
    }
    private func put(_ new: [Job]) {
        jobs += new; selected = []; focus = nil; edits = [:]; tab = 1
        askForNotices(); go()
    }
    /// The system's question whether the app may show notices, once, when the first video goes into the queue.
    private func askForNotices() { if noticeWhenDone, !AppModel.isDemo { Notice.ask() } }

    // MARK: A test minute (0.6)

    /// The video in front is long enough for a test minute, and a size is ticked.
    var canTest: Bool { focus.flatMap(item).map { v in v.special == nil && !sizes.isEmpty && Trust.testPiece(from: clip(v).from, to: clip(v).to ?? known(v).seconds) != nil } ?? false }
    /// One minute from the middle of the video in front, in every ticked size: made and saved like any video, to look at
    /// before the whole one is made. The ticks stay as they are, and its old video is never offered for removal.
    /// True when it went into the queue.
    @discardableResult func addTestMinute() -> Bool {
        guard let v = focus.flatMap(item), v.special == nil, let piece = Trust.testPiece(from: clip(v).from, to: clip(v).to ?? known(v).seconds) else { return false }
        let run = UUID(), whole = readFacts(v), part = known(v).cut(to: Trust.testSeconds).fast(fast(v))
        // "Under": the minute gets its share of the limit, so it looks the way the whole video will.
        let share = Double(limitMB) * Trust.testSeconds / max(whole.seconds, Trust.testSeconds)
        var new: [Job] = [], before: [Plan] = []
        for c in SizeChoice.allCases where sizes.contains(c) {
            guard case .success(let p) = Rules.plan(part, c, limitMB: c == .under ? share : Double(limitMB), mustBeSmaller: false, thirty: thirty), !before.contains(p) else { continue }
            before.append(p)
            var j = Job(run: run, clips: [Clip(id: v.id, place: v.place, from: piece.from, to: piece.to)], name: name(title(v) + " test", c), tags: [], choice: c, limitMB: limitMB, oldBytes: known(v).cut(to: Trust.testSeconds).bytes, planBytes: p.bytes)
            j.before = format(v); j.after = after(p, turn(v), fast(v)); j.thirty = thirty; j.seconds = Trust.testSeconds; j.test = true; j.turn = turn(v); j.fast = fast(v)
            if c == .under { j.limit = share }
            new.append(j)
        }
        guard !new.isEmpty else { message = "A test minute cannot be made here: the limit is too low for this video."; return false }
        jobs += new; askForNotices(); go()
        return true
    }

    // MARK: Try again (0.6)

    var failed: [Job] { jobs.filter { $0.state == .failed } }
    /// The failed sizes (of this run, or all of them) wait once more, at the end of the queue, as a run of their own.
    func retryFailed(_ run: [Job]? = nil) { jobs = Queue.retry(jobs, only: run.map { Set($0.map(\.id)) }, run: UUID()); go() }

    var running: [Job] { jobs.filter { $0.state == .running } }
    var waiting: [Job] { jobs.filter { $0.state == .waiting } }
    /// Videos, not copies.
    var open: Int { Queue.groups(jobs).filter { Queue.state($0) != .done }.count }
    /// How far a running size is, and how far its fetch from iCloud.
    func part(_ j: Job) -> Double { parts[j.id] ?? 0 }
    func fetching(_ j: Job) -> Double? { fetchings[j.id] }

    /// How many videos are made at the same time (0.6: "Two videos at once").
    var lanes: Int { twoAtOnce ? 2 : 1 }
    /// Nothing is being made just now.
    var idle: Bool { live.isEmpty }
    /// How long the whole queue still needs, in seconds. nil while that cannot be said: just started, paused,
    /// or a queue kept by an older version (it does not know how long its videos are).
    var timeLeft: Double? {
        guard !paused, !live.isEmpty else { return nil }
        return Trust.timeLeft(running: running.map { ($0.seconds ?? 0, parts[$0.id] ?? 0, worked[$0.id]?.time ?? 0) }, waiting: waiting.map { $0.seconds ?? 0 }, pace: pace, lanes: lanes)
    }

    /// Starts as many waiting sizes as there are free places: one, or two with "Two videos at once".
    func go() {
        // Waiting for the charger, and it is in by now (or the switch was turned off): go on at once, not at the next look.
        if pausedByPower, chargerIn() { resume(); return }
        if pausedByHeat, cooled() { resume(); return }
        guard !paused, Queue.next(jobs) != nil else { return }
        if lowBattery() { holdForPower(); return }
        if tooHot() { holdForHeat(); return }
        while live.count < lanes, let j = Queue.next(jobs) {
            if live.isEmpty { wake() }
            set(j.id) { $0.state = .running }
            stretch.insert(j.id)
            live[j.id] = Task { [weak self] in
                guard let self else { return }
                let on = await self.work(j)
                self.live[j.id] = nil
                if on { self.go() }
                if self.live.isEmpty { self.rested() }
            }
        }
    }
    private func wake() {
        #if os(iOS)
        BackgroundRun.shared.begin(self)
        UIApplication.shared.isIdleTimerDisabled = true
        #else
        if activity == nil { activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Making videos smaller") }
        #endif
        watchPower()
    }
    private func rested() {
        // The notice first: once the background time is given back, the system may stop the app at any moment.
        // So the time is given back only when the system has taken the notice, and only if nothing runs again by then.
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
        // (Waiting for the charger: that notice gives the time back itself.)
        if !pausedByPower, !pausedByHeat { tellDone { [weak self] in if let self, self.live.isEmpty, !self.pausedByPower, !self.pausedByHeat { BackgroundRun.shared.end(done: self.open == 0) } } }
        #else
        if !pausedByPower, !pausedByHeat { tellDone {} }
        // (Not while it waits to cool down: asleep, the Mac would never look again.)
        if !pausedByHeat { if let activity { ProcessInfo.processInfo.endActivity(activity) }; activity = nil }
        #endif
        loadPhotos()
        // The video chip was taken away: try again by itself while the app is in front.
        guard open > 0, !paused, breaks < 4 * lanes else { return }
        #if os(iOS)
        guard UIApplication.shared.applicationState == .active else { return }
        #endif
        Task { try? await Task.sleep(for: .seconds(2)); go() }
    }
    /// The app is the one the user is looking at.
    private var inFront: Bool {
        #if os(iOS)
        UIApplication.shared.applicationState == .active
        #else
        NSApp.isActive
        #endif
    }
    /// 0.6: nothing is left to make. Said by a notice when the app is not in front; in front, the card with the questions says it.
    private func tellDone(then: @escaping @MainActor @Sendable () -> Void) {
        guard Queue.next(jobs) == nil, !stretch.isEmpty else { then(); return }
        let mine = jobs.filter { stretch.contains($0.id) }; stretch = []
        let done = mine.filter { $0.state == .done }, bad = mine.filter { $0.state == .failed }.count
        guard noticeWhenDone, !AppModel.isDemo, !inFront, !done.isEmpty || bad > 0 else { then(); return }
        var words: [String] = []
        if !done.isEmpty { words.append("\(done.count) new \(done.count == 1 ? "video" : "videos"), \(Words.size(done.reduce(0) { $0 + $1.newBytes })) in all") }
        if bad > 0 { words.append("\(bad) could not be made") }
        Notice.tell("The queue is done", words.joined(separator: " · "), then: then)
    }
    func pause() { paused = true; for h in handles.values { h.pause() }; for id in worked.keys { worked[id]?.last = nil } }
    func systemPause() { if !paused { pausedBySystem = true; pause() } }
    func cameToFront() {
        breaks = 0; checkMade(); if trips.prefix(30).contains(where: { tripNames[$0.id] == nil }) { nameTrips() }
        checkPower(); refreshKept(); settleLater(); settleSecond(); if case .history = sheet { lookAtHistory() }
        if pausedBySystem { resume() } else { go() }
    }
    func resume() {
        // "Go on anyway" without the charger: the user's word counts until the charger was in.
        if pausedByPower, !chargerIn() { powerOverride = true }
        // The same for the heat: the user's word counts until the device has cooled down.
        if pausedByHeat, !cooled() { heatOverride = true }
        paused = false; pausedBySystem = false; pausedByPower = false; pausedByHeat = false; queueFromSpare = false
        for h in handles.values { h.resume() }
        if !live.isEmpty { wake() }
        go()
        #if os(macOS)
        // (The wait to cool down kept the Mac awake; with nothing running now, it may sleep again.)
        if live.isEmpty, let activity { ProcessInfo.processInfo.endActivity(activity); self.activity = nil }
        #endif
    }
    /// Stops these running sizes and leaves them out; the next one starts.
    func stop(_ ids: [UUID]) {
        let ids = ids.filter { handles[$0] != nil }
        guard !ids.isEmpty else { return }
        if ids.allSatisfy(saving.contains) { message = "This video is finished and being saved just now. It can no longer be stopped."; return }
        for id in ids where !saving.contains(id) { set(id) { $0.state = .skipped; $0.note = "Stopped" }; handles[id]?.stop(); openers[id]?.cancel() }
        // Stop also ends a pause, so the next one starts. Not while the queue waits for the charger,
        // and not while another video is paused beside it (two at once): that one stays paused.
        if paused, !pausedByPower, !pausedByHeat, handles.keys.allSatisfy(ids.contains) { paused = false; pausedBySystem = false; for h in handles.values { h.resume() } }
    }
    func remove(_ j: Job) { if j.state == .waiting { jobs.removeAll { $0.id == j.id } } }
    func move(_ id: UUID, onto t: UUID) { jobs = Queue.move(jobs, id, onto: t) }
    func set(_ id: UUID, _ f: (inout Job) -> Void) { if let i = jobs.firstIndex(where: { $0.id == id }) { f(&jobs[i]) } }

    // MARK: Low battery (0.6)

    /// The battery is low, the charger is not in, and the user has not said "go on anyway".
    private func lowBattery() -> Bool {
        let p = Power.now()
        if p.plugged || p.level == nil { powerOverride = false }
        guard stopOnLowBattery, !powerOverride, Trust.mustWait(level: p.level, plugged: p.plugged) else { return false }
        batteryAt = Int(((p.level ?? 0) * 100).rounded()); return true
    }
    private func holdForPower() {
        guard !pausedByPower else { return }
        pausedByPower = true; pause(); watchPower()
        // While it waits, the device may sleep and the screen may go dark: waiting must not use the battery up.
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
        let rest: @MainActor @Sendable () -> Void = { [weak self] in if let self, self.pausedByPower { BackgroundRun.shared.end(done: false) } }
        if noticeWhenDone, !AppModel.isDemo, !inFront { Notice.tell("Waiting for the charger", "The battery is at \(batteryAt) %. Open the app at the charger and the queue goes on.", then: rest) } else { rest() }
        #else
        if noticeWhenDone, !AppModel.isDemo, !inFront { Notice.tell("Waiting for the charger", "The battery is at \(batteryAt) %. The queue goes on when the charger is in.") }
        if let activity { ProcessInfo.processInfo.endActivity(activity) }; activity = nil
        #endif
    }
    /// Waiting for the charger ends when it is in (or the battery cannot be read, or the switch was turned off, or the
    /// battery was charged well over the limit while the app slept), not when the level creeps back over the limit by a point.
    private func chargerIn() -> Bool {
        let p = Power.now()
        if let l = p.level, pausedByPower { batteryAt = Int((l * 100).rounded()) }
        return !stopOnLowBattery || Trust.mayGoOn(level: p.level, plugged: p.plugged)
    }
    /// Looked at when the queue starts, three times a minute while it runs or waits for the charger, and when the app comes to the front.
    func checkPower() {
        // "Go on anyway" ends with the charger in, and with the queue it was said for.
        let p = Power.now()
        if p.plugged || p.level == nil || (live.isEmpty && Queue.next(jobs) == nil) { powerOverride = false }
        if pausedByPower { if chargerIn() { resume() } }
        else if !paused, !live.isEmpty || Queue.next(jobs) != nil, lowBattery() { holdForPower() }
        // 0.9: and the heat, in the same looks (and at once when the device says its heat changed).
        if live.isEmpty && Queue.next(jobs) == nil { heatOverride = false; heatTold = false }
        if pausedByHeat { if cooled() { resume() } }
        else if !paused, !live.isEmpty || Queue.next(jobs) != nil, tooHot() { holdForHeat() }
    }

    // MARK: Pause when hot (0.9, his pick 4)

    /// The device is hot, and the user has not said "go on anyway".
    private func tooHot() -> Bool {
        let h = Power.heat()
        if !Trust.tooHot(h) { heatOverride = false }
        guard pauseWhenHot, !heatOverride, Trust.tooHot(h) else { return false }
        heatAt = h; return true
    }
    private func holdForHeat() {
        guard !pausedByHeat else { return }
        pausedByHeat = true; pause(); watchPower()
        // While it waits, the screen may go dark. iPhone and iPad may sleep too; the Mac stays awake (0.9, second reviewer):
        // asleep it would never look again, and a queue left alone overnight would not go on by itself. Idle, it cools down.
        let word = Trust.heatWord(heatAt), device = Library.deviceWord
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
        let rest: @MainActor @Sendable () -> Void = { [weak self] in if let self, self.pausedByHeat { BackgroundRun.shared.end(done: false) } }
        if noticeWhenDone, !AppModel.isDemo, !inFront { Notice.tell("Waiting to cool down", "This \(device) is \(word). Open the app when it has cooled down and the queue goes on.", then: rest) } else { rest() }
        #else
        // (Also when the wait begins between two videos or before the first one: then nothing had asked for it yet.)
        if activity == nil { activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Waiting to cool down") }
        // Said once for a queue, not at every round of hot and cool.
        if noticeWhenDone, !AppModel.isDemo, !inFront, !heatTold { heatTold = true; Notice.tell("Waiting to cool down", "This \(device) is \(word). The queue goes on by itself when it has cooled down.") }
        #endif
    }
    /// Waiting for the heat ends when the device is back at "warm" or cooler, or the switch was turned off.
    private func cooled() -> Bool {
        let h = Power.heat()
        if pausedByHeat, Trust.tooHot(h) { heatAt = h }
        return !pauseWhenHot || !Trust.tooHot(h)
    }
    private func watchPower() {
        guard powerTask == nil else { return }
        powerTask = Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(20))
                guard let self else { return }
                self.checkPower()
                if self.live.isEmpty, !self.pausedByPower, !self.pausedByHeat { self.powerTask = nil; return }
            }
        }
    }

    /// A running size got further: how far, and the time it was really worked on (a pause or a sleeping device is not counted).
    private func moved(_ id: UUID, _ p: Double) {
        let now = Date()
        if let w = worked[id], let last = w.last { worked[id] = (w.time + min(now.timeIntervalSince(last), 30), now) } else { worked[id] = (worked[id]?.time ?? 0, now) }
        parts[id] = p; told()
        // (Pull-the-plug test: the app is ended here with a new video half written, or with a second size of a video just begun.)
        if p >= 0.5 { Plug.at("half") }
        if Plug.waits(for: "size2"), let j = jobs.first(where: { $0.id == id }), jobs.contains(where: { $0.id != id && $0.run == j.run && $0.clips == j.clips && $0.state == .done }) { Plug.at("size2") }
    }

    private var savingNow = false
    /// Makes one video. False = stop here for now (the app was put away by the system).
    private func work(_ j: Job) async -> Bool {
        let h = Handle(); handles[j.id] = h; parts[j.id] = 0; fetchings[j.id] = nil; worked[j.id] = nil
        // Paused in the moment between being chosen and beginning.
        if paused { h.pause() }
        set(j.id) { $0.state = .running }
        // (Second review round: a mark "being saved" from an earlier try of this video must not live on. It names a file
        // name; if another video took that name since, a later start could take that file for this video's new one.)
        Library.saving(j.id, nil)
        defer { handles[j.id] = nil; parts[j.id] = nil; fetchings[j.id] = nil; worked[j.id] = nil; openers[j.id] = nil }
        let tmp = Library.temp.appendingPathComponent(j.id.uuidString + ".mov")
        defer { try? FileManager.default.removeItem(at: tmp) }
        do {
            var held: [OpenVideo] = [], pieces: [Piece] = []
            // Tests and pictures: `-fail:<part of a name>` lets those videos fail.
            if AppModel.isDemo, let f = LaunchArg.value("-fail"), j.name.localizedCaseInsensitiveContains(f) { throw EngineError.broken("The video could not be read.") }
            if case .file? = j.clips.first?.place { _ = try Library.newFolder() }
            guard Library.hasRoom(for: j.planBytes) else { throw EngineError.broken("There is not enough free space.") }
            // 0.9: and the disk the new video will land on, before a minute is spent on making it.
            if let no = Library.landing(for: j, way: Library.SaveWay(beside: besideOld, tag: tagNew)) { throw EngineError.broken(no) }
            for c in j.clips {
                let o = Task { try await Library.open(c.place) { p in Task { @MainActor in if self.handles[j.id] === h { self.fetchings[j.id] = p < 1 ? p : nil; self.told() } } } }
                openers[j.id] = o
                let v = try await o.value
                if h.isStopped { throw EngineError.stopped }
                fetchings[j.id] = nil; held.append(v)
                pieces.append(try await Piece(asset: v.asset, from: c.from, to: c.to))
            }
            openers[j.id] = nil
            if h.isStopped { throw EngineError.stopped }
            var only: String?
            for p in pieces where only == nil {
                if pieces.count > 1, await Compressor.isHDR(p) { only = "HDR: the full colours are only in the old one" }
                else if await Compressor.hasMoreSounds(p) { only = "The second sound track is only in the old one" }
            }
            set(j.id) { $0.onlyOld = only }
            if j.clips.count == 1, let v = item(j.clips[0].id), let c = await Compressor.codec(pieces[0].asset) {
                codecs[v.id] = c
                // The rate with the format, also when the making fails or is stopped: the row never asks again.
                if let r = try? await Compressor.facts(pieces[0].asset, bytes: 0).fps, r > 0 { rates[v.id] = r }
                indexSoon()
                let f = format(v); set(j.id) { $0.before = f }
            }
            let bytes = try await Compressor.make(pieces, choice: j.choice, limitMB: j.limit ?? Double(j.limitMB), oldBytes: j.oldBytes, out: tmp, handle: h, mustBeSmaller: !j.isEdited, thirty: j.thirty ?? false, turn: j.turn ?? 0, fast: j.fast ?? 1) { p in
                Task { @MainActor in if self.handles[j.id] === h { self.moved(j.id, p) } }
            }
            withExtendedLifetime(held) {}
            // How fast this device makes videos: for "time left" of those that wait.
            if let w = worked[j.id]?.time, w > 1, let s = j.seconds, s > 0 { pace = pace.map { ($0 + w / s) / 2 } ?? w / s }
            // Read from the new video itself, not from the plan.
            let new = AVURLAsset(url: tmp)
            if let f = try? await Compressor.facts(new, bytes: bytes) {
                // "half the pictures": said from what the two videos really have.
                var fewer = ""
                if j.clips.count == 1, let was = try? await Compressor.facts(pieces[0].asset, bytes: 0).fps, was > 0 {
                    rates[j.clips[0].id] = was
                    if j.thirty == true, f.fps > 0 { fewer = Words.fewer(Int((was / f.fps).rounded())) }
                }
                set(j.id) { $0.after = [Words.format(f), fewer, Edits.words(turn: j.turn, fast: j.fast)].filter { !$0.isEmpty }.joined(separator: " · ") }
            }
            // 0.6: what the new video kept of the old one (date, place, length), and how much of its detail, read from the two videos.
            var long = 0.0
            for p in pieces { if let r = p.range { long += r.duration.seconds } else { long += (try? await p.asset.load(.duration).seconds) ?? 0 } }
            // 0.8: a time-lapse is as many times shorter; a turned picture is not measured against the one that lies as it did.
            let speed = Double(pieces.count == 1 ? max(1, j.fast ?? 1) : 1)
            var kept = await Compressor.kept(old: pieces[0].asset, new: new, seconds: long / speed)
            if pieces.count == 1, Edits.turns(j.turn ?? 0) == 0 { kept.detail = await Compressor.detailKept(old: pieces[0].asset, new: new, from: pieces[0].range?.start.seconds ?? 0, seconds: long, speed: speed) }
            // One video is saved at a time: two that end together under the same name would both find that name free.
            while savingNow { try? await Task.sleep(for: .milliseconds(100)) }
            savingNow = true; defer { savingNow = false }
            // Stopped in the last moment, after the video itself was finished.
            guard jobs.first(where: { $0.id == j.id })?.state == .running else { throw EngineError.stopped }
            // The name may have been changed since it was started.
            saving.insert(j.id); defer { saving.remove(j.id) }
            Plug.at("made")   // (pull-the-plug test: finished in its temporary place, not yet moved to its folder)
            let (made, note) = try await Library.save(tmp, job: jobs.first { $0.id == j.id } ?? j, way: Library.SaveWay(beside: besideOld, tag: tagNew))
            if commentNew { Library.comment(made, Words.comment(j.choice.word, old: j.oldBytes, new: bytes, day: Date())) }
            // Date and place count as Photos or the Finder shows them for the saved video.
            let seen = Library.keptWhereSaved(made, old: j.clips[0].place)
            if seen.photos { kept.date = seen.date; kept.place = seen.place } else if let d = seen.date { kept.date = d && kept.date != false }
            set(j.id) { $0.state = .done; $0.newBytes = bytes; $0.made = made; $0.note = note; $0.kept = kept }
            Plug.at("queued")   // (pull-the-plug test: the queue knows the new video; no other note does yet)
            breaks = 0
            noteMade(jobs.first { $0.id == j.id } ?? j, made)
            // 0.7: written into the history, and its second copy is made when a folder or disk for it is chosen.
            if let now = jobs.first(where: { $0.id == j.id }) { notePast(now); owe(now, made) }
            // 0.9 (pull-the-plug test): the mark "being saved" went as soon as the queue knew the new video. Ended right
            // then, the app never wrote the note of new videos, the History line and the owed second copy. Now the mark
            // stays until those notes are written; a start that still finds it writes them again.
            Library.settled([j.id])
            #if os(macOS)
            keyword(j.id, made)
            #endif
        } catch EngineError.stopped { set(j.id) { $0.state = .skipped; $0.note = "Stopped" } }
        catch EngineError.interrupted { breaks += 1; set(j.id) { $0.state = .waiting }; return false }
        catch EngineError.refused(let r) { set(j.id) { $0.state = .skipped; $0.note = r.words } }
        catch EngineError.notSmaller { set(j.id) { $0.state = .skipped; $0.note = Refusal.alreadySmall.words } }
        catch EngineError.noPicture { set(j.id) { $0.state = .failed; $0.note = Refusal.unreadable.words } }
        catch EngineError.broken(let s) { set(j.id) { $0.state = .failed; $0.note = s } }
        catch { set(j.id) { $0.state = .failed; $0.note = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription } }
        return true
    }
    private func told() {
        #if os(iOS)
        let run = running
        // (A run that waits a week for its question is not part of what is being made.)
        let live = jobs.filter { $0.askAt == nil }
        BackgroundRun.shared.tell(name: run.first?.name ?? "", running: run.count, waiting: waiting.count, done: live.filter { $0.state == .done }.count, all: live.count,
                                  part: run.reduce(0.0) { $0 + (fetchings[$1.id].map { $0 * 0.3 } ?? (0.3 + (parts[$1.id] ?? 0) * 0.7)) }, left: timeLeft.map(Words.left))
        #endif
    }
    private func saveJobs() {
        guard let d = try? JSONEncoder().encode(jobs) else { Library.say("The queue could not be written down"); return }
        do { try d.write(to: jobsFile, options: .atomic) } catch { message = "The queue could not be kept: \(error.localizedDescription)"; Library.notKept("the queue", error) }
    }

    // MARK: After a run

    /// 0.7: a run whose question waits a week is left out until its day (`clock` lets the card come back when the day is there).
    var asked: [Job] { _ = clock; return Queue.runToAsk(jobs, now: Date()) }
    var stage: Int { asked.map(\.asked).min() ?? 0 }
    func answered(_ run: [Job], _ n: Int) {
        let ids = Set(run.map(\.id))
        if n >= 2 {
            for r in Set(run.filter { $0.askAt != nil }.map(\.run)) { Notice.forget("later-" + r.uuidString) }
            for r in Set(run.map(\.run)) { tickOff[r] = nil; tickSaid[r] = nil }
            keepTicks()
            // A size of the same old video that is still here (tried again) takes this card's weight along.
            for j in run where j.test != true {
                let carry = (j.state == .done ? j.newBytes : 0) + (j.siblings ?? 0)
                guard carry > 0, let i = jobs.firstIndex(where: { o in !ids.contains(o.id) && o.test != true && o.family == j.family && o.clips.contains { c in j.clips.contains { $0.place == c.place } } }) else { continue }
                jobs[i].siblings = (jobs[i].siblings ?? 0) + carry
            }
            jobs.removeAll { ids.contains($0.id) }
            for case .file(let b, let path) in Queue.spentCopies(run, left: jobs) { Inbox.dropCopy(path, in: Library.shared); let p = Place.file(bookmark: b, path: path); fileItems.removeAll { $0.place == p } }
        } else { jobs = jobs.map { j in var j = j; if ids.contains(j.id) { j.asked = max(j.asked, n) }; return j } }
    }
    /// A run together with the sizes of it that were tried again (and the other way round): one card speaks for all of them.
    func kin(_ run: [Job]) -> [Job] {
        let families = Set(run.map(\.family)), ids = Set(run.map(\.id))
        return run + jobs.filter { !ids.contains($0.id) && $0.test != true && families.contains($0.family) }
    }
    func removeOld(_ mine: [Job], _ places: [Place]) async {
        // Not while a second copy is being compared: that check leans on a video this card may be about to remove.
        guard twinBusy == nil else { message = "The app is comparing two videos right now. Try again in a moment."; return }
        guard !removingOld else { message = "The app is removing old videos right now. Try again in a moment."; return }
        removingOld = true; defer { removingOld = false }
        let run = kin(mine)
        let weights = Dictionary(places.map { ($0, Library.bytes($0)) }, uniquingKeysWith: { a, _ in a })
        // The new copies must really be there before an old one goes.
        guard run.filter({ $0.state == .done }).allSatisfy({ j in
            guard let m = j.made, Library.exists(m) else { return false }
            if case .file = m { return Library.bytes(m) == j.newBytes }; return true
        }) else {
            message = "A new video is not where it was saved, so nothing was removed."; return
        }
        // 0.9 (his pick 2): and each new video is opened once more, pictures from five places along it, before an old one goes.
        // (Second reviewer: only the new videos whose old one is to go; each look has 30 seconds, so a disk that stopped
        // answering cannot hold the card for good; and the button counts along.)
        let going = Set(places), toLook = run.filter { j in j.state == .done && j.made != nil && j.clips.contains { going.contains($0.place) } }
        // (Second review round: a size that is made again while the app looks. Its old video must stay for it.)
        let busyNow: (Job) -> Bool = { $0.state == .waiting || $0.state == .running || $0.state == .paused }
        let card = Set(run.map(\.id)).union(mine.map(\.id)), wasBusy = Set(jobs.filter { card.contains($0.id) && busyNow($0) }.map(\.id))
        var broken: Job?, silent: Job?, unsure = 0
        looking = (0, toLook.count); defer { looking = nil }
        for (n, j) in toLook.enumerated() {
            looking = (n, toLook.count)
            guard let m = j.made else { continue }
            // No answer in 30 seconds is not "cannot tell": the new video is unproven, so nothing goes. And no further look.
            guard let answer = await Library.within(30, { await Library.opensNow(m) }) else { silent = j; break }
            if answer == false { broken = j; break }
            if answer == nil { unsure += 1 }
        }
        looking = nil
        if let silent {
            Library.say("Before removing old videos, the new video “\(silent.name)” gave no answer for 30 seconds, so nothing was removed")
            message = "The new video “\(silent.name)” gave no answer just now, so nothing was removed. Check that its disk is connected, then try again."; return
        }
        if jobs.contains(where: { card.contains($0.id) && busyNow($0) && !wasBusy.contains($0.id) }) {
            message = "One of these videos is being made again, so nothing was removed. Ask again when it is done."; return
        }
        // Not opened again is not the same as broken: it was looked at when it was made, and it is there. But it is written down.
        if broken == nil, unsure > 0 { Library.say("\(unsure) new \(unsure == 1 ? "video lies" : "videos lie") only in iCloud, so \(unsure == 1 ? "it was" : "they were") not opened again before the old \(unsure == 1 ? "video" : "videos") went (\(unsure == 1 ? "it was" : "they were") looked at when made)") }
        if let broken {
            Library.say("Before removing old videos, the new video “\(broken.name)” could not be opened, so nothing was removed")
            message = "The new video “\(broken.name)” could not be opened just now, so nothing was removed. Play it once. If it does not play, make it again from the old video."; return
        }
        let who = teller(places)
        let took = await Library.removeTelling(places, keep: keepOld), gone = took.map(\.place)
        if gone.isEmpty { message = "Nothing was removed."; return }
        Plug.at("removed")   // (pull-the-plug test: the old videos are gone; the History and the list of removed ones do not know yet)
        // 0.9: an old video that had gone before this was asked (the app was ended right after removing it) is written
        // down and counted now, unless the History says it was already: never a second line, never counted twice.
        let said = Set(history.flatMap(\.videos).filter { $0.oldRemoved != nil }.flatMap { $0.olds.map(\.key) })
        let unsaid = took.filter { !($0.before && said.contains($0.place.key)) }, counted = unsaid.map(\.place)
        noteGone(unsaid, who)
        changeHistory { History.removed($0, gone, day: Date()) }
        let old = counted.reduce(Int64(0)) { $0 + (weights[$1] ?? 0) }
        let new = run.filter { j in j.clips.contains { counted.contains($0.place) } }.reduce(Int64(0)) { $0 + $1.newBytes + ($1.siblings ?? 0) }
        if !counted.isEmpty { count(Totals(bytes: max(0, old - new), videos: counted.count)) }
        forget(gone); refreshKept()
        if gone.count < places.count { message = "\(places.count - gone.count) could not be removed." }
        madeChecked = .distantPast; checkMade()
        // Only this card is answered: a size that was tried again keeps its place in the queue and its own card.
        answered(mine, 2)
    }
    private var removingOld = false

    // MARK: iCloud: totals and tags

    private var device: String {
        if let d = UserDefaults.standard.string(forKey: "device") { return d }
        let d = UUID().uuidString; UserDefaults.standard.set(d, forKey: "device"); return d
    }
    func count(_ t: Totals) {
        var mine = (UserDefaults.standard.data(forKey: "mine")).flatMap { try? JSONDecoder().decode(Totals.self, from: $0) } ?? Totals()
        mine = Totals.sum([mine, t])
        let d = try? JSONEncoder().encode(mine)
        UserDefaults.standard.set(d, forKey: "mine"); cloud?.set(d, forKey: "total." + device); readCloud()
    }
    func readCloud() {
        var parts: [String: Totals] = [:]
        for (k, v) in cloud?.dictionaryRepresentation ?? [:] where k.hasPrefix("total.") { if let d = v as? Data, let t = try? JSONDecoder().decode(Totals.self, from: d) { parts[k] = t } }
        if let d = UserDefaults.standard.data(forKey: "mine"), let t = try? JSONDecoder().decode(Totals.self, from: d) { parts["total." + device] = t }
        totals = Totals.sum(Array(parts.values))
        let far = (cloud?.array(forKey: "tags") as? [String]) ?? [], near = UserDefaults.standard.stringArray(forKey: "tags") ?? ["Travel", "Family", "Birthday"]
        knownTags = near + far.filter { !near.contains($0) }
    }
    func newTag(_ t: String) {
        guard !knownTags.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) else { return }
        knownTags.append(t); UserDefaults.standard.set(knownTags, forKey: "tags"); cloud?.set(knownTags, forKey: "tags")
    }
}

extension Refusal {
    var words: String {
        switch self {
        case .alreadySmall: "Already small enough"
        case .limitTooLow: "Too long for this limit"
        case .unreadable: "Cannot be read as a video"
        }
    }
}

enum LaunchArg {
    static func value(_ name: String) -> String? {
        ProcessInfo.processInfo.arguments.first { $0.hasPrefix(name + ":") }.map { String($0.dropFirst(name.count + 1)) }
    }
    static func has(_ name: String) -> Bool { ProcessInfo.processInfo.arguments.contains { $0 == name || $0.hasPrefix(name + ":") } }
}
