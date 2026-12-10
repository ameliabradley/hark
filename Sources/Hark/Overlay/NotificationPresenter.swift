import Foundation
import UserNotifications

/// Non-blocking banner alerts, for stages that shouldn't take the screen.
@MainActor
final class NotificationPresenter {
    private var authorized = false
    private var checked = false

    /// `UNUserNotificationCenter.current()` traps when the process has no
    /// bundle, which is the case if someone runs the raw SPM binary instead
    /// of Hark.app. Degrade quietly rather than crashing.
    private var isAvailable: Bool { Bundle.main.bundleIdentifier != nil }

    func requestAuthorization() async {
        guard isAvailable, !checked else { return }
        checked = true
        do {
            authorized = try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound])
            Log.overlay.notice("notification authorization: \(self.authorized, privacy: .public)")
        } catch {
            authorized = false
            Log.overlay.error("notification authorization failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func post(_ event: AlertEvent) {
        guard isAvailable else {
            Log.overlay.error("cannot post notification — no bundle identifier")
            return
        }
        guard authorized else {
            Log.overlay.notice("notification suppressed — not authorized in System Settings")
            return
        }

        let content = UNMutableNotificationContent()
        content.title = event.title
        content.body = bodyText(for: event)
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil // deliver immediately
        )
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                Log.overlay.error("notification delivery failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        Log.overlay.notice("posted notification for '\(event.title, privacy: .public)'")
    }

    private func bodyText(for event: AlertEvent) -> String {
        let minutes = max(0, Int((event.startDate.timeIntervalSinceNow / 60).rounded()))
        let when = minutes <= 0 ? "starting now" : "in \(minutes) min"
        if let service = event.serviceName {
            return "\(when) · \(service)"
        }
        if let location = event.location {
            return "\(when) · \(location)"
        }
        return when
    }
}
