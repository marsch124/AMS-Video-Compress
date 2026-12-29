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
        lock.lock(); lines = Diary.add(lines, what, day: day); let l = lines; lock.unlock()
        keep(l)
    }
    func clear() { lock.lock(); lines = []; lock.unlock(); keep([]) }
    /// (When the diary itself cannot be written there is nowhere left to say so.)
    private func keep(_ l: [Trouble]) { let f = file; pen.async { try? JSONEncoder().encode(l).write(to: f, options: .atomic) } }
}

extension Library {
    private static let book = TroubleBook()
    /// Something failed where the screen has no place to say so. In plain words, as a whole sentence without the full stop:
    /// "The History could not be kept: the disk is full".
    static func say(_ what: String) { book.add(what) }
    static func troubles() -> [Trouble] { book.list }
    static func clearTroubles() { book.clear() }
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
                Empty(symbol: "exclamationmark.bubble.fill", colour: Look.slate, title: "Nothing went wrong so far.", line: "What fails without a message is written down here: the last \(Diary.kept) things, on this \(Library.deviceWord).").card(8)
                Spacer(minLength: 0)
            } else {
                Note(words: "Things that failed without a message, newest first. Nothing here needs you to act. When you report a fault, Copy gives all lines at once.", symbol: "exclamationmark.bubble.fill")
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
