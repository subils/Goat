import AppKit
import SwiftUI

/// Mouse handling for a sidebar row that can be dragged up and down. AppKit rather than
/// gestures, as for tabs: the press never moves the window, the first click works in an
/// inactive window, and a click selects at once while a drag only starts past 4 pt.
struct RowMouseHost: NSViewRepresentable {
    struct MenuItem {
        let title: String
        let action: () -> Void
        static let separator = MenuItem(title: "", action: {})
        var isSeparator: Bool { title.isEmpty }
    }

    let onClick: () -> Void
    var onDoubleClick: () -> Void = {}
    var onDrag: ((CGFloat) -> Void)?
    var onDragEnd: ((CGFloat) -> Void)?
    /// Pressed and let go, for the row's press feedback; a drag lets go of the press.
    var onPress: (Bool) -> Void = { _ in }
    var menu: () -> [MenuItem] = { [] }

    func makeNSView(context _: Context) -> RowMouseView { RowMouseView(frame: NSRect(x: 0, y: 0, width: 1, height: 1)) }
    func updateNSView(_ view: RowMouseView, context _: Context) { view.host = self }
}

final class RowMouseView: NSView {
    var host: RowMouseHost?
    private var startY: CGFloat = 0
    private var dragged = false

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        startY = event.locationInWindow.y
        dragged = false
        host?.onPress(true)
        if event.clickCount == 2 { host?.onDoubleClick() } else { host?.onClick() }
    }

    /// Down is positive, as in SwiftUI; window y grows upwards.
    override func mouseDragged(with event: NSEvent) {
        guard let onDrag = host?.onDrag else { return }
        let offset = startY - event.locationInWindow.y
        guard dragged || abs(offset) > 4 else { return }
        if !dragged { host?.onPress(false) }
        dragged = true
        onDrag(offset)
    }

    override func mouseUp(with event: NSEvent) {
        host?.onPress(false)
        guard dragged else { return }
        dragged = false
        host?.onDragEnd?(startY - event.locationInWindow.y)
    }

    override func menu(for _: NSEvent) -> NSMenu? {
        guard let items = host?.menu(), !items.isEmpty else { return nil }
        let menu = NSMenu()
        for (index, item) in items.enumerated() {
            if item.isSeparator { menu.addItem(.separator()); continue }
            let entry = NSMenuItem(title: item.title, action: #selector(pick(_:)), keyEquivalent: "")
            entry.target = self
            entry.tag = index
            entry.representedObject = item.action as AnyObject
            menu.addItem(entry)
        }
        return menu
    }

    @objc private func pick(_ sender: NSMenuItem) {
        (sender.representedObject as? () -> Void)?()
    }
}
