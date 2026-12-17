import AppKit
import SwiftUI

// Local addition (not upstream): Goat's motion, three animations and "none".
//
// - none: selection, keyboard shortcuts, switching spaces, a hover coming in, and
//   everything inside a terminal. What the keyboard asks for is there in the same frame.
// - `quick`: colour and opacity only (a hover leaving, a press letting go, the veil).
// - `move`: anything that changes place or size. A spring, so a move that is
//   interrupted carries on from where it is, with its speed, instead of starting over.
// - `notice`: once, when an agent finishes or needs you.
//
// Animate a view's own value with `.animation(_:value:)`, never with `withAnimation`
// around a change to `AppModel`: the terminals read the model too.
enum Motion {
    /// Reduce Motion: nothing slides or grows; what comes and goes does so at once.
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static let quick: Animation = Animation.easeOut(duration: 0.12).speed(1 / slowMotion)
    static var move: Animation? { reduced ? nil : Animation.spring(response: 0.28, dampingFraction: 0.86).speed(1 / slowMotion) }
    static var notice: Animation { reduced ? quick : Animation.spring(response: 0.32, dampingFraction: 0.62).speed(1 / slowMotion) }

    /// Debug builds: `GOAT_SLOWMO=4` plays every animation four times slower, for films
    /// whose frames can't keep up with the real speed. Release builds: always 1.
    static let slowMotion: Double = {
        #if DEBUG
        if let value = ProcessInfo.processInfo.environment["GOAT_SLOWMO"].flatMap(Double.init), value > 0 { return value }
        #endif
        return 1
    }()

    /// Runs `change` with no animation at all, the implicit ones included.
    static func instantly(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }
}

extension View {
    /// A highlight that comes in at once and fades out with `quick`, as macOS's do.
    func hoverFade(_ on: Bool) -> some View {
        animation(on ? nil : Motion.quick, value: on)
    }
}
