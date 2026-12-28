import AVKit
import SwiftUI
import VideoCore

struct NameSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let place: Place, id: String, date: Date?
    /// What stands there at first.
    let begin: (name: String, tags: [String])
    let save: (String, [String]) -> Void
    init(v: VideoItem, app: AppModel) {
        place = v.place; id = v.id; date = v.date; begin = (app.title(v), app.edits[v.id]?.tags ?? [])
        save = { n, t in var e = app.edits[v.id] ?? Edit(); e.name = n.isEmpty || n == app.ownTitle(v) ? nil : n; e.tags = t; app.edits[v.id] = e }
    }
    init?(job: UUID, app: AppModel) {
        guard let g = Queue.groups(app.jobs).first(where: { $0.contains { $0.id == job } }) else { return nil }
        // After the run: the name of the size whose row was clicked, never one that failed and still has an old name.
        let j = Queue.state(g) == .done ? g.first { $0.id == job && $0.state == .done } ?? g.first { $0.state == .done } ?? g[0] : Queue.leader(g)
        guard let c = j.clips.first else { return nil }
        place = c.place; id = c.id; date = app.item(c.id)?.date; begin = (j.baseName, j.tags)
        save = { n, t in app.rename(job, n.isEmpty ? j.baseName : n, tags: t) }
        if Queue.saved(app.jobs, job, saving: []).contains(where: { if case .photos? = $0.made { true } else { false } }) {
            hint = "This video is in Photos already, and Photos cannot rename a saved video. With a new name the app saves it once more and removes the first copy. Photos asks you to allow that. A title or keyword you gave it in Photos yourself does not come along."
        }
    }
    /// What a new name means for a video that is saved already.
    private var hint: String?
    @State private var name = ""; @State private var tags: [String] = []; @State private var fresh = ""
    var body: some View {
        VStack(spacing: 7) {
            SheetHead(title: "Name and tags", cancel: { dismiss() }) {
                takeFresh()
                save(name.trimmingCharacters(in: .whitespaces), tags); dismiss()
            }
            ScrollView { VStack(spacing: 7) {
                Thumb(place: place, id: id + "·big", width: nil, height: 180, side: 1000)
                HStack(spacing: 10) { Badge(symbol: "pencil", colour: Look.blue); TextField("Name", text: $name).textFieldStyle(.plain).font(.title3.weight(.semibold)).accessibilityIdentifier("name-field") }.card(7)
                if let hint { Text(hint).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4).accessibilityIdentifier("name-hint") }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) { Badge(symbol: "tag.fill", colour: Look.brown); Text("Tags").font(.headline) }
                    Flow { ForEach(app.knownTags, id: \.self) { t in
                        let on = tags.contains(t)
                        Button { if on { tags.removeAll { $0 == t } } else { tags.append(t) } } label: { HStack(spacing: 4) { if on { Image(systemName: "checkmark") }; Text(t) } }
                            .buttonStyle(Pill(colour: [Look.blue, Look.green, Look.violet, Look.brown, Look.plum, Look.indigo][(app.knownTags.firstIndex(of: t) ?? 0) % 6], filled: on)).accessibilityIdentifier("tag-\(t)").accessibilityAddTraits(on ? .isSelected : [])
                    } }
                    HStack { TextField("New tag", text: $fresh).textFieldStyle(.roundedBorder).onSubmit(takeFresh); Button(action: takeFresh) { SymbolLabel("Add", "plus") }.buttonStyle(Pill(colour: Look.act)).disabled(fresh.trimmingCharacters(in: .whitespaces).isEmpty) }
                    Text(isPhoto ? "In Photos, a tag is an album." : filesLine).font(.caption).foregroundStyle(.secondary)
                }.card(7)
                HStack(spacing: 10) { Badge(symbol: "calendar", colour: Look.indigo); VStack(alignment: .leading, spacing: 0) { Text("Date, kept").font(.caption).foregroundStyle(.secondary); Text(date?.formatted(date: .long, time: .shortened) ?? "No date").font(.headline) } }.card(7)
            } }
        }.padding(10).background(Look.page).macSheet(460, 600)
        .onAppear { name = begin.name; tags = begin.tags }
    }
    private var isPhoto: Bool { if case .photos = place { true } else { false } }
    private var filesLine: String {
        #if os(macOS)
        "For files, a tag is a Finder tag."
        #else
        "Tags on files are kept on the Mac only."
        #endif
    }
    private func takeFresh() { let t = fresh.trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { return }; app.newTag(t); if let k = app.knownTags.first(where: { $0.caseInsensitiveCompare(t) == .orderedSame }), !tags.contains(k) { tags.append(k) }; fresh = "" }
}

