import SwiftUI
import UniformTypeIdentifiers
import VideoCore

// MARK: Choosing videos

struct VideosPane: View {
    @Environment(AppModel.self) private var app
    @State private var picking = false
    @FocusState private var searching: Bool
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var width
    #endif
    /// Mac and a wide iPad: the filters stand above the rows and scroll away with them. iPhone: a page behind the Filter button.
    private var wide: Bool {
        #if os(macOS)
        true
        #else
        width == .regular
        #endif
    }
    var body: some View {
        VStack(spacing: 6) {
            hero
            // They search and sort what is listed: with nothing listed they would do nothing.
            if !app.all.isEmpty { search }
            sources
            ScrollViewReader { reader in Scroll {
                LazyVStack(spacing: 5) {
                    if wide, !app.all.isEmpty { FilterPanel() }
                    if app.loading { Busy(words: "Reading your videos · \(app.photoItems.count)") }
                    if app.macLoading, app.macFirst { Busy(words: app.macItems.isEmpty ? "Looking through this Mac" : "Looking through this Mac · \(app.macItems.count)") }
                    if !app.shown.isEmpty { found }
                    ForEach(app.shown) { v in VideoRow(v: v) }
                    if app.shown.isEmpty, !app.all.isEmpty, !app.loading, !app.macLoading { nothing }
                }
            }.onChange(of: app.cursor) { _, c in if let c { withAnimation(.easeOut(duration: 0.15)) { reader.scrollTo(c) } } } }.boxID("video-list")
            // 0.6: the second of the same video twice is removed only after this question.
            .alert("Remove this copy?", isPresented: Binding(get: { app.removeAsk != nil }, set: { if !$0 { app.removeAsk = nil } }), presenting: app.removeAsk) { v in
                Button("Remove", role: .destructive) { Task { await app.removeTwin(v) } }
                Button("Cancel", role: .cancel) {}
            } message: { v in Text(app.removeWords(v)) }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.movie, .folder], allowsMultipleSelection: true) { r in if case .success(let u) = r { Task { await app.add(files: u) } } }
        .onReceive(NotificationCenter.default.publisher(for: .pickFiles)) { _ in picking = true }
        #if os(macOS)
        .alert("Fetch this video?", isPresented: Binding(get: { app.fetchAsk != nil }, set: { if !$0 { app.fetchAsk = nil } }), presenting: app.fetchAsk) { v in
            Button("Fetch") { app.fetch(v) }.keyboardShortcut(.defaultAction)
            Button("Cancel", role: .cancel) {}
        } message: { v in Text("It is only in the cloud. Fetch loads \(Words.size(v.facts.bytes)) onto this Mac. Then you can tick it and make it smaller.") }
        #endif
    }
    /// What the listed videos could free, and what was saved so far, in one card.
    @ViewBuilder private var hero: some View {
        let saved = app.totals.videos > 0 ? "\(Words.size(app.totals.bytes)) saved so far" : nil
        if app.could > 0 {
            Hero(symbol: "scalemass.fill", big: "\(app.finding.narrowed ? "These" : "You") could free \(Words.size(app.could))", small: (["by making \(app.couldVideos) \(app.couldVideos == 1 ? "video" : "videos") smaller"] + [saved].compactMap { $0 }).joined(separator: " · "))
                .accessibilityElement(children: .combine).accessibilityIdentifier("could-free")
        } else if app.totals.videos > 0 {
            Hero(symbol: "externaldrive.fill", big: "\(Words.size(app.totals.bytes)) saved", small: app.totals.videos == 1 ? "in 1 video so far" : "in \(app.totals.videos) videos so far")
        }
    }
    private var search: some View {
        @Bindable var app = app
        let n = app.finding.count
        return HStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").imageScale(.large).foregroundStyle(.secondary)
                TextField("Search by name", text: $app.finding.text).textFieldStyle(.plain).autocorrectionDisabled().focused($searching)
                #if os(macOS)
                .onReceive(NotificationCenter.default.publisher(for: .focusSearch)) { _ in searching = true }
                #endif
                    .accessibilityIdentifier("search")
                    #if os(iOS)
                    .textInputAutocapitalization(.never).submitLabel(.done)
                    #endif
                if !app.finding.text.isEmpty { Button { app.finding.text = "" } label: { Image(systemName: "xmark.circle.fill").imageScale(.large).foregroundStyle(.secondary) }.buttonStyle(.plain).accessibilityLabel("Clear the search").help("Clear the search").accessibilityIdentifier("search-clear") }
            }.padding(.horizontal, 8).padding(.vertical, 6).background(Look.card, in: RoundedRectangle(cornerRadius: 9, style: .continuous)).overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(searching ? Look.act : Look.line, lineWidth: searching ? 2 : 1) }.animation(.easeOut(duration: 0.12), value: searching)
            if !wide { Button { app.sheet = .filters } label: { SymbolLabel(n > 0 ? "Filter · \(n)" : "Filter", "line.3.horizontal.decrease") }.buttonStyle(Pill(colour: Look.violet, soft: true, chosen: n > 0 ? true : nil)).accessibilityIdentifier("open-filters") }
        }
    }
    /// How many are listed, and one button to tick them all: a whole album, a year, a trip, or (0.6) the whole list.
    private var found: some View {
        let can = app.tickable, on = Set(app.selected), open = can.filter { !on.contains($0.id) }.count, room = AppModel.tickLimit - app.selected.count
        return HStack(spacing: 6) {
            Text("\(app.shown.count) \(app.shown.count == 1 ? "video" : "videos") · \(Words.size(app.shownBytes))").font(.subheadline.weight(.semibold)).accessibilityIdentifier("found")
            Spacer(minLength: 2)
            if can.isEmpty { EmptyView() }
            else if open == 0 { Button { app.untickAll() } label: { SymbolLabel("Untick all", "circle", key: "untick-all") }.buttonStyle(Pill(colour: Look.act, soft: true)).accessibilityIdentifier("untick-all") }
            else if room <= 0 { Text("\(AppModel.tickLimit) ticked: the most at once").font(.subheadline).foregroundStyle(.secondary) }
            else { Button { app.tickAll() } label: { SymbolLabel(open > room ? "Tick the first \(room)" : can.count == app.shown.count ? "Tick all \(can.count)" : "Tick \(can.count) of them", "checkmark", key: "tick-all") }.buttonStyle(Pill(colour: Look.act, soft: true))
                .help("Not ticked by this: a video that has a smaller copy, a smaller copy itself, and the second of the same video twice").accessibilityIdentifier("tick-all") }
        }.padding(.horizontal, 4)
    }
    private var nothing: some View {
        let narrow = app.finding.narrowed
        return VStack(spacing: 2) {
            Empty(symbol: narrow ? "magnifyingglass" : "checkmark.circle.fill", colour: narrow ? Look.act : Look.green, title: narrow ? "No video fits." : "Every video here is a smaller copy this app made.")
            if narrow { Button { app.clearFinding() } label: { SymbolLabel("Clear search and filters", "arrow.uturn.backward") }.buttonStyle(Pill(colour: Look.act)).accessibilityIdentifier("find-clear-empty") }
            else { Button { app.finding.copies = true } label: { SymbolLabel("Show them", "checkmark.circle.fill") }.buttonStyle(Pill(colour: Look.green)) }
        }.frame(maxWidth: .infinity).padding(.bottom, 8)
    }
    @ViewBuilder private var sources: some View {
        // (Big only while the list is empty: then they are the way in. With videos listed they are small and as wide as their words.)
        let first = app.all.isEmpty
        VStack(alignment: .leading, spacing: 6) {
            switch app.photoAccess {
            case .notDetermined:
                Button { Task { await app.askForPhotos() } } label: { SymbolLabel("Show my videos from Photos", "photo.on.rectangle") }.buttonStyle(Pill(colour: Look.green, big: first, wide: first, soft: !first)).accessibilityIdentifier("allow-photos")
            case .denied, .restricted: Note(words: "Photos is switched off for this app. Switch it on in Settings › Privacy › Photos.", symbol: "photo.on.rectangle", colour: Look.green)
            case .limited: Note(words: "Only the videos you allowed are shown. Settings › Privacy › Photos shows them all.", symbol: "photo.on.rectangle", colour: Look.green)
            default: EmptyView()
            }
            #if os(macOS)
            if app.macFolders.isEmpty {
                Button { app.chooseMacFolder() } label: { SymbolLabel("Show the videos on this Mac", "macbook") }.buttonStyle(Pill(colour: Look.brown, big: first, wide: first, soft: !first)).accessibilityIdentifier("allow-mac")
            }
            if !app.macMissing.isEmpty { Note(words: "Not there now: \(app.macMissing.joined(separator: ", ")). Its videos are listed again when it is back.", symbol: "externaldrive.badge.xmark", colour: Look.gold) }
            if !app.macUnread.isEmpty {
                Note(words: "Not allowed to look into: \(app.macUnread.prefix(4).joined(separator: ", ")). System Settings › Privacy & Security › Files & Folders.", symbol: "hand.raised.fill", colour: Look.brown)
            } else if !app.macFolders.isEmpty, app.macMissing.isEmpty, app.all.isEmpty, !app.macLoading, !app.loading { Text("No videos over 5 MB found.").font(.subheadline).foregroundStyle(.secondary).padding() }
            if app.macSilent > 0 { Note(words: "\(app.macSilent) \(app.macSilent == 1 ? "video" : "videos") left out: the disk gave no answer. The app tries again later.", symbol: "externaldrive.fill.badge.exclamationmark", colour: Look.gold) }
            if app.all.isEmpty { Text("Or drop videos and folders on this window.").font(.subheadline).foregroundStyle(.secondary) }
            #endif
        }.frame(maxWidth: .infinity, alignment: first ? .center : .leading)
    }
}

