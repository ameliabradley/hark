import AppKit
import EventKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let prefs = Preferences.shared
    private let store = EventStore()
    private let focus = FocusMonitor()

    private let notifications = NotificationPresenter()

    private var audio: AudioEngine!
    private var scheduler: EventScheduler!
    private var presenter: OverlayPresenter!
    private var statusBar: StatusBarController!
    private var settings: SettingsWindowController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        audio = AudioEngine(prefs: prefs)
        presenter = OverlayPresenter(audio: audio, prefs: prefs)
        scheduler = EventScheduler(store: store, prefs: prefs)
        statusBar = StatusBarController(store: store, prefs: prefs, scheduler: scheduler)
        settings = SettingsWindowController(prefs: prefs, store: store)

        scheduler.focusActiveProvider = { [weak self] in self?.focus.isFocused ?? false }
        scheduler.onFire = { [weak self] alerts in
            self?.deliver(alerts)
        }
        scheduler.onPlanChanged = { [weak self] in
            self?.statusBar.refresh()
            // Stages can gain a notification style at any time from the
            // settings window; ask for permission the first time that happens
            // rather than prompting on launch for a config that never needs it.
            self?.ensureNotificationAuthorizationIfNeeded()
        }
        presenter.onSnooze = { [weak self] events in
            self?.snooze(events, by: 5 * 60)
        }
        statusBar.onTestAlert = { [weak self] in self?.presentTestAlert() }
        statusBar.onOpenSettings = { [weak self] in self?.settings.show() }
        settings.onTestAlert = { [weak self] in self?.presentTestAlert() }
        settings.onPreviewSound = { [weak self] in self?.audio.preview() }

        focus.start()

        Task { @MainActor in
            let granted = await store.requestAccess()
            scheduler.start()
            statusBar.refresh()

            // With no calendars selected the app would sit there silently
            // doing nothing, so show the user where to fix that.
            if granted, prefs.enabledCalendarIDs.isEmpty {
                settings.show()
            }
        }
    }

    /// Routes a batch of simultaneous alerts to the presentation each stage
    /// asked for. Full-screen alerts are combined into one overlay; the other
    /// styles don't occlude anything, so they're delivered individually.
    private func deliver(_ alerts: [PlannedAlert]) {
        let fullScreen = alerts.filter { $0.style == .fullScreen }
        if !fullScreen.isEmpty {
            presenter.present(fullScreen.map(AlertEvent.init(alert:)))
        }
        for alert in alerts where alert.style == .notification {
            notifications.post(AlertEvent(alert: alert))
        }
        // Several menu-bar stages at once: lead with the soonest meeting.
        if let soonest = alerts.filter({ $0.style == .menuBar })
            .min(by: { $0.occurrence < $1.occurrence }) {
            statusBar.flagAttention(title: soonest.title, until: soonest.occurrence)
        }
    }

    private func ensureNotificationAuthorizationIfNeeded() {
        guard prefs.alertStages.contains(where: { $0.style == .notification }) else { return }
        Task { await notifications.requestAuthorization() }
    }

    private func snooze(_ events: [AlertEvent], by interval: TimeInterval) {
        guard !events.isEmpty else { return }
        Log.overlay.notice("snoozed \(events.count, privacy: .public) meeting(s) for \(Int(interval), privacy: .public)s")
        DispatchQueue.main.asyncAfter(deadline: .now() + interval) { [weak self] in
            // Don't re-raise meetings that have since started — a snooze is a
            // request to be reminded before, not a reminder you're late.
            let stillUpcoming = events.filter { $0.startDate > Date() }
            guard !stillUpcoming.isEmpty else {
                Log.overlay.info("snooze elapsed; all meetings already started")
                return
            }
            self?.presenter.present(stillUpcoming)
        }
    }

    private func presentTestAlert() {
        let event = EKEvent(eventStore: store.ek)
        event.title = "Test alert"
        event.startDate = Date().addingTimeInterval(60)
        event.endDate = Date().addingTimeInterval(30 * 60)
        event.url = URL(string: "https://meet.google.com/")
        let alert = PlannedAlert(
            eventID: "hark.test",
            occurrence: event.startDate,
            leadSeconds: 60,
            style: .fullScreen,
            fireDate: Date(),
            title: event.title,
            event: event
        )
        presenter.present([AlertEvent(alert: alert)])
    }

    func applicationWillTerminate(_ notification: Notification) {
        audio.stop()
    }
}
