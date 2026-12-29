import AVFoundation
import Photos
import SwiftUI
import VideoCore
#if canImport(UIKit)
import UIKit
#endif

// 0.7, after the run (his picks 14, 15, 16, 42, 43, 44, 45, 46, 47, 49, 50 of 28 Dec 2026):
// what the app keeps and does for them. The rules are in Core (After.swift), the pages in AfterViews.swift.

// (0.9: `SecondOwed` and `Ticks`, the notes of this part, live in Core/Notes.swift.)

extension Library {
    // MARK: Small notes on the device: history, removed old videos, second copies still to make

    /// Written one after the other, off the main thread: a later note never lands before an earlier one.
    private static let pen = DispatchQueue(label: "com.schabbauer.AMSVideoCompress.notes", qos: .utility)
    /// (0.9: a note that cannot be written says so in the diary; one that cannot be read is set aside and its copy from the last start is used.)
    private static func write<T: Encodable & Sendable>(_ v: T, to f: URL, _ name: String) { pen.async { do { try JSONEncoder().encode(v).write(to: f, options: .atomic) } catch { notKept(name, error) } } }
    private static func read<T: Decodable>(_ f: URL, _ name: String) -> [T] { open([T].self, f, name).value ?? [] }
    /// 0.9: the marks "being saved" of these videos go, behind the notes that are being written just now, never before them.
    static func settled(_ jobs: [UUID]) { if !jobs.isEmpty { pen.async { for j in jobs { saving(j, nil) } } } }
    /// Tests and pictures keep their own notes.
    private static func note(_ n: String) -> URL { support.appendingPathComponent(LaunchArg.has("-demo") ? n + "-demo.json" : n + ".json") }
    static func historyList() -> [Past] { read(note("history"), "the History") }
    static func keep(history l: [Past]) { write(l, to: note("history"), "the History") }
    static func goneList() -> [Gone] { After.trim(read(note("gone"), "the list of removed old videos")) }
    static func keep(gone l: [Gone]) { write(l, to: note("gone"), "the list of removed old videos") }
    /// (What waited two months without its video being reachable is let go.)
    static func owedList() -> [SecondOwed] { read(note("second-owed"), "the list of second copies still to make").filter { (o: SecondOwed) in Date().timeIntervalSince(o.day) < 60 * 86_400 } }
    /// Is the video there? nil = it cannot be told now: Photos may not be asked for all videos, or the file's disk is not connected.
    static func there(_ p: Place) -> Bool? {
        if case .file(_, let path) = p, diskAway(path) { return nil }
        if exists(p) { return true }
        switch p {
        case .photos: return PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized ? false : nil
        case .file: return false
        }
    }
    static func keep(owed l: [SecondOwed]) { write(l, to: note("second-owed"), "the list of second copies still to make") }
    static func ticksList() -> [Ticks] { read(note("ticks"), "the ticks of the waiting questions") }
    static func keep(ticks l: [Ticks]) { write(l, to: note("ticks"), "the ticks of the waiting questions") }
    /// A file on another disk (under /Volumes) whose disk is not connected now. Two looks, and away only when both say so:
    /// the disk's folder is not there, and the disk is not among the connected ones.
    static func diskAway(_ path: String) -> Bool {
        guard path.hasPrefix("/Volumes/") else { return false }
        let root = "/" + path.split(separator: "/").prefix(2).joined(separator: "/")
        if FileManager.default.fileExists(atPath: root) { return false }
        return !(FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: []) ?? []).contains { $0.path == root }
    }

    // MARK: Second copy (49)

    /// The name of the folder or disk for second copies; nil = none chosen. (`-second:<folder>` for tests and pictures.)
    static func secondName() -> String? {
        if LaunchArg.has("-demo") { return LaunchArg.value("-second").map { URL(fileURLWithPath: $0).lastPathComponent } }
        return UserDefaults.standard.data(forKey: "secondFolder") == nil ? nil : UserDefaults.standard.string(forKey: "secondName") ?? "Folder"
    }
    /// The folder itself; nil when none is chosen or it cannot be reached now (a disk that is not connected is not asked to come).
    static func secondFolder() -> URL? {
        if LaunchArg.has("-demo") { return LaunchArg.value("-second").map { URL(fileURLWithPath: $0, isDirectory: true) } }
        guard let d = UserDefaults.standard.data(forKey: "secondFolder") else { return nil }
        var stale = false
        #if os(macOS)
        let u = try? URL(resolvingBookmarkData: d, options: [.withSecurityScope, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale)
        #else
        let u = try? URL(resolvingBookmarkData: d, bookmarkDataIsStale: &stale)
        #endif
        if let u, let d = renewed(u, stale: stale, "the folder for second copies") { UserDefaults.standard.set(d, forKey: "secondFolder") }
        // (A folder chosen in 0.7 has no path noted yet: it is noted the first time the folder is seen.)
        if let u, UserDefaults.standard.string(forKey: "secondPath") != u.path { UserDefaults.standard.set(u.path, forKey: "secondPath") }
        // (Its disk is away at the first start of 0.8: the path is read from the note itself, so the line can say "connect".)
        if u == nil, UserDefaults.standard.string(forKey: "secondPath") == nil, let p = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: d)?.path { UserDefaults.standard.set(p, forKey: "secondPath") }
        return u
    }
    /// Remembers the chosen folder (nil = none). False when the system did not let the app remember it.
    static func setSecond(_ u: URL?) -> Bool {
        guard let u else { UserDefaults.standard.removeObject(forKey: "secondFolder"); UserDefaults.standard.removeObject(forKey: "secondName"); UserDefaults.standard.removeObject(forKey: "secondPath"); return true }
        let held = u.startAccessingSecurityScopedResource(); defer { if held { u.stopAccessingSecurityScopedResource() } }
        let mark = bookmark(u)
        guard !mark.isEmpty else { return false }
        UserDefaults.standard.set(mark, forKey: "secondFolder"); UserDefaults.standard.set(u.lastPathComponent, forKey: "secondName"); UserDefaults.standard.set(u.path, forKey: "secondPath"); return true
    }
    /// 0.8: the place for second copies is a disk that can be connected (not a folder on this Mac): the waiting line says "connect".
    static func secondIsDisk() -> Bool { secondDisk() != nil }
    /// The name of the disk the second copies go to ("Backup" for /Volumes/Backup/Videos); nil for a folder on this Mac's own disk.
    static func secondDisk() -> String? {
        guard let path = LaunchArg.has("-demo") ? LaunchArg.value("-second") : UserDefaults.standard.string(forKey: "secondPath"), path.hasPrefix("/Volumes/") else { return nil }
        let parts = path.split(separator: "/"); return parts.count > 1 ? String(parts[1]) : nil
    }
    /// Half-made copies an earlier run of the app left in the folder.
    static func sweepSecond(_ folder: URL) {
        let held = folder.startAccessingSecurityScopedResource(); defer { if held { folder.stopAccessingSecurityScopedResource() } }
        for n in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where n.hasPrefix(".AMS-copy-") && n.hasSuffix(".mov") { try? FileManager.default.removeItem(at: folder.appendingPathComponent(n)) }
    }
    /// Copies a saved new video into the folder for second copies, under its own name (a taken name gets a number).
    /// First under a hidden name, then renamed: never a half video under its real name.
    static func copyOut(_ place: Place, name: String, to folder: URL, label: String) async throws -> URL {
        let held = folder.startAccessingSecurityScopedResource(); defer { if held { folder.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        var dir: ObjCBool = false
        guard fm.fileExists(atPath: folder.path, isDirectory: &dir), dir.boolValue, !inTrash(folder) else { throw LibraryError.away(label) }
        let weight = bytes(place)
        if let v = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]), let free = v.volumeAvailableCapacity, free > 0, Int64(free) < weight + 50_000_000 { throw LibraryError.noRoom(label) }
        let stem = Words.fileName(name), half = folder.appendingPathComponent(".AMS-copy-" + UUID().uuidString + ".mov")
        defer { try? fm.removeItem(at: half) }
        switch place {
        case .file(let b, let path):
            let u = url(b, path: path); let h = u.startAccessingSecurityScopedResource(); defer { if h { u.stopAccessingSecurityScopedResource() } }
            guard fm.fileExists(atPath: u.path), !inTrash(u) else { throw LibraryError.gone }
            try fm.copyItem(at: u, to: half)
            Plug.at("copy")   // (pull-the-plug test: the second copy lies in its folder under its hidden name)
        case .photos(let id):
            guard let a = photo(id), let r = resource(a) else { throw LibraryError.gone }
            let o = PHAssetResourceRequestOptions(); o.isNetworkAccessAllowed = true
            try await PHAssetResourceManager.default().writeData(for: r, toFile: half, options: o)
            if let d = a.creationDate { try? fm.setAttributes([.creationDate: d, .modificationDate: d], ofItemAtPath: half.path) }
        }
        // The whole video must have arrived: a disk pulled out in the middle leaves a short file.
        let got = ((try? fm.attributesOfItem(atPath: half.path)[.size]) as? NSNumber)?.int64Value ?? 0
        guard got > 0, weight == 0 || got == weight else { throw LibraryError.away(label) }
        // 0.9 (pull-the-plug test): a file of that name that is this very video, byte for byte, is the copy already (the app
        // was ended right after making it, before it was written down). Before, a second one was put beside it with a number.
        let named = folder.appendingPathComponent(stem + ".mov")
        if fm.fileExists(atPath: named.path), sameBytes(half, named) { return named }
        let free = Words.freeName(stem) { fm.fileExists(atPath: folder.appendingPathComponent($0 + ".mov").path) }
        let out = folder.appendingPathComponent(free + ".mov")
        try fm.moveItem(at: half, to: out)
        Plug.at("copied")   // (pull-the-plug test: the second copy has its real name; nothing is written down yet)
        return out
    }
    /// The second copy gets the new name of its video. Gives its path now; nil when it could not be renamed (the disk is away).
    static func renameSecond(_ path: String, to name: String) -> String? {
        guard let folder = secondFolder() else { return nil }
        let held = folder.startAccessingSecurityScopedResource(); defer { if held { folder.stopAccessingSecurityScopedResource() } }
        // Only in the folder it was copied into: after another folder was chosen, a file of the same name there is not the copy.
        guard URL(fileURLWithPath: path).deletingLastPathComponent().resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().path else { return nil }
        let fm = FileManager.default, u = folder.appendingPathComponent((path as NSString).lastPathComponent)
        guard fm.fileExists(atPath: u.path) else { return nil }
        let stem = Words.fileName(name), now = u.deletingPathExtension().lastPathComponent
        if now == stem { return u.path }
        let free = Words.freeName(stem) { $0.caseInsensitiveCompare(now) != .orderedSame && fm.fileExists(atPath: folder.appendingPathComponent($0 + ".mov").path) }
        let out = folder.appendingPathComponent(free + ".mov")
        return (try? fm.moveItem(at: u, to: out)) != nil ? out.path : nil
    }

    // MARK: Share (43)

    /// The new video as a file the Share window can take. A Photos video is written out under its name first.
    /// `done` gives the access back, or removes the written-out file.
    static func toShare(_ place: Place, name: String) async throws -> (url: URL, done: @Sendable () -> Void) {
        switch place {
        case .file(let b, let path):
            let u = url(b, path: path); let held = u.startAccessingSecurityScopedResource()
            guard FileManager.default.fileExists(atPath: u.path), !inTrash(u) else { if held { u.stopAccessingSecurityScopedResource() }; throw LibraryError.gone }
            return (u, { if held { u.stopAccessingSecurityScopedResource() } })
        case .photos(let id):
            guard let a = photo(id), let r = resource(a) else { throw LibraryError.gone }
            let room = FileManager.default.temporaryDirectory.appendingPathComponent("share-" + UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: room, withIntermediateDirectories: true)
            let out = room.appendingPathComponent(Words.fileName(name) + ".mov")
            let o = PHAssetResourceRequestOptions(); o.isNetworkAccessAllowed = true
            do { try await PHAssetResourceManager.default().writeData(for: r, toFile: out, options: o) } catch { try? FileManager.default.removeItem(at: room); throw error }
            return (out, { try? FileManager.default.removeItem(at: room) })
        }
    }
}

