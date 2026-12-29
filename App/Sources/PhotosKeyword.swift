#if os(macOS)
import AppKit
import VideoCore

/// The keyword "Compressed with AMS Video Compress" on a new video in Photos.
/// Photos takes keywords from pictures only, never from a video file (tried 28 Dec 2026: four ways of writing it into the file),
/// and the Photos library gives apps no way to set one. Photos itself can, when asked by script: so the app asks it.
/// The first time, macOS asks whether the app may control Photos. iPhone and iPad have no keywords; there the caption carries the line.
enum PhotosKeyword {
    /// Videos whose keyword Photos has not taken yet; asked again at the next start. At most 500 (30 before 0.7: a long run lost its titles).
    static func owed() -> [String] { UserDefaults.standard.stringArray(forKey: "keywordOwed") ?? [] }
    /// 0.7: with the video's name (its title in Photos) and its tags (keywords in Photos). Without a name, what was written down before stays.
    /// `dropped`: tags that were taken off; they stay written down until Photos has taken them off too.
    static func owe(_ id: String, title: String? = nil, tags: [String] = [], dropped: [String] = []) {
        var l = owed().filter { $0 != id }; l.append(id); l = Array(l.suffix(500)); UserDefaults.standard.set(l, forKey: "keywordOwed")
        let keep = Set(l)
        var f = words()
        if let title { f[id] = [title] + tags }
        UserDefaults.standard.set(f.filter { keep.contains($0.key) }, forKey: "keywordWords")
        var off = offWords()
        if !dropped.isEmpty { off[id] = Array(Set((off[id] ?? []) + dropped)) }
        UserDefaults.standard.set(off.filter { keep.contains($0.key) }, forKey: "keywordDropped")
    }
    static func settle(_ id: String) {
        UserDefaults.standard.set(owed().filter { $0 != id }, forKey: "keywordOwed")
        var f = words(); f[id] = nil; UserDefaults.standard.set(f, forKey: "keywordWords")
        var off = offWords(); off[id] = nil; UserDefaults.standard.set(off, forKey: "keywordDropped")
    }
    private static func offWords() -> [String: [String]] { (UserDefaults.standard.dictionary(forKey: "keywordDropped") as? [String: [String]]) ?? [:] }
    /// The name first, then the tags, of each video that is owed.
    private static func words() -> [String: [String]] { (UserDefaults.standard.dictionary(forKey: "keywordWords") as? [String: [String]]) ?? [:] }
    /// Apple's script engine may only be used on the main thread.
    @MainActor private static func run(_ source: String) -> Int {
        var e: NSDictionary?
        let r = NSAppleScript(source: source)?.executeAndReturnError(&e)
        return r != nil && e == nil ? 0 : (e?[NSAppleScript.errorNumber] as? Int) ?? -1
    }
    /// May the app control Photos? Asked away from the main thread: the first time, macOS shows its question and this waits for the answer,
    /// and the app must go on working meanwhile. 0 = yes.
    private static func allowed() async -> Int {
        await withCheckedContinuation { c in
            DispatchQueue.global().async {
                let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.Photos")
                c.resume(returning: Int(AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, true)))
            }
        }
    }
    /// Photos gave no answer in time: not asked again while the app runs, so the app never stands still twice for it.
    nonisolated(unsafe) private static var deaf = false
    private static let lock = NSLock()
    nonisolated(unsafe) private static var advice: String?
    /// Said once when Photos did not allow it: where to switch it on.
    static func takeAdvice() -> String? {
        lock.lock(); defer { lock.unlock() }
        guard let a = advice, !UserDefaults.standard.bool(forKey: "keywordTold") else { advice = nil; return nil }
        UserDefaults.standard.set(true, forKey: "keywordTold"); advice = nil; return a
    }

    private static func q(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ") }
    private static func list(_ l: [String]) -> String { "{" + l.map { "\"\(q($0))\"" }.joined(separator: ", ") + "}" }
    /// The keywords the video should have (the app's line and its tags) are added, those of `dropped` tags are taken off,
    /// every other keyword stays. 0.7: with a `title`, that is set as the name of the video in Photos.
    static func script(_ id: String, title: String? = nil, tags: [String] = [], dropped: [String] = [], _ word: String = Words.madeBy) -> String {
        // A tag that is still wanted is never taken off, whatever its letters big or small.
        let off = dropped.filter { d in !([word] + tags).contains { $0.caseInsensitiveCompare(d) == .orderedSame } }
        return """
        tell application id "com.apple.Photos"
            with timeout of 8 seconds
                set m to media item id "\(q(id))"
                set k to keywords of m
                if k is missing value then set k to {}
                set n to {}
                repeat with x in k
                    if \(list(off)) does not contain (x as text) then set end of n to (x as text)
                end repeat
                repeat with x in \(list([word] + tags))
                    if n does not contain (x as text) then set end of n to (x as text)
                end repeat
                set keywords of m to n\(title.map { "\n        set name of m to \"\(q($0))\"" } ?? "")
            end timeout
        end tell
        """
    }
    /// 0.7, "Show in Photos": Photos comes to the front with this video. 0 = done; -1743 = the user did not allow it.
    static func show(_ id: String) async -> Int {
        let code = await allowed()
        guard code == 0 else { return code }
        return await run("""
        tell application id "com.apple.Photos"
            activate
            with timeout of 8 seconds
                spotlight media item id "\(q(id))"
            end timeout
        end tell
        """)
    }

    /// True when the video has the keyword now. Never throws: a video without its keyword is still a good video.
    static func give(_ id: String, dropped: [String] = []) async -> Bool {
        if AppModel.isDemo { return true }
        lock.lock(); let d = deaf; lock.unlock(); if d { return false }
        // Photos is opened without a window when it is not running: a script would open it in front of everything.
        if NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Photos").isEmpty {
            let c = NSWorkspace.OpenConfiguration(); c.activates = false; c.hides = true; c.addsToRecentItems = false
            guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Photos"), (try? await NSWorkspace.shared.openApplication(at: u, configuration: c)) != nil else { return false }
            try? await Task.sleep(for: .seconds(4))
        }
        let w = words()[id], source = script(id, title: w?.first, tags: Array((w ?? []).dropFirst()), dropped: Array(Set(dropped + (offWords()[id] ?? []))))
        for go in 0..<4 {
            // First the permission, then the script: the script runs on the main thread and must never wait there for an answer.
            var code = await allowed()
            if code == 0 { code = await run(source) }
            if code == 0 { settle(id); UserDefaults.standard.set(false, forKey: "keywordTold"); return true }
            // -1743: the user (or the system) did not allow the app to control Photos. Not asked again for this video.
            if code == -1743 || code == -1744 {
                lock.lock(); advice = "Photos did not let the app add its keyword to the new video. To allow it: System Settings › Privacy & Security › Automation › AMS Video Compress › Photos. The video itself is saved, and its caption says “\(Words.madeBy)”."; lock.unlock()
                Library.say("Photos did not let the app add its keyword to a new video. System Settings › Privacy & Security › Automation changes that")
                settle(id); return false
            }
            // -1712: Photos gave no answer in time. Asked again at the next start, not now.
            if code == -1712 { lock.lock(); deaf = true; lock.unlock(); Library.say("Photos gave no answer in time, so the keyword of a new video waits until the app is opened again"); return false }
            // -1728: Photos does not see the new video yet. Wait a moment and ask again.
            if go < 3 { try? await Task.sleep(for: .seconds(1.5)) }
        }
        Library.say("Photos did not take the keyword of a new video after four tries; the app asks again when it is opened next")
        return false
    }
}
#endif
