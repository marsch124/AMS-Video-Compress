import SwiftUI
import VideoCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

// The look of 0.8, "ink and paper": calm surfaces with a faint blue in them, one deep blue that leads, and one warm amber
// for the single most important thing on a screen. Headings and big figures are set in Apple's system type, larger and bolder (0.8 had Apple's serif; 0.8.1 took it out),
// everything else in San Francisco. Each size keeps its own colour as a small tile; full colour is for what is chosen
// and for the main button. Red is for faults only. No teal, no pink.
extension Color {
    init(hex: String) {
        var v: UInt64 = 0; Scanner(string: hex).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
    static func pair(_ day: String, _ night: String) -> Color {
        #if canImport(UIKit)
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(Color(hex: night)) : UIColor(Color(hex: day)) })
        #else
        Color(NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(Color(hex: night)) : NSColor(Color(hex: day)) })
        #endif
    }
}

enum Look {
    // The colour that leads (main buttons, what is chosen, the keyboard's place), and the one accent.
    static let act = Color(hex: "2C4BD1")
    static let accent = Color(hex: "F4A30B"), onAccent = Color(hex: "2A1B00")
    /// The deep ink of the card that stands forward on a screen.
    static let deep = Color.pair("18214F", "222C63")
    // Marks: each means one thing (Signs in this app).
    static let indigo = Color(hex: "4F46D6"), brown = Color(hex: "8D5426"), plum = Color(hex: "8A2F9B")
    static let violet = Color(hex: "6D35D9"), blue = Color(hex: "1769E0"), green = Color(hex: "1F8F36"), gold = Color(hex: "A06A00")
    /// The four sizes of 0.4. Orange is a warm amber, well away from the alarm red.
    static let navy = Color(hex: "27407F"), orange = Color(hex: "CC5F00"), olive = Color(hex: "6A7A10"), slate = Color(hex: "56627A")
    static let alarm = Color.pair("C62828", "FF6B5E")
    // Surfaces, from the back to the front: the page, a well in it, a card on it. Neutrals carry a little of the blue.
    static let page = Color.pair("F1F3F9", "0D1018"), well = Color.pair("E8EBF4", "151925"), card = Color.pair("FFFFFF", "1A1F2C")
    /// The hairline round a card.
    static let line = Color.pair("DCE0EC", "2B3245")
    /// Words, and the quieter words beside them.
    static let text = Color.pair("141A33", "ECEFFA"), dim = Color.pair("4A5375", "9CA5C4")
    static let shade = Color.pair("1B2559", "000000")
    // One scale for corners and for space: 4, 6, 8, 12.
    static let corner: CGFloat = 12
    static let edge: CGFloat = 12
    /// A colour as words on the page: brighter at night.
    static func ink(_ c: Color, _ s: ColorScheme) -> Color { s == .dark ? c.mix(with: .white, by: 0.48) : c }
    /// How a picture lies after so many quarter turns to the right.
    static func turned(_ quarters: Int) -> Image.Orientation { [.up, .right, .down, .left][Edits.turns(quarters)] }
    /// A colour as a wash behind words.
    static func wash(_ c: Color, _ s: ColorScheme) -> Color { c.opacity(s == .dark ? 0.26 : 0.11) }
    // Type (0.8.1, his word of 29 Dec 2026: "use the Apple UI recommendations"): Apple's system type everywhere, in
    // Apple's own text styles. What is read first stands out by size and weight, not by another typeface.
    static let display = Font.title.weight(.bold)
    static let heading = Font.title2.weight(.bold)
    static let title = Font.title3.weight(.semibold)
    static let section = Font.headline
    /// The words in a small button: never smaller than the Mac's own small text beside a symbol.
    static var small: Font {
        #if os(macOS)
        .callout.weight(.semibold)
        #else
        .subheadline.weight(.semibold)
        #endif
    }
}

