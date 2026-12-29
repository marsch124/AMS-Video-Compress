import AVFoundation
import CoreLocation
import Photos
import SwiftUI
import VideoCore
import VideoEngine

/// A video in the list, from Photos or from a file.
struct VideoItem: Identifiable, Equatable {
    var id: String
    var place: Place
    var title: String
    var date: Date?
    var facts: VideoFacts
    /// Why the app leaves it alone ("Slow motion"), or nil.
    var special: String?
    var coordinate: CLLocationCoordinate2D?
    /// The name of its file ("IMG_0042.MOV"), for the search and for telling what kind of video it is.
    var fileName: String?
    /// The camera that made it, when the video says so. Photos videos learn theirs later (AppModel.cameras).
    var camera: String?
    /// Made by this app: a smaller copy.
    var ours = false
    /// A recording of the screen.
    var screen = false
    static func == (a: VideoItem, b: VideoItem) -> Bool { a.id == b.id && a.title == b.title && a.facts == b.facts && a.special == b.special && a.fileName == b.fileName && a.camera == b.camera && a.ours == b.ours && a.screen == b.screen }
    var isPhoto: Bool { if case .photos = place { true } else { false } }
    var path: String? { if case .file(_, let p) = place { p } else { nil } }
}

/// An album in Photos that holds videos.
struct Album: Identifiable, Equatable, Codable { let id: String, title: String, videos: Int }

// (0.9: `KeptOld` and `Made`, the notes of kept old files and of made videos, live in Core/Notes.swift.)

enum LibraryError: LocalizedError {
    case gone, cloud(String), folder, locked(String), away(String), noRoom(String), unsure
    var errorDescription: String? {
        switch self {
        case .away(let f): "“\(f)” is not there now."
        case .unsure: "The new video cannot be reached now."
        case .noRoom(let f): "There is not enough room on “\(f)”."
        case .locked(let f): "the app may no longer change the folder \(f) (another folder for new files was chosen since). Give the name in Finder, or choose \(f) again in Settings"
        case .gone: "The video is not there any more."
        case .folder: "The folder for new files is not there. Choose one in Settings."
        case .cloud(let s): "The video could not be fetched from iCloud. \(s)"
        }
    }
}

/// One request to Photos that can be called off; answers exactly once.
final class Fetch: @unchecked Sendable {
    private let lock = NSLock()
    private var c: CheckedContinuation<OpenVideo, Error>?, id: PHImageRequestID?, off = false
    func begin(_ c: CheckedContinuation<OpenVideo, Error>) { lock.lock(); let o = off; if !o { self.c = c }; lock.unlock(); if o { c.resume(throwing: EngineError.stopped) } }
    func running(_ i: PHImageRequestID) { lock.lock(); id = i; let o = off; lock.unlock(); if o { PHImageManager.default().cancelImageRequest(i) } }
    func end(_ r: Result<OpenVideo, Error>) { lock.lock(); let k = c; c = nil; lock.unlock(); k?.resume(with: r) }
    func cancel() { lock.lock(); off = true; let i = id; lock.unlock(); if let i { PHImageManager.default().cancelImageRequest(i) }; end(.failure(EngineError.stopped)) }
}

/// Fetched in this run of the app (for `-cloud`, the pretended cloud of tests).
enum Fetched { nonisolated(unsafe) static var all = Set<String>() }

#if os(macOS)
/// Listens to how far the system is with loading one file.
final class FetchWatch: @unchecked Sendable {
    private let told: @Sendable (Double) -> Void; private var seen: NSKeyValueObservation?; private let lock = NSLock()
    init(_ told: @escaping @Sendable (Double) -> Void) { self.told = told }
    func take(_ p: Progress) { let o = p.observe(\.fractionCompleted, options: [.initial, .new]) { [told] p, _ in told(min(max(p.fractionCompleted, 0), 1)) }; lock.lock(); seen = o; lock.unlock() }
    func drop() { lock.lock(); seen = nil; lock.unlock() }
}
#endif

/// Tells when something changed in Photos.
final class PhotosWatch: NSObject, PHPhotoLibraryChangeObserver, @unchecked Sendable {
    private let told: @Sendable () -> Void
    init(_ told: @escaping @Sendable () -> Void) { self.told = told; super.init(); PHPhotoLibrary.shared().register(self) }
    func photoLibraryDidChange(_ c: PHChange) { told() }
}

/// Opens a video wherever it lives and keeps the door open while it is used.
final class OpenVideo: @unchecked Sendable {
    let asset: AVAsset
    private let url: URL?
    init(asset: AVAsset, url: URL?) { self.asset = asset; self.url = url }
    deinit { url?.stopAccessingSecurityScopedResource() }
}

enum Library {
    // MARK: Files

