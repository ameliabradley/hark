import SwiftUI

struct OverlayView: View {
    /// Soonest meeting first. More than one when meetings collide.
    let events: [AlertEvent]
    let onJoin: (AlertEvent) -> Void
    let onSnooze: () -> Void
    let onDismiss: () -> Void

    private var primary: AlertEvent? { events.first }
    private var others: [AlertEvent] { Array(events.dropFirst()) }

    /// Tightens type sizes when there's a list of colliding meetings to fit.
    private var compact: Bool { !others.isEmpty }

    var body: some View {
        ZStack {
            backdrop

            if let primary {
                VStack(spacing: compact ? 24 : 32) {
                    Countdown(startDate: primary.startDate, compact: compact)
                    primaryDetails(primary)
                    if !others.isEmpty {
                        siblingList
                    }
                    actions(primary)
                }
                .padding(48)
                .frame(maxWidth: 900)
            }
        }
    }

    // MARK: - Pieces

    /// Near-black with a faint glow behind the content, so the takeover
    /// reads as a deliberate spotlight rather than a blank screen.
    private var backdrop: some View {
        ZStack {
            Color.black.opacity(0.92)
            RadialGradient(
                colors: [.white.opacity(0.09), .clear],
                center: .center,
                startRadius: 0,
                endRadius: 640
            )
        }
        .ignoresSafeArea()
    }

