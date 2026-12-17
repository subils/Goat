import CoreGraphics
import Foundation

// Local addition (not upstream): how Goat's floating cards share the window. The cards
// tile it, as editor groups do in an IDE: a tree of rows and columns whose leaves are
// cards. Every region is filled, so there are no gaps: a card alone in a column is as
// tall as the column, two share it by their ratio. Only plain values live here, so the
// rules are tested without a window.

/// One floating card.
public enum TileCard: Hashable, Codable, Sendable {
    case terminal
    case tasks
    case agents
    /// The subscription's 5-hour and weekly use: a short readout of its own height.
    case usage

    /// Stacked with other open cards, it is as tall as its content (`TileGeometry`'s
    /// `compact`), takes no share of the column and has no handle; beside cards it fills
    /// its region as any card does. The only card beside the terminal, side by side, it is
    /// a narrow strip (`TileLayout.strip`).
    public var isCompact: Bool { self == .usage }
}

/// `row`: children side by side, left to right. `column`: stacked, top to bottom.
public enum TileAxis: String, Codable, Sendable {
    case row, column

    public var other: TileAxis { self == .row ? .column : .row }
}

public enum TileEdge: String, Codable, Sendable, CaseIterable {
    case left, right, top, bottom

    public var axis: TileAxis { self == .left || self == .right ? .row : .column }
    /// Whether the card goes before its neighbour along the axis.
    public var leading: Bool { self == .left || self == .top }
}

public indirect enum TileNode: Codable, Equatable, Sendable {
    case card(TileCard)
    /// Children along `axis`, with each one's share of the room; the shares add up to 1.
    case split(TileAxis, [TileNode], [Double])

    var isCompactCard: Bool {
        if case .card(let card) = self { return card.isCompact }
        return false
    }

    public var cards: [TileCard] {
        switch self {
        case .card(let card): [card]
        case .split(_, let children, _): children.flatMap(\.cards)
        }
    }

    public func node(at path: [Int]) -> TileNode? {
        guard let first = path.first else { return self }
        guard case .split(_, let children, _) = self, children.indices.contains(first) else { return nil }
        return children[first].node(at: Array(path.dropFirst()))
    }

    /// The path to `card`'s leaf.
    public func path(to card: TileCard) -> [Int]? {
        switch self {
        case .card(let leaf): return leaf == card ? [] : nil
        case .split(_, let children, _):
            for (index, child) in children.enumerated() {
                if let rest = child.path(to: card) { return [index] + rest }
            }
            return nil
        }
    }

    func replacing(at path: [Int], with node: TileNode) -> TileNode {
        guard let first = path.first else { return node }
        guard case .split(let axis, var children, let shares) = self, children.indices.contains(first) else { return self }
        children[first] = children[first].replacing(at: Array(path.dropFirst()), with: node)
        return .split(axis, children, shares)
    }

    /// Without single-child splits, with a split inside one of the same axis merged into
    /// it, and with shares that add up to 1.
    func normalised() -> TileNode {
        guard case .split(let axis, let children, let shares) = self else { return self }
        var flat: [TileNode] = []
        var flatShares: [Double] = []
        for (index, child) in children.enumerated() {
            let share = shares.indices.contains(index) ? max(shares[index], 0) : 1
            let child = child.normalised()
            if case .split(let inner, let grandchildren, let innerShares) = child, inner == axis {
                let total = innerShares.reduce(0, +)
                for (offset, grandchild) in grandchildren.enumerated() {
                    flat.append(grandchild)
                    flatShares.append(share * (total > 0 ? innerShares[offset] / total : 1 / Double(grandchildren.count)))
                }
            } else {
                flat.append(child)
                flatShares.append(share)
            }
        }
        if flat.count == 1 { return flat[0] }
        if axis == .column {
            for (index, child) in flat.enumerated() where child.isCompactCard { flatShares[index] = 0 }
        }
        let total = flatShares.reduce(0, +)
        let normal = total > 0 ? flatShares.map { $0 / total } : Array(repeating: 1 / Double(flat.count), count: flat.count)
        return .split(axis, flat, normal)
    }
}

/// Where a closed card was, so it comes back there.
public struct TileSpot: Codable, Equatable, Sendable {
    public var neighbour: TileCard
    public var edge: TileEdge
    /// Its part of the room it shared with the neighbour.
    public var share: Double
}

