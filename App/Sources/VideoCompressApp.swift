import AVKit
import SwiftUI
import VideoCore

@main
struct VideoCompressApp: App {
    @State private var app = AppModel()
    #if os(macOS)
    @NSApplicationDelegateAdaptor(Quiet.self) private var quiet
    #endif
    /// 0.6: a tap on the notice "The queue is done" is heard from the first moment. Tests and pictures show no notices.
    init() { if !LaunchArg.has("-demo") { Notice.listen() } }
    var body: some Scene {
        WindowGroup {
            RootView().environment(app).tint(Look.act)
                .preferredColorScheme(LaunchArg.value("-look") == "dark" ? .dark : LaunchArg.value("-look") == "light" ? .light : nil)
                .onOpenURL { u in Task { if u.isFileURL { await app.add(files: [u]) } else { await app.takeShared() } } }
                #if os(macOS)
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"]).frame(minWidth: 940, minHeight: 640)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1180, height: 780)
        .commands {
            KeyCommands(app: app)   // 0.8: every command with its key (MacKeys.swift)
        }
        #endif
    }
}

#if os(macOS)
/// `-quiet`: a test copy that never shows on the screen or in the Dock; its window lies outside the screen for pictures.
final class Quiet: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ n: Notification) { if LaunchArg.has("-quiet") { NSApp.setActivationPolicy(.accessory) } }
    /// (0.9: a line of "What went wrong" said in the last second is written before the app goes.)
    func applicationWillTerminate(_ n: Notification) { Library.flushTroubles() }
    func applicationDidFinishLaunching(_ n: Notification) {
        MacKeys.start()   // 0.8: the Finder's "Make Video Smaller" and the bare keys of the list
        guard LaunchArg.has("-quiet") else { return }
        if let p = LaunchArg.value("-shot") {
            Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in MainActor.assumeIsolated { for w in NSApp.windows { w.alphaValue = 0; w.ignoresMouseEvents = true } } }
            // `-wait:<seconds>` (0.6): how long the app works before the picture is taken.
            DispatchQueue.main.asyncAfter(deadline: .now() + (LaunchArg.value("-wait").flatMap(Double.init) ?? 4)) { self.shoot(p); exit(0) }
        }
        for d in [0.0, 0.2, 0.6, 1.5] { DispatchQueue.main.asyncAfter(deadline: .now() + d) { for w in NSApp.windows where w.sheetParent == nil { w.setFrame(NSRect(x: -9000, y: 200, width: 1180, height: 780), display: true) } } }
    }
    /// `-shot:<file>`: the app draws its own windows into pictures, fully see-through on the screen.
    private func shoot(_ path: String) {
        for (i, w) in NSApp.windows.filter({ $0.contentView != nil && $0.frame.width > 200 }).enumerated() {
            guard let v = w.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
            v.cacheDisplay(in: v.bounds, to: r)
            try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(path)-\(i + 1).png"))
        }
    }
}
#endif

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    @State private var over = false
    @State private var choosingSize = false
    /// The size page is on its way out: a message waits until it is gone.
    @State private var closing = false
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var width
    #endif
    var body: some View {
        @Bindable var app = app
        ZStack {
            Look.page.ignoresSafeArea()
            if !choosingSize, let id = app.comparing, let v = app.item(id) {
                CompareView(m: CompareModel(v, edit: app.edits[id], choice: SizeChoice.allCases.first(where: app.sizes.contains) ?? .iphone, limitMB: app.limitMB, thirty: app.thirty)).id(id).transition(.opacity)
            } else {
                main.transition(.opacity)
                // Under a page the card is only out of sight (0.7): taken away and built anew, it ticked every old video again.
                if !app.asked.isEmpty {
                    Group { Color.black.opacity(0.35).ignoresSafeArea(); AfterRun(run: app.asked).id(app.asked.first?.run) }
                        .opacity(app.sheet == nil ? 1 : 0).allowsHitTesting(app.sheet == nil).accessibilityHidden(app.sheet != nil)
                        .transition(.opacity)
                }
            }
            if over { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Look.act, lineWidth: 3).padding(4).allowsHitTesting(false) }
        }
        // 0.8: the words of the whole app in its ink, and short, soft changes between its pages.
        .foregroundStyle(Look.text, Look.dim)
        .animation(.easeOut(duration: 0.18), value: app.comparing).animation(.easeOut(duration: 0.2), value: app.asked.first?.run)
        .dropDestination(for: URL.self) { u, _ in Task { await app.add(files: u) }; return true } isTargeted: { over = $0 }
        // On iPhone the size page shows its own sheets while it is open.
        .sheet(item: Binding(get: { choosingSize ? nil : app.sheet }, set: { if !choosingSize { app.sheet = $0 } }), onDismiss: { if let l = app.late { app.late = nil; app.message = l } }) { s in
            switch s {
            case .name(let id): if let v = app.item(id) { NameSheet(v: v, app: app) }
            case .nameJob(let id): NameSheet(job: id, app: app)
            case .join: JoinSheet()
            case .limit: LimitSheet()
            case .settings: SettingsSheet()
            case .player(let j): PlayerSheet(jobs: j)
            case .filters: FilterSheet()
            case .leftOut: LeftOutSheet()
            case .kept: GoneSheet()
            case .history: HistorySheet()
            case .nameRun(let id): NameRunSheet(run: id)
            case .compareJob(let id): if let j = app.jobs.first(where: { $0.id == id }) { PairSheet(m: PairModel(j)) }
            case .look(let id): LookSheet(id: id)
            case .keys: KeysSheet()
            case .check: CheckSheet()
            case .diary: DiarySheet()
            }
        }
        .alert("AMS Video Compress", isPresented: Binding(get: { !choosingSize && !closing && app.message != nil }, set: { if !$0 { app.message = nil } })) { Button("OK") {} } message: { Text(app.message ?? "") }
        .task { app.loadPhotos(); app.go(); look(); keywords(); SelfCheck.tidyAtStart(app); await demo(); await app.listCopies(); await app.takeShared(); await app.settleSpares() }
        #if os(macOS)
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in app.disksChanged() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in app.disksChanged() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in look(); Task { await app.takeShared() } }
        #endif
        #if os(iOS)
        // iPad window made wider while the size page was open: that page is gone, and nothing may wait for it.
        .onChange(of: width) { _, w in if w == .regular { if choosingSize { app.sheet = nil }; choosingSize = false; closing = false } }
        #endif
        .onReceive(NotificationCenter.default.publisher(for: .showQueue)) { _ in app.tab = 1 }
        .onChange(of: phase) { _, p in if p == .active { app.cameToFront(); app.loadPhotos(); Task { await app.takeShared() } } else if p == .background { Library.flushTroubles() } }
    }
    private func keywords() {
        #if os(macOS)
        app.settleKeywords()
        #endif
    }
    private func look() {
        #if os(macOS)
        app.lookThroughMac()
        #endif
    }

    @ViewBuilder private var main: some View {
        #if os(macOS)
        three
        #else
        if width == .regular { three } else { phone }
        #endif
    }
    /// Mac and iPad: each column ends with what belongs to it. Videos come in on the left, go to the queue in the middle; the cog stands in the corner.
    private var three: some View {
        // (One button leads on this page: "Add to queue" in the middle. The others are quieter.)
        HStack(alignment: .top, spacing: Look.edge) {
            // (The small buttons under the lists are as wide as their words; only "Add to queue" is big.)
            VStack(spacing: 6) { VideosPane(); HStack { Button { NotificationCenter.default.post(name: .pickFiles, object: nil) } label: { SymbolLabel("Add videos", "plus", key: "add") }.buttonStyle(Pill(colour: Look.act, soft: true)).accessibilityIdentifier("add-files"); Spacer() }.frame(height: 36) }
            SizesPane()
            VStack(spacing: 6) { QueuePane(); HStack { history; Spacer(); cog }.frame(height: 36) }
        }.padding(Look.edge)
    }
    /// 0.7: every run that made a video.
    private var history: some View {
        Button { app.sheet = .history } label: { SymbolLabel("History", "text.book.closed.fill", key: "history") }.buttonStyle(Pill(colour: Look.violet, soft: true)).accessibilityIdentifier("open-history")
    }
    private var cog: some View {
        Button { app.sheet = .settings } label: { Image(systemName: "gearshape.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(Look.dim).frame(width: 34, height: 34).background(Look.card, in: Circle()).overlay { Circle().strokeBorder(Look.line, lineWidth: 1) } }
            .buttonStyle(.plain).accessibilityLabel("Settings").help("Settings").accessibilityIdentifier("open-settings")
    }
    #if os(iOS)
    private var phone: some View {
        @Bindable var app = app
        return TabView(selection: $app.tab) {
            Tab("Videos", systemImage: "film.stack", value: 0) {
                VStack(spacing: 6) {
                    HStack { Button { NotificationCenter.default.post(name: .pickFiles, object: nil) } label: { SymbolLabel("Add videos", "plus") }.buttonStyle(Pill(colour: Look.act, soft: true)).accessibilityIdentifier("add-files"); Spacer(); Text("Videos").font(Look.heading); Spacer(); cog }
                    VideosPane()
                    if !app.picked.isEmpty { Button { choosingSize = true } label: { SymbolLabel("Next · \(app.picked.count) \(app.picked.count == 1 ? "video" : "videos")", "arrow.right") }.buttonStyle(Pill(colour: Look.act, big: true, wide: true)).accessibilityIdentifier("next") }
                }.padding(.horizontal, 8).padding(.bottom, 6).background(Look.page)
                .fullScreenCover(isPresented: $choosingSize, onDismiss: { closing = false }) { sizePage }
            }
            Tab("Queue", systemImage: "list.bullet", value: 1) { VStack(spacing: 6) { ZStack { Text("Queue").font(Look.heading); HStack { Spacer(); history } }; QueuePane() }.padding(.horizontal, 8).background(Look.page) }.badge(app.open)
        }
    }
    private var sizePage: some View {
        @Bindable var app = app
        return ZStack {
            Look.page.ignoresSafeArea()
            VStack(spacing: 6) { HStack { Button { choosingSize = false } label: { SymbolLabel("Cancel", "xmark") }.buttonStyle(Pill(colour: Look.slate, soft: true)); Spacer(); Text("Size").font(Look.heading); Spacer(); Color.clear.frame(width: 84, height: 1) }; SizesPane() }.padding(8)
            if let id = app.comparing, let v = app.item(id) { CompareView(m: CompareModel(v, edit: app.edits[id], choice: SizeChoice.allCases.first(where: app.sizes.contains) ?? .iphone, limitMB: app.limitMB, thirty: app.thirty)).id(id) }
        }
        .sheet(item: $app.sheet) { s in switch s { case .name(let id): if let v = app.item(id) { NameSheet(v: v, app: app) }; case .join: JoinSheet(); case .limit: LimitSheet(); default: EmptyView() } }
        .alert("AMS Video Compress", isPresented: Binding(get: { choosingSize && !app.selected.isEmpty && app.message != nil }, set: { if !$0 { app.message = nil } })) { Button("OK") {} } message: { Text(app.message ?? "") }
        .onChange(of: app.selected) { _, s in if s.isEmpty { closing = true; choosingSize = false } }
    }
    #endif

    /// `-demo:<folder>` works on the videos in that folder only: no Photos, no iCloud, no saved queue (tests and pictures).
    private func demo() async {
        guard let d = LaunchArg.value("-demo") else { return }
        await app.add(files: [URL(fileURLWithPath: d)])
        // `-many:<number>` (0.9): the list with that many invented videos, timed.
        if let n = LaunchArg.value("-many").flatMap(Int.init) { app.many(n) }
        app.selected = Array(app.shown.prefix(3).map(\.id)); app.focus = app.selected.first
        if LaunchArg.has("-thirty") { app.thirty = true }
        // 0.8, `-turn:<quarters>` and `-fast:<speed>`: the video in front is turned, or a time-lapse.
        if let f = app.focus {
            if let t = LaunchArg.value("-turn").flatMap(Int.init) { for _ in 0..<Edits.turns(t) { app.turnRight(f) } }
            if let s = LaunchArg.value("-fast").flatMap(Int.init) { app.setFast(f, s) }
        }
        // `-find:gain,twice,4k,long,old,oldformat,screen,copies,downloads,whatsapp` and `-search:<words>` set the list's filters.
        if let f = LaunchArg.value("-find") {
            let on = Set(f.split(separator: ",").map(String.init)); var x = app.finding
            if on.contains("gain") { x.sort = .gain }; x.twice = on.contains("twice"); x.fourK = on.contains("4k"); x.long = on.contains("long"); x.oldAndBig = on.contains("old"); x.oldFormat = on.contains("oldformat")
            x.screen = on.contains("screen"); x.copies = on.contains("copies"); x.spot = on.contains("downloads") ? .downloads : on.contains("whatsapp") ? .whatsapp : nil
            app.finding = x
        }
        if let t = LaunchArg.value("-search") { app.finding.text = t }
        if LaunchArg.has("-none") { app.selected = []; app.focus = nil }
        if let s = LaunchArg.value("-sizes") { app.sizes = Set(s.split(separator: ",").compactMap { SizeChoice(rawValue: String($0)) }) }
        switch LaunchArg.value("-open") {
        case "compare": app.comparing = app.focus
        case "name": if let f = app.focus { app.sheet = .name(f) }
        case "join": app.sheet = .join
        case "look": if let f = app.focus { app.cursor = f; app.sheet = .look(f) }
        case "keys": app.sheet = .keys
        // 0.9, `-run` with it: the check starts by itself and prints one line for each step ("CHECK …"), for a run off the screen.
        case "check": app.sheet = .check; if LaunchArg.has("-run") { SelfCheck.shared.run(app, loud: true) }
        case "diary": Library.seedTroubles(); app.sheet = .diary
        case "limit": app.sheet = .limit
        case "settings": app.sheet = .settings
        case "filters": app.sheet = .filters
        case "left": app.sheet = .leftOut
        case "kept": app.sheet = .kept
        // 0.7: pages with invented lines, and the paths of the finished card.
        case "gone": app.seedDemo(); app.sheet = .kept
        case "history": app.seedDemo(); app.sheet = .history
        case "later", "name-run", "pair", "ask":
            app.addToQueue()
            while app.asked.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
            let run = app.asked; app.answered(run, 1)
            if LaunchArg.value("-open") == "ask" { break }
            if LaunchArg.value("-open") == "later" { app.askLater(run) }
            else if LaunchArg.value("-open") == "name-run" { app.sheet = .nameRun(run[0].run) }
            else if let j = run.first(where: { $0.state == .done }) { app.sheet = .compareJob(j.id) }
        case "test": app.addTestMinute()
        // 0.6, the real path of removing the second of the same video twice, and of putting a kept file back; each says what happened.
        case "remove-twin":
            app.finding.twice = true
            for _ in 0..<40 where !app.shown.contains(where: app.isSpare) { try? await Task.sleep(for: .milliseconds(250)) }
            if let v = app.shown.first(where: app.isSpare) { await app.removeTwin(v); print("TWIN \(v.id): \(app.message ?? "removed"); listed now \(app.shown.count)") } else { print("TWIN none to remove") }
            fflush(stdout)
        case "put-back":
            #if os(macOS)
            if let k = app.keptOld.first { print("PUTBACK \(k.name): \(app.putBack(k) ?? "back in its folder"); kept now \(app.keptOld.count)") } else { print("PUTBACK nothing kept") }
            fflush(stdout)
            #endif
        case "size":
            #if os(iOS)
            choosingSize = width != .regular
            #endif
        case "queue": app.addToQueue()
        case "name-queue": app.addToQueue(); try? await Task.sleep(for: .milliseconds(300)); if let j = app.waiting.last { app.sheet = .nameJob(j.id) }
        case "play":   // the whole path to watching the new video; says what it saw
            app.addToQueue()
            while app.asked.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
            let run = app.asked; app.answered(run, 1); app.sheet = .player(run.filter { $0.state == .done })
            print("PLAY sheet opened"); fflush(stdout)
            #if os(macOS)
            try? await Task.sleep(for: .seconds(2))
            func find(_ v: NSView?) -> AVPlayerView? { guard let v else { return nil }; return v as? AVPlayerView ?? v.subviews.lazy.compactMap { find($0) }.first }
            let seen = NSApp.windows.lazy.compactMap { find($0.contentView) }.first
            print("PLAY at \(seen?.player?.currentTime().seconds ?? -1) s, picture ready \(seen?.isReadyForDisplay ?? false), size \(seen?.videoBounds.size ?? .zero)"); fflush(stdout)
            #endif
        case "remove":   // the whole path to the Trash, for a check with invented videos
            app.addToQueue()
            while app.asked.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
            let run = app.asked; app.answered(run, 1); await app.removeOld(run, Queue.removable(run, all: app.jobs))
        default: break
        }
    }
}
