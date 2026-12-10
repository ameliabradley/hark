import AppKit
import Combine
import ServiceManagement

/// Launch-at-login, backed by `SMAppService`.
///
/// This is the single most load-bearing setting in the app. Every reliability
/// guarantee the scheduler makes — precise timers, heartbeat sweeps, catch-up
/// after sleep — is conditional on the process existing. An alerting app that
/// only runs when you remember to launch it will eventually miss the meeting
/// you most needed it for.
///
/// macOS owns the truth here, not UserDefaults: the user can revoke a login
/// item from System Settings at any time, so the toggle reflects
/// `SMAppService.mainApp.status` rather than a value we store.
@MainActor
final class LoginItemController: ObservableObject {
    @Published private(set) var status: SMAppService.Status = .notRegistered
    @Published private(set) var lastError: String?

    init() {
        refresh()
    }

    func refresh() {
        status = SMAppService.mainApp.status
    }

    var isEnabled: Bool { status == .enabled }

    /// macOS 13+ can accept the registration but hold it pending the user
    /// approving it under Login Items. That is not an error, but it does mean
    /// the app will *not* start until they act, so the UI has to say so.
    var requiresApproval: Bool { status == .requiresApproval }

    func setEnabled(_ enabled: Bool) {
        lastError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            Log.scheduler.notice("login item \(enabled ? "registered" : "unregistered", privacy: .public)")
        } catch {
            lastError = error.localizedDescription
            Log.scheduler.error("login item change failed: \(error.localizedDescription, privacy: .public)")
        }
        refresh()
    }

    func openLoginItemsSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")
        if let url { NSWorkspace.shared.open(url) }
    }

    // MARK: - Install location

    var bundlePath: String { Bundle.main.bundlePath }

    /// True when running from a build directory rather than an install location.
    ///
    /// A login item points at a specific path. Registering one that lives in a
    /// build folder means the next `swift build` swaps the binary underneath
    /// macOS, and a `rm -rf build/` breaks startup silently.
    var isRunningFromBuildDirectory: Bool {
        let path = bundlePath
        return !path.hasPrefix("/Applications/")
            && !path.hasPrefix(NSHomeDirectory() + "/Applications/")
    }

    /// Ad-hoc signatures change on every rebuild, so macOS sees a different
    /// app each time: permissions reset and the login item can be orphaned.
    var isAdHocSigned: Bool {
        guard let code = try? secStaticCode() else { return false }
        var info: CFDictionary?
        let status = SecCodeCopySigningInformation(code, SecCSFlags(rawValue: 0), &info)
        guard status == errSecSuccess,
              let dict = info as? [String: Any] else { return false }
        // An ad-hoc signature carries no team identifier.
        return dict["teamid"] == nil
    }

    private func secStaticCode() throws -> SecStaticCode {
        var code: SecStaticCode?
        let status = SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL,
                                                 SecCSFlags(rawValue: 0), &code)
        guard status == errSecSuccess, let code else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        return code
    }
}