/// Where a dragged card would land.
public enum TileDrop: Equatable, Sendable {
    /// Against one edge of another card, taking half of it.
    case edge(TileCard, TileEdge)
    /// In another card's place, which takes the dragged card's.
    case swap(TileCard)
    /// Along a whole side of the window.
    case outer(TileEdge)
}

public struct TileLayout: Codable, Equatable, Sendable {
    public var root: TileNode
    /// Folded to their title. Only a card stacked with another can fold.
    public var folded: Set<TileCard>
    /// Where each closed card was.
    public var spots: [TileCard: TileSpot]

    public init(root: TileNode, folded: Set<TileCard> = [], spots: [TileCard: TileSpot] = [:]) {
        self.root = root
        self.folded = folded
        self.spots = spots
    }

    /// The terminal, with Tasks over Agents in a column on its right and Usage at its foot.
    public static let standard = TileLayout(root: .split(.row, [
        .card(.terminal),
        .split(.column, [.card(.tasks), .card(.agents), .card(.usage)], [0.5, 0.5, 0]),
    ], [0.72, 0.28]))

    public var cards: [TileCard] { root.cards }
    public func contains(_ card: TileCard) -> Bool { root.path(to: card) != nil }

    /// The compact card drawn as a narrow, full-height strip: Usage when it is the only
    /// card beside the terminal and they sit side by side (user, 17/12/2026: "si solo hay
    /// la columna de 5h y week… súper estrecho… las dos barras que ocupen todo el
    /// height"). Stacked over or under the terminal it stays a compact card.
    public var strip: TileCard? {
        let others = cards.filter { $0 != .terminal }
        guard others.count == 1, let only = others.first, only.isCompact, contains(.terminal),
              let path = root.path(to: only), !path.isEmpty,
              case .split(.row, _, _)? = root.node(at: Array(path.dropLast())) else { return nil }
        return only
    }

    // MARK: Closing and opening

    /// Without `card`. Its room goes to the neighbour it shared it with, and where it
    /// was is kept for `reopening`.
    public func removing(_ card: TileCard) -> TileLayout {
        guard let path = root.path(to: card), let last = path.last else { return self }
        let parentPath = Array(path.dropLast())
        guard case .split(let axis, var children, var shares)? = root.node(at: parentPath) else { return self }
        let neighbourIndex = last > 0 ? last - 1 : last + 1
        let neighbourNode = children[neighbourIndex]
        let given = shares[last]
        let share = given / max(given + shares[neighbourIndex], .ulpOfOne)
        // The leaf of the neighbour that touches the card: the last of the one before
        // it, or the first of the one after.
        let neighbour = last > 0 ? neighbourNode.cards.last! : neighbourNode.cards.first!
        let edge: TileEdge = switch (axis, last > 0) {
        case (.row, true): .right
        case (.row, false): .left
        case (.column, true): .bottom
        case (.column, false): .top
        }
        shares[neighbourIndex] += given
        children.remove(at: last)
        shares.remove(at: last)
        var copy = self
        copy.root = root.replacing(at: parentPath, with: .split(axis, children, shares)).normalised()
        copy.folded.remove(card)
        copy.spots[card] = TileSpot(neighbour: neighbour, edge: edge, share: share)
        return copy.tidied()
    }

    /// Back where it was, or a sensible place when that's gone.
    public func reopening(_ card: TileCard) -> TileLayout {
        guard !contains(card) else { return self }
        var copy = self
        copy.spots[card] = nil
        if let spot = spots[card], contains(spot.neighbour) {
            return copy.inserting(card, spot.edge, of: spot.neighbour, share: spot.share)
        }
        switch card {
        case .tasks where contains(.agents): return copy.inserting(card, .top, of: .agents)
        case .agents where contains(.tasks): return copy.inserting(card, .bottom, of: .tasks)
        case .usage where contains(.agents): return copy.inserting(card, .bottom, of: .agents)
        case .usage where contains(.tasks): return copy.inserting(card, .bottom, of: .tasks)
        default: return copy.inserting(card, toOuter: .right, share: 0.28)
        }
    }

