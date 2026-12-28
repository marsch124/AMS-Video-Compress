import SwiftUI
import UniformTypeIdentifiers
import VideoCore

// MARK: Choosing videos

struct VideosPane: View {
    @Environment(AppModel.self) private var app
    @State private var picking = false
    var body: some View {
        @Bindable var app = app
        VStack(spacing: 6) {
            if app.totals.videos > 0 { Hero(symbol: "externaldrive.fill", big: "\(Words.size(app.totals.bytes)) saved", small: app.totals.videos == 1 ? "in 1 video so far" : "in \(app.totals.videos) videos so far") }
            // They sort what is listed: with nothing listed they would do nothing.
            if !app.all.isEmpty {
                HStack(spacing: 6) {
                    Button { app.filter = .biggest } label: { SymbolLabel("Biggest", "chart.bar.fill") }.buttonStyle(Pill(colour: Look.violet, filled: app.filter == .biggest, wide: true)).accessibilityIdentifier("filter-biggest")
                    Button { app.filter = .oldAndBig } label: { SymbolLabel("Old and big", "calendar.badge.clock") }.buttonStyle(Pill(colour: Look.brown, filled: app.filter == .oldAndBig, wide: true)).accessibilityIdentifier("filter-old")
                }
            }
            sources
            ScrollView {
                LazyVStack(spacing: 5) {
                    if app.loading { HStack { ProgressView().controlSize(.small); Text("Reading your videos · \(app.photoItems.count)").font(.subheadline) }.padding(4) }
                    if app.macLoading, app.macFirst { HStack { ProgressView().controlSize(.small); Text(app.macItems.isEmpty ? "Looking through this Mac" : "Looking through this Mac · \(app.macItems.count)").font(.subheadline) }.padding(4) }
                    ForEach(app.shown) { v in VideoRow(v: v) }
                    if app.shown.isEmpty, !app.all.isEmpty, !app.loading, !app.macLoading { Text("No video is older than a year and over 500 MB.").font(.subheadline).foregroundStyle(.secondary).padding() }
                }
            }.boxID("video-list")
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.movie, .folder], allowsMultipleSelection: true) { r in if case .success(let u) = r { Task { await app.add(files: u) } } }
        .onReceive(NotificationCenter.default.publisher(for: .pickFiles)) { _ in picking = true }
    }
    @ViewBuilder private var sources: some View {
        VStack(spacing: 6) {
            switch app.photoAccess {
            case .notDetermined:
                Button { Task { await app.askForPhotos() } } label: { SymbolLabel("Show my videos from Photos", "photo.on.rectangle") }.buttonStyle(Pill(colour: Look.green, big: true, wide: true)).accessibilityIdentifier("allow-photos")
            case .denied, .restricted: Text("Photos is switched off for this app. Switch it on in Settings › Privacy › Photos.").font(.subheadline).card(8)
            case .limited: Text("Only the videos you allowed are shown. Settings › Privacy › Photos shows them all.").font(.subheadline).card(8)
            default: EmptyView()
            }
            #if os(macOS)
            if app.macFolders.isEmpty {
                Button { app.chooseMacFolder() } label: { SymbolLabel("Show the videos on this Mac", "macbook") }.buttonStyle(Pill(colour: Look.brown, big: true, wide: true)).accessibilityIdentifier("allow-mac")
            }
            if !app.macMissing.isEmpty { Text("Not there now: \(app.macMissing.joined(separator: ", ")). Its videos are listed again when it is back.").font(.subheadline).card(8) }
            if !app.macUnread.isEmpty {
                Text("Not allowed to look into: \(app.macUnread.prefix(4).joined(separator: ", ")). System Settings › Privacy & Security › Files & Folders.").font(.subheadline).card(8)
            } else if !app.macFolders.isEmpty, app.macMissing.isEmpty, app.all.isEmpty, !app.macLoading, !app.loading { Text("No videos over 5 MB found.").font(.subheadline).foregroundStyle(.secondary).padding() }
            if app.macSilent > 0 { Text("\(app.macSilent) \(app.macSilent == 1 ? "video" : "videos") left out: the disk gave no answer. The app tries again later.").font(.subheadline).card(8) }
            if app.all.isEmpty { Text("Or drop videos and folders on this window.").font(.subheadline).foregroundStyle(.secondary) }
            #endif
        }
    }
}
extension Notification.Name { static let pickFiles = Notification.Name("pickFiles") }

