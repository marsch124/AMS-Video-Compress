import AVFoundation
import SwiftUI
import VideoCore
import VideoEngine

/// Compare old and new, really made: a few seconds from the play line are compressed in the chosen size and both
/// play together. The ends are cut on the same page.
@MainActor @Observable
final class CompareModel {
    static let length = 6.0
    let item: VideoItem
    let old = AVPlayer(), new = AVPlayer()
    var choice: SizeChoice
    /// The size the page was opened with.
    let first: SizeChoice
    var seconds: Double
    var from: Double
    var to: Double
    /// Where the sample starts.
    var at = 0.0
    var playing = false
    var now = 0.0
    var making = false
    var part = 0.0
    var ready = false
    var fault: String?
    var strip: [CGImage] = []
    var ratio: CGFloat = 16 / 9
    private var open: OpenVideo?
    private var made: [String: URL] = [:]
    private var job: Task<Void, Never>?
    private var handle: Handle?
    private var watch: Any?
    private var end: NSObjectProtocol?
    private let room = FileManager.default.temporaryDirectory.appendingPathComponent("compare-" + UUID().uuidString)
    private let limitMB: Int
    private let facts: VideoFacts

    private let thirty: Bool
    init(_ v: VideoItem, edit: Edit?, choice: SizeChoice, limitMB: Int, thirty: Bool = false) {
        self.thirty = thirty
        item = v; self.choice = choice; first = choice; seconds = v.facts.seconds; from = edit?.from ?? 0; to = edit?.to ?? v.facts.seconds; self.limitMB = limitMB; facts = v.facts
        at = max(from, min(v.facts.seconds * 0.35, max(from, to - CompareModel.length)))
        for p in [old, new] { p.automaticallyWaitsToMinimizeStalling = false; p.actionAtItemEnd = .pause }
        new.isMuted = true
    }
    var sample: Double { max(0.5, min(CompareModel.length, seconds - at)) }

    func start() async {
        try? FileManager.default.createDirectory(at: room, withIntermediateDirectories: true)
        do {
            let v = try await Library.open(item.place) { p in Task { @MainActor in self.part = p } }
            open = v
            if let t = try await v.asset.loadTracks(withMediaType: .video).first {
                let (s, m) = try await t.load(.naturalSize, .preferredTransform); let r = CGRect(origin: .zero, size: s).applying(m)
                if r.height != 0 { ratio = abs(r.width / r.height) }
            }
            old.replaceCurrentItem(with: AVPlayerItem(asset: v.asset))
            watch = old.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 20), queue: .main) { [weak self] t in
                MainActor.assumeIsolated { guard let self, self.playing else { return }; self.now = t.seconds; if t.seconds >= self.at + self.sample - 0.06 { self.again() } }
            }
            make()
            let g = AVAssetImageGenerator(asset: v.asset); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 200, height: 200)
            g.requestedTimeToleranceBefore = .positiveInfinity; g.requestedTimeToleranceAfter = .positiveInfinity
            for i in 0..<12 { if Task.isCancelled { return }; if let c = try? await g.image(at: CMTime(seconds: seconds * (Double(i) + 0.5) / 12, preferredTimescale: 600)).image { strip.append(c) } }
        } catch { fault = error.localizedDescription }
    }
    func pick(_ c: SizeChoice) { guard c != choice else { return }; choice = c; make() }
    func go(to t: Double) { stopPlaying(); at = max(0, min(t, seconds - 0.5)); now = at; seek(old, at) }

    func make() {
        guard let open else { return }
        handle?.stop(); job?.cancel(); stopPlaying(); fault = nil; now = at; seek(old, at)
        let key = "\(choice.rawValue)-\(Int(at * 10))-\(limitMB)\(thirty ? "-30" : "")"
        if let u = made[key] { show(u); return }
        let h = Handle(); handle = h; making = true; ready = false; part = 0
        let c = choice, start = at, len = sample, asset = open.asset, thirty = thirty
        // "Under" is a limit for the whole video: the sample gets its share.
        let share = c == .under ? Double(limitMB) * len / max(to - from, len) : Double(limitMB)
        let out = room.appendingPathComponent(key + ".mov")
        job = Task {
            do {
                let p = try await Piece(asset: asset, from: start, to: start + len)
                let old = Int64(Double(facts.bytes) * len / max(facts.seconds, 0.1))
                _ = try await Compressor.make([p], choice: c, limitMB: share, oldBytes: old, out: out, handle: h, mustBeSmaller: false, thirty: thirty) { x in Task { @MainActor in if self.handle === h { self.part = x } } }
                guard !Task.isCancelled, handle === h else { return }
                made[key] = out; making = false; show(out)
            } catch {
                guard handle === h else { return }
                making = false
                if case EngineError.refused(let r) = error { fault = r.words } else if case EngineError.broken(let s) = error { fault = s } else { fault = "The sample could not be made." }
            }
        }
    }
    private func show(_ u: URL) { new.replaceCurrentItem(with: AVPlayerItem(url: u)); seek(new, 0); ready = true; making = false }
    private func seek(_ p: AVPlayer, _ t: Double) { p.seek(to: CMTime(seconds: t, preferredTimescale: 60000), toleranceBefore: .zero, toleranceAfter: .zero) }

    func play() { if playing { stopPlaying() } else { again() } }
    private func again() {
        guard ready else { return }
        playing = true
        let a = CMTime(seconds: at, preferredTimescale: 60000)
        Task {
            await old.seek(to: a, toleranceBefore: .zero, toleranceAfter: .zero); await new.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            guard playing else { return }
            // Both start at the same tick of the clock.
            let when = CMClockGetTime(CMClockGetHostTimeClock()) + CMTime(value: 12, timescale: 100)
            old.setRate(1, time: a, atHostTime: when); new.setRate(1, time: .zero, atHostTime: when)
        }
    }
    func stopPlaying() { playing = false; old.pause(); new.pause() }
    func close() {
        handle?.stop(); job?.cancel(); stopPlaying()
        if let watch { old.removeTimeObserver(watch) }; watch = nil
        old.replaceCurrentItem(with: nil); new.replaceCurrentItem(with: nil)
        try? FileManager.default.removeItem(at: room)
    }
}