    /// `card` against `target`'s edge, taking `share` of the target's room.
    public func inserting(_ card: TileCard, _ edge: TileEdge, of target: TileCard, share: Double = 0.5) -> TileLayout {
        guard card != target, !contains(card), let path = root.path(to: target) else { return self }
        // Stacked, a compact card takes nothing from its neighbour: it has its own height.
        let share = card.isCompact && edge.axis == .column ? 0 : min(max(share, 0.1), 0.9)
        var copy = self
        if let last = path.last, case .split(let axis, var children, var shares)? = root.node(at: path.dropLast().map { $0 }),
           axis == edge.axis {
            // A compact neighbour in a column has no share to give: take an even part.
            let open = shares.filter { $0 > 0 }
            let taken = shares[last] > 0 || card.isCompact
                ? shares[last] * share
                : open.reduce(0, +) / Double(max(open.count, 1))
            shares[last] -= min(taken, shares[last])
            let at = edge.leading ? last : last + 1
            children.insert(.card(card), at: at)
            shares.insert(taken, at: at)
            copy.root = root.replacing(at: Array(path.dropLast()), with: .split(axis, children, shares))
        } else {
            let pair: [TileNode] = edge.leading ? [.card(card), .card(target)] : [.card(target), .card(card)]
            let shares = edge.leading ? [share, 1 - share] : [1 - share, share]
            copy.root = root.replacing(at: path, with: .split(edge.axis, pair, shares))
        }
        copy.root = copy.root.normalised()
        return copy.tidied()
    }

    /// `card` along a whole side.
    public func inserting(_ card: TileCard, toOuter edge: TileEdge, share: Double = 0.3) -> TileLayout {
        guard !contains(card) else { return self }
        let share = min(max(share, 0.1), 0.9)
        var copy = self
        let pair: [TileNode] = edge.leading ? [.card(card), root] : [root, .card(card)]
        copy.root = TileNode.split(edge.axis, pair, edge.leading ? [share, 1 - share] : [1 - share, share]).normalised()
        return copy.tidied()
    }

    // MARK: Moving

    public func moving(_ card: TileCard, to drop: TileDrop) -> TileLayout {
        switch drop {
        case .swap(let other): return swapping(card, other)
        case .edge(let target, let edge):
            guard target != card, contains(card), contains(target) else { return self }
            var copy = removing(card)
            copy.spots[card] = spots[card]
            return copy.inserting(card, edge, of: target)
        case .outer(let edge):
            guard contains(card) else { return self }
            var copy = removing(card)
            copy.spots[card] = spots[card]
            return copy.inserting(card, toOuter: edge, share: card == .terminal ? 0.6 : 0.3)
        }
    }

    public func swapping(_ a: TileCard, _ b: TileCard) -> TileLayout {
        guard a != b, let pa = root.path(to: a), let pb = root.path(to: b) else { return self }
        var copy = self
        copy.root = root.replacing(at: pa, with: .card(b)).replacing(at: pb, with: .card(a))
        return copy.tidied()
    }

    // MARK: Sizes and folding

    /// New shares for the split at `path`.
    public func resizing(_ path: [Int], shares: [Double]) -> TileLayout {
        guard case .split(let axis, let children, let old)? = root.node(at: path), old.count == shares.count else { return self }
        var copy = self
        copy.root = root.replacing(at: path, with: .split(axis, children, shares)).normalised()
        return copy
    }

    /// Every child of the split at `path` equally big.
    public func equalising(_ path: [Int]) -> TileLayout {
        guard case .split(_, let children, _)? = root.node(at: path) else { return self }
        return resizing(path, shares: Array(repeating: 1 / Double(children.count), count: children.count))
    }

    /// Whether `card` can fold: it is stacked with something that stays open.
    public func canFold(_ card: TileCard) -> Bool {
        guard card != .terminal, let path = root.path(to: card), let last = path.last,
              case .split(.column, let children, _)? = root.node(at: Array(path.dropLast()))
        else { return false }
        if folded.contains(card) { return true }
        return children.indices.contains { $0 != last && holdsColumn(children[$0]) }
    }

    public func togglingFold(_ card: TileCard) -> TileLayout {
        var copy = self
        if folded.contains(card) { copy.folded.remove(card) } else if canFold(card) { copy.folded.insert(card) }
        return copy
    }

    /// Whether `node` shows more than a title.
    func isOpen(_ node: TileNode) -> Bool {
        if case .card(let card) = node { return !folded.contains(card) }
        return true
    }

    /// Whether `node` keeps a column open: open, and not a compact card, which is only
    /// as tall as its content and would leave the rest of the column empty.
    func holdsColumn(_ node: TileNode) -> Bool {
        isOpen(node) && !node.isCompactCard
    }

