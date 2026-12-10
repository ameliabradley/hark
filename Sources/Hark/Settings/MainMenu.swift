import AppKit

/// The menu bar Hark shows while the settings window has it in the foreground.
///
/// Hark is an accessory app, so most of the time it has no menu bar at all.
/// But AppKit routes every keyboard shortcut through the main menu: without
/// an Edit menu, ⌘C and ⌘V do nothing in the title blocklist field, and
/// without a Window menu the only way to close Settings is the mouse.
enum MainMenu {
    @MainActor
    static func install(settingsTarget: AnyObject, settingsAction: Selector) {
        guard NSApp.mainMenu == nil else { return }

        let app = NSMenu(title: "Hark")
        app.addItem(withTitle: "About Hark",
                    action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                    keyEquivalent: "")
        app.addItem(.separator())
        let settings = app.addItem(withTitle: "Settings…", action: settingsAction, keyEquivalent: ",")
        settings.target = settingsTarget
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Hark",
                    action: #selector(NSApplication.hide(_:)),
                    keyEquivalent: "h")
        let hideOthers = app.addItem(withTitle: "Hide Others",
                                     action: #selector(NSApplication.hideOtherApplications(_:)),
                                     keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "Show All",
                    action: #selector(NSApplication.unhideAllApplications(_:)),
                    keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Hark",
                    action: #selector(NSApplication.terminate(_:)),
                    keyEquivalent: "q")

        // Nil targets resolve through the responder chain, which is what
        // lets these reach whichever text field currently has focus.
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close",
                       action: #selector(NSWindow.performClose(_:)),
                       keyEquivalent: "w")
        window.addItem(withTitle: "Minimize",
                       action: #selector(NSWindow.performMiniaturize(_:)),
                       keyEquivalent: "m")

        let main = NSMenu()
        for submenu in [app, edit, window] {
            let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
            item.submenu = submenu
            main.addItem(item)
        }
        NSApp.mainMenu = main
        NSApp.windowsMenu = window
    }
}