#if os(macOS)
struct Picture: NSViewRepresentable {
    let player: AVPlayer
    final class V: NSView { let l = AVPlayerLayer(); override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; l.videoGravity = .resizeAspect; layer?.addSublayer(l) }; required init?(coder: NSCoder) { nil }
        override func layout() { super.layout(); CATransaction.begin(); CATransaction.setDisableActions(true); l.frame = bounds; CATransaction.commit() } }
    func makeNSView(context: Context) -> V { let v = V(); v.l.player = player; return v }
    func updateNSView(_ v: V, context: Context) {}
}
#else
struct Picture: UIViewRepresentable {
    let player: AVPlayer
    final class V: UIView { override class var layerClass: AnyClass { AVPlayerLayer.self } }
    func makeUIView(context: Context) -> V { let v = V(); (v.layer as? AVPlayerLayer)?.player = player; (v.layer as? AVPlayerLayer)?.videoGravity = .resizeAspect; return v }
    func updateUIView(_ v: V, context: Context) {}
}
#endif

struct CompareView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @State var m: CompareModel
    @State private var line = 0.5
    @State private var side = LaunchArg.has("-side")
    @State private var zoom = 1.0
    @State private var pan = CGSize.zero
    @State private var panStart = CGSize.zero

    var body: some View {
        VStack(spacing: 8) {
            head
            chips
            pictures
            HStack(spacing: 8) {
                Button { m.play() } label: { SymbolLabel(m.playing ? "Pause" : "Play", m.playing ? "pause.fill" : "play.fill") }
                    .buttonStyle(Pill(colour: Look.act, big: true)).disabled(!m.ready).keyboardShortcut(.space, modifiers: []).accessibilityIdentifier("compare-play")
                CutBar(m: m)
            }
            if !wide { hint }
            foot
        }
        .padding(10).background(Look.page).boxID("compare-screen")
        .task { await m.start() }
        .onDisappear { m.close() }
    }

    private var head: some View {
        HStack(spacing: 6) {
            Text(app.title(m.item)).font(.title3.bold()).lineLimit(1)
            Spacer(minLength: 4)
            Button { side = false } label: { SymbolLabel("Slide", "rectangle.righthalf.inset.filled") }.buttonStyle(Pill(colour: Look.act, filled: !side)).accessibilityIdentifier("compare-slide")
            Button { side = true } label: { SymbolLabel(wide ? "Side by side" : "Both", "rectangle.split.2x1") }.buttonStyle(Pill(colour: Look.act, filled: side)).accessibilityIdentifier("compare-side")
            Button { zoom = zoom >= 4 ? 1 : zoom * 2; if zoom == 1 { pan = .zero; panStart = .zero } } label: { SymbolLabel("\(Int(zoom * 100))%", "plus.magnifyingglass") }.buttonStyle(Pill(colour: Look.brown)).accessibilityLabel("Zoom \(Int(zoom * 100)) per cent").accessibilityIdentifier("compare-zoom")
        }
    }
    private var kept: VideoFacts { app.known(m.item).cut(to: m.to - m.from) }
    private func weight(_ c: SizeChoice) -> String {
        switch Rules.plan(kept, c, limitMB: Double(app.limitMB), mustBeSmaller: m.from <= 0 && m.to >= m.seconds - 0.05, thirty: app.thirty) { case .success(let p): Words.size(p.bytes); case .failure(let e): e.why == .alreadySmall ? "Small enough" : "Too long" }
    }
    private var chips: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: wide ? 5 : 3), spacing: 6) {
            ForEach(SizeChoice.allCases) { c in
                let on = m.choice == c
                Button { m.pick(c) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: c.symbol).font(.system(size: 21, weight: .semibold))
                        VStack(alignment: .leading, spacing: 0) { Text(c == .under ? "Under \(app.limitMB)" : c.word).font(.subheadline.bold()); Text(weight(c)).font(.caption.weight(.semibold)) }.lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(on ? .white : Look.ink(c.colour, scheme)).padding(.horizontal, 8).padding(.vertical, 5)
                    .background { let r = RoundedRectangle(cornerRadius: 10, style: .continuous); if on { r.fill(c.colour) } else { r.fill(Look.card); r.strokeBorder(Look.ink(c.colour, scheme), lineWidth: 2) } }
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("compare-\(c.rawValue)").accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
    @Environment(\.horizontalSizeClass) private var width
    private var wide: Bool {
        #if os(macOS)
        true
        #else
        width == .regular
        #endif
    }

    private var pictures: some View {
        GeometryReader { g in
            ZStack {
                Color.black
                if side {
                    let up = !wide && m.ratio > 1
                    let l = up ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 3))
                    l { picture(m.old).overlay(alignment: .topLeading) { oldLabel }; picture(m.new).overlay(alignment: .topTrailing) { newLabel } }
                } else {
                    picture(m.old)
                    if m.ready { picture(m.new).mask(alignment: .trailing) { Rectangle().frame(width: g.size.width * (1 - line)) } }
                    oldLabel.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    newLabel.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    Rectangle().fill(.white).frame(width: 3).position(x: g.size.width * line, y: g.size.height / 2).allowsHitTesting(false)
                    Image(systemName: "arrow.left.and.right").font(.system(size: 20, weight: .bold)).foregroundStyle(.black).frame(width: 46, height: 46).background(.white, in: Circle())
                        .position(x: g.size.width * line, y: g.size.height / 2)
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("pictures")).onChanged { line = min(max($0.location.x / g.size.width, 0.02), 0.98) })
                        .accessibilityElement().accessibilityIdentifier("compare-line").accessibilityLabel("Line between old and new").accessibilityValue("\(Int(line * 100)) per cent")
                        .accessibilityAdjustableAction { line = min(max(line + ($0 == .increment ? 0.1 : -0.1), 0.02), 0.98) }
                }
                if m.making || (!m.ready && m.fault == nil) {
                    VStack(spacing: 6) { ProgressView(value: m.part).frame(width: 180); Text("Making \(Int(m.sample.rounded())) seconds in \(m.choice.word)").font(.subheadline.weight(.semibold)) }
                        .foregroundStyle(.white).padding(12).background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
                }
                if let f = m.fault { SymbolLabel(f, "exclamationmark.triangle.fill").font(.headline).foregroundStyle(.white).padding(12).background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 12)) }
            }
            .coordinateSpace(.named("pictures"))
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .frame(minHeight: 200)
    }
    private func picture(_ p: AVPlayer) -> some View {
        Picture(player: p).scaleEffect(zoom).offset(pan).clipped().contentShape(Rectangle())
            .gesture(DragGesture().onChanged { d in guard zoom > 1 else { return }; pan = CGSize(width: panStart.width + d.translation.width, height: panStart.height + d.translation.height) }.onEnded { _ in panStart = pan })
    }
    private func label(_ s: String, _ c: Color, _ sym: String?) -> some View {
        HStack(spacing: 5) { if let sym { Image(systemName: sym) }; Text(s) }.font(.subheadline.bold()).foregroundStyle(.white).padding(.horizontal, 9).padding(.vertical, 5).background(c, in: RoundedRectangle(cornerRadius: 9)).padding(8).allowsHitTesting(false)
    }
    private var oldLabel: some View { label("Old · \(Words.size(kept.bytes))", .black.opacity(0.85), nil) }
    private var newLabel: some View { label("\(m.choice.word) · \(weight(m.choice))", m.choice.colour, m.choice.symbol) }

    private var hint: some View { Heading(word: "Drag the ends to cut", symbol: "scissors", colour: Look.indigo) }
    private var foot: some View {
        HStack(spacing: 8) {
            if wide { hint } else { Spacer(minLength: 0) }
            if m.from > 0 || m.to < m.seconds { Button { m.from = 0; m.to = m.seconds } label: { SymbolLabel("Whole", "arrow.uturn.backward") }.buttonStyle(Pill(colour: Look.indigo, filled: false)) }
            Button { app.comparing = nil } label: { SymbolLabel("Cancel", "xmark") }.buttonStyle(Pill(colour: Look.act, filled: false, big: true)).keyboardShortcut(.cancelAction).accessibilityIdentifier("compare-cancel")
            Button { use() } label: { SymbolLabel("Use \(m.choice.word)", "checkmark") }.buttonStyle(Pill(colour: Look.act, big: true)).keyboardShortcut(.defaultAction).accessibilityIdentifier("compare-use")
        }
    }
    private func use() {
        var e = app.edits[m.item.id] ?? Edit()
        e.from = m.from; e.to = m.to < m.seconds - 0.05 ? m.to : nil
        app.edits[m.item.id] = e; if !app.sizes.contains(m.choice) { app.sizes.remove(m.first); app.sizes.insert(m.choice) }; app.comparing = nil
    }
}

