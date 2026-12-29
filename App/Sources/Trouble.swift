import SwiftUI
import VideoCore
#if canImport(UIKit)
import UIKit
#endif

// 0.9, his pick 7 of 29 Dec 2026: "A diary of quiet failures". Many things in the app may fail without a message,
// on purpose: a note that could not be written, a Finder comment the Mac refused, a spare file that would not go.
// Each of them is now written down (the last 50, on this device) and shown in Settings › What went wrong, with Copy.
// The rules (how lines are counted and worded) are in Core/Notes.swift.

/// The diary itself: in memory, and in "trouble.json". Safe from every thread.
final class TroubleBook: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [Trouble]
    private let file = Library.support.appendingPathComponent(LaunchArg.has("-demo") ? "trouble-demo.json" : "trouble.json")
    private let pen = DispatchQueue(label: "com.schabbauer.AMSVideoCompress.trouble", qos: .utility)
    init() { lines = LaunchArg.has("-demo") ? [] : NoteFile.read([Trouble].self, at: file).value ?? [] }
    var list: [Trouble] { lock.lock(); defer { lock.unlock() }; return lines }
    func add(_ what: String, day: Date = Date()) {
        lock.lock(); lines = Diary.add(lines, what, day: day); lock.unlock()
        keep()
    }
    func clear() { lock.lock(); lines = []; lock.unlock(); keep() }
    /// The app is about to go (quit, or to the back): what is owed is written now, not up to a second later.
    func flush() { pen.sync { [self] in lock.lock(); let due = owed, l = lines; lock.unlock(); if due { try? JSONEncoder().encode(l).write(to: file, options: .atomic) } } }
    private var owed = false, wrote = Date.distantPast
    /// (When the diary itself cannot be written there is nowhere left to say so.)
    /// 0.9 (second reviewer): written at most once a second, and always the newest list. Before, each line was a writing
    /// of its own: a fault said for each of 20 000 videos wrote the file 20 000 times, and two writings could land in
    /// the wrong order.
    private func keep() {
        lock.lock(); if owed { lock.unlock(); return }; owed = true; let wait = min(1, max(0, 1 - Date().timeIntervalSince(wrote))); lock.unlock()
        pen.asyncAfter(deadline: .now() + wait) { [self] in
            lock.lock(); owed = false; wrote = Date(); let l = lines; lock.unlock()
            try? JSONEncoder().encode(l).write(to: file, options: .atomic)
        }
    }
}

extension Library {
    private static let book = TroubleBook()
    /// Something failed where the screen has no place to say so. In plain words, as a whole sentence without the full stop:
    /// "The History could not be kept: the disk is full".
    static func say(_ what: String) { book.add(what) }
    static func troubles() -> [Trouble] { book.list }
    static func clearTroubles() { book.clear() }
    static func flushTroubles() { book.flush() }
    /// `-open:diary` with `-demo`: a few invented lines for pictures and tests.
    static func seedTroubles() {
        guard LaunchArg.has("-demo"), book.list.isEmpty else { return }
        let now = Date()
        book.add("A second copy could not be made and waits: “Backup” is not there now", day: now.addingTimeInterval(-3 * 86_400))
        book.add("The Finder did not take the comment of a new file (it answered -1712)", day: now.addingTimeInterval(-26 * 3600))
        book.add("Photos gave no answer in time, so the keyword of a new video waits until the app is opened again", day: now.addingTimeInterval(-7200))
        book.add("The History could not be kept: there is not enough room on this disk", day: now.addingTimeInterval(-600))
        book.add("The History could not be kept: there is not enough room on this disk", day: now.addingTimeInterval(-300))
    }
    /// A note could not be written (the disk is full, or the system refused): said in the diary.
    static func notKept(_ name: String, _ error: Error) { say("\(name.prefix(1).uppercased() + name.dropFirst()) could not be kept: \(error.localizedDescription)") }

    // MARK: Reading a note (0.9, his pick 3)