    private func primaryDetails(_ event: AlertEvent) -> some View {
        VStack(spacing: 10) {
            Text(event.title)
                .font(.system(size: compact ? 36 : 44, weight: .semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)

            Text(timeRange(event))
                .font(.system(size: compact ? 19 : 21, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))

            VStack(spacing: 6) {
                if let location = event.location {
                    Label(location, systemImage: "mappin.and.ellipse")
                        .lineLimit(1)
                }
                if !event.attendeeNames.isEmpty {
                    Label(attendeeSummary(event), systemImage: "person.2")
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
            }
            .font(.system(size: 16))
            .foregroundStyle(.white.opacity(0.5))
        }
        .padding(.horizontal, 40)
    }

    /// The other meetings in this batch, each independently joinable.
    ///
    /// They get their own join buttons rather than a bare list: when two
    /// meetings collide you have to pick one, and the alert should make that
    /// choice directly actionable instead of sending you to the calendar.
    private var siblingList: some View {
        VStack(spacing: 10) {
            Text(others.count == 1 ? "Also starting" : "\(others.count) more starting")
                .font(.system(size: 13, weight: .semibold))
                .textCase(.uppercase)
                .kerning(1.5)
                .foregroundStyle(.white.opacity(0.45))

            // Past a handful, scroll rather than push the buttons off screen.
            if others.count > 3 {
                ScrollView {
                    siblingRows
                }
                .frame(height: 3.5 * Self.siblingRowHeight + 3 * 10)
                .scrollIndicators(.hidden)
            } else {
                siblingRows
            }
        }
        .frame(maxWidth: 600)
    }

    private static let siblingRowHeight: CGFloat = 64

    private var siblingRows: some View {
        VStack(spacing: 10) {
            ForEach(others) { event in
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(event.title)
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                        Text(subtitle(event))
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 12)
                    if event.joinURL != nil {
                        Button {
                            onJoin(event)
                        } label: {
                            Label(joinTitle(event), systemImage: "video")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    }
                }
                .padding(.horizontal, 20)
                .frame(height: Self.siblingRowHeight)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    /// Join is the one prominent button when there's somewhere to join;
    /// otherwise Dismiss takes that role and the Return key with it.
    private func actions(_ primary: AlertEvent) -> some View {
        let canJoin = primary.joinURL != nil
        return HStack(alignment: .top, spacing: 16) {
            if canJoin {
                ActionButton(
                    title: joinTitle(primary),
                    symbol: "video.fill",
                    hint: "return",
                    isPrimary: true,
                    shortcut: .defaultAction,
                    action: { onJoin(primary) }
                )
            }

            ActionButton(
                title: "Snooze 5 min",
                symbol: nil,
                hint: "S",
                isPrimary: false,
                shortcut: KeyboardShortcut("s", modifiers: []),
                action: onSnooze
            )

            ActionButton(
                title: others.isEmpty ? "Dismiss" : "Dismiss all",
                symbol: nil,
                hint: canJoin ? "esc" : "return",
                isPrimary: !canJoin,
                shortcut: canJoin ? .cancelAction : .defaultAction,
                action: onDismiss
            )
        }
        .controlSize(.extraLarge)
        .background {
            // Escape should always dismiss, including when Dismiss is the
            // default action; a button carries only one shortcut. Lives in
            // the background so it takes no space in the row.
            if !canJoin {
                Button("", action: onDismiss)
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
        }
    }

    // MARK: - Formatting

    private func joinTitle(_ event: AlertEvent) -> String {
        event.serviceName.map { "Join \($0)" } ?? "Join"
    }

    private func timeRange(_ event: AlertEvent) -> String {
        let start = event.startDate.formatted(date: .omitted, time: .shortened)
        guard let end = event.endDate else { return start }
        return "\(start) – \(end.formatted(date: .omitted, time: .shortened))"
    }

    private func subtitle(_ event: AlertEvent) -> String {
        var parts = [timeRange(event)]
        if event.joinURL == nil, let location = event.location {
            parts.append(location)
        }
        return parts.joined(separator: " · ")
    }

    private func attendeeSummary(_ event: AlertEvent) -> String {
        let shown = event.attendeeNames.joined(separator: ", ")
        let remaining = event.attendeeCount - event.attendeeNames.count
        return remaining > 0 ? "\(shown) +\(remaining) more" : shown
    }
}

// MARK: - Countdown

/// Time to the meeting, ticking once a second, with a caption so the bare
/// digits have a unit. Keeps counting after the start so a stale alert says
/// how stale it is instead of "now" indefinitely.
private struct Countdown: View {
    let startDate: Date
    let compact: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = Int(startDate.timeIntervalSince(context.date).rounded())
            VStack(spacing: 2) {
                Text(caption(remaining))
                    .font(.system(size: 16, weight: .semibold))
                    .textCase(.uppercase)
                    .kerning(2)
                    .foregroundStyle(.white.opacity(0.55))

                HStack(alignment: .lastTextBaseline, spacing: 14) {
                    Text(clock(remaining))
                        .font(.system(size: compact ? 88 : 112, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    if remaining <= -60 {
                        Text("ago")
                            .font(.system(size: 30, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(accessibilityLabel(remaining))
        }
    }

    private func caption(_ remaining: Int) -> String {
        if remaining > 0 { return "Starts in" }
        if remaining > -60 { return "Starting" }
        return "Started"
    }

    private func clock(_ remaining: Int) -> String {
        if remaining <= 0 && remaining > -60 { return "now" }
        let total = abs(remaining)
        let minutes = total / 60
        let seconds = total % 60
        if minutes >= 60 {
            return String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    private func accessibilityLabel(_ remaining: Int) -> String {
        let total = abs(remaining)
        let spoken = total >= 60 ? "\(total / 60) minutes \(total % 60) seconds" : "\(total) seconds"
        if remaining > 0 { return "Starts in \(spoken)" }
        if remaining > -60 { return "Starting now" }
        return "Started \(spoken) ago"
    }
}

// MARK: - Buttons

/// A big button with its keyboard shortcut spelled out beneath it, so the
/// fastest way to respond is discoverable the first time the alert fires.
private struct ActionButton: View {
    let title: String
    let symbol: String?
    let hint: String
    let isPrimary: Bool
    let shortcut: KeyboardShortcut
    let action: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Group {
                if isPrimary {
                    button.buttonStyle(.borderedProminent)
                } else {
                    button.buttonStyle(.bordered)
                }
            }
            .keyboardShortcut(shortcut)

            Text(hint)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.35))
        }
    }

    private var button: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol {
                    Image(systemName: symbol)
                }
                Text(title)
            }
            .frame(minWidth: isPrimary ? 180 : 110)
        }
    }
}
