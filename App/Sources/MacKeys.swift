import AMSKeys
import AVKit
import SwiftUI
import VideoCore

// 0.8, the Mac picks: ONE table of all keys (the menus, the "All keys" window and the caps inside buttons read it),
// the menus "Videos" and "Queue", the bare keys in the list (↑ ↓ Return Space), the quick look at a video (space bar),
// and the Finder's right-click "Make Video Smaller".

// MARK: The one table of keys

enum Keys {
    struct Key: Identifiable { let id, symbol, title, key, group: String }
    static let all: [Key] = [
        Key(id: "add", symbol: "plus", title: "Add Videos…", key: "⌘O", group: "Videos"),
        Key(id: "search", symbol: "magnifyingglass", title: "Search", key: "⌘F", group: "Videos"),
        Key(id: "tick-all", symbol: "checkmark.circle.fill", title: "Tick All Shown", key: "⌘A", group: "Videos"),
        Key(id: "untick-all", symbol: "circle", title: "Untick All", key: "⇧⌘A", group: "Videos"),
        Key(id: "move", symbol: "arrow.up.arrow.down", title: "Up and Down the List", key: "↑ ↓", group: "Videos"),
        Key(id: "tick", symbol: "checkmark", title: "Tick or Untick", key: "↩", group: "Videos"),
        Key(id: "look", symbol: "eye.fill", title: "Quick Look", key: "Space", group: "Videos"),
        Key(id: "name", symbol: "tag.fill", title: "Name…", key: "⌘R", group: "Videos"),
        Key(id: "turn", symbol: "rotate.right.fill", title: "Turn Right", key: "⇧⌘R", group: "Videos"),
        Key(id: "lapse", symbol: "timelapse", title: "Time-lapse", key: "⇧⌘L", group: "Videos"),
        Key(id: "join", symbol: "arrow.triangle.merge", title: "Join…", key: "⌘J", group: "Videos"),
        Key(id: "test", symbol: "stopwatch.fill", title: "Test Minute", key: "⌘T", group: "Videos"),
        Key(id: "queue-add", symbol: "text.badge.plus", title: "Add to Queue", key: "⌘↩", group: "Videos"),
    ] + SizeChoice.allCases.enumerated().map { Key(id: "size-\($1.rawValue)", symbol: $1.symbol, title: $1.title, key: "⌘\($0 + 1)", group: "Sizes") } + [
        Key(id: "pause", symbol: "playpause.fill", title: "Pause or Go On", key: "⌘P", group: "Queue"),
        Key(id: "stop", symbol: "stop.fill", title: "Stop Running Videos", key: "⌘.", group: "Queue"),
        Key(id: "history", symbol: "text.book.closed.fill", title: "History", key: "⌘Y", group: "Queue"),
        Key(id: "compare", symbol: "rectangle.split.2x1.fill", title: "Compare and Cut", key: "⌘E", group: "Compare and cut"),
        Key(id: "compare-play", symbol: "play.fill", title: "Play or Pause", key: "Space", group: "Compare and cut"),
        Key(id: "compare-use", symbol: "checkmark", title: "Use This Size and Cut", key: "↩", group: "Compare and cut"),
        Key(id: "compare-cancel", symbol: "xmark", title: "Cancel", key: "esc", group: "Compare and cut"),
        Key(id: "settings", symbol: "gearshape.fill", title: "Settings…", key: "⌘,", group: "App"),
        Key(id: "keys", symbol: "keyboard", title: "All Keys", key: "⇧⌘?", group: "App"),
        Key(id: "close", symbol: "xmark", title: "Close a Page", key: "esc", group: "App"),
    ]
    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    static func key(_ id: String) -> Key? { byID[id] }
    /// The key of a command as words ("⌘E"), to show inside its button.
    static func cap(_ id: String) -> String? { byID[id]?.key }
    /// The table as the "All keys" window wants it.
    static var groups: [KeysGroup] {
        ["Videos", "Sizes", "Queue", "Compare and cut", "App"].map { g in KeysGroup(title: g, rows: all.filter { $0.group == g }.map { KeysRow(id: $0.id, symbol: $0.symbol, title: $0.title, key: $0.key) }) }
    }
    /// The same key for a menu line, read from its words: "⇧⌘R" is Shift, Command and R. nil for keys no menu line can have ("↑ ↓").
    static func shortcut(_ id: String) -> KeyboardShortcut? {
        guard var k = cap(id) else { return nil }
        var m: EventModifiers = []
        for (sign, flag) in [("⌘", EventModifiers.command), ("⇧", .shift), ("⌥", .option), ("⌃", .control)] where k.contains(sign) { m.insert(flag); k = k.replacingOccurrences(of: sign, with: "") }
        switch k {
        case "↩": return KeyboardShortcut(.return, modifiers: m)
        case "Space": return KeyboardShortcut(.space, modifiers: m)
        case "esc": return KeyboardShortcut(.escape, modifiers: m)
        default: guard k.count == 1, let c = k.lowercased().first else { return nil }; return KeyboardShortcut(KeyEquivalent(c), modifiers: m)
        }
    }
}

