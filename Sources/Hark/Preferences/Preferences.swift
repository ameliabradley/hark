import Combine
import Foundation

/// Settings store.
///
/// The *defaults* here are deliberate — see the notes on each one.
///
/// `ObservableObject` with hand-written `objectWillChange.send()` in each
/// setter, rather than `@Published`: the backing store is UserDefaults, so
/// there is no stored property to publish. SwiftUI still gets real two-way
/// bindings via `$prefs.someSetting`.
@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()

    private let defaults: UserDefaults

    enum Key {
        static let enabledCalendarIDs = "enabledCalendarIDs"
        static let leadTimesSeconds = "leadTimesSeconds"
        static let skipDeclined = "skipDeclined"
        static let skipNoAttendees = "skipNoAttendees"
        static let skipNoJoinURL = "skipNoJoinURL"
        static let titleBlocklist = "titleBlocklist"
        static let workHoursEnabled = "workHoursEnabled"
        static let workHoursStartMinute = "workHoursStartMinute"
        static let workHoursEndMinute = "workHoursEndMinute"
        static let workHoursDays = "workHoursDays"
        static let suppressDuringFocus = "suppressDuringFocus"
        static let autoDismissAtStart = "autoDismissAtStart"

        // Hark-specific.
        static let alertStages = "alertStages"
        static let alertSoundEnabled = "alertSoundEnabled"
        static let alertSoundName = "alertSoundName"
    }


    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            // One alert, one minute out. Reliability is the scheduler's job
            // (precise timer + heartbeat sweep + catch-up on rebuild), not
            // something to buy with extra interruptions. See AlertStage.
            //
            // A flat list of leads, kept only so older configurations still
            // open; `alertStages` is the real source of truth and is migrated
            // from this on first read.
            Key.leadTimesSeconds: [60],

            Key.skipDeclined: true,
            Key.skipNoAttendees: false,
            Key.skipNoJoinURL: false,
            Key.titleBlocklist: "",

            // Off by default. A work-hours filter that is on by default is a
            // filter that silently eats alerts before the user knows it
            // exists. Opt in to it.
            Key.workHoursEnabled: false,
            Key.workHoursStartMinute: 9 * 60,
            Key.workHoursEndMinute: 17 * 60,
            Key.workHoursDays: [2, 3, 4, 5, 6], // Calendar weekday numbers, Mon–Fri

            Key.suppressDuringFocus: false,
            Key.autoDismissAtStart: false,

            Key.alertSoundEnabled: true,
            Key.alertSoundName: "Submarine",
        ])
    }

    private func write(_ value: Any, _ key: String) {
        objectWillChange.send()
        defaults.set(value, forKey: key)
    }

    // MARK: - Calendars

    var enabledCalendarIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.enabledCalendarIDs) ?? []) }
        set { write(Array(newValue), Key.enabledCalendarIDs) }
    }

    func isCalendarEnabled(_ id: String) -> Bool {
        enabledCalendarIDs.contains(id)
    }

    func setCalendar(_ id: String, enabled: Bool) {
        var ids = enabledCalendarIDs
        if enabled { ids.insert(id) } else { ids.remove(id) }
        enabledCalendarIDs = ids
    }

    // MARK: - Lead times

    /// Descending, de-duplicated, positive. The scheduler relies on this.
    var leadTimesSeconds: [Int] {
        get {
            let raw = defaults.array(forKey: Key.leadTimesSeconds) as? [Int] ?? [60]
            return Array(Set(raw.filter { $0 > 0 })).sorted(by: >)
        }
        set { write(Array(Set(newValue.filter { $0 > 0 })).sorted(by: >), Key.leadTimesSeconds) }
    }

    // MARK: - Alert stages

    /// The real scheduling configuration: any number of stages, each with its
    /// own lead time and style. Sorted earliest-warning-first.
    ///
    /// Stored as JSON under its own key. When that key is absent — a fresh
    /// install, or a configuration written before stages existed — it is
    /// derived from `leadTimesSeconds` by `migratedStages()`.
    var alertStages: [AlertStage] {
        get {
            guard let data = defaults.data(forKey: Key.alertStages),
                  let decoded = try? JSONDecoder().decode([AlertStage].self, from: data),
                  !decoded.isEmpty else {
                return migratedStages()
            }
            return decoded.sorted { $0.leadSeconds > $1.leadSeconds }
        }
        set {
            // One stage per lead time: the scheduler de-duplicates fired
            // alerts by lead, so two stages at the same offset would collide.
            var seen = Set<Int>()
            let cleaned = newValue
                .filter { $0.leadSeconds > 0 && seen.insert($0.leadSeconds).inserted }
                .sorted { $0.leadSeconds > $1.leadSeconds }
            guard let data = try? JSONEncoder().encode(cleaned) else { return }
            write(data, Key.alertStages)
        }
    }

    /// Builds stages from the older flat lead list.
    ///
    /// The nearest alert becomes the full-screen one; anything earlier becomes
    /// a notification. Someone who configured a 30-minute heads-up wanted to
    /// know, not to have their screen taken over half an hour early.
    private func migratedStages() -> [AlertStage] {
        let leads = leadTimesSeconds
        guard !leads.isEmpty else { return AlertStage.defaultStages }
        return leads.enumerated().map { index, seconds in
            // Identity must be stable across reads: this runs on every access
            // until the user writes a configuration of their own.
            AlertStage(id: AlertStage.stableID(forLead: seconds),
                       leadSeconds: seconds,
                       style: index == leads.count - 1 ? .fullScreen : .notification)
        }
    }

    func addStage() {
        var stages = alertStages
        // Pick a lead that isn't taken, working outward from the current earliest.
        let used = Set(stages.map(\.leadSeconds))
        let next = AlertStage.leadChoices.first { !used.contains($0) }
            ?? ((stages.map(\.leadSeconds).max() ?? 60) + 300)
        stages.append(AlertStage(leadSeconds: next,
                                 style: used.isEmpty ? .fullScreen : .notification))
        alertStages = stages
    }

    func removeStage(_ id: UUID) {
        alertStages = alertStages.filter { $0.id != id }
    }

    func updateStage(_ id: UUID, leadSeconds: Int? = nil, style: AlertStyle? = nil) {
        var stages = alertStages
        guard let index = stages.firstIndex(where: { $0.id == id }) else { return }
        if let leadSeconds { stages[index].leadSeconds = leadSeconds }
        if let style { stages[index].style = style }
        alertStages = stages
    }

    // MARK: - Rules

    var skipDeclined: Bool {
        get { defaults.bool(forKey: Key.skipDeclined) }
        set { write(newValue, Key.skipDeclined) }
    }

    var skipNoAttendees: Bool {
        get { defaults.bool(forKey: Key.skipNoAttendees) }
        set { write(newValue, Key.skipNoAttendees) }
    }

    var skipNoJoinURL: Bool {
        get { defaults.bool(forKey: Key.skipNoJoinURL) }
        set { write(newValue, Key.skipNoJoinURL) }
    }

    /// Raw comma-separated text, as typed by the user.
    var titleBlocklistRaw: String {
        get { defaults.string(forKey: Key.titleBlocklist) ?? "" }
        set { write(newValue, Key.titleBlocklist) }
    }

    /// Parsed, lowercased, empties dropped.
    var titleBlocklist: [String] {
        titleBlocklistRaw
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
    }

    // MARK: - Work hours

    var workHoursEnabled: Bool {
        get { defaults.bool(forKey: Key.workHoursEnabled) }
        set { write(newValue, Key.workHoursEnabled) }
    }

    var workHoursStartMinute: Int {
        get { defaults.integer(forKey: Key.workHoursStartMinute) }
        set { write(newValue, Key.workHoursStartMinute) }
    }

    var workHoursEndMinute: Int {
        get { defaults.integer(forKey: Key.workHoursEndMinute) }
        set { write(newValue, Key.workHoursEndMinute) }
    }

    var workHoursDays: Set<Int> {
        get { Set(defaults.array(forKey: Key.workHoursDays) as? [Int] ?? [2, 3, 4, 5, 6]) }
        set { write(Array(newValue).sorted(), Key.workHoursDays) }
    }

    func setWorkDay(_ weekday: Int, enabled: Bool) {
        var days = workHoursDays
        if enabled { days.insert(weekday) } else { days.remove(weekday) }
        workHoursDays = days
    }

    // MARK: - Behaviour

    var suppressDuringFocus: Bool {
        get { defaults.bool(forKey: Key.suppressDuringFocus) }
        set { write(newValue, Key.suppressDuringFocus) }
    }

    var autoDismissAtStart: Bool {
        get { defaults.bool(forKey: Key.autoDismissAtStart) }
        set { write(newValue, Key.autoDismissAtStart) }
    }

    var alertSoundEnabled: Bool {
        get { defaults.bool(forKey: Key.alertSoundEnabled) }
        set { write(newValue, Key.alertSoundEnabled) }
    }

    var alertSoundName: String {
        get { defaults.string(forKey: Key.alertSoundName) ?? "Submarine" }
        set { write(newValue, Key.alertSoundName) }
    }

    // MARK: - Snapshot

    /// Immutable snapshot handed to the (non-isolated, pure) rules engine.
    func ruleSet() -> RuleSet {
        RuleSet(
            enabledCalendarIDs: enabledCalendarIDs,
            skipDeclined: skipDeclined,
            skipNoAttendees: skipNoAttendees,
            skipNoJoinURL: skipNoJoinURL,
            titleBlocklist: titleBlocklist,
            suppressDuringFocus: suppressDuringFocus,
            workHoursEnabled: workHoursEnabled,
            workHoursStartMinute: workHoursStartMinute,
            workHoursEndMinute: workHoursEndMinute,
            workHoursDays: workHoursDays
        )
    }
}