    static func bookmark(_ url: URL) -> Data {
        #if os(macOS)
        if let d = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) { return d }
        #endif
        if let d = try? url.bookmarkData() { return d }
        // (0.9: said in the diary; the video is then found by its place alone, which works while the app may read there.)
        say("The \(deviceWord) did not let the app note where a video lies, so it may not find it again after a restart")
        return Data()
    }
    /// Where a file is now, asked without connecting a disk or a share for it; nil when that cannot be told.
    static func quietURL(_ bookmark: Data) -> URL? {
        var stale = false
        #if os(macOS)
        if let u = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutMounting, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale) { return u }
        #endif
        return try? URL(resolvingBookmarkData: bookmark, options: [.withoutMounting, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
    }
    static func url(_ bookmark: Data, path: String) -> URL {
        var stale = false
        #if os(macOS)
        if let u = try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale) { return u }
        #endif
        if let u = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale) { return u }
        // The system may have moved the app's folder since.
        if let k = Inbox.copyKey(path) { return shared.appendingPathComponent(k) }
        return URL(fileURLWithPath: path)
    }
    static func isVideo(_ u: URL) -> Bool { Walk.isVideo(u) }
    static let support: URL = {
        let base = LaunchArg.value("-inbox").map { URL(fileURLWithPath: $0 + "-app", isDirectory: true) } ?? URL.applicationSupportDirectory
        let d = base.appendingPathComponent("AMSVideoCompress", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d
    }()
    /// Copies of shared videos, until they are made smaller. Not part of a device backup.
    static let shared: URL = {
        var d = support.appendingPathComponent("Shared", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        var v = URLResourceValues(); v.isExcludedFromBackup = true; try? d.setResourceValues(v); return d
    }()
    /// Where a new video lies from the moment it is finished until it is saved. Tests and pictures get a folder of their own
    /// beside their invented videos (0.9): test copies share the Mac's temporary folder, and one copy that clears half-made
    /// videos away at its start must never take the video another copy has just finished.
    static let temp: URL = {
        guard let d = LaunchArg.value("-demo") else { return FileManager.default.temporaryDirectory }
        let u = URL(fileURLWithPath: d + "-tmp", isDirectory: true)
        return (try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)) != nil ? u : FileManager.default.temporaryDirectory
    }()
    static var inbox: URL? { if let d = LaunchArg.value("-inbox") { return URL(fileURLWithPath: d, isDirectory: true) }; return AppModel.isDemo ? nil : Inbox.box() }
    static func isCloudOnly(_ p: Place) -> Bool { if case .file(_, let path) = p { Walk.isCloudOnly(path) } else { false } }

    // MARK: The videos on this Mac

    /// What was read from a file once, so the next look through the Mac is quick.
    struct Known: Codable { var w = 0.0, h = 0.0, fps = 0.0, seconds = 0.0; var sound = true; var date: Date?; var special: String?; var broken = false; var mark: Data?; var codec: String?
        /// 0.5: the camera, whether this app made it, and that both were asked for (v 2).
        var camera: String?; var ours: Bool?; var v: Int? }
    /// Tests and pictures keep their own: a look through invented folders must not wipe what is known of the real ones.
    static let knownFile = support.appendingPathComponent(LaunchArg.has("-demo") ? "mac-facts-demo.json" : "mac-facts.json")

    /// `have`: what is listed already, by key. Gives rows in portions, biggest first, and at the end the whole list.
    static func mac(_ roots: [URL], have: [String: VideoItem], _ portion: @escaping @MainActor ([VideoItem], Bool, [String: VideoItem], [String], Int, Walk.Left) -> Void) async {
        var known = (try? JSONDecoder().decode([String: Known].self, from: Data(contentsOf: knownFile))) ?? [:]
        var found: [Walk.Found] = [], unread: [String] = [], paths = Set<String>(), left = Walk.Left()
        // A chosen folder inside another chosen one is looked through with the outer one, so nothing is counted twice.
        // Not so when the outer look never goes there: the Library folder (WhatsApp's folder), hidden folders, the inside of apps.
        let there = roots.filter { (try? $0.checkResourceIsReachable()) == true }
        let inside: (URL) -> Bool = { r in there.contains { o in
            let base = o.path.hasSuffix("/") ? o.path : o.path + "/"
            guard o.path != r.path, r.path.hasPrefix(base) else { return false }
            let parts = r.path.dropFirst(base.count).split(separator: "/")
            return parts.first != "Library" && !parts.contains { $0.hasPrefix(".") || $0.contains(".app") || $0.hasSuffix("library") || $0 == "node_modules" }
        } }
        // Every chosen folder is looked through (a video is listed once); what an inner one left out is counted with the outer one.
        for r in there { let (v, u, l) = Walk.find(in: r, stop: { Task.isCancelled }); found += v.filter { paths.insert($0.url.path).inserted }; if !inside(r) { unread += u; left = left + l } }
        if Task.isCancelled { return }
        found.sort { $0.bytes > $1.bytes }
        var wrote = Date(), silent = 0, dead: [String: Int] = [:]
        var out: [VideoItem] = [], fresh: [VideoItem] = [], keys: [String: VideoItem] = [:], used: [String: Known] = [:], told = Date()
        for f in found {
            if Task.isCancelled { return }
            var k = known[f.key]
            // Remembered before the format was: read once more.
            // Likewise before the camera was (0.5).
            if let old = k, old.codec == nil || (old.v ?? 0) < 2, !old.broken, old.special == nil { k = nil }
            if k == nil {
                // `-cloud:<part of a name>` (tests and pictures only): that video is shown as if it were only in the cloud.
                if f.cloudOnly || (LaunchArg.has("-demo") && LaunchArg.value("-cloud").map { f.url.lastPathComponent.contains($0) } == true && !Fetched.all.contains(f.url.path)) { k = Known(date: f.made, special: cloudWord) }
                else {
                    // No answer in 20 seconds (a sleeping network disk): left out this time, asked again the next.
                    // Three in a row from one folder: the rest of that folder is not asked now.
                    let r = roots.first { f.url.path.hasPrefix($0.path) }?.path ?? ""
                    if dead[r, default: 0] >= 3 { silent += 1; continue }
                    guard let n = await within(20, { await read(f) }) else { silent += 1; dead[r, default: 0] += 1; continue }
                    dead[r] = 0; k = n
                }
                known[f.key] = k
                // A long first look is not lost when the app is closed in the middle.
                if Date().timeIntervalSince(wrote) > 10 { wrote = Date(); do { try JSONEncoder().encode(known).write(to: knownFile, options: .atomic) } catch { notKept("what the app read of this Mac’s videos", error) } }
            }
            guard var k else { continue }
            if k.broken { used[f.key] = k; continue }
            if k.mark == nil { let m = bookmark(f.url); k.mark = m.isEmpty ? nil : m }
            used[f.key] = k
            let v = have[f.key] ?? VideoItem(id: "file:" + f.url.path, place: .file(bookmark: k.mark ?? Data(), path: f.url.path), title: f.url.deletingPathExtension().lastPathComponent, date: k.date,
                                             facts: VideoFacts(width: k.w, height: k.h, fps: k.fps, seconds: k.seconds, bytes: f.bytes, hasSound: k.sound, codec: k.codec, wrap: Words.wrap(f.url.path)), special: k.special,
                                             fileName: f.url.lastPathComponent, camera: k.camera, ours: k.ours ?? false, screen: Find.isScreenRecording(f.url.lastPathComponent))
            keys[f.key] = v; out.append(v); fresh.append(v)
            if Date().timeIntervalSince(told) > 0.5 { let now = fresh; fresh = []; told = Date(); await portion(now, false, [:], [], 0, Walk.Left()) }
        }
        do { try JSONEncoder().encode(used).write(to: knownFile, options: .atomic) } catch { notKept("what the app read of this Mac’s videos", error) }
        await portion(out, true, keys, unread, silent, left)
    }
    private static func read(_ f: Walk.Found) async -> Known {
        let asset = AVURLAsset(url: f.url); var n = Known(date: f.made)
        guard let x = try? await Compressor.facts(asset, bytes: f.bytes) else { n.broken = true; return n }
        n.w = x.width; n.h = x.height; n.fps = x.fps; n.seconds = x.seconds; n.sound = x.hasSound; n.codec = x.codec; n.special = await Compressor.special(asset)
        n.camera = await Compressor.camera(asset); n.ours = await Compressor.isOurs(asset); n.v = 2
        if let m = try? await asset.load(.creationDate), let d = try? await m.load(.dateValue) { n.date = d }
        return n
    }
    /// nil when it takes longer; the work itself is left behind, never waited for.
    static func within<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async -> T) async -> T? {
        let (s, c) = AsyncStream<T?>.makeStream()
        let a = Task { c.yield(await work()); c.finish() }
        let b = Task { try? await Task.sleep(for: .seconds(seconds)); if !Task.isCancelled { c.yield(nil); c.finish(); a.cancel() } }
        defer { b.cancel() }
        for await x in s { return x }
        return nil
    }
    static let cloudWord = "In the cloud"

    #if os(macOS)
    static func hasRoom(toFetch bytes: Int64, at u: URL) -> Bool {
        guard let v = try? u.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]), let free = v.volumeAvailableCapacityForImportantUsage, free > 0 else { return true }
        return free > bytes + 1_000_000_000
    }
    /// Brings a video that is only in the cloud onto this Mac and says how far it is. Waits until it is here.
    static func fetch(_ place: Place, told: @escaping @Sendable (Double) -> Void) async throws {
        guard case .file(let b, let path) = place else { return }
        let u = url(b, path: path); let held = u.startAccessingSecurityScopedResource(); defer { if held { u.stopAccessingSecurityScopedResource() } }
        try? FileManager.default.startDownloadingUbiquitousItem(at: u)
        // The system tells how far the download is, when it knows.
        let watch = FetchWatch(told)
        let listener = Progress.addSubscriber(forFileURL: u) { p in watch.take(p); return { watch.drop() } }
        defer { Progress.removeSubscriber(listener); watch.drop() }
        // Asking to read the file makes the system load it, whatever cloud it is in, and waits for it.
        let c = NSFileCoordinator()
        var failed: Error?
        do {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, Error>) in
                    DispatchQueue.global(qos: .userInitiated).async {
                        var e: NSError?
                        c.coordinate(readingItemAt: u, options: [], error: &e) { _ in }
                        if let e { k.resume(throwing: e) } else { k.resume() }
                    }
                }
            } onCancel: { c.cancel() }
        } catch { failed = error }
        if Task.isCancelled {
            // Stop: the system may go on loading by itself. Sending the half-loaded video back ends that and frees the space.
            if Walk.isCloudOnly(u.path) { try? FileManager.default.evictUbiquitousItem(at: u) }
            throw CancellationError()
        }
        if let failed { throw failed }
        Fetched.all.insert(u.path)
        guard !Walk.isCloudOnly(u.path) else { throw LibraryError.cloud("It is still only in the cloud.") }
    }
    #endif

    static func item(file url: URL) async -> VideoItem? {
        let held = url.startAccessingSecurityScopedResource()
        defer { if held { url.stopAccessingSecurityScopedResource() } }
        guard let v = try? url.resourceValues(forKeys: [.fileSizeKey, .creationDateKey]), let size = v.fileSize else { return nil }
        let asset = AVURLAsset(url: url)
        guard let facts = try? await Compressor.facts(asset, bytes: Int64(size)) else { return nil }
        var date = v.creationDate
        if let m = try? await asset.load(.creationDate), let d = try? await m.load(.dateValue) { date = d }
        return VideoItem(id: "file:" + url.path, place: .file(bookmark: bookmark(url), path: url.path), title: url.deletingPathExtension().lastPathComponent, date: date, facts: facts, special: await Compressor.special(asset),
                         fileName: url.lastPathComponent, camera: await Compressor.camera(asset), ours: await Compressor.isOurs(asset), screen: Find.isScreenRecording(url.lastPathComponent))
    }

    // MARK: Photos

    /// Every video in Photos. The weights are read one by one, so new rows come in portions, and at the end the whole list.
    static func photos(_ portion: @escaping @MainActor ([VideoItem], Bool) -> Void) async {
        // 0.5 keeps the whole file name, not only its kind: for the search, screen recordings and this app's own videos.
        let known = (UserDefaults.standard.dictionary(forKey: "weights") as? [String: Int]) ?? [:], knownNames = (UserDefaults.standard.dictionary(forKey: "names") as? [String: String]) ?? [:]
        var names: [String: String] = [:]
        let sizeWords = SizeChoice.allCases.map(\.word)
        let o = PHFetchOptions(); o.sortDescriptors = [NSSortDescriptor(key: "duration", ascending: false)]
        let all = PHAsset.fetchAssets(with: .video, options: o)
        var out: [VideoItem] = [], fresh: [VideoItem] = [], weights: [String: Int] = [:], learned = known
        for i in 0..<all.count {
            if Task.isCancelled { return }
            let a = all.object(at: i)
            let key = a.localIdentifier + "·\(Int(a.modificationDate?.timeIntervalSince1970 ?? 0))"
            var bytes = known[key] ?? 0, name = knownNames[key]
            if bytes == 0 || name == nil { let r = resource(a); bytes = bytes > 0 ? bytes : weight(r); name = r?.originalFilename }
            if let name { names[key] = name }
            let wrap = name.flatMap(Words.wrap)
            if bytes > 0 { weights[key] = bytes; learned[key] = bytes }
            let day = a.creationDate?.formatted(.dateTime.day().month(.abbreviated).year()) ?? "Video"
            let v = VideoItem(id: "photo:" + a.localIdentifier, place: .photos(id: a.localIdentifier), title: day, date: a.creationDate,
                                 facts: VideoFacts(width: Double(a.pixelWidth), height: Double(a.pixelHeight), fps: 30, seconds: a.duration, bytes: Int64(bytes), wrap: wrap),
                                 special: special(a), coordinate: a.location?.coordinate, fileName: name,
                                 // This app saves its videos as "<name> <size word>.mov"; a camera writes ".MOV".
                                 ours: name.map { $0.hasSuffix(".mov") && Find.endsInSizeWord($0, words: sizeWords, numbered: false) } ?? false,
                                 screen: a.mediaSubtypes.contains(.videoScreenRecording) || name.map(Find.isScreenRecording) == true)
            out.append(v); fresh.append(v)
            if i % 500 == 499 { let now = fresh; fresh = []; await portion(now, false) }
            if i % 3000 == 2999 { UserDefaults.standard.set(learned, forKey: "weights"); UserDefaults.standard.set(knownNames.merging(names) { $1 }, forKey: "names") }
        }
        UserDefaults.standard.set(weights, forKey: "weights"); UserDefaults.standard.set(names, forKey: "names"); UserDefaults.standard.removeObject(forKey: "wraps")
        let now = out; await portion(now, true)
    }
    static func special(_ a: PHAsset) -> String? {
        if a.mediaSubtypes.contains(.videoHighFrameRate) { return "Slow motion" }
        if a.mediaSubtypes.contains(.videoCinematic) { return "Cinematic" }
        if a.mediaSubtypes.contains(.spatialMedia) { return "Spatial" }
        if a.mediaSubtypes.contains(.videoTimelapse) { return nil }
        return nil
    }
    static func resource(_ a: PHAsset) -> PHAssetResource? {
        let r = PHAssetResource.assetResources(for: a)
        return r.first { $0.type == .fullSizeVideo } ?? r.first { $0.type == .video }
    }
    static func weight(_ r: PHAssetResource?) -> Int { (r?.value(forKey: "fileSize") as? NSNumber)?.intValue ?? 0 }
    static func weight(_ a: PHAsset) -> Int { weight(resource(a)) }
    /// How a Photos video is packed and how many pictures a second it has, read only when it lies on this device: never fetched for this.
    static func format(photo id: String) async -> (codec: String?, fps: Double?, camera: String?, ours: Bool?) {
        guard let a = photo(id) else { return (nil, nil, nil, nil) }
        let o = PHVideoRequestOptions(); o.isNetworkAccessAllowed = false; o.version = .current; o.deliveryMode = .highQualityFormat   // the real one, never a small stand-in
        let v: OpenVideo? = await withCheckedContinuation { c in PHImageManager.default().requestAVAsset(forVideo: a, options: o) { x, _, _ in c.resume(returning: x.map { OpenVideo(asset: $0, url: nil) }) } }
        guard let v else { return (nil, nil, nil, nil) }
        let rate = try? await v.asset.loadTracks(withMediaType: .video).first?.load(.nominalFrameRate)
        let codec = await Compressor.codec(v.asset)
        // The app's own line in the video settles whether it is one of its copies; the name alone can mislead ("Northern Light.mov").
        return (codec, rate.flatMap { $0 > 0 ? Double($0) : nil }, await Compressor.camera(v.asset), codec == nil ? nil : await Compressor.isOurs(v.asset))
    }

    // MARK: Albums (0.5)

    /// Your own albums that hold at least one video, by name.
    static func albums() -> [Album] {
        var out: [Album] = []
        let o = PHFetchOptions(); o.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil).enumerateObjects { c, _, _ in
            let n = PHAsset.fetchAssets(in: c, options: o).count
            if n > 0 { out.append(Album(id: c.localIdentifier, title: c.localizedTitle ?? "Album", videos: n)) }
        }
        return out.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }
    /// The videos of one album, as ids of the list.
    static func albumVideos(_ id: String) -> Set<String> {
        guard let c = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject else { return [] }
        let o = PHFetchOptions(); o.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
        var out = Set<String>()
        PHAsset.fetchAssets(in: c, options: o).enumerateObjects { a, _, _ in out.insert("photo:" + a.localIdentifier) }
        return out
    }

    // MARK: What this app made (0.5)

    static let madeFile = support.appendingPathComponent(LaunchArg.has("-demo") ? "made-demo.json" : "made.json")
    static func madeList() -> [Made] { open([Made].self, madeFile, "the list of videos this app made").value ?? [] }
    static func keep(made l: [Made]) { do { try JSONEncoder().encode(Array(l.suffix(5000))).write(to: madeFile, options: .atomic) } catch { notKept("the list of videos this app made", error) } }
    /// The new videos of the list that are still where they were saved, by key. One question to Photos for all of them.
    static func stillThere(_ l: [Made]) -> Set<String> {
        var out = Set<String>()
        let ids = l.compactMap { if case .photos(let id) = $0.new { id } else { nil } }
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if !ids.isEmpty, status == .authorized || status == .limited { PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { a, _, _ in out.insert("photo:" + a.localIdentifier) } }
        // A file counts only with the weight it was saved with: another video may lie under that name by now.
        for m in l { if case .file = m.new, let n = m.newBytes, n > 0, exists(m.new), bytes(m.new) == n { out.insert(m.new.key) } }
        return out
    }
    static func photo(_ id: String) -> PHAsset? { PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject }

    // MARK: Opening

    static func open(_ place: Place, fetching: (@Sendable (Double) -> Void)? = nil) async throws -> OpenVideo {
        switch place {
        case .file(let b, let path):
            let u = url(b, path: path)
            let held = u.startAccessingSecurityScopedResource()
            guard FileManager.default.fileExists(atPath: u.path) else { if held { u.stopAccessingSecurityScopedResource() }; throw LibraryError.gone }
            return OpenVideo(asset: AVURLAsset(url: u), url: held ? u : nil)
        case .photos(let id):
            guard let a = photo(id) else { throw LibraryError.gone }
            let o = PHVideoRequestOptions(); o.isNetworkAccessAllowed = true; o.version = .current; o.deliveryMode = .highQualityFormat
            o.progressHandler = { p, _, _, _ in fetching?(p) }
            let fetch = Fetch()
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { c in
                    fetch.begin(c)
                    fetch.running(PHImageManager.default().requestAVAsset(forVideo: a, options: o) { asset, _, info in
                        if let asset { fetch.end(.success(OpenVideo(asset: asset, url: nil))) }
                        else { fetch.end(.failure(LibraryError.cloud((info?[PHImageErrorKey] as? Error)?.localizedDescription ?? ""))) }
                    })
                }
            } onCancel: { fetch.cancel() }
        }
    }
    static func bytes(_ place: Place) -> Int64 {
        switch place {
        case .photos(let id): return photo(id).map { Int64(weight($0)) } ?? 0
        case .file(let b, let path):
            let u = url(b, path: path); let held = u.startAccessingSecurityScopedResource(); defer { if held { u.stopAccessingSecurityScopedResource() } }
            return ((try? FileManager.default.attributesOfItem(atPath: u.path)[.size]) as? NSNumber)?.int64Value ?? 0
        }
    }
    static func exists(_ place: Place) -> Bool {
        switch place {
        case .photos(let id): return photo(id) != nil
        case .file(let b, let path):
            let u = url(b, path: path); let held = u.startAccessingSecurityScopedResource(); defer { if held { u.stopAccessingSecurityScopedResource() } }
            return FileManager.default.fileExists(atPath: u.path) && !inTrash(u)
        }
    }
    /// A bookmark follows its file into the Trash; there it does not count as kept.
    /// The same holds for the folder where the Mac app keeps old files for 30 days (0.6).
    static func inTrash(_ u: URL) -> Bool {
        let p = u.resolvingSymlinksInPath().path
        if p.contains("/.Trash/") || p.contains("/.Trashes/") || p.hasSuffix("/.Trash") { return true }
        #if os(macOS)
        if p.hasPrefix(keptFolder.resolvingSymlinksInPath().path + "/") { return true }
        #endif
        var r = FileManager.URLRelationship.other
        try? FileManager.default.getRelationship(&r, of: .trashDirectory, in: [], toItemAt: u)
        return r == .contains
    }

    // MARK: What was being saved when the app was closed

    private static let savingLock = NSLock()
    /// From several threads at once since two videos can be made together (0.6).
    static func saving(_ job: UUID, _ p: Place?) {
        savingLock.lock(); defer { savingLock.unlock() }
        var all = UserDefaults.standard.dictionary(forKey: "saving") as? [String: Data] ?? [:]
        all[job.uuidString] = p.flatMap { try? JSONEncoder().encode($0) }
        UserDefaults.standard.set(all, forKey: "saving")
    }
    /// 0.9: the videos that have a mark "being saved".
    static func savingMarks() -> [UUID] { ((UserDefaults.standard.dictionary(forKey: "saving") as? [String: Data]) ?? [:]).keys.compactMap { UUID(uuidString: $0) } }
    /// The new video, if it had been saved before the app was closed.
    static func saved(_ job: UUID) -> Place? {
        guard let d = (UserDefaults.standard.dictionary(forKey: "saving") as? [String: Data])?[job.uuidString], let p = try? JSONDecoder().decode(Place.self, from: d) else { return nil }
        guard case .file(_, let path) = p else { return exists(p) ? p : nil }
        // The chosen folder's door must be open before its files can be seen.
        // (0.8: it may also lie beside its old video, in a folder the app looks through.)
        let f = try? newFolder()
        let held = f?.startAccessingSecurityScopedResource() ?? false; defer { if held { f?.stopAccessingSecurityScopedResource() } }
        return FileManager.default.fileExists(atPath: path) ? .file(bookmark: bookmark(URL(fileURLWithPath: path)), path: path) : nil
    }
    /// Half-made videos of an earlier run of the app.
    static func sweep() {
        if let f = try? newFolder() {
            let held = f.startAccessingSecurityScopedResource(); defer { if held { f.stopAccessingSecurityScopedResource() } }
            for n in (try? FileManager.default.contentsOfDirectory(atPath: f.path)) ?? [] where n.hasPrefix(".AMS-") && n.hasSuffix(".mov") && UUID(uuidString: String(n.dropFirst(5).dropLast(4))) != nil { try? FileManager.default.removeItem(at: f.appendingPathComponent(n)) }
        }
        // 0.8: half files left beside old videos.
        // (One that cannot be removed now, its disk being away, is tried again at the next start.)
        let left = (UserDefaults.standard.stringArray(forKey: "halves") ?? []).filter { p in
            if (try? FileManager.default.removeItem(atPath: p)) != nil { return false }
            return FileManager.default.fileExists(atPath: p) || !FileManager.default.fileExists(atPath: (p as NSString).deletingLastPathComponent)
        }
        if left.isEmpty { UserDefaults.standard.removeObject(forKey: "halves") } else { UserDefaults.standard.set(Array(left.suffix(50)), forKey: "halves") }
        // 0.9 (pull-the-plug test): the engine writes a new video in a folder the system names after the app as its name is
        // written ("NSIRD_AMS Video Compress_…"). The app looked for "NSIRD_AMSVideoCompress", a name those folders never
        // had on the Mac, so a video that was half written when the app ended stayed in the temporary folder. Now every
        // name the app goes by is looked for, and only those: they are the app's own.
        // (A test copy has its own folder for finished videos; in the Mac's temporary folder, which it shares, it clears only its own engine's folders.)
        let t = FileManager.default.temporaryDirectory, own = temp != t, info = Bundle.main.infoDictionary
        let rooms = Set([ProcessInfo.processInfo.processName, info?["CFBundleName"] as? String, info?["CFBundleDisplayName"] as? String, info?["CFBundleExecutable"] as? String].compactMap { $0 }).map { "NSIRD_" + $0 + "_" }
        for d in [temp, t.appendingPathComponent("TemporaryItems", isDirectory: true)] {
            for n in (try? FileManager.default.contentsOfDirectory(atPath: d.path)) ?? [] {
                let stem = (n as NSString).deletingPathExtension
                if rooms.contains(where: n.hasPrefix) || ((!own || d == temp) && (n.hasPrefix("compare-") || n.hasPrefix("rename-") || n.hasPrefix("share-") || n.hasPrefix("still-") || (n.hasSuffix(".mov") && UUID(uuidString: stem) != nil))) { try? FileManager.default.removeItem(at: d.appendingPathComponent(n)) }
            }
        }
    }
    /// 0.9 (his pick 5): before a video is made, the disk it will LAND on is looked at, not only the Mac's own disk where
    /// it is made: its room, and the biggest file it takes (an old-style disk takes none over 4 GB). Before, a new video
    /// for an almost full or old-style disk was made to the end and failed only when it was moved there.
    /// nil = fine (or it cannot be told, which never refuses); else the sentence for the row.
    static func landing(for job: Job, way: SaveWay) -> String? {
        guard case .file(let b, let path)? = job.clips.first?.place else { return nil }
        /// What the disk of this folder says to a file of the planned weight, in words; nil = it fits (or the disk gives no figure).
        func refusal(_ door: URL) -> String? {
            let held = door.startAccessingSecurityScopedResource(); defer { if held { door.stopAccessingSecurityScopedResource() } }
            var at = door
            // The folder may not be made yet: its nearest folder that is there stands on the same disk.
            while !FileManager.default.fileExists(atPath: at.path), at.path != "/" { at = at.deletingLastPathComponent() }
            guard let v = try? at.resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeMaximumFileSizeKey, .volumeLocalizedNameKey, .volumeIdentifierKey]) else { return nil }
            // On the disk where it is made, the room was measured already (`hasRoom`), more strictly.
            let here = (try? temp.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier
            let same = here.flatMap { h in v.volumeIdentifier.map { h.isEqual($0) } } ?? false
            let disk = v.volumeLocalizedName ?? at.lastPathComponent
            switch Trust.landing(bytes: job.planBytes, free: same ? nil : v.volumeAvailableCapacity.map(Int64.init), biggest: v.volumeMaximumFileSize.map(Int64.init)) {
            case .fine: return nil
            case .full: return "There is not enough room on “\(disk)” for the new video (about \(Words.size(job.planBytes))). Make room there, or choose another folder for new files in Settings."
            case .tooBigForDisk: return "“\(disk)” takes no file over \(Words.size(Int64(v.volumeMaximumFileSize ?? 0))), and the new video would be about \(Words.size(job.planBytes)). Choose a lighter size, or another folder for new files in Settings."
            }
        }
        #if os(macOS)
        // Beside the old video, under the same conditions as saving itself. When it does not fit there, saving falls back
        // to the folder for new files (and says so on the queue line), so that folder decides (0.9, second reviewer: before
        // this, a video whose old one lies on an almost full disk was refused although it would have been saved).
        if way.beside, job.clips.count == 1, !Inbox.isCopy(path) {
            let old = url(b, path: path), beside = old.deletingLastPathComponent()
            let h = old.startAccessingSecurityScopedResource(); defer { if h { old.stopAccessingSecurityScopedResource() } }
            if FileManager.default.isWritableFile(atPath: beside.path), refusal(beside) == nil { return nil }
        }
        #endif
        // (No folder: saving says so itself, in its own words.)
        guard let door = try? newFolder() else { return nil }
        return refusal(door)
    }
    static func hasRoom(for bytes: Int64) -> Bool {
        guard let v = try? FileManager.default.temporaryDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]), let free = v.volumeAvailableCapacityForImportantUsage, free > 0 else { return true }
        return free > bytes * 2 + 200_000_000
    }

    // MARK: Saving

    /// 0.8, Mac: a new file may go beside its old video, and gets the Finder tag "Compressed".
    struct SaveWay: Sendable { var beside = false; var tag = false }
    static let compressedTag = "Compressed"
    /// Back to where the old one lives: Photos, or the folder for new files.
    static func save(_ made: URL, job: Job, way: SaveWay = SaveWay()) async throws -> (Place, note: String) {
        guard case .photos(let id)? = job.clips.first?.place else { return try saveFile(made, job: job, way: way) }
        let old = photo(id)
        var newID = ""
        try await PHPhotoLibrary.shared().performChanges {
            let r = PHAssetCreationRequest.forAsset()
            let o = PHAssetResourceCreationOptions(); o.originalFilename = Words.fileName(job.name) + ".mov"
            r.addResource(with: .video, fileURL: made, options: o)
            r.creationDate = old?.creationDate; r.location = old?.location; r.isFavorite = old?.isFavorite ?? false
            guard let p = r.placeholderForCreatedAsset else { return }
            newID = p.localIdentifier
            saving(job.id, .photos(id: newID))
        }
        guard !newID.isEmpty, let new = photo(newID) else { throw LibraryError.gone }
        return (.photos(id: newID), await albums(new, like: old, tags: job.tags))
    }
    /// Albums on their own: if they are refused (only some photos allowed), the video is still saved.
    /// The albums of `old`, and one album for each tag. Says so when the tags could not be given.
    /// `dropped`: tags that were taken off. Their albums are not copied, and a video that stays where it is leaves them.
    private static func albums(_ new: PHAsset, like old: PHAsset?, tags: [String], dropped: [String] = []) async -> String {
        do { try await PHPhotoLibrary.shared().performChanges {
            let p = new
            let mine = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
            let off = { (c: PHAssetCollection) in dropped.contains { c.localizedTitle?.caseInsensitiveCompare($0) == .orderedSame } }
            var albums: [PHAssetCollection] = []
            if let old {
                PHAssetCollection.fetchAssetCollectionsContaining(old, with: .album, options: nil).enumerateObjects { c, _, _ in
                    if c.assetCollectionSubtype == .albumRegular, !off(c) { albums.append(c) }
                }
            } else if !dropped.isEmpty {
                PHAssetCollection.fetchAssetCollectionsContaining(p, with: .album, options: nil).enumerateObjects { c, _, _ in
                    if c.assetCollectionSubtype == .albumRegular, off(c), c.canPerform(.removeContent) { PHAssetCollectionChangeRequest(for: c)?.removeAssets([p] as NSArray) }
                }
            }
            for tag in tags {
                var found: PHAssetCollection?
                mine.enumerateObjects { c, _, stop in if c.localizedTitle?.caseInsensitiveCompare(tag) == .orderedSame { found = c; stop.pointee = true } }
                if let found { if !albums.contains(found) { albums.append(found) } }
                else { PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: tag).addAssets([p] as NSArray) }
            }
            for a in albums where a.canPerform(.addContent) { PHAssetCollectionChangeRequest(for: a)?.addAssets([p] as NSArray) }
        } } catch { if !tags.isEmpty { return "Saved, but without its tags" } }
        return ""
    }

    // MARK: A new name for a video that is saved already

    /// Files are renamed where they lie. Photos cannot rename a saved video: it is saved once more under the new name,
    /// with everything the first copy had. Gives the place it has now.
    /// `spare` is the first copy in Photos, which the caller removes (one question of Photos for all of them).
    /// `name` is set when the name had to get a number because it was taken ("Boat 2 iPhone").
    static func rename(_ made: Place, base: String, word: String, nameChanged: Bool, tags: [String], dropped: [String], tagsChanged: Bool) async throws -> (place: Place, name: String?, note: String, spare: Place?) {
        let name = "\(base) \(word)"
        switch made {
        case .file(let b, let path):
            let u = url(b, path: path), folder = u.deletingLastPathComponent()
            // The folder's own door: the door of a file alone does not let it be renamed.
            let door = try? newFolder(); let doorHeld = door?.startAccessingSecurityScopedResource() ?? false; defer { if doorHeld { door?.stopAccessingSecurityScopedResource() } }
            let held = u.startAccessingSecurityScopedResource(); defer { if held { u.stopAccessingSecurityScopedResource() } }
            guard FileManager.default.fileExists(atPath: u.path), !inTrash(u) else { throw LibraryError.gone }
            var out = u, real: String?
            let now = u.deletingPathExtension().lastPathComponent, ext = u.pathExtension.isEmpty ? "mov" : u.pathExtension
            // Room for a number and the size word inside the 120 letters a file name may have: else two tries would be the same name.
            let base = String(base.prefix(90)).trimmingCharacters(in: .whitespaces)
            if nameChanged, now != Words.fileName(name) {
                // The number goes before the size word ("Boat 2 iPhone"), so the name stays "name + size".
                // Only other letters big or small: the file itself would stand in the way.
                let free = Words.freeName(base) { let n = Words.fileName("\($0) \(word)"); return n.caseInsensitiveCompare(now) != .orderedSame && FileManager.default.fileExists(atPath: folder.appendingPathComponent(n + "." + ext).path) }
                if free != base { real = "\(free) \(word)" }
                out = folder.appendingPathComponent(Words.fileName("\(free) \(word)") + "." + ext)
                do { if out.path != u.path { try FileManager.default.moveItem(at: u, to: out) } }
                catch let e as CocoaError where e.code == .fileWriteNoPermission || e.code == .fileReadNoPermission { throw LibraryError.locked(folder.lastPathComponent) }
                Plug.at("renamed")   // (pull-the-plug test: the file has its new name; the queue does not know yet)
            }
            #if os(macOS)
            // (0.8: the app's own tag "Compressed" stays on the file when his tags change.)
            if tagsChanged {
                let had = (try? out.resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? []
                try? (out as NSURL).setResourceValue(tags + (had.contains(compressedTag) && !tags.contains(compressedTag) ? [compressedTag] : []), forKey: .tagNamesKey)
            }
            #endif
            return (.file(bookmark: bookmark(out), path: out.path), real, "", nil)
        case .photos(let id):
            guard let first = photo(id) else { throw LibraryError.gone }
            guard nameChanged else { return (made, nil, tagsChanged ? await albums(first, like: nil, tags: tags, dropped: dropped) : "", nil) }
            guard let res = resource(first) else { throw LibraryError.gone }
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("rename-" + UUID().uuidString + ".mov")
            defer { try? FileManager.default.removeItem(at: tmp) }
            let o = PHAssetResourceRequestOptions(); o.isNetworkAccessAllowed = true
            try await PHAssetResourceManager.default().writeData(for: res, toFile: tmp, options: o)
            var newID = ""
            try await PHPhotoLibrary.shared().performChanges {
                let r = PHAssetCreationRequest.forAsset()
                let c = PHAssetResourceCreationOptions(); c.originalFilename = Words.fileName(name) + ".mov"
                r.addResource(with: .video, fileURL: tmp, options: c)
                r.creationDate = first.creationDate; r.location = first.location; r.isFavorite = first.isFavorite; r.isHidden = first.isHidden
                newID = r.placeholderForCreatedAsset?.localIdentifier ?? ""
            }
            guard !newID.isEmpty, let new = photo(newID) else { throw LibraryError.gone }
            return (.photos(id: newID), nil, await albums(new, like: first, tags: tags, dropped: dropped), made)
        }
    }

    /// Throws when the chosen folder is not there: a new video must never land in a hidden place.
    static func newFolder() throws -> URL {
        #if os(macOS)
        // Tests and pictures save beside their own invented videos, never in the real folder.
        if let d = LaunchArg.value("-demo") {
            let u = URL(fileURLWithPath: d + "-new", isDirectory: true)
            try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u
        }
        if let d = UserDefaults.standard.data(forKey: "newFolder") {
            var stale = false
            guard let u = try? URL(resolvingBookmarkData: d, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale) else { throw LibraryError.folder }
            let held = u.startAccessingSecurityScopedResource(); defer { if held { u.stopAccessingSecurityScopedResource() } }
            guard FileManager.default.fileExists(atPath: u.path), !inTrash(u) else { throw LibraryError.folder }
            if let d = renewed(u, stale: stale, "the folder for new files") { UserDefaults.standard.set(d, forKey: "newFolder") }
            return u
        }
        let base = URL.moviesDirectory
        #else
        let base = LaunchArg.value("-inbox").map { URL(fileURLWithPath: $0 + "-new", isDirectory: true) } ?? URL.documentsDirectory
        #endif
        return base.appendingPathComponent("AMS Video Compress", isDirectory: true)
    }
    private static func saveFile(_ made: URL, job: Job, way: SaveWay) throws -> (Place, note: String) {
        var note = ""
        #if os(macOS)
        // 0.8: beside the old video, when that is asked for and the app may write there (a folder or disk it looks through).
        // Where it may not (a single video added by hand), the folder for new files takes it, and the row says so.
        // Not for a video shared into the app (its own hidden copy is cleared away later, and the new video with it), and not for a joined one.
        if way.beside, job.clips.count == 1, case .file(let b, let path)? = job.clips.first?.place, !Inbox.isCopy(path) {
            let old = url(b, path: path), folder = old.deletingLastPathComponent()
            let h = old.startAccessingSecurityScopedResource(); defer { if h { old.stopAccessingSecurityScopedResource() } }
            if FileManager.default.isWritableFile(atPath: folder.path), FileManager.default.fileExists(atPath: made.path) {
                let half = folder.appendingPathComponent(".AMS-" + job.id.uuidString + ".mov").path
                var halves = UserDefaults.standard.stringArray(forKey: "halves") ?? []
                halves.append(half); UserDefaults.standard.set(halves, forKey: "halves")
                defer { UserDefaults.standard.set((UserDefaults.standard.stringArray(forKey: "halves") ?? []).filter { $0 != half }, forKey: "halves") }
                if let p = try? put(made, job: job, in: folder, way: way) { return (p, "") }
            }
            // (Moved away and lost on the way: nothing is left to save elsewhere.)
            guard FileManager.default.fileExists(atPath: made.path) else { throw LibraryError.gone }
            note = "Saved in the folder for new files: the app may not write beside the old video"
        }
        #endif
        let folder = try newFolder()
        let held = folder.startAccessingSecurityScopedResource(); defer { if held { folder.stopAccessingSecurityScopedResource() } }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (try put(made, job: job, in: folder, way: way), note)
    }
    private static func put(_ made: URL, job: Job, in folder: URL, way: SaveWay) throws -> Place {
        let name = Words.fileName(job.name)
        var out = folder.appendingPathComponent(name + ".mov"), n = 2
        while FileManager.default.fileExists(atPath: out.path) { out = folder.appendingPathComponent("\(name) \(n).mov"); n += 1 }
        // First under a hidden name on the same disk, then renamed: never a half video under its real name.
        let half = folder.appendingPathComponent(".AMS-" + job.id.uuidString + ".mov")
        try? FileManager.default.removeItem(at: half)
        do { try FileManager.default.moveItem(at: made, to: half) } catch { try? FileManager.default.removeItem(at: half); throw error }
        Plug.at("hidden")   // (pull-the-plug test: in its folder under its hidden name)
        // 0.9 (pull-the-plug test): the day of the old video and the Finder tags are given while the file still has its
        // hidden name. Before, they came after the real name: ended in between, the app left a new video dated today.
        if case .file(let b, let path)? = job.clips.first?.place {
            let u = url(b, path: path); let h = u.startAccessingSecurityScopedResource(); defer { if h { u.stopAccessingSecurityScopedResource() } }
            if let a = try? FileManager.default.attributesOfItem(atPath: u.path) {
                do { try FileManager.default.setAttributes([.creationDate: a[.creationDate] as Any, .modificationDate: a[.modificationDate] as Any].compactMapValues { $0 as? Date }, ofItemAtPath: half.path) }
                catch { say("A new file could not get the day of its old video as its own day in the Finder (the day inside the video is kept)") }
            }
        }
        #if os(macOS)
        let tags = job.tags + (way.tag && !job.tags.contains(compressedTag) ? [compressedTag] : [])
        if !tags.isEmpty { do { try (half as NSURL).setResourceValue(tags, forKey: .tagNamesKey) } catch { say("A new file could not get its Finder tags: \(error.localizedDescription)") } }
        #endif
        saving(job.id, .file(bookmark: Data(), path: out.path))
        do { try FileManager.default.moveItem(at: half, to: out) } catch { saving(job.id, nil); try? FileManager.default.removeItem(at: half); throw error }
        Plug.at("moved")   // (pull-the-plug test: under its real name; the queue does not know yet)
        return .file(bookmark: bookmark(out), path: out.path)
    }

    /// 0.8: a still picture of a video. A Photos video gets it in Photos (its date and place with it); a file gets a
    /// HEIC file in the folder for new files. Says where it went.
    static func save(still picture: CGImage, of place: Place, name: String, date: Date?, place spot: (lat: Double, lon: Double)?) async throws -> String {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("still-" + UUID().uuidString + ".heic")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try Compressor.write(still: picture, to: tmp, date: date, place: spot)
        if case .photos(let id) = place {
            let old = photo(id)
            try await PHPhotoLibrary.shared().performChanges {
                let r = PHAssetCreationRequest.forAsset()
                let o = PHAssetResourceCreationOptions(); o.originalFilename = name + ".heic"
                r.addResource(with: .photo, fileURL: tmp, options: o)
                r.creationDate = date ?? old?.creationDate
                r.location = old?.location ?? spot.map { CLLocation(latitude: $0.lat, longitude: $0.lon) }
            }
            return "Saved in Photos: “\(name)”"
        }
        let folder = try newFolder()
        let held = folder.startAccessingSecurityScopedResource(); defer { if held { folder.stopAccessingSecurityScopedResource() } }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let free = Words.freeName(name) { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0 + ".heic").path) }
        let out = folder.appendingPathComponent(free + ".heic")
        try FileManager.default.moveItem(at: tmp, to: out)
        if let date { try? FileManager.default.setAttributes([.creationDate: date, .modificationDate: date], ofItemAtPath: out.path) }
        return "Saved in \(folder.lastPathComponent): “\(free)”"
    }

    #if os(macOS)
    private static let finderLine = DispatchQueue(label: "finder-comment", qos: .utility)
    @MainActor private static var finderDeaf = false
    #endif
    /// 0.8, Mac: the app's line as the Finder comment of a new file ("AMS Video Compress: iPhone · 412 MB → 96 MB · 29 Dec 2026").
    /// Written into the file itself (Spotlight finds it), and given to the Finder so Get Info shows it. The Finder is asked
    /// away from the screen; when the Mac does not let the app ask it, the line in the file stays.
    static func comment(_ made: Place, _ line: String) {
        #if os(macOS)
        guard case .file(let b, let path) = made else { return }
        let u = url(b, path: path); let held = u.startAccessingSecurityScopedResource(); defer { if held { u.stopAccessingSecurityScopedResource() } }
        if let d = try? PropertyListSerialization.data(fromPropertyList: line, format: .binary, options: 0) {
            _ = d.withUnsafeBytes { setxattr(u.path, "com.apple.metadata:kMDItemFinderComment", $0.baseAddress, d.count, 0, 0) }
        }
        guard !LaunchArg.has("-demo") else { return }
        let quoted = { (s: String) in "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        let script = "with timeout of 5 seconds\ntell application \"Finder\" to set comment of (POSIX file \(quoted(u.path)) as alias) to \(quoted(line))\nend timeout"
        // One file at a time: while the Mac asks, once, whether the app may tell the Finder, the others wait behind it.
        // After a no, nothing is sent. The script itself runs where the system wants it, on the main thread.
        finderLine.async {
            let finder = NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder")
            guard AEDeterminePermissionToAutomateTarget(finder.aeDesc, typeWildCard, typeWildCard, true) == noErr else { say("The Mac does not let the app tell the Finder, so new files get no Finder comment. System Settings › Privacy & Security › Automation changes that"); return }
            DispatchQueue.main.async {
                // (A Finder that does not answer is not asked again until the app is opened anew: no standing still per file.)
                guard !finderDeaf else { return }
                var e: NSDictionary?; NSAppleScript(source: script)?.executeAndReturnError(&e)
                if let code = e?[NSAppleScript.errorNumber] as? Int { if code == -1712 || code == -1743 { finderDeaf = true }; say("The Finder did not take the comment of a new file" + (finderDeaf ? ": it gave no answer, or the Mac does not let the app tell the Finder (System Settings › Privacy & Security › Automation)" : "")) }
            }
        }
        #endif
    }

    // MARK: Removing

    /// 0.9 (his pick 2): right before an old video goes, the new one that takes its place is opened once more: pictures
    /// from five places along it must be drawn (`Compressor.opens`). Before, only its weight was compared.
    /// nil = it cannot be told now, and that never holds a removal back: a new video that lies only in iCloud is not
    /// fetched for this look (Photos or the cloud holds it, and its weight was compared).
    static func opensNow(_ p: Place) async -> Bool? {
        switch p {
        case .file(let b, let path):
            let u = url(b, path: path); let held = u.startAccessingSecurityScopedResource(); defer { if held { u.stopAccessingSecurityScopedResource() } }
            guard FileManager.default.fileExists(atPath: u.path) else { return false }
            if Walk.isCloudOnly(u.path) { return nil }
            return await Compressor.opens(AVURLAsset(url: u))
        case .photos(let id):
            guard let a = photo(id) else { return false }
            let o = PHVideoRequestOptions(); o.isNetworkAccessAllowed = false; o.version = .current; o.deliveryMode = .highQualityFormat
            let v: OpenVideo? = await withCheckedContinuation { c in PHImageManager.default().requestAVAsset(forVideo: a, options: o) { x, _, _ in c.resume(returning: x.map { OpenVideo(asset: $0, url: nil) }) } }
            guard let v else { return nil }
            return await Compressor.opens(v.asset)
        }
    }

    /// Photos asks once for all of them; files go to the Trash. Says which are really gone.
    /// `keep` (Mac): a file is kept 30 days in the app instead, where that is a move on the same disk; else the Trash, as before.
    static func remove(_ places: [Place], keep: Bool = false) async -> [Place] { await removeTelling(places, keep: keep).map(\.place) }
    /// 0.7: also says where each one went, for the list of removed old videos.
    /// `before` (0.9): it had gone before this was asked. The app was ended right after removing it, or it was put into the Trash by hand.
    struct Removal { let place: Place; let how: Gone.How; var kept = false; var before = false }
    static func removeTelling(_ places: [Place], keep: Bool = false) async -> [Removal] {
        let ids = places.compactMap { if case .photos(let id) = $0 { id } else { nil } }
        if !ids.isEmpty {
            try? await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)) }
        }
        // A file counts as removed only when the Trash really took it (a drive that is not connected did not).
        var gone = places.filter { if case .photos = $0 { !exists($0) } else { false } }.map { Removal(place: $0, how: .photos) }
        for case .file(let b, let path) in places {
            let u = url(b, path: path); let held = u.startAccessingSecurityScopedResource(); defer { if held { u.stopAccessingSecurityScopedResource() } }
            // Already removed before (a bookmark follows its file into the Trash and into the 30-day folder): not once more.
            // 0.9 (pull-the-plug test): but it counts as gone. Before, it was passed over: when the app had been ended right
            // after removing, the card never closed ("Nothing was removed") and the History never said the old video went.
            if inTrash(u) {
                let p = Place.file(bookmark: b, path: path)
                var kept = false
                #if os(macOS)
                kept = isKept(.file(bookmark: b, path: u.resolvingSymlinksInPath().path))
                #endif
                if !gone.contains(where: { $0.place == p }) { gone.append(Removal(place: p, how: .trash, kept: kept, before: true)) }
                continue
            }
            #if os(macOS)
            if keep, hold(u) != nil { gone.append(Removal(place: .file(bookmark: b, path: path), how: .trash, kept: true)); Plug.at("one"); continue }
            #endif
            do { try FileManager.default.trashItem(at: u, resultingItemURL: nil); gone.append(Removal(place: .file(bookmark: b, path: path), how: .trash)) }
            catch {
                // (Second review round: a file that is no longer there does not "stay where it is".)
                if !FileManager.default.fileExists(atPath: u.path), !diskAway(path) { say("An old file was no longer where it had been, so there was nothing to move to the Trash") }
                else { say("An old file could not be moved to the Trash, so it stays where it is: \(error.localizedDescription)") }
            }
            Plug.at("one")   // (pull-the-plug test: one old video is removed, the others not yet)
        }
        return gone
    }

    // MARK: Trust (0.6)

    /// Date and place of the saved new video against its old one, where the user sees them: in Photos, or the file's own date.
    /// nil = cannot be said from here (the old one has none; a file's place lives in the video itself).
    static func keptWhereSaved(_ made: Place, old: Place) -> (date: Bool?, place: Bool?, photos: Bool) {
        switch (made, old) {
        case (.photos(let n), .photos(let o)):
            guard let new = photo(n), let was = photo(o) else { return (nil, nil, false) }
            let date = was.creationDate.map { d in new.creationDate.map { abs($0.timeIntervalSince(d)) < 1.5 } ?? false }
            let place = was.location.map { l in new.location.map { $0.distance(from: l) < 100 } ?? false }
            return (date, place, true)
        case (.file, .file):
            func day(_ p: Place) -> Date? {
                guard case .file(let b, let path) = p else { return nil }
                let u = url(b, path: path); let held = u.startAccessingSecurityScopedResource(); defer { if held { u.stopAccessingSecurityScopedResource() } }
                return (try? FileManager.default.attributesOfItem(atPath: u.path))?[.creationDate] as? Date
            }
            guard let was = day(old), let now = day(made) else { return (nil, nil, false) }
            return (abs(now.timeIntervalSince(was)) < 2, nil, false)
        default: return (nil, nil, false)
        }
    }

    /// The video's own file on this device, to read from. For a Photos video its original; nil when that is only in iCloud,
    /// or is not one plain file. `keep` must live as long as the file is read; `done` gives the access back.
    private static func localFile(_ p: Place) async -> (url: URL, keep: AnyObject?, done: () -> Void)? {
        switch p {
        case .file(let b, let path):
            // Reading a file that is only in the cloud would fetch it.
            if Walk.isCloudOnly(path) { return nil }
            let u = url(b, path: path); let held = u.startAccessingSecurityScopedResource()
            return (u, nil, { if held { u.stopAccessingSecurityScopedResource() } })
        case .photos(let id):
            guard let a = photo(id) else { return nil }
            let o = PHVideoRequestOptions(); o.isNetworkAccessAllowed = false; o.version = .original; o.deliveryMode = .highQualityFormat
            let fetch = Fetch()
            let open = try? await withCheckedThrowingContinuation { (c: CheckedContinuation<OpenVideo, Error>) in
                fetch.begin(c)
                fetch.running(PHImageManager.default().requestAVAsset(forVideo: a, options: o) { asset, _, _ in
                    if let asset { fetch.end(.success(OpenVideo(asset: asset, url: nil))) } else { fetch.end(.failure(LibraryError.gone)) }
                })
            }
            guard let asset = open?.asset as? AVURLAsset else { return nil }
            return (asset.url, asset, {})
        }
    }
    /// Is `b` really a second copy of the video at `a`? Both are read as files (a Photos video: its original, when it is on this
    /// device): not one and the same file reached by two ways (a Photos library that points at files in a folder), and the same
    /// bytes from the first to the last. When one of them cannot be read here, the answer is no.
    static func isOtherCopy(_ a: Place, _ b: Place) async -> Bool {
        guard let fa = await localFile(a) else { return false }
        defer { fa.done() }
        guard let fb = await localFile(b) else { return false }
        defer { fb.done() }
        let ua = fa.url, ub = fb.url
        return withExtendedLifetime((fa.keep, fb.keep)) { sameBytes(ua, ub) }
    }
    /// The same content, byte for byte, from the first to the last: a copy that is damaged somewhere in between is not the same.
    static func sameBytes(_ ua: URL, _ ub: URL) -> Bool {
        if ua.resolvingSymlinksInPath().path == ub.resolvingSymlinksInPath().path { return false }
        if let ia = try? ua.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier, let ib = try? ub.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier, ia.isEqual(ib) { return false }
        guard let fa = try? FileHandle(forReadingFrom: ua), let fb = try? FileHandle(forReadingFrom: ub) else { return false }
        defer { try? fa.close(); try? fb.close() }
        guard let size = try? fa.seekToEnd(), let other = try? fb.seekToEnd(), size == other, size > 0 else { return false }
        guard (try? fa.seek(toOffset: 0)) != nil, (try? fb.seek(toOffset: 0)) != nil else { return false }
        var read: UInt64 = 0
        while read < size {
            let same: Bool = autoreleasepool {
                guard let x = try? fa.read(upToCount: 4_194_304), let y = try? fb.read(upToCount: 4_194_304), !x.isEmpty, x == y else { return false }
                read += UInt64(x.count); return true
            }
            if !same { return false }
        }
        return read == size
    }

    #if os(macOS)
    // MARK: Old files kept 30 days (0.6, Mac)

    static let keptFolder = support.appendingPathComponent(LaunchArg.has("-demo") ? "Kept-demo" : "Kept", isDirectory: true)
    static let keptFile = support.appendingPathComponent(LaunchArg.has("-demo") ? "kept-demo.json" : "kept.json")
    private static let keptPrefixes = [keptFolder.path + "/", keptFolder.resolvingSymlinksInPath().path + "/"]
    /// A file the app keeps for 30 days is never listed as a video (a look through the whole disk would find it).
    static func isKept(_ p: Place) -> Bool { if case .file(_, let path) = p { keptPrefixes.contains { path.hasPrefix($0) } } else { false } }
    /// Newest first.
    static func keptList() -> [KeptOld] { (open([KeptOld].self, keptFile, "the list of old files kept \(Trust.keepDays) days").value ?? []).sorted { $0.day > $1.day } }
    private static func keep(kept l: [KeptOld]) { do { try JSONEncoder().encode(l).write(to: keptFile, options: .atomic) } catch { notKept("the list of old files kept \(Trust.keepDays) days", error) } }
    /// Each kept file lies in a folder of its own, so two with the same name never meet.
    static func keptPlace(_ k: KeptOld) -> URL { keptFolder.appendingPathComponent(k.id.uuidString, isDirectory: true).appendingPathComponent(k.name) }

    /// Moves an old file into the app's own folder instead of the Trash. Only on the same disk, where that is a move and not
    /// a copy of gigabytes. nil = not kept here, and nothing was changed: the caller sends it to the Trash.
    /// The list is read, changed and written from the main thread (the page, the sweep) and from the removing thread.
    private static let keptLock = NSRecursiveLock()
    static func hold(_ u: URL) -> KeptOld? {
        keptLock.lock(); defer { keptLock.unlock() }
        let fm = FileManager.default
        try? fm.createDirectory(at: keptFolder, withIntermediateDirectories: true)
        // Never a file that is in the folder already, or in the Trash.
        guard !inTrash(u) else { return nil }
        guard let a = try? u.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier, let b = try? keptFolder.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier, a.isEqual(b) else { return nil }
        let bytes = ((try? fm.attributesOfItem(atPath: u.path)[.size]) as? NSNumber)?.int64Value ?? 0
        let k = KeptOld(id: UUID(), name: u.lastPathComponent, from: u.path, bytes: bytes, day: Date())
        let room = keptFolder.appendingPathComponent(k.id.uuidString, isDirectory: true)
        // 0.9 (pull-the-plug test): where it came from is written beside it first. Ended between the move and the list,
        // the app found the file again but no longer knew its folder, and Put back could only use the folder for new files.
        do { try fm.createDirectory(at: room, withIntermediateDirectories: true); try? Data(u.path.utf8).write(to: room.appendingPathComponent(".from")); try fm.moveItem(at: u, to: room.appendingPathComponent(k.name)) }
        catch { try? fm.removeItem(at: room); return nil }
        Plug.at("kept")   // (pull-the-plug test: the old file is in the app's keeping; its list does not know yet)
        keep(kept: keptList() + [k]); return k
    }
    /// At the start: what was kept longer than 30 days goes to the Trash. A file in the folder that the list does not know
    /// (the app was closed in that very moment) is listed from today. A listed file that is gone leaves the list.
    static func sweepKept(now: Date = Date()) -> [KeptOld] {
        keptLock.lock(); defer { keptLock.unlock() }
        let fm = FileManager.default, was = keptList()
        var out: [KeptOld] = []
        for k in was {
            let f = keptPlace(k)
            guard fm.fileExists(atPath: f.path) else { continue }
            if now.timeIntervalSince(k.day) > Double(Trust.keepDays) * 86_400 {
                if (try? fm.trashItem(at: f, resultingItemURL: nil)) != nil { try? fm.removeItem(at: f.deletingLastPathComponent()); continue }
                say("An old file kept longer than \(Trust.keepDays) days could not be moved to the Trash; it stays in the app’s list")
            }
            out.append(k)
        }
        let known = Set(was.map(\.id))
        for d in (try? fm.contentsOfDirectory(atPath: keptFolder.path)) ?? [] {
            guard let id = UUID(uuidString: d), !known.contains(id) else { continue }
            let room = keptFolder.appendingPathComponent(d, isDirectory: true)
            // (0.9: a folder without a file was made in the moment the app ended, before the file was moved in: it goes.)
            // (Only when it could be read and holds nothing but the note of where a file came from.)
            guard let inside = try? fm.contentsOfDirectory(atPath: room.path) else { continue }
            guard let n = inside.first(where: { !$0.hasPrefix(".") }) else { if inside.allSatisfy({ $0 == ".from" }) { try? fm.removeItem(at: room) }; continue }
            let bytes = ((try? fm.attributesOfItem(atPath: room.appendingPathComponent(n).path)[.size]) as? NSNumber)?.int64Value ?? 0
            out.append(KeptOld(id: id, name: n, from: (try? String(contentsOf: room.appendingPathComponent(".from"), encoding: .utf8)) ?? "", bytes: bytes, day: now))
        }
        if out != was { keep(kept: out) }
        return out.sorted { $0.day > $1.day }
    }
    /// Back to where it was. If that folder is gone or may not be written to: into the folder for new files. A taken name gets a number.
    static func putBack(_ k: KeptOld) throws -> URL {
        keptLock.lock(); defer { keptLock.unlock() }
        let fm = FileManager.default, f = keptPlace(k)
        guard fm.fileExists(atPath: f.path) else { keep(kept: keptList().filter { $0.id != k.id }); throw LibraryError.gone }
        func free(_ folder: URL) -> URL {
            let stem = (k.name as NSString).deletingPathExtension, ext = (k.name as NSString).pathExtension
            let n = Words.freeName(stem) { fm.fileExists(atPath: folder.appendingPathComponent(ext.isEmpty ? $0 : $0 + "." + ext).path) }
            return folder.appendingPathComponent(ext.isEmpty ? n : n + "." + ext)
        }
        var out: URL?
        if !k.from.isEmpty {
            let home = URL(fileURLWithPath: k.from).deletingLastPathComponent()
            if fm.fileExists(atPath: home.path) { let to = free(home); if (try? fm.moveItem(at: f, to: to)) != nil { out = to } }
        }
        if out == nil {
            let folder = try newFolder(); let held = folder.startAccessingSecurityScopedResource(); defer { if held { folder.stopAccessingSecurityScopedResource() } }
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let to = free(folder); try fm.moveItem(at: f, to: to); out = to
        }
        try? fm.removeItem(at: f.deletingLastPathComponent())
        keep(kept: keptList().filter { $0.id != k.id })
        return out ?? f
    }
    /// "Remove now": to the Trash. Gives those that could not go; they stay kept.
    static func dropKept(_ l: [KeptOld]) -> [KeptOld] {
        keptLock.lock(); defer { keptLock.unlock() }
        let fm = FileManager.default
        var stuck: [KeptOld] = [], gone = Set<UUID>()
        for k in l {
            let f = keptPlace(k)
            if !fm.fileExists(atPath: f.path) || (try? fm.trashItem(at: f, resultingItemURL: nil)) != nil { try? fm.removeItem(at: f.deletingLastPathComponent()); gone.insert(k.id) } else { stuck.append(k) }
        }
        keep(kept: keptList().filter { !gone.contains($0.id) })
        return stuck
    }
    #endif
}

