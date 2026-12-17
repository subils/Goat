import AppKit
import HerdrKit

/// The chime when an agent finishes (Glass) or needs you (Funk), like herdr's bell.
/// Goat posts no macOS notifications: the user has them off and gets the alerts in the
/// notch, from Droppy, through a Claude Code hook outside this app (17/12/2026).
enum AgentSound {
    static let key = "notifications.sound"
    /// 40 % of the system sound's level (user, 17/12/2026: "baja un pelín los sonidos").
    static let volume: Float = 0.4

    static func play(for status: AgentStatus, defaults: UserDefaults = .standard) {
        guard defaults.object(forKey: key) as? Bool ?? true else { return }
        let name: String
        switch status {
        case .done: name = "Glass"
        case .blocked: name = "Funk"
        default: return
        }
        guard let sound = NSSound(named: name) else { return }
        sound.volume = volume
        sound.play()
    }
}