/// Everything that sorts or narrows the list, each with its own colour (0.5). A filter that would show nothing is not offered.
struct FilterPanel: View {
    @State private var choosingCamera = false
    @State private var choosingAlbum = false
    @State private var choosingWhen = false
    /// Tells the page around the filters that one of the three lists is open.
    var listOpen: Binding<Bool>? = nil
    @Environment(AppModel.self) private var app
    var body: some View {
        let f = app.finding, n = app.counts
        VStack(alignment: .leading, spacing: 5) {
            if (n.files > 0 && n.photos > 0) || n.copies > 0 {
                line("Show") {
                    if n.files > 0, n.photos > 0 {
                        chip("All", "square.grid.2x2.fill", Look.act, f.source == .all, "all") { app.finding.source = .all }
                        chip(filesWord, filesSymbol, Look.brown, f.source == .files, "files") { app.finding.source = .files }
                        chip("Photos", "photo.on.rectangle", Look.green, f.source == .photos, "photos") { app.finding.source = .photos }
                    }
                    // The smaller copies this app made are left out, until this is pressed.
                    if n.copies > 0 { chip(f.copies ? "Hide the smaller copies" : "Show \(n.copies) smaller \(n.copies == 1 ? "copy" : "copies")", "checkmark.circle.fill", Look.green, f.copies, "copies") { app.finding.copies.toggle() } }
                }
            }
            line("Sort") {
                chip("Biggest", "chart.bar.fill", Look.violet, f.sort == .biggest, "biggest") { app.finding.sort = .biggest }
                chip("Most to gain", "scalemass.fill", Look.green, f.sort == .gain, "gain") { app.finding.sort = .gain }
            }
            if n.oldAndBig + n.fourK + n.long + n.oldFormat + n.screen + n.twice + n.downloads + n.whatsapp > 0 || f.count > 0 {
                line("Only") {
                    if n.oldAndBig > 0 || f.oldAndBig { chip("Old and big", "calendar.badge.clock", Look.brown, f.oldAndBig, "old") { app.finding.oldAndBig.toggle() } }
                    if n.fourK > 0 || f.fourK { chip("4K", "4k.tv.fill", Look.navy, f.fourK, "4k") { app.finding.fourK.toggle() } }
                    if n.long > 0 || f.long { chip("Long", "timer", Look.orange, f.long, "long") { app.finding.long.toggle() } }
                    if n.oldFormat > 0 || f.oldFormat { chip("Old format", "film.fill", Look.slate, f.oldFormat, "old-format") { app.finding.oldFormat.toggle() } }
                    if n.screen > 0 || f.screen { chip("Screen recordings", "record.circle", Look.blue, f.screen, "screen") { app.finding.screen.toggle() } }
                    if n.twice > 0 || f.twice { chip("Twice", "square.on.square", Look.plum, f.twice, "twice") { app.finding.twice.toggle() } }
                    // Where videos are often forgotten.
                    if n.downloads > 0 || f.spot == .downloads { chip("Downloads · \(Words.size(n.downloadsBytes))", "arrow.down.circle.fill", Look.olive, f.spot == .downloads, "downloads") { app.finding.spot = f.spot == .downloads ? nil : .downloads } }
                    if n.whatsapp > 0 || f.spot == .whatsapp { chip("WhatsApp · \(Words.size(n.whatsappBytes))", "message.fill", Look.green, f.spot == .whatsapp, "whatsapp") { app.finding.spot = f.spot == .whatsapp ? nil : .whatsapp } }
                }
            }
            if let l = app.learning { HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Reading formats and cameras · \(l.done) of \(l.of)").font(.caption).foregroundStyle(.secondary) }.accessibilityIdentifier("learning") }
            // The last row: the lists to choose from, then what puts everything back and what the Mac list leaves out.
            let menus = !app.cameraList.isEmpty || !app.albums.isEmpty || !app.yearList.isEmpty, changed = f.narrowed || f.sort != .biggest || f.copies
            if menus || changed || showsLeft {
                line(menus ? "By" : "") {
                    if !app.cameraList.isEmpty { cameras }
                    if !app.albums.isEmpty { albums }
                    if !app.yearList.isEmpty { years }
                    if changed { Button { app.clearFinding() } label: { SymbolLabel("Clear", "arrow.uturn.backward") }.buttonStyle(Pill(colour: Look.act, soft: true)).help("Back to all videos, biggest first").accessibilityIdentifier("find-clear") }
                    if showsLeft { Button { app.sheet = .leftOut } label: { SymbolLabel("Not listed", "eye.slash.fill") }.buttonStyle(Pill(colour: Look.slate, soft: true)).help("What the look through this Mac leaves out, and why").accessibilityIdentifier("open-left") }
                }
            }
        }
        .card(8).boxID("filters")
        .onChange(of: choosingCamera || choosingAlbum || choosingWhen) { _, o in listOpen?.wrappedValue = o }
    }
    private var showsLeft: Bool {
        #if os(macOS)
        !app.macFolders.isEmpty
        #else
        false
        #endif
    }
    private var filesWord: String {
        #if os(macOS)
        "Mac"
        #else
        "Files"
        #endif
    }
    private var filesSymbol: String {
        #if os(macOS)
        "macbook"
        #else
        "folder.fill"
        #endif
    }
    /// One row of the panel: a small word, then its buttons; they wrap when the column is narrow.
    private func line<C: View>(_ word: String, @ViewBuilder _ content: () -> C) -> some View {
        Flow(gap: 5) { if !word.isEmpty { Text(word.uppercased()).font(.caption2.weight(.bold)).tracking(0.6).foregroundStyle(.secondary).frame(width: 36, height: 26, alignment: .leading) }; content() }
    }
    private func chip(_ w: String, _ s: String, _ c: Color, _ on: Bool, _ id: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { SymbolLabel(w, s) }.buttonStyle(Pill(colour: c, chosen: on)).accessibilityIdentifier("find-" + id).accessibilityAddTraits(on ? .isSelected : [])
    }
    /// A button that opens a list with a search field (SearchPick); filled and named by the choice while one is made.
    private func pick(_ w: String, _ s: String, _ c: Color, _ on: Bool, _ id: String, _ open: @escaping () -> Void) -> some View {
        Button(action: open) { HStack(spacing: 5) { Image(systemName: s).imageScale(.large); Text(w).lineLimit(1); Image(systemName: "chevron.down").imageScale(.small) } }
            .buttonStyle(Pill(colour: c, chosen: on)).accessibilityIdentifier("find-" + id)
    }
    private var cameras: some View {
        let f = app.finding
        return pick(f.camera ?? "Camera", "camera.fill", Look.gold, f.camera != nil, "camera") { choosingCamera = true }
            .searchPick(isPresented: $choosingCamera, items: Picks.cameras(app.cameraList.map { ($0.name, $0.videos) }, chosen: app.finding.camera),
                        chosen: app.finding.camera.map { [$0] } ?? [], tint: Look.gold, key: "find-camera") { app.finding.camera = $0 }
            // A list that empties takes its button away while open: Escape must not stay blocked.
            .onDisappear { choosingCamera = false }
    }
    private var albums: some View {
        let f = app.finding
        return pick(f.album?.title ?? "Album", "rectangle.stack.fill", Look.navy, f.album != nil, "album") { choosingAlbum = true }
            .searchPick(isPresented: $choosingAlbum, items: Picks.albums(app.albums.map { ($0.id, $0.title, $0.videos) }, chosen: app.finding.album.map { ($0.id, $0.title) }),
                        chosen: app.finding.album.map { [$0.id] } ?? [], tint: Look.navy, key: "find-album") { id in
                guard let id else { app.pick(album: nil); return }
                if let a = app.albums.first(where: { $0.id == id }) { app.pick(album: a) }
            }
            .onDisappear { choosingAlbum = false }
    }
    private var years: some View {
        let f = app.finding
        func set(_ y: Int?, _ t: Find.Trip?) { var x = app.finding; x.year = y; x.trip = t; app.finding = x }
        func items() -> [PickItem<WhenChoice>] {
            Picks.when(years: app.yearList.map { ($0.year, $0.videos) }, trips: app.trips.prefix(40).map { ($0.id, app.word($0)) },
                       year: app.finding.year, trip: app.finding.trip.map { ($0.id, app.word($0)) })
        }
        let chosen: Set<WhenChoice> = f.trip.map { [.trip($0.id)] } ?? f.year.map { [.year($0)] } ?? []
        return pick(f.trip.map(app.word) ?? f.year.map { String($0) } ?? (app.trips.isEmpty ? "Year" : "Year or trip"), "calendar", Look.blue, f.year != nil || f.trip != nil, "when") { choosingWhen = true }
            .searchPick(isPresented: $choosingWhen, items: items(), chosen: chosen, tint: Look.blue, key: "find-when") { c in
                switch c {
                case .any: set(nil, nil)
                case .year(let y): set(y, nil)
                case .trip(let id): if let t = app.trips.first(where: { $0.id == id }) { set(nil, t) }
                }
            }
            .onDisappear { choosingWhen = false }
    }
}
extension Notification.Name { static let pickFiles = Notification.Name("pickFiles") }

struct VideoRow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @State private var hover = false
    let v: VideoItem
    var body: some View {
        HStack(spacing: 4) {
            row
            #if os(macOS)
            if v.special == Library.cloudWord {
                if let part = app.fetchingFiles[v.id] {
                    if part > 0 { Text("\(Int(part * 100)) %").font(.callout.bold()).monospacedDigit().accessibilityIdentifier("fetch-part") } else { ProgressView().controlSize(.small).help("Fetching from the cloud") }
                    Button { app.stopFetch(v) } label: { SymbolLabel("Stop", "stop.fill") }.buttonStyle(Pill(colour: Look.plum, soft: true)).accessibilityIdentifier("fetch-stop")
                } else {
                    Button { app.fetch(v) } label: { SymbolLabel("Fetch", "icloud.and.arrow.down") }.buttonStyle(Pill(colour: Look.act, soft: true)).help("Loads this video from the cloud onto this Mac").accessibilityIdentifier("fetch")
                }
            }
            #endif
            if v.place.isCopy { Button { app.dropCopy(v) } label: { Image(systemName: "xmark.circle").font(.system(size: 21, weight: .medium)).foregroundStyle(Look.dim) }.buttonStyle(.plain).accessibilityLabel("Take out of the list").help("Take out of the list").accessibilityIdentifier("drop-copy") }
        }
    }
    /// Where it lives: a mark and a word.
    private var from: (word: String, symbol: String, colour: Color) {
        if v.place.isCopy { return ("Shared", "square.and.arrow.up", Look.plum) }
        guard case .file(_, let p) = v.place else { return ("Photos", "photo.on.rectangle", Look.green) }
        #if os(macOS)
        return (URL(fileURLWithPath: p).deletingLastPathComponent().lastPathComponent, "folder.fill", Look.brown)
        #else
        return ("Files", "folder.fill", Look.brown)
        #endif
    }
    /// The day and the length, then the format.
    private func facts(_ whole: Bool) -> String {
        var s: [String] = []
        // Without a place a Photos video is named by its day: not twice.
        if let date = v.date, date.formatted(.dateTime.day().month(.abbreviated).year()) != app.title(v) { s.append(date.formatted(whole ? .dateTime.day().month(.abbreviated).year() : .dateTime.month(.abbreviated).year())) }
        if v.facts.seconds > 0 { s.append(Words.time(v.facts.seconds)) }
        return s.joined(separator: " · ")
    }
    private func origin(_ facts: String) -> some View {
        HStack(spacing: 4) {
            HStack(spacing: 3) { Image(systemName: from.symbol).imageScale(.medium); Text(from.word).lineLimit(1) }.fontWeight(.semibold).foregroundStyle(Look.ink(from.colour, scheme)).accessibilityIdentifier("from")
            Text(facts).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
        }
    }
    private func mark(_ symbol: String, _ c: Color, _ words: String) -> some View {
        HStack(spacing: 3) { Image(systemName: symbol).imageScale(.medium); Text(words).lineLimit(1) }.font(.caption.weight(.semibold)).foregroundStyle(Look.ink(c, scheme))
    }
    private var row: some View {
        let on = app.selected.contains(v.id), at = app.cursorByKeys && app.cursor == v.id, cloud = v.special == Library.cloudWord, gain = app.gain(v)
        // Where the same video lies once more, each place once.
        let twins = app.twins(v).map(app.home).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: ", ")
        // 0.6, under Twice: the one that is not needed has its "Twice" line and a Remove button under the row, in the same card.
        let spare = app.finding.twice && app.isSpare(v) && !twins.isEmpty
        return VStack(spacing: 3) { Button { app.toggle(v); app.cursor = v.id; app.cursorByKeys = false } label: {
            HStack(spacing: 8) {
                Thumb(place: v.place, id: v.id)
                VStack(alignment: .leading, spacing: 0) {
                    Text(app.title(v)).font(.body.weight(.semibold)).lineLimit(1)
                    // Too narrow for the whole day: the month and year; the place keeps its word.
                    ViewThatFits(in: .horizontal) { origin(facts(true)); origin(facts(false)) }.font(.caption)
                    // Only in the cloud: said here; the button beside the row fetches it.
                    Text(([cloud ? (app.fetchingFiles[v.id] != nil ? "Fetching from the cloud" : Library.cloudWord) : "", app.format(v)]).filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    // 0.5: a smaller copy of this video exists, or it is one; and the same video lies somewhere else too.
                    if let w = app.copyMade(v) { mark("checkmark.circle.fill", Look.green, w.isEmpty ? "Smaller copy made" : "Smaller copy made: \(w)").accessibilityIdentifier("copy-made") }
                    else if app.isOurs(v) { mark("checkmark.circle.fill", Look.green, "A smaller copy from this app").accessibilityIdentifier("copy-ours") }
                    if !twins.isEmpty, !spare { mark("square.on.square", Look.plum, "Twice: also in \(twins)").accessibilityIdentifier("twice") }
                }
                Spacer(minLength: 2)
                if let s = v.special, !cloud { Text(s).font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                VStack(alignment: .trailing, spacing: 0) {
                    Text(Words.size(v.facts.bytes)).font(.callout.bold()).monospacedDigit()
                    // What it would free at the size the app recommends for it.
                    if gain > 0 { Text("frees \(Words.size(gain))").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Look.ink(Look.green, scheme)).accessibilityIdentifier("frees") }
                }.fixedSize()
                if v.special == nil { Tick(on: on) } else if !cloud { Image(systemName: "lock.fill").foregroundStyle(.secondary).frame(width: 25) }
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier("video-\(v.title)").accessibilityAddTraits(on ? .isSelected : [])
            if spare {
                HStack(spacing: 6) {
                    mark("square.on.square", Look.plum, "Twice: also in \(twins)").accessibilityIdentifier("twice")
                    Spacer(minLength: 2)
                    // The app asks first.
                    Button { app.removeAsk = v } label: { SymbolLabel(app.twinBusy == v.id ? "Comparing…" : "Remove", "trash.fill") }.buttonStyle(Pill(colour: Look.plum)).fixedSize().disabled(app.twinBusy != nil).help("Removes this one, after asking. The same video stays in its other place.").accessibilityIdentifier("twin-remove")
                }
            }
        }.padding(6).frame(maxWidth: .infinity, alignment: .leading)
        // 0.8: a ticked video stands in a wash of the leading colour; the one the arrow keys are on has its line.
        .background { let s = RoundedRectangle(cornerRadius: Look.corner, style: .continuous); s.fill(Look.card); if on { s.fill(Look.wash(Look.act, scheme)) } }
        .overlay { RoundedRectangle(cornerRadius: Look.corner, style: .continuous).strokeBorder(at ? Look.act : on ? Look.act.opacity(0.5) : hover ? Look.dim.opacity(0.5) : Look.line, lineWidth: at ? 2 : 1) }
        .onHover { hover = $0 }.animation(.easeOut(duration: 0.12), value: on).animation(.easeOut(duration: 0.1), value: hover)
        .task { await app.nameByPlace(v) }.task { await app.learnFormat(v) }
    }
}

// MARK: The sizes

struct SizesPane: View {
    @Environment(AppModel.self) private var app
    /// The row of ticked videos: a picture of 54 points, its name and the frame; grows with the text size.
    @ScaledMetric private var strip: CGFloat = 80
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var width
    #endif
    /// iPhone: the queue is on another tab, so the app says that the test minute went there.
    private var queueUnseen: Bool {
        #if os(iOS)
        width != .regular
        #else
        false
        #endif
    }
    var body: some View {
        @Bindable var app = app
        VStack(spacing: 6) {
            if app.picked.isEmpty {
                Empty(symbol: "hand.point.left.fill", colour: Look.violet, title: "Tick the videos to make smaller.").card(8)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    // Lazy: 200 videos may be ticked at once. A lazy row takes all the height it is offered, so the height is set.
                    LazyHStack(spacing: 5) { ForEach(app.picked) { v in
                        let on = app.focus == v.id, q = app.turn(v) ?? 0
                        Button { app.focus = v.id } label: {
                            VStack(spacing: 1) {
                                // 0.8: a turned video shows turned.
                                Thumb(place: v.place, id: v.id, width: 92, height: 54, quarters: q)
                                Text(app.title(v)).font(.caption.weight(.semibold)).lineLimit(1).frame(width: 92)
                            }
                            .padding(3).background(on ? Look.card : .clear, in: RoundedRectangle(cornerRadius: 11, style: .continuous)).overlay { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(on ? Look.act : .clear, lineWidth: 2) }
                        }.buttonStyle(.plain).accessibilityIdentifier("strip-\(v.title)")
                    } }
                }.frame(height: strip)
                // They wrap where the column is narrow: no word is cut.
                Flow(gap: 5) { tools }
            }
            if let v = app.focus.flatMap(app.item), !app.picked.isEmpty {
                Text((["Now: \(app.format(v))"] + [app.editWords(v)].filter { !$0.isEmpty }).joined(separator: " · ")).font(.subheadline.weight(.medium)).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4).accessibilityIdentifier("format-now")
            }
            Scroll { VStack(spacing: 5) {
                // Only where it does something, and above the sizes so it is seen: a ticked video has 50, 60 or more pictures a second.
                if app.hasFast { ThirtyCard() }
                let mark = app.recommended   // worked out once for all nine cards
                ForEach(SizeChoice.allCases) { SizeCard(c: $0, recommended: $0 == mark) }
            }.padding(.bottom, 2) }.scrollBounceBehavior(.basedOnSize)
            if !app.picked.isEmpty {
                (Text(Words.size(app.oldTotal)) + Text(" becomes ").foregroundStyle(.secondary) + Text(app.newTotal > 0 ? "about \(Words.size(app.newTotal))" : "…").bold()).font(.body).monospacedDigit().accessibilityIdentifier("sum")
            }
            Button { app.addToQueue() } label: { SymbolLabel("Add to queue", "plus", key: "queue-add") }.buttonStyle(Pill(colour: Look.act, big: true, wide: true)).disabled(!app.canAdd).accessibilityIdentifier("add-to-queue")
        }
    }
    /// What can be done with the video in front, each in its own colour; the ones that are on stand in full colour.
    @ViewBuilder private var tools: some View {
        tool("Compare", "rectangle.split.2x1.fill", Look.act, key: "compare") { app.comparing = app.focus }
        tool("Cut", "scissors", Look.indigo) { app.comparing = app.focus }
        if let v = app.focus.flatMap(app.item) {
            // 0.8: a quarter turn to the right with each press; the small picture above turns with it.
            let t = app.turn(v)
            Button { app.turnRight(v.id) } label: { SymbolLabel(t == nil ? "Turn" : Edits.turnWord(t).firstBig, "rotate.right.fill") }
                .buttonStyle(Pill(colour: Look.blue, soft: true, chosen: t == nil ? nil : true)).help("Turns the picture a quarter to the right with each press", key: "turn").accessibilityIdentifier("tool-turn").accessibilityAddTraits(t == nil ? [] : .isSelected)
            // 0.8: a time-lapse, as long as two seconds are left of it.
            let speeds = app.speeds(v), f = app.fast(v), whole = app.facts(v).seconds * Double(f ?? 1)
            if !speeds.isEmpty || f != nil {
                Menu {
                    if f != nil { Button("Normal speed") { app.setFast(v.id, 1) } }
                    ForEach(speeds, id: \.self) { s in Button("\(s)× as fast · \(Words.time(whole / Double(s)))") { app.setFast(v.id, s) } }
                } label: { HStack(spacing: 5) { Image(systemName: "timelapse").imageScale(.large).frame(height: 16); Text(f.map { Edits.fastWord($0) } ?? "Time-lapse"); Image(systemName: "chevron.down").imageScale(.small) } }
                .menuStyle(.button).buttonStyle(Pill(colour: Look.violet, soft: true, chosen: f == nil ? nil : true)).menuIndicator(.hidden).fixedSize().help("The video runs 2, 4 or 8 times as fast, without sound", key: "lapse").accessibilityIdentifier("tool-fast")
            }
            // 0.8: the moment is chosen on the Compare page; the picture is saved as a photo.
            tool("Still picture", "camera.fill", Look.green, id: "tool-still") { app.comparing = app.focus }
        }
        tool("Name", "tag.fill", Look.brown, key: "name") { if let f = app.focus { app.sheet = .name(f) } }
        if app.picked.count > 1 { tool("Join", "arrow.triangle.merge", Look.plum, key: "join") { app.sheet = .join } }
        // 0.6: one minute from the middle, made first, to look at before the whole video is made.
        if app.canTest {
            Button { let name = app.focus.flatMap(app.item).map(app.title) ?? ""; if app.addTestMinute(), queueUnseen { app.message = "A test minute of “\(name)” is in the queue. The app asks to show it when it is made." } } label: { SymbolLabel("Test minute", "stopwatch.fill") }
                .buttonStyle(Pill(colour: Look.gold, soft: true)).help("Makes one minute from the middle of this video first, so you can look at it before the whole video is made", key: "test").accessibilityIdentifier("tool-test")
        }
    }
    /// (The key of a tool is in what the pointer shows over it: inside the buttons the row would no longer fit in two lines.)
    private func tool(_ w: String, _ s: String, _ c: Color, id: String? = nil, key: String? = nil, _ go: @escaping () -> Void) -> some View { Button(action: go) { SymbolLabel(w, s) }.buttonStyle(Pill(colour: c, soft: true)).help("", key: key ?? "").accessibilityIdentifier(id ?? "tool-\(w.lowercased())") }
}

