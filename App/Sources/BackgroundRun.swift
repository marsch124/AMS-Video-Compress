#if os(iOS)
import BackgroundTasks
import Foundation

/// Lets the queue go on when the app is left (iOS 26), with its progress on the Lock Screen.
/// If the system says no, the queue simply waits until the app is open again.
@MainActor
final class BackgroundRun {
    static let shared = BackgroundRun()
    private let id = "com.schabbauer.AMSVideoCompress.queue"
    private var task: BGContinuedProcessingTask?
    private weak var model: AppModel?
    private var registered = false

    func begin(_ model: AppModel) {
        self.model = model
        if !registered {
            registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { t in
                MainActor.assumeIsolated {
                    guard let t = t as? BGContinuedProcessingTask else { return }
                    guard let m = BackgroundRun.shared.model, m.open > 0 else { t.setTaskCompleted(success: true); return }
                    BackgroundRun.shared.task = t
                    t.progress.totalUnitCount = 100_000
                    t.expirationHandler = { Task { @MainActor in BackgroundRun.shared.model?.systemPause(); BackgroundRun.shared.end(done: false) } }
                }
            }
        }
        guard task == nil else { return }
        let r = BGContinuedProcessingTaskRequest(identifier: id, title: "Making videos smaller", subtitle: "Starting")
        r.strategy = .queue
        try? BGTaskScheduler.shared.submit(r)
    }
    /// `part`: how far the running ones are, added up (two half-made videos = 1). `left`: "about 4 min left" (0.6).
    func tell(name: String, running: Int, waiting: Int, done: Int, all: Int, part: Double, left: String?) {
        guard let task else { return }
        task.progress.completedUnitCount = Int64((Double(done) + part) / Double(max(all, 1)) * 100_000)
        task.updateTitle(name, subtitle: [waiting == 0 ? (running > 1 ? "The last \(running)" : "The last one") : "\(waiting) more waiting", left].compactMap { $0 }.joined(separator: " · "))
    }
    func end(done: Bool) { task?.setTaskCompleted(success: done); task = nil }
}
#endif
