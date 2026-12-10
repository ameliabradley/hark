import Foundation
import Intents

/// Reports whether a Focus mode is currently active.
///
/// Only consulted when the user has opted in via `suppressDuringFocus`.
/// If authorization is denied we report "not focused", which fails toward
/// showing the alert rather than silently swallowing it.
@MainActor
final class FocusMonitor {
    private(set) var isFocused = false

    func start() {
        INFocusStatusCenter.default.requestAuthorization { [weak self] status in
            Task { @MainActor in
                guard status == .authorized else {
                    Log.scheduler.notice("focus status not authorized — treating as not focused")
                    return
                }
                self?.refresh()
            }
        }
        NotificationCenter.default.addObserver(
            forName: NSNotification.Name("INFocusStatusDidChangeNotification"),
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        isFocused = INFocusStatusCenter.default.focusStatus.isFocused ?? false
    }
}
