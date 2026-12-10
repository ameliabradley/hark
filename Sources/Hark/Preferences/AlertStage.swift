import Foundation

/// How loudly a given stage announces itself.
///
/// The distinction matters more than the timing does. A full-screen takeover
/// is only meaningful if it is rare — fire it three times per meeting and the
/// user learns to swat it away without reading it, which defeats the point.
/// Earlier warnings should be a different *kind* of event, not the same event
/// repeated.
enum AlertStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Draws the eye in the menu bar. Never steals focus.
    case menuBar
    /// A standard notification banner. Dismissible, non-blocking.
    case notification
    /// Covers every display until acknowledged.
    case fullScreen

    var id: String { rawValue }

    var label: String {
        switch self {
        case .menuBar: return "Menu bar"
        case .notification: return "Notification"
        case .fullScreen: return "Full screen"
        }
    }

    var detail: String {
        switch self {
        case .menuBar: return "Highlights the menu bar item. No interruption."
        case .notification: return "A banner you can ignore or dismiss."
        case .fullScreen: return "Covers every display until you respond."
        }
    }

    /// True for styles that take over the screen.
    var isInterrupting: Bool { self == .fullScreen }
}

/// One alert, fired `leadSeconds` before a meeting starts.
struct AlertStage: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var leadSeconds: Int
    var style: AlertStyle

    init(id: UUID = UUID(), leadSeconds: Int, style: AlertStyle) {
        self.id = id
        self.leadSeconds = leadSeconds
        self.style = style
    }

    /// A stable identity derived from the lead time.
    ///
    /// Stages that have never been written to disk are rebuilt on every read
    /// (see `Preferences.migratedStages`). Minting a fresh `UUID()` there made
    /// every read return different identities, so `updateStage`/`removeStage`
    /// could never find the stage the caller was holding and silently did
    /// nothing — on a fresh install, editing a stage in Settings had no
    /// effect whatsoever.
    ///
    /// Lead times are unique within a configuration, so they make a sound key.
    static func stableID(forLead seconds: Int) -> UUID {
        var bytes = [UInt8](repeating: 0, count: 16)
        var value = UInt32(clamping: seconds)
        for offset in (12..<16).reversed() {
            bytes[offset] = UInt8(value & 0xFF)
            value >>= 8
        }
        bytes[6] = 0x40 // version
        bytes[8] = 0x80 // variant
        return NSUUID(uuidBytes: bytes) as UUID
    }

    /// The shipped default: a single full-screen alert one minute out.
    ///
    /// One, not several. The scheduler already guarantees delivery three
    /// independent ways (precise timer, heartbeat sweep, catch-up on
    /// rebuild), so stacking extra blocking alerts buys no reliability — it
    /// only spends the user's attention.
    static let defaultStages: [AlertStage] = [
        AlertStage(id: stableID(forLead: 60), leadSeconds: 60, style: .fullScreen)
    ]

    /// Offered in the settings picker.
    static let leadChoices: [Int] = [
        60, 120, 180, 300, 600, 900, 1200, 1800, 2700, 3600,
    ]

    var leadLabel: String {
        switch leadSeconds {
        case 60: return "1 minute"
        case 3600: return "1 hour"
        case let s where s % 3600 == 0: return "\(s / 3600) hours"
        default: return "\(leadSeconds / 60) minutes"
        }
    }
}
