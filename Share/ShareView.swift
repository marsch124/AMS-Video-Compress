import SwiftUI
import UniformTypeIdentifiers
import VideoCore

/// The small page behind Share › Compress: hands the videos to the app and says so.
@MainActor @Observable
final class Handing {
    enum State: Equatable { case working(Int, Int), ready(Int, bad: Int), failed(String) }
    var state = State.working(0, 1)
    var part = 0.0
    var cannotOpen = false
    @ObservationIgnored var finish: () -> Void = {}
    @ObservationIgnored var open: () -> Void = {}
    @ObservationIgnored private var stopped = false
    @ObservationIgnored private var now: Progress?
    func cancel() { stopped = true; now?.cancel(); finish() }

    func run(_ providers: [NSItemProvider]) async {
        guard let box = Inbox.box() else { state = .failed("The app’s shared folder could not be opened. Open AMS Video Compress once, then try again."); return }
        guard !providers.isEmpty else { state = .failed("There is no video here."); return }
        var good = 0, why = ""
        for (i, p) in providers.enumerated() {
            if stopped { return }
            state = .working(i + 1, providers.count); part = 0
            do { try await hand(p, box); good += 1 } catch { why = error.localizedDescription }
        }
        if stopped { return }
        state = good > 0 ? .ready(good, bad: providers.count - good) : .failed(why)
        #if os(macOS)
        if good == providers.count { open(); finish() }
        #endif
    }
    private func hand(_ p: NSItemProvider, _ box: URL) async throws {
        let name = p.suggestedName ?? ""
        #if os(macOS)
        // A file in Finder stays where it is; the app gets the right to it. So its old one can go to the Trash later.
        if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier), let u = try? await fileURL(p), Walk.isVideo(u), !Inbox.mustCopy(u.path) {
            let held = u.startAccessingSecurityScopedResource(); defer { if held { u.stopAccessingSecurityScopedResource() } }
            if let b = try? u.bookmarkData() { try Inbox.put(bookmark: b, in: box); return }
        }
        #endif
        let type = p.registeredTypeIdentifiers.first { UTType($0)?.conforms(to: .movie) == true } ?? UTType.movie.identifier
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            let g = p.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                // The file is there only until this ends: take it here.
                guard let url else { c.resume(throwing: error ?? CocoaError(.fileReadUnknown)); return }
                do { try Inbox.put(url, name: name.isEmpty ? url.lastPathComponent : name, mayMove: !Inbox.isInLibrary(url.path), in: box); c.resume() } catch { c.resume(throwing: error) }
            }
            now = g
            Task { [weak self] in while !g.isFinished, !g.isCancelled { self?.part = g.fractionCompleted; try? await Task.sleep(for: .milliseconds(150)) } }
        }
    }
    #if os(macOS)
    private func fileURL(_ p: NSItemProvider) async throws -> URL? {
        try await withCheckedThrowingContinuation { c in _ = p.loadObject(ofClass: URL.self) { u, e in if let e { c.resume(throwing: e) } else { c.resume(returning: u) } } }
    }
    #endif
}

struct ShareView: View {
    @Bindable var h: Handing
    private let blue = Color(red: 0x08 / 255, green: 0x78 / 255, blue: 0xB8 / 255)
    var body: some View {
        VStack(spacing: 12) {
            switch h.state {
            case .working(let i, let n):
                Label(n > 1 ? "Taking video \(i) of \(n)" : "Taking the video", systemImage: "film.stack").font(.headline)
                ProgressView(value: h.part).tint(blue)
                button("Cancel", "xmark", false, "share-cancel") { h.cancel() }.keyboardShortcut(.cancelAction)
            case .ready(let n, let bad):
                Label(n == 1 ? "1 video is ready in the app" : "\(n) videos are ready in the app", systemImage: "checkmark.circle.fill").font(.headline).accessibilityIdentifier("share-ready")
                if bad > 0 { Text("\(bad) could not be taken.").font(.subheadline) }
                if h.cannotOpen { Text("Open AMS Video Compress from the Home Screen to choose a size.").font(.subheadline).multilineTextAlignment(.center) }
                HStack(spacing: 8) {
                    button("Done", "checkmark", h.cannotOpen, "share-done") { h.finish() }
                    if !h.cannotOpen { button("Choose a size", "arrow.right", true, "share-open") { h.open() } }
                }
            case .failed(let s):
                Label("Not taken", systemImage: "exclamationmark.triangle.fill").font(.headline).foregroundStyle(.red)
                Text(s).font(.subheadline).multilineTextAlignment(.center)
                button("Done", "checkmark", true, "share-done") { h.finish() }.keyboardShortcut(.cancelAction)
            }
        }.padding(16).frame(maxWidth: 420)
    }
    private func button(_ t: String, _ s: String, _ full: Bool, _ id: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 5) { Image(systemName: s).imageScale(.large); Text(t) }.font(.headline).frame(maxWidth: .infinity).padding(.vertical, 9)
                .foregroundStyle(full ? .white : blue)
                .background { if full { RoundedRectangle(cornerRadius: 12).fill(blue) } else { RoundedRectangle(cornerRadius: 12).strokeBorder(blue, lineWidth: 2) } }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier(id)
    }
}