extension SizeChoice {
    /// The short word: in file names, tags and chips.
    var word: String { switch self { case .keep: "Keep"; case .action: "Action"; case .best: "Best"; case .ipad: "iPad"; case .iphone: "iPhone"; case .light: "Light"; case .memory: "Memory"; case .send: "Send"; case .under: "Under" } }
    /// The name on its card.
    var title: String { switch self { case .keep: "Keep everything"; case .action: "Action and drone"; case .light: "Light Full HD"; default: word } }
    var line: String { switch self { case .keep: "No visible loss"; case .action: "Up to 4K, for fast movement"; case .best: "Up to 4K"; case .ipad: "Sharp on iPad"; case .iphone: "Full HD"; case .light: "Full HD, lighter"; case .memory: "Small, to keep"; case .send: "Smallest, to send"; case .under: "Each video" } }
    var symbol: String { switch self { case .keep: "diamond.fill"; case .action: "hare.fill"; case .best: "4k.tv.fill"; case .ipad: "ipad"; case .iphone: "iphone"; case .light: "leaf.fill"; case .memory: "heart.fill"; case .send: "paperplane.fill"; case .under: "ruler.fill" } }
    var colour: Color { switch self { case .keep: Look.navy; case .action: Look.orange; case .best: Look.violet; case .ipad: Look.blue; case .iphone: Look.green; case .light: Look.olive; case .memory: Look.gold; case .send: Look.slate; case .under: Look.plum } }
}


extension Job {
    /// The name without the size at its end.
    var baseName: String { let end = " " + choice.word; return name.hasSuffix(end) ? String(name.dropLast(end.count)) : name }
}

/// A button as big as its words: symbol + word. Three weights, so one button on a screen leads:
/// full colour (the main thing, and what is chosen), a wash of its colour (`soft`: the other things to do), and
/// a hairline (`filled: false`: the way back, and what is not chosen).
struct Pill: ButtonStyle {
    var colour: Color; var filled = true; var big = false; var wide = false; var soft = false
    /// One of several to choose from: true = the chosen one (a wash and a line in its colour), false = one that is not (a thin line).
    var chosen: Bool? = nil
    func makeBody(configuration: Configuration) -> some View {
        PillFace(label: configuration.label, pressed: configuration.isPressed, colour: colour, solid: chosen == nil && filled && !soft, soft: chosen == nil, chosen: chosen, big: big, wide: wide)
    }
}
private struct PillFace<L: View>: View {
    let label: L; let pressed: Bool; let colour: Color; let solid: Bool; let soft: Bool; let chosen: Bool?; let big: Bool; let wide: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var on
    @State private var hover = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: big ? 10 : 8, style: .continuous), ink = Look.ink(colour, scheme)
        label
            .font(big ? Font.headline.weight(.semibold) : Look.small).lineLimit(1)
            .foregroundStyle(solid ? .white : ink)
            .padding(.horizontal, big ? 14 : 9).padding(.vertical, big ? 9 : 5)
            .frame(maxWidth: wide ? .infinity : nil)
            .background {
                if solid { shape.fill(colour); shape.fill(.white.opacity(hover ? 0.12 : 0)) }
                else if chosen == true { shape.fill(colour.opacity((scheme == .dark ? 0.36 : 0.18) + (hover ? 0.06 : 0))); shape.strokeBorder(ink, lineWidth: 1.5) }
                else if chosen == false { shape.fill(hover ? Look.wash(colour, scheme) : Look.card); shape.strokeBorder(Look.line, lineWidth: 1) }
                else { shape.fill(colour.opacity((scheme == .dark ? 0.26 : 0.11) + (hover ? 0.09 : 0))) }
            }
            .shadow(color: solid && big && on ? colour.opacity(0.28) : .clear, radius: 5, y: 2)
            .scaleEffect(pressed ? 0.97 : 1).opacity(!on ? 0.4 : pressed ? 0.86 : 1).saturation(on ? 1 : 0.4)
            .contentShape(shape)
            .onHover { hover = $0 }
            .animation(.snappy(duration: 0.14), value: pressed).animation(.easeOut(duration: 0.12), value: hover)
    }
}

/// Symbol + word with the symbol clearly visible.
struct SymbolLabel: View {
    var word: String; var symbol: String
    /// The id of its key in the table of keys (Mac): the key is then shown inside the button, after its word.
    var key: String? = nil
    init(_ w: String, _ s: String, key: String? = nil) { word = w; symbol = s; self.key = key }
    // The symbol never makes its button taller than its word does (0.6: a tall trash or tag gave buttons of 35 points beside ones of 28).
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).imageScale(.large).frame(height: 16); Text(word)
            #if os(macOS)
            if let k = key.flatMap(Keys.cap) { Text(k).fontWeight(.regular).opacity(0.72).accessibilityHidden(true) }
            #endif
        }
    }
}
extension View {
    /// What the pointer shows over a button, with its key on the Mac: "Turns the picture … · ⇧⌘R".
    func help(_ words: String, key: String) -> some View {
        #if os(macOS)
        help(Keys.cap(key).map { words.isEmpty ? $0 : words + " · " + $0 } ?? words)
        #else
        help(words)
        #endif
    }
}

