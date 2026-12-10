import EventKit
import Foundation

/// An immutable snapshot of the filtering rules.
///
/// `Preferences` is main-actor isolated because it is UI-bound. The rules
/// engine is not, and must not be: it is pure, deterministic, and unit
/// testable without touching UserDefaults or hopping actors.
struct RuleSet: Sendable, Equatable {
    var enabledCalendarIDs: Set<String> = []
    var skipDeclined: Bool = true
    var skipNoAttendees: Bool = false
    var skipNoJoinURL: Bool = false
    var titleBlocklist: [String] = []
    var suppressDuringFocus: Bool = false
    var workHoursEnabled: Bool = false
    var workHoursStartMinute: Int = 9 * 60
    var workHoursEndMinute: Int = 17 * 60
    var workHoursDays: Set<Int> = [2, 3, 4, 5, 6]
}

enum RuleDecision: Equatable {
    case fire
    case skip(reason: String)

    var isFire: Bool { self == .fire }
}

/// Decides whether a given event deserves an alert.
///
/// Every rejection carries a human-readable reason. The caller logs it, so
/// "why didn't it go off?" is answerable from `log show` instead of guesswork.
enum RulesEngine {

    static func decide(
        event: EKEvent,
        rules: RuleSet,
        now: Date,
        focusActive: Bool,
        calendar: Calendar = .current
    ) -> RuleDecision {

        if event.isAllDay {
            return .skip(reason: "all-day event")
        }
        if event.status == .canceled {
            return .skip(reason: "event cancelled")
        }
        guard let calendarID = event.calendar?.calendarIdentifier,
              rules.enabledCalendarIDs.contains(calendarID) else {
            return .skip(reason: "calendar not enabled")
        }
        if rules.skipDeclined, isDeclinedBySelf(event) {
            return .skip(reason: "declined by you")
        }
        if rules.skipNoAttendees, (event.attendees?.count ?? 0) < 2 {
            return .skip(reason: "no other attendees")
        }
        if rules.skipNoJoinURL, MeetingServices.joinURL(for: event) == nil {
            return .skip(reason: "no meeting URL")
        }
        if let title = event.title?.lowercased(),
           let hit = rules.titleBlocklist.first(where: { title.contains($0) }) {
            return .skip(reason: "title matches blocklist entry '\(hit)'")
        }
        if rules.suppressDuringFocus, focusActive {
            return .skip(reason: "Focus mode active")
        }
        if rules.workHoursEnabled, !isWithinWorkHours(now, rules: rules, calendar: calendar) {
            return .skip(reason: "outside work hours")
        }
        return .fire
    }

    /// Work hours are evaluated in the user's *local* calendar and time zone.
    ///
    /// `Calendar.current` carries the system time zone, so `.hour` yields
    /// local wall-clock time. Comparing a UTC hour against a local 9-to-5
    /// window would suppress every afternoon meeting west of Greenwich —
    /// exactly the kind of silent failure this app exists to avoid.
    static func isWithinWorkHours(
        _ date: Date,
        rules: RuleSet,
        calendar: Calendar = .current
    ) -> Bool {
        let parts = calendar.dateComponents([.hour, .minute, .weekday], from: date)
        guard let hour = parts.hour, let minute = parts.minute, let weekday = parts.weekday else {
            return true
        }
        guard rules.workHoursDays.contains(weekday) else { return false }

        let minuteOfDay = hour * 60 + minute
        let start = rules.workHoursStartMinute
        let end = rules.workHoursEndMinute

        if start <= end {
            return minuteOfDay >= start && minuteOfDay < end
        }
        // Window wraps past midnight (e.g. 22:00–06:00).
        return minuteOfDay >= start || minuteOfDay < end
    }

    static func isDeclinedBySelf(_ event: EKEvent) -> Bool {
        guard let attendees = event.attendees else { return false }
        return attendees.contains { $0.isCurrentUser && $0.participantStatus == .declined }
    }
}
