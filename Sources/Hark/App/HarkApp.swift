import AppKit

@main
enum HarkApp {
    /// `NSApplication.delegate` is a weak reference, so the delegate has to be
    /// retained here or it deallocates immediately after assignment and the
    /// app launches into a silent no-op.
    @MainActor private static var delegate: AppDelegate?

    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        Self.delegate = delegate
        app.delegate = delegate

        // Menu-bar only; no Dock icon, no main window.
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
