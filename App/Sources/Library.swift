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
    static func == (a: VideoItem, b: VideoItem) -> Bool { a.id == b.id && a.title == b.title && a.facts == b.facts && a.special == b.special }
}

enum LibraryError: LocalizedError {
    case gone, cloud(String)
    var errorDescription: String? {
        switch self {
        case .gone: "The video is not there any more."
        case .cloud(let s): "The video could not be fetched from iCloud. \(s)"
        }
    }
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
        return (try? url.bookmarkData()) ?? Data()
    }
    static func url(_ bookmark: Data, path: String) -> URL {
        var stale = false
        #if os(macOS)
        if let u = try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale) { return u }
        #endif
        return (try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale)) ?? URL(fileURLWithPath: path)
    }
    static func isVideo(_ u: URL) -> Bool { ["mov", "mp4", "m4v", "qt"].contains(u.pathExtension.lowercased()) }

    static func item(file url: URL) async -> VideoItem? {
        let held = url.startAccessingSecurityScopedResource()
        defer { if held { url.stopAccessingSecurityScopedResource() } }
        guard let v = try? url.resourceValues(forKeys: [.fileSizeKey, .creationDateKey]), let size = v.fileSize else { return nil }
        let asset = AVURLAsset(url: url)
        guard let facts = try? await Compressor.facts(asset, bytes: Int64(size)) else { return nil }
        var date = v.creationDate
        if let m = try? await asset.load(.creationDate), let d = try? await m.load(.dateValue) { date = d }
        return VideoItem(id: "file:" + url.path, place: .file(bookmark: bookmark(url), path: url.path), title: url.deletingPathExtension().lastPathComponent, date: date, facts: facts)
    }

    // MARK: Photos

    /// Every video in Photos. The weights are read one by one, so they come in portions.
    static func photos(_ portion: @escaping @MainActor ([VideoItem], Bool) -> Void) async {
        let known = (UserDefaults.standard.dictionary(forKey: "weights") as? [String: Int]) ?? [:]
        let o = PHFetchOptions(); o.sortDescriptors = [NSSortDescriptor(key: "duration", ascending: false)]
        let all = PHAsset.fetchAssets(with: .video, options: o)
        var out: [VideoItem] = [], weights: [String: Int] = [:]
        for i in 0..<all.count {
            if Task.isCancelled { return }
            let a = all.object(at: i)
            let key = a.localIdentifier + "·\(Int(a.modificationDate?.timeIntervalSince1970 ?? 0))"
            let bytes = known[key] ?? weight(a)
            if bytes > 0 { weights[key] = bytes }
            let day = a.creationDate?.formatted(.dateTime.day().month(.abbreviated).year()) ?? "Video"
            out.append(VideoItem(id: "photo:" + a.localIdentifier, place: .photos(id: a.localIdentifier), title: day, date: a.creationDate,
                                 facts: VideoFacts(width: Double(a.pixelWidth), height: Double(a.pixelHeight), fps: 30, seconds: a.duration, bytes: Int64(bytes)),
                                 special: special(a), coordinate: a.location?.coordinate))
            if i % 100 == 99 { let now = out; await portion(now, false) }
        }
        UserDefaults.standard.set(weights, forKey: "weights")
        let now = out; await portion(now, true)
    }
    static func special(_ a: PHAsset) -> String? {
        if a.mediaSubtypes.contains(.videoHighFrameRate) { return "Slow motion" }
        if a.mediaSubtypes.contains(.videoCinematic) { return "Cinematic" }
        if a.mediaSubtypes.contains(.spatialMedia) { return "Spatial" }
        if a.mediaSubtypes.contains(.videoTimelapse) { return nil }
        return nil
    }
    static func weight(_ a: PHAsset) -> Int {
        let r = PHAssetResource.assetResources(for: a)
        guard let one = r.first(where: { $0.type == .fullSizeVideo }) ?? r.first(where: { $0.type == .video }) else { return 0 }
        return (one.value(forKey: "fileSize") as? NSNumber)?.intValue ?? 0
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
            return try await withCheckedThrowingContinuation { c in
                PHImageManager.default().requestAVAsset(forVideo: a, options: o) { asset, _, info in
                    if let asset { c.resume(returning: OpenVideo(asset: asset, url: nil)) }
                    else { c.resume(throwing: LibraryError.cloud((info?[PHImageErrorKey] as? Error)?.localizedDescription ?? "")) }
                }
            }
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
            return FileManager.default.fileExists(atPath: u.path)
        }
    }

    // MARK: Saving

    /// Back to where the old one lives: Photos, or the folder for new files.
    static func save(_ made: URL, job: Job) async throws -> Place {
        guard case .photos(let id)? = job.clips.first?.place else { return try saveFile(made, job: job) }
        let old = photo(id)
        var newID = ""
        try await PHPhotoLibrary.shared().performChanges {
            let r = PHAssetCreationRequest.forAsset()
            let o = PHAssetResourceCreationOptions(); o.originalFilename = Words.fileName(job.name) + ".mov"
            r.addResource(with: .video, fileURL: made, options: o)
            r.creationDate = old?.creationDate; r.location = old?.location; r.isFavorite = old?.isFavorite ?? false
            guard let p = r.placeholderForCreatedAsset else { return }
            newID = p.localIdentifier
            let mine = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
            var albums: [PHAssetCollection] = []
            if let old {
                PHAssetCollection.fetchAssetCollectionsContaining(old, with: .album, options: nil).enumerateObjects { c, _, _ in
                    if c.assetCollectionSubtype == .albumRegular { albums.append(c) }
                }
            }
            for tag in job.tags {
                var found: PHAssetCollection?
                mine.enumerateObjects { c, _, stop in if c.localizedTitle?.caseInsensitiveCompare(tag) == .orderedSame { found = c; stop.pointee = true } }
                if let found { if !albums.contains(found) { albums.append(found) } }
                else { PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: tag).addAssets([p] as NSArray) }
            }
            for a in albums where a.canPerform(.addContent) { PHAssetCollectionChangeRequest(for: a)?.addAssets([p] as NSArray) }
        }
        guard !newID.isEmpty, photo(newID) != nil else { throw LibraryError.gone }
        return .photos(id: newID)
    }

    static var newFolder: URL {
        #if os(macOS)
        // Tests and pictures save beside their own invented videos, never in the real folder.
        if let d = LaunchArg.value("-demo") {
            let u = URL(fileURLWithPath: d + "-new", isDirectory: true)
            try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u
        }
        if let d = UserDefaults.standard.data(forKey: "newFolder") { return url(d, path: "") }
        let base = URL.moviesDirectory
        #else
        let base = URL.documentsDirectory
        #endif
        return base.appendingPathComponent("AMS Video Compress", isDirectory: true)
    }
    private static func saveFile(_ made: URL, job: Job) throws -> Place {
        let folder = newFolder
        let held = folder.startAccessingSecurityScopedResource(); defer { if held { folder.stopAccessingSecurityScopedResource() } }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = Words.fileName(job.name)
        var out = folder.appendingPathComponent(name + ".mov"), n = 2
        while FileManager.default.fileExists(atPath: out.path) { out = folder.appendingPathComponent("\(name) \(n).mov"); n += 1 }
        try FileManager.default.moveItem(at: made, to: out)
        if case .file(let b, let path)? = job.clips.first?.place {
            let u = url(b, path: path); let h = u.startAccessingSecurityScopedResource(); defer { if h { u.stopAccessingSecurityScopedResource() } }
            if let a = try? FileManager.default.attributesOfItem(atPath: u.path) {
                try? FileManager.default.setAttributes([.creationDate: a[.creationDate] as Any, .modificationDate: a[.modificationDate] as Any].compactMapValues { $0 as? Date }, ofItemAtPath: out.path)
            }
        }
        #if os(macOS)
        if !job.tags.isEmpty { try? (out as NSURL).setResourceValue(job.tags, forKey: .tagNamesKey) }
        #endif
        return .file(bookmark: bookmark(out), path: out.path)
    }

    // MARK: Removing

    /// Photos asks once for all of them; files go to the Trash. Says which are really gone.
    static func remove(_ places: [Place]) async -> [Place] {
        let ids = places.compactMap { if case .photos(let id) = $0 { id } else { nil } }
        if !ids.isEmpty {
            try? await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)) }
        }
        // A file counts as removed only when the Trash really took it (a drive that is not connected did not).
        var gone = places.filter { if case .photos = $0 { !exists($0) } else { false } }
        for case .file(let b, let path) in places {
            let u = url(b, path: path); let held = u.startAccessingSecurityScopedResource(); defer { if held { u.stopAccessingSecurityScopedResource() } }
            if (try? FileManager.default.trashItem(at: u, resultingItemURL: nil)) != nil { gone.append(.file(bookmark: b, path: path)) }
        }
        return gone
    }
}

/// Small pictures of videos, kept in memory.
@MainActor
enum Thumbs {
    private static let cache: NSCache<NSString, CGImageBox> = { let c = NSCache<NSString, CGImageBox>(); c.countLimit = 600; return c }()
    final class CGImageBox { let i: CGImage; init(_ i: CGImage) { self.i = i } }
    static func known(_ id: String) -> CGImage? { cache.object(forKey: id as NSString)?.i }
    static func get(_ place: Place, id: String, side: CGFloat = 400) async -> CGImage? {
        if let k = known(id) { return k }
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
