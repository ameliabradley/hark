import AppKit
import EventKit
import Foundation

@MainActor
final class EventStore {
    let ek = EKEventStore()
    private(set) var accessGranted = false

    func requestAccess() async -> Bool {
        do {
            accessGranted = try await ek.requestFullAccessToEvents()
        } catch {
            Log.store.error("calendar access request failed: \(error.localizedDescription, privacy: .public)")
            accessGranted = false
        }
        Log.store.notice("calendar access granted: \(self.accessGranted, privacy: .public)")
        return accessGranted
    }

    var allCalendars: [EKCalendar] {
        guard accessGranted else { return [] }
        return ek.calendars(for: .event).sorted { $0.title < $1.title }
    }

    func enabledCalendars(prefs: Preferences) -> [EKCalendar] {
        let enabled = prefs.enabledCalendarIDs
        return allCalendars.filter { enabled.contains($0.calendarIdentifier) }
    }

    /// Events on enabled calendars between `start` and `end`, in start order.
    func events(from start: Date, to end: Date, prefs: Preferences) -> [EKEvent] {
        let calendars = enabledCalendars(prefs: prefs)
        guard !calendars.isEmpty else {
            Log.store.notice("no calendars enabled — nothing to schedule")
            return []
        }
        let predicate = ek.predicateForEvents(withStart: start, end: end, calendars: calendars)
        return ek.events(matching: predicate).sorted {
            ($0.startDate ?? .distantFuture) < ($1.startDate ?? .distantFuture)
        }
    }
}

/// A flattened, SwiftUI-friendly description of a calendar.
struct CalendarInfo: Identifiable, Hashable {
    let id: String
    let title: String
    let sourceName: String
    let colorComponents: [CGFloat]
}

extension EventStore {
    /// Snapshot of every calendar, grouped-ready by source title.
    func calendarInfos() -> [CalendarInfo] {
        allCalendars.map { calendar in
            let nsColor = calendar.cgColor.flatMap { NSColor(cgColor: $0) }
                ?? NSColor.systemGray
            let rgb = nsColor.usingColorSpace(.sRGB) ?? .systemGray
            return CalendarInfo(
                id: calendar.calendarIdentifier,
                title: calendar.title,
                sourceName: calendar.source?.title ?? "Other",
                colorComponents: [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
            )
        }
    }
}
