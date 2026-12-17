import CoreGraphics
import XCTest
@testable import HerdrKit

final class CardTilingTests: XCTestCase {
    private let area = CGRect(x: 0, y: 0, width: 1000, height: 600)
    private let gap: CGFloat = 8
    private let header: CGFloat = 38
    private func minSize(_ card: TileCard) -> CGSize { card == .terminal ? CGSize(width: 300, height: 160) : CGSize(width: 200, height: 100) }

    private let compact: CGFloat = 120
    private let strip: CGFloat = 56

    /// Tasks over Agents beside the terminal, without Usage: the rules every card follows.
    private let pair = TileLayout(root: .split(.row, [
        .card(.terminal),
        .split(.column, [.card(.tasks), .card(.agents)], [0.5, 0.5]),
    ], [0.72, 0.28]))

    private func geometry(_ layout: TileLayout) -> TileGeometry {
        TileGeometry(layout, in: area, gap: gap, header: header, compact: compact, strip: strip)
    }

    /// Every card's slot inside the area, none overlapping, and together with the gaps
    /// they cover it all: no holes. Each card is drawn inside its slot.
    private func assertTiles(_ layout: TileLayout, file: StaticString = #filePath, line: UInt = #line) {
        let tiled = geometry(layout)
        let frames = tiled.slots
        XCTAssertEqual(Set(frames.keys), Set(layout.cards), file: file, line: line)
        for (card, frame) in tiled.frames {
            XCTAssertTrue(frames[card]!.contains(frame), "\(card) outside its slot", file: file, line: line)
            if frame != frames[card] { XCTAssertEqual(card, .usage, file: file, line: line) }
        }
        let values = Array(frames.values)
        for (i, a) in values.enumerated() {
            XCTAssertTrue(area.contains(a), "\(a) outside", file: file, line: line)
            XCTAssertEqual(a.minX, a.minX.rounded(), file: file, line: line)
            for b in values[(i + 1)...] {
                XCTAssertTrue(a.intersection(b).isNull || a.intersection(b).isEmpty, "\(a) overlaps \(b)", file: file, line: line)
            }
        }
        // Cards fill the area: their total minus the area is only gaps, so pushing every
        // frame out by half a gap covers each probe point.
        for x in stride(from: 1.0, to: area.width, by: 23) {
            for y in stride(from: 1.0, to: area.height, by: 19) {
                let p = CGPoint(x: x, y: y)
                XCTAssertTrue(values.contains { $0.insetBy(dx: -gap, dy: -gap).contains(p) }, "hole at \(p)", file: file, line: line)
            }
        }
    }

    func testStandardFillsTheAreaAndStacksTheCardsFullHeight() {
        let layout = pair
        assertTiles(layout)
        let frames = geometry(layout).frames
        XCTAssertEqual(frames[.terminal]?.height, 600)
        XCTAssertEqual(frames[.tasks]!.height + gap + frames[.agents]!.height, 600)
        XCTAssertEqual(frames[.tasks]?.minX, frames[.agents]?.minX)
        XCTAssertEqual(geometry(layout).handles.count, 2)
    }

    func testDraggingTasksBesideAgentsAndBackUnderIt() {
        let side = pair.moving(.tasks, to: .edge(.agents, .left))
        assertTiles(side)
        let frames = geometry(side).frames
        XCTAssertEqual(frames[.tasks]?.height, 600, "alone in its column it takes all the height")
        XCTAssertEqual(frames[.agents]?.height, 600)
        XCTAssertLessThan(frames[.tasks]!.minX, frames[.agents]!.minX)
        // The row was merged into the outer row, not nested.
        guard case .split(.row, let children, _) = side.root else { return XCTFail() }
        XCTAssertEqual(children.count, 3)
        let stacked = side.moving(.tasks, to: .edge(.agents, .top))
        assertTiles(stacked)
        XCTAssertEqual(stacked.root.cards, [.terminal, .tasks, .agents])
        XCTAssertEqual(geometry(stacked).frames[.tasks]!.maxY + gap, geometry(stacked).frames[.agents]!.minY)
    }

    func testEveryCardMovesAnywhereWithoutHoles() {
        moveEverywhere(pair)
        moveEverywhere(.standard)
    }

    private func moveEverywhere(_ start: TileLayout) {
        var layout = start
        let cards = layout.cards
        for card in cards {
            for target in cards where target != card {
                for edge in TileEdge.allCases {
                    layout = layout.moving(card, to: .edge(target, edge))
                    assertTiles(layout)
                    XCTAssertEqual(Set(layout.cards), Set(cards))
                }
                layout = layout.moving(card, to: .swap(target))
                assertTiles(layout)
            }
            for edge in TileEdge.allCases {
                layout = layout.moving(card, to: .outer(edge))
                assertTiles(layout)
            }
        }
    }