/// One look for everything that is chosen in the size column: a tile in its colour, the name in bold, a tick.
/// Chosen, the card takes a wash and a line of its colour and stands forward; the others stay quiet.
struct ChoiceCard<Face: View, Side: View>: View {
    let colour: Color; let symbol: String; let on: Bool; let id: String
    let go: () -> Void
    @ViewBuilder var face: Face
    @ViewBuilder var side: Side
    @Environment(\.colorScheme) private var scheme
    @State private var hover = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.corner, style: .continuous)
        HStack(spacing: 8) {
            Button(action: go) { HStack(spacing: 10) { Badge(symbol: symbol, colour: colour, size: 36); face }.contentShape(Rectangle()) }
                .buttonStyle(.plain).focusEffectDisabled().accessibilityIdentifier(id).accessibilityAddTraits(on ? .isSelected : [])
            side
            Button(action: go) { Tick(on: on) }.buttonStyle(.plain).focusEffectDisabled().accessibilityHidden(true)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background { shape.fill(Look.card); if on { shape.fill(Look.wash(colour, scheme)) } }
        .overlay { shape.strokeBorder(on ? Look.ink(colour, scheme) : hover ? Look.dim.opacity(0.5) : Look.line, lineWidth: on ? 2 : 1) }
        .shadow(color: on ? Look.shade.opacity(0.12) : .clear, radius: 6, y: 2)
        .onHover { hover = $0 }
        .animation(.snappy(duration: 0.18), value: on).animation(.easeOut(duration: 0.1), value: hover)
    }
}