struct VideoRow: View {
    @Environment(AppModel.self) private var app
    let v: VideoItem
    var body: some View {
        HStack(spacing: 4) {
            row
            if v.place.isCopy { Button { app.dropCopy(v) } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 22)).foregroundStyle(Look.plum) }.buttonStyle(.plain).accessibilityLabel("Take out of the list").help("Take out of the list").accessibilityIdentifier("drop-copy") }
        }
    }
    /// Where it lives, then the day and the length.
    private var facts: String {
        var s: [String] = []
        if v.place.isCopy { s.append("Shared") }
        #if os(macOS)
        if case .file(_, let p) = v.place, !v.place.isCopy { s.append(URL(fileURLWithPath: p).deletingLastPathComponent().lastPathComponent) } else if case .photos = v.place { s.append("Photos") }
        #endif
        if let d = v.date { s.append(d.formatted(.dateTime.day().month(.abbreviated).year())) }
        if v.facts.seconds > 0 { s.append(Words.time(v.facts.seconds)) }
        return s.joined(separator: " · ")
    }
    private var row: some View {
        let on = app.selected.contains(v.id)
        return Button { app.toggle(v) } label: {
            HStack(spacing: 8) {
                Thumb(place: v.place, id: v.id)
                VStack(alignment: .leading, spacing: 0) {
                    Text(app.title(v)).font(.body.weight(.semibold)).lineLimit(1)
                    Text(facts).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 2)
                if let s = v.special { Text(s).font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                Text(Words.size(v.facts.bytes)).font(.callout.bold()).monospacedDigit().fixedSize()
                if v.special == nil { Tick(on: on) } else { Image(systemName: v.special == Library.cloudWord ? "icloud.and.arrow.down" : "lock.fill").foregroundStyle(.secondary).frame(width: 25) }
            }.card(5).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier("video-\(v.title)").accessibilityAddTraits(on ? .isSelected : [])
        .task { await app.nameByPlace(v) }
    }
}

// MARK: The sizes

struct SizesPane: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        @Bindable var app = app
        VStack(spacing: 6) {
            if app.picked.isEmpty {
                VStack(spacing: 8) { Image(systemName: "hand.tap.fill").font(.system(size: 38)).foregroundStyle(Look.violet); Text("Tick the videos to make smaller.").font(.headline) }.frame(maxWidth: .infinity, minHeight: 110).card(8)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) { ForEach(app.picked) { v in
                        let on = app.focus == v.id
                        Button { app.focus = v.id } label: {
                            VStack(spacing: 1) { Thumb(place: v.place, id: v.id, width: 92, height: 54); Text(app.title(v)).font(.caption.weight(.semibold)).lineLimit(1).frame(width: 92) }
                                .padding(3).background(on ? Look.card : .clear, in: RoundedRectangle(cornerRadius: 11)).overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(on ? Look.act : .clear, lineWidth: 3) }
                        }.buttonStyle(.plain).accessibilityIdentifier("strip-\(v.title)")
                    } }
                }
                HStack(spacing: 5) {
                    tool("Compare", "rectangle.split.2x1.fill", Look.act) { app.comparing = app.focus }
                    tool("Cut", "scissors", Look.indigo) { app.comparing = app.focus }
                    tool("Name", "tag.fill", Look.brown) { if let f = app.focus { app.sheet = .name(f) } }
                    if app.picked.count > 1 { tool("Join", "arrow.triangle.merge", Look.plum) { app.sheet = .join } }
                    Spacer(minLength: 0)
                }
            }
            ScrollView { VStack(spacing: 5) { ForEach(SizeChoice.allCases) { SizeCard(c: $0) } } }.scrollBounceBehavior(.basedOnSize)
            if !app.picked.isEmpty {
                (Text(Words.size(app.oldTotal)) + Text(" becomes ").foregroundStyle(.secondary) + Text(app.newTotal > 0 ? "about \(Words.size(app.newTotal))" : "…").bold()).font(.body).accessibilityIdentifier("sum")
            }
            Button { app.addToQueue() } label: { SymbolLabel("Add to queue", "plus") }.buttonStyle(Pill(colour: Look.act, big: true, wide: true)).disabled(!app.canAdd).accessibilityIdentifier("add-to-queue")
        }
    }
    private func tool(_ w: String, _ s: String, _ c: Color, _ go: @escaping () -> Void) -> some View { Button(action: go) { SymbolLabel(w, s) }.buttonStyle(Pill(colour: c)).accessibilityIdentifier("tool-\(w.lowercased())") }
}