    func testSwapTradesPlaces() {
        let swapped = pair.swapping(.terminal, .agents)
        XCTAssertEqual(swapped.cards, [.agents, .tasks, .terminal])
        XCTAssertEqual(geometry(swapped).frames[.agents], geometry(pair).frames[.terminal])
        XCTAssertEqual(geometry(swapped).frames[.terminal]?.height, geometry(pair).frames[.agents]?.height)
    }

    func testClosingGivesTheRoomBackAndReopeningPutsItWhereItWas() {
        let standard = pair
        let closed = standard.removing(.tasks)
        assertTiles(closed)
        XCTAssertFalse(closed.contains(.tasks))
        XCTAssertEqual(geometry(closed).frames[.agents]?.height, 600)
        let back = closed.reopening(.tasks)
        XCTAssertEqual(back.root, standard.root)
        XCTAssertTrue(back.spots.isEmpty)

        let resized = standard.resizing([], shares: [0.6, 0.4])
        let reopened = resized.removing(.agents).removing(.tasks).reopening(.tasks).reopening(.agents)
        XCTAssertEqual(reopened.root, resized.root)

        // A neighbour that's gone: the card still comes back, on the right.
        let lone = standard.removing(.tasks).removing(.agents).reopening(.agents)
        XCTAssertEqual(lone.cards, [.terminal, .agents])
        assertTiles(lone)
    }

    func testFoldingKeepsOneCardOpenPerColumn() {
        let folded = pair.togglingFold(.tasks)
        XCTAssertTrue(folded.folded.contains(.tasks))
        XCTAssertFalse(folded.canFold(.agents), "the last open card of a column stays open")
        let frames = geometry(folded).frames
        XCTAssertEqual(frames[.tasks]?.height, header)
        XCTAssertEqual(frames[.agents]?.height, 600 - header - gap)
        XCTAssertTrue(geometry(folded).handles.allSatisfy { $0.axis == .row }, "no handle beside a folded card")
        assertTiles(folded)
        // Side by side nothing folds, and moving a folded card there unfolds it.
        let side = folded.moving(.tasks, to: .edge(.agents, .right))
        XCTAssertFalse(side.folded.contains(.tasks))
        XCTAssertFalse(side.canFold(.tasks))
        XCTAssertFalse(pair.canFold(.terminal))
    }

    func testHandleDragKeepsMinimumsAndShares() throws {
        let layout = pair
        let start = geometry(layout)
        let handle = try XCTUnwrap(start.handles.first { $0.path == [] })
        let shares = try XCTUnwrap(TileResize.shares(for: layout, path: handle.path, index: handle.index, delta: -100,
                                                     start: start, gap: gap, header: header, card: minSize))
        XCTAssertEqual(shares.reduce(0, +), 1, accuracy: 1e-9)
        let moved = geometry(layout.resizing([], shares: shares)).frames
        XCTAssertEqual(moved[.terminal]!.width, start.frames[.terminal]!.width - 100, accuracy: 1)
        // Far past the edge it stops at the column's minimum.
        let far = try XCTUnwrap(TileResize.shares(for: layout, path: [], index: 0, delta: 5000, start: start,
                                                  gap: gap, header: header, card: minSize))
        XCTAssertEqual(geometry(layout.resizing([], shares: far)).frames[.tasks]!.width, 200, accuracy: 1)
        let equal = layout.resizing([], shares: far).equalising([])
        XCTAssertEqual(geometry(equal).frames[.terminal]!.width, geometry(equal).frames[.tasks]!.width, accuracy: 1)
    }

    func testDropZones() {
        let g = geometry(pair)
        let terminal = g.frames[.terminal]!
        XCTAssertEqual(g.drop(at: CGPoint(x: terminal.midX, y: terminal.midY), area: area, outer: 16), .swap(.terminal))
        XCTAssertEqual(g.drop(at: CGPoint(x: terminal.midX, y: terminal.minY + 40), area: area, outer: 16), .edge(.terminal, .top))
        XCTAssertEqual(g.drop(at: CGPoint(x: terminal.maxX - 20, y: terminal.midY), area: area, outer: 16), .edge(.terminal, .right))
        XCTAssertEqual(g.drop(at: CGPoint(x: 4, y: 300), area: area, outer: 16), .outer(.left))
        // In a gap it picks the nearest card.
        let tasks = g.frames[.tasks]!
        XCTAssertNotNil(g.drop(at: CGPoint(x: tasks.midX, y: tasks.maxY + gap / 2), area: area, outer: 16))
    }