extension AppModel {
    // MARK: History of runs (42)

    /// A video was made, or got a new name, another place or its second copy: its line in the history is brought up to date.
    func notePast(_ j: Job) {
        let day = Date()
        changeHistory { History.note($0, j, day: day) }
        if j.state == .done, j.made != nil { historyThere?.insert(j.id) }
    }
    func clearHistory() { changeHistory { _ in [] }; historyThere = []; historyUnsure = [] }
    /// 0.8: the history is read away from the screen at the start. What is written into it before it is read waits,
    /// and is written on top of what was read, in the order it came.
    func changeHistory(_ f: @escaping ([Past]) -> [Past]) {
        if historyWaits != nil { historyWaits?.append(f); return }
        let new = f(history)
        if new != history { history = new; Library.keep(history: new) }
    }
    func loadHistory() {
        guard historyWaits != nil else { return }
        Task.detached(priority: .userInitiated) { [weak self] in
            let read = Library.historyList()
            await MainActor.run {
                guard let self, let waits = self.historyWaits else { return }
                self.historyWaits = nil
                self.history = waits.reduce(read) { $1($0) }
                if !waits.isEmpty { Library.keep(history: self.history) }
                // 0.9: the notes of the videos an earlier run was saving are written by now: their marks go.
                Library.settled(self.staleMarks); self.staleMarks = []
                if case .history = self.sheet { self.lookAtHistory() }
            }
        }
    }
    /// Which new videos of the history are still where they were saved: looked at when the page opens, away from the screen.
    func lookAtHistory() {
        let l = history.flatMap(\.videos)
        Task.detached(priority: .userInitiated) { [weak self] in
            var there = Set<UUID>(), unsure = Set<UUID>()
            for v in l { switch v.made.flatMap(Library.there) { case true?: there.insert(v.id); case nil where v.made != nil: unsure.insert(v.id); default: break } }
            let a = there, b = unsure
            await MainActor.run { self?.historyThere = a; self?.historyUnsure = b }
        }
    }