struct Flow: Layout {
    var gap: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(proposal.width ?? 320, subviews).0 }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { for (s, p) in zip(subviews, place(b.width, subviews).1) { s.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) } }
    private func place(_ w: CGFloat, _ v: Subviews) -> (CGSize, [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, h: CGFloat = 0, out: [CGPoint] = []
        for s in v { let z = s.sizeThatFits(.unspecified); if x + z.width > w, x > 0 { x = 0; y += h + gap; h = 0 }; out.append(CGPoint(x: x, y: y)); x += z.width + gap; h = max(h, z.height) }
        return (CGSize(width: w, height: y + h), out)
    }
}

struct JoinSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var order: [VideoItem] = []; @State private var name = ""
    @State private var frames: [String: CGRect] = [:]; @State private var dragged: String?; @State private var shift: CGFloat = 0; @State private var target: String?
    var body: some View {
        VStack(spacing: 7) {
            SheetHead(title: "Join", save: "Add to queue", canSave: order.count > 1 && !app.sizes.isEmpty, cancel: { dismiss() }) { let n = name.trimmingCharacters(in: .whitespaces); dismiss(); app.addJoined(order, name: n.isEmpty ? "Joined" : n) }
            HStack(spacing: 10) { Badge(symbol: "pencil", colour: Look.blue); TextField("Name", text: $name).textFieldStyle(.plain).font(.title3.weight(.semibold)) }.card(7)
            HStack { Heading(word: "\(order.count) videos · \(Words.time(order.reduce(0) { $0 + app.facts($1).seconds }))", symbol: "arrow.triangle.merge", colour: Look.plum); ForEach(SizeChoice.allCases.filter(app.sizes.contains)) { SizeTag(c: $0) } }
            ScrollView { VStack(spacing: 5) { ForEach(order) { v in
                HStack(spacing: 8) {
                    Thumb(place: v.place, id: v.id); VStack(alignment: .leading, spacing: 0) { Text(app.title(v)).font(.body.weight(.semibold)).lineLimit(1); Text(Words.time(app.facts(v).seconds)).font(.caption).foregroundStyle(.secondary) }; Spacer()
                    Image(systemName: "line.3.horizontal").font(.system(size: 20, weight: .semibold)).foregroundStyle(.secondary).frame(width: 34, height: 36).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("join")).onChanged { d in dragged = v.id; shift = d.translation.height; target = frames.first { $0.key != v.id && $0.value.contains(CGPoint(x: $0.value.midX, y: d.location.y)) }?.key }
                            .onEnded { _ in if let t = target, let a = order.firstIndex(of: v), let b = order.firstIndex(where: { $0.id == t }) { withAnimation { order.insert(order.remove(at: a), at: b) } }; dragged = nil; target = nil; shift = 0 })
                }.card(5).overlay { if target == v.id { RoundedRectangle(cornerRadius: Look.corner).strokeBorder(Look.act, lineWidth: 3) } }
                .background { GeometryReader { g in Color.clear.onChange(of: g.frame(in: .named("join")), initial: true) { _, f in frames[v.id] = f } } }
                .offset(y: dragged == v.id ? shift : 0).zIndex(dragged == v.id ? 1 : 0)
            } }.coordinateSpace(.named("join")) }
        }.padding(10).background(Look.page).macSheet(500, 560)
        .onAppear { order = app.picked.sorted { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }; name = order.first.map { app.title($0) } ?? "" }
    }
}

