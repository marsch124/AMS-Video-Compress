import SwiftUI
import VideoCore

struct SettingsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    enum Page: String { case home, guide, news }
    @State private var page = Page(rawValue: LaunchArg.value("-page") ?? "") ?? .home
    /// May the app show notices? Asked from the system when the page opens.
    @State private var notices: String?
    /// 0.7: the folder window is for the second copies this time, and what it said about the chosen folder.
    @State private var forSecond = false
    @State private var secondSaid: String?
    @State private var folderSaid: String?
    @State private var picking = false; @State private var folder = (try? Library.newFolder().lastPathComponent) ?? "Not there: choose again"
    var body: some View {
        VStack(spacing: 7) {
            HStack {
                if page != .home { Button { page = .home } label: { SymbolLabel("Back", "chevron.left") }.buttonStyle(Pill(colour: Look.slate, soft: true)).accessibilityIdentifier("settings-back") }
                Text(page == .home ? "Settings" : page == .guide ? "How it works" : "What’s new").font(Look.title); Spacer()
                Button { dismiss() } label: { SymbolLabel("Done", "checkmark") }.buttonStyle(Pill(colour: Look.act)).keyboardShortcut(.cancelAction).accessibilityIdentifier("settings-done")
            }
            // (`-bottom`: a picture of the end of the page.)
            Scroll { VStack(spacing: 6) { switch page { case .home: Parts { home }; case .guide: guide; case .news: news } } }.defaultScrollAnchor(LaunchArg.has("-bottom") ? .bottom : .top)
        }.paper().macSheet(500, 620).boxID("settings")
        .task(id: app.noticeWhenDone) {
            guard !AppModel.isDemo else { return }
            // After the switch: the system's question may still be open.
            for wait in [0.0, 1.5, 6] {
                try? await Task.sleep(for: .seconds(wait))
                switch await Notice.state() {
                case .denied: notices = "Switched off for this app in \(systemSettings) › Notifications"
                case .notDetermined: notices = "The system asks once whether the app may"
                default: notices = nil
                }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { r in
            if case .success(let u) = r, forSecond { secondSaid = app.chooseSecond(u); folderSaid = nil }
            else if case .success(let u) = r, let s = Library.secondFolder(), s.resolvingSymlinksInPath().path == u.resolvingSymlinksInPath().path { folderSaid = "That folder holds the second copies. Choose another folder for new files, or switch the second copy off first." }
            else if case .success(let u) = r { folderSaid = nil; let h = u.startAccessingSecurityScopedResource(); UserDefaults.standard.set(Library.bookmark(u), forKey: "newFolder"); if h { u.stopAccessingSecurityScopedResource() }; folder = u.lastPathComponent }
        }
    }
    private var systemSettings: String {
        #if os(macOS)
        "System Settings"
        #else
        "Settings"
        #endif
    }
    /// A row with a switch that works at once.
    private func toggle(_ s: String, _ c: Color, _ t: String, _ d: String?, _ on: Binding<Bool>, _ id: String) -> some View {
        HStack { face(s, c, t, d); Toggle(t, isOn: on).labelsHidden().toggleStyle(.switch).tint(Look.act).accessibilityIdentifier(id) }.line()
    }
    /// 0.6: the queue's switches.
    @ViewBuilder private var queue: some View {
        @Bindable var app = app
        Heading(word: "Queue", symbol: "list.bullet", colour: Look.act).containerValue(\.isHead, true)
        toggle("2.circle.fill", Look.act, "Two videos at once", "Quicker with many videos; each one takes a little longer", $app.twoAtOnce, "set-two")
        toggle("bell.fill", Look.violet, "Notice when the queue is done", app.noticeWhenDone ? notices ?? "Only while the app is not in front" : nil, $app.noticeWhenDone, "set-notice")
        if Power.now().level != nil { toggle("battery.25percent", Look.gold, "Stop on low battery", "Under \(Int(Trust.lowBattery * 100)) % the queue waits for the charger", $app.stopOnLowBattery, "set-battery") }
        toggle("thermometer.high", Look.gold, "Pause when hot", "The queue waits while this \(Library.deviceWord) is hot, then goes on", $app.pauseWhenHot, "set-heat")
        #if os(macOS)
        toggle("clock.arrow.circlepath", Look.brown, "Keep old files \(Trust.keepDays) days", "A removed old file waits in the app, then goes to the Trash", $app.keepOld, "set-keep")
        #endif
    }
    #if os(macOS)
    /// 0.8: new files in the Finder, and the keys.
    @ViewBuilder private var finder: some View {
        @Bindable var app = app
        Heading(word: "New files in the Finder", symbol: "macwindow", colour: Look.brown).containerValue(\.isHead, true)
        toggle("folder.fill.badge.plus", Look.brown, "Save beside the old video", "In the old video’s folder, where the app may write. Else in the folder for new files", $app.besideOld, "set-beside")
        toggle("tag.fill", Look.green, "Finder tag “Compressed”", "On every new file, so the Finder can list them", $app.tagNew, "set-tag")
        toggle("text.bubble.fill", Look.navy, "The app’s line as Finder comment", "Size and weights, in Get Info. The Mac asks once whether the app may tell the Finder", $app.commentNew, "set-comment")
        still("contextualmenu.and.cursorarrow", Look.plum, "Right-click in the Finder", "Right-click a video, then Services › Make Video Smaller, with the size")
        row("keyboard.fill", Look.indigo, "All keys", "⇧⌘?", "settings-keys") { dismiss(); Task { try? await Task.sleep(for: .milliseconds(400)); app.sheet = .keys } }
    }
    #endif
    /// 0.7: what belongs to the time after a run.
    @ViewBuilder private var after: some View {
        Heading(word: "After the run", symbol: "checkmark.circle.fill", colour: Look.indigo).containerValue(\.isHead, true)
        row("text.book.closed.fill", Look.violet, "History", app.history.isEmpty ? "No run yet" : "\(app.history.count) \(app.history.count == 1 ? "run" : "runs")", "settings-history") { dismiss(); Task { try? await Task.sleep(for: .milliseconds(400)); app.sheet = .history } }
        if let name = app.secondName {
            HStack {
                face("externaldrive.badge.plus", Look.navy, "Second copy of every new video", secondLine(name))
                Button { secondSaid = app.chooseSecond(nil); folderSaid = nil } label: { SymbolLabel("Switch off", "xmark") }.buttonStyle(Pill(colour: Look.plum, soft: true)).fixedSize().help("Switch the second copy off. Copies that are made stay.").accessibilityIdentifier("second-off")
            }.line()
        } else {
            row("externaldrive.badge.plus", Look.navy, "Second copy of every new video", "Off · choose a folder or disk", "settings-second") { forSecond = true; picking = true }
        }
        if let secondSaid { Text(secondSaid).font(.subheadline).line().accessibilityIdentifier("second-said") }
        row("clock.arrow.circlepath", Look.brown, "Removed old videos", goneLine, "settings-kept") { dismiss(); Task { try? await Task.sleep(for: .milliseconds(400)); app.sheet = .kept } }
    }
    private func secondLine(_ name: String) -> String {
        let n = app.secondOwed.count
        if n == 0 { return "In “\(name)”" }
        return "In “\(name)” · \(n) \(n == 1 ? "copy waits" : "copies wait")" + (app.secondFault.map { ": " + $0 } ?? "")
    }
    private var goneLine: String {
        var parts: [String] = []
        #if os(macOS)
        if !app.keptOld.isEmpty { parts.append("\(app.keptOld.count) kept in the app · \(Words.size(app.keptBytes))") }
        #endif
        #if os(macOS)
        if !app.goneLog.isEmpty { parts.append("\(app.goneLog.count) in Photos or the Trash") }
        #else
        if !app.goneLog.isEmpty { parts.append("\(app.goneLog.count) in Recently Deleted") }
        #endif
        return parts.isEmpty ? "None yet · how to get them back" : parts.joined(separator: " · ")
    }
    /// 0.9: the app looks after itself: a check of the whole path on this device, and the diary of quiet failures.
    @ViewBuilder private var checks: some View {
        let n = Library.troubles().count
        // The row's sign says nothing about the result (a green tick would stand beside "2 steps failed"); a failed check shows the warning sign.
        let failed = CheckSheet.last?.contains("failed") == true
        Heading(word: "Checks", symbol: "stethoscope", colour: Look.green).containerValue(\.isHead, true)
        row(failed ? "exclamationmark.triangle.fill" : "stethoscope", failed ? Look.alarm : Look.green, "Check this \(Library.deviceWord)", CheckSheet.last ?? "An invented video goes through the whole path", "settings-check") { dismiss(); Task { try? await Task.sleep(for: .milliseconds(400)); app.sheet = .check } }
        row("list.bullet.clipboard.fill", Look.slate, "What went wrong", n == 0 ? "Nothing so far" : "\(n) \(n == 1 ? "line" : "lines") · what failed quietly", "settings-diary") { dismiss(); Task { try? await Task.sleep(for: .milliseconds(400)); app.sheet = .diary } }
    }
    @ViewBuilder private var home: some View {
        row("questionmark.circle.fill", Look.blue, "How it works", nil, "settings-guide") { page = .guide }
        row("sparkles", Look.violet, "What’s new", nil, "settings-news") { page = .news }
        still("photo.on.rectangle", Look.green, "Videos from Photos", "New ones are saved in Photos")
        #if os(macOS)
        ForEach(app.macFolders, id: \.path) { f in
            HStack { face("macbook", Look.brown, f.name, f.url == nil ? "Not there now" : "Its videos are listed"); Button { app.dropMacFolder(f) } label: { Image(systemName: "xmark.circle").font(.system(size: 21, weight: .medium)).foregroundStyle(Look.dim) }.buttonStyle(.plain).accessibilityLabel("Take out of the list").help("Take out of the list").accessibilityIdentifier("mac-folder-off") }.line()
        }
        row("plus", Look.brown, app.macFolders.isEmpty ? "Show the videos on this Mac" : "Add a folder or disk", nil, "settings-mac") { app.chooseMacFolder() }
        row("square.and.arrow.up", Look.plum, "Compress in the Share menu", "Switch it on once: Sharing, then Compress", "settings-share") { if let u = URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences?extensionPointIdentifier=com.apple.share-services") { NSWorkspace.shared.open(u) } }
        row("folder.fill", Look.brown, "Folder for new files", folder, "settings-folder") { forSecond = false; picking = true }
        if let folderSaid { Text(folderSaid).font(.subheadline).line().accessibilityIdentifier("folder-said") }
        if !app.macFolders.isEmpty { row("eye.slash.fill", Look.slate, "Not listed, and why", "What the look through this Mac leaves out", "settings-left") { dismiss(); Task { try? await Task.sleep(for: .milliseconds(400)); app.sheet = .leftOut } } }
        #else
        still("folder.fill", Look.brown, "Video files", "New ones are saved in the Files app, in Compress")
        #endif
        row("ruler.fill", Look.plum, "Limit for “Under”", "\(app.limitMB) MB", "settings-limit") { dismiss(); Task { try? await Task.sleep(for: .milliseconds(400)); app.sheet = .limit } }
        #if os(macOS)
        finder
        #endif
        queue
        after
        still("externaldrive.fill", Look.indigo, "Saved so far, all devices", "\(Words.size(app.totals.bytes)) in \(app.totals.videos) videos")
        checks
        let i = Bundle.main.infoDictionary
        Text("Version \(i?["CFBundleShortVersionString"] as? String ?? "?") (\(i?["CFBundleVersion"] as? String ?? "?"))").font(.subheadline).foregroundStyle(.secondary).padding(6).accessibilityIdentifier("version").containerValue(\.isHead, true)
    }
    private func face(_ s: String, _ c: Color, _ t: String, _ d: String?) -> some View { HStack(spacing: 9) { Badge(symbol: s, colour: c, size: 28); VStack(alignment: .leading, spacing: 0) { Text(t).font(.body.weight(.semibold)); if let d { Text(d).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) } }; Spacer(minLength: 0) } }
    private func still(_ s: String, _ c: Color, _ t: String, _ d: String?) -> some View { face(s, c, t, d).line() }
    private func row(_ s: String, _ c: Color, _ t: String, _ d: String?, _ id: String, _ go: @escaping () -> Void) -> some View { Button(action: go) { HStack { face(s, c, t, d); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary) }.line().contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityIdentifier(id) }

    @ViewBuilder private var guide: some View {
        ForEach(Guide.parts) { p in VStack(alignment: .leading, spacing: 4) { HStack(spacing: 8) { Badge(symbol: p.symbol, colour: Color(hex: p.hex), size: 34); Text(p.title).font(.headline) }; ForEach(p.lines, id: \.self) { l in HStack(alignment: .firstTextBaseline, spacing: 6) { Text("•"); Text(l) }.font(.subheadline) } }.card(8) }
        Heading(word: "Signs in this app", symbol: "signpost.right.fill", colour: Look.indigo)
        ForEach(Guide.signs) { s in HStack(spacing: 10) { Badge(symbol: s.symbol, colour: Color(hex: s.hex), size: 32); VStack(alignment: .leading, spacing: 0) { Text(s.title).font(.subheadline.bold()); Text(s.lines[0]).font(.subheadline).foregroundStyle(.secondary) } }.card(6) }
    }
    @ViewBuilder private var news: some View {
        ForEach(ChangeLog.entries) { e in VStack(alignment: .leading, spacing: 4) { Text("Version \(e.version)").font(.headline); Text(e.date).font(.caption).foregroundStyle(.secondary); ForEach([("New", e.new), ("Changed", e.changed), ("Fixed", e.fixed)], id: \.0) { h, l in if !l.isEmpty { Text(h).font(.subheadline.bold()); ForEach(l, id: \.self) { t in HStack(alignment: .firstTextBaseline, spacing: 6) { Text("•"); Text(t) }.font(.subheadline) } } } }.card(8) }
    }
}

extension ContainerValues {
    /// A heading (or a line that stands alone) between the parts of a page.
    @Entry var isHead: Bool = false
}
/// One surface for each part of a page: the rows between two headings share a card and are parted by hairlines.
struct Parts<C: View>: View {
    @ViewBuilder var content: C
    var body: some View {
        Group(subviews: content) { subs in
            ForEach(Array(split(subs).enumerated()), id: \.offset) { _, g in
                if let h = g.head { h }
                if !g.rows.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(g.rows) { r in
                            if r.id != g.rows.first?.id { Rectangle().fill(Look.line).frame(height: 1).padding(.leading, 45) }
                            r
                        }
                    }.card(0)
                }
            }
        }
    }
    private func split(_ subs: SubviewsCollection) -> [(head: Subview?, rows: [Subview])] {
        var out: [(head: Subview?, rows: [Subview])] = [(nil, [])]
        for s in subs { if s.containerValues.isHead { out.append((s, [])) } else { out[out.count - 1].rows.append(s) } }
        return out
    }
}
extension View {
    /// A row inside a part's shared surface.
    func line() -> some View { padding(.horizontal, 8).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading) }
}