extension Notification.Name {
    /// ⌘F: the search field of the video list takes the cursor.
    static let focusSearch = Notification.Name("focusSearch")
}

// MARK: What the keys do

extension AppModel {
    /// The video in front: the one the size cards speak of, else the one under the cursor.
    var front: VideoItem? { (focus ?? cursor).flatMap(item) }
    /// The video the arrow keys stand on, while it is listed. Return ticks it.
    var underCursor: VideoItem? { cursor.flatMap { id in shown.first { $0.id == id } } }
    /// The video the space bar shows: the one under the cursor, else the one in front.
    var toLookAt: VideoItem? { underCursor ?? focus.flatMap(item) }
    /// The list and the size cards are in use: no page, no card and no message lies over them.
    var listFree: Bool { sheet == nil && comparing == nil && message == nil && asked.isEmpty }
    /// ↑ ↓: the cursor goes one video up or down the list and stops at its ends.
    func moveCursor(_ by: Int) {
        guard !shown.isEmpty else { return }
        cursorByKeys = true
        guard let i = (cursor ?? focus).flatMap({ id in shown.firstIndex { $0.id == id } }) else { cursor = (by > 0 ? shown.first : shown.last)?.id; return }
        cursor = shown[min(max(i + by, 0), shown.count - 1)].id
    }
    /// Space bar: the video under the cursor plays in a page. False when there is none.
    @discardableResult func lookAtCursor() -> Bool { guard let v = toLookAt else { return false }; cursor = v.id; sheet = .look(v.id); return true }
    /// ⇧⌘L: Off → 2× → 4× → 8× → Off, with the speeds this video is long enough for.
    func nextSpeed(_ v: VideoItem) {
        let steps = [1] + speeds(v)
        guard steps.count > 1 else { message = "“\(title(v))” is too short for a time-lapse."; return }
        setFast(v.id, steps[((steps.firstIndex(of: fast(v) ?? 1) ?? 0) + 1) % steps.count])
    }
    /// ⌘P: what the Pause and Go on buttons of the queue do.
    var goesOn: Bool { paused || running.isEmpty }
    func pauseOrGoOn() { if goesOn { resume() } else { pause() } }
    /// ⌘.: the Stop button of every video that is running now.
    func stopRunning() { stop(running.map(\.id)) }
}

// MARK: The All keys window (⇧⌘?)

struct KeysSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        KeysWindow(groups: Keys.groups, tint: Look.act, openHelp: { app.sheet = .settings }, done: { dismiss() })
            #if !os(macOS)
            .presentationSizing(.page)
            #endif
    }
}

// MARK: Quick look (space bar)

