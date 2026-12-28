import Foundation

/// The box between the Share button and the app: a folder both may open. One folder per shared video.
/// It is filled under a hidden name and then renamed, so the app never sees half a video.
public enum Inbox {
    #if os(macOS)
    public static let group = "D24ENP83QQ.group.com.schabbauer.AMSVideoCompress"
    #else
    public static let group = "group.com.schabbauer.AMSVideoCompress"
    #endif
    public static func box() -> URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent("Inbox", isDirectory: true) }

    public struct Entry: Equatable, Sendable {
        public let folder: URL
        /// The copy that was handed over, or nil when the file stayed where it is and `bookmark` leads to it.
        public let file: URL?, bookmark: Data?
    }

    /// Takes a copy. `mayMove`: the file is a passing one made for us, so moving it is enough. Gives the folder, to undo it.
    @discardableResult public static func put(_ url: URL, name: String, mayMove: Bool, in box: URL) throws -> URL {
        try fill(box) { d in
            let to = d.appendingPathComponent(clean(name, url), isDirectory: false)
            if mayMove, (try? FileManager.default.moveItem(at: url, to: to)) != nil { return }
            try FileManager.default.copyItem(at: url, to: to)
        }
    }
    @discardableResult public static func put(bookmark: Data, in box: URL) throws -> URL { try fill(box) { try bookmark.write(to: $0.appendingPathComponent(link)) } }

    static let link = "link.bookmark"
    private static func fill(_ box: URL, _ f: (URL) throws -> Void) throws -> URL {
        let id = UUID().uuidString, part = box.appendingPathComponent(".part-" + id, isDirectory: true)
        try FileManager.default.createDirectory(at: part, withIntermediateDirectories: true)
        do { try f(part); let to = box.appendingPathComponent(id, isDirectory: true); try FileManager.default.moveItem(at: part, to: to); return to }
        catch { try? FileManager.default.removeItem(at: part); throw error }
    }
    static func clean(_ name: String, _ url: URL) -> String {
        var n = name.components(separatedBy: CharacterSet(charactersIn: "/:\n")).joined(separator: "-")
        while n.hasPrefix(".") { n.removeFirst() }
        var ext = (n as NSString).pathExtension, stem = (n as NSString).deletingPathExtension
        if !Walk.isVideo(URL(fileURLWithPath: "/" + n)) { stem = n; ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension }
        return String((stem.isEmpty ? "Video" : stem).prefix(80)) + "." + ext
    }

    /// Oldest first.
    public static func waiting(_ box: URL) -> [Entry] {
        folders(box).map { d in
            let all = ((try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []).filter { !$0.lastPathComponent.hasPrefix(".") }
            let l = all.first { $0.lastPathComponent == link }
            return Entry(folder: d, file: all.first { $0.lastPathComponent != link }, bookmark: l.flatMap { try? Data(contentsOf: $0) })
        }
    }
    static func folders(_ d: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: [.creationDateKey])) ?? []).filter { UUID(uuidString: $0.lastPathComponent) != nil }
            .sorted { a, b in let f = { (u: URL) in (try? u.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast }; return f(a) < f(b) }
    }
    /// What a Share that was cut off left behind.
    public static func sweep(_ box: URL, now: Date = Date()) {
        for d in (try? FileManager.default.contentsOfDirectory(at: box, includingPropertiesForKeys: [.creationDateKey])) ?? [] where d.lastPathComponent.hasPrefix(".part-") {
            if let c = try? d.resourceValues(forKeys: [.creationDateKey]).creationDate, now.timeIntervalSince(c) > 86_400 { try? FileManager.default.removeItem(at: d) }
        }
    }

    // MARK: Copies the app keeps until they are made smaller

    static let kept = "/AMSVideoCompress/Shared/"
    /// The app's own copy of a shared video. The real old one lives in the app it came from.
    public static func isCopy(_ path: String) -> Bool { path.contains(kept) }
    /// The part of a copy's path that stays the same when the system moves the app's folder (an update on iPhone).
    public static func copyKey(_ path: String) -> String? { path.range(of: kept).map { String(path[$0.upperBound...]) } }
    public static func keep(_ e: Entry, in shared: URL) throws -> URL {
        guard let f = e.file else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        let to = shared.appendingPathComponent(e.folder.lastPathComponent, isDirectory: true)
        try FileManager.default.moveItem(at: e.folder, to: to)
        return to.appendingPathComponent(f.lastPathComponent)
    }
    public static func copies(_ shared: URL) -> [URL] { waiting(shared).compactMap(\.file) }
    public static func dropCopy(_ path: String, in shared: URL) {
        guard let k = copyKey(path), let id = k.split(separator: "/").first, UUID(uuidString: String(id)) != nil else { return }
        try? FileManager.default.removeItem(at: shared.appendingPathComponent(String(id), isDirectory: true))
    }

    // MARK: Rules

    /// Passing files and files inside a library of Photos are always copied: never lead the app (or the Trash) to them.
    public static func mustCopy(_ path: String) -> Bool {
        ["/var/folders/", "/TemporaryItems/", "/tmp/", "/Caches/", "/Library/", ".photoslibrary/"].contains { path.contains($0) }
    }
    /// Only a file in our own temporary folder was made for us and may be moved. Any other may be the user's original.
    public static func isPassing(_ url: URL, temporary: URL = FileManager.default.temporaryDirectory) -> Bool {
        let t = temporary.resolvingSymlinksInPath().path
        return url.resolvingSymlinksInPath().path.hasPrefix(t.hasSuffix("/") ? t : t + "/")
    }
    /// The one video in Photos that is this shared file: same weight to the byte, same length. Two alike = not sure = nil.
    public static func twin(bytes: Int64, seconds: Double, in all: [(id: String, bytes: Int64, seconds: Double)]) -> String? {
        let l = all.filter { bytes > 0 && $0.bytes == bytes && abs($0.seconds - seconds) < 0.5 }
        return l.count == 1 ? l[0].id : nil
    }
}
