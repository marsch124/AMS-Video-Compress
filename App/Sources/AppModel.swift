import AVFoundation
import CoreLocation
import Photos
import SwiftUI
import VideoCore
import VideoEngine
#if canImport(UIKit)
import UIKit
#endif

struct Edit: Equatable { var name: String?; var tags: [String] = []; var from: Double = 0; var to: Double? }

@MainActor @Observable
final class AppModel {
    enum Filter { case biggest, oldAndBig }
    enum Sheet: Identifiable { case name(String), nameJob(UUID), join, settings, player([Job]), limit; var id: String { switch self { case .name(let i): "n" + i; case .nameJob(let i): "j" + i.uuidString; case .join: "join"; case .settings: "settings"; case .player: "player"; case .limit: "limit" } } }

    var photoItems: [VideoItem] = [] { didSet { relist() } }
    var fileItems: [VideoItem] = [] { didSet { relist() } }
    /// Found in the folders of this Mac the user allowed (Mac only).
    var macItems: [VideoItem] = [] { didSet { relist() } }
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
    var filter = Filter.biggest { didSet { relist() } }
    /// The rows in order, and every video by its id: made once per change, not at every redraw.
    private(set) var shown: [VideoItem] = []
    private var index: [String: VideoItem] = [:]
    private var placeNames: [String: String] = [:]
    var selected: [String] = []
    /// The video the tools (Compare, Cut, Name) act on.
    var focus: String?
    var edits: [String: Edit] = [:]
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
    var progress = 0.0
    var fetching: Double?
    var paused = false
    /// The system took the time away, not the user: goes on by itself when the app is open again.
    var pausedBySystem = false
    var comparing: String?
    var sheet: Sheet?
    var message: String?
    var totals = Totals()
    var knownTags: [String] = []
    var tab = 0

    private var handle: Handle?
    private var runningID: UUID?
    private var worker: Task<Void, Never>?
    private var loader: Task<Void, Never>?
    private var opener: Task<OpenVideo, Error>?
    private var breaks = 0
    private var photosChanged = true
    private var watch: PhotosWatch?
    private var activity: NSObjectProtocol?
    private let jobsFile = Library.support.appendingPathComponent(LaunchArg.has("-demo") ? "queue-demo.json" : "queue.json")
    static let isDemo = LaunchArg.has("-demo")
    private var cloud: NSUbiquitousKeyValueStore? { AppModel.isDemo ? nil : .default }