/// One video, played in a page: its name, one line of facts, Done. The space bar or Escape closes it.
struct LookSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var player = AVPlayer(); @State private var held: OpenVideo?; @State private var fault: String?
    /// How far the fetch of a Photos video from iCloud is, 0 to 1.
    @State private var fetched: Double?
    var body: some View {
        let v = app.item(id)
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(v.map(app.title) ?? "Video").font(Look.title).lineLimit(1).accessibilityIdentifier("look-name")
                    if let v { Text(facts(v)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).accessibilityIdentifier("look-facts") }
                }
                Spacer(minLength: 4)
                Button { dismiss() } label: { SymbolLabel("Done", "checkmark") }.buttonStyle(Pill(colour: Look.act)).keyboardShortcut(.cancelAction).accessibilityIdentifier("look-done")
            }
            PlayerView(player: player).clipShape(RoundedRectangle(cornerRadius: Look.corner, style: .continuous)).overlay {
                if let fault { Text(fault).multilineTextAlignment(.center).padding().background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 10)).foregroundStyle(.white).padding().accessibilityIdentifier("look-fault") }
                else if held == nil {
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text(fetched.map { "Fetching from iCloud · \(Int($0 * 100)) %" } ?? "Opening the video") }
                        .padding(10).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 10)).foregroundStyle(.white).accessibilityIdentifier("look-loading")
                }
            }
        }.paper().macSheet(860, 580).boxID("look")
        .task(id: id) { await open(v) }
        .onDisappear { player.pause() }
    }
    private func facts(_ v: VideoItem) -> String {
        ([app.format(v), Words.size(v.facts.bytes), Words.time(app.facts(v).seconds)] + [v.date?.formatted(date: .abbreviated, time: .omitted)].compactMap { $0 }).filter { !$0.isEmpty }.joined(separator: " · ")
    }
    private func open(_ v: VideoItem?) async {
        fault = nil; fetched = nil; held = nil
        guard let v else { fault = "The video is not in the list any more."; return }
        if v.special == Library.cloudWord { fault = "This video is only in the cloud. Fetch it first; then it plays here."; return }
        do {
            let o = try await Library.open(v.place) { p in Task { @MainActor in if p < 1 { fetched = p } } }
            guard !Task.isCancelled else { return }
            guard (try? await o.asset.load(.isPlayable)) == true else { fault = "This video cannot be played on this device."; return }
            held = o; player.replaceCurrentItem(with: AVPlayerItem(asset: o.asset)); player.play()
        } catch is CancellationError {
        } catch { fault = "This video cannot be opened. \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)" }
    }
}

#if os(macOS)

// MARK: The menus

