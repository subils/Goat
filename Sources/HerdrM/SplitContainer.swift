import AppKit
import SwiftUI

/// Tracks which attach view holds the keyboard by KVO-observing the key window's
/// `firstResponder`, so a click into another pane of a tab layout moves the selection.
///
/// `NSWindow.firstResponder` is documented as KVO-observable. `NSApplication.keyWindow`
/// is NOT documented as such, but was verified empirically to fire — including on the
/// transitions through nil — so the observer reinstalls itself when the key window
/// changes. Treat that half as a measured, non-contractual dependency on AppKit.
///
/// AppKit changes `firstResponder` and `keyWindow` on the main thread, so the callback
/// is delivered there too.
final class SplitFocusTracker {
    /// Reports whether a view is an attach view. Backed by the attach registry's live
    /// views: kept-alive attaches persist across selection switches, and only the
    /// visible ones are focusable.
    var isAgentView: (NSView) -> Bool = { _ in false }
    /// Called with the attach view that now holds the keyboard, so a click into
    /// another pane of a tab layout can move the selection there.
    var onAttachViewFocused: ((NSView) -> Void)?

    private var keyWindowObservation: NSKeyValueObservation?
    private var firstResponderObservation: NSKeyValueObservation?

    func start() {
        keyWindowObservation = NSApp.observe(\.keyWindow, options: [.new]) { [weak self] _, _ in
            self?.installFirstResponderObserver()
        }
        installFirstResponderObserver()
    }

    private func installFirstResponderObserver() {
        firstResponderObservation?.invalidate()
        firstResponderObservation = NSApp.keyWindow?.observe(
            \.firstResponder,
            options: [.new]
        ) { [weak self] _, _ in
            self?.updateActiveSide()
        }
        updateActiveSide()
    }

    private func updateActiveSide() {
        guard let responder = NSApp.keyWindow?.firstResponder as? NSView else { return }
        var view: NSView? = responder
        while let current = view {
            if isAgentView(current) {
                onAttachViewFocused?(current)
                return
            }
            view = current.superview
        }
    }

    deinit {
        keyWindowObservation?.invalidate()
        firstResponderObservation?.invalidate()
    }
}

extension View {
    /// Herdr's `veil`: the terminal's own background over a pane that doesn't have the
    /// keyboard, so its text fades toward the theme in light and dark alike. Clicks go
    /// through. Always in place, so a pane keeps its identity when the veil lifts.
    func veiled(_ veiled: Bool) -> some View {
        overlay {
            Theme.terminalBackground
                .opacity(veiled ? PaneVeil.amount : 0)
                .allowsHitTesting(false)
                .animation(.easeOut(duration: 0.12), value: veiled)
        }
    }
}

enum PaneVeil {
    static let amount = 0.3
}
