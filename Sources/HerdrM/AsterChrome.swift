import AppKit
import SwiftUI

// Local addition (not upstream): Goat's look, measured on the Aster browser (user's
// decision, 17/12/2026). Every size is Aster's at 100 % and goes through `ui(_:)`, so the
// default 130 % is Aster scaled up. Measures and how they were taken: AGENTS.md.

enum Aster {
    // Window
    /// The traffic lights' centre, from the window's top and from its leading edge.
    static var lightsCentre: CGFloat { ui(21.6) }
    /// The sidebar button's centre, from the leading edge, on the lights' line.
    static var sidebarButtonCentre: CGFloat { ui(98.6) }
    /// The content card: its gap to the window's top, trailing and bottom edges.
    static var cardInset: CGFloat { ui(8) }
    static var cardRadius: CGFloat { ui(10) }

    // Sidebar
    static let sidebarWidth: Double = 260
    /// Top of the two pinned tiles, from the window's top.
    static var tilesTop: CGFloat { ui(46) }
    static var tileHeight: CGFloat { ui(48) }
    static var tileGap: CGFloat { ui(7) }
    static var tileRadius: CGFloat { ui(10) }
    /// The pill of a row and the distance from one row to the next.
    static var rowHeight: CGFloat { ui(31) }
    static var rowPitch: CGFloat { ui(40) }
    static var rowRadius: CGFloat { ui(9) }
    /// Rows and tiles keep this far from the sidebar's edges.
    static var sideInset: CGFloat { ui(8) }
    /// Inside a row: the icon's box, its leading gap and the gap before the title.
    static var iconBox: CGFloat { ui(16) }
    static var iconLeading: CGFloat { ui(9.6) }
    static var iconGap: CGFloat { ui(9.6) }
    /// Section labels ("Spaces", "Agents") start here, from the sidebar's edge.
    static var labelLeading: CGFloat { ui(12) }
    static var labelHeight: CGFloat { ui(28) }
    /// The bottom bar: its buttons' centre line, from the window's bottom.
    static var footerHeight: CGFloat { ui(48) }

    // Top bar, inside the card
    static var barTop: CGFloat { ui(8) }
    static var barHeight: CGFloat { ui(34) }
    /// The bar's whole height in the card: the pill and the gap under it.
    static var barZone: CGFloat { ui(46) }
    /// One tab alone is a centred pill this wide, as Aster's address bar.
    static var pillWidth: CGFloat { ui(481) }
    static var tabGap: CGFloat { ui(6) }

    // ⌘K
    /// ⌘K: centred on the window, its top 144 px (194.6 pt) below the window's.
    static var paletteTop: CGFloat { ui(194.6) }
    static var paletteWidth: CGFloat { ui(557) }
    static var paletteRadius: CGFloat { ui(13) }
    static var paletteRowHeight: CGFloat { ui(34) }
}

/// The window's background behind the sidebar and around the card: the system HUD
/// material, blending what lies behind the window, under an even veil (white 62 % light,
/// black 50 % dark). No tint of our own: the desktop's colours come through, as in Aster.
struct WindowMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        // Always as in a key window: an inactive window would turn it flat grey.
        view.state = .active
        let veil = VeilView(frame: view.bounds)
        veil.autoresizingMask = [.width, .height]
        view.addSubview(veil)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}

    final class VeilView: NSView {
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override var wantsUpdateLayer: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func updateLayer() {
            let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            layer?.backgroundColor = (dark ? NSColor.black.withAlphaComponent(0.5)
                                           : NSColor.white.withAlphaComponent(0.62)).cgColor
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            needsDisplay = true
        }
    }
}

extension View {
    /// A floating card, as Aster's content card: the terminal's own background, rounded,
    /// with a hairline edge and a faint shadow over the window's material. The terminal's
    /// card, each pane of a split and any panel over the material use it, so they match.
    ///
    /// `shown` false fades the card away and leaves the view's structure as it is, so a
    /// terminal inside keeps its identity (and its session) when panes split and join.
    func floatingCard(shown: Bool = true) -> some View {
        let shape = RoundedRectangle(cornerRadius: shown ? Theme.cardRadius : 0, style: .continuous)
        return background(Theme.floatingCard.opacity(shown ? 1 : 0))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.cardEdge, lineWidth: 0.5).opacity(shown ? 1 : 0).allowsHitTesting(false))
            .background(shape.fill(Theme.floatingCard)
                .shadow(color: Theme.cardShadow, radius: Theme.cardShadowRadius, y: Theme.cardShadowY)
                .opacity(shown ? 1 : 0))
            .animation(Motion.quick, value: shown)
    }
}