/// The whole video in small pictures: drag the ends to cut, tap or drag the middle to compare another place.
struct CutBar: View {
    @Bindable var m: CompareModel
    var body: some View {
        HStack(spacing: 8) {
            GeometryReader { g in
                let w = g.size.width - 28, x = { (t: Double) in 14 + w * t / max(m.seconds, 0.1) }
                ZStack(alignment: .leading) {
                    HStack(spacing: 0) { ForEach(m.strip.indices, id: \.self) { i in Color.clear.overlay { Image(decorative: m.strip[i], scale: 1).resizable().scaledToFill() }.clipped() } }
                        .frame(width: w, height: 40).background(.gray.opacity(0.3)).padding(.leading, 14).allowsHitTesting(false)
                    Color.black.opacity(0.55).frame(width: max(0, x(m.from) - 14), height: 40).offset(x: 14).allowsHitTesting(false)
                    Color.black.opacity(0.55).frame(width: max(0, 14 + w - x(m.to)), height: 40).offset(x: x(m.to)).allowsHitTesting(false)
                    Color.clear.contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { m.go(to: time($0.location.x, w)) }.onEnded { _ in m.make() })
                    RoundedRectangle(cornerRadius: 8).strokeBorder(Look.indigo, lineWidth: 4).frame(width: max(28, x(m.to) - x(m.from) + 28), height: 48).offset(x: x(m.from) - 14).allowsHitTesting(false)
                    Rectangle().fill(.white).frame(width: 3, height: 44).shadow(radius: 1).offset(x: x(m.playing ? m.now : m.at) - 1.5).allowsHitTesting(false)
                    end(x(m.from) - 14, "Start") { m.from = max(0, min(time($0, w), m.to - 1)) }
                    end(x(m.to), "End") { m.to = min(m.seconds, max(time($0, w), m.from + 1)) }
                }.coordinateSpace(.named("cut"))
            }.frame(height: 48)
            VStack(alignment: .trailing, spacing: 0) { Text(Words.time(m.to - m.from)).font(.subheadline.bold()); Text("of \(Words.time(m.seconds))").font(.caption).foregroundStyle(.secondary) }.monospacedDigit().accessibilityIdentifier("cut-length")
        }
    }
    private func time(_ x: CGFloat, _ w: CGFloat) -> Double { Double((x - 14) / max(w, 1)) * m.seconds }
    private func end(_ x: CGFloat, _ name: String, _ move: @escaping (CGFloat) -> Void) -> some View {
        RoundedRectangle(cornerRadius: 5).fill(Look.indigo).frame(width: 14, height: 48).overlay { Capsule().fill(.white).frame(width: 3, height: 18) }
            .contentShape(Rectangle().inset(by: -8)).offset(x: x)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("cut")).onChanged { move($0.location.x) })
            .accessibilityElement().accessibilityLabel(name).accessibilityIdentifier("cut-\(name.lowercased())")
    }
}
