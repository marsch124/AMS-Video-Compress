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
    @State private var name = ""; @State private var tags: [String] = []
    /// The list of tags is open: Escape and Return belong to it then.
    @State private var choosing = false
    var body: some View {
        VStack(spacing: 7) {
            SheetHead(title: "Name and tags", waiting: choosing, cancel: { dismiss() }) {
                save(name.trimmingCharacters(in: .whitespaces), tags); dismiss()
            }
            Scroll { VStack(spacing: 7) {
                Thumb(place: place, id: id + "·big", width: nil, height: 180, side: 1000)
                HStack(spacing: 10) { Badge(symbol: "pencil", colour: Look.blue); TextField("Name", text: $name).textFieldStyle(.seen).font(.title3.weight(.semibold)).accessibilityIdentifier("name-field") }.card(7)
                if let hint { Text(hint).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4).accessibilityIdentifier("name-hint") }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) { Badge(symbol: "tag.fill", colour: Look.brown); Text("Tags").font(.headline) }
                    Flow {
                        // The tags on this video; a click takes one off. All others are in the list.
                        ForEach(tags, id: \.self) { t in
                            Button { tags.removeAll { $0 == t } } label: { HStack(spacing: 4) { Image(systemName: "checkmark"); Text(t).lineLimit(1) } }
                                .buttonStyle(Pill(colour: [Look.blue, Look.green, Look.violet, Look.brown, Look.plum, Look.indigo][(app.knownTags.firstIndex(of: t) ?? 0) % 6], filled: true)).accessibilityIdentifier("tag-\(t)").accessibilityAddTraits(.isSelected)
                        }
                        Button { choosing = true } label: { HStack(spacing: 5) { Image(systemName: "plus"); Text("Choose tags"); Image(systemName: "chevron.down").imageScale(.small) } }
                            .buttonStyle(Pill(colour: Look.brown, soft: true)).accessibilityIdentifier("tags")
                            .searchPick(isPresented: $choosing, items: Picks.tags(known: app.knownTags, on: tags), chosen: Set(tags), several: true, tint: Look.brown,
                                        words: tagWords, key: "tags", add: addTag) { t in if tags.contains(t) { tags.removeAll { $0 == t } } else { tags.append(t) } }
                    }
                    Text(isPhoto ? "In Photos, a tag is an album." : filesLine).font(.caption).foregroundStyle(.secondary)
                }.card(7)
                HStack(spacing: 10) { Badge(symbol: "calendar", colour: Look.indigo); VStack(alignment: .leading, spacing: 0) { Text("Date, kept").font(.caption).foregroundStyle(.secondary); Text(date?.formatted(date: .long, time: .shortened) ?? "No date").font(.headline) } }.card(7)
            } }
        }.paper().macSheet(460, 600)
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
    private var tagWords: PickWords { var w = PickWords.english; w.search = "Search or type a new tag"; w.empty = "No tags yet. Type one."; return w }
    private func addTag(_ typed: String) { let t = typed.trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { return }; app.newTag(t); if let k = app.knownTags.first(where: { $0.caseInsensitiveCompare(t) == .orderedSame }), !tags.contains(k) { tags.append(k) } }
}

