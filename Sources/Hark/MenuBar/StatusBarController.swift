import AppKit
import EventKit

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let store: EventStore
    private let prefs: Preferences
    private let scheduler: EventScheduler

    var onTestAlert: (() -> Void)?
    var onOpenSettings: (() -> Void)?

    init(store: EventStore, prefs: Preferences, scheduler: EventScheduler) {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.store = store
        self.prefs = prefs
        self.scheduler = scheduler
        super.init()

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        refresh()
    }

    /// Set by a `.menuBar` stage: highlight the item without stealing focus.
    private var attention: (title: String, until: Date)?

    func flagAttention(title: String, until: Date) {
        attention = (title, until)
        refresh()
    }

    /// The Clock Brick silhouette, as a template image.
    ///
    /// Template images are drawn from their alpha channel alone, so macOS
    /// tints them to suit the menu bar — dark on a light bar, light on a dark
    /// one — from this single asset. Setting an explicit colour here would
    /// break in one appearance or the other.
    private func installIcon(on button: NSStatusBarButton) {
        guard button.image == nil, let icon = NSImage(named: "MenuBarIcon") else { return }
        icon.isTemplate = true
        button.image = icon
        button.imagePosition = .imageLeading
        button.imageHugsTitle = true
    }

    func refresh() {
        guard let button = statusItem.button else { return }
        installIcon(on: button)

        if let attention, attention.until > Date() {
            let minutes = max(0, Int(attention.until.timeIntervalSinceNow / 60))
            let countdown = minutes <= 0 ? "now" : "\(minutes)m"
            var title = attention.title
            if title.count > 24 { title = title.prefix(23) + "…" }
            // Tinting the button carries the icon with it, since a template
            // image follows the content tint.
            button.contentTintColor = .controlAccentColor
            button.title = " \(title) · \(countdown)"
            return
        }
        attention = nil
        button.contentTintColor = nil

        if let next = scheduler.nextEventStart {
            let minutes = Int(next.timeIntervalSinceNow / 60)
            button.title = minutes <= 0 ? " now" : " \(minutes)m"
        } else {
            button.title = ""
        }
    }

    // Rebuilt on open so calendar toggles and timings are always current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if !store.accessGranted {
            menu.addItem(withTitle: "No calendar access", action: nil, keyEquivalent: "")
            menu.addItem(.separator())
        } else if let next = scheduler.nextAlert {
            let formatter = DateFormatter()
            formatter.timeStyle = .short
            formatter.dateStyle = .none
            menu.addItem(withTitle: next.title, action: nil, keyEquivalent: "")
            let lead = next.leadSeconds / 60
            let detail = "Alert at \(formatter.string(from: next.fireDate)) · \(lead)m before"
            menu.addItem(withTitle: detail, action: nil, keyEquivalent: "")
        } else {
            menu.addItem(withTitle: "No upcoming alerts", action: nil, keyEquivalent: "")
        }
        menu.addItem(.separator())

        let calendarsItem = NSMenuItem(title: "Calendars", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        let enabled = prefs.enabledCalendarIDs
        for calendar in store.allCalendars {
            let item = NSMenuItem(title: calendar.title,
                                  action: #selector(toggleCalendar(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = calendar.calendarIdentifier
            item.state = enabled.contains(calendar.calendarIdentifier) ? .on : .off
            submenu.addItem(item)
        }
        if store.allCalendars.isEmpty {
            submenu.addItem(withTitle: "None found", action: nil, keyEquivalent: "")
        }
        calendarsItem.submenu = submenu
        menu.addItem(calendarsItem)

        menu.addItem(.separator())
        addItem(to: menu, title: "Settings…", action: #selector(openSettings), key: ",")
        addItem(to: menu, title: "Test alert", action: #selector(testAlert))
        menu.addItem(.separator())
        addItem(to: menu, title: "Quit Hark", action: #selector(quit), key: "q")
    }

    private func addItem(to menu: NSMenu, title: String, action: Selector, key: String = "") {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
    }

    @objc private func toggleCalendar(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        var enabled = prefs.enabledCalendarIDs
        if enabled.contains(id) { enabled.remove(id) } else { enabled.insert(id) }
        prefs.enabledCalendarIDs = enabled
        scheduler.rebuild()
        refresh()
    }

    @objc private func testAlert() { onTestAlert?() }

    @objc private func openSettings() { onOpenSettings?() }

    @objc private func quit() { NSApp.terminate(nil) }
}
