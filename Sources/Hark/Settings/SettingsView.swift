import AppKit
import SwiftUI

/// The panes of the settings window, in toolbar order.
///
/// Each pane has a fixed size and the window animates between them as you
/// switch, the way System Settings does, so every pane is laid out for its
/// own content rather than squeezed into one shared frame.
enum SettingsTab: Int, CaseIterable {
    case calendars, alerts, rules, advanced

    var title: String {
        switch self {
        case .calendars: return "Calendars"
        case .alerts: return "Alerts"
        case .rules: return "Rules"
        case .advanced: return "Advanced"
        }
    }

    var symbol: String {
        switch self {
        case .calendars: return "calendar"
        case .alerts: return "bell.badge"
        case .rules: return "line.3.horizontal.decrease.circle"
        case .advanced: return "gearshape"
        }
    }

    var size: NSSize {
        switch self {
        case .calendars: return NSSize(width: 560, height: 460)
        case .alerts: return NSSize(width: 560, height: 620)
        case .rules: return NSSize(width: 560, height: 620)
        case .advanced: return NSSize(width: 560, height: 480)
        }
    }
}

// MARK: - Calendars

struct CalendarsTab: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var snapshot: CalendarSnapshot

    private var grouped: [(source: String, items: [CalendarInfo])] {
        Dictionary(grouping: snapshot.calendars, by: \.sourceName)
            .map { (source: $0.key, items: $0.value.sorted { $0.title < $1.title }) }
            .sorted { $0.source < $1.source }
    }

    private var enabledCount: Int {
        snapshot.calendars.filter { prefs.isCalendarEnabled($0.id) }.count
    }

    var body: some View {
        Form {
            if !snapshot.hasAccess {
                Section {
                    Notice(
                        symbol: "exclamationmark.triangle.fill",
                        tint: .orange,
                        title: "Hark can't read your calendars.",
                        message: "Grant Full Access under Privacy & Security → Calendars. "
                            + "“Add Only” isn't enough: it shows Hark your calendars but "
                            + "hides the events on them, so nothing would ever fire."
                    ) {
                        Button("Open Privacy Settings…") {
                            SystemSettings.open(.calendarPrivacy)
                        }
                    }
                }
            } else if snapshot.calendars.isEmpty {
                Section {
                    Notice(
                        symbol: "calendar.badge.exclamationmark",
                        tint: .secondary,
                        title: "No calendars found.",
                        message: "Add an account in System Settings → Internet Accounts, "
                            + "then reopen this window."
                    )
                }
            } else {
                if prefs.enabledCalendarIDs.isEmpty {
                    Section {
                        Notice(
                            symbol: "exclamationmark.triangle.fill",
                            tint: .orange,
                            title: "No calendars are enabled.",
                            message: "Turn on at least one below, or Hark will never alert you."
                        )
                    }
                }

                ForEach(Array(grouped.enumerated()), id: \.element.source) { index, group in
                    Section {
                        ForEach(group.items) { calendar in
                            Toggle(isOn: Binding(
                                get: { prefs.isCalendarEnabled(calendar.id) },
                                set: { prefs.setCalendar(calendar.id, enabled: $0) }
                            )) {
                                HStack(spacing: 10) {
                                    Circle()
                                        .fill(color(for: calendar))
                                        .frame(width: 10, height: 10)
                                    Text(calendar.title)
                                }
                            }
                        }
                    } header: {
                        Text(group.source)
                    } footer: {
                        if index == grouped.count - 1 {
                            Text("\(enabledCount) of \(snapshot.calendars.count) calendars enabled.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: SettingsTab.calendars.size.width,
               height: SettingsTab.calendars.size.height)
    }

    private func color(for calendar: CalendarInfo) -> Color {
        guard calendar.colorComponents.count == 3 else { return .gray }
        return Color(red: calendar.colorComponents[0],
                     green: calendar.colorComponents[1],
                     blue: calendar.colorComponents[2])
    }
}

// MARK: - Alerts

struct AlertsTab: View {
    @ObservedObject var prefs: Preferences
    let onTestAlert: () -> Void
    let onPreviewSound: () -> Void

    private var stages: [AlertStage] { prefs.alertStages }

    private var fullScreenCount: Int {
        stages.filter { $0.style.isInterrupting }.count
    }

    var body: some View {
        Form {
            Section {
                ForEach(stages) { stage in
                    StageRow(
                        stage: stage,
                        usedLeads: Set(stages.map(\.leadSeconds)),
                        canRemove: stages.count > 1,
                        onLeadChange: { prefs.updateStage(stage.id, leadSeconds: $0) },
                        onStyleChange: { prefs.updateStage(stage.id, style: $0) },
                        onRemove: { prefs.removeStage(stage.id) }
                    )
                }

                Button {
                    prefs.addStage()
                } label: {
                    Label("Add Stage", systemImage: "plus.circle")
                }
                .disabled(stages.count >= AlertStage.leadChoices.count)
            } header: {
                Text("Stages")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Each stage fires once, at its lead time before the meeting starts. "
                         + "Earlier stages are listed first.")
                    if fullScreenCount > 1 {
                        Label(
                            "\(fullScreenCount) full-screen stages means your screen is taken "
                            + "over \(fullScreenCount) times per meeting. A takeover only works "
                            + "if it's rare — consider a menu bar or notification stage for "
                            + "the earlier warnings.",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(.orange)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Play a sound", isOn: $prefs.alertSoundEnabled)

                HStack {
                    Picker("Sound", selection: $prefs.alertSoundName) {
                        ForEach(SystemSounds.names, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                    Button(action: onPreviewSound) {
                        Image(systemName: "play.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Play this sound")
                }
                .disabled(!prefs.alertSoundEnabled)
                .onChange(of: prefs.alertSoundName) { _, _ in
                    onPreviewSound()
                }
            } header: {
                Text("Sound")
            } footer: {
                Text("Repeats every few seconds while a full-screen alert is up, "
                     + "for at most two minutes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Dismiss automatically when the meeting starts",
                       isOn: $prefs.autoDismissAtStart)

                LabeledContent {
                    Button("Show Test Alert", action: onTestAlert)
                } label: {
                    Text("Preview")
                    Text("A sample meeting one minute out, with the sound above.")
                }
            } header: {
                Text("Full-Screen Alert")
            } footer: {
                Text("Unless dismissed automatically, the alert stays up until you "
                     + "join, snooze or dismiss it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: SettingsTab.alerts.size.width,
               height: SettingsTab.alerts.size.height)
    }
}

/// One editable stage: when it fires, how loudly, and a way to delete it.
private struct StageRow: View {
    let stage: AlertStage
    let usedLeads: Set<Int>
    let canRemove: Bool
    let onLeadChange: (Int) -> Void
    let onStyleChange: (AlertStyle) -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Picker("Lead time", selection: Binding(
                    get: { stage.leadSeconds },
                    set: onLeadChange
                )) {
                    ForEach(AlertStage.leadChoices, id: \.self) { seconds in
                        // Don't offer a lead another stage already occupies.
                        if seconds == stage.leadSeconds || !usedLeads.contains(seconds) {
                            Text(AlertStage(leadSeconds: seconds, style: stage.style).leadLabel)
                                .tag(seconds)
                        }
                    }
                }
                .labelsHidden()
                .frame(width: 125)

                Text("before")
                    .foregroundStyle(.secondary)

                Picker("Style", selection: Binding(
                    get: { stage.style },
                    set: onStyleChange
                )) {
                    ForEach(AlertStyle.allCases) { style in
                        Label(style.label, systemImage: style.symbol).tag(style)
                    }
                }
                .labelsHidden()
                .frame(width: 150)

                Spacer(minLength: 0)

                Button(role: .destructive, action: onRemove) {
                    Image(systemName: "minus.circle.fill")
                        .foregroundStyle(canRemove ? Color.secondary : Color.secondary.opacity(0.4))
                }
                .buttonStyle(.borderless)
                .disabled(!canRemove)
                .help(canRemove ? "Remove this stage" : "Keep at least one stage")
            }

            Text(stage.style.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

private extension AlertStyle {
    var symbol: String {
        switch self {
        case .menuBar: return "menubar.rectangle"
        case .notification: return "bell"
        case .fullScreen: return "rectangle.inset.filled"
        }
    }
}

// MARK: - Rules

struct RulesTab: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        Form {
            Section {
                Toggle("Declined by me", isOn: $prefs.skipDeclined)
                Toggle("Solo, with no other attendees", isOn: $prefs.skipNoAttendees)
                Toggle("Missing a meeting link", isOn: $prefs.skipNoJoinURL)
            } header: {
                Text("Skip events that are…")
            }

            Section {
                TextField("standup, lunch, focus", text: $prefs.titleBlocklistRaw)
            } header: {
                Text("Title Blocklist")
            } footer: {
                Group {
                    if prefs.titleBlocklist.isEmpty {
                        Text("Comma-separated. If a title contains any of these words, "
                             + "no alert fires.")
                    } else {
                        Text("Skipping titles containing: "
                             + prefs.titleBlocklist.map { "“\($0)”" }.joined(separator: ", "))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Only alert during work hours", isOn: $prefs.workHoursEnabled)
                if prefs.workHoursEnabled {
                    DatePicker("From", selection: timeBinding(
                        get: { prefs.workHoursStartMinute },
                        set: { prefs.workHoursStartMinute = $0 }
                    ), displayedComponents: .hourAndMinute)

                    DatePicker("To", selection: timeBinding(
                        get: { prefs.workHoursEndMinute },
                        set: { prefs.workHoursEndMinute = $0 }
                    ), displayedComponents: .hourAndMinute)

                    WeekdayPicker(prefs: prefs)

                    if prefs.workHoursDays.isEmpty {
                        Label("No days selected, so every meeting will be skipped.",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(.orange)
                    }
                }
            } header: {
                Text("Work Hours")
            } footer: {
                Text("Evaluated in your local time zone. Off by default — a filter "
                     + "that's on before you know it exists is a filter that eats alerts.")
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Stay quiet while a Focus mode is on", isOn: $prefs.suppressDuringFocus)
            } header: {
                Text("Focus")
            } footer: {
                Text("Applies to every Focus, including Do Not Disturb.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: SettingsTab.rules.size.width,
               height: SettingsTab.rules.size.height)
    }

    /// Minutes-since-midnight is the storage format; DatePicker wants a Date.
    private func timeBinding(get: @escaping () -> Int,
                             set: @escaping (Int) -> Void) -> Binding<Date> {
        Binding(
            get: {
                let minutes = get()
                return Calendar.current.date(
                    bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()
                ) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                set((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
            }
        )
    }
}

private struct WeekdayPicker: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        LabeledContent("Days") {
            HStack(spacing: 4) {
                // Calendar weekday numbers are 1-based starting at Sunday.
                ForEach(1...7, id: \.self) { weekday in
                    Toggle(isOn: Binding(
                        get: { prefs.workHoursDays.contains(weekday) },
                        set: { prefs.setWorkDay(weekday, enabled: $0) }
                    )) {
                        Text(symbol(weekday))
                            .frame(width: 18)
                    }
                    .toggleStyle(.button)
                    .help(Calendar.current.weekdaySymbols[weekday - 1])
                }
            }
        }
    }

    private func symbol(_ weekday: Int) -> String {
        let symbols = Calendar.current.veryShortWeekdaySymbols
        return symbols[(weekday - 1) % symbols.count]
    }
}

// MARK: - Advanced

struct AdvancedTab: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var loginItem: LoginItemController

    @State private var copiedCommand = false

    private var logCommand: String {
        "log stream --predicate 'subsystem == \"\(Log.subsystem)\"' --info"
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        return info?["CFBundleShortVersionString"] as? String ?? "development build"
    }

    var body: some View {
        Form {
            Section {
                Toggle("Open Hark at login", isOn: Binding(
                    get: { loginItem.isEnabled },
                    set: { loginItem.setEnabled($0) }
                ))

                if loginItem.requiresApproval {
                    Notice(
                        symbol: "exclamationmark.triangle.fill",
                        tint: .orange,
                        title: "Waiting for your approval.",
                        message: "macOS accepted the login item but won't start Hark "
                            + "until you allow it under Login Items."
                    ) {
                        Button("Open Login Items Settings…") {
                            loginItem.openLoginItemsSettings()
                        }
                    }
                }

                if let error = loginItem.lastError {
                    Notice(symbol: "xmark.octagon.fill", tint: .red,
                           title: "Couldn't change the login item.", message: error)
                }

                if loginItem.isRunningFromBuildDirectory {
                    Notice(
                        symbol: "folder.badge.questionmark",
                        tint: .secondary,
                        title: "Running from a build folder.",
                        message: "A login item points at a fixed path, so rebuilding or "
                            + "deleting this folder will break startup silently. "
                            + "Install to /Applications first.\n\(loginItem.bundlePath)"
                    )
                }

                if loginItem.isAdHocSigned {
                    Notice(symbol: "info.circle", tint: .secondary,
                           title: "This build is ad-hoc signed.",
                           message: "That's normal for a local build.")
                }
            } header: {
                Text("Startup")
            } footer: {
                Text("Every guarantee Hark makes depends on it running. If it isn't "
                     + "started, nothing else in here matters.")
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Version", value: version)
                LabeledContent("Log subsystem", value: Log.subsystem)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Every scheduling decision, including why an event was skipped, "
                         + "is written to the unified log. Tail it in Terminal with:")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    HStack(alignment: .center, spacing: 8) {
                        Text(logCommand)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))

                        Button(copiedCommand ? "Copied" : "Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(logCommand, forType: .string)
                            copiedCommand = true
                            Task { @MainActor in
                                try? await Task.sleep(for: .seconds(1.5))
                                copiedCommand = false
                            }
                        }
                        .frame(width: 64)
                    }
                }
                .padding(.vertical, 2)
            } header: {
                Text("Diagnostics")
            }
        }
        .formStyle(.grouped)
        .frame(width: SettingsTab.advanced.size.width,
               height: SettingsTab.advanced.size.height)
    }
}

// MARK: - Shared

/// An inline callout that sits inside a form section: an icon, a one-line
/// headline, an optional explanation and an optional action.
private struct Notice<Action: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    let message: String?
    @ViewBuilder let action: () -> Action

    init(symbol: String, tint: Color, title: String, message: String? = nil,
         @ViewBuilder action: @escaping () -> Action) {
        self.symbol = symbol
        self.tint = tint
        self.title = title
        self.message = message
        self.action = action
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: 22)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .fontWeight(.medium)
                if let message {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                action()
                    .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }
}

extension Notice where Action == EmptyView {
    init(symbol: String, tint: Color, title: String, message: String? = nil) {
        self.init(symbol: symbol, tint: tint, title: title, message: message) { EmptyView() }
    }
}

enum SystemSettings {
    enum Pane: String {
        case calendarPrivacy = "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
    }

    @MainActor
    static func open(_ pane: Pane) {
        if let url = URL(string: pane.rawValue) {
            NSWorkspace.shared.open(url)
        }
    }
}

enum SystemSounds {
    /// System alert sounds, by name, as NSSound(named:) accepts them.
    static let names: [String] = {
        let directory = "/System/Library/Sounds"
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
        let found = files
            .filter { $0.hasSuffix(".aiff") }
            .map { String($0.dropLast(5)) }
            .sorted()
        return found.isEmpty ? ["Submarine", "Funk", "Glass", "Ping"] : found
    }()
}