/// "30 pictures a second": one switch for all ticked videos, in the look of the size cards.
struct ThirtyCard: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        ChoiceCard(colour: Look.indigo, symbol: "30.square.fill", on: app.thirty, id: "thirty") { app.thirty.toggle() } face: {
            VStack(alignment: .leading, spacing: 0) {
                Text("30 pictures a second").font(Look.title)
                Text("Half the pictures of a fast video: lighter, a little less smooth").font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 2)
        } side: { EmptyView() }
    }
}

struct SizeCard: View {
    @Environment(AppModel.self) private var app
    let c: SizeChoice
    var recommended = false
    var body: some View {
        ChoiceCard(colour: c.colour, symbol: c.symbol, on: app.sizes.contains(c), id: "size-\(c.rawValue)") { app.toggle(c) } face: {
            VStack(alignment: .leading, spacing: 0) {
                Text(c == .under ? "Under \(app.limitMB) MB" : c.title).font(Look.title).lineLimit(1).minimumScaleFactor(0.8)
                // The mark stands in the second line, before the format: the name and the weight are never cut for it.
                HStack(spacing: 5) {
                    // (The one accent of the app: it leads the eye to the size the app would take.)
                    if recommended { Text("Recommended").font(.caption2.bold()).foregroundStyle(Look.onAccent).padding(.horizontal, 6).padding(.vertical, 1).background(Look.accent, in: Capsule()).fixedSize().accessibilityIdentifier("recommended") }
                    let line = app.sameAs(c).map { "Same video as \($0.word)" } ?? app.newFormat(c) ?? c.line
                    // The line is never shrunk and never cut in the middle of a word: it drops its last parts until it fits.
                    let parts = line.components(separatedBy: " · ")
                    ViewThatFits(in: .horizontal) {
                        ForEach((1...max(1, parts.count)).reversed(), id: \.self) { n in Text(parts.prefix(n).joined(separator: " · ")).fixedSize() }
                        Text(parts[0])   // only when even the first part is too long: cut with "…"
                    }.font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1).accessibilityIdentifier("size-line-\(c.rawValue)")
                }
            }.layoutPriority(1)
            Spacer(minLength: 2)
            // The weight first, the words take the rest. A size that wins nothing says so quietly.
            if !app.picked.isEmpty, c != .under { let t = app.total(c); Text(t > 0 ? Words.size(t) : "Small enough").font(t > 0 ? .title3.weight(.bold) : .subheadline.weight(.semibold)).foregroundStyle(t > 0 ? .primary : .secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).layoutPriority(2) }
        } side: {
            if c == .under { Button { app.sheet = .limit } label: { SymbolLabel("Change", "pencil") }.buttonStyle(Pill(colour: c.colour, soft: true)).accessibilityIdentifier("limit-change") }
        }
    }
}
extension String {
    /// "turned right" as the words on a button: "Turned right".
    var firstBig: String { prefix(1).uppercased() + dropFirst() }
}