struct Flow: Layout {
    var gap: CGFloat = 6
    /// 0.8: each line stands in the middle, for a card whose other parts do too.
    var centred = false
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(proposal.width ?? 320, subviews).0 }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { for (s, p) in zip(subviews, place(b.width, subviews).1) { s.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) } }
    private func place(_ w: CGFloat, _ v: Subviews) -> (CGSize, [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, h: CGFloat = 0, out: [CGPoint] = [], first = 0
        // A finished line is moved to the middle as a whole.
        func centre(_ end: Int) { guard centred, end > first else { return }; let d = max(0, (w - (x - gap)) / 2); for i in first..<end { out[i].x += d } }
        for s in v { let z = s.sizeThatFits(.unspecified); if x + z.width > w, x > 0 { centre(out.count); first = out.count; x = 0; y += h + gap; h = 0 }; out.append(CGPoint(x: x, y: y)); x += z.width + gap; h = max(h, z.height) }
        centre(out.count)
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
            HStack(spacing: 10) { Badge(symbol: "pencil", colour: Look.blue); TextField("Name", text: $name).textFieldStyle(.seen).font(.title3.weight(.semibold)) }.card(7)
            HStack { Heading(word: "\(order.count) videos · \(Words.time(order.reduce(0) { $0 + app.readFacts($1).seconds }))", symbol: "arrow.triangle.merge", colour: Look.plum); ForEach(SizeChoice.allCases.filter(app.sizes.contains)) { SizeTag(c: $0) } }
            if order.contains(where: { app.turn($0) != nil || app.fast($0) != nil }) { Note(words: "A joined video is not turned and is no time-lapse: the videos go in as they are.", symbol: "arrow.triangle.merge", colour: Look.plum).accessibilityIdentifier("join-plain") }
            Scroll { VStack(spacing: 5) { ForEach(order) { v in
                HStack(spacing: 8) {
                    Thumb(place: v.place, id: v.id); VStack(alignment: .leading, spacing: 0) { Text(app.title(v)).font(.body.weight(.semibold)).lineLimit(1); Text(Words.time(app.readFacts(v).seconds)).font(.caption).foregroundStyle(.secondary) }; Spacer()
                    Image(systemName: "line.3.horizontal").font(.system(size: 20, weight: .semibold)).foregroundStyle(.secondary).frame(width: 34, height: 36).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("join")).onChanged { d in dragged = v.id; shift = d.translation.height; target = frames.first { $0.key != v.id && $0.value.contains(CGPoint(x: $0.value.midX, y: d.location.y)) }?.key }
                            .onEnded { _ in if let t = target, let a = order.firstIndex(of: v), let b = order.firstIndex(where: { $0.id == t }) { withAnimation { order.insert(order.remove(at: a), at: b) } }; dragged = nil; target = nil; shift = 0 })
                }.card(5).overlay { if target == v.id { RoundedRectangle(cornerRadius: Look.corner).strokeBorder(Look.act, lineWidth: 3) } }
                .background { GeometryReader { g in Color.clear.onChange(of: g.frame(in: .named("join")), initial: true) { _, f in frames[v.id] = f } } }
                .offset(y: dragged == v.id ? shift : 0).zIndex(dragged == v.id ? 1 : 0)
            } }.coordinateSpace(.named("join")) }
        }.paper().macSheet(500, 560)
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
                ForEach([10, 25, 100, 250, 500, 1000], id: \.self) { n in Button { mb = n; own = "" } label: { Text("\(n) MB") }.buttonStyle(Pill(colour: Look.plum, big: true, wide: true, chosen: own.isEmpty && mb == n)) }
            }
            HStack(spacing: 10) { Badge(symbol: "pencil", colour: Look.plum); TextField("Another size", text: $own).textFieldStyle(.seen).font(.title3)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                Text("MB").font(.headline) }.card(7)
            Text("No new video gets bigger than this. 25 MB fits most mail.").font(.subheadline).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }.paper().macSheet(420, 290).presentationDetents([.medium])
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
            HStack { Text(jobs[at].name).font(Look.title).lineLimit(1); SizeTag(c: jobs[at].choice, words: Words.size(jobs[at].newBytes)); Spacer()
                #if os(macOS)
                if case .file(let b, let p)? = jobs[at].made { Button { NSWorkspace.shared.activateFileViewerSelecting([Library.url(b, path: p)]) } label: { SymbolLabel("Show in Finder", "folder.fill") }.buttonStyle(Pill(colour: Look.brown, soft: true)) }
                #endif
                Button { dismiss() } label: { SymbolLabel("Done", "checkmark") }.buttonStyle(Pill(colour: Look.act)).keyboardShortcut(.cancelAction).accessibilityIdentifier("player-done") }
            PlayerView(player: player).clipShape(RoundedRectangle(cornerRadius: 12)).overlay { if let fault { Text(fault).padding().background(.black.opacity(0.8)).foregroundStyle(.white) } }
            if jobs.count > 1 { ScrollView(.horizontal) { HStack(spacing: 6) { ForEach(jobs.indices, id: \.self) { i in Button { at = i } label: { SymbolLabel(jobs[i].name, "play.fill") }.buttonStyle(Pill(colour: jobs[i].choice.colour, chosen: i == at)) } } } }
        }.paper().macSheet(860, 580)
        .task(id: at) {
            fault = nil; guard let p = jobs[at].made else { return }
            do { let v = try await Library.open(p); held = v; player.replaceCurrentItem(with: AVPlayerItem(asset: v.asset)); player.play() } catch { fault = error.localizedDescription }
        }
        .onDisappear { player.pause() }
    }
}