struct LimitSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var mb = 500; @State private var own = ""
    var body: some View {
        VStack(spacing: 8) {
            SheetHead(title: "Largest size", canSave: value != nil, cancel: { dismiss() }) { if let value { app.limitMB = value }; dismiss() }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach([10, 25, 100, 250, 500, 1000], id: \.self) { n in Button { mb = n; own = "" } label: { Text("\(n) MB") }.buttonStyle(Pill(colour: Look.plum, filled: own.isEmpty && mb == n, big: true, wide: true)) }
            }
            HStack(spacing: 10) { Badge(symbol: "pencil", colour: Look.plum); TextField("Another size", text: $own).textFieldStyle(.plain).font(.title3)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                Text("MB").font(.headline) }.card(7)
            Text("No new video gets bigger than this. 25 MB fits most mail.").font(.subheadline).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }.padding(10).background(Look.page).macSheet(420, 290).presentationDetents([.medium])
        .onAppear { mb = app.limitMB; if ![10, 25, 100, 250, 500, 1000].contains(mb) { own = "\(mb)" } }
    }
    private var value: Int? { own.isEmpty ? mb : Int(own.trimmingCharacters(in: .whitespaces)).flatMap { (1...100_000).contains($0) ? $0 : nil } }
}

/// The new videos, played in the app.
/// The system's player with its buttons. On the Mac SwiftUI's own VideoPlayer must not be used: it does not load AVKit itself and ends the app (0.1, 28 Dec 2026).
#if os(macOS)
struct PlayerView: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> AVPlayerView { let v = AVPlayerView(); v.controlsStyle = .inline; v.videoGravity = .resizeAspect; v.player = player; return v }
    func updateNSView(_ v: AVPlayerView, context: Context) { if v.player !== player { v.player = player } }
    static func dismantleNSView(_ v: AVPlayerView, coordinator: ()) { v.player?.pause(); v.player = nil }
}
#else
typealias PlayerView = VideoPlayer<EmptyView>
#endif

struct PlayerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let jobs: [Job]
    @State private var at = 0; @State private var player = AVPlayer(); @State private var held: OpenVideo?; @State private var fault: String?
    var body: some View {
        VStack(spacing: 8) {
            HStack { Text(jobs[at].name).font(.title3.bold()).lineLimit(1); SizeTag(c: jobs[at].choice, words: Words.size(jobs[at].newBytes)); Spacer()
                #if os(macOS)
                if case .file(let b, let p)? = jobs[at].made { Button { NSWorkspace.shared.activateFileViewerSelecting([Library.url(b, path: p)]) } label: { SymbolLabel("Show in Finder", "folder.fill") }.buttonStyle(Pill(colour: Look.brown)) }
                #endif
                Button { dismiss() } label: { SymbolLabel("Done", "checkmark") }.buttonStyle(Pill(colour: Look.act)).keyboardShortcut(.cancelAction).accessibilityIdentifier("player-done") }
            PlayerView(player: player).clipShape(RoundedRectangle(cornerRadius: 12)).overlay { if let fault { Text(fault).padding().background(.black.opacity(0.8)).foregroundStyle(.white) } }
            if jobs.count > 1 { ScrollView(.horizontal) { HStack(spacing: 6) { ForEach(jobs.indices, id: \.self) { i in Button { at = i } label: { SymbolLabel(jobs[i].name, "play.fill") }.buttonStyle(Pill(colour: jobs[i].choice.colour, filled: i == at)) } } } }
        }.padding(10).background(Look.page).macSheet(860, 580)
        .task(id: at) {
            fault = nil; guard let p = jobs[at].made else { return }
            do { let v = try await Library.open(p); held = v; player.replaceCurrentItem(with: AVPlayerItem(asset: v.asset)); player.play() } catch { fault = error.localizedDescription }
        }
        .onDisappear { player.pause() }
    }
}
