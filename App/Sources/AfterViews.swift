import AVFoundation
import SwiftUI
import VideoCore

// 0.7, after the run: the pages and buttons of his picks 14, 42, 43, 44, 45, 46, 47, 49, 50.

/// The buttons under a finished new video: Name, Compare, Show in Photos / Finder / Files, Share.
struct MadeTools: View {
    @Environment(AppModel.self) private var app
    let j: Job, made: Place
    var body: some View {
        let show = app.showWord(made)
        Flow(gap: 5) {
            // The new video can still get its name and tags now that it is made.
            Button { app.sheet = .nameJob(j.id) } label: { SymbolLabel("Name", "tag.fill") }.buttonStyle(Pill(colour: Look.brown, soft: true)).disabled(app.renaming).accessibilityIdentifier("after-name")
            // Old and new side by side: while the old one is there, and for a video made from one old video.
            // (0.8: not for a time-lapse: the two do not run at the same speed.)
            if j.clips.count == 1, j.oldGone?.isEmpty != false, (j.fast ?? 1) == 1 { Button { app.sheet = .compareJob(j.id) } label: { SymbolLabel("Compare", "rectangle.split.2x1.fill") }.buttonStyle(Pill(colour: Look.act, soft: true)).disabled(app.renaming).help("The old and the new video, side by side").accessibilityIdentifier("after-compare") }
            Button { app.show(made) } label: { SymbolLabel(show.word, show.symbol) }.buttonStyle(Pill(colour: show.colour, soft: true)).disabled(app.renaming).accessibilityIdentifier("after-show")
            Button { app.share(made, name: j.name) } label: { SymbolLabel(app.sharing == made ? "Getting ready…" : "Share", "square.and.arrow.up") }.buttonStyle(Pill(colour: Look.plum, soft: true)).disabled(app.renaming || app.sharing != nil).accessibilityIdentifier("after-share")
        }
    }
}

/// "Second copy in Backup", or why it still waits.
struct SecondLine: View {
    let words: String, ok: Bool
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(spacing: 3) { Image(systemName: "externaldrive.badge.plus").imageScale(.medium); Text(words).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
            .font(.caption.weight(.semibold)).foregroundStyle(Look.ink(ok ? Look.navy : Look.gold, scheme))
            .accessibilityElement(children: .combine).accessibilityIdentifier("second")
    }
}

// MARK: History of runs (42)