// MARK: The queue

struct QueuePane: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @State private var frames: [UUID: CGRect] = [:]
    @State private var dragged: UUID?
    @State private var shift: CGFloat = 0
    @State private var target: UUID?
    @State private var narrow = false
    /// One video with all its sizes; named by its first job.
    private struct Card: Identifiable { let jobs: [Job]; var id: UUID { jobs[0].id } }
    var body: some View {
        // Every video stands in one place only: running, waiting or done.
        // 0.7: a run whose question waits a week ("Ask again in a week") stands in its own part at the end.
        let all = Queue.groups(app.jobs.filter { $0.askAt == nil }).map(Card.init), waiting = all.filter { Queue.state($0.jobs) == .waiting }, over = all.filter { Queue.state($0.jobs) == .done }, parked = app.parked
        Scroll {
            VStack(spacing: 5) {
                // 0.6: with "Two videos at once" two cards run; the heading says how long the whole queue still needs.
                let run = all.filter { Queue.state($0.jobs) == .running }, failed = app.failed.filter { $0.askAt == nil }, bad = failed.count
                if app.pausedByPower, !run.isEmpty || !waiting.isEmpty { powerCard }
                if app.pausedByHeat, !run.isEmpty || !waiting.isEmpty { heatCard }
                // 0.8: second copies that wait for their disk are said once, here, not under every video.
                if let w = app.secondWaitLine {
                    HStack(spacing: 6) { Image(systemName: "externaldrive.badge.exclamationmark").imageScale(.large); Text(w).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0) }
                        .foregroundStyle(Look.ink(Look.gold, scheme)).card(7).accessibilityElement(children: .combine).accessibilityIdentifier("second-waits")
                }
                if !run.isEmpty {
                    Heading(word: app.paused ? "Paused" : (["Running"] + [app.timeLeft.map(Words.left)].compactMap { $0 }).joined(separator: " · "), symbol: app.paused ? "pause.fill" : "play.fill", colour: Look.act)
                    ForEach(run) { runningCard($0) }
                }
                else if app.paused || app.idle, !waiting.isEmpty, !app.pausedByPower, !app.pausedByHeat { Button { app.resume() } label: { SymbolLabel("Go on", "play.fill") }.buttonStyle(Pill(colour: Look.act, big: true, wide: true)) }
                if !waiting.isEmpty { Heading(word: "Waiting · \(waiting.count)", symbol: "clock.fill", colour: Look.brown) }
                ForEach(waiting) { row($0) }
                if !over.isEmpty || bad > 0 {
                    HStack(spacing: 6) {
                        if over.isEmpty { Spacer() } else { Heading(word: "Done", symbol: "checkmark.circle.fill", colour: Look.green) }
                        // 0.6: every failed size waits once more.
                        if bad > 0 { Button { app.retryFailed(failed) } label: { SymbolLabel("Try again · \(bad) failed", "arrow.clockwise") }.buttonStyle(Pill(colour: Look.act)).fixedSize().accessibilityIdentifier("retry-failed") }
                    }
                    ForEach(over) { c in VStack(spacing: 5) { face(c); lines(c); keptLines(c) }.card(7) }
                }
                if !parked.isEmpty {
                    Heading(word: "Old videos to decide · \(parked.count)", symbol: "hourglass", colour: Look.indigo)
                    ForEach(parked, id: \.[0].run) { laterRow($0) }
                }
                if all.isEmpty, parked.isEmpty { Empty(symbol: "list.bullet", colour: Look.act, title: "Nothing is waiting.").card(8) }
            }.coordinateSpace(.named("queue"))
        }.boxID("queue").onGeometryChange(for: Bool.self) { $0.size.width < 360 } action: { narrow = $0 }
    }
    private func title(_ c: Card) -> String { Queue.leader(c.jobs).baseName }
    /// 0.7: a run whose old videos are still to be decided about. "Ask now" brings its question back at once.
    private func laterRow(_ run: [Job]) -> some View {
        let places = Queue.removable(run, all: app.jobs), old = places.count, keys = Set(places.map(\.key)), day = run.compactMap(\.askAt).max() ?? Date()
        // The weight of exactly the old videos that are counted (each once, also with two sizes).
        let weight = Queue.groups(run.filter { $0.test != true }).filter { g in !g[0].clips.isEmpty && g[0].clips.allSatisfy { keys.contains($0.place.key) } }.reduce(Int64(0)) { $0 + $1[0].oldBytes }
        return HStack(spacing: 8) {
            Badge(symbol: "hourglass", colour: Look.indigo)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(old) old \(old == 1 ? "video" : "videos")" + (weight > 0 ? " · \(Words.size(weight))" : "")).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                Text("The app asks again on \(day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 2)
            Button { app.askNow(run) } label: { SymbolLabel("Ask now", "questionmark.circle.fill") }.buttonStyle(Pill(colour: Look.indigo, soft: true)).fixedSize().accessibilityIdentifier("later-now")
        }.card(7).boxID("later-row")
    }
    /// 0.6: the battery is low and the charger is not in.
    private var powerCard: some View {
        HStack(spacing: 8) {
            Badge(symbol: "battery.25percent", colour: Look.gold)
            VStack(alignment: .leading, spacing: 0) {
                Text("Waiting for the charger").font(.headline)
                Text("Battery at \(app.batteryAt) %. \(powerWords)").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 2)
            Button { app.resume() } label: { SymbolLabel("Go on anyway", "play.fill") }.buttonStyle(Pill(colour: Look.act, soft: true)).fixedSize().accessibilityIdentifier("power-go")
        }.card(7).boxID("power-wait")
    }
    /// 0.9: the device is hot; the queue waits until it has cooled down. Gold, as everything that waits.
    private var heatCard: some View {
        HStack(spacing: 8) {
            Badge(symbol: "thermometer.high", colour: Look.gold)
            VStack(alignment: .leading, spacing: 0) {
                Text("Waiting to cool down").font(.headline)
                Text("This \(Library.deviceWord) is \(Trust.heatWord(app.heatAt)). \(heatWords)").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 2)
            Button { app.resume() } label: { SymbolLabel("Go on anyway", "play.fill") }.buttonStyle(Pill(colour: Look.act, soft: true)).fixedSize().accessibilityIdentifier("heat-go")
        }.card(7).boxID("heat-wait")
    }
    private var heatWords: String {
        #if os(iOS)
        "When it has cooled down and the app is open, the queue goes on by itself."
        #else
        "The queue goes on by itself when it has cooled down."
        #endif
    }
    private var powerWords: String {
        #if os(iOS)
        "With the charger in and the app open, the queue goes on by itself."
        #else
        "The queue goes on by itself when the charger is in."
        #endif
    }
    /// 0.6: what the new videos of this card kept of the old one, said once; and each size that looks clearly less sharp.
    @ViewBuilder private func keptLines(_ c: Card) -> some View {
        let done = c.jobs.filter { $0.state == .done && $0.kept != nil }
        if let k = done.first?.kept {
            VStack(alignment: .leading, spacing: 1) {
                KeptLine(kept: k)
                ForEach(done.filter { $0.kept?.worse == true }) { j in WorseLine(size: c.jobs.count > 1 ? j.choice.word : nil) }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 2)
        }
    }
    private func face(_ c: Card) -> some View {
        HStack(spacing: 8) {
            if let clip = c.jobs[0].clips.first { Thumb(place: clip.place, id: clip.id) }
            VStack(alignment: .leading, spacing: 0) {
                Text(title(c)).font(.body.weight(.semibold)).lineLimit(1)
                Text([Words.size(c.jobs[0].oldBytes), c.jobs[0].before].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
            }
            Spacer(minLength: 0)
        }
    }
    /// One line for each size: what it will weigh, and how far it is. The line fills up in the size's colour while it is made.
    private func lines(_ c: Card) -> some View {
        let next = Queue.state(c.jobs) == .running ? c.jobs.first { $0.state == .waiting }?.id : nil
        return ForEach(c.jobs) { j in
            // A failed one is red.
            let colour = j.state == .failed ? Look.alarm : j.choice.colour, ink = j.state == .failed ? Look.alarm : Look.ink(j.choice.colour, scheme)
            HStack(spacing: 8) {
                Image(systemName: j.choice.symbol).font(.system(size: 19, weight: .semibold)).foregroundStyle(ink).frame(width: 30)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) { Text(j.choice.word).font(.headline).foregroundStyle(ink); Text(Words.size(j.state == .done ? j.newBytes : j.planBytes)).font(.subheadline.weight(.semibold)).monospacedDigit() }
                    if let f = j.after { Text(f).font(.caption.weight(.medium)).foregroundStyle(.secondary) }
                }.lineLimit(1)
                Spacer(minLength: 2)
                Group {
                    switch j.state {
                    case .running, .paused: Text("\(Int(app.part(j) * 100))%").font(.title3.weight(.bold)).monospacedDigit().accessibilityIdentifier("running-part")
                    case .waiting:
                        if j.id == next { Text("Next").font(.subheadline.weight(.semibold)) }
                        Button { app.remove(j) } label: { Image(systemName: "xmark.circle").font(.system(size: 21, weight: .medium)).foregroundStyle(Look.dim) }.buttonStyle(.plain).accessibilityLabel("Take \(j.choice.word) out of the queue").help("Take out of the queue").accessibilityIdentifier("queue-remove")
                    case .done:
                        if !j.note.isEmpty { Text(j.note).font(.caption.weight(.semibold)).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true) }
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(Look.ink(Look.green, scheme)).accessibilityLabel("Done")
                    case .failed: Image(systemName: "exclamationmark.triangle.fill"); Text(j.note).font(.caption.weight(.semibold)).multilineTextAlignment(.trailing)
                    case .skipped: Text(j.note).font(.caption.weight(.semibold)).multilineTextAlignment(.trailing)
                    }
                }.foregroundStyle(ink)
            }
            .padding(.horizontal, 8).padding(.vertical, 5).frame(minHeight: 36)
            .background {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Look.wash(colour, scheme)
                        if j.state == .running { colour.opacity(scheme == .dark ? 0.5 : 0.3).frame(width: g.size.width * min(max(app.fetching(j) ?? app.part(j), 0), 1)).animation(.linear(duration: 0.3), value: app.part(j)) }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            // 0.7: the buttons of a finished size stay on its card: Name, Compare, Show where it is, Share.
            if j.state == .done, let made = j.made {
                VStack(alignment: .leading, spacing: 3) {
                    // (0.8: while the one line at the top says that the copies wait for their disk, it is not said again here.)
                    if let s = app.secondWords(j), s.ok || app.secondWaitLine == nil { SecondLine(words: s.words, ok: s.ok) }
                    MadeTools(j: j, made: made)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    private func nameButton(_ c: Card) -> some View { Button { app.sheet = .nameJob(c.id) } label: { SymbolLabel("Name", "tag.fill") }.buttonStyle(Pill(colour: Look.brown, soft: true)).disabled(app.renaming).accessibilityIdentifier("queue-name") }
    private func runningCard(_ c: Card) -> some View {
        VStack(spacing: 5) {
            face(c); lines(c)
            HStack(spacing: 6) {
                let now = c.jobs.filter { $0.state == .running }
                if now.contains(where: { app.fetching($0) != nil }) { Text("Fetching from iCloud").font(.caption).foregroundStyle(.secondary) }
                nameButton(c); Spacer()
                Button { app.paused ? app.resume() : app.pause() } label: { SymbolLabel(app.paused ? "Go on" : "Pause", app.paused ? "play.fill" : "pause.fill") }.buttonStyle(Pill(colour: Look.act, soft: true)).accessibilityIdentifier("queue-pause")
                // With two sizes of one video the button names the one it stops; with both running, both.
                Button { app.stop(now.map(\.id)) } label: { SymbolLabel(c.jobs.count < 2 ? "Stop" : now.count > 1 ? "Stop both" : "Stop \(now.first?.choice.word ?? "")", "stop.fill") }.buttonStyle(Pill(colour: Look.plum, soft: true)).accessibilityIdentifier("queue-stop")
            }
        }.card(7).boxID("queue-running")
    }
    private func row(_ c: Card) -> some View {
        VStack(spacing: 5) {
            HStack(spacing: 8) {
                face(c)
                // In a narrow column the button stands under the sizes, so the video's name stays readable.
                if !narrow { nameButton(c) }
                Image(systemName: "line.3.horizontal").font(.system(size: 20, weight: .semibold)).foregroundStyle(.secondary).frame(width: 30, height: 36).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("queue"))
                        .onChanged { d in dragged = c.id; shift = d.translation.height; target = frames.first { $0.key != c.id && $0.value.contains(CGPoint(x: $0.value.midX, y: d.location.y)) }?.key }
                        .onEnded { _ in if let t = target { withAnimation { app.move(c.id, onto: t) } }; dragged = nil; target = nil; shift = 0 })
                    .accessibilityLabel("Move \(title(c))")
            }
            lines(c)
            if narrow { HStack { nameButton(c); Spacer() } }
        }
        .card(7).overlay { if target == c.id { RoundedRectangle(cornerRadius: Look.corner, style: .continuous).strokeBorder(Look.act, lineWidth: 2) } }
        .background { GeometryReader { g in Color.clear.onChange(of: g.frame(in: .named("queue")), initial: true) { _, f in frames[c.id] = f } } }
        .offset(y: dragged == c.id ? shift : 0).zIndex(dragged == c.id ? 1 : 0).boxID("queue-row")
        .onDisappear { frames[c.id] = nil }
    }
}
struct JobFace: View {
    let j: Job
    /// Where the new video was saved.
    var place: String?
    var body: some View {
        if let c = j.clips.first { Thumb(place: c.place, id: c.id) }
        VStack(alignment: .leading, spacing: 2) {
            Text(j.name).font(.body.weight(.semibold)).lineLimit(1)
            Text(["Before", Words.size(j.oldBytes), j.before].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            HStack(spacing: 5) { SizeTag(c: j.choice); Text([Words.size(j.state == .done ? j.newBytes : j.planBytes), j.after].compactMap { $0 }.joined(separator: " · ")).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8) }
            if j.state == .done, let w = place { HStack(spacing: 3) { Image(systemName: w.hasPrefix("In Photos") ? "photo.on.rectangle" : "folder.fill"); Text(w).lineLimit(1).minimumScaleFactor(0.8) }.font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("saved-where") }
        }
        Spacer(minLength: 0)
    }
}
/// "Date, place and length kept", with a green seal; red and crossed when something the old video had is missing.
struct KeptLine: View {
    let kept: Kept
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(spacing: 3) { Image(systemName: kept.lost ? "xmark.seal.fill" : "checkmark.seal.fill").imageScale(.medium); Text(Trust.line(kept)).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
            .font(.caption.weight(.semibold)).foregroundStyle(kept.lost ? Look.alarm : Look.ink(Look.green, scheme))
            .accessibilityElement(children: .combine).accessibilityIdentifier("kept")
    }
}
/// The new video looks clearly less sharp than the old one: an eye with a warning.
struct WorseLine: View {
    var size: String?
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(spacing: 3) { Image(systemName: "eye.trianglebadge.exclamationmark.fill").imageScale(.medium); Text((size.map { "\($0) looks" } ?? "Looks") + " clearly less sharp than the old one").lineLimit(2).fixedSize(horizontal: false, vertical: true) }
            .font(.caption.weight(.semibold)).foregroundStyle(Look.ink(Look.orange, scheme))
            .accessibilityElement(children: .combine).accessibilityIdentifier("worse")
    }
}
struct DoneRow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    let j: Job
    var body: some View {
        VStack(alignment: .leading, spacing: 3) { HStack(spacing: 8) {
            JobFace(j: j, place: app.whereSaved(j))
            if j.state == .done {
                if !j.note.isEmpty { Text(j.note).font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(Look.ink(Look.green, scheme)).accessibilityLabel("Done")
            }
            else { Text(j.note).font(.caption.weight(.semibold)).foregroundStyle(j.state == .failed ? Look.alarm : .secondary).multilineTextAlignment(.trailing).frame(maxWidth: 130, alignment: .trailing) }
        }
            // 0.6: what the new video kept of the old one, read from the two videos; and a warning when it looks clearly less sharp.
            // Under the row, as wide as the card: on iPhone the words were cut off beside the Name button.
            if j.state == .done, let k = j.kept { KeptLine(kept: k); if k.worse { WorseLine() } }
            // 0.7: its second copy, and the buttons of the new video: Name, Compare, Show where it is, Share.
            if j.state == .done, let s = app.secondWords(j) { SecondLine(words: s.words, ok: s.ok) }
            if j.state == .done, let made = j.made { MadeTools(j: j, made: made) }
        }.card(5)
    }
}

