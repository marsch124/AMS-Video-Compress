import SwiftUI
import VideoCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

// The look: full-colour tiles, large Apple symbols, tight. Each size owns a colour.
// Red is for faults only. No teal, no pink.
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
    static let act = Color(hex: "0878B8"), indigo = Color(hex: "4F46D6"), brown = Color(hex: "8D5426"), plum = Color(hex: "8A2F9B"), rose = Color(hex: "B0307A")
    static let violet = Color(hex: "6D35D9"), blue = Color(hex: "1769E0"), green = Color(hex: "1F8F36"), gold = Color(hex: "A06A00")
    /// The four sizes of 0.4. Orange is a warm amber, well away from the alarm red.
    static let navy = Color(hex: "27407F"), orange = Color(hex: "CC5F00"), olive = Color(hex: "6A7A10"), slate = Color(hex: "56627A")
    static let alarm = Color.pair("C62828", "FF6B5E")
    static let page = Color.pair("F3F1FB", "121118"), card = Color.pair("FFFFFF", "22212C")
    static let corner: CGFloat = 12
    /// A colour as words on the page: brighter at night.
    static func ink(_ c: Color, _ s: ColorScheme) -> Color { s == .dark ? c.mix(with: .white, by: 0.45) : c }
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

/// A button as big as its words: symbol + word in full colour, or only outlined.
struct Pill: ButtonStyle {
    var colour: Color; var filled = true; var big = false; var wide = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var on
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: big ? 12 : 8, style: .continuous)
        configuration.label
            .font((big ? Font.headline : .subheadline).weight(.semibold)).lineLimit(1)
            .foregroundStyle(filled ? .white : Look.ink(colour, scheme))
            .padding(.horizontal, big ? 14 : 8).padding(.vertical, big ? 9 : 5)
            .frame(maxWidth: wide ? .infinity : nil)
            .background { if filled { shape.fill(colour) } else { shape.strokeBorder(Look.ink(colour, scheme), lineWidth: 2) } }
            .opacity(!on ? 0.45 : configuration.isPressed ? 0.7 : 1)
            .contentShape(shape)
    }
}

/// Symbol + word with the symbol clearly visible.
struct SymbolLabel: View {
    var word: String; var symbol: String
    init(_ w: String, _ s: String) { word = w; symbol = s }
    // The symbol never makes its button taller than its word does (0.6: a tall trash or tag gave buttons of 35 points beside ones of 28).
    var body: some View { HStack(spacing: 5) { Image(systemName: symbol).imageScale(.large).frame(height: 16); Text(word) } }
}

struct Badge: View {
    var symbol: String; var colour: Color; var size: CGFloat = 38
    var body: some View {
        Image(systemName: symbol).font(.system(size: size * 0.55, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size).background(colour, in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)).accessibilityHidden(true)
    }
}
struct Tick: View {
    var on: Bool; var onColour = false; var colour = Look.act
    var body: some View {
        ZStack {
            if on { Circle().fill(onColour ? .white : Look.act); Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(onColour ? colour : .white) }
            else { Circle().strokeBorder(onColour ? .white : .secondary, lineWidth: 2) }
        }.frame(width: 25, height: 25)
    }
}
struct Heading: View {
    var word: String; var symbol: String; var colour: Color
    @Environment(\.colorScheme) private var scheme
    var body: some View { SymbolLabel(word, symbol).font(.headline).foregroundStyle(Look.ink(colour, scheme)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4).accessibilityAddTraits(.isHeader) }
}
struct Hero: View {
    var symbol: String; var big: String; var small: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 30, weight: .semibold))
            VStack(alignment: .leading, spacing: 0) { Text(big).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.7); Text(small).font(.subheadline) }
            Spacer(minLength: 0)
        }.foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 8).background(Look.indigo, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
/// The size a copy has or gets, in that size's colour.
struct SizeTag: View {
    var c: SizeChoice; var words = ""
    var body: some View { Text(words.isEmpty ? c.word : "\(c.word) \(words)").font(.caption.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 2).background(c.colour, in: RoundedRectangle(cornerRadius: 6)).lineLimit(1).fixedSize() }
}
struct Thumb: View {
    var place: Place; var id: String; var width: CGFloat? = 64; var height: CGFloat = 46; var side: CGFloat = 400
    @State private var image: CGImage?
    var body: some View {
        Color.gray.opacity(0.25)
            .overlay { if let i = image ?? Thumbs.known(id) { Image(decorative: i, scale: 1).resizable().scaledToFill() } else { Image(systemName: "film").foregroundStyle(.secondary) } }
            .frame(width: width, height: height).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .task(id: id) { image = await Thumbs.get(place, id: id, side: side) }.accessibilityHidden(true)
    }
}

extension View {
    func card(_ pad: CGFloat = 6) -> some View { padding(pad).frame(maxWidth: .infinity, alignment: .leading).background(Look.card, in: RoundedRectangle(cornerRadius: Look.corner, style: .continuous)) }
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
    var title: String; var save = "Save"; var canSave = true; var cancel: () -> Void; var done: () -> Void
    var body: some View {
        HStack {
            Button { cancel() } label: { SymbolLabel("Cancel", "xmark") }.buttonStyle(Pill(colour: Look.act, filled: false)).keyboardShortcut(.cancelAction).accessibilityIdentifier("sheet-cancel")
            Spacer(); Text(title).font(.title3.bold()).lineLimit(1); Spacer()
            Button { done() } label: { SymbolLabel(save, "checkmark") }.buttonStyle(Pill(colour: Look.act)).keyboardShortcut(.defaultAction).disabled(!canSave).accessibilityIdentifier("sheet-save")
        }.padding(.bottom, 4)
    }
}
