import AppKit
import SwiftUI

/// What the Calendars pane shows, refreshed every time the window opens.
///
/// Observable so the pane updates in place. Rebuilding the whole window on
/// each open was simpler, but it also threw away the selected tab and any
/// scroll position every time you closed and reopened Settings.
@MainActor
final class CalendarSnapshot: ObservableObject {
    @Published var hasAccess = false
    @Published var calendars: [CalendarInfo] = []

    func refresh(from store: EventStore) {
        hasAccess = store.accessGranted
        calendars = store.calendarInfos()
    }
}

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let prefs: Preferences
    private let store: EventStore
    private let loginItem = LoginItemController()
    private let tabs = SettingsTabViewController()
    let calendars = CalendarSnapshot()

    var onTestAlert: (() -> Void)?
    var onPreviewSound: (() -> Void)?

    init(prefs: Preferences, store: EventStore) {
        self.prefs = prefs
        self.store = store

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: SettingsTab.calendars.size),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        // Without this the window is deallocated on close and reopening crashes.
        window.isReleasedWhenClosed = false
        // Centred toolbar icons with the pane's name above them, like every
        // other Settings window on the system.
        window.toolbarStyle = .preference

        super.init(window: window)
        window.delegate = self

        tabs.tabStyle = .toolbar
        for tab in SettingsTab.allCases {
            let host = NSHostingController(rootView: pane(for: tab))
            host.preferredContentSize = tab.size
            let item = NSTabViewItem(viewController: host)
            item.label = tab.title
            item.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: tab.title)
            tabs.addTabViewItem(item)
        }
        tabs.selectedTabViewItemIndex = SettingsTabViewController.restoredIndex()
        window.contentViewController = tabs
        tabs.syncWindowTitle()
        window.center()

        MainMenu.install(settingsTarget: self, settingsAction: #selector(openSettings(_:)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func show() {
        // The calendar list may have changed since the window was last open
        // (new account added, calendar deleted), and login item status can
        // change behind our back from System Settings, so re-read both.
        calendars.refresh(from: store)
        loginItem.refresh()

        // Hark is an accessory app with no Dock icon, so it can't normally
        // take focus. Becoming a regular app while settings are open gives the
        // window a proper menu bar and keyboard focus; `windowWillClose`
        // puts it back.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    @objc private func openSettings(_ sender: Any?) {
        show()
    }

    private func pane(for tab: SettingsTab) -> AnyView {
        switch tab {
        case .calendars:
            return AnyView(CalendarsTab(prefs: prefs, snapshot: calendars))
        case .alerts:
            return AnyView(AlertsTab(
                prefs: prefs,
                onTestAlert: { [weak self] in self?.onTestAlert?() },
                onPreviewSound: { [weak self] in self?.onPreviewSound?() }
            ))
        case .rules:
            return AnyView(RulesTab(prefs: prefs))
        case .advanced:
            return AnyView(AdvancedTab(prefs: prefs, loginItem: loginItem))
        }
    }
}

/// Toolbar-style tabs that title the window after the selected pane and
/// remember which pane was open last.
private final class SettingsTabViewController: NSTabViewController {
    private static let selectedTabKey = "settingsSelectedTab"

    static func restoredIndex() -> Int {
        let index = UserDefaults.standard.integer(forKey: selectedTabKey)
        return SettingsTab(rawValue: index) == nil ? 0 : index
    }

    /// The pane's name sits above the toolbar, as in System Settings. The
    /// tab view controller doesn't push this to the window on its own.
    func syncWindowTitle() {
        guard tabViewItems.indices.contains(selectedTabViewItemIndex) else { return }
        view.window?.title = tabViewItems[selectedTabViewItemIndex].label
    }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        syncWindowTitle()
        UserDefaults.standard.set(selectedTabViewItemIndex, forKey: Self.selectedTabKey)
    }
}