// MARK: The two questions

struct AfterRun: View {
    @Environment(AppModel.self) private var app
    private var off: Set<Place> { app.tickOff[run.first?.run ?? UUID()] ?? [] }
    @State private var busy = false
    /// How tall the rows are, measured: the card is as tall as its rows, up to 430 points (350 before 0.7; the rows got buttons); with more it scrolls.
    @State private var tall: CGFloat = 80
    let run: [Job]
    var body: some View {
        let done = run.filter { $0.state == .done }, places = Queue.removable(run, all: app.jobs), kin = app.kin(run)
        let stage = run.map(\.asked).min() ?? 0, bad = run.filter { $0.state == .failed }
        // (Before 0.6 the height was counted from the number of rows; they have more lines now.)
        let rows = VStack(spacing: 5) { if stage == 0 || places.isEmpty { ForEach(run) { DoneRow(j: $0) } } else { ForEach(places, id: \.self) { old($0) } } }
        VStack(spacing: 8) {
            Hero(symbol: done.isEmpty ? "exclamationmark.circle.fill" : "checkmark.circle.fill", big: done.isEmpty ? "No new videos" : "\(done.count) new \(done.count == 1 ? "video" : "videos")", small: done.isEmpty ? "Nothing was changed" : "\(Words.size(done.reduce(0) { $0 + $1.newBytes })) in all")
            Scroll { rows.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 } }.frame(height: min(430, tall)).scrollBounceBehavior(.basedOnSize)
            // 0.6: the sizes that failed can wait once more; they then get their own questions.
            // 0.7: one name for all videos of the run, with a number or the day.
            let many = done.isEmpty ? 0 : app.runVideos(run[0].run).count
            let back = stage == 1 && !done.isEmpty && !places.isEmpty
            if !bad.isEmpty || many > 1 || back {
                // (In one line in the middle when they fit; otherwise they wrap.)
                let tools = Group {
                    // 0.7: at the question about the old videos, the way back to the new ones and their buttons (Compare, Show, Share).
                    if back { Button { app.lookAgain(run) } label: { SymbolLabel("Back to the new videos", "arrow.uturn.backward") }.buttonStyle(Pill(colour: Look.act, soft: true)).disabled(busy).accessibilityIdentifier("after-back") }
                    if !bad.isEmpty { Button { app.retryFailed(bad) } label: { SymbolLabel("Try again · \(bad.count) failed", "arrow.clockwise") }.buttonStyle(Pill(colour: Look.act)).disabled(busy).accessibilityIdentifier("after-retry") }
                    if many > 1 { Button { app.sheet = .nameRun(run[0].run) } label: { SymbolLabel("Name all \(many)", "tag.fill") }.buttonStyle(Pill(colour: Look.brown, soft: true)).disabled(app.renaming || busy).help("One name for all videos of this run, with a number or the day").accessibilityIdentifier("after-name-all") }
                }
                ViewThatFits(in: .horizontal) { HStack(spacing: 6) { tools }; Flow(gap: 6, centred: true) { tools } }
            }
            if app.renaming { HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Giving the new name").font(.subheadline) }.accessibilityIdentifier("renaming") }
            // 0.6: said from the first moment, also beside "Show the new video?".
            // (All failed sizes tried again share one card: a test minute can sit beside a whole video there.)
            let test = run.allSatisfy { $0.test == true }, tests = run.filter { $0.test == true }.count
            if tests > 0 { Text(test ? (tests == 1 ? "This was a test minute. The old video stays as it is." : "These were test minutes. The old videos stay as they are.") : "A test minute never offers its old video.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center).accessibilityIdentifier("test-note") }
            if done.isEmpty || (stage >= 1 && places.isEmpty) {
                if !test, run.flatMap(\.clips).contains(where: { $0.place.isCopy }) { Text("The old video stays in the app you shared it from.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                Button { app.answered(run, 2) } label: { SymbolLabel("Done", "checkmark") }.buttonStyle(Pill(colour: Look.act, big: true, wide: true)).accessibilityIdentifier("after-close")
            } else if stage == 0 {
                Text(done.count == 1 ? "Show the new video?" : "Show the new videos?").font(Look.heading).multilineTextAlignment(.center).accessibilityIdentifier("question-show")
                HStack(spacing: 8) {
                    Button { app.answered(run, 1) } label: { SymbolLabel("Not now", "arrow.right") }.buttonStyle(Pill(colour: Look.indigo, big: true, wide: true, soft: true)).accessibilityIdentifier("show-no")
                    Button { app.answered(run, 1); app.sheet = .player(done) } label: { SymbolLabel("Show", "play.fill") }.buttonStyle(Pill(colour: Look.act, big: true, wide: true)).disabled(app.renaming).accessibilityIdentifier("show-yes")
                }
            } else {
                let chosen = places.filter { !off.contains($0) }
                if run.contains(where: { $0.askAt != nil }) { Text("You wanted to be asked again.").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).accessibilityIdentifier("asked-again") }
                Text(chosen.count == 1 ? "Remove the old video?" : "Remove \(chosen.count) old videos?").font(Look.heading).multilineTextAlignment(.center).accessibilityIdentifier("question-remove")
                Text(app.whereGoes(chosen)).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center).accessibilityIdentifier("where-goes")
                HStack(spacing: 8) {
                    Button { app.answered(run, 2) } label: { SymbolLabel("Keep old", "archivebox.fill") }.buttonStyle(Pill(colour: Look.act, big: true, wide: true)).disabled(busy).accessibilityIdentifier("remove-no")
                    Button { busy = true; Task { await app.removeOld(run, chosen); busy = false } } label: { SymbolLabel(app.checkingNew ? app.lookingWord : "Remove \(chosen.count)", "trash.fill") }.buttonStyle(Pill(colour: Look.plum, big: true, wide: true)).disabled(chosen.isEmpty || busy || app.renaming).accessibilityIdentifier("remove-yes")
                }
                // 0.8: not sure yet. The old videos stay, and the question comes back tomorrow, in a week or in a month.
                VStack(spacing: 4) {
                    Text("Or ask again").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    // As wide as their words, in the middle; they wrap where the card is narrow.
                    Flow(gap: 6, centred: true) {
                        ForEach(After.Later.allCases) { l in
                            Button { app.askLater(run, l) } label: { SymbolLabel(l.word, l == .tomorrow ? "sunrise.fill" : l == .week ? "calendar" : "calendar.badge.clock") }
                                .buttonStyle(Pill(colour: Look.indigo, soft: true)).disabled(busy).accessibilityIdentifier(l == .week ? "remove-later" : "remove-later-\(l.rawValue)")
                        }
                    }
                }.accessibilityElement(children: .contain).accessibilityIdentifier("ask-again")
            }
        }
        .padding(12).frame(maxWidth: 460).foregroundStyle(Look.text, Look.dim)
        .background(Look.page, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Look.line, lineWidth: 1) }
        .compositingGroup().shadow(color: .black.opacity(0.32), radius: 28, y: 10).padding(10).boxID("after-run")
        // A cut video: what was cut away lives only in the old one, so it is not ticked by itself.
        // Likewise videos joined from HDR: their full colours are only in the old ones.
        // 0.6: and a video whose new one did not keep everything, or looks clearly less sharp.
        // A size that was tried again counts too, though it is on another card.
        // (A size tried again can finish later, while the card is open: its old video is unticked then, once.)
        .onAppear { app.untick(run, unsure(kin)) }
        .onChange(of: unsure(kin)) { _, n in app.untick(run, n) }
    }
    private func unsure(_ kin: [Job]) -> Set<Place> { Set(kin.flatMap { j in j.clips.filter { $0.from > 0 || $0.to != nil || (j.fast ?? 1) > 1 || j.onlyOld != nil || doubt(j) != nil } }.map(\.place)) }
    /// Why the old video of this size is not ticked by itself (0.6), or nil.
    private func doubt(_ j: Job) -> String? {
        guard j.state == .done, let k = j.kept else { return nil }
        return k.lost ? "Not everything was kept: look at the new one first" : k.worse ? "The new one looks less sharp: look at it first" : nil
    }
    private func old(_ p: Place) -> some View {
        let kin = app.kin(run)
        let lapse = kin.contains { j in (j.fast ?? 1) > 1 && j.clips.contains { $0.place == p } }
        let clip = run.flatMap(\.clips).first { $0.place == p }, cut = kin.flatMap(\.clips).contains { $0.place == p && ($0.from > 0 || $0.to != nil) }, only = kin.first { $0.onlyOld != nil && $0.clips.contains { $0.place == p } }?.onlyOld ?? kin.filter { $0.clips.contains { $0.place == p } }.compactMap(doubt).first
        return Button { app.tick(run, p) } label: {
            HStack(spacing: 8) {
                Thumb(place: p, id: clip?.id ?? "")
                VStack(alignment: .leading, spacing: 0) {
                    Text(app.item(at: p).map { app.title($0) } ?? run.first { $0.clips.contains { $0.place == p } }?.name ?? "").font(.body.weight(.semibold)).lineLimit(1)
                    if cut || lapse || only != nil { Text(cut ? "Cut: the ends are only in the old one" : lapse ? "Time-lapse: the whole video is only in the old one" : only ?? "").font(.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 2); Text(Words.size(app.item(at: p)?.facts.bytes ?? Library.bytes(p))).font(.callout.bold()); Tick(on: !off.contains(p))
            }.card(5).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(busy).accessibilityIdentifier("old-row")
    }
}
