import CoreGraphics
import HerdrKit
import SwiftUI

// Local addition (not upstream): the panes of a split tab as cards of their own, and how
// they come and go.
//
// Each pane of a split is a `floatingCard()` (the right panel's card), `Theme.cardGap`
// apart, straight on the window's material: nothing is drawn behind them, so the gaps
// and the outer corners show the window's glass. When a pane joins or leaves the tab on
// screen (⌘D, a subagent opened from the Agents card, a pane closed, herdr's zoom) the
// cards spring to their new places with `Motion.move`: the cards that stay slide and
// resize to make room, a new one grows out of the edge it was split from into the room
// they leave, and one that goes shrinks into that edge as its neighbour takes the room
// (`edge(of:in:)`), so cards never overlap on the way. Terminals never resize on a frame
// of that: each is held at the smaller of its size before and after (taken at once) and
// gets its final size once the cards have settled, as the right panel's cards do
// (`InspectorHost.heldTerminal`). A closed pane's card is empty from the click on.

/// What the terminal area shows: one pane alone (`tree` nil), or a tab's split tree
/// (two panes or more) as herdr lays it out, without panes that are already gone.
struct PaneArrangement: Equatable {
    var deviceID: UUID?
    var tabID: String?
    var tree: LayoutNode?
    var single: String?

    var paneIDs: Set<String> {
        if let tree { return Set(tree.paneIDs) }
        return single.map { [$0] } ?? []
    }

    /// Only a change of panes within the same tab moves the cards. Another tab, space or
    /// selection shows at once, as selection always does.
    func moves(to next: PaneArrangement) -> Bool {
        tabID != nil && deviceID == next.deviceID && tabID == next.tabID
            && !paneIDs.isEmpty && !next.paneIDs.isEmpty && paneIDs != next.paneIDs
    }

    /// The gap kept under the tab bar when the panes are cards: the same as a card keeps
    /// to the window's edge.
    static var topInset: CGFloat { Theme.cardGap - (Aster.barZone - Aster.barTop - Aster.barHeight) }

    /// Each pane's card in an area of `size`: the whole area for a pane alone, herdr's
    /// split under the bar's gap for a tab of cards.
    func frames(in size: CGSize, overrides: [SplitPath: Double] = [:]) -> [String: CGRect] {
        let bounds = CGRect(origin: .zero, size: size)
        guard let tree else { return single.map { [$0: bounds] } ?? [:] }
        let area = CGRect(x: 0, y: Self.topInset, width: size.width, height: max(0, size.height - Self.topInset))
        let solved = TabLayoutGeometry.solve(tree, in: area, gap: Theme.cardGap, overrides: overrides)
        return Dictionary(solved.panes.map { ($0.paneID, $0.rect) }, uniquingKeysWith: { first, _ in first })
    }

    func dividers(in size: CGSize, overrides: [SplitPath: Double]) -> [DividerFrame] {
        guard let tree else { return [] }
        let area = CGRect(x: 0, y: Self.topInset, width: size.width, height: max(0, size.height - Self.topInset))
        return TabLayoutGeometry.solve(tree, in: area, gap: Theme.cardGap, overrides: overrides).dividers
    }

    /// Where a pane of the split grows from, or shrinks into: a sliver on the far side of
    /// its card from the pane it was split from (its sibling in the tree), so the sibling's
    /// edge and its own move together, `Theme.cardGap` apart.
    func edge(of paneID: String, in size: CGSize) -> CGRect? {
        guard let tree, let rect = frames(in: size)[paneID], let (direction, second) = tree.parent(of: paneID) else { return nil }
        switch (direction, second) {
        case (.right, true): return CGRect(x: rect.maxX, y: rect.minY, width: 0, height: rect.height)
        case (.right, false): return CGRect(x: rect.minX, y: rect.minY, width: 0, height: rect.height)
        case (.down, true): return CGRect(x: rect.minX, y: rect.maxY, width: rect.width, height: 0)
        case (.down, false): return CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 0)
        }
    }

    /// Room for each pane's terminal: its card without the header a card of a split has.
    func terminalSizes(in size: CGSize) -> [String: CGSize] {
        let header = tree == nil ? 0 : PaneHeader.height
        return frames(in: size).mapValues { CGSize(width: $0.width, height: max(0, $0.height - header)) }
    }
}

/// The cards' motion, kept by `DetailView` for its own animation (never `AppModel`).
struct PaneCardMotion {
    /// The last arrangement the model asked for and this view took in.
    var settled = PaneArrangement()
    /// While the cards move (to the view's own animated arrangement, a separate state so
    /// that only it carries the animation), what each pane's terminal is held at.
    var moving = false
    var held: [String: CGSize] = [:]
    /// Panes joining or leaving, and the sliver each grows from or shrinks into
    /// (`PaneArrangement.edge`): drawn there while the arrangement shown doesn't have them.
    var edges: [String: CGRect] = [:]
    var generation = 0

    /// What to draw now. A change the model made that hasn't been taken in yet (the
    /// view's `onChange` runs after the frame that saw it) still shows the arrangement
    /// it starts from, so the motion never begins with a frame of where it ends.
    func arrangement(target: PaneArrangement, shown: PaneArrangement) -> PaneArrangement {
        if moving { return shown }
        return settled.moves(to: target) ? settled : target
    }

    /// Holds every terminal at no more than it is now, nor than it will be; panes that
    /// join get their final size from the start, panes that go keep theirs.
    static func held(before: [String: CGSize], after: [String: CGSize], current: [String: CGSize]) -> [String: CGSize] {
        var held: [String: CGSize] = [:]
        for (id, then) in after {
            let now = current[id] ?? before[id] ?? then
            held[id] = CGSize(width: min(now.width, then.width), height: min(now.height, then.height))
        }
        for (id, now) in before where after[id] == nil { held[id] = current[id] ?? now }
        return held
    }
}

extension AppModel {
    /// What the terminal area should show, from the selection, herdr's split tree for its
    /// tab and the panes the last snapshot still has (a pane closed leaves the tree a
    /// moment before herdr sends the new one), less those Goat is closing.
    var paneArrangement: PaneArrangement {
        guard selectedShellID == nil, let pane = selectedPane else { return PaneArrangement() }
        let tab = selectedTabRef
        let state = session(pane.deviceID)
        let closing = Set(closingPanes.filter { $0.deviceID == pane.deviceID }.map(\.paneID))
        let live = Set(state.panes.map(\.paneID)).union(state.agents.map(\.paneID)).subtracting(closing)
        let tree = visibleTabLayout?.root.keeping { live.contains($0) }
        if let tree, tree.paneCount > 1 {
            return PaneArrangement(deviceID: pane.deviceID, tabID: tab?.tabID, tree: tree, single: nil)
        }
        return PaneArrangement(deviceID: pane.deviceID, tabID: tab?.tabID, tree: nil,
                               single: tree?.paneIDs.first ?? pane.paneID)
    }
}

private extension LayoutNode {
    /// The split holding a pane directly: its direction, and whether the pane is its
    /// second child (right or below).
    func parent(of paneID: String) -> (SplitDirection, Bool)? {
        guard case .split(let direction, _, let first, let second) = self else { return nil }
        if case .pane(let id) = first, id == paneID { return (direction, false) }
        if case .pane(let id) = second, id == paneID { return (direction, true) }
        return first.parent(of: paneID) ?? second.parent(of: paneID)
    }
}
