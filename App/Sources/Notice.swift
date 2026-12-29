import Foundation
import UserNotifications

/// 0.6: a notice when the queue is done, or when it waits for the charger, shown only while the app is not in front.
/// Everything that talks to the system's notice service runs on its own queue, never on the main thread:
/// that service can be slow to answer (26 Dec 2026, all apps).
enum Notice {
    private static let line = DispatchQueue(label: "com.schabbauer.AMSVideoCompress.notice", qos: .utility)
    /// The system's own question, once. Later calls change nothing.
    static func ask() { line.async { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in } } }
    /// Allowed, refused, or not asked yet.
    static func state() async -> UNAuthorizationStatus {
        await withCheckedContinuation { c in line.async { UNUserNotificationCenter.current().getNotificationSettings { c.resume(returning: $0.authorizationStatus) } } }
    }
    /// One notice at a time: a new one takes the place of the last.
    /// `then` runs on the main thread once the system has taken the notice (or refused it): only after that may the app
    /// give its background time back.
    static func tell(_ title: String, _ body: String, then: (@MainActor @Sendable () -> Void)? = nil) {
        line.async {
            let c = UNMutableNotificationContent(); c.title = title; c.body = body; c.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "queue", content: c, trigger: nil)) { _ in
                if let then { Task { @MainActor in then() } }
            }
        }
    }
    /// 0.7, "Ask again in a week": a notice on that day. It stays until it is answered or taken back.
    static func later(_ id: String, at day: Date, _ title: String, _ body: String) {
        line.async {
            let c = UNMutableNotificationContent(); c.title = title; c.body = body; c.sound = .default
            let t = UNTimeIntervalNotificationTrigger(timeInterval: max(60, day.timeIntervalSinceNow), repeats: false)
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: t)) { _ in }
        }
    }
    static func forget(_ id: String) { line.async { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id]) } }
    /// Set once, when the app starts.
    static let taps = Taps()
    static func listen() { UNUserNotificationCenter.current().delegate = taps }

    /// With the completion handler, called on the main thread: the async form ends the app when a notice is tapped (26 Dec 2026).
    final class Taps: NSObject, UNUserNotificationCenterDelegate {
        /// In front: nothing is shown, the screen itself says it.
        func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification, withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
            DispatchQueue.main.async { done([]) }
        }
        /// A tap opens the app at the queue.
        func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
            DispatchQueue.main.async { NotificationCenter.default.post(name: .showQueue, object: nil); done() }
        }
    }
}
extension Notification.Name { static let showQueue = Notification.Name("showQueue") }