/// Every command with its key. A command that cannot act now is grey.
/// (Each menu is a view of its own: only a view is drawn anew when the model changes, the list of commands is not.)
struct KeyCommands: Commands {
    let app: AppModel
    var body: some Commands {
        CommandGroup(replacing: .newItem) { MenuLine(app: app, id: "add", on: { $0.comparing == nil && $0.sheet == nil }) { _ in NotificationCenter.default.post(name: .pickFiles, object: nil) } }
        CommandGroup(replacing: .appSettings) { MenuLine(app: app, id: "settings", on: { $0.sheet == nil }) { $0.sheet = .settings } }
        CommandMenu("Videos") { VideosMenu(app: app) }
        CommandMenu("Queue") { QueueMenu(app: app) }
        CommandGroup(replacing: .help) { MenuLine(app: app, id: "keys", on: { $0.sheet == nil }) { $0.sheet = .keys } }
    }
}
/// One menu line from the table: its symbol, its words (or `words`), its key.
private struct MenuLine: View {
    let app: AppModel; let id: String; var words: String?; var symbol: String?; var key = true
    let on: (AppModel) -> Bool; let go: (AppModel) -> Void
    var body: some View {
        Button { go(app) } label: { Label(words ?? Keys.key(id)?.title ?? id, systemImage: symbol ?? Keys.key(id)?.symbol ?? "circle") }.keyboardShortcut(key ? Keys.shortcut(id) : nil).disabled(!on(app))
    }
}
private struct VideosMenu: View {
    let app: AppModel
    var body: some View {
        let free = app.listFree, v = free ? app.front : nil, plain = v?.special == nil ? v : nil
        MenuLine(app: app, id: "search", on: { _ in free }) { _ in MacKeys.focusSearch() }
        // ⌘A belongs to Edit › Select All, which ticks them too (below); a second line with the same key would lose it.
        MenuLine(app: app, id: "tick-all", key: false, on: { free && !$0.tickable.isEmpty }) { $0.tickAll() }
        MenuLine(app: app, id: "untick-all", on: { free && !$0.selected.isEmpty }) { $0.untickAll() }
        Divider()
        MenuLine(app: app, id: "look", on: { free && $0.toLookAt != nil }) { $0.lookAtCursor() }
        MenuLine(app: app, id: "compare", on: { _ in plain != nil }) { $0.comparing = plain?.id }
        MenuLine(app: app, id: "name", on: { _ in plain != nil }) { if let plain { $0.sheet = .name(plain.id) } }
        MenuLine(app: app, id: "turn", on: { _ in plain != nil }) { if let plain { $0.turnRight(plain.id) } }
        MenuLine(app: app, id: "lapse", words: plain.map { p in "Time-lapse: \(app.fast(p).map { "\($0)×" } ?? "Off")" }, on: { _ in plain != nil }) { if let plain { $0.nextSpeed(plain) } }
        MenuLine(app: app, id: "join", on: { free && $0.picked.count > 1 }) { $0.sheet = .join }
        MenuLine(app: app, id: "test", on: { free && $0.canTest }) { $0.addTestMinute() }
        Divider()
        ForEach(SizeChoice.allCases) { c in
            Toggle(isOn: Binding(get: { app.sizes.contains(c) }, set: { _ in app.toggle(c) })) { Label(c.title, systemImage: c.symbol) }.keyboardShortcut(Keys.shortcut("size-\(c.rawValue)")).disabled(!free)
        }
        Divider()
        MenuLine(app: app, id: "queue-add", on: { free && $0.canAdd }) { $0.addToQueue() }
    }
}
private struct QueueMenu: View {
    let app: AppModel
    var body: some View {
        let busy = !app.running.isEmpty || !app.waiting.isEmpty, go = app.goesOn
        MenuLine(app: app, id: "pause", words: go ? "Go On" : "Pause", symbol: go ? "play.fill" : "pause.fill", on: { busy && $0.sheet == nil }) { $0.pauseOrGoOn() }
        MenuLine(app: app, id: "stop", on: { !$0.running.isEmpty && $0.sheet == nil && $0.comparing == nil && $0.message == nil }) { $0.stopRunning() }
        Divider()
        MenuLine(app: app, id: "history", on: { $0.sheet == nil && $0.comparing == nil }) { $0.sheet = .history }
    }
}

/// ⌘A, the Mac's own Edit › Select All: in a text field it selects the words, as ever; in the list it ticks all shown videos.
extension Quiet: NSMenuItemValidation {
    @MainActor @objc func selectAll(_ sender: Any?) {
        // (A text field takes ⌘A before this is asked; the look at the window is a second lock.)
        if let t = (NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first { $0.isVisible && $0.firstResponder is NSText })?.firstResponder as? NSText { t.selectAll(sender) } else { AppModel.current?.tickAll() }
    }
    @MainActor func validateMenuItem(_ i: NSMenuItem) -> Bool { i.action != #selector(selectAll(_:)) || (AppModel.current.map { $0.listFree && !$0.tickable.isEmpty } ?? false) }
}

// MARK: The bare keys, and the Finder's right-click

enum MacKeys {
    private static var monitor: Any?
    /// Once, when the app has started: the Finder's "Make Video Smaller" finds the app, and the list hears ↑ ↓ Return Space.
    @MainActor static func start() {
        guard monitor == nil else { return }
        NSApp.servicesProvider = FinderMenu.shared
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in MainActor.assumeIsolated { bare(e) } ? nil : e }
        if LaunchArg.has("-keytest") { Task { await KeyTest.run() } }
    }
    /// True when the key was used here. Every other key goes on untouched: with ⌘ ⌥ ⌃ or ⇧, while a text field has the
    /// cursor, in any page but the quick look, on the Compare page, under a message or a question.
    @MainActor static func bare(_ e: NSEvent) -> Bool {
        guard let app = AppModel.current, let w = e.window, e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty, !(w.firstResponder is NSText) else { return false }
        // In the quick look the space bar closes it (Escape is its Done button).
        if case .look = app.sheet { guard e.keyCode == 49, w.sheetParent != nil else { return false }; if !e.isARepeat { app.sheet = nil }; return true }
        guard app.listFree, w.sheetParent == nil, w.attachedSheet == nil, w.canBecomeMain, !(w is NSPanel) else { return false }
        // (Also with the Mac's "Keyboard navigation" on, Space and Return belong to the list here: Space is the quick look
        // he asked for. A button that has the focus is reached by its own key or its menu command instead.)
        switch e.keyCode {
        case 125: app.moveCursor(1); return true
        case 126: app.moveCursor(-1); return true
        // (Return ticks only the video whose frame shows: after a click there is no frame, and Return does nothing.)
        case 36, 76: guard app.cursorByKeys, let v = app.underCursor else { return false }; if !e.isARepeat { app.toggle(v) }; return true
        case 49: guard app.toLookAt != nil else { return false }; if !e.isARepeat { app.lookAtCursor() }; return true
        default: return false
        }
    }
    /// ⌘F. The list hears `.focusSearch` and gives its search field the cursor.
    @MainActor static func focusSearch() { NotificationCenter.default.post(name: .focusSearch, object: nil) }
    /// The app's window comes to the front; a closed one is opened again.
    @MainActor static func toFront() {
        guard !LaunchArg.has("-quiet") else { return }
        NSApp.activate(ignoringOtherApps: true)
        if let w = NSApp.windows.first(where: { $0.canBecomeMain && $0.sheetParent == nil && ($0.isVisible || $0.isMiniaturized) }) { w.deminiaturize(nil); w.makeKeyAndOrderFront(nil) }
        else if let u = URL(string: "amsvideocompress://show") { NSWorkspace.shared.open(u) }
    }
}