    func testLayoutRoundTripsThroughJSON() throws {
        let layout = pair.togglingFold(.agents).removing(.tasks)
        let data = try JSONEncoder().encode(layout)
        XCTAssertEqual(try JSONDecoder().decode(TileLayout.self, from: data), layout)
    }

    func testCardsWithNothingToShowLeaveAndComeBackToTheirPlace() {
        var layout = pair.moving(.tasks, to: .edge(.agents, .left))
        let both: Set<TileCard> = [.tasks, .agents]
        let alone = layout.hiding(both)
        XCTAssertEqual(alone.cards, [.terminal], "nothing to show: the terminal takes it all")
        XCTAssertEqual(alone.restoring(both).root, layout.root)
        XCTAssertEqual(layout.hiding([.agents]).restoring([.agents]).root, layout.root)
        XCTAssertEqual(layout.hiding([.tasks]).restoring([.tasks]).root, layout.root)
        // Rearranged while one was out: it comes back beside its neighbour.
        layout = pair
        let shown = layout.hiding([.tasks]).moving(.agents, to: .outer(.left))
        let back = shown.restoring([.tasks])
        XCTAssertEqual(back.cards.count, 3)
        XCTAssertEqual(back.root.path(to: .tasks)?.dropLast(), back.root.path(to: .agents)?.dropLast(), "in the same column as Agents")
    }

    // MARK: Usage, a compact card

    func testUsageSitsUnderAgentsAtItsOwnHeight() {
        let layout = TileLayout.standard
        assertTiles(layout)
        let frames = geometry(layout).frames
        XCTAssertEqual(frames[.usage]?.height, compact)
        XCTAssertEqual(frames[.usage]?.maxY, 600)
        XCTAssertEqual(frames[.tasks]!.height, frames[.agents]!.height, accuracy: 1, "Tasks and Agents still share evenly")
        XCTAssertEqual(frames[.tasks]!.height + gap + frames[.agents]!.height + gap + compact, 600)
        XCTAssertEqual(geometry(layout).handles.count, 2, "no handle beside Usage")
        XCTAssertEqual(layout.removing(.usage).root, pair.root, "without Usage the column is as before")
    }

    func testUsageAloneIsANarrowFullHeightStrip() {
        let alone = TileLayout.standard.hiding([.tasks, .agents])
        XCTAssertEqual(alone.cards, [.terminal, .usage])
        XCTAssertEqual(alone.strip, .usage)
        assertTiles(alone)
        let tiled = geometry(alone)
        XCTAssertEqual(tiled.strip, .usage)
        XCTAssertEqual(tiled.frames[.usage], CGRect(x: 1000 - strip, y: 0, width: strip, height: 600), "full height, its own width")
        XCTAssertEqual(tiled.frames[.terminal], CGRect(x: 0, y: 0, width: 1000 - strip - gap, height: 600), "the terminal takes the rest")
        XCTAssertEqual(tiled.handles.count, 0, "its width is its own: nothing to drag")
        // Without a strip width it fills its share, as any card beside the terminal.
        let plain = TileGeometry(alone, in: area, gap: gap, header: header, compact: compact)
        XCTAssertNil(plain.strip)
        XCTAssertEqual(plain.frames[.usage]?.height, 600)
        XCTAssertGreaterThan(plain.frames[.usage]!.width, strip)
        // Docked on the left, it is a strip there; over or under the terminal it is not.
        let left = alone.moving(.usage, to: .outer(.left))
        XCTAssertEqual(left.strip, .usage)
        XCTAssertEqual(geometry(left).frames[.usage], CGRect(x: 0, y: 0, width: strip, height: 600))
        assertTiles(left)
        let bottom = alone.moving(.usage, to: .outer(.bottom))
        XCTAssertNil(bottom.strip)
        XCTAssertEqual(geometry(bottom).frames[.usage]?.height, compact)
        assertTiles(bottom)
        // With Tasks or Agents beside it, it is back under them, as tall as before.
        for hidden: Set<TileCard> in [[.tasks], [.agents], []] {
            let shown = TileLayout.standard.hiding(hidden)
            XCTAssertNil(shown.strip)
            XCTAssertEqual(geometry(shown).frames[.usage]?.maxY, 600)
            XCTAssertEqual(geometry(shown).frames[.usage]?.height, compact)
        }
        XCTAssertEqual(alone.restoring([.tasks, .agents]).root, TileLayout.standard.root)
        let nothing = TileLayout.standard.hiding(Set(TileLayout.automatic))
        XCTAssertEqual(nothing.cards, [.terminal])
        XCTAssertEqual(nothing.restoring(Set(TileLayout.automatic)).root, TileLayout.standard.root)
        // Every subset of the cards that come and go leaves and comes back to its place.
        let cards = TileLayout.automatic
        for mask in 0..<(1 << cards.count) {
            let hidden = Set(cards.indices.filter { mask & (1 << $0) != 0 }.map { cards[$0] })
            let shown = TileLayout.standard.hiding(hidden)
            assertTiles(shown)
            XCTAssertEqual(shown.restoring(hidden).root, TileLayout.standard.root, "\(hidden)")
        }
    }