/// iPhone: the filters as a page. They work at once; the line under the heading says what is listed now.
struct FilterSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// A list of the filters is open: Escape belongs to it then.
    @State private var listOpen = false
    var body: some View {
        VStack(spacing: 7) {
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Filter").font(Look.title)
                    Text("\(app.shown.count) \(app.shown.count == 1 ? "video" : "videos") · \(Words.size(app.shownBytes))").font(.subheadline).foregroundStyle(.secondary).accessibilityIdentifier("filter-found")
                }
                Spacer()
                Button { dismiss() } label: { SymbolLabel("Done", "checkmark") }.buttonStyle(Pill(colour: Look.act)).keyboardShortcut(listOpen ? nil : .cancelAction).accessibilityIdentifier("filters-done")
            }
            Scroll { FilterPanel(listOpen: $listOpen) }.scrollBounceBehavior(.basedOnSize)
        }.paper().macSheet(460, 420).presentationDetents([.medium, .large])
    }
}

/// Mac: what the look through the folders leaves out, with figures, and why (0.5).
struct LeftOutSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let l = app.macLeft, libs = l.libraries.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension }
        VStack(spacing: 7) {
            DoneHead(title: "Not listed, and why", id: "left-done") { dismiss() }
            Scroll { VStack(spacing: 6) {
                if app.macLoading { Busy(words: "Still looking through this Mac. The figures are from the last look.") }
                row("ruler.fill", Look.plum, "Videos under 5 MB", l.small > 0 ? "\(l.small) \(l.small == 1 ? "video" : "videos"), \(Words.size(l.smallBytes)) together. Too little to win." : "None found.")
                row("questionmark.video.fill", Look.orange, "Kinds the Mac cannot read", l.foreign > 0 ? "\(l.foreign) \(l.foreign == 1 ? "video" : "videos") from 5 MB (AVI, MKV, WMV and the like), \(Words.size(l.foreignBytes)) together. The app cannot open them." : "AVI, MKV, WMV and the like: none found from 5 MB.")
                row("books.vertical.fill", Look.green, "Libraries of other apps", (libs.isEmpty ? "None found. " : libs.joined(separator: ", ") + ". ") + "Videos in Photos are listed through Photos itself. iMovie, Final Cut and TV keep theirs for their own work.")
                VStack(alignment: .leading, spacing: 6) {
                    face("building.columns.fill", Look.navy, "The Library folder", "Where apps keep their own files. WhatsApp on this Mac keeps the videos of your chats there, in its own folder.")
                    #if os(macOS)
                    Button { app.chooseMacFolder(at: AppModel.home.appendingPathComponent("Library/Group Containers/group.net.whatsapp.WhatsApp.shared/Message/Media", isDirectory: true)) } label: { SymbolLabel("Choose WhatsApp’s folder", "message.fill") }.buttonStyle(Pill(colour: Look.green, soft: true)).accessibilityIdentifier("left-whatsapp")
                    Text("The window opens at that folder when WhatsApp is on this Mac: click Show Videos. macOS may ask whether the app may see another app’s data.").font(.caption).foregroundStyle(.secondary)
                    #endif
                }.card(7)
                row("eye.slash.fill", Look.slate, "Hidden folders and the inside of apps", "Folders whose name begins with a dot, and what lies inside an app.")
                if !app.macUnread.isEmpty { row("hand.raised.fill", Look.brown, "Not allowed by macOS", app.macUnread.prefix(8).joined(separator: ", ") + ". Allow them in System Settings › Privacy & Security › Files & Folders.") }
                if app.macSilent > 0 { row("externaldrive.fill.badge.exclamationmark", Look.gold, "A disk gave no answer", "\(app.macSilent) \(app.macSilent == 1 ? "video" : "videos"). The app tries again at the next look.") }
                if !app.macMissing.isEmpty { row("externaldrive.badge.xmark", Look.gold, "Not connected now", app.macMissing.joined(separator: ", ") + ". Listed again when it is back.") }
                #if os(macOS)
                Button { app.chooseMacFolder() } label: { SymbolLabel("Add a folder or disk", "plus") }.buttonStyle(Pill(colour: Look.act, big: true)).accessibilityIdentifier("left-add")
                #endif
            } }
        }.paper().macSheet(500, 480).boxID("left-out")
    }
    private func face(_ s: String, _ c: Color, _ t: String, _ d: String) -> some View { HStack(alignment: .top, spacing: 10) { Badge(symbol: s, colour: c); VStack(alignment: .leading, spacing: 0) { Text(t).font(.headline); Text(d).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }; Spacer(minLength: 0) } }
    private func row(_ s: String, _ c: Color, _ t: String, _ d: String) -> some View { face(s, c, t, d).card(7) }
}