struct HistorySheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var asking = false
    var body: some View {
        // (A test minute is a new video too; only the weights leave it out, as nothing old is replaced by it.)
        let runs = app.history, videos = runs.reduce(0) { $0 + $1.videos.count }, was = runs.reduce(Int64(0)) { $0 + $1.oldBytes }
        VStack(spacing: 7) {
            DoneHead(title: "History", id: "history-done") { dismiss() }
            if runs.isEmpty {
                Empty(symbol: "text.book.closed.fill", colour: Look.violet, title: "No run yet.", line: "Every run that makes a video is listed here, on this device.").card(8)
                Spacer(minLength: 0)
            } else {
                Hero(symbol: "text.book.closed.fill", big: "\(runs.count) \(runs.count == 1 ? "run" : "runs") · \(videos) new \(videos == 1 ? "video" : "videos")",
                     small: was > 0 ? "\(Words.size(was)) became \(Words.size(runs.reduce(0) { $0 + $1.newBytes })) · on this device" : "On this device").accessibilityElement(children: .combine).accessibilityIdentifier("history-sum")
                Scroll { LazyVStack(spacing: 6) {
                    // 0.8: under a heading for each month, with what the month adds up to.
                    ForEach(History.months(runs)) { m in
                        month(m)
                        ForEach(m.runs) { run($0) }
                    }
                    Button { asking = true } label: { SymbolLabel("Clear the history", "xmark.circle.fill") }.buttonStyle(Pill(colour: Look.plum, soft: true)).help("Empties this list. No video is touched.").accessibilityIdentifier("history-clear")
                } }
            }
        }.paper().macSheet(640, 640).boxID("history")
        .onAppear { app.lookAtHistory() }
        .alert("Clear the history?", isPresented: $asking) {
            Button("Clear", role: .destructive) { app.clearHistory() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The list is emptied. No video is touched.") }
    }
    private func month(_ m: PastMonth) -> some View {
        let parts = History.heading(m).components(separatedBy: " · ")
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(parts[0]).font(Look.section)
            Text(parts.dropFirst().joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            Spacer(minLength: 0)
        }.padding(.horizontal, 4).padding(.top, 4).accessibilityElement(children: .combine).accessibilityIdentifier("history-month").accessibilityAddTraits(.isHeader)
    }
    private func run(_ r: Past) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(r.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year().hour().minute())).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 2)
                if r.olds > 0 { Text("\(Words.size(r.oldBytes)) became \(Words.size(r.newBytes))").font(.subheadline.weight(.medium)).monospacedDigit().lineLimit(1).foregroundStyle(Look.ink(Look.green, scheme)) }
            }
            // (One surface for a run; its videos are parted by a hairline, not by boxes in a box.)
            ForEach(r.videos) { v in Rectangle().fill(Look.line).frame(height: 1); video(v) }
        }.card(7).accessibilityElement(children: .contain).accessibilityIdentifier("history-run")
    }
    private func video(_ v: PastVideo) -> some View {
        let there: Bool? = app.historyUnsure.contains(v.id) ? nil : app.historyThere.map { $0.contains(v.id) }
        var facts = [Words.size(v.newBytes)]
        if case .file(_, let p)? = v.made { facts.append(folderWord(p)) } else if v.made != nil { facts.append("In Photos") }
        facts.append(v.test == true ? "Test minute" : v.oldRemoved.map { "Old one removed \($0.formatted(.dateTime.day().month(.abbreviated)))" } ?? "Old one kept")
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if let c = SizeChoice(rawValue: v.word) { SizeTag(c: c) }
                Text(v.name).font(.body.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
            }
            Text(facts.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            if let s = v.second { SecondLine(words: "Second copy in \(URL(fileURLWithPath: s).deletingLastPathComponent().lastPathComponent)", ok: true) }
            if let made = v.made, there == true {
                let show = app.showWord(made)
                Flow(gap: 5) {
                    Button { app.show(made) } label: { SymbolLabel(show.word, show.symbol) }.buttonStyle(Pill(colour: show.colour, soft: true)).accessibilityIdentifier("history-show")
                    Button { app.share(made, name: v.name) } label: { SymbolLabel(app.sharing == made ? "Getting ready…" : "Share", "square.and.arrow.up") }.buttonStyle(Pill(colour: Look.plum, soft: true)).disabled(app.sharing != nil).accessibilityIdentifier("history-share")
                }
            } else if v.made != nil, app.historyUnsure.contains(v.id) { Text("Cannot be reached now: its disk is not connected, or Photos may not show it.").font(.caption.weight(.semibold)).foregroundStyle(.secondary).accessibilityIdentifier("history-unsure") }
            else if there == false { Text("The new video is no longer where it was saved.").font(.caption.weight(.semibold)).foregroundStyle(.secondary).accessibilityIdentifier("history-away") }
        }.padding(.vertical, 1).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func folderWord(_ path: String) -> String {
        #if os(macOS)
        "In " + URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent
        #else
        "In Files"
        #endif
    }
}

// MARK: Removed old videos, and how to get them back (50; with the 30-day list of the Mac, 0.6)

