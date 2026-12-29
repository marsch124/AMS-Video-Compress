import SwiftUI
import VideoCore

struct SettingsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    enum Page: String { case home, guide, news }
    @State private var page = Page(rawValue: LaunchArg.value("-page") ?? "") ?? .home
    /// May the app show notices? Asked from the system when the page opens.
    @State private var notices: String?
    @State private var picking = false; @State private var folder = (try? Library.newFolder().lastPathComponent) ?? "Not there: choose again"
    var body: some View {
        VStack(spacing: 7) {
            HStack {
                if page != .home { Button { page = .home } label: { SymbolLabel("Back", "chevron.left") }.buttonStyle(Pill(colour: Look.act, filled: false)).accessibilityIdentifier("settings-back") }
                Text(page == .home ? "Settings" : page == .guide ? "How it works" : "What’s new").font(.title3.bold()); Spacer()
                Button { dismiss() } label: { SymbolLabel("Done", "checkmark") }.buttonStyle(Pill(colour: Look.act)).keyboardShortcut(.cancelAction).accessibilityIdentifier("settings-done")
            }
            ScrollView { VStack(spacing: 6) { switch page { case .home: home; case .guide: guide; case .news: news } } }
        }.padding(10).background(Look.page).macSheet(500, 620).boxID("settings")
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
            if case .success(let u) = r { let h = u.startAccessingSecurityScopedResource(); UserDefaults.standard.set(Library.bookmark(u), forKey: "newFolder"); if h { u.stopAccessingSecurityScopedResource() }; folder = u.lastPathComponent }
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
        HStack { face(s, c, t, d); Toggle(t, isOn: on).labelsHidden().toggleStyle(.switch).tint(Look.act).accessibilityIdentifier(id) }.card(7)
    }
    /// 0.6: the queue's switches.
    @ViewBuilder private var queue: some View {
        @Bindable var app = app
        Heading(word: "Queue", symbol: "list.bullet", colour: Look.act)
        toggle("2.circle.fill", Look.act, "Two videos at once", "Quicker with many videos; each one takes a little longer", $app.twoAtOnce, "set-two")
        toggle("bell.fill", Look.violet, "Notice when the queue is done", app.noticeWhenDone ? notices ?? "Only while the app is not in front" : nil, $app.noticeWhenDone, "set-notice")
        if Power.now().level != nil { toggle("battery.25percent", Look.gold, "Stop on low battery", "Under \(Int(Trust.lowBattery * 100)) % the queue waits for the charger", $app.stopOnLowBattery, "set-battery") }
        #if os(macOS)
        toggle("clock.arrow.circlepath", Look.brown, "Keep old files \(Trust.keepDays) days", "A removed old file waits in the app, then goes to the Trash", $app.keepOld, "set-keep")
        row("clock.arrow.circlepath", Look.brown, "Old videos kept", app.keptOld.isEmpty ? "None" : "\(app.keptOld.count) · \(Words.size(app.keptBytes))", "settings-kept") { dismiss(); Task { try? await Task.sleep(for: .milliseconds(400)); app.sheet = .kept } }
        #endif
    }
    @ViewBuilder private var home: some View {
        row("questionmark.circle.fill", Look.blue, "How it works", nil, "settings-guide") { page = .guide }
        row("sparkles", Look.violet, "What’s new", nil, "settings-news") { page = .news }
        still("photo.on.rectangle", Look.green, "Videos from Photos", "New ones are saved in Photos")
        #if os(macOS)
        ForEach(app.macFolders, id: \.path) { f in
            HStack { face("macbook", Look.brown, f.name, f.url == nil ? "Not there now" : "Its videos are listed"); Button { app.dropMacFolder(f) } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 22)).foregroundStyle(Look.plum) }.buttonStyle(.plain).accessibilityLabel("Take out of the list").help("Take out of the list").accessibilityIdentifier("mac-folder-off") }.card(7)
        }
        row("plus", Look.brown, app.macFolders.isEmpty ? "Show the videos on this Mac" : "Add a folder or disk", nil, "settings-mac") { app.chooseMacFolder() }
        row("square.and.arrow.up", Look.plum, "Compress in the Share menu", "Switch it on once: Sharing, then Compress", "settings-share") { if let u = URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences?extensionPointIdentifier=com.apple.share-services") { NSWorkspace.shared.open(u) } }
        row("folder.fill", Look.brown, "Folder for new files", folder, "settings-folder") { picking = true }
        if !app.macFolders.isEmpty { row("eye.slash.fill", Look.slate, "Not listed, and why", "What the look through this Mac leaves out", "settings-left") { dismiss(); Task { try? await Task.sleep(for: .milliseconds(400)); app.sheet = .leftOut } } }
        #else
        still("folder.fill", Look.brown, "Video files", "New ones are saved in the Files app, in Compress")
        #endif
        row("ruler.fill", Look.plum, "Limit for “Under”", "\(app.limitMB) MB", "settings-limit") { dismiss(); Task { try? await Task.sleep(for: .milliseconds(400)); app.sheet = .limit } }
        queue
        still("externaldrive.fill", Look.indigo, "Saved so far, all devices", "\(Words.size(app.totals.bytes)) in \(app.totals.videos) videos")
        let i = Bundle.main.infoDictionary
        Text("Version \(i?["CFBundleShortVersionString"] as? String ?? "?") (\(i?["CFBundleVersion"] as? String ?? "?"))").font(.subheadline).foregroundStyle(.secondary).padding(6).accessibilityIdentifier("version")
    }
    private func face(_ s: String, _ c: Color, _ t: String, _ d: String?) -> some View { HStack(spacing: 10) { Badge(symbol: s, colour: c); VStack(alignment: .leading, spacing: 0) { Text(t).font(.headline); if let d { Text(d).font(.caption).foregroundStyle(.secondary) } }; Spacer(minLength: 0) } }
    private func still(_ s: String, _ c: Color, _ t: String, _ d: String?) -> some View { face(s, c, t, d).card(7) }
    private func row(_ s: String, _ c: Color, _ t: String, _ d: String?, _ id: String, _ go: @escaping () -> Void) -> some View { Button(action: go) { HStack { face(s, c, t, d); Image(systemName: "chevron.right").foregroundStyle(.secondary) }.card(7).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityIdentifier(id) }

    @ViewBuilder private var guide: some View {
        ForEach(Guide.parts) { p in VStack(alignment: .leading, spacing: 4) { HStack(spacing: 8) { Badge(symbol: p.symbol, colour: Color(hex: p.hex), size: 34); Text(p.title).font(.headline) }; ForEach(p.lines, id: \.self) { l in HStack(alignment: .firstTextBaseline, spacing: 6) { Text("•"); Text(l) }.font(.subheadline) } }.card(8) }
        Heading(word: "Signs in this app", symbol: "signpost.right.fill", colour: Look.indigo)
        ForEach(Guide.signs) { s in HStack(spacing: 10) { Badge(symbol: s.symbol, colour: Color(hex: s.hex), size: 32); VStack(alignment: .leading, spacing: 0) { Text(s.title).font(.subheadline.bold()); Text(s.lines[0]).font(.subheadline).foregroundStyle(.secondary) } }.card(6) }
    }
    @ViewBuilder private var news: some View {
        ForEach(ChangeLog.entries) { e in VStack(alignment: .leading, spacing: 4) { Text("Version \(e.version)").font(.headline); Text(e.date).font(.caption).foregroundStyle(.secondary); ForEach([("New", e.new), ("Changed", e.changed), ("Fixed", e.fixed)], id: \.0) { h, l in if !l.isEmpty { Text(h).font(.subheadline.bold()); ForEach(l, id: \.self) { t in HStack(alignment: .firstTextBaseline, spacing: 6) { Text("•"); Text(t) }.font(.subheadline) } } } }.card(8) }
    }
}
