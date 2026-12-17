import AppKit
import SwiftUI

/// Sidebar width limits and where the chosen width is remembered.
enum SidebarWidth {
    /// At 100 %, like the width stored; Aster's. `RootView` keeps room for the terminal.
    static let defaultWidth: Double = Aster.sidebarWidth
    static let range: ClosedRange<Double> = 200...480
    static let storageKey = "sidebar.width"

    static func clamp(_ value: Double) -> Double {
        Swift.min(Swift.max(value, range.lowerBound), range.upperBound)
    }
}

/// The edge between the sidebar and the content card. Drag it to resize the sidebar;
/// double-click it to go back to the default width. Nothing is drawn; the grab area is
/// 7pt wide and straddles the card's edge, so the parent must keep this view above the
/// detail pane (`.zIndex`).
struct SidebarResizeDivider: View {
    @Binding var width: Double
    let collapsed: Bool

    var body: some View {
        // No line: the card's edge parts the sidebar from the terminal, as in Aster.
        Color.clear
            .frame(width: 0)
            .overlay {
                if !collapsed {
                    SidebarResizeHandle(width: $width).frame(width: 7)
                }
            }
    }
}

/// AppKit rather than `DragGesture`: an NSView can take the first click in an
/// inactive window (`acceptsFirstMouse`), and its cursor rect is managed by
/// AppKit instead of an `onHover` that the terminal's I-beam can override.
private struct SidebarResizeHandle: NSViewRepresentable {
    @Binding var width: Double

    func makeNSView(context: Context) -> SidebarResizeHandleView {
        // Non-zero seed frame, as in SidebarRowDragHost (#42).
        SidebarResizeHandleView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
    }

    func updateNSView(_ view: SidebarResizeHandleView, context: Context) {
        view.currentWidth = { width }
        view.setWidth = { width = $0 }
    }
}

final class SidebarResizeHandleView: NSView {
    var currentWidth: () -> Double = { SidebarWidth.defaultWidth }
    var setWidth: (Double) -> Void = { _ in }

    /// Pointer x in window coordinates and sidebar width when the drag began.
    /// Window coordinates, because this view moves with the width it changes.
    private var dragStart: (x: CGFloat, width: Double)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            dragStart = nil
            setWidth(SidebarWidth.defaultWidth)
            return
        }
        dragStart = (event.locationInWindow.x, SidebarWidth.clamp(currentWidth()))
    }

    override func mouseDragged(with event: NSEvent) {
        follow(event)
    }

    /// AppKit can coalesce the last drag into the release, so the release
    /// point is applied too (measured in the Debug app: 7pt short without it).
    override func mouseUp(with event: NSEvent) {
        follow(event)
        dragStart = nil
    }

    private func follow(_ event: NSEvent) {
        guard let start = dragStart else { return }
        setWidth(SidebarWidth.clamp(start.width + (event.locationInWindow.x - start.x) / InterfaceScale.shared.factor))
    }
}

/// The sidebar, the resize line and the detail pane side by side. Owns the
/// remembered width; `store` is injectable so tests do not touch the app's
/// defaults.
///
/// Hiding and showing the sidebar slides it with `Motion.move`. The terminals don't follow
/// the slide frame by frame: each size change reflows every line and resizes the shell, so
/// while it moves they keep the widest size they will have (`heldDetailWidth`) and are
/// resized once, at the start of a hide or the end of a show.
struct SidebarSplit<Sidebar: View, Detail: View>: View {
    let collapsed: Bool
    @AppStorage private var storedWidth: Double
    /// What is drawn; follows `collapsed` with the animation.
    @State private var shownCollapsed: Bool
    @State private var heldWidth: CGFloat?
    @State private var totalWidth: CGFloat = 0
    /// Which slide is the latest, so an interrupted one doesn't release the hold early.
    @State private var turn = 0
    @Environment(\.displayScale) private var displayScale
    private let sidebar: (CGFloat) -> Sidebar
    private let detail: () -> Detail

    init(
        collapsed: Bool,
        store: UserDefaults = .standard,
        @ViewBuilder sidebar: @escaping (CGFloat) -> Sidebar,
        @ViewBuilder detail: @escaping () -> Detail
    ) {
        self.collapsed = collapsed
        _storedWidth = AppStorage(wrappedValue: SidebarWidth.defaultWidth, SidebarWidth.storageKey, store: store)
        _shownCollapsed = State(initialValue: collapsed)
        self.sidebar = sidebar
        self.detail = detail
    }

    var body: some View {
        // On a whole pixel, or the terminals beside it would sit between two.
        let width = (ui(SidebarWidth.clamp(storedWidth)) * displayScale).rounded() / displayScale
        HStack(spacing: 0) {
            // Laid out at full width and clipped, so collapsing slides it out
            // instead of squeezing its rows.
            sidebar(width)
                .modifier(SidebarReveal(shown: shownCollapsed ? 0 : width, scale: displayScale))
            // Above the detail pane: half the grab area lies over the terminal. Not animated:
            // a line a fraction of a point wide would move the terminals off whole pixels.
            SidebarResizeDivider(width: $storedWidth, collapsed: shownCollapsed)
                .transaction { $0.animation = nil }
                .ignoresSafeArea()
                .zIndex(1)
            detail()
                .environment(\.sidebarShownCollapsed, shownCollapsed)
                .environment(\.heldDetailWidth, heldWidth)
        }
        .background(GeometryReader { proxy in
            Color.clear
                .onAppear { totalWidth = proxy.size.width }
                .onChange(of: proxy.size.width) { _, width in totalWidth = width }
        })
        .onChange(of: collapsed) { _, now in slide(to: now) }
    }

    private func slide(to now: Bool) {
        turn += 1
        guard let move = Motion.move else {
            shownCollapsed = now
            heldWidth = nil
            return
        }
        let mine = turn
        // With the sidebar out of the way the card is the whole window wide, less its insets.
        heldWidth = totalWidth - 2 * Aster.cardInset
        withAnimation(move, completionCriteria: .logicallyComplete) {
            shownCollapsed = now
        } completion: {
            if mine == turn { heldWidth = nil }
        }
    }
}

/// How much of the sidebar shows, laid out at full width and clipped, so it slides out
/// instead of squeezing its rows. Every frame lands on a whole pixel: the terminals beside
/// it then keep their exact width, where half-pixel steps would resize them every frame.
private struct SidebarReveal: ViewModifier, Animatable {
    var shown: CGFloat
    let scale: CGFloat

    var animatableData: CGFloat {
        get { shown }
        set { shown = newValue }
    }

    func body(content: Content) -> some View {
        content
            .frame(width: (shown * scale).rounded() / scale, alignment: .trailing)
            .clipped()
    }
}

extension EnvironmentValues {
    /// While the sidebar slides, the width the terminals keep (see `SidebarSplit`).
    @Entry var heldDetailWidth: CGFloat? = nil
    /// The sidebar as drawn, which lags `collapsed` while it slides.
    @Entry var sidebarShownCollapsed = false
}

extension View {
    /// Lays the view out at `width` when one is given, from the leading edge, letting it
    /// run past the right edge of the space it has. The structure is the same either way,
    /// so terminals inside keep their identity.
    func heldWidth(_ width: CGFloat?) -> some View {
        Color.clear.overlay(alignment: .topLeading) {
            frame(width: width)
        }
    }
}