/// Small pictures of videos, kept in memory.
@MainActor
enum Thumbs {
    private static let cache: NSCache<NSString, CGImageBox> = { let c = NSCache<NSString, CGImageBox>(); c.countLimit = 600; return c }()
    final class CGImageBox { let i: CGImage; init(_ i: CGImage) { self.i = i } }
    static func known(_ id: String) -> CGImage? { cache.object(forKey: id as NSString)?.i }
    static func get(_ place: Place, id: String, side: CGFloat = 400) async -> CGImage? {
        if let k = known(id) { return k }
        if Library.isCloudOnly(place) { return nil }   // a small picture must not fetch the whole video
        var image: CGImage?
        if case .photos(let pid) = place {
            guard let a = Library.photo(pid) else { return nil }
            let o = PHImageRequestOptions(); o.isNetworkAccessAllowed = true; o.deliveryMode = .highQualityFormat; o.resizeMode = .fast
            image = await withCheckedContinuation { c in
                PHImageManager.default().requestImage(for: a, targetSize: CGSize(width: side, height: side), contentMode: .aspectFill, options: o) { i, _ in
                    #if os(macOS)
                    c.resume(returning: i?.cgImage(forProposedRect: nil, context: nil, hints: nil))
                    #else
                    c.resume(returning: i?.cgImage)
                    #endif
                }
            }
        } else if let v = try? await Library.open(place) {
            let g = AVAssetImageGenerator(asset: v.asset); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: side, height: side)
            image = try? await g.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
        }
        if let image { cache.setObject(CGImageBox(image), forKey: id as NSString) }
        return image
    }
}