struct SizeCard: View {
    @Environment(AppModel.self) private var app
    let c: SizeChoice
    var body: some View {
        let on = app.sizes.contains(c)
        HStack(spacing: 8) {
            Button { app.toggle(c) } label: {
                HStack(spacing: 10) {
                    Image(systemName: c.symbol).font(.system(size: 28, weight: .semibold)).frame(width: 40)
                    VStack(alignment: .leading, spacing: 0) { Text(c == .under ? "Under \(app.limitMB) MB" : c.word).font(.title3.bold()); Text(c.line).font(.caption.weight(.medium)) }.lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 2)
                    if !app.picked.isEmpty, c != .under { Text(words).font(.title3.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7) }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("size-\(c.rawValue)").accessibilityAddTraits(on ? .isSelected : [])
            if c == .under { Button { app.sheet = .limit } label: { SymbolLabel("Change", "pencil").font(.subheadline.bold()).foregroundStyle(c.colour).padding(.horizontal, 7).padding(.vertical, 4).background(.white, in: RoundedRectangle(cornerRadius: 7)) }.buttonStyle(.plain).accessibilityIdentifier("limit-change") }
            Button { app.toggle(c) } label: { Tick(on: on, onColour: true, colour: c.colour) }.buttonStyle(.plain).accessibilityHidden(true)
        }
        .foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 7).background(c.colour, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
    private var words: String { let t = app.total(c); return t > 0 ? Words.size(t) : "Small enough" }
}

// MARK: The queue

struct QueuePane: View {
    @Environment(AppModel.self) private var app
    @State private var frames: [UUID: CGRect] = [:]
    @State private var dragged: UUID?
    @State private var shift: CGFloat = 0
    @State private var target: UUID?
    var body: some View {
        ScrollView {
            VStack(spacing: 5) {
                if let j = app.running { Heading(word: app.paused ? "Paused" : "Running", symbol: app.paused ? "pause.fill" : "play.fill", colour: Look.act); runningCard(j) }
                else if app.paused || app.idle, !app.waiting.isEmpty { Button { app.resume() } label: { SymbolLabel("Go on", "play.fill") }.buttonStyle(Pill(colour: Look.act, big: true, wide: true)) }
                if !app.waiting.isEmpty { Heading(word: "Waiting · \(app.waiting.count)", symbol: "clock.fill", colour: Look.brown) }
                ForEach(app.waiting) { row($0) }
                let over = app.jobs.filter { [.done, .failed, .skipped].contains($0.state) }
                if !over.isEmpty { Heading(word: "Done", symbol: "checkmark.circle.fill", colour: Look.indigo); ForEach(over) { DoneRow(j: $0) } }
                if app.jobs.isEmpty { VStack(spacing: 8) { Image(systemName: "list.bullet").font(.system(size: 38)).foregroundStyle(Look.act); Text("Nothing is waiting.").font(.headline) }.frame(maxWidth: .infinity, minHeight: 110).card(8) }
            }.coordinateSpace(.named("queue"))
        }.boxID("queue")
    }
    private func runningCard(_ j: Job) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) { JobFace(j: j); Text("\(Int(app.progress * 100))%").font(.title3.bold()).monospacedDigit().accessibilityIdentifier("running-part") }
            ProgressView(value: app.fetching ?? app.progress).tint(Look.act)
            HStack(spacing: 6) {
                if app.fetching != nil { Text("Fetching from iCloud").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Button { app.paused ? app.resume() : app.pause() } label: { SymbolLabel(app.paused ? "Go on" : "Pause", app.paused ? "play.fill" : "pause.fill") }.buttonStyle(Pill(colour: Look.act)).accessibilityIdentifier("queue-pause")
                Button { app.stop() } label: { SymbolLabel("Stop", "stop.fill") }.buttonStyle(Pill(colour: Look.plum)).accessibilityIdentifier("queue-stop")
            }
        }.card(7).boxID("queue-running")
    }
    private func row(_ j: Job) -> some View {
        HStack(spacing: 8) {
            JobFace(j: j)
            Button { app.remove(j) } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 22)).foregroundStyle(Look.plum) }.buttonStyle(.plain).accessibilityLabel("Take out of the queue").accessibilityIdentifier("queue-remove")
            Image(systemName: "line.3.horizontal").font(.system(size: 20, weight: .semibold)).foregroundStyle(.secondary).frame(width: 30, height: 36).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("queue"))
                    .onChanged { d in dragged = j.id; shift = d.translation.height; target = frames.first { $0.key != j.id && $0.value.contains(CGPoint(x: $0.value.midX, y: d.location.y)) }?.key }
                    .onEnded { _ in if let t = target { withAnimation { app.move(j.id, onto: t) } }; dragged = nil; target = nil; shift = 0 })
                .accessibilityLabel("Move \(j.name)")
        }
        .card(5).overlay { if target == j.id { RoundedRectangle(cornerRadius: Look.corner).strokeBorder(Look.act, lineWidth: 3) } }
        .background { GeometryReader { g in Color.clear.onChange(of: g.frame(in: .named("queue")), initial: true) { _, f in frames[j.id] = f } } }
        .offset(y: dragged == j.id ? shift : 0).zIndex(dragged == j.id ? 1 : 0).boxID("queue-row")
        .onDisappear { frames[j.id] = nil }
    }
}
struct JobFace: View {
    let j: Job
    var body: some View {
        if let c = j.clips.first { Thumb(place: c.place, id: c.id) }
        VStack(alignment: .leading, spacing: 2) {
            Text(j.name).font(.body.weight(.semibold)).lineLimit(1)
            HStack(spacing: 5) { SizeTag(c: j.choice); Text("\(Words.size(j.oldBytes)) → \(Words.size(j.state == .done ? j.newBytes : j.planBytes))").font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8) }
        }
        Spacer(minLength: 0)
    }
}
struct DoneRow: View {
    let j: Job
    var body: some View {
        HStack(spacing: 8) {
            JobFace(j: j)
            if j.state == .done { if !j.note.isEmpty { Text(j.note).font(.caption.weight(.semibold)).foregroundStyle(.secondary) }; Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(Look.indigo).accessibilityLabel("Done") }
            else { Text(j.note).font(.caption.weight(.semibold)).foregroundStyle(j.state == .failed ? Look.alarm : .secondary).multilineTextAlignment(.trailing).frame(maxWidth: 130, alignment: .trailing) }
        }.card(5)
    }
}

