import AppKit
import SwiftUI

/// The share of the sidebar's lists that Spaces takes, the rest going to Agents. Kept as a
/// proportion, so it holds at any window height and interface size. Herdr splits them in
/// half; dragging the Agents header moves it, a double click on it puts it back.
enum SidebarListShare {
    static let storageKey = "sidebar.spacesShare"
    static let defaultShare = 0.5
}

/// Spaces above, agents below, and between them the Agents header, which is the divider:
/// the whole row drags up and down (resize cursor, a grabber fading in on hover), as the
/// Tasks/Agents cards do, but drawn as the sidebar is, with no card. Each part keeps at
/// least its title and one row; whatever doesn't fit scrolls. The heights come from the
/// share alone, so collapsing Idle or a subagent appearing moves nothing.
struct SidebarListSplit<Top: View, Header: View, Bottom: View>: View {
    let topMinimum: CGFloat
    let bottomMinimum: CGFloat
    let headerHeight: CGFloat
    @ViewBuilder let top: () -> Top
    /// Told whether the pointer is over it or dragging it, for the affordance.
    @ViewBuilder let header: (_ active: Bool, _ dragging: Bool) -> Header
    @ViewBuilder let bottom: () -> Bottom
    @AppStorage(SidebarListShare.storageKey) private var share = SidebarListShare.defaultShare
    @State private var hovered = false
    @State private var dragging = false

    var body: some View {
        GeometryReader { proxy in
            let total = max(0, proxy.size.height - headerHeight)
            let topHeight = height(for: share, in: total)
            VStack(spacing: 0) {
                top()
                    .frame(height: topHeight, alignment: .top)
                    .clipped()
                header(hovered || dragging, dragging)
                    .frame(height: headerHeight)
                    .overlay {
                        SidebarListSplitHandle(
                            topHeight: { height(for: share, in: total) },
                            setTopHeight: { share = total > 0 ? Double(clamp($0, in: total) / total) : share },
                            reset: { withAnimation(Motion.move) { share = SidebarListShare.defaultShare } },
                            onHover: { hovered = $0 },
                            onDrag: { dragging = $0 }
                        )
                    }
                    .zIndex(1)
                bottom()
                    .frame(maxHeight: .infinity, alignment: .top)
                    .clipped()
            }
        }
    }

    private func height(for share: Double, in total: CGFloat) -> CGFloat {
        clamp(total * CGFloat(share), in: total)
    }

    /// Agents keep their minimum before Spaces does when the window is too short for both.
    private func clamp(_ top: CGFloat, in total: CGFloat) -> CGFloat {
        max(min(top, total - bottomMinimum), min(topMinimum, total)).rounded()
    }
}

/// The divider's mark: a short grabber in the middle of the header, there only while the
/// pointer is over it, a little brighter while it drags. No line, no pill.
struct SidebarSplitGrabber: View {
    let active: Bool
    let dragging: Bool

    var body: some View {
        Capsule(style: .continuous)
            .fill(Theme.sidebarLabel)
            .frame(width: ui(22), height: ui(3))
            .opacity(active ? (dragging ? 0.75 : 0.4) : 0)
            .hoverFade(active)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// AppKit, as `SidebarResizeHandle`: the first click works in an inactive window, the
/// cursor rect is AppKit's, and the press never starts a window drag.
private struct SidebarListSplitHandle: NSViewRepresentable {
    let topHeight: () -> CGFloat
    let setTopHeight: (CGFloat) -> Void
    let reset: () -> Void
    let onHover: (Bool) -> Void
    let onDrag: (Bool) -> Void

    func makeNSView(context: Context) -> SidebarListSplitHandleView {
        SidebarListSplitHandleView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
    }

    func updateNSView(_ view: SidebarListSplitHandleView, context: Context) {
        view.topHeight = topHeight
        view.setTopHeight = setTopHeight
        view.reset = reset
        view.onHover = onHover
        view.onDrag = onDrag
    }
}

final class SidebarListSplitHandleView: NSView {
    var topHeight: () -> CGFloat = { 0 }
    var setTopHeight: (CGFloat) -> Void = { _ in }
    var reset: () -> Void = {}
    var onHover: (Bool) -> Void = { _ in }
    var onDrag: (Bool) -> Void = { _ in }
    /// Pointer y in window coordinates and the top part's height when the drag began.
    private var dragStart: (y: CGFloat, height: CGFloat)?
    private var tracking: NSTrackingArea?

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeUpDown)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { onHover(true) }
    override func mouseExited(with event: NSEvent) { onHover(false) }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            dragStart = nil
            reset()
            return
        }
        dragStart = (event.locationInWindow.y, topHeight())
        onDrag(true)
    }

    override func mouseDragged(with event: NSEvent) { follow(event) }

    override func mouseUp(with event: NSEvent) {
        follow(event)
        dragStart = nil
        onDrag(false)
    }

    private func follow(_ event: NSEvent) {
        guard let start = dragStart else { return }
        // Window y grows upwards; the header goes down as the pointer does.
        setTopHeight(start.height - (event.locationInWindow.y - start.y))
    }
}