struct GoneSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// What a button could not do, or where a video went instead.
    @State private var said: String?
    @State private var asking = false
    var body: some View {
        let photos = app.goneLog.filter { $0.how == .photos }, trash = app.goneLog.filter { $0.how == .trash }
        VStack(spacing: 7) {
            DoneHead(title: "Removed old videos", id: "kept-done") { dismiss() }
            if let said { Text(said).font(.subheadline).card(7).accessibilityIdentifier("kept-said") }
            Scroll { VStack(spacing: 5) {
                if photos.isEmpty, trash.isEmpty, keptCount == 0 {
                    Empty(symbol: "clock.arrow.circlepath", colour: Look.brown, title: "No old video was removed yet.", line: "When you remove old videos after a run, they are listed here with the way to get them back.").card(8)
                }
                kept
                if !photos.isEmpty {
                    Heading(word: "In Photos · \(photos.count)", symbol: "photo.on.rectangle", colour: Look.green)
                    how(photosWay) { Button { app.openPhotos() } label: { SymbolLabel("Open Photos", "photo.on.rectangle") }.buttonStyle(Pill(colour: Look.green, soft: true)).fixedSize().accessibilityIdentifier("gone-open-photos") }
                    ForEach(photos) { row($0, Look.green) }
                }
                if !trash.isEmpty {
                    Heading(word: "\(trashWord) · \(trash.count)", symbol: "trash.fill", colour: Look.plum)
                    how(trashWay) {
                        #if os(macOS)
                        Button { openTrash() } label: { SymbolLabel("Open the Trash", "trash.fill") }.buttonStyle(Pill(colour: Look.plum, soft: true)).fixedSize().accessibilityIdentifier("gone-open-trash")
                        #endif
                    }
                    ForEach(trash) { row($0, Look.plum) }
                }
            } }
        }.paper().macSheet(620, 560).boxID("kept")
        .onAppear { app.refreshKept() }
        #if os(macOS)
        .alert("Remove all now?", isPresented: $asking) {
            Button("Remove", role: .destructive) { said = app.removeKept(app.keptOld) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("\(app.keptOld.count) old videos, \(Words.size(app.keptBytes)) go to the Trash.") }
        #endif
    }
    private var keptCount: Int {
        #if os(macOS)
        app.keptOld.count
        #else
        0
        #endif
    }
    /// iPhone and iPad have no Trash: a removed file lies in the Files app, under Recently Deleted.
    private var trashWord: String {
        #if os(macOS)
        "In the Trash"
        #else
        "In Files, Recently Deleted"
        #endif
    }
    private func line(_ g: Gone) -> String {
        #if os(macOS)
        After.line(g)
        #else
        g.how == .trash ? "In Recently Deleted in the Files app" : After.line(g)
        #endif
    }
    private var photosWay: String {
        #if os(macOS)
        "To get one back: in Photos, click Recently Deleted in the sidebar, choose the video and click Recover. Photos keeps it there for \(After.photosDays) days."
        #else
        "To get one back: in Photos, scroll down to Utilities, open Recently Deleted, tap the video and then Recover. Photos keeps it there for \(After.photosDays) days."
        #endif
    }
    private var trashWay: String {
        #if os(macOS)
        "To get one back: open the Trash, right-click the video and choose Put Back."
        #else
        "To get one back: in the Files app, open Browse, then Recently Deleted, hold the video and tap Recover."
        #endif
    }
    /// How to get the videos of a part back, with the button that opens the place.
    private func how<B: View>(_ words: String, @ViewBuilder _ button: () -> B) -> some View {
        HStack(spacing: 8) { Text(words).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 2); button() }.padding(.horizontal, 4)
    }
    private func row(_ g: Gone, _ c: Color) -> some View {
        let from = g.from.isEmpty || g.from == "Photos" ? "" : " · from \(g.from)"
        return HStack(spacing: 8) {
            Badge(symbol: "film", colour: c, size: 34)
            VStack(alignment: .leading, spacing: 0) {
                Text(g.name).font(.body.weight(.semibold)).lineLimit(1)
                Text("\(Words.size(g.bytes))\(from) · removed \(g.day.formatted(.dateTime.day().month(.abbreviated)))").font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                Text(line(g)).font(.caption.weight(.semibold)).foregroundStyle(g.how == .photos && !After.inPhotos(g) ? .secondary : .primary).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }.card(6).accessibilityElement(children: .combine).accessibilityIdentifier("gone-row")
    }
    #if os(macOS)
    private func openTrash() {
        guard let u = try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false), NSWorkspace.shared.open(u) else { said = "The app could not open the Trash. Click the Trash at the end of the Dock."; return }
    }
    /// Mac: old files the app keeps for 30 days before they go to the Trash. Put back, or remove now.
    @ViewBuilder private var kept: some View {
        if !app.keptOld.isEmpty {
            Heading(word: "Kept in the app · \(app.keptOld.count) · \(Words.size(app.keptBytes))", symbol: "clock.arrow.circlepath", colour: Look.brown)
            how("Old files you removed wait here for \(Trust.keepDays) days, then go to the Trash. Put back returns one to its folder.") {
                if app.keptOld.count > 1 { Button { asking = true } label: { SymbolLabel("Remove all now", "trash.fill") }.buttonStyle(Pill(colour: Look.plum, soft: true)).fixedSize().accessibilityIdentifier("kept-remove-all") }
            }
            ForEach(app.keptOld) { k in
                let days = Words.daysLeft(since: k.day), from = k.from.isEmpty ? "" : " · from \(URL(fileURLWithPath: k.from).deletingLastPathComponent().lastPathComponent)"
                HStack(spacing: 8) {
                    Badge(symbol: "film", colour: Look.brown, size: 34)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(k.name).font(.body.weight(.semibold)).lineLimit(1)
                        Text("\(Words.size(k.bytes))\(from) · to the Trash \(days == "today" ? "today" : "in " + days)").font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 2)
                    Button { said = app.putBack(k) } label: { SymbolLabel("Put back", "arrow.uturn.backward") }.buttonStyle(Pill(colour: Look.act, soft: true)).fixedSize().accessibilityIdentifier("kept-back")
                    Button { said = app.removeKept([k]) } label: { SymbolLabel("Remove now", "trash.fill") }.buttonStyle(Pill(colour: Look.plum, soft: true)).fixedSize().help("To the Trash, now").accessibilityIdentifier("kept-remove")
                }.card(6)
            }
        }
    }
    #else
    @ViewBuilder private var kept: some View { EmptyView() }
    #endif
}