/// A symbol on a tile of its colour: the mark of a size, a setting, a part.
struct Badge: View {
    var symbol: String; var colour: Color; var size: CGFloat = 38
    var body: some View {
        Image(systemName: symbol).font(.system(size: size * 0.52, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size).background(colour, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)).accessibilityHidden(true)
    }
}
/// The round tick: full in its colour when on, a quiet ring when off.
struct Tick: View {
    var on: Bool; var onColour = false; var colour = Look.act
    var body: some View {
        ZStack {
            Circle().strokeBorder(Look.dim.opacity(0.55), lineWidth: 1.5).opacity(on ? 0 : 1)
            Circle().fill(colour).scaleEffect(on ? 1 : 0.4).opacity(on ? 1 : 0)
            Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(.white).scaleEffect(on ? 1 : 0.3).opacity(on ? 1 : 0)
        }.frame(width: 24, height: 24).animation(.snappy(duration: 0.18), value: on)
    }
}
#if os(macOS)
/// The Mac keeps 15 points at the right of a list for its scroll bar when a mouse is connected, so lists stood narrower
/// than what is above and under them. With this the bar lies over the list, and every right edge is the same.
private struct BarsOver: NSViewRepresentable {
    final class V: NSView {
        override init(frame: NSRect) { super.init(frame: frame); NotificationCenter.default.addObserver(self, selector: #selector(fix), name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil) }
        required init?(coder: NSCoder) { nil }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); fix() }
        @objc func fix() { DispatchQueue.main.async { [weak self] in if let s = self?.enclosingScrollView, s.scrollerStyle != .overlay { s.scrollerStyle = .overlay } } }
    }
    func makeNSView(context: Context) -> V { V() }
    func updateNSView(_ v: V, context: Context) { v.fix() }
}
#endif
/// A list that scrolls up and down, with the same right edge as everything around it.
struct Scroll<C: View>: View {
    @ViewBuilder var content: C
    var body: some View {
        #if os(macOS)
        ScrollView { content.background(BarsOver()) }
        #else
        ScrollView { content }
        #endif
    }
}
/// The heading of a part: its symbol and its words in the part's colour.
struct Heading: View {
    var word: String; var symbol: String; var colour: Color
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(spacing: 6) { Image(systemName: symbol).imageScale(.large).frame(height: 16); Text(word).font(Look.section) }
            .foregroundStyle(Look.ink(colour, scheme)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4).padding(.top, 2).accessibilityAddTraits(.isHeader)
    }
}
/// The card that stands forward: deep ink, the figure large and bold, its symbol on the amber tile.
struct Hero: View {
    var symbol: String; var big: String; var small: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 21, weight: .semibold)).foregroundStyle(Look.onAccent).frame(width: 42, height: 42).background(Look.accent, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 0) { Text(big).font(Look.display).lineLimit(1).minimumScaleFactor(0.6); Text(small).font(.subheadline).opacity(0.82).lineLimit(2) }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 8)
        .background(Look.deep, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: Look.shade.opacity(0.22), radius: 9, y: 4)
    }
}
/// The size a copy has or gets, in that size's colour.
struct SizeTag: View {
    var c: SizeChoice; var words = ""
    var body: some View { Text(words.isEmpty ? c.word : "\(c.word) \(words)").font(.caption.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 2).background(c.colour, in: RoundedRectangle(cornerRadius: 5, style: .continuous)).lineLimit(1).fixedSize() }
}
struct Thumb: View {
    var place: Place; var id: String; var width: CGFloat? = 64; var height: CGFloat = 46; var side: CGFloat = 400
    /// 0.8: quarter turns to the right the picture is shown with.
    var quarters = 0
    @State private var image: CGImage?
    var body: some View {
        Look.well
            .overlay { if let i = image ?? Thumbs.known(id) { Image(decorative: i, scale: 1, orientation: Look.turned(quarters)).resizable().scaledToFill() } else { Image(systemName: "film").foregroundStyle(.secondary) } }
            .frame(width: width, height: height).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Look.shade.opacity(0.10), lineWidth: 1) }
            .task(id: id) { image = await Thumbs.get(place, id: id, side: side) }.accessibilityHidden(true)
    }
}
/// Nothing here yet: a symbol in a wash of its colour, one bold line, and what to do.
struct Empty: View {
    var symbol: String; var colour: Color; var title: String; var line: String?
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 26, weight: .semibold)).foregroundStyle(Look.ink(colour, scheme)).frame(width: 56, height: 56).background(Look.wash(colour, scheme), in: Circle())
            Text(title).font(Look.title).multilineTextAlignment(.center)
            if let line { Text(line).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }
        }.frame(maxWidth: .infinity, minHeight: 120).padding(8)
    }
}
/// Something is being read or fetched: the wheel and what it does, in a quiet capsule.
struct Busy: View {
    var words: String
    var body: some View {
        HStack(spacing: 6) { ProgressView().controlSize(.small); Text(words).font(.subheadline).monospacedDigit() }
            .padding(.horizontal, 10).padding(.vertical, 5).background(Look.well, in: Capsule())
    }
}
/// A sentence the app says about the list (a folder that is away, Photos switched off): a symbol and the words on a card.
struct Note: View {
    var words: String; var symbol = "info.circle.fill"; var colour = Look.slate
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) { Image(systemName: symbol).imageScale(.large).foregroundStyle(Look.ink(colour, scheme)); Text(words).font(.subheadline).fixedSize(horizontal: false, vertical: true) }.card(8)
    }
}

