import AppKit
import SwiftUI

/// What BareMac sounds and feels like: short, quiet cues, each with a light tap on the
/// trackpad. They only ever answer something you did, and both can be switched off.
@MainActor
enum Feedback {
    enum Cue: String, CaseIterable {
        case tap, on, off, start, ready, success, undo
    }

    static let soundKey = "playsSounds"
    static let hapticKey = "usesHaptics"
    /// The Mac's own "Play user interface sound effects" switch.
    private static let systemSoundEffectsKey = "com.apple.sound.uiaudio.enabled"
    /// Set while screenshots are taken.
    static var isMuted = false

    private static var loaded: [Cue: NSSound] = [:]

    static func play(_ cue: Cue) {
        guard !isMuted else { return }
        if isOn(hapticKey) { touch(cue) }
        guard isOn(soundKey), isOn(systemSoundEffectsKey), let sound = sound(cue) else { return }
        if sound.isPlaying { sound.stop() }
        sound.play()
    }

    /// For news you may not be waiting for: silent when BareMac isn't the app in front.
    static func announce(_ cue: Cue) {
        if NSApp.isActive { play(cue) }
    }

    /// On until someone turns it off. The last key checked above is the Mac's own
    /// "Play user interface sound effects" switch.
    private static func isOn(_ key: String) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    private static func sound(_ cue: Cue) -> NSSound? {
        if let sound = loaded[cue] { return sound }
        guard let url = Bundle.main.url(forResource: cue.rawValue, withExtension: "wav", subdirectory: "Sounds"),
              let sound = NSSound(contentsOf: url, byReference: false) else { return nil }
        loaded[cue] = sound
        return sound
    }

    #if DEBUG
    static var missing: [String] { Cue.allCases.filter { (sound($0)?.duration ?? 0) <= 0 }.map(\.rawValue) }
    #endif

    private static func touch(_ cue: Cue) {
        let performer = NSHapticFeedbackManager.defaultPerformer
        switch cue {
        case .tap, .on, .off: performer.perform(.alignment, performanceTime: .now)
        case .start, .undo: performer.perform(.levelChange, performanceTime: .now)
        case .ready: performer.perform(.generic, performanceTime: .now)
        case .success:
            performer.perform(.levelChange, performanceTime: .now)
            Task {
                try? await Task.sleep(for: .milliseconds(170))
                performer.perform(.alignment, performanceTime: .now)
            }
        }
    }
}

/// Any clickable thing that draws itself: it gives a little under the pointer and answers.
struct QuietStyle: ButtonStyle {
    var scale = 0.975

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.65), value: configuration.isPressed)
            .answersPress(configuration.isPressed)
    }
}

extension View {
    func answersPress(_ isPressed: Bool) -> some View {
        onChange(of: isPressed) { _, pressed in if pressed { Feedback.play(.tap) } }
    }
}
