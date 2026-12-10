import AppKit
import EventKit
import Foundation

struct PlannedAlert {
    let eventID: String
    let occurrence: Date
    let leadSeconds: Int
    let style: AlertStyle
    let fireDate: Date
    let title: String
    let event: EKEvent

    /// Stable across rebuilds, unique per (occurrence, lead time).
    ///
    /// Keyed on the lead rather than the stage's UUID so that editing a
    /// stage's style doesn't resurrect an alert that already fired.
    var key: String { "\(eventID)@\(Int(occurrence.timeIntervalSince1970))#\(leadSeconds)" }
}

extension PlannedAlert: AlertTiming {}

/// Decides when alerts fire, and makes sure they actually do.
///
/// Three independent mechanisms, because this is the part that must not fail:
///
///  1. A precise `DispatchSourceTimer` armed at the next alert's exact moment.
///  2. A 30-second heartbeat that sweeps for anything overdue. If the precise
///     timer is ever delayed, coalesced, or lost, the heartbeat still catches it.
///  3. Catch-up on rebuild: an alert whose moment has passed but whose meeting
///     has *not yet started* fires immediately rather than being discarded.
///
/// (3) is the important one. A lead time is a request to be told before a
/// meeting — being told four minutes late is useful; being told nothing is not.
@MainActor
final class EventScheduler {
    private let store: EventStore
    private let prefs: Preferences

    private(set) var plan: [PlannedAlert] = []
    private var firedKeys: Set<String> = []

    private var preciseTimer: DispatchSourceTimer?
    private var heartbeatTimer: DispatchSourceTimer?
    private var rebuildWorkItem: DispatchWorkItem?

    /// How far ahead to plan. Comfortably more than a day so an overnight
    /// run still has tomorrow morning's meetings armed.
    private let horizon: TimeInterval = 26 * 60 * 60
    private let heartbeatInterval: TimeInterval = 30

    /// Delivers every alert that came due at the same moment in one call.
    /// Never a single alert at a time — see `AlertSweep.partition`.
    var onFire: (([PlannedAlert]) -> Void)?
    var onPlanChanged: (() -> Void)?
    var focusActiveProvider: () -> Bool = { false }

    init(store: EventStore, prefs: Preferences) {
        self.store = store
        self.prefs = prefs
    }

    func start() {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(externalChange),
                           name: .EKEventStoreChanged, object: store.ek)
        center.addObserver(self, selector: #selector(externalChange),
                           name: UserDefaults.didChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(externalChange),
                           name: .NSSystemClockDidChange, object: nil)

        // Timers do not fire while the machine is asleep. Rebuilding on wake
        // re-arms everything and lets catch-up handle anything slept through.
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(externalChange),
            name: NSWorkspace.didWakeNotification, object: nil)

        startHeartbeat()
        rebuild()
    }

    @objc private func externalChange() {
        setNeedsRebuild()
    }

    /// Coalesces rebuild requests.
    ///
    /// `UserDefaults.didChangeNotification` fires on every keystroke in the
    /// settings window's text fields, and a calendar sync can emit a burst of
    /// store-changed notifications. Without this, each one triggers a full
    /// refetch of a day's events.
    private func setNeedsRebuild() {
        rebuildWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.rebuild() }
        rebuildWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    // MARK: - Planning

    func rebuild() {
        guard store.accessGranted else {
            Log.scheduler.notice("rebuild skipped — no calendar access")
            return
        }
        let now = Date()
        let events = store.events(from: now.addingTimeInterval(-3600),
                                  to: now.addingTimeInterval(horizon),
                                  prefs: prefs)
        let stages = prefs.alertStages
        let rules = prefs.ruleSet()
        let focusActive = focusActiveProvider()

        var built: [PlannedAlert] = []
        for event in events {
            guard let start = event.startDate else { continue }
            let decision = RulesEngine.decide(event: event, rules: rules,
                                              now: start, focusActive: focusActive)
            guard decision.isFire else {
                if case .skip(let reason) = decision {
                    Log.rules.info("skip '\(event.title ?? "untitled", privacy: .public)' — \(reason, privacy: .public)")
                }
                continue
            }
            let id = event.eventIdentifier ?? "\(event.title ?? "untitled")-\(start.timeIntervalSince1970)"
            for stage in stages {
                built.append(PlannedAlert(
                    eventID: id,
                    occurrence: start,
                    leadSeconds: stage.leadSeconds,
                    style: stage.style,
                    fireDate: start.addingTimeInterval(-TimeInterval(stage.leadSeconds)),
                    title: event.title ?? "Untitled event",
                    event: event
                ))
            }
        }

        plan = built.sorted { $0.fireDate < $1.fireDate }
        pruneFiredKeys(now: now)

        Log.scheduler.notice("plan rebuilt: \(self.plan.count, privacy: .public) alerts across \(events.count, privacy: .public) events")

        sweep(now: now)
        armPreciseTimer()
        onPlanChanged?()
    }

    private func pruneFiredKeys(now: Date) {
        let live = Set(plan.map(\.key))
        firedKeys = firedKeys.intersection(live)
    }

    // MARK: - Firing

    /// Fires everything that is due *together*, including anything already
    /// overdue whose meeting has not yet started.
    private func sweep(now: Date = Date()) {
        let result = AlertSweep.partition(plan, fired: firedKeys, now: now)

        for alert in result.expired {
            firedKeys.insert(alert.key)
            Log.scheduler.info("expired '\(alert.title, privacy: .public)' — meeting already started")
        }
        guard !result.due.isEmpty else { return }

        for alert in result.due {
            firedKeys.insert(alert.key)
            let lateBy = now.timeIntervalSince(alert.fireDate)
            if lateBy > 1 {
                Log.scheduler.notice("catch-up fire '\(alert.title, privacy: .public)' (\(Int(lateBy), privacy: .public)s late)")
            }
            Log.scheduler.notice("FIRE [\(alert.style.rawValue, privacy: .public)] '\(alert.title, privacy: .public)' at lead \(alert.leadSeconds, privacy: .public)s")
        }
        if result.due.count > 1 {
            Log.scheduler.notice("batched \(result.due.count, privacy: .public) simultaneous alerts")
        }
        onFire?(result.due)
    }

    // MARK: - Timers

    private var nextPending: PlannedAlert? {
        let now = Date()
        return plan.first { !firedKeys.contains($0.key) && $0.fireDate > now }
    }

    private func armPreciseTimer() {
        preciseTimer?.cancel()
        preciseTimer = nil

        guard let next = nextPending else {
            Log.scheduler.info("no pending alerts to arm")
            return
        }
        let delay = max(0, next.fireDate.timeIntervalSinceNow)
        let timer = DispatchSource.makeTimerSource(queue: .main)
        // Zero leeway: this is the whole point of the app.
        timer.schedule(deadline: .now() + delay, leeway: .milliseconds(50))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.sweep()
            self.armPreciseTimer()
            self.onPlanChanged?()
        }
        timer.resume()
        preciseTimer = timer

        Log.scheduler.notice("armed '\(next.title, privacy: .public)' in \(Int(delay), privacy: .public)s")
    }

    private func startHeartbeat() {
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + heartbeatInterval,
                       repeating: heartbeatInterval,
                       leeway: .seconds(1))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.sweep()
            if self.preciseTimer == nil { self.armPreciseTimer() }
            self.onPlanChanged?()
        }
        timer.resume()
        heartbeatTimer = timer
    }

    // MARK: - Display

    var nextAlert: PlannedAlert? { nextPending }

    var nextEventStart: Date? {
        let now = Date()
        return plan.map(\.occurrence).filter { $0 > now }.min()
    }
}