    private static let unreadLock = NSLock()
    nonisolated(unsafe) private static var unread: [(name: String, spare: Bool)] = []
    /// Reads one of the app's notes (`name` as it stands in a sentence: "the queue", "the History"). One that cannot be
    /// read is set aside and never written over, and its copy from the last start is used (`NoteFile`). That is written
    /// into the diary, and the app says it once on the screen (`AppModel.tellUnread`).
    static func open<T: Decodable>(_ type: T.Type, _ f: URL, _ name: String) -> (value: T?, came: NoteFile.Came) {
        let r = NoteFile.read(type, at: f)
        guard r.came == .spare || r.came == .lost else { return r }
        let cap = name.prefix(1).uppercased() + name.dropFirst()
        say(r.came == .spare ? "\(cap) could not be read. The app uses its copy from the last start; the unreadable note was set aside"
                             : "\(cap) could not be read and there was no copy of it, so it starts empty; the unreadable note was set aside")
        unreadLock.lock(); unread.append((name, r.came == .spare)); unreadLock.unlock()
        Task { @MainActor in AppModel.current?.tellUnread() }
        return r
    }
    /// The notes that could not be read since this was asked last.
    static func takeUnread() -> [(name: String, spare: Bool)] { unreadLock.lock(); defer { unreadLock.unlock() }; let l = unread; unread = []; return l }

    // MARK: Chosen folders (0.9, his pick 6)

    /// The Mac says when its note of a chosen folder is ageing (the folder was moved or renamed, or the system was
    /// updated). The note is then written anew at once, while the folder can still be opened. Before, the app ignored
    /// that word, and one day the folder would not have opened. Returns the new note to keep; nil = nothing to do.
    static func renewed(_ u: URL, stale: Bool, _ what: String) -> Data? {
        guard stale else { return nil }
        let held = u.startAccessingSecurityScopedResource(); defer { if held { u.stopAccessingSecurityScopedResource() } }
        #if os(macOS)
        let d = try? u.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        #else
        let d = try? u.bookmarkData()
        #endif
        if d == nil { say("The \(deviceWord)’s permission for \(what) is ageing and could not be renewed. If it stops opening, choose it again in Settings") }
        return d
    }

    /// "Mac", "iPhone" or "iPad", for the words on a page.
    static var deviceWord: String {
        #if os(macOS)
        "Mac"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
    }
    static var versionWord: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] as? String ?? "?") (\(i?["CFBundleVersion"] as? String ?? "?"))"
    }
    /// Puts words on the clipboard.
    static func copy(_ s: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string)
        #else
        UIPasteboard.general.string = s
        #endif
    }
}

/// Settings › What went wrong.
struct DiarySheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var lines: [Trouble] = []
    @State private var copied = false
    @State private var asking = false
    var body: some View {
        VStack(spacing: 7) {
            DoneHead(title: "What went wrong", id: "diary-done") { dismiss() } more: {
                if !lines.isEmpty {
                    Button { Library.copy(Diary.text(lines, version: Library.versionWord, device: Library.deviceWord)); copied = true } label: { SymbolLabel(copied ? "Copied" : "Copy", copied ? "checkmark" : "doc.on.doc") }
                        .buttonStyle(Pill(colour: Look.slate, soft: true)).fixedSize().help("Copies every line, to paste into a message").accessibilityIdentifier("diary-copy")
                }
            }
            if lines.isEmpty {
                Empty(symbol: "list.bullet.clipboard.fill", colour: Look.slate, title: "Nothing went wrong so far.", line: "What fails without a message is written down here: the last \(Diary.kept) things, on this \(Library.deviceWord).").card(8)
                Spacer(minLength: 0)
            } else {
                Note(words: "What failed quietly, or was said only once, newest first. Most lines need nothing from you. When you report a fault, Copy gives all lines at once.", symbol: "list.bullet.clipboard.fill")
                Scroll { LazyVStack(spacing: 5) {
                    ForEach(lines) { t in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(t.what).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                            Text(when(t)).font(.caption).foregroundStyle(.secondary)
                        }.card(7).accessibilityElement(children: .combine).accessibilityIdentifier("diary-line")
                    }
                    Button { asking = true } label: { SymbolLabel("Clear the list", "xmark.circle.fill") }.buttonStyle(Pill(colour: Look.plum, soft: true)).help("Empties this list. Nothing else is touched.").accessibilityIdentifier("diary-clear")
                } }
            }
        }.paper().macSheet(560, 520).boxID("diary")
        .onAppear { lines = Library.troubles() }
        .alert("Clear the list?", isPresented: $asking) {
            Button("Clear", role: .destructive) { Library.clearTroubles(); lines = [] }
            Button("Cancel", role: .cancel) {}
        } message: { Text("\(lines.count) \(lines.count == 1 ? "line" : "lines"). No video and no other note is touched.") }
    }
    private func when(_ t: Trouble) -> String {
        t.day.formatted(.dateTime.day().month(.abbreviated).year().hour().minute()) + ((t.times ?? 1) > 1 ? " · \(t.times ?? 1) times" : "")
    }
}