    /// Folding only means something in a column, and a column always keeps one card open.
    func tidied() -> TileLayout {
        var copy = self
        copy.folded = folded.filter { card in
            guard let path = root.path(to: card), !path.isEmpty,
                  case .split(.column, _, _)? = root.node(at: Array(path.dropLast())) else { return false }
            return true
        }
        var reopen: [TileCard] = []
        root.forEachSplit { _, node in
            guard case .split(.column, let children, _) = node else { return }
            guard !children.contains(where: copy.holdsColumn) else { return }
            // The last card that can hold the column, else the last one.
            let candidates = children.compactMap { child -> TileCard? in
                if case .card(let card) = child { return card }
                return nil
            }
            if let last = candidates.last(where: { !$0.isCompact }) ?? candidates.last { reopen.append(last) }
        }
        copy.folded.subtract(reopen)
        copy.spots = spots.filter { !copy.contains($0.key) }
        return copy
    }

    // MARK: Cards with nothing to show

    /// The cards that come and go with what they show, in the order they are taken out.
    public static let automatic: [TileCard] = [.tasks, .agents, .usage]

    /// As shown while `hidden` have nothing to show: without them, each keeping its place.
    public func hiding(_ hidden: Set<TileCard>) -> TileLayout {
        Self.automatic.filter(hidden.contains).reduce(self) { $0.removing($1) }
    }

    /// A layout shown (and maybe rearranged) while `hidden` were out, with them back
    /// where they were: put back in the reverse order they were taken out, so each finds
    /// its neighbour.
    public func restoring(_ hidden: Set<TileCard>) -> TileLayout {
        Self.automatic.filter(hidden.contains).reversed().reduce(self) { $0.reopening($1) }
    }

}

extension TileNode {
    /// Calls `body` with every split and its path, parents first.
    func forEachSplit(_ path: [Int] = [], _ body: ([Int], TileNode) -> Void) {
        guard case .split(_, let children, _) = self else { return }
        body(path, self)
        for (index, child) in children.enumerated() { child.forEachSplit(path + [index], body) }
    }
}

// MARK: - Geometry

/// Where every card goes in a rectangle, and the handles between them.
public struct TileGeometry: Equatable, Sendable {
    public struct Handle: Equatable, Sendable {
        /// The split it resizes, and the child before it.
        public let path: [Int]
        public let index: Int
        public let axis: TileAxis
        /// The gap between the two cards, as tall (or wide) as the split.
        public let rect: CGRect
    }

    public private(set) var frames: [TileCard: CGRect] = [:]
    /// The region each card has, which together with the gaps covers the area. A card's
    /// frame is its slot.
    public private(set) var slots: [TileCard: CGRect] = [:]
    /// The card drawn as a narrow strip (`TileLayout.strip`), when `strip` was given.
    public private(set) var strip: TileCard?
    public private(set) var handles: [Handle] = []
    /// Each split's rectangle, by path.
    public private(set) var regions: [[Int]: CGRect] = [:]

    /// `compact`: how tall a compact card is when stacked with open cards (its title and
    /// content); nil gives it its title's height. `strip`: how wide the strip is
    /// (`TileLayout.strip`); nil draws no strip, and the card fills its slot.
    public init(_ layout: TileLayout, in rect: CGRect, gap: CGFloat, header: CGFloat, compact: CGFloat? = nil,
                strip: CGFloat? = nil) {
        let compact = compact ?? header
        let lane = strip.flatMap { width in layout.strip.map { ($0, width) } }
        self.strip = lane?.0
        place(layout.root, path: [], in: rect, layout: layout, gap: gap, header: header, compact: compact, strip: lane)
        slots = frames
    }

    private mutating func place(_ node: TileNode, path: [Int], in rect: CGRect, layout: TileLayout, gap: CGFloat, header: CGFloat,
                                compact: CGFloat, strip: (TileCard, CGFloat)?) {
        switch node {
        case .card(let card):
            frames[card] = rect
        case .split(let axis, let children, let shares):
            regions[path] = rect
            let lengths = Self.lengths(children, shares: shares, axis: axis, total: axis == .row ? rect.width : rect.height,
                                       layout: layout, gap: gap, header: header, compact: compact, strip: strip)
            let fixed = Self.fixedLengths(children, axis: axis, layout: layout, header: header, compact: compact, strip: strip)
            var position = axis == .row ? rect.minX : rect.minY
            for (index, child) in children.enumerated() {
                let length = lengths[index]
                let childRect = axis == .row
                    ? CGRect(x: position, y: rect.minY, width: length, height: rect.height)
                    : CGRect(x: rect.minX, y: position, width: rect.width, height: length)
                place(child, path: path + [index], in: childRect, layout: layout, gap: gap, header: header, compact: compact,
                      strip: strip)
                position += length
                if index < children.count - 1 {
                    // No handle beside a folded or compact card: its size is its own.
                    if fixed[index] == nil, fixed[index + 1] == nil {
                        let gapRect = axis == .row
                            ? CGRect(x: position, y: rect.minY, width: gap, height: rect.height)
                            : CGRect(x: rect.minX, y: position, width: rect.width, height: gap)
                        handles.append(Handle(path: path, index: index, axis: axis, rect: gapRect))
                    }
                    position += gap
                }
            }
        }
    }

