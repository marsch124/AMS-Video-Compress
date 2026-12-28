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

    public static func isVideo(_ u: URL) -> Bool { ["mov", "mp4", "m4v", "qt"].contains(u.pathExtension.lowercased()) }
    public static func isCloudOnly(_ path: String) -> Bool {
        #if canImport(Darwin)
        var s = stat(); return lstat(path, &s) == 0 && s.st_flags & 0x4000_0000 != 0   // SF_DATALESS
        #else
        return false
        #endif
    }
    /// Biggest first. `unread` are folders the system did not let us look into. Libraries of other apps are left alone.
    public static func find(in root: URL, atLeast: Int64 = smallest, stop: () -> Bool = { false }) -> (videos: [Found], unread: [String]) {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey]
        var out: [Found] = [], unread: [String] = []
        let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) { u, _ in unread.append(u.lastPathComponent); return true }
        while let u = e?.nextObject() as? URL {
            if stop() { break }
            guard let v = try? u.resourceValues(forKeys: Set(keys)) else { continue }
            if v.isDirectory == true {
                if closed.contains(u.pathExtension.lowercased()) || u.lastPathComponent == "node_modules" || (e?.level == 1 && u.lastPathComponent == "Library") { e?.skipDescendants() }
                continue
            }
            guard v.isRegularFile == true, isVideo(u), let size = v.fileSize, Int64(size) >= atLeast else { continue }
            out.append(Found(url: u, bytes: Int64(size), changed: v.contentModificationDate ?? .distantPast, made: v.creationDate, cloudOnly: isCloudOnly(u.path)))
        }
        return (out.sorted { $0.bytes > $1.bytes }, unread)
    }
}