// MARK: One name for a whole run (45)

struct NameRunSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let run: UUID
    @State private var name = ""
    @State private var then = NamePattern.Then.number
    var body: some View {
        let videos = app.runVideos(run), typed = name.trimmingCharacters(in: .whitespaces)
        let names = NamePattern.names(typed.isEmpty ? "Name" : typed, days: videos.map(\.date), then: then)
        let inPhotos = videos.contains { v in v.jobs.contains { j in if case .photos? = j.made { j.state == .done } else { false } } }
        VStack(spacing: 7) {
            SheetHead(title: "Name all \(videos.count)", canSave: !typed.isEmpty && !videos.isEmpty, cancel: { dismiss() }) { app.nameRun(run, typed, then); dismiss() }
            HStack(spacing: 10) { Badge(symbol: "pencil", colour: Look.blue); TextField("One name, like Summer 2026", text: $name).textFieldStyle(.plain).font(.title3.weight(.semibold)).accessibilityIdentifier("run-name-field") }.card(7)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) { Badge(symbol: "number", colour: Look.brown); Text("After the name").font(.headline) }
                HStack(spacing: 6) {
                    Button { then = .number } label: { SymbolLabel("A number", "number") }.buttonStyle(Pill(colour: Look.brown, big: true, wide: true, chosen: then == .number)).accessibilityIdentifier("run-number").accessibilityAddTraits(then == .number ? .isSelected : [])
                    Button { then = .day } label: { SymbolLabel("The day", "calendar") }.buttonStyle(Pill(colour: Look.blue, big: true, wide: true, chosen: then == .day)).accessibilityIdentifier("run-day").accessibilityAddTraits(then == .day ? .isSelected : [])
                }
                Text(then == .number ? "The oldest video is number 1. Each size keeps its word at the end." : "The day each video was made, written so that the names sort by time. Each size keeps its word at the end.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.card(7)
            if inPhotos { Text("Photos cannot rename a saved video: the app saves each one once more under its new name and removes the first copies. Photos asks once to allow that.").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4).accessibilityIdentifier("run-name-hint") }
            Heading(word: "The new names", symbol: "tag.fill", colour: Look.brown)
            Scroll { LazyVStack(spacing: 5) { ForEach(Array(zip(videos, names)), id: \.0.id) { v, n in
                HStack(spacing: 8) {
                    if let c = v.jobs[0].clips.first { Thumb(place: c.place, id: c.id) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(n).font(.body.weight(.semibold)).lineLimit(1).accessibilityIdentifier("run-new-name")
                        HStack(spacing: 4) { Text("was \(Queue.leader(v.jobs).baseName)").font(.caption).foregroundStyle(.secondary).lineLimit(1); ForEach(v.jobs) { SizeTag(c: $0.choice) } }
                    }
                    Spacer(minLength: 0)
                }.card(5)
            } } }
        }.paper().macSheet(480, 600).boxID("name-run")
    }
}

// MARK: Old and new side by side, after the run (46)