    /// In a column, the children whose height is their own: a folded card its title, a
    /// compact card its content while an open card shares the column with it. In a row,
    /// the strip its width.
    static func fixedLengths(_ children: [TileNode], axis: TileAxis, layout: TileLayout, header: CGFloat,
                             compact: CGFloat, strip: (TileCard, CGFloat)? = nil) -> [CGFloat?] {
        guard axis == .column else {
            return children.map { child in
                if let strip, case .card(let card) = child, card == strip.0 { return strip.1 }
                return nil
            }
        }
        let held = children.contains(where: layout.holdsColumn)
        return children.map { child in
            if !layout.isOpen(child) { return header }
            if child.isCompactCard, held { return compact }
            return nil
        }
    }

    /// The children's lengths along the axis: a folded card its title, a stacked compact
    /// card its content, the rest by share.
    static func lengths(_ children: [TileNode], shares: [Double], axis: TileAxis, total: CGFloat,
                        layout: TileLayout, gap: CGFloat, header: CGFloat, compact: CGFloat? = nil,
                        strip: (TileCard, CGFloat)? = nil) -> [CGFloat] {
        let room = max(0, total - gap * CGFloat(children.count - 1))
        let fixed = fixedLengths(children, axis: axis, layout: layout, header: header, compact: compact ?? header, strip: strip)
        let free = max(0, room - fixed.compactMap { $0 }.reduce(0, +))
        let openShares = children.indices.filter { fixed[$0] == nil }.map { shares.indices.contains($0) ? shares[$0] : 0 }
        let sum = openShares.reduce(0, +)
        var lengths: [CGFloat] = []
        var openIndex = 0
        for index in children.indices {
            if let length = fixed[index] {
                lengths.append(length)
            } else {
                let share = sum > 0 ? openShares[openIndex] / sum : 1 / Double(max(openShares.count, 1))
                lengths.append(free * CGFloat(share))
                openIndex += 1
            }
        }
        // Whole points, rounding where each child ends rather than each length: an edge
        // then depends only on what comes before it, so a card resizing on the left never
        // nudges a card on the right by a pixel, and nothing is left over.
        var rounded: [CGFloat] = []
        var exact: CGFloat = 0
        var placed: CGFloat = 0
        for length in lengths {
            exact += length
            let end = exact.rounded()
            rounded.append(end - placed)
            placed = end
        }
        return rounded
    }

    /// The card under `point`.
    public func card(at point: CGPoint) -> TileCard? {
        frames.first { $0.value.contains(point) }?.key
    }

    /// Where a card dragged to `point` lands. Within `outer` of the area's sides it
    /// docks along that side; in the middle third of a card it takes that card's place;
    /// elsewhere it goes against the card's nearest edge.
    public func drop(at point: CGPoint, area: CGRect, outer: CGFloat) -> TileDrop? {
        if area.contains(point) || area.insetBy(dx: -outer, dy: -outer).contains(point) {
            let distances: [(TileEdge, CGFloat)] = [
                (.left, point.x - area.minX), (.right, area.maxX - point.x),
                (.top, point.y - area.minY), (.bottom, area.maxY - point.y),
            ]
            if let nearest = distances.min(by: { $0.1 < $1.1 }), nearest.1 < outer { return .outer(nearest.0) }
        }
        let target = frames.first { $0.value.insetBy(dx: -1, dy: -1).contains(point) }
            ?? frames.min { Self.distance(point, $0.value) < Self.distance(point, $1.value) }
        guard let (card, frame) = target else { return nil }
        let x = (point.x - frame.minX) / max(frame.width, 1)
        let y = (point.y - frame.minY) / max(frame.height, 1)
        if (1.0 / 3 ... 2.0 / 3).contains(x), (1.0 / 3 ... 2.0 / 3).contains(y) { return .swap(card) }
        // Nearest edge, measured in proportion to the card so a wide card's sides are
        // as easy to hit as its top and bottom.
        let edges: [(TileEdge, CGFloat)] = [(.left, x), (.right, 1 - x), (.top, y), (.bottom, 1 - y)]
        return .edge(card, edges.min { $0.1 < $1.1 }!.0)
    }

