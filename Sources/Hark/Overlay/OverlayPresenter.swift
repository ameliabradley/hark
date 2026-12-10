import AppKit
import SwiftUI

@MainActor
final class OverlayPresenter {
    private var windows: [OverlayWindow] = []
    private var autoDismissTimer: Timer?
    private let audio: AudioEngine
    private let prefs: Preferences

    /// Everything currently on screen, soonest meeting first.
    private(set) var current: [AlertEvent] = []

    /// Set when an alert is snoozed, so the caller can re-present it later.
    var onSnooze: (([AlertEvent]) -> Void)?

    var isPresenting: Bool { !windows.isEmpty }

    init(audio: AudioEngine, prefs: Preferences) {
        self.audio = audio
        self.prefs = prefs
    }

    /// Shows one or more meetings in a single overlay.
    ///
    /// Merges with whatever is already on screen rather than replacing it. A
    /// second meeting must never silently displace the first — that is the
    /// same class of failure as never alerting at all, just harder to notice.
    func present(_ events: [AlertEvent]) {
        guard !events.isEmpty else { return }

        var merged = current
        for event in events where !merged.contains(where: { $0.id == event.id }) {
            merged.append(event)
        }
        merged.sort { $0.startDate < $1.startDate }

        let isNew = !isPresenting
        current = merged
        rebuildWindows()

        // Only restart the sound for a genuinely new alert; a meeting joining
        // an overlay you're already looking at shouldn't reset the klaxon.
        if isNew {
            audio.startAlerting()
        }
        scheduleAutoDismiss()

        Log.overlay.notice("presenting \(self.current.count, privacy: .public) meeting(s) on \(self.windows.count, privacy: .public) screen(s)")
    }

    func dismiss() {
        autoDismissTimer?.invalidate()
        autoDismissTimer = nil
        current = []
        guard !windows.isEmpty else { return }
        audio.stop()
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
        }
        windows.removeAll()
        Log.overlay.info("overlay dismissed")
    }

    // MARK: - Windows

    private func rebuildWindows() {
        let view = OverlayView(
            events: current,
            onJoin: { [weak self] event in
                if let url = event.joinURL { NSWorkspace.shared.open(url) }
                self?.remove(event)
            },
            onSnooze: { [weak self] in
                guard let self else { return }
                let snoozed = self.current
                self.dismiss()
                self.onSnooze?(snoozed)
            },
            onDismiss: { [weak self] in self?.dismiss() }
        )

        // Reuse existing windows when the batch grows, so joining a second
        // meeting doesn't flash the whole overlay.
        if windows.isEmpty {
            for screen in NSScreen.screens {
                let window = OverlayWindow(screen: screen)
                window.contentView = NSHostingView(rootView: view)
                window.alphaValue = 0
                window.makeKeyAndOrderFront(nil)
                windows.append(window)
            }
            NSApp.activate(ignoringOtherApps: true)
            // A short fade rather than a hard cut: still impossible to miss,
            // but it doesn't feel like the display just failed.
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                for window in windows {
                    window.animator().alphaValue = 1
                }
            }
        } else {
            for window in windows {
                window.contentView = NSHostingView(rootView: view)
            }
        }
    }

    /// Joining one meeting of a batch shouldn't dismiss the others.
    private func remove(_ event: AlertEvent) {
        current.removeAll { $0.id == event.id }
        if current.isEmpty {
            dismiss()
        } else {
            rebuildWindows()
            Log.overlay.info("joined one meeting; \(self.current.count, privacy: .public) still showing")
        }
    }

    /// Takes the alert down once every meeting in it has begun.
    private func scheduleAutoDismiss() {
        autoDismissTimer?.invalidate()
        autoDismissTimer = nil
        guard prefs.autoDismissAtStart else { return }
        guard let latest = current.map(\.startDate).max() else { return }
        let delay = latest.timeIntervalSinceNow
        guard delay > 0 else { return }
        autoDismissTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor in
                Log.overlay.info("auto-dismissed at meeting start")
                self?.dismiss()
            }
        }
    }
}