    // MARK: Removed old videos (50)

    /// Name, place and weight of videos that are about to be removed: asked before they leave the lists.
    func teller(_ places: [Place]) -> [Place: (name: String, from: String, bytes: Int64)] {
        var out: [Place: (name: String, from: String, bytes: Int64)] = [:]
        for p in places {
            let v = all.first { $0.place == p }
            let name = v.map(title) ?? jobs.first { $0.clips.contains { $0.place == p } }?.baseName ?? "Video"
            var from = "Photos"
            if case .file(_, let path) = p { from = v.map(home) ?? URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent }
            out[p] = (name, from, v?.facts.bytes ?? Library.bytes(p))
        }
        return out
    }
    /// Old videos went to Photos' Recently Deleted or to the Trash: written down, with how to get them back.
    /// (A file the Mac app keeps for 30 days is in its own list, with Put back.)
    func noteGone(_ took: [Library.Removal], _ who: [Place: (name: String, from: String, bytes: Int64)]) {
        let new = took.filter { !$0.kept }.map { r in Gone(name: who[r.place]?.name ?? "Video", from: who[r.place]?.from ?? "", bytes: who[r.place]?.bytes ?? 0, day: Date(), how: r.how) }
        guard !new.isEmpty else { return }
        goneLog = After.trim(new + goneLog); Library.keep(gone: goneLog)
    }
    #if os(macOS)
    /// Kept files that left the app's folder without being put back went to the Trash (after 30 days, or by "Remove now").
    func noteKeptGone(_ was: [KeptOld]) {
        let now = Set(keptOld.map(\.id))
        let went = was.filter { !now.contains($0.id) && !putBackIDs.contains($0.id) }
        guard !went.isEmpty else { return }
        goneLog = After.trim(went.map { Gone(name: ($0.name as NSString).deletingPathExtension, from: $0.from.isEmpty ? "" : URL(fileURLWithPath: $0.from).deletingLastPathComponent().lastPathComponent, bytes: $0.bytes, day: Date(), how: .trash) } + goneLog)
        Library.keep(gone: goneLog)
    }
    #endif

