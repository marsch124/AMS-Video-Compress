import SwiftUI
import UniformTypeIdentifiers

private func videos(_ c: NSExtensionContext?) -> [NSItemProvider] {
    ((c?.inputItems as? [NSExtensionItem]) ?? []).flatMap { $0.attachments ?? [] }.filter { p in
        p.hasItemConformingToTypeIdentifier(UTType.movie.identifier) || p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
    }
}

#if os(macOS)
import AppKit

final class ShareViewController: NSViewController {
    private let h = Handing()
    override func loadView() {
        let v = NSHostingView(rootView: ShareView(h: h).frame(width: 400)); view = v
        preferredContentSize = NSSize(width: 400, height: 150)
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        h.finish = { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }
        h.open = { [weak self] in
            // <the app>/Contents/PlugIns/<this>.appex
            let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) { running, _ in
                Task { @MainActor in if running != nil { self?.h.finish() } else { self?.h.cannotOpen = true } }
            }
        }
        let p = videos(extensionContext); Task { await h.run(p) }
    }
}
#else
import UIKit

final class ShareViewController: UIViewController {
    private let h = Handing()
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let c = UIHostingController(rootView: ShareView(h: h)); addChild(c); view.addSubview(c.view); c.didMove(toParent: self)
        c.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([c.view.topAnchor.constraint(equalTo: view.topAnchor), c.view.bottomAnchor.constraint(equalTo: view.bottomAnchor), c.view.leadingAnchor.constraint(equalTo: view.leadingAnchor), c.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
        isModalInPresentation = true
        h.finish = { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }
        h.open = { [weak self] in self?.openApp() }
        let p = videos(extensionContext); Task { await h.run(p) }
    }
    /// The system has no promised way from here into the app. Where it refuses, the page says how to go on.
    private func openApp() {
        let url = URL(string: "amsvideocompress://shared")!
        var r: UIResponder? = self
        while let one = r { if let a = one as? UIApplication { a.open(url, options: [:]) { [weak self] ok in if ok { self?.h.finish() } else { self?.h.cannotOpen = true } }; return }; r = one.next }
        h.cannotOpen = true
    }
}
#endif