/// The Finder's right-click › Services › "Make Video Smaller: …" (Info.plist, NSServices). The size comes as `userData`:
/// a size's name puts the videos into the queue at once and leaves the screen alone; "choose" ticks them and shows the app.
final class FinderMenu: NSObject {
    static let shared = FinderMenu()
    @objc func makeSmaller(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let urls = (pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        guard !urls.isEmpty else { error.pointee = "The Finder sent no file or folder."; return }
        let size = SizeChoice(rawValue: userData)
        Task { @MainActor in
            // The Finder may have started the app for this: its model is there a moment later.
            for _ in 0..<100 where AppModel.current == nil { try? await Task.sleep(for: .milliseconds(100)) }
            guard let app = AppModel.current else {
                let a = NSAlert(); a.messageText = "AMS Video Compress"; a.informativeText = "The app was not ready for the videos from the Finder. Please choose “Make Video Smaller” once more."; a.runModal(); return
            }
            if size == nil { MacKeys.toFront() }
            await app.take(fromFinder: urls, size: size)
            // Something to say (nothing to win, a file that is no video): the sentence must be seen.
            if size != nil, app.message != nil { MacKeys.toFront() }
            if LaunchArg.has("-keytest") { defer { app.message = nil }; print("SERVICE \(userData): \(urls.count) from the Finder · jobs \(app.jobs.count) · ticked \(app.selected.count) · message \(app.message ?? "none")"); fflush(stdout) }
        }
    }
}

/// `-keytest` (with `-quiet -demo:<folder> -beside -none`): the quiet copy presses its own keys and prints what happened, line by line
/// ("KEYS …", the last one "KEYS done"). `-keytest:wait` presses nothing and prints "SERVICE …" for every request from the Finder. For checks only.
enum KeyTest {
    @MainActor static func run() async {
        guard let app = AppModel.current else { return }
        func say(_ s: String) { print("KEYS " + s); fflush(stdout) }
        func nap(_ ms: Int = 250) async { try? await Task.sleep(for: .milliseconds(ms)) }
        for _ in 0..<60 where app.shown.isEmpty || NSApp.windows.first(where: { $0.canBecomeMain }) == nil { await nap() }
        await nap(1200)
        if LaunchArg.has("-keytest:wait") { say("ready for the Finder"); return }
        guard let w = NSApp.windows.first(where: { $0.canBecomeMain && $0.sheetParent == nil }) else { say("no window"); return }
        w.makeKey(); say("window: key \(w.isKeyWindow), the app's key window \(NSApp.keyWindow === w), app active \(NSApp.isActive)")
        func event(_ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags = [], in win: NSWindow? = nil) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: (win ?? w).windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
        }
        /// The whole way of a real key: the app's queue, the monitor, the menus, the window.
        func press(_ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags = [], in win: NSWindow? = nil) async { NSApp.postEvent(event(code, chars, flags, in: win), atStart: false); await nap() }
        /// A menu key, the way the menu bar hears it.
        /// (A copy that is not in front draws its menus anew only when asked, as the menu bar asks before it reads a key.)
        func fresh() { for m in NSApp.mainMenu?.items ?? [] { if let sub = m.submenu { sub.delegate?.menuNeedsUpdate?(sub); sub.update() } } }
        func menu(_ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags) async -> Bool {
            fresh()
            // The key as the keyboard itself would send it (its letters come from the keyboard layout, as with a real key).
            guard let c = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true) else { return false }
            c.flags = CGEventFlags(rawValue: UInt64(flags.rawValue))
            guard let e = NSEvent(cgEvent: c) else { return false }
            let r = NSApp.mainMenu?.performKeyEquivalent(with: e) ?? false; await nap(); return r
        }
        func page(_ s: AppModel.Sheet?) -> String { guard let s else { return "no page" }; return String(describing: s).prefix(while: { $0 != "(" }) + " page open" }
        app.selected = Array(app.shown.prefix(2).map(\.id)); app.focus = app.selected.first; await nap(); fresh()
        for m in NSApp.mainMenu?.items ?? [] where ["Videos", "Queue", "File", "Edit", "Help"].contains(m.title) {
            say("menu \(m.title): " + (m.submenu?.items ?? []).filter { !$0.isSeparatorItem }.map { i in
                let f = i.keyEquivalentModifierMask
                return "\(i.title) [\(f.contains(.shift) ? "⇧" : "")\(f.contains(.command) ? "⌘" : "")\(i.keyEquivalent == " " ? "Space" : i.keyEquivalent == "\r" ? "↩" : i.keyEquivalent)]\(i.isEnabled ? "" : " off")\(i.image == nil ? " NO-ICON" : "")" }.joined(separator: " | "))
        }
        app.untickAll(); app.focus = nil; app.cursor = nil; await nap()
        say("start: shown \(app.shown.count), ticked \(app.selected.count), cursor \(app.cursor ?? "nil")")
        await press(125, "\u{F701}"); let first = app.cursor
        await press(125, "\u{F701}"); say("↓ ↓: cursor first \(first == app.shown.first?.id), now second \(app.cursor == app.shown.dropFirst().first?.id)")
        await press(126, "\u{F700}"); say("↑: cursor first again \(app.cursor == app.shown.first?.id)")
        await press(36, "\r"); say("↩: ticked \(app.selected.count), front is cursor \(app.focus == app.cursor)")
        await press(36, "\r"); say("↩ again: ticked \(app.selected.count)")
        await press(49, " "); say("Space: \(page(app.sheet))")
        await nap(1500)
        func player(_ v: NSView?) -> AVPlayerView? { guard let v else { return nil }; return v as? AVPlayerView ?? v.subviews.lazy.compactMap { player($0) }.first }
        let sheetWin = w.attachedSheet, seen = player(sheetWin?.contentView)
        say("quick look: page there \(sheetWin != nil), player \(seen != nil), plays at \(seen?.player?.currentTime().seconds ?? -1) s, rate \(seen?.player?.rate ?? -1), picture ready \(seen?.isReadyForDisplay ?? false)")
        say("menu while the quick look is open: ⌘E used \(await menu(14, "e", .command)), comparing \(app.comparing ?? "nil")")
        if let sheetWin { await press(49, " ", in: sheetWin) }; await nap(600); say("Space in the quick look: \(page(app.sheet))")
        // The search field has the cursor: every bare key belongs to it.
        say("⌘F used \(await menu(3, "f", .command)): search field has the cursor \(w.firstResponder is NSText)")
        let was = app.cursor
        if w.firstResponder is NSText {
            await press(49, " "); await press(0, "a"); await press(125, "\u{F701}"); await press(36, "\r")
            say("typing “ a”, ↓, ↩ in search: text “\(app.finding.text)”, \(page(app.sheet)), cursor unmoved \(app.cursor == was), ticked \(app.selected.count)")
            _ = await menu(0, "a", .command); let all = (w.firstResponder as? NSText)?.selectedRange.length ?? -1
            say("⌘A in search: \(all) letters selected, ticked \(app.selected.count)")
        }
        app.finding.text = ""; w.makeFirstResponder(nil); app.sheet = nil; await nap(600)
        fresh(); for m in NSApp.mainMenu?.items ?? [] where m.title == "Videos" { say("menu Videos now: " + (m.submenu?.items ?? []).filter { !$0.isSeparatorItem && !$0.isEnabled }.map(\.title).joined(separator: ", ") + " are off") }
        say("⌘A used \(await menu(0, "a", .command)): ticked \(app.selected.count) of \(app.shown.count)")
        say("⇧⌘A used \(await menu(0, "A", [.command, .shift])): ticked \(app.selected.count)")
        app.cursor = app.shown.first?.id
        say("⇧⌘R used \(await menu(15, "R", [.command, .shift])): \(app.front.map(app.editWords) ?? "")")
        var speeds: [String] = []; for _ in 0..<4 { _ = await menu(37, "L", [.command, .shift]); speeds.append(app.front.flatMap(app.fast).map { "\($0)×" } ?? "Off") }
        say("⇧⌘L four times: \(speeds.joined(separator: " → ")) (allowed \(app.front.map(app.speeds) ?? []))")
        await press(36, "\r"); app.sizes = []
        say("⌘2 used \(await menu(19, "2", .command)), ⌘5 used \(await menu(23, "5", .command)): sizes \(SizeChoice.allCases.filter(app.sizes.contains).map(\.rawValue))")
        say("⌘R used \(await menu(15, "r", .command)): \(page(app.sheet))")
        _ = await menu(38, "j", .command); say("⌘J while the name page is open: \(page(app.sheet))"); app.sheet = nil; await nap(700)
        app.selected = Array(app.shown.prefix(2).map(\.id)); _ = await menu(38, "j", .command); say("⌘J with two ticked: \(page(app.sheet))"); app.sheet = nil; await nap(700)
        _ = await menu(43, ",", .command); say("⌘,: \(page(app.sheet))"); app.sheet = nil; await nap(700)
        // "?" lies on another key on a Swedish or German keyboard: the key that gives "?" with ⇧ on this Mac.
        let ask = (0..<50).first { k in CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(k), keyDown: true).flatMap { $0.flags = [.maskShift]; return NSEvent(cgEvent: $0)?.characters } == "?" } ?? 44
        say("⇧⌘? (key \(ask)) used \(await menu(UInt16(ask), "?", [.command, .shift])): \(page(app.sheet))"); await nap(900)
        say("all keys window: \(w.attachedSheet != nil ? "page there, \(Keys.groups.map { "\($0.title) \($0.rows.count)" }.joined(separator: ", "))" : "no page")"); app.sheet = nil; await nap(700)
        say("⌘E used \(await menu(14, "e", .command)): comparing \(app.comparing != nil)")
        await press(125, "\u{F701}"); say("↓ on the Compare page: cursor unmoved \(app.cursor == app.shown.first?.id)"); app.comparing = nil; await nap(500)
        say("⌘Y used \(await menu(16, "y", .command)): \(page(app.sheet))"); app.sheet = nil; await nap(700)
        say("⌘↩ used \(await menu(36, "\r", .command)): jobs \(app.jobs.count)"); await nap(300)
        say("⌘P used \(await menu(35, "p", .command)): paused \(app.paused)")
        say("⌘P used \(await menu(35, "p", .command)): paused \(app.paused)")
        say("⌘. used \(await menu(47, ".", .command)): running \(app.running.count), stopped \(app.jobs.filter { $0.state == .skipped }.count)")
        say("done")
    }
}
#endif
