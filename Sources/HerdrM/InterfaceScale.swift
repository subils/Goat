import AppKit
import Observation
import SwiftUI

// Local addition (not upstream): one factor for the size of everything, as Herdr's zoom.

/// Sizes in the code are Herdr's at zoom 1 and every one goes through `ui(_:)`, so text is
/// laid out at its real size and stays sharp. A view that calls `ui(_:)` in its body
/// follows changes by itself (Observation); nothing is rebuilt, so terminals keep running.
@Observable
final class InterfaceScale {
    static let shared = InterfaceScale()

    static let defaultsKey = "interface.scale"
    /// The user's Herdr runs at zoom 1.3.
    static let defaultFactor: Double = 1.3
    static let range: ClosedRange<Double> = 0.8...1.8
    static let step = 0.1

    private(set) var factor: Double

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Upstream's tests measure their views at 1.
        let base = LaunchEnvironment.isTestHost ? 1 : Self.defaultFactor
        factor = Self.clamp(defaults.object(forKey: Self.defaultsKey) as? Double ?? base)
    }

    func set(_ value: Double) {
        let value = Self.clamp(value)
        guard value != factor else { return }
        factor = value
        defaults.set(value, forKey: Self.defaultsKey)
    }

    func step(_ direction: Double) { set(factor + direction * Self.step) }
    func reset() { set(Self.defaultFactor) }

    /// Whole tenths, so stepping up and back down lands on the same size.
    static func clamp(_ value: Double) -> Double {
        (min(max(value, range.lowerBound), range.upperBound) * 10).rounded() / 10
    }
}

/// A size in points at 100 %, at the current interface size.
func ui(_ value: CGFloat) -> CGFloat { value * InterfaceScale.shared.factor }

extension View {
    /// For windows and sheets: text with no size of its own, and the system's controls,
    /// which only come in fixed sizes, follow the interface size as closely as they can.
    func scaledControls() -> some View { modifier(ScaledControls()) }
}

private struct ScaledControls: ViewModifier {
    func body(content: Content) -> some View {
        let factor = InterfaceScale.shared.factor
        content
            .font(.system(size: ui(13)))
            .controlSize(factor >= 1.2 ? .large : factor < 0.9 ? .small : .regular)
    }
}
