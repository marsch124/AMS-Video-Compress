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
    /// 0.8: quarter turns to the right and the speed of a time-lapse, as they are set on this page; taken over by "Use".
    var turn: Int
    var fast: Int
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
        turn = Edits.turns(edit?.turn ?? 0); fast = max(1, edit?.fast ?? 1)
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

// 0.8: `quarters` shows the picture turned to the right, the way the new video will lie.
#if os(macOS)
struct Picture: NSViewRepresentable {
    let player: AVPlayer
    var quarters = 0
    final class V: NSView {
        let l = AVPlayerLayer()
        var quarters = 0 { didSet { needsLayout = true } }
        override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; l.videoGravity = .resizeAspect; layer?.addSublayer(l) }
        required init?(coder: NSCoder) { nil }
        override func layout() {
            super.layout(); CATransaction.begin(); CATransaction.setDisableActions(true)
            let odd = quarters % 2 == 1
            l.bounds = CGRect(x: 0, y: 0, width: odd ? bounds.height : bounds.width, height: odd ? bounds.width : bounds.height)
            l.position = CGPoint(x: bounds.midX, y: bounds.midY)
            // (The Mac counts angles the other way round.)
            l.setAffineTransform(CGAffineTransform(rotationAngle: -CGFloat(quarters) * .pi / 2))
            CATransaction.commit()
        }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.l.player = player; v.quarters = quarters; return v }
    func updateNSView(_ v: V, context: Context) { if v.quarters != quarters { v.quarters = quarters } }
}
#else
struct Picture: UIViewRepresentable {
    let player: AVPlayer
    var quarters = 0
    final class V: UIView {
        let l = AVPlayerLayer()
        var quarters = 0 { didSet { setNeedsLayout() } }
        override init(frame: CGRect) { super.init(frame: frame); l.videoGravity = .resizeAspect; layer.addSublayer(l) }
        required init?(coder: NSCoder) { nil }
        override func layoutSubviews() {
            super.layoutSubviews(); CATransaction.begin(); CATransaction.setDisableActions(true)
            let odd = quarters % 2 == 1
            l.bounds = CGRect(x: 0, y: 0, width: odd ? bounds.height : bounds.width, height: odd ? bounds.width : bounds.height)
            l.position = CGPoint(x: bounds.midX, y: bounds.midY)
            l.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(quarters) * .pi / 2))
            CATransaction.commit()
        }
    }
    func makeUIView(context: Context) -> V { let v = V(); v.l.player = player; v.quarters = quarters; return v }
    func updateUIView(_ v: V, context: Context) { if v.quarters != quarters { v.quarters = quarters } }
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
                Button { m.play() } label: { SymbolLabel(m.playing ? "Pause" : "Play", m.playing ? "pause.fill" : "play.fill", key: "compare-play") }
                    .buttonStyle(Pill(colour: Look.act, big: true, soft: true)).disabled(!m.ready).keyboardShortcut(.space, modifiers: []).accessibilityIdentifier("compare-play")
                CutBar(m: m)
            }
            // 0.8: turn, time-lapse, and the picture the play line stands on as a photo.
            Flow(gap: 5) { edits }.frame(maxWidth: .infinity, alignment: .leading)
            if m.fast > 1 { Text("The sample plays at normal speed. The finished video runs \(m.fast) times as fast, \(Words.time((m.to - m.from) / Double(m.fast))) long, without sound.").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("compare-fast-note") }
            if let s = app.stillSaved { HStack(spacing: 4) { Image(systemName: "checkmark.circle.fill").imageScale(.large); Text(s).lineLimit(1) }.font(.subheadline.weight(.semibold)).foregroundStyle(Look.ink(Look.green, scheme)).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine).accessibilityIdentifier("still-saved") }
            if !wide { hint }
            foot
        }
        .paper().boxID("compare-screen")
        .task { await m.start() }
        .onAppear { app.stillSaved = nil }
        .onDisappear { m.close() }
    }
    @ViewBuilder private var edits: some View {
        Button { m.turn = Edits.turns(m.turn + 1) } label: { SymbolLabel(m.turn == 0 ? "Turn" : Edits.turnWord(m.turn).firstBig, "rotate.right.fill") }
            .buttonStyle(Pill(colour: Look.blue, soft: true, chosen: m.turn == 0 ? nil : true)).help("Turns the picture a quarter to the right with each press").accessibilityIdentifier("compare-turn").accessibilityAddTraits(m.turn == 0 ? [] : .isSelected)
        let speeds = Edits.speeds(for: m.to - m.from)
        if !speeds.isEmpty || m.fast > 1 {
            Menu {
                if m.fast > 1 { Button("Normal speed") { m.fast = 1 } }
                ForEach(speeds, id: \.self) { s in Button("\(s)× as fast · \(Words.time((m.to - m.from) / Double(s)))") { m.fast = s } }
            } label: { HStack(spacing: 5) { Image(systemName: "timelapse").imageScale(.large).frame(height: 16); Text(m.fast > 1 ? Edits.fastWord(m.fast) : "Time-lapse"); Image(systemName: "chevron.down").imageScale(.small) } }
            .menuStyle(.button).buttonStyle(Pill(colour: Look.violet, soft: true, chosen: m.fast == 1 ? nil : true)).menuIndicator(.hidden).fixedSize().help("The video runs 2, 4 or 8 times as fast, without sound").accessibilityIdentifier("compare-fast")
        }
        Button { let at = m.playing ? m.now : m.at; Task { await app.saveStill(m.item, at: at, turn: m.turn) } } label: { SymbolLabel(app.stillBusy ? "Saving…" : "Save still picture", "camera.fill") }
            .buttonStyle(Pill(colour: Look.green, soft: true)).disabled(app.stillBusy).help("Saves the picture the play line stands on as a photo").accessibilityIdentifier("compare-still")
    }

    private var head: some View {
        // (On a narrow iPhone the name gets its own line: it is not cut for the buttons.)
        let l = wide ? AnyLayout(HStackLayout(spacing: 6)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
        return l {
            Text(app.title(m.item)).font(Look.title).lineLimit(1)
            if wide { Spacer(minLength: 4) }
            modes
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private var modes: some View {
        HStack(spacing: 6) {
            Button { side = false } label: { SymbolLabel("Slide", "rectangle.righthalf.inset.filled") }.buttonStyle(Pill(colour: Look.act, chosen: !side)).accessibilityIdentifier("compare-slide")
            Button { side = true } label: { SymbolLabel(wide ? "Side by side" : "Both", "rectangle.split.2x1") }.buttonStyle(Pill(colour: Look.act, chosen: side)).accessibilityIdentifier("compare-side")
            Button { zoom = zoom >= 4 ? 1 : zoom * 2; if zoom == 1 { pan = .zero; panStart = .zero } } label: { SymbolLabel("\(Int(zoom * 100))%", "plus.magnifyingglass") }.buttonStyle(Pill(colour: Look.brown, soft: true)).accessibilityLabel("Zoom \(Int(zoom * 100)) per cent").accessibilityIdentifier("compare-zoom")
        }
    }
    private var kept: VideoFacts { app.known(m.item).cut(to: m.to - m.from).fast(m.fast > 1 ? m.fast : nil) }
    /// The whole video as it is: only then must the new one be smaller to be worth making.
    private var untouched: Bool { m.from <= 0 && m.to >= m.seconds - 0.05 && m.turn == 0 && m.fast == 1 }
    private func weight(_ c: SizeChoice) -> String {
        switch Rules.plan(kept, c, limitMB: Double(app.limitMB), mustBeSmaller: untouched, thirty: app.thirty) { case .success(let p): Words.size(p.bytes); case .failure(let e): e.why == .alreadySmall ? "Small enough" : "Too long" }
    }
    private var chips: some View {
        // As wide as their words; they wrap.
        Flow(gap: 5) {
            ForEach(SizeChoice.allCases) { c in
                let on = m.choice == c
                Button { m.pick(c) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: c.symbol).font(.system(size: 21, weight: .semibold))
                        VStack(alignment: .leading, spacing: 0) { Text(c == .under ? "Under \(app.limitMB)" : c.word).font(.subheadline.bold()); Text(weight(c)).font(.caption.weight(.semibold)).monospacedDigit() }.lineLimit(1).fixedSize()
                    }
                    .foregroundStyle(Look.ink(c.colour, scheme)).padding(.horizontal, 8).padding(.vertical, 4)
                    // (Chosen: a wash and a line in its colour, as on the size cards.)
                    .background { let r = RoundedRectangle(cornerRadius: 10, style: .continuous); if on { r.fill(Look.card); r.fill(c.colour.opacity(scheme == .dark ? 0.36 : 0.18)); r.strokeBorder(Look.ink(c.colour, scheme), lineWidth: 1.5) } else { r.fill(Look.card); r.strokeBorder(Look.line, lineWidth: 1) } }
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
                    let up = !wide && (m.turn % 2 == 1 ? 1 / m.ratio : m.ratio) > 1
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
        Picture(player: p, quarters: m.turn).scaleEffect(zoom).offset(pan).clipped().contentShape(Rectangle())
            .gesture(DragGesture().onChanged { d in guard zoom > 1 else { return }; pan = CGSize(width: panStart.width + d.translation.width, height: panStart.height + d.translation.height) }.onEnded { _ in panStart = pan })
    }
    private func label(_ s: String, _ c: Color, _ sym: String?) -> some View {
        HStack(spacing: 5) { if let sym { Image(systemName: sym) }; Text(s) }.font(.subheadline.bold()).foregroundStyle(.white).padding(.horizontal, 9).padding(.vertical, 5).background(c, in: RoundedRectangle(cornerRadius: 9)).padding(8).allowsHitTesting(false)
    }
    private var oldLabel: some View { label("Old · \(Words.size(kept.bytes))", .black.opacity(0.85), nil) }
    private var newLabel: some View { label("\(m.choice.word) · \(weight(m.choice))", m.choice.colour, m.choice.symbol) }

    /// A hint, not a heading: quiet, in the text type.
    private var hint: some View { HStack(spacing: 5) { Image(systemName: "scissors"); Text("Drag the ends to cut") }.font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4) }
    private var foot: some View {
        HStack(spacing: 8) {
            if wide { hint } else { Spacer(minLength: 0) }
            if m.from > 0 || m.to < m.seconds { Button { m.from = 0; m.to = m.seconds } label: { SymbolLabel("Whole", "arrow.uturn.backward") }.buttonStyle(Pill(colour: Look.indigo, soft: true)) }
            Button { app.comparing = nil } label: { SymbolLabel("Cancel", "xmark", key: "compare-cancel") }.buttonStyle(Pill(colour: Look.slate, big: true, soft: true)).keyboardShortcut(.cancelAction).accessibilityIdentifier("compare-cancel")
            Button { use() } label: { SymbolLabel("Use \(m.choice.word)", "checkmark", key: "compare-use") }.buttonStyle(Pill(colour: Look.act, big: true)).keyboardShortcut(.defaultAction).accessibilityIdentifier("compare-use")
        }
    }
    private func use() {
        var e = app.edits[m.item.id] ?? Edit()
        e.from = m.from; e.to = m.to < m.seconds - 0.05 ? m.to : nil
        // (A time-lapse that the cut made too short goes back to normal speed.)
        e.turn = m.turn; e.fast = Edits.speeds(for: m.to - m.from).contains(m.fast) ? m.fast : 1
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
                    HStack(spacing: 0) { ForEach(m.strip.indices, id: \.self) { i in Color.clear.overlay { Image(decorative: m.strip[i], scale: 1, orientation: Look.turned(m.turn)).resizable().scaledToFill() }.clipped() } }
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
