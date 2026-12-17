import AppKit
import Observation
import SwiftUI

// Local addition (not upstream): the window's top row. Everything in it, the traffic
// lights included, sits on the line through the middle of the tab labels.

enum TitlebarMetrics {
    /// Distance from the window's top to the traffic lights' centre, as in Aster.
    static var line: CGFloat { Aster.lightsCentre }
    /// The first light's leading edge (the buttons are 14 pt, whatever the scale).
    static var lightsLeading: CGFloat { Aster.lightsCentre - 7 }
    /// The sidebar button's centre from the leading edge: Aster's, or past the lights with
    /// a gap at small interface sizes, where the lights (which don't scale) come close.
    static var buttonX: CGFloat { max(Aster.sidebarButtonCentre, WindowChrome.shared.lightsTrailing + ui(8) + ui(13)) }
    /// The sidebar button's centre with the sidebar shown: beside the lights, on their line.
    static var buttonShown: CGPoint { CGPoint(x: buttonX, y: Aster.lightsCentre) }
    /// With the sidebar hidden it leads the tab bar: on the tabs' line, past the lights (or at
    /// the card's edge in full screen, where they are gone).
    static var buttonHidden: CGPoint {
        CGPoint(x: WindowChrome.shared.isFullScreen ? Aster.cardInset + ui(10) + ui(13) : buttonX,
                y: Aster.cardInset + Aster.barTop + Aster.barHeight / 2)
    }
    /// Back and Forward follow the sidebar button, 26 pt buttons this far apart.
    static var buttonGap: CGFloat { ui(2) }
    /// From the sidebar button's centre to Forward's.
    static var buttonsSpan: CGFloat { 2 * (ui(26) + buttonGap) }
    /// Where the tabs start in the card with the sidebar hidden: past Forward.
    static var leading: CGFloat { buttonHidden.x + buttonsSpan + ui(13) + ui(8) - Aster.cardInset }
}

@Observable
final class WindowChrome {
    static let shared = WindowChrome()
    var isFullScreen = false
    /// The zoom button's trailing edge, as AppKit spaces the lights (`TrafficLightAligner`).
    var lightsTrailing: CGFloat = 68
}

extension View {
    /// A row as tall as the tab strip, with its content centred on the tabs' line.
    func onTitlebarLine() -> some View {
        frame(height: TabStripMetrics.tabHeight)
            .frame(height: TabStripMetrics.height, alignment: .bottom)
    }
}

/// Moves the traffic lights onto the line. AppKit puts them back whenever it lays out the
/// title bar, so this follows that bar's frame and corrects it in the same pass.
struct TrafficLightAligner: NSViewRepresentable {
    let line: CGFloat
    let height: CGFloat

    func makeNSView(context: Context) -> AlignerView { AlignerView() }

    func updateNSView(_ view: AlignerView, context: Context) {
        view.line = line
        view.height = height
        view.align()
    }

    final class AlignerView: NSView {
        var line: CGFloat = 0
        var height: CGFloat = 0
        private var aligning = false
        private weak var bar: NSView?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            bar = nil
            guard let window else { return }
            for name in [
                NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                NSWindow.willEnterFullScreenNotification, NSWindow.didExitFullScreenNotification,
            ] {
                NotificationCenter.default.addObserver(self, selector: #selector(windowChanged(_:)), name: name, object: window)
            }
            align()
        }

        deinit { NotificationCenter.default.removeObserver(self) }

        @objc private func windowChanged(_ note: Notification) {
            if note.name == NSWindow.willEnterFullScreenNotification { WindowChrome.shared.isFullScreen = true }
            if note.name == NSWindow.didExitFullScreenNotification { WindowChrome.shared.isFullScreen = false }
            align()
        }

        @objc private func barMoved() { align() }

        func align() {
            guard !aligning, height > 0, !WindowChrome.shared.isFullScreen,
                  let window, !window.styleMask.contains(.fullScreen),
                  let close = window.standardWindowButton(.closeButton),
                  let bar = close.superview?.superview
            else { return }
            aligning = true
            defer { aligning = false }
            if self.bar !== bar {
                self.bar = bar
                bar.postsFrameChangedNotifications = true
                NotificationCenter.default.addObserver(
                    self, selector: #selector(barMoved), name: NSView.frameDidChangeNotification, object: bar)
            }
            let frame = NSRect(x: bar.frame.minX, y: window.frame.height - height, width: bar.frame.width, height: height)
            if bar.frame != frame { bar.frame = frame }
            let buttons = [.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }
            let pitch = buttons.count > 1 ? max(20, buttons[1].frame.minX - buttons[0].frame.minX) : 20
            for (index, button) in buttons.enumerated() {
                button.setFrameOrigin(NSPoint(
                    x: TitlebarMetrics.lightsLeading + CGFloat(index) * pitch,
                    y: (height - line - button.frame.height / 2).rounded()
                ))
            }
            if let trailing = buttons.last?.frame.maxX, trailing != WindowChrome.shared.lightsTrailing {
                // Out of the layout pass that called this.
                DispatchQueue.main.async { WindowChrome.shared.lightsTrailing = trailing }
            }
        }
    }
}