    static func distance(_ point: CGPoint, _ rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return dx * dx + dy * dy
    }
}

// MARK: - Resizing

public enum TileResize {
    /// The smallest a node gets along `axis`.
    public static func minimum(_ node: TileNode, axis: TileAxis, layout: TileLayout, gap: CGFloat, header: CGFloat,
                               card: (TileCard) -> CGSize) -> CGFloat {
        switch node {
        case .card(let leaf):
            if axis == .column, layout.folded.contains(leaf) { return header }
            let size = card(leaf)
            return axis == .row ? size.width : size.height
        case .split(let splitAxis, let children, _):
            let mins = children.map { minimum($0, axis: axis, layout: layout, gap: gap, header: header, card: card) }
            return splitAxis == axis ? mins.reduce(0, +) + gap * CGFloat(children.count - 1) : (mins.max() ?? 0)
        }
    }

    /// The split's shares after moving the handle after child `index` by `delta` points
    /// from where it was when `start` was measured. Both neighbours keep their minimum.
    public static func shares(for layout: TileLayout, path: [Int], index: Int, delta: CGFloat, start: TileGeometry,
                              gap: CGFloat, header: CGFloat, compact: CGFloat? = nil, strip: CGFloat? = nil,
                              card: (TileCard) -> CGSize) -> [Double]? {
        guard case .split(let axis, let children, let shares)? = layout.root.node(at: path),
              let region = start.regions[path], children.indices.contains(index + 1) else { return nil }
        let lengths = TileGeometry.lengths(children, shares: shares, axis: axis, total: axis == .row ? region.width : region.height,
                                           layout: layout, gap: gap, header: header, compact: compact,
                                           strip: strip.flatMap { width in layout.strip.map { ($0, width) } })
        let a = lengths[index], b = lengths[index + 1]
        let minA = minimum(children[index], axis: axis, layout: layout, gap: gap, header: header, card: card)
        let minB = minimum(children[index + 1], axis: axis, layout: layout, gap: gap, header: header, card: card)
        let pair = a + b
        guard pair > 0 else { return nil }
        var newA = a + delta
        if minA + minB <= pair { newA = min(max(newA, minA), pair - minB) } else { newA = pair * minA / (minA + minB) }
        var result = shares
        let together = shares[index] + shares[index + 1]
        result[index] = together * Double(newA / pair)
        result[index + 1] = together - result[index]
        return result
    }
}

// MARK: - When a card shows

/// Whether a card that comes and goes with its content (Tasks, Agents) shows, for one
/// session. Content must have been there `delay` before the card appears, so a list
/// made and cleared at once never flashes; what was there when the session was first
/// read counts at once. ✕ hides it until something new turns up.
public struct CardPresence: Equatable, Sendable {
    public static let delay: TimeInterval = 0.3

    public private(set) var ids: Set<String> = []
    /// Since when there has been content.
    private var since: Date?
    /// What there was when ✕ was pressed; nil when not dismissed.
    private var dismissed: Set<String>?

    public init() {}

    /// What the card would show now. `immediate` for the session's first read.
    public mutating func update(_ ids: Set<String>, now: Date, immediate: Bool = false) {
        self.ids = ids
        if ids.isEmpty {
            since = nil
        } else if since == nil {
            since = immediate ? .distantPast : now
        }
        if let dismissed, !ids.subtracting(dismissed).isEmpty { self.dismissed = nil }
    }

    public func shown(now: Date) -> Bool {
        guard let since, !ids.isEmpty, dismissed == nil else { return false }
        return now.timeIntervalSince(since) >= Self.delay
    }

    /// When `shown` turns true by itself, if it's about to.
    public func due(now: Date) -> Date? {
        guard let since, !ids.isEmpty, dismissed == nil else { return nil }
        let due = since.addingTimeInterval(Self.delay)
        return due > now ? due : nil
    }

    /// Hidden by hand while there is something to show: the bar offers it back.
    public var isDismissedWithContent: Bool { dismissed != nil && !ids.isEmpty }

    public mutating func dismiss() { dismissed = ids }

    public mutating func restore() {
        dismissed = nil
        if !ids.isEmpty { since = .distantPast }
    }
}
