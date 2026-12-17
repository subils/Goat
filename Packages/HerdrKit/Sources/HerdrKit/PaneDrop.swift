import CoreGraphics
import Foundation

// Local addition (not upstream): a tab dragged over the terminal area drops onto a pane's
// card to make a split, as editor tabs do in Xcode. The pointer picks the side of the card
// the dragged pane will take (half of it); the middle third is no split. Plain values,
// so the rules are tested without a window.

/// The side of a pane's card a dropped pane takes.
public enum PaneDropZone: String, Sendable, CaseIterable, Equatable {
    case left, right, top, bottom

    /// herdr's split that puts the two panes side by side (`right`) or stacked (`down`).
    public var direction: SplitDirection { self == .left || self == .right ? .right : .down }
    /// The same, as `pane.move` takes it.
    public var moveDirection: PaneMoveDestination.SplitDirection { direction == .right ? .right : .down }
    /// Whether the dropped pane comes first (left or on top). herdr's `pane.move` only
    /// splits to the right or down, so these are a move and then a `pane.swap`.
    public var leading: Bool { self == .left || self == .top }

    /// The zone under `point` in a card's `rect`: the side it is nearest to, measured in
    /// the card's own proportions, or nil in the middle third both ways (no split) and
    /// outside the card.
    public static func at(_ point: CGPoint, in rect: CGRect) -> PaneDropZone? {
        guard rect.width > 0, rect.height > 0, rect.contains(point) else { return nil }
        let x = (point.x - rect.minX) / rect.width
        let y = (point.y - rect.minY) / rect.height
        if (1.0 / 3...2.0 / 3).contains(x), (1.0 / 3...2.0 / 3).contains(y) { return nil }
        let distances: [(PaneDropZone, CGFloat)] = [(.left, x), (.right, 1 - x), (.top, y), (.bottom, 1 - y)]
        return distances.min { $0.1 < $1.1 }?.0
    }
}

extension LayoutNode {
    /// The tree once `newPaneID` has been dropped on `target`'s `zone`: the target's leaf
    /// split in two halves, the new pane on that side, as herdr lays out a move (ratio 0.5)
    /// followed by a swap for the left and top. Unchanged when `target` isn't in the tree.
    public func splitting(_ target: String, with newPaneID: String, zone: PaneDropZone) -> LayoutNode {
        switch self {
        case .pane(let paneID):
            guard paneID == target else { return self }
            let new = LayoutNode.pane(paneID: newPaneID)
            return .split(direction: zone.direction, ratio: 0.5,
                          first: zone.leading ? new : self, second: zone.leading ? self : new)
        case .split(let direction, let ratio, let first, let second):
            return .split(direction: direction, ratio: ratio,
                          first: first.splitting(target, with: newPaneID, zone: zone),
                          second: second.splitting(target, with: newPaneID, zone: zone))
        }
    }
}
