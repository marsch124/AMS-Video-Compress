#if os(macOS)
import AppKit
import VideoCore

/// The keyword "Compressed with AMS Video Compress" on a new video in Photos.
/// Photos takes keywords from pictures only, never from a video file (tried 28 Dec 2026: four ways of writing it into the file),
/// and the Photos library gives apps no way to set one. Photos itself can, when asked by script: so the app asks it.
/// The first time, macOS asks whether the app may control Photos. iPhone and iPad have no keywords; there the caption carries the line.
enum PhotosKeyword {
    /// Videos whose keyword Photos has not taken yet; asked again at the next start. At most 30.
    static func owed() -> [String] { UserDefaults.standard.stringArray(forKey: "keywordOwed") ?? [] }
    static func owe(_ id: String) { var l = owed().filter { $0 != id }; l.append(id); UserDefaults.standard.set(Array(l.suffix(30)), forKey: "keywordOwed") }
    static func settle(_ id: String) { UserDefaults.standard.set(owed().filter { $0 != id }, forKey: "keywordOwed") }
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

    static func script(_ id: String, _ word: String = Words.madeBy) -> String {
        func q(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
        return """
        tell application id "com.apple.Photos"
            with timeout of 8 seconds
                set m to media item id "\(q(id))"
                set k to keywords of m
                if k is missing value then set k to {}
                if k does not contain "\(q(word))" then set keywords of m to k & {"\(q(word))"}
            end timeout
        end tell
        """
    }

    /// True when the video has the keyword now. Never throws: a video without its keyword is still a good video.
    static func give(_ id: String) async -> Bool {
        if AppModel.isDemo { return true }
        lock.lock(); let d = deaf; lock.unlock(); if d { return false }
        // Photos is opened without a window when it is not running: a script would open it in front of everything.
        if NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Photos").isEmpty {
            let c = NSWorkspace.OpenConfiguration(); c.activates = false; c.hides = true; c.addsToRecentItems = false
            guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Photos"), (try? await NSWorkspace.shared.openApplication(at: u, configuration: c)) != nil else { return false }
            try? await Task.sleep(for: .seconds(4))
        }
        let source = script(id)
        for go in 0..<4 {
            // First the permission, then the script: the script runs on the main thread and must never wait there for an answer.
            var code = await allowed()
            if code == 0 { code = await run(source) }
            if code == 0 { settle(id); UserDefaults.standard.set(false, forKey: "keywordTold"); return true }
            // -1743: the user (or the system) did not allow the app to control Photos. Not asked again for this video.
            if code == -1743 || code == -1744 {
                lock.lock(); advice = "Photos did not let the app add its keyword to the new video. To allow it: System Settings › Privacy & Security › Automation › AMS Video Compress › Photos. The video itself is saved, and its caption says “\(Words.madeBy)”."; lock.unlock()
                settle(id); return false
            }
            // -1712: Photos gave no answer in time. Asked again at the next start, not now.
            if code == -1712 { lock.lock(); deaf = true; lock.unlock(); return false }
            // -1728: Photos does not see the new video yet. Wait a moment and ask again.
            if go < 3 { try? await Task.sleep(for: .seconds(1.5)) }
        }
        return false
    }
}
#endif
