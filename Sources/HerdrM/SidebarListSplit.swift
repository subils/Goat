import AppKit
import SwiftUI

/// The share of the sidebar's lists that Spaces takes, the rest going to Agents. Kept as a
/// proportion, so it holds at any window height and interface size. Herdr splits them in
/// half; dragging the line between them moves it, a double click puts it back.
enum SidebarListShare {
    static let storageKey = "sidebar.spacesShare"
    static let defaultShare = 0.5
}

/// Spaces above, agents below, and the line between them, which drags up and down. Each
/// part keeps at least its title and one row; whatever doesn't fit scrolls. The heights
/// come from the share alone, so collapsing Idle or a subagent appearing moves nothing.
struct SidebarListSplit<Top: View, Bottom: View>: View {
    let topMinimum: CGFloat
    let bottomMinimum: CGFloat
    @ViewBuilder let top: () -> Top
    @ViewBuilder let bottom: () -> Bottom
    @AppStorage(SidebarListShare.storageKey) private var share = SidebarListShare.defaultShare

    var body: some View {
        GeometryReader { proxy in
            let total = max(0, proxy.size.height - 1)
            let topHeight = height(for: share, in: total)
            VStack(spacing: 0) {
                top()
                    .frame(height: topHeight, alignment: .top)
                    .clipped()
                // No line, as in Aster: the handle over it shows the resize cursor.
                Color.clear
                    .frame(height: 1)
                    .overlay {
                        SidebarListSplitHandle(
                            topHeight: { height(for: share, in: total) },
                            setTopHeight: { share = total > 0 ? Double(clamp($0, in: total) / total) : share },
                            reset: { share = SidebarListShare.defaultShare }
                        )
                        .frame(height: ui(6))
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

/// AppKit, as `SidebarResizeHandle`: the first click works in an inactive window, the
/// cursor rect is AppKit's, and the press never starts a window drag.
private struct SidebarListSplitHandle: NSViewRepresentable {
    let topHeight: () -> CGFloat
    let setTopHeight: (CGFloat) -> Void
    let reset: () -> Void

    func makeNSView(context: Context) -> SidebarListSplitHandleView {
        SidebarListSplitHandleView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
    }

    func updateNSView(_ view: SidebarListSplitHandleView, context: Context) {
        view.topHeight = topHeight
        view.setTopHeight = setTopHeight
        view.reset = reset
    }
}

final class SidebarListSplitHandleView: NSView {
    var topHeight: () -> CGFloat = { 0 }
    var setTopHeight: (CGFloat) -> Void = { _ in }
    var reset: () -> Void = {}
    /// Pointer y in window coordinates and the top part's height when the drag began.
    private var dragStart: (y: CGFloat, height: CGFloat)?

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeUpDown)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            dragStart = nil
            reset()
            return
        }
        dragStart = (event.locationInWindow.y, topHeight())
    }

    override func mouseDragged(with event: NSEvent) { follow(event) }

    override func mouseUp(with event: NSEvent) {
        follow(event)
        dragStart = nil
    }

    private func follow(_ event: NSEvent) {
        guard let start = dragStart else { return }
        // Window y grows upwards; the line goes down as the pointer does.
        setTopHeight(start.height - (event.locationInWindow.y - start.y))
    }
}
