import Foundation

/// The timing facts the sweep needs, independent of EventKit.
///
/// Extracted so the "what is due right now" decision is a pure function that
/// can be tested without a calendar store, a main actor, or a real clock.
protocol AlertTiming {
    var key: String { get }
    var fireDate: Date { get }
    var occurrence: Date { get }
}

enum AlertSweep {
    struct Result<T: AlertTiming> {
        /// Fire these now, together.
        var due: [T] = []
        /// Their moment passed and the meeting already started — mark them
        /// fired so they never surface, but don't show anything.
        var expired: [T] = []
    }

    /// Partitions a plan into what should fire now and what is too late.
    ///
    /// Returns *all* due alerts rather than the first one. Two meetings at the
    /// same time produce two alerts at the same instant; firing them one at a
    /// time means the second overwrites the first and a meeting is silently
    /// lost — the exact failure this app exists to prevent.
    static func partition<T: AlertTiming>(
        _ plan: [T],
        fired: Set<String>,
        now: Date
    ) -> Result<T> {
        var result = Result<T>()
        for alert in plan where !fired.contains(alert.key) {
            guard alert.fireDate <= now else { continue }
            if alert.occurrence > now {
                result.due.append(alert)
            } else {
                result.expired.append(alert)
            }
        }
        // Soonest meeting first, so the overlay leads with the most urgent.
        result.due.sort { $0.occurrence < $1.occurrence }
        return result
    }
}
