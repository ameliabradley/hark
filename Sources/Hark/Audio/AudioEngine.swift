import AppKit

/// Repeating alert tone that keeps going until the overlay is dismissed.
@MainActor
final class AudioEngine {
    private let prefs: Preferences
    private var sound: NSSound?
    private var repeatTimer: Timer?
    private var capTimer: Timer?

    /// Stop making noise after this long even if nobody dismisses, so an
    /// unattended Mac doesn't sound forever.
    private let maxDuration: TimeInterval = 120
    private let interval: TimeInterval = 3

    init(prefs: Preferences) {
        self.prefs = prefs
    }

    func startAlerting() {
        guard prefs.alertSoundEnabled else { return }
        stop()
        play()
        repeatTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.play() }
        }
        capTimer = Timer.scheduledTimer(withTimeInterval: maxDuration, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.stop() }
        }
    }

    /// One-shot, for previewing a sound from Settings.
    func preview() {
        play()
    }

    func stop() {
        repeatTimer?.invalidate(); repeatTimer = nil
        capTimer?.invalidate(); capTimer = nil
        sound?.stop(); sound = nil
    }

    private func play() {
        let name = prefs.alertSoundName
        let sound = NSSound(named: name) ?? NSSound(named: "Funk")
        sound?.volume = 1.0
        sound?.play()
        self.sound = sound
    }
}
