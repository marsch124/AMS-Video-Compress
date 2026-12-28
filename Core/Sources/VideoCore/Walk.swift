import Foundation

/// Finds the video files in a folder and everything below it, without opening any of them.
public enum Walk {
    public struct Found: Sendable, Equatable {
        public let url: URL, bytes: Int64, changed: Date, made: Date?
        /// Only its name is here, the video itself is in iCloud or another cloud. Opening it would fetch it.
        public let cloudOnly: Bool
        public var key: String { "\(url.path)|\(bytes)|\(Int(changed.timeIntervalSince1970))|\(cloudOnly)" }
    }
    /// Smaller ones are not worth a row.
    public static let smallest: Int64 = 5_000_000
    static let closed: Set<String> = ["photoslibrary", "imovielibrary", "fcpbundle", "photolibrary", "aplibrary", "app", "tvlibrary"]
    /// Kinds of video the system cannot read, so the app cannot make them smaller.
    static let foreign: Set<String> = ["avi", "mkv", "wmv", "webm", "flv", "mts", "m2ts", "vob", "divx", "mpg", "mpeg"]
    /// What a look leaves out, so the app can say so (0.5).
    public struct Left: Sendable, Equatable {
        /// Videos under 5 MB.
        public var small = 0, smallBytes: Int64 = 0
        /// Videos of a kind the system cannot read (AVI, MKV …).
        public var foreign = 0, foreignBytes: Int64 = 0
        /// Libraries of other apps (Photos, iMovie, Final Cut, TV), by path.
        public var libraries: [String] = []
        /// The folder had a Library folder (where apps keep their own files), which is not looked into.
        public var library = false
        public init() {}
        public var isEmpty: Bool { small == 0 && foreign == 0 && libraries.isEmpty && !library }
        public static func + (a: Left, b: Left) -> Left {
            var o = a; o.small += b.small; o.smallBytes += b.smallBytes; o.foreign += b.foreign; o.foreignBytes += b.foreignBytes
            o.libraries += b.libraries.filter { !a.libraries.contains($0) }; o.library = a.library || b.library; return o
        }
    }

    public static func isVideo(_ u: URL) -> Bool { ["mov", "mp4", "m4v", "qt"].contains(u.pathExtension.lowercased()) }
    public static func isCloudOnly(_ path: String) -> Bool {
        #if canImport(Darwin)
        var s = stat(); return lstat(path, &s) == 0 && s.st_flags & 0x4000_0000 != 0   // SF_DATALESS
        #else
        return false
        #endif
    }
    /// Biggest first. `unread` are folders the system did not let us look into. Libraries of other apps are left alone.
    public static func find(in root: URL, atLeast: Int64 = smallest, stop: () -> Bool = { false }) -> (videos: [Found], unread: [String], left: Left) {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey]
        var out: [Found] = [], unread: [String] = [], left = Left()
        let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) { u, _ in unread.append(u.lastPathComponent); return true }
        while let u = e?.nextObject() as? URL {
            if stop() { break }
            guard let v = try? u.resourceValues(forKeys: Set(keys)) else { continue }
            if v.isDirectory == true {
                let kind = u.pathExtension.lowercased(), lib = e?.level == 1 && u.lastPathComponent == "Library"
                if closed.contains(kind) || u.lastPathComponent == "node_modules" || lib { e?.skipDescendants() }
                if lib { left.library = true } else if closed.contains(kind), kind != "app" { left.libraries.append(u.path) }
                continue
            }
            guard v.isRegularFile == true, let size = v.fileSize else { continue }
            if foreign.contains(u.pathExtension.lowercased()) { if Int64(size) >= atLeast { left.foreign += 1; left.foreignBytes += Int64(size) }; continue }
            guard isVideo(u) else { continue }
            guard Int64(size) >= atLeast else { left.small += 1; left.smallBytes += Int64(size); continue }
            out.append(Found(url: u, bytes: Int64(size), changed: v.contentModificationDate ?? .distantPast, made: v.creationDate, cloudOnly: isCloudOnly(u.path)))
        }
        return (out.sorted { $0.bytes > $1.bytes }, unread, left)
    }
}