extension AppModel {
    /// Panes share the card area: each is then its own floating card, `Theme.cardGap` apart,
    /// and the card behind them gives way to the window's material.
    var showsPaneCards: Bool {
        selectedShellID == nil && visibleTabLayout != nil
    }
}

extension View {
    /// One of Aster's sidebar rows: 31 pt tall, 40 pt from the next, the selected one in a
    /// light pill. A row being dragged is solid and casts a little shadow over the others.
    func asterRow(selected: Bool, hovered: Bool, lifted: Bool = false, pressed: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: Aster.rowRadius, style: .continuous)
        return frame(height: Aster.rowHeight)
            // A press shows at once and lets go with `quick`; so does a hover.
            .background(shape.fill(Theme.rowPress).opacity(pressed ? 1 : 0).hoverFade(pressed))
            .background(shape.fill(Theme.rowHover).opacity(hovered && !selected ? 1 : 0).hoverFade(hovered))
            .background(shape
                .fill(selected ? Theme.rowPill : .clear)
                .shadow(color: selected ? Theme.rowPillShadow : .clear, radius: ui(1), y: ui(0.5)))
            .background {
                shape.fill(Theme.sidebarSolid)
                    .shadow(color: .black.opacity(0.18), radius: ui(5), y: ui(1.5))
                    .opacity(lifted ? 1 : 0)
                    // Solid from the first frame (a row passing over others must hide them), and
                    // settles with quick.
                    .animation(lifted ? nil : Motion.quick, value: lifted)
            }
            .contentShape(Rectangle())
            .frame(height: Aster.rowPitch)
            .contentShape(Rectangle())
    }
}

/// A sidebar row as a button: Aster's pill, hover and press.
struct AsterRowButtonStyle: ButtonStyle {
    let selected: Bool
    let hovered: Bool
    var lifted = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.asterRow(selected: selected, hovered: hovered, lifted: lifted,
                                     pressed: configuration.isPressed && !lifted)
    }
}

/// Icon buttons in the bar, the sidebar and the tabs: a wash that shows at once on hover and
/// deepens while pressed, and lets go with `quick`. `radius` nil draws a circle.
struct AsterIconButtonStyle: ButtonStyle {
    var radius: CGFloat? = ui(7)
    /// A toggle that is on keeps the deeper wash.
    var on = false

    func makeBody(configuration: Configuration) -> some View {
        IconButtonBody(configuration: configuration, radius: radius, on: on)
    }

    private struct IconButtonBody: View {
        let configuration: Configuration
        let radius: CGFloat?
        let on: Bool
        @State private var hovered = false

        var body: some View {
            let pressed = configuration.isPressed
            let fill = pressed ? Theme.controlPress : on ? Theme.controlOn : Theme.controlHover
            let shown = pressed || on || hovered
            configuration.label
                .background {
                    Group {
                        if let radius {
                            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill)
                        } else {
                            Circle().fill(fill)
                        }
                    }
                    .opacity(shown ? 1 : 0)
                    .hoverFade(shown)
                }
                .onHover { hovered = $0 }
        }
    }
}

/// The loader of a sidebar row, drawn by SwiftUI so it slides with its row when the row
/// moves between groups (an NSView's frame isn't animated and would jump). It keeps the
/// phase of `WorkingSpinner`, so it turns in step with the tab's and the header's: one
/// turn every 0.9 s, counted from the media clock's zero, at 30 frames a second.
struct RowSpinner: View {
    let color: Color
    /// Hidden loaders kept in place (so a row's marks move with it) don't redraw.
    var running = true
    static let period = 0.9

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let line = side * 3.2 / 24
            let inset = line / 2 + side / 12
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: Motion.reduced || !running)) { _ in
                let turn = Motion.reduced ? 0 : fmod(CACurrentMediaTime(), Self.period) / Self.period
                ZStack {
                    Circle().inset(by: inset).stroke(color.opacity(0.24), lineWidth: line)
                    // From 12 to 3 o'clock, then clockwise: WorkingSpinner's arc and turn.
                    Circle().inset(by: inset).trim(from: 0.75, to: 1)
                        .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(turn * 360))
                }
            }
            .frame(width: side, height: side)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityHidden(true)
    }
}