    init() {
        #if os(macOS)
        openMacFolders()   // before the queue: its files may lie in them
        #endif
        if !AppModel.isDemo, let d = try? Data(contentsOf: jobsFile), let j = try? JSONDecoder().decode([Job].self, from: d) {
            // Finished and asked: no need to keep it.
            jobs = Queue.afterRestart(j.map { x in
                // Saved just before the app was closed: do not make it twice.
                guard x.state == .running, let p = Library.saved(x.id) else { return x }
                var x = x; x.state = .done; x.made = p; x.newBytes = Library.bytes(p); return x
            }).filter { !([.done, .failed, .skipped].contains($0.state) && $0.asked >= 2) }
            jobs = Queue.groups(jobs).flatMap { $0 }   // a queue of 0.1 may have its sizes apart
        }
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.readCloud() }
        }
        if !AppModel.isDemo { Library.sweep() }
        cloud?.synchronize(); readCloud()
    }

    // MARK: The list

    private(set) var all: [VideoItem] = []
    private func relist() {
        let added = Set(fileItems.map(\.id))
        all = fileItems + macItems.filter { !added.contains($0.id) } + photoItems
        index = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let l = filter == .oldAndBig ? all.filter { Rules.isOldAndBig(date: $0.date, bytes: $0.facts.bytes) } : all
        shown = l.sorted { $0.facts.bytes > $1.facts.bytes }
    }
    func item(_ id: String) -> VideoItem? { index[id] }
    var picked: [VideoItem] { selected.compactMap { index[$0] } }
    func title(_ v: VideoItem) -> String { edits[v.id]?.name ?? ownTitle(v) }
    func ownTitle(_ v: VideoItem) -> String { placeNames[v.id] ?? v.title }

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
                if over { self.photoItems = items } else if first { self.photoItems += items }
                if over {
                    self.loading = false
                    self.tidySelection()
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
        macFolders = ((UserDefaults.standard.data(forKey: "macFolders")).flatMap { try? JSONDecoder().decode([MacFolder].self, from: $0) } ?? []).map { f in
            var f = f, stale = false
            if let u = try? URL(resolvingBookmarkData: f.mark, options: [.withSecurityScope, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale), u.startAccessingSecurityScopedResource() {
                if AppModel.there(u) { f.url = u } else { u.stopAccessingSecurityScopedResource() }
            }
            return f
        }
    }
    private static func there(_ u: URL) -> Bool { (try? u.checkResourceIsReachable()) == true }
    private func keepMacFolders(_ l: [MacFolder]) {
        if !AppModel.isDemo { UserDefaults.standard.set(try? JSONEncoder().encode(l), forKey: "macFolders") }
        macTask?.cancel(); macLoading = false; macFirst = true; openMacFolders(); macRead = .distantPast
    }
    /// One window of the system: the home folder is already chosen, one click is enough. Another folder or disk is added to it.
    func chooseMacFolder() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.allowsMultipleSelection = true
        p.directoryURL = macFolders.isEmpty ? AppModel.home : URL(fileURLWithPath: "/Volumes"); p.prompt = "Show Videos"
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
        macUnread = []; tidySelection(); lookThroughMac()
    }
    /// A disk was connected or taken away. Only then are missing folders tried again: asking for a sleeping network disk could hold up the app.
    func disksChanged() {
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
            await Library.mac(roots, have: have) { items, over, keys, unread, silent in
                guard let self, !Task.isCancelled else { return }
                if over { self.macItems = items.filter { !self.macGone.contains($0.id) }.map { v in v.special == Library.cloudWord ? self.fetched[v.id].flatMap { Library.isCloudOnly($0.place) ? nil : $0 } ?? v : v }; self.macKeys = keys; self.macUnread = Array(Set(unread)).sorted(); self.macSilent = silent; self.macLoading = false; self.macFirst = false; self.tidySelection() }
                else { let there = Set(self.macItems.map(\.id)); let new = items.filter { !there.contains($0.id) && !self.macGone.contains($0.id) }; if !new.isEmpty { self.macItems += new } }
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
            if !ids.isEmpty { filter = .biggest; tab = 0 }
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

    func add(files urls: [URL]) async {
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
        if found.count <= 20 { for u in found { let id = "file:" + u.path; if let v = item(id), v.special == nil, !selected.contains(id) { selected.append(id); focus = id } } }
        if bad > 0 { message = bad == 1 ? "One file could not be read as a video." : "\(bad) files could not be read as videos." }
        else if found.isEmpty { message = "There are no videos in that folder." }
    }
    private var heldFolders: [URL] = []

    /// The place name of a Photos video, asked for only when its row is seen, one at a time.
    private var asking = Set<String>()
    func nameByPlace(_ v: VideoItem) async {
        guard let c = v.coordinate, edits[v.id]?.name == nil, asking.count < 40, asking.insert(v.id).inserted else { return }
        let key = String(format: "%.2f,%.2f", c.latitude, c.longitude)
        var names = (UserDefaults.standard.dictionary(forKey: "places") as? [String: String]) ?? [:]
        var name = names[key]
        if name == nil, let p = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: c.latitude, longitude: c.longitude)).first {
            name = p.locality ?? p.name; names[key] = name; UserDefaults.standard.set(names, forKey: "places")
        }
        if let name { placeNames[v.id] = name }
        asking.remove(v.id)
    }

    /// Formats of Photos videos, learned when their rows are seen.
    private var codecs: [String: String] = [:]
    private var askedCodec = Set<String>()
    /// Pictures a second of Photos videos (Photos itself does not say): learned with the format, and when a video is made.
    private var rates: [String: Double] = [:]
    func learnFormat(_ v: VideoItem) async {
        guard case .photos(let id) = v.place, codecs[v.id] == nil else { return }
        // Rows that only fly past ask nothing, and only a few ask at a time.
        repeat { try? await Task.sleep(for: .milliseconds(300)); if Task.isCancelled { return } } while askedCodec.count >= 4
        guard askedCodec.insert(v.id).inserted else { return }
        let f = await Library.format(photo: id)
        if let c = f.codec { codecs[v.id] = c }
        if let r = f.fps { rates[v.id] = r }
        askedCodec.remove(v.id)
    }
    func format(_ v: VideoItem) -> String { Words.format(v.facts, codec: codecs[v.id]) }
    /// What the ticked videos become in this size, when it is the same for all of them.
    func newFormat(_ c: SizeChoice) -> String? {
        let all = Set(picked.map { (try? plan($0, c).get()).map(Words.newFormat) }); return all.count == 1 ? all.first! : all.isEmpty ? nil : (c == .under ? "" : c.line + " · ") + Words.newFormat(nil)
    }

    // MARK: Sizes

    /// The whole video with what the app has learned about it (the rate of a Photos video).
    func known(_ v: VideoItem) -> VideoFacts { var f = v.facts; if let r = rates[v.id] { f.fps = r }; return f }
    func facts(_ v: VideoItem) -> VideoFacts {
        let f = known(v)
        guard let e = edits[v.id] else { return f }
        return f.cut(to: (e.to ?? f.seconds) - e.from)
    }
    func plan(_ v: VideoItem, _ c: SizeChoice, thirty t: Bool? = nil) -> Result<Plan, PlanError> { Rules.plan(facts(v), c, limitMB: Double(limitMB), mustBeSmaller: !(clip(v).from > 0 || clip(v).to != nil), thirty: t ?? thirty) }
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
        let run = UUID(); var new: [Job] = [], left = 0, same = 0
        for v in picked { var before: [Plan] = []; for c in SizeChoice.allCases where sizes.contains(c) {
            guard case .success(let p) = plan(v, c) else { left += 1; continue }
            // Two sizes that come out the same: once is enough.
            if before.contains(p) { same += 1; continue }; before.append(p)
            new.append(Job(run: run, clips: [clip(v)], name: name(title(v), c), tags: edits[v.id]?.tags ?? [], choice: c, limitMB: limitMB, oldBytes: facts(v).bytes, planBytes: p.bytes))
            new[new.count - 1].before = format(v); new[new.count - 1].after = Words.newFormat(p); new[new.count - 1].thirty = thirty
        } }
        guard !new.isEmpty else { return }
        put(new)
        if left > 0 { message = "\(left) \(left == 1 ? "copy was" : "copies were") left out: already small enough, or the limit is too low." }
        else if same > 0 { message = "\(same) \(same == 1 ? "copy was" : "copies were") left out: both sizes would give the same video." }
    }
    private func name(_ base: String, _ c: SizeChoice) -> String { "\(base) \(c.word)" }
    /// A new name and tags for a video in the queue: for every size of it that is not saved yet.
    func rename(_ id: UUID, _ base: String, tags: [String]) {
        let done = Queue.saved(jobs, id, saving: saving)
        let r = Queue.rename(jobs, id, to: base, tags: tags, saving: saving) { $0.word }
        jobs = r.jobs
        // Finished and being written to its place in this very moment: too late for now.
        if r.late > done.count { late = "One size is being saved just now, under the old name. Give the name once more when it is done." }
        guard !done.isEmpty else { return }
        // One after the other: a second name given quickly must find what the first one left, not save the same video twice.
        let ids = done.map(\.id), before = renameTask
        for j in done where lastKnown[j.id] == nil { lastKnown[j.id] = j }
        renames += 1; renaming = true
        renameTask = Task { [weak self] in
            await before?.value
            await self?.renameSaved(ids, base, tags)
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
    private func say(_ text: String) async {
        if sheet != nil { late = [late, text].compactMap { $0 }.joined(separator: " "); return }
        try? await Task.sleep(for: .milliseconds(700))
        if sheet != nil { late = [late, text].compactMap { $0 }.joined(separator: " ") } else { message = [message, text].compactMap { $0 }.joined(separator: " ") }
    }
    #if os(macOS)
    /// Mac: the keyword on a new video in Photos. On its own, so a question of the system never holds up the queue.
    private func keyword(_ job: UUID?, _ place: Place?) {
        guard !AppModel.isDemo, case .photos(let id)? = place else { return }
        // Written down first: if the app is closed before Photos answered, it is asked again at the next start.
        PhotosKeyword.owe(id)
        // One after the other: each asks Photos on the main thread, and a Photos that does not answer is not asked again in this run.
        let before = keywordTask
        keywordTask = Task { [weak self] in
            await before?.value
            if await PhotosKeyword.give(id) {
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
    private func renameSaved(_ ids: [UUID], _ base: String, _ tags: [String]) async {
        var notes: [String] = [], spare: [Place] = []
        for id in ids {
            // As it is now, not as it was when the name was typed.
            // The card may be closed meanwhile: the name is still given, from what was last known of the video.
            guard var j = jobs.first(where: { $0.id == id }) ?? lastKnown[id], j.state == .done, let made = j.made else { continue }
            let new = name(base, j.choice)
            guard new != j.name || tags != j.tags else { continue }
            let dropped = j.tags.filter { t in !tags.contains { $0.caseInsensitiveCompare(t) == .orderedSame } }
            do {
                let r = try await Library.rename(made, base: base, word: j.choice.word, nameChanged: new != j.name, tags: tags, dropped: dropped, tagsChanged: tags != j.tags)
                set(id) { $0.name = r.name ?? new; $0.tags = tags; $0.made = r.place; if r.spare != nil, $0.note == "Saved, without the keyword" { $0.note = "" } }
                j.name = r.name ?? new; j.tags = tags; j.made = r.place; lastKnown[id] = j
                if let s = r.spare { spare.append(s); if case .photos(let old) = s { spareOwed.append(old) } }
                if !r.note.isEmpty, !notes.contains(r.note) { notes.append(r.note) }
                #if os(macOS)
                if r.spare != nil { keyword(id, r.place) }
                #endif
            } catch { notes.append("\(j.name) keeps its name: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)") }
        }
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
        let run = UUID(); let old = order.reduce(Int64(0)) { $0 + facts($1).bytes }
        var tags: [String] = []; for v in order { for t in edits[v.id]?.tags ?? [] where !tags.contains(t) { tags.append(t) } }
        let new = SizeChoice.allCases.filter(sizes.contains).map { c in
            Job(run: run, clips: order.map(clip), name: name(n, c), tags: tags, choice: c, limitMB: limitMB, oldBytes: old, planBytes: min(order.reduce(Int64(0)) { $0 + ((try? plan($1, c, thirty: false).get().bytes) ?? facts($1).bytes) }, old, c == .under ? Int64(limitMB) * 1_000_000 : .max))
        }.map { j in var j = j; j.before = "\(order.count) videos joined"; j.after = Words.newFormat(nil); return j }   // joined videos keep all pictures: their rates may differ
        put(new)
    }
    private func put(_ new: [Job]) {
        jobs += new; selected = []; focus = nil; edits = [:]; tab = 1
        go()
    }

    var running: Job? { jobs.first { $0.state == .running } }
    var waiting: [Job] { jobs.filter { $0.state == .waiting } }
    /// Videos, not copies.
    var open: Int { Queue.groups(jobs).filter { Queue.state($0) != .done }.count }

    /// Nothing is being made just now.
    var idle: Bool { worker == nil }
    func go() {
        guard worker == nil, !paused, Queue.next(jobs) != nil else { return }
        #if os(iOS)
        BackgroundRun.shared.begin(self)
        UIApplication.shared.isIdleTimerDisabled = true
        #else
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Making videos smaller")
        #endif
        worker = Task { [weak self] in
            while let self, !self.paused, let j = Queue.next(self.jobs) { if await !self.work(j) { break } }
            self?.rested()
        }
    }
    private func rested() {
        worker = nil
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
        BackgroundRun.shared.end(done: open == 0)
        #else
        if let activity { ProcessInfo.processInfo.endActivity(activity) }; activity = nil
        #endif
        loadPhotos()
        // The video chip was taken away: try again by itself while the app is in front.
        guard open > 0, !paused, breaks < 4 else { return }
        #if os(iOS)
        guard UIApplication.shared.applicationState == .active else { return }
        #endif
        Task { try? await Task.sleep(for: .seconds(2)); go() }
    }
    func pause() { paused = true; handle?.pause() }
    func systemPause() { if !paused { pausedBySystem = true; pause() } }
    func cameToFront() { breaks = 0; if pausedBySystem { resume() } else { go() } }
    func resume() { paused = false; pausedBySystem = false; handle?.resume()
        #if os(iOS)
        if worker != nil { BackgroundRun.shared.begin(self) }
        #endif
        go()
    }
    /// Stops the running one and leaves it out; the next one starts.
    func stop() {
        guard let id = runningID else { return }
        if saving.contains(id) { message = "This video is finished and being saved just now. It can no longer be stopped."; return }
        set(id) { $0.state = .skipped; $0.note = "Stopped" }; paused = false; pausedBySystem = false; handle?.stop(); opener?.cancel()
    }
    func remove(_ j: Job) { if j.state == .waiting { jobs.removeAll { $0.id == j.id } } }
    func move(_ id: UUID, onto t: UUID) { jobs = Queue.move(jobs, id, onto: t) }
    private func set(_ id: UUID, _ f: (inout Job) -> Void) { if let i = jobs.firstIndex(where: { $0.id == id }) { f(&jobs[i]) } }

    /// Makes one video. False = stop here for now (the app was put away by the system).
    private func work(_ j: Job) async -> Bool {
        let h = Handle(); handle = h; runningID = j.id; progress = 0; fetching = nil
        set(j.id) { $0.state = .running }
        defer { handle = nil; runningID = nil; fetching = nil }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(j.id.uuidString + ".mov")
        defer { try? FileManager.default.removeItem(at: tmp) }
        do {
            var held: [OpenVideo] = [], pieces: [Piece] = []
            if case .file? = j.clips.first?.place { _ = try Library.newFolder() }
            guard Library.hasRoom(for: j.planBytes) else { throw EngineError.broken("There is not enough free space.") }
            for c in j.clips {
                let o = Task { try await Library.open(c.place) { p in Task { @MainActor in if self.runningID == j.id { self.fetching = p < 1 ? p : nil; self.told() } } } }
                opener = o; defer { opener = nil }
                let v = try await o.value
                if h.isStopped { throw EngineError.stopped }
                fetching = nil; held.append(v)
                pieces.append(try await Piece(asset: v.asset, from: c.from, to: c.to))
            }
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
                let f = format(v); set(j.id) { $0.before = f }
            }
            let bytes = try await Compressor.make(pieces, choice: j.choice, limitMB: Double(j.limitMB), oldBytes: j.oldBytes, out: tmp, handle: h, mustBeSmaller: !j.isCutOrJoined, thirty: j.thirty ?? false) { p in
                Task { @MainActor in if self.runningID == j.id { self.progress = p; self.told() } }
            }
            withExtendedLifetime(held) {}
            // Read from the new video itself, not from the plan.
            if let f = try? await Compressor.facts(AVURLAsset(url: tmp), bytes: bytes) {
                // "half the pictures": said from what the two videos really have.
                var fewer = ""
                if j.clips.count == 1, let was = try? await Compressor.facts(pieces[0].asset, bytes: 0).fps, was > 0 {
                    rates[j.clips[0].id] = was
                    if j.thirty == true, f.fps > 0 { fewer = Words.fewer(Int((was / f.fps).rounded())) }
                }
                set(j.id) { $0.after = [Words.format(f), fewer].filter { !$0.isEmpty }.joined(separator: " · ") }
            }
            // Stopped in the last moment, after the video itself was finished.
            guard jobs.first(where: { $0.id == j.id })?.state == .running else { throw EngineError.stopped }
            // The name may have been changed since it was started.
            saving.insert(j.id); defer { saving.remove(j.id) }
            let (made, note) = try await Library.save(tmp, job: jobs.first { $0.id == j.id } ?? j)
            set(j.id) { $0.state = .done; $0.newBytes = bytes; $0.made = made; $0.note = note }
            Library.saving(j.id, nil); breaks = 0
            #if os(macOS)
            keyword(j.id, made)
            #endif
        } catch EngineError.stopped { set(j.id) { $0.state = .skipped; $0.note = "Stopped" } }
        catch EngineError.interrupted { breaks += 1; set(j.id) { $0.state = .waiting }; return false }
        catch EngineError.refused(let r) { set(j.id) { $0.state = .skipped; $0.note = r.words } }
        catch EngineError.notSmaller { set(j.id) { $0.state = .skipped; $0.note = Refusal.alreadySmall.words } }
        catch EngineError.noPicture { set(j.id) { $0.state = .failed; $0.note = Refusal.unreadable.words } }
        catch EngineError.broken(let s) { set(j.id) { $0.state = .failed; $0.note = s } }
        catch { set(j.id) { $0.state = .failed; $0.note = error.localizedDescription } }
        return true
    }
    private func told() {
        #if os(iOS)
        BackgroundRun.shared.tell(name: running?.name ?? "", waiting: waiting.count, done: jobs.filter { $0.state == .done }.count, all: jobs.count, part: fetching.map { $0 * 0.3 } ?? (0.3 + progress * 0.7))
        #endif
    }
    private func saveJobs() {
        guard let d = try? JSONEncoder().encode(jobs) else { return }
        do { try d.write(to: jobsFile, options: .atomic) } catch { message = "The queue could not be kept: \(error.localizedDescription)" }
    }

    // MARK: After a run

    var asked: [Job] { Queue.runToAsk(jobs) }
    var stage: Int { asked.map(\.asked).min() ?? 0 }
    func answered(_ run: [Job], _ n: Int) {
        let ids = Set(run.map(\.id))
        if n >= 2 {
            jobs.removeAll { ids.contains($0.id) }
            for case .file(let b, let path) in Queue.spentCopies(run, left: jobs) { Inbox.dropCopy(path, in: Library.shared); let p = Place.file(bookmark: b, path: path); fileItems.removeAll { $0.place == p } }
        } else { jobs = jobs.map { j in var j = j; if ids.contains(j.id) { j.asked = max(j.asked, n) }; return j } }
    }
    func removeOld(_ run: [Job], _ places: [Place]) async {
        let weights = Dictionary(places.map { ($0, Library.bytes($0)) }, uniquingKeysWith: { a, _ in a })
        // The new copies must really be there before an old one goes.
        guard run.filter({ $0.state == .done }).allSatisfy({ j in
            guard let m = j.made, Library.exists(m) else { return false }
            if case .file = m { return Library.bytes(m) == j.newBytes }; return true
        }) else {
            message = "A new video is not where it was saved, so nothing was removed."; return
        }
        let gone = await Library.remove(places)
        if gone.isEmpty { message = "Nothing was removed."; return }
        let old = gone.reduce(Int64(0)) { $0 + (weights[$1] ?? 0) }
        let new = run.filter { j in j.clips.contains { gone.contains($0.place) } }.reduce(Int64(0)) { $0 + $1.newBytes }
        count(Totals(bytes: max(0, old - new), videos: gone.count))
        #if os(macOS)
        macGone.formUnion(macItems.filter { gone.contains($0.place) }.map(\.id))
        #endif
        fileItems.removeAll { gone.contains($0.place) }; macItems.removeAll { gone.contains($0.place) }; photoItems.removeAll { gone.contains($0.place) }
        if gone.count < places.count { message = "\(places.count - gone.count) could not be removed." }
        answered(run, 2)
    }

    // MARK: iCloud: totals and tags

    private var device: String {
        if let d = UserDefaults.standard.string(forKey: "device") { return d }
        let d = UUID().uuidString; UserDefaults.standard.set(d, forKey: "device"); return d
    }
    private func count(_ t: Totals) {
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