// MARK: The two questions

struct AfterRun: View {
    @Environment(AppModel.self) private var app
    @State private var off: Set<Place> = []
    @State private var busy = false
    let run: [Job]
    var body: some View {
        let done = run.filter { $0.state == .done }, places = Queue.removable(run, all: app.jobs)
        let stage = run.map(\.asked).min() ?? 0
        VStack(spacing: 8) {
            Hero(symbol: done.isEmpty ? "exclamationmark.circle.fill" : "checkmark.circle.fill", big: done.isEmpty ? "No new videos" : "\(done.count) new \(done.count == 1 ? "video" : "videos")", small: done.isEmpty ? "Nothing was changed" : "\(Words.size(done.reduce(0) { $0 + $1.newBytes })) in all")
            ScrollView { VStack(spacing: 5) {
                if stage == 0 || places.isEmpty { ForEach(run) { DoneRow(j: $0) } } else { ForEach(places, id: \.self) { old($0) } }
            } }.frame(height: min(330, CGFloat(stage == 0 || places.isEmpty ? run.count : places.count) * 61)).scrollBounceBehavior(.basedOnSize)
            if done.isEmpty || (stage >= 1 && places.isEmpty) {
                if run.flatMap(\.clips).contains(where: { $0.place.isCopy }) { Text("The old video stays in the app you shared it from.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                Button { app.answered(run, 2) } label: { SymbolLabel("Done", "checkmark") }.buttonStyle(Pill(colour: Look.act, big: true, wide: true)).accessibilityIdentifier("after-close")
            } else if stage == 0 {
                Text(done.count == 1 ? "Show the new video?" : "Show the new videos?").font(.title2.bold()).accessibilityIdentifier("question-show")
                HStack(spacing: 8) {
                    Button { app.answered(run, 1) } label: { SymbolLabel("Not now", "arrow.right") }.buttonStyle(Pill(colour: Look.indigo, big: true, wide: true)).accessibilityIdentifier("show-no")
                    Button { app.answered(run, 1); app.sheet = .player(done) } label: { SymbolLabel("Show", "play.fill") }.buttonStyle(Pill(colour: Look.act, big: true, wide: true)).accessibilityIdentifier("show-yes")
                }
            } else {
                let chosen = places.filter { !off.contains($0) }
                Text(chosen.count == 1 ? "Remove the old video?" : "Remove \(chosen.count) old videos?").font(.title2.bold()).accessibilityIdentifier("question-remove")
                Text(where_(chosen)).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                HStack(spacing: 8) {
                    Button { app.answered(run, 2) } label: { SymbolLabel("Keep old", "archivebox.fill") }.buttonStyle(Pill(colour: Look.act, big: true, wide: true)).accessibilityIdentifier("remove-no")
                    Button { busy = true; Task { await app.removeOld(run, chosen); busy = false } } label: { SymbolLabel("Remove \(chosen.count)", "trash.fill") }.buttonStyle(Pill(colour: Look.plum, big: true, wide: true)).disabled(chosen.isEmpty || busy).accessibilityIdentifier("remove-yes")
                }
            }
        }
        .padding(12).frame(maxWidth: 460).background(Look.page, in: RoundedRectangle(cornerRadius: 22, style: .continuous)).compositingGroup().shadow(color: .black.opacity(0.35), radius: 24).padding(10).boxID("after-run")
        // A cut video: what was cut away lives only in the old one, so it is not ticked by itself.
        // Likewise videos joined from HDR: their full colours are only in the old ones.
        .onAppear { off = Set(run.flatMap { j in j.clips.filter { $0.from > 0 || $0.to != nil || j.onlyOld != nil } }.map(\.place)) }
    }
    private func where_(_ p: [Place]) -> String {
        let photos = p.contains { if case .photos = $0 { true } else { false } }, files = p.contains { if case .file = $0 { true } else { false } }
        var s: [String] = []
        if photos { s.append("Photos asks once more, and keeps them 30 days in Recently Deleted.") }
        if files { s.append("Files go to the Trash.") }
        return s.joined(separator: " ")
    }
    private func old(_ p: Place) -> some View {
        let clip = run.flatMap(\.clips).first { $0.place == p }, cut = run.flatMap(\.clips).contains { $0.place == p && ($0.from > 0 || $0.to != nil) }, only = run.first { $0.onlyOld != nil && $0.clips.contains { $0.place == p } }?.onlyOld
        return Button { if off.contains(p) { off.remove(p) } else { off.insert(p) } } label: {
            HStack(spacing: 8) {
                Thumb(place: p, id: clip?.id ?? "")
                VStack(alignment: .leading, spacing: 0) {
                    Text(app.all.first { $0.place == p }.map { app.title($0) } ?? run.first { $0.clips.contains { $0.place == p } }?.name ?? "").font(.body.weight(.semibold)).lineLimit(1)
                    if cut || only != nil { Text(cut ? "Cut: the ends are only in the old one" : only ?? "").font(.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 2); Text(Words.size(app.all.first { $0.place == p }?.facts.bytes ?? Library.bytes(p))).font(.callout.bold()); Tick(on: !off.contains(p))
            }.card(5).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("old-row")
    }
}
