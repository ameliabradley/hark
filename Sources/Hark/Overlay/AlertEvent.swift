import EventKit
import Foundation

/// What the overlay needs to render. Decoupled from EventKit so the view is
/// trivially previewable and testable.
struct AlertEvent: Identifiable {
    /// The calendar event this alert is for. Used to merge batches without
    /// showing the same meeting twice.
    let id: String
    let title: String
    let startDate: Date
    let endDate: Date?
    let location: String?
    let joinURL: URL?
    let serviceName: String?
    let attendeeNames: [String]
    let attendeeCount: Int
    let leadSeconds: Int

    init(alert: PlannedAlert) {
        let event = alert.event
        self.id = alert.eventID
        self.title = alert.title
        self.startDate = alert.occurrence
        self.endDate = event.endDate
        let place = event.location?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.location = (place?.isEmpty == false) ? place : nil
        let url = MeetingServices.joinURL(for: event)
        self.joinURL = url
        self.serviceName = url.flatMap { MeetingServices.service(for: $0)?.name }
        let attendees = event.attendees ?? []
        self.attendeeCount = attendees.count
        self.attendeeNames = attendees
            .prefix(4)
            .map { $0.name ?? $0.url.absoluteString }
        self.leadSeconds = alert.leadSeconds
    }
}
