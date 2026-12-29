import SwiftUI
import VideoCore

// 0.9, his pick 1 of 29 Dec 2026: "Check this Mac". (Groundwork only: the page is built in its own lane.)

/// Settings › Check this Mac.
struct CheckSheet: View {
    /// What the last check found, for the row in Settings; nil = never run.
    static var last: String? { UserDefaults.standard.string(forKey: "lastCheck") }
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 7) { DoneHead(title: "Check this \(Library.deviceWord)", id: "check-done") { dismiss() }; Spacer(minLength: 0) }.paper().macSheet(560, 520).boxID("check")
    }
}