/// The old video and the finished new one, played together from the same moment.
@MainActor @Observable
final class PairModel {
    let job: Job
    let old = AVPlayer(), new = AVPlayer()
    var ready = false
    var playing = false
    var fault: String?
    var now = 0.0
    var seconds = 0.0
    var ratio: CGFloat = 16 / 9
    /// Where the new video begins in the old one (a cut video, a test minute).
    private let from: Double
    private var held: [OpenVideo] = []
    private var watch: Any?
    init(_ j: Job) {
        job = j; from = j.clips.first?.from ?? 0
        for p in [old, new] { p.automaticallyWaitsToMinimizeStalling = false; p.actionAtItemEnd = .pause }
        new.isMuted = true
    }
    func start() async {
        guard let c = job.clips.first, let made = job.made else { fault = "The new video is not there."; return }
        do {
            let b = try await Library.open(made)
            let a: OpenVideo
            do { a = try await Library.open(c.place) } catch { fault = "The old video is not there any more."; return }
            held = [a, b]
            seconds = (try? await b.asset.load(.duration).seconds) ?? 0
            if let t = try? await b.asset.loadTracks(withMediaType: .video).first, let (s, m) = try? await t.load(.naturalSize, .preferredTransform) {
                let r = CGRect(origin: .zero, size: s).applying(m); if r.height != 0 { ratio = abs(r.width / r.height) }
            }
            old.replaceCurrentItem(with: AVPlayerItem(asset: a.asset)); new.replaceCurrentItem(with: AVPlayerItem(asset: b.asset))
            seek(0)
            watch = new.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] t in
                MainActor.assumeIsolated { guard let self, self.playing else { return }; self.now = min(t.seconds, self.seconds); if t.seconds >= self.seconds - 0.08 { self.stopPlaying() } }
            }
            ready = true
        } catch { fault = (error as? LocalizedError)?.errorDescription ?? "The new video could not be opened." }
    }
    private func time(_ t: Double) -> CMTime { CMTime(seconds: t, preferredTimescale: 60000) }
    private func seek(_ t: Double) {
        old.seek(to: time(from + t), toleranceBefore: .zero, toleranceAfter: .zero); new.seek(to: time(t), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    func go(to t: Double) { stopPlaying(); now = max(0, min(t, seconds)); seek(now) }
    func play() {
        guard ready else { return }
        if playing { stopPlaying(); return }
        if now >= seconds - 0.3 { now = 0 }
        playing = true
        let a = time(from + now), b = time(now)
        Task {
            await old.seek(to: a, toleranceBefore: .zero, toleranceAfter: .zero); await new.seek(to: b, toleranceBefore: .zero, toleranceAfter: .zero)
            guard playing else { return }
            // Both start at the same tick of the clock.
            let when = CMClockGetTime(CMClockGetHostTimeClock()) + CMTime(value: 12, timescale: 100)
            old.setRate(1, time: a, atHostTime: when); new.setRate(1, time: b, atHostTime: when)
        }
    }
    func stopPlaying() { playing = false; old.pause(); new.pause() }
    func close() {
        stopPlaying()
        if let watch { new.removeTimeObserver(watch) }; watch = nil
        old.replaceCurrentItem(with: nil); new.replaceCurrentItem(with: nil); held = []
    }
}

struct PairSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var width
    @State var m: PairModel
    @State private var side = true
    @State private var line = 0.5
    @State private var zoom = 1.0
    @State private var pan = CGSize.zero
    @State private var panStart = CGSize.zero
    private var wide: Bool {
        #if os(macOS)
        true
        #else
        width == .regular
        #endif
    }
    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text(m.job.name).font(Look.title).lineLimit(1)
                Spacer(minLength: 4)
                Button { side = true } label: { SymbolLabel(wide ? "Side by side" : "Both", "rectangle.split.2x1") }.buttonStyle(Pill(colour: Look.act, chosen: side)).accessibilityIdentifier("pair-side")
                Button { side = false } label: { SymbolLabel("Slide", "rectangle.righthalf.inset.filled") }.buttonStyle(Pill(colour: Look.act, chosen: !side)).accessibilityIdentifier("pair-slide")
                Button { zoom = zoom >= 4 ? 1 : zoom * 2; if zoom == 1 { pan = .zero; panStart = .zero } } label: { SymbolLabel("\(Int(zoom * 100))%", "plus.magnifyingglass") }.buttonStyle(Pill(colour: Look.brown, soft: true)).accessibilityLabel("Zoom \(Int(zoom * 100)) per cent").accessibilityIdentifier("pair-zoom")
                if wide { done }
            }
            pictures
            HStack(spacing: 8) {
                Button { m.play() } label: { SymbolLabel(m.playing ? "Pause" : "Play", m.playing ? "pause.fill" : "play.fill") }.buttonStyle(Pill(colour: Look.act, big: true)).disabled(!m.ready).keyboardShortcut(.space, modifiers: []).accessibilityIdentifier("pair-play")
                Slider(value: Binding(get: { m.now }, set: { m.go(to: $0) }), in: 0...max(m.seconds, 0.1)).tint(Look.act).disabled(!m.ready).accessibilityIdentifier("pair-time")
                Text("\(Words.time(m.now)) of \(Words.time(m.seconds))").font(.subheadline.bold()).monospacedDigit().fixedSize()
            }
            if !wide { HStack { Spacer(); done } }
        }
        .paper().macSheet(1000, 660).boxID("pair")
        .task { await m.start() }
        .onDisappear { m.close() }
    }
    private var done: some View { Button { dismiss() } label: { SymbolLabel("Done", "checkmark") }.buttonStyle(Pill(colour: Look.act)).keyboardShortcut(.cancelAction).accessibilityIdentifier("pair-done") }
    private var pictures: some View {
        GeometryReader { g in
            ZStack {
                Color.black
                if side {
                    let up = !wide && m.ratio > 1
                    let l = up ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 3))
                    l { picture(m.old, turned).overlay(alignment: .topLeading) { oldLabel }; picture(m.new).overlay(alignment: .topTrailing) { newLabel } }
                } else {
                    picture(m.old, turned)
                    if m.ready { picture(m.new).mask(alignment: .trailing) { Rectangle().frame(width: g.size.width * (1 - line)) } }
                    oldLabel.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    newLabel.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    Rectangle().fill(.white).frame(width: 3).position(x: g.size.width * line, y: g.size.height / 2).allowsHitTesting(false)
                    Image(systemName: "arrow.left.and.right").font(.system(size: 20, weight: .bold)).foregroundStyle(.black).frame(width: 46, height: 46).background(.white, in: Circle())
                        .position(x: g.size.width * line, y: g.size.height / 2)
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("pair")).onChanged { line = min(max($0.location.x / g.size.width, 0.02), 0.98) })
                        .accessibilityElement().accessibilityIdentifier("pair-line").accessibilityLabel("Line between old and new").accessibilityValue("\(Int(line * 100)) per cent")
                        .accessibilityAdjustableAction { line = min(max(line + ($0 == .increment ? 0.1 : -0.1), 0.02), 0.98) }
                }
                if !m.ready, m.fault == nil { VStack(spacing: 6) { ProgressView().tint(.white); Text("Opening the two videos").font(.subheadline.weight(.semibold)) }.foregroundStyle(.white).padding(12).background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 12)) }
                if let f = m.fault { SymbolLabel(f, "exclamationmark.triangle.fill").font(.headline).foregroundStyle(.white).padding(12).background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 12)).accessibilityIdentifier("pair-fault") }
            }
            .coordinateSpace(.named("pair"))
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .frame(minHeight: 200)
    }
    /// The old video is shown turned the way the new one was made, so the two lie on each other.
    private var turned: Int { Edits.turns(m.job.turn ?? 0) }
    private func picture(_ p: AVPlayer, _ quarters: Int = 0) -> some View {
        Picture(player: p, quarters: quarters).scaleEffect(zoom).offset(pan).clipped().contentShape(Rectangle())
            .gesture(DragGesture().onChanged { d in guard zoom > 1 else { return }; pan = CGSize(width: panStart.width + d.translation.width, height: panStart.height + d.translation.height) }.onEnded { _ in panStart = pan })
    }
    private func label(_ s: String, _ c: Color, _ sym: String?) -> some View {
        HStack(spacing: 5) { if let sym { Image(systemName: sym) }; Text(s).lineLimit(1) }.font(.subheadline.bold()).foregroundStyle(.white).padding(.horizontal, 9).padding(.vertical, 5).background(c, in: RoundedRectangle(cornerRadius: 9)).padding(8).allowsHitTesting(false)
    }
    private var oldLabel: some View { label((["Old", Words.size(m.job.oldBytes)] + (wide ? [m.job.before].compactMap { $0 } : [])).joined(separator: " · "), .black.opacity(0.85), nil).accessibilityIdentifier("pair-old") }
    private var newLabel: some View { label(([m.job.choice.word, Words.size(m.job.newBytes)] + (wide ? [m.job.after].compactMap { $0 } : [])).joined(separator: " · "), m.job.choice.colour, m.job.choice.symbol).accessibilityIdentifier("pair-new") }
}