    // MARK: Ask again in a week (47)

    /// The runs whose question about the old videos waits for its day.
    var parked: [[Job]] { _ = clock; return Queue.parked(jobs, now: Date()) }
    /// "Ask again in a week": the card closes, the old videos stay, and the question comes back on that day.
    func askLater(_ run: [Job], _ when: After.Later = .week) {
        guard let id = run.first?.run else { return }
        // (`-later:<seconds>` for tests and pictures.)
        let test = AppModel.isDemo ? LaunchArg.value("-later").flatMap(Double.init) : nil
        let day = test.map { Date().addingTimeInterval($0) } ?? After.day(when, from: Date())
        let olds = Queue.removable(run, all: jobs).count
        jobs = Queue.later(jobs, run: id, until: day)
        guard jobs.contains(where: { $0.run == id && $0.askAt != nil }) else { return }
        // The app's own copies of shared videos are never asked about: they go now, not later.
        let ids = Set(run.map(\.id))
        for case .file(let b, let path) in Queue.spentCopies(run, left: jobs.filter { !ids.contains($0.id) }) { Inbox.dropCopy(path, in: Library.shared); let p = Place.file(bookmark: b, path: path); fileItems.removeAll { $0.place == p } }
        if noticeWhenDone, !AppModel.isDemo {
            Notice.later("later-" + id.uuidString, at: day, olds == 1 ? "Remove the old video?" : "Remove the old videos?",
                         "You made \(olds == 1 ? "a video" : "\(olds) videos") smaller \(when.ago) and wanted to be asked again.")
        }
        clock += 1; watchLater()
    }
    /// A tick on the card after a run, set or taken away by hand.
    func tick(_ run: [Job], _ p: Place) {
        guard let id = run.first?.run else { return }
        var s = tickOff[id] ?? []; if s.contains(p) { s.remove(p) } else { s.insert(p) }; tickOff[id] = s; keepTicks()
    }
    /// The app unticks an old video by itself only once: a tick set by hand afterwards stays.
    func untick(_ run: [Job], _ places: Set<Place>) {
        guard let id = run.first?.run else { return }
        let new = places.subtracting(tickSaid[id] ?? []); guard !new.isEmpty else { return }
        tickSaid[id, default: []].formUnion(new); tickOff[id, default: []].formUnion(new); keepTicks()
    }
    func keepTicks() {
        let runs = Set(tickOff.keys).union(tickSaid.keys)
        Library.keep(ticks: runs.map { Ticks(run: $0, off: Array(tickOff[$0] ?? []), said: Array(tickSaid[$0] ?? [])) })
    }
    /// At start: the ticks of the runs that still wait for their answer.
    func readTicks() {
        let runs = Set(jobs.map(\.run))
        for t in Library.ticksList() where runs.contains(t.run) { tickOff[t.run] = Set(t.off); tickSaid[t.run] = Set(t.said) }
    }
    /// "Ask now": the question comes back at once.
    func askNow(_ run: [Job]) {
        guard let id = run.first?.run else { return }
        jobs = jobs.map { j in var j = j; if j.run == id, j.askAt != nil { j.askAt = Date() }; return j }
        Notice.forget("later-" + id.uuidString); settleLater()
        // Never without a word: why the card did not come.
        if jobs.contains(where: { $0.run == id && $0.asked < 2 && ($0.askAt ?? .distantPast) > Date() }) { message = "A disk with one of these old videos is not connected. Connect it and press “Ask now” again; otherwise the app asks tomorrow." }
        else if !jobs.contains(where: { $0.run == id }) { message = "Nothing is left to decide for this run: its old videos are gone, or they are in the queue again." }
    }
    /// The day of a waiting run is there. An old video that is gone meanwhile (removed in Photos or the Finder) is not asked
    /// about; when none is left, the run is simply finished. A disk that is not connected just now: asked again tomorrow.
    func settleLater() {
        let now = Date(), photos = photoAccess == .authorized || photoAccess == .limited
        var seen = Set<UUID>()
        for j in jobs where j.asked < 2 && (j.askAt.map { $0 <= now } ?? false) && seen.insert(j.run).inserted {
            let places = Queue.removable(jobs.filter { $0.run == j.run }, all: jobs)
            let away = places.contains { p in
                guard case .file(_, let path) = p else { return false }
                return Library.diskAway(path)
            }
            if away { jobs = Queue.later(jobs, run: j.run, until: now.addingTimeInterval(86_400)); continue }
            // Photos is asked only when it may be: without the permission every video would look gone.
            let missing = places.filter { p in if case .photos = p { photos && !Library.exists(p) } else { !Library.exists(p) } }
            if !missing.isEmpty { forget(missing) }
            let run = jobs.filter { $0.run == j.run }
            if Queue.removable(run, all: jobs).isEmpty { answered(run, 2) }
        }
        clock += 1; watchLater()
    }
    /// With the app open over the day: the card comes by itself.
    func watchLater() {
        laterTask?.cancel(); laterTask = nil
        let now = Date()
        guard let next = jobs.filter({ $0.asked < 2 }).compactMap(\.askAt).filter({ $0 > now }).min() else { return }
        laterTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow) + 1))
            if Task.isCancelled { return }
            self?.laterTask = nil; self?.settleLater()
        }
    }

    // MARK: Second copy (49)

    /// A folder or disk for a second copy of every new video; nil switches it off. Says why it was not taken, or nil.
    func chooseSecond(_ u: URL?) -> String? {
        guard let u else { _ = Library.setSecond(nil); secondName = nil; secondOwed = []; Library.keep(owed: []); secondFault = nil; secondAway = false; return nil }
        if let f = try? Library.newFolder(), f.resolvingSymlinksInPath().path == u.resolvingSymlinksInPath().path { return "New videos are saved in that folder already. Choose another folder or disk for the second copy." }
        guard Library.setSecond(u) else { return "The app was not allowed to remember that folder. Please choose it again." }
        secondName = Library.secondName(); secondFault = nil; secondAway = false; secondSwept = false
        return nil
    }
    /// A new video was saved: its second copy is owed until it is made. A test minute gets none.
    func owe(_ j: Job, _ made: Place) {
        guard secondName != nil, j.test != true else { return }
        secondOwed.removeAll { $0.id == j.id }; secondOwed.append(SecondOwed(id: j.id, place: made, name: j.name, day: Date()))
        Library.keep(owed: secondOwed); settleSecond()
    }
    private func dropOwed(_ id: UUID) { secondOwed.removeAll { $0.id == id }; Library.keep(owed: secondOwed) }
    /// 0.8: the one line at the top of the queue while the folder or disk for second copies is away; nil when nothing waits for it.
    var secondWaitLine: String? {
        guard secondAway, let name = secondName, !secondOwed.isEmpty else { return nil }
        // (A disk is asked for by its own name, not by the folder on it.)
        let disk = Library.secondDisk()
        return After.secondWaits(secondOwed.count, name: disk ?? name, disk: disk != nil)
    }
    /// Makes the second copies that are owed, one after the other, behind everything else: the queue never waits for a slow disk.
    /// What cannot be copied now (the disk is away, or full) stays owed and is tried again when the app comes to the front,
    /// a disk is connected, or the next video is saved.
    func settleSecond() {
        guard secondName != nil, !secondOwed.isEmpty, secondTask == nil else { return }
        secondTask = Task { [weak self] in
            var tried = Set<UUID>()
            loop: while let self, let o = self.secondOwed.first(where: { !tried.contains($0.id) }) {
                tried.insert(o.id)
                let label = self.secondName ?? "the folder"
                guard let folder = Library.secondFolder() else { self.secondFault = "“\(label)” is not there now."; self.secondAway = true; break }
                if !self.secondSwept { self.secondSwept = true; let f = folder; await Task.detached(priority: .utility) { Library.sweepSecond(f) }.value }
                self.secondBusy = o.id
                let result: Result<URL, Error> = await Task.detached(priority: .utility) {
                    // Gone only when that is sure: without the Photos permission, or with its disk away, the video just cannot be seen.
                    do { switch Library.there(o.place) { case false?: throw LibraryError.gone; case nil: throw LibraryError.unsure; default: break }; return .success(try await Library.copyOut(o.place, name: o.name, to: folder, label: label)) }
                    catch { return .failure(error) }
                }.value
                self.secondBusy = nil
                switch result {
                case .success(let u):
                    self.secondAway = false
                    // Switched off meanwhile: the copy stays where it is, nothing more is noted.
                    guard let now = self.secondOwed.first(where: { $0.id == o.id }) else { continue }
                    // Renamed while it was copied: the copy gets the new name too.
                    if now.place != o.place || now.name != o.name {
                        let path = u.path, name = now.name
                        // (When the new name cannot be given, the copy stays under the name it has: never a second one.)
                        let moved = await Task.detached(priority: .utility, operation: { Library.renameSecond(path, to: name) }).value
                        self.took(o.id, moved ?? path); continue
                    }
                    self.took(o.id, u.path)
                case .failure(let e):
                    // The new video itself is gone (removed, or renamed in this moment and noted anew): nothing to copy.
                    if case LibraryError.gone = e { if self.secondOwed.first(where: { $0.id == o.id })?.place == o.place { self.dropOwed(o.id) } else { tried.remove(o.id) }; continue }
                    self.secondFault = (e as? LocalizedError)?.errorDescription ?? e.localizedDescription
                    Library.say("A second copy could not be made and waits: \(self.secondFault ?? "")")
                    // The folder for the copies is away: the others would fail the same way.
                    if case LibraryError.away = e { self.secondAway = true; break loop }
                    self.secondAway = false
                }
            }
            self?.secondTask = nil
        }
    }
    private func took(_ id: UUID, _ path: String) {
        dropOwed(id); secondFault = nil
        set(id) { $0.second = path }
        if let j = jobs.first(where: { $0.id == id }) { notePast(j) }
        else { changeHistory { $0.map { r in var r = r; for i in r.videos.indices where r.videos[i].id == id { r.videos[i].second = path }; return r } } }
    }
    /// A saved video got a new name: its second copy gets it too; one that is still owed waits under the new name.
    func moveSecond(_ j: inout Job, from old: Place, notes: inout [String]) async {
        if let i = secondOwed.firstIndex(where: { $0.id == j.id }), let made = j.made {
            secondOwed[i].place = made; secondOwed[i].name = j.name; Library.keep(owed: secondOwed); settleSecond(); return
        }
        guard let s = j.second else { return }
        let name = j.name, id = j.id
        if let n = await Task.detached(priority: .utility, operation: { Library.renameSecond(s, to: name) }).value { j.second = n; set(id) { $0.second = n } }
        else { let w = "The second copy of “\(name)” keeps its old name" + (Library.secondFolder() == nil ? ": “\(secondName ?? "its folder")” is not there now" : ""); if !notes.contains(w) { notes.append(w) } }
    }
    /// The line under a finished video about its second copy; `ok` false = it still waits. nil = there is none to speak of.
    func secondWords(_ j: Job) -> (words: String, ok: Bool)? {
        if let s = j.second { return ("Second copy in \(URL(fileURLWithPath: s).deletingLastPathComponent().lastPathComponent)", true) }
        guard secondOwed.contains(where: { $0.id == j.id }) else { return nil }
        if secondBusy == j.id { return ("Making the second copy", true) }
        return (secondFault.map { "Second copy waits: \($0)" } ?? "Second copy waits its turn", false)
    }

    // MARK: Show in Photos, in the Finder, in Files (14, 44)

    /// The word and mark of the button that shows a saved video where it lives.
    func showWord(_ p: Place) -> (word: String, symbol: String, colour: Color) {
        switch p {
        case .photos:
            #if os(macOS)
            return ("Show in Photos", "photo.on.rectangle", Look.green)
            #else
            return ("Open Photos", "photo.on.rectangle", Look.green)
            #endif
        case .file:
            #if os(macOS)
            return ("Show in Finder", "folder.fill", Look.brown)
            #else
            return ("Show in Files", "folder.fill", Look.brown)
            #endif
        }
    }
    func show(_ p: Place) {
        guard Library.exists(p) else { message = "This video is not there any more."; return }
        switch p {
        case .file(let b, let path):
            let u = Library.url(b, path: path)
            #if os(macOS)
            NSWorkspace.shared.activateFileViewerSelecting([u])
            #else
            var c = URLComponents(); c.scheme = "shareddocuments"; c.host = ""; c.path = u.deletingLastPathComponent().path
            let lost = "The Files app could not be opened. The video is in Files, under On My \(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"), in Compress."
            guard let x = c.url else { message = lost; return }
            UIApplication.shared.open(x) { ok in if !ok { Task { @MainActor in self.message = lost } } }
            #endif
        case .photos(let id):
            #if os(macOS)
            Task {
                let code = await PhotosKeyword.show(id)
                if code == -1743 || code == -1744 { await say("Photos did not let the app show the video. To allow it: System Settings › Privacy & Security › Automation › AMS Video Compress › Photos.") }
                else if code != 0 { await say("Photos could not show the video. It is in Photos, sorted under the day of the old one.") }
            }
            #else
            // Photos opens; it has no way to be sent to one video. The row says under which day it is sorted.
            if let x = URL(string: "photos-redirect://") { UIApplication.shared.open(x) }
            #endif
        }
    }
    /// Photos, in front (for getting a removed video back).
    func openPhotos() {
        #if os(macOS)
        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Photos") { NSWorkspace.shared.openApplication(at: u, configuration: NSWorkspace.OpenConfiguration()) }
        #else
        if let x = URL(string: "photos-redirect://") { UIApplication.shared.open(x) }
        #endif
    }

    // MARK: Share (43)

    /// The system's Share window with the new video. A Photos video is written out as a file first, which can take a moment.
    func share(_ p: Place, name: String) {
        guard sharing == nil else { return }
        sharing = p
        Task {
            do {
                let (u, done) = try await Library.toShare(p, name: name)
                sharing = nil; present(u, done)
            } catch { sharing = nil; await say("The video could not be made ready to share. \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)") }
        }
    }
    private func present(_ u: URL, _ done: @escaping @Sendable () -> Void) {
        #if os(macOS)
        guard let w = NSApp.keyWindow ?? NSApp.mainWindow, let v = w.contentView else { done(); return }
        let at = v.convert(w.mouseLocationOutsideOfEventStream, from: nil)
        NSSharingServicePicker(items: [u]).show(relativeTo: NSRect(x: at.x - 1, y: at.y - 1, width: 2, height: 2), of: v, preferredEdge: .minY)
        // The Share window does not say when it is finished with the file: the access is given back after a good while.
        Task { try? await Task.sleep(for: .seconds(900)); done() }
        #else
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive } ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard var top = scene?.keyWindow?.rootViewController else { done(); return }
        while let next = top.presentedViewController { top = next }
        let c = UIActivityViewController(activityItems: [u], applicationActivities: nil)
        c.completionWithItemsHandler = { _, _, _, _ in done() }
        c.popoverPresentationController?.sourceView = top.view
        c.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
        c.popoverPresentationController?.permittedArrowDirections = []
        top.present(c, animated: true)
        #endif
    }

    // MARK: One name for a whole run (45)

    /// The videos of a run that can get a name, oldest first; a video without a date last. Test minutes keep their names.
    func runVideos(_ run: UUID) -> [(id: UUID, date: Date?, jobs: [Job])] {
        Queue.groups(jobs.filter { $0.run == run && $0.test != true })
            .filter { g in g.contains { [.done, .waiting, .running].contains($0.state) } }
            .map { g in (id: g[0].id, date: g[0].clips.first.flatMap { item($0.id)?.date }, jobs: g) }
            .enumerated().sorted { a, b in (a.element.date ?? .distantFuture, a.offset) < (b.element.date ?? .distantFuture, b.offset) }.map(\.element)
    }
    /// Every video of the run gets the name with its number or its day; each size keeps its word at the end.
    func nameRun(_ run: UUID, _ base: String, _ then: NamePattern.Then) {
        let v = runVideos(run), names = NamePattern.names(base, days: v.map(\.date), then: then)
        rename(zip(v, names).map { (id: $0.0.id, base: $0.1, tags: nil) })
    }

    // MARK: Invented notes for pictures and tests

    /// `-open:history` and `-open:gone` with `-demo`: a few invented lines, made from the videos of the demo folder.
    func seedDemo() {
        guard AppModel.isDemo else { return }
        let now = Date(), l = Array(shown.prefix(4))
        if history.isEmpty {
            history = l.enumerated().map { n, v in
                let day = now.addingTimeInterval(-Double(n) * 3 * 86_400 - 5000)
                var videos = [PastVideo(id: UUID(), name: title(v) + " iPhone", word: "iphone", oldBytes: v.facts.bytes, newBytes: v.facts.bytes / 6, made: v.place, olds: [v.place], oldRemoved: n == 1 ? day : nil, second: n == 0 ? "/Volumes/Backup/Videos/\(title(v)) iPhone.mov" : nil)]
                if n == 0 { videos.append(PastVideo(id: UUID(), name: title(v) + " Memory", word: "memory", oldBytes: v.facts.bytes, newBytes: v.facts.bytes / 14, made: .file(bookmark: Data(), path: "/Films/x.mov"), olds: [v.place])) }
                return Past(id: UUID(), day: day, videos: videos)
            }
        }
        if goneLog.isEmpty {
            goneLog = [Gone(name: "Harbour morning", from: "Photos", bytes: 1_840_000_000, day: now.addingTimeInterval(-2 * 86_400), how: .photos),
                       Gone(name: "Birthday dinner", from: "Photos", bytes: 620_000_000, day: now.addingTimeInterval(-26 * 86_400), how: .photos),
                       Gone(name: "Drone over the lake", from: "Films", bytes: 2_310_000_000, day: now.addingTimeInterval(-5 * 86_400), how: .trash)]
        }
    }
}
