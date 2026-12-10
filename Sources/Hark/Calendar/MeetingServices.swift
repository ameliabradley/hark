import EventKit
import Foundation

struct MeetingService: Sendable {
    let name: String
    /// Matched against the URL host + path.
    let fragments: [String]
    /// Bundle identifiers that mean "the user has joined by other means".
    let appBundleIDs: [String]
}

enum MeetingServices {
    static let all: [MeetingService] = [
        MeetingService(name: "Google Meet", fragments: ["meet.google.com"], appBundleIDs: []),
        MeetingService(name: "Zoom", fragments: ["zoom.us", "zoomgov.com"], appBundleIDs: ["us.zoom.xos"]),
        MeetingService(name: "Microsoft Teams", fragments: ["teams.microsoft.com", "teams.live.com"],
                       appBundleIDs: ["com.microsoft.teams", "com.microsoft.teams2"]),
        MeetingService(name: "Webex", fragments: ["webex.com"], appBundleIDs: ["com.webex.meetingmanager"]),
        MeetingService(name: "Whereby", fragments: ["whereby.com"], appBundleIDs: []),
        MeetingService(name: "Slack", fragments: ["slack.com/huddle", "app.slack.com"], appBundleIDs: []),
        MeetingService(name: "Around", fragments: ["around.co"], appBundleIDs: []),
    ]

    static func service(for url: URL) -> MeetingService? {
        let haystack = ((url.host ?? "") + url.path).lowercased()
        return all.first { service in
            service.fragments.contains { haystack.contains($0) }
        }
    }

    /// Looks for a joinable conference link, in descending order of reliability.
    static func joinURL(for event: EKEvent) -> URL? {
        if let url = event.url, service(for: url) != nil { return url }

        for text in [event.location, event.notes].compactMap({ $0 }) {
            if let found = firstServiceURL(in: text) { return found }
        }
        // A bare event.url that isn't a known service is still better than nothing.
        return event.url
    }

    private static func firstServiceURL(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        for match in detector.matches(in: text, range: range) {
            guard let url = match.url, service(for: url) != nil else { continue }
            return url
        }
        return nil
    }
}