    func testUsageFoldsButNeverHoldsAColumnOpen() {
        let layout = TileLayout.standard
        XCTAssertTrue(layout.canFold(.usage))
        let folded = layout.togglingFold(.usage)
        XCTAssertEqual(geometry(folded).frames[.usage]?.height, header)
        assertTiles(folded)
        // Tasks folds while Agents is open; then Agents is the column's last real card.
        let tasksFolded = layout.togglingFold(.tasks)
        XCTAssertFalse(tasksFolded.canFold(.agents), "Usage alone can't hold the column")
        assertTiles(tasksFolded)
        // With Agents gone, Tasks can't fold beside Usage alone.
        let withoutAgents = layout.removing(.agents)
        XCTAssertFalse(withoutAgents.canFold(.tasks))
        XCTAssertEqual(geometry(withoutAgents).frames[.usage]?.height, compact)
        assertTiles(withoutAgents)
    }

    func testUsageMovesAnywhereAndKeepsItsHeightOnlyWhenStacked() {
        let side = TileLayout.standard.moving(.usage, to: .edge(.terminal, .right))
        assertTiles(side)
        XCTAssertEqual(geometry(side).frames[.usage]?.height, 600, "beside cards it fills its region")
        let bottom = TileLayout.standard.moving(.usage, to: .outer(.bottom))
        assertTiles(bottom)
        XCTAssertEqual(geometry(bottom).frames[.usage]?.height, compact, "along the bottom: a strip")
        XCTAssertEqual(geometry(bottom).frames[.usage]?.width, 1000)
        // Something stacked against Usage takes an even part, never nothing.
        let over = TileLayout.standard.removing(.tasks).moving(.agents, to: .outer(.left)).inserting(.tasks, .top, of: .usage)
        assertTiles(over)
        XCTAssertGreaterThan(geometry(over).frames[.tasks]!.height, 300)
    }

    func testLayoutsSavedBeforeUsageGetItUnderAgents() throws {
        let old = pair.moving(.tasks, to: .edge(.agents, .left))
        let data = try JSONEncoder().encode(old)
        let restored = try JSONDecoder().decode(TileLayout.self, from: data).restoring(Set(TileLayout.automatic))
        XCTAssertTrue(restored.contains(.usage))
        XCTAssertEqual(restored.root.path(to: .usage)?.dropLast(), restored.root.path(to: .agents)?.dropLast())
        assertTiles(restored)
    }

    func testCardPresenceWaitsAShortWhileAndDismissLastsUntilSomethingNew() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        var presence = CardPresence()
        presence.update([], now: t0)
        XCTAssertFalse(presence.shown(now: t0))
        // Made and cleared within the delay: never shown.
        presence.update(["1"], now: t0)
        XCTAssertFalse(presence.shown(now: t0.addingTimeInterval(0.1)))
        XCTAssertEqual(presence.due(now: t0.addingTimeInterval(0.1)), t0.addingTimeInterval(CardPresence.delay))
        presence.update([], now: t0.addingTimeInterval(0.2))
        XCTAssertFalse(presence.shown(now: t0.addingTimeInterval(0.5)))
        XCTAssertNil(presence.due(now: t0.addingTimeInterval(0.5)))
        // Stays: shown after the delay.
        presence.update(["1"], now: t0.addingTimeInterval(1))
        XCTAssertTrue(presence.shown(now: t0.addingTimeInterval(1.35)))
        // ✕: hidden while it's the same, back when something new turns up.
        presence.dismiss()
        XCTAssertFalse(presence.shown(now: t0.addingTimeInterval(2)))
        XCTAssertTrue(presence.isDismissedWithContent)
        presence.update(["1"], now: t0.addingTimeInterval(3))
        XCTAssertFalse(presence.shown(now: t0.addingTimeInterval(3)))
        presence.update(["1", "2"], now: t0.addingTimeInterval(4))
        XCTAssertTrue(presence.shown(now: t0.addingTimeInterval(4)), "new content brings it back at once")
        // A session's first read counts at once.
        var first = CardPresence()
        first.update(["a"], now: t0, immediate: true)
        XCTAssertTrue(first.shown(now: t0))
    }
}