extension View {
    /// A card on the page: its surface, a hairline round it, and a soft shadow when it stands forward.
    func card(_ pad: CGFloat = 6, raised: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: Look.corner, style: .continuous)
        return padding(pad).frame(maxWidth: .infinity, alignment: .leading).background(Look.card, in: shape)
            .overlay { shape.strokeBorder(Look.line, lineWidth: 1) }
            .shadow(color: raised ? Look.shade.opacity(0.10) : .clear, radius: 6, y: 2)
    }
    /// A whole page or sheet: its margin, the paper behind it, and the colours of its words.
    func paper(_ pad: CGFloat = Look.edge) -> some View { padding(pad).foregroundStyle(Look.text, Look.dim).background(Look.page) }
    /// A name on a container; without `.contain` it would hide the buttons inside from tests and VoiceOver.
    func boxID(_ id: String) -> some View { accessibilityElement(children: .contain).accessibilityIdentifier(id) }
    func macSheet(_ w: CGFloat, _ h: CGFloat) -> some View {
        #if os(macOS)
        frame(width: w, height: h)
        #else
        self
        #endif
    }
}

/// The head of every page where something is changed: Cancel, the name, Save. Escape is Cancel.
struct SheetHead: View {
    var title: String; var save = "Save"; var canSave = true; var waiting = false; var cancel: () -> Void; var done: () -> Void
    var body: some View {
        HStack {
            Button { cancel() } label: { SymbolLabel("Cancel", "xmark") }.buttonStyle(Pill(colour: Look.slate, soft: true)).keyboardShortcut(waiting ? nil : .cancelAction).accessibilityIdentifier("sheet-cancel")
            Spacer(); Text(title).font(Look.title).lineLimit(1); Spacer()
            Button { done() } label: { SymbolLabel(save, "checkmark") }.buttonStyle(Pill(colour: Look.act)).keyboardShortcut(waiting ? nil : .defaultAction).disabled(!canSave).accessibilityIdentifier("sheet-save")
        }.padding(.bottom, 4)
    }
}
/// The head of a page that only shows: its name, and Done. Escape closes it.
struct DoneHead<More: View>: View {
    var title: String; var id: String; var done: () -> Void
    @ViewBuilder var more: More
    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(Look.title).lineLimit(1); Spacer(minLength: 4); more
            Button { done() } label: { SymbolLabel("Done", "checkmark") }.buttonStyle(Pill(colour: Look.act)).keyboardShortcut(.cancelAction).accessibilityIdentifier(id)
        }.padding(.bottom, 2)
    }
}
extension DoneHead where More == EmptyView {
    init(title: String, id: String, done: @escaping () -> Void) { self.init(title: title, id: id, done: done) { EmptyView() } }
}
