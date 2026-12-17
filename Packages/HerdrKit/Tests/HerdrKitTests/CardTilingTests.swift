import CoreGraphics
import XCTest
@testable import HerdrKit

final class CardTilingTests: XCTestCase {
    private let area = CGRect(x: 0, y: 0, width: 1000, height: 600)
    private let gap: CGFloat = 8
    private let header: CGFloat = 38
    private func minSize(_ card: TileCard) -> CGSize { card == .terminal ? CGSize(width: 300, height: 160) : CGSize(width: 200, height: 100) }

    private func geometry(_ layout: TileLayout) -> TileGeometry {
        TileGeometry(layout, in: area, gap: gap, header: header)
    }

    /// Every card's frame inside the area, none overlapping, and together with the gaps
    /// they cover it all: no holes.
    private func assertTiles(_ layout: TileLayout, file: StaticString = #filePath, line: UInt = #line) {
        let frames = geometry(layout).frames
        XCTAssertEqual(Set(frames.keys), Set(layout.cards), file: file, line: line)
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
        let layout = TileLayout.standard
        assertTiles(layout)
        let frames = geometry(layout).frames
        XCTAssertEqual(frames[.terminal]?.height, 600)
        XCTAssertEqual(frames[.tasks]!.height + gap + frames[.agents]!.height, 600)
        XCTAssertEqual(frames[.tasks]?.minX, frames[.agents]?.minX)
        XCTAssertEqual(geometry(layout).handles.count, 2)
    }

    func testDraggingTasksBesideAgentsAndBackUnderIt() {
        let side = TileLayout.standard.moving(.tasks, to: .edge(.agents, .left))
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
        var layout = TileLayout.standard.reopening(.chat("a"))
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
        let swapped = TileLayout.standard.swapping(.terminal, .agents)
        XCTAssertEqual(swapped.cards, [.agents, .tasks, .terminal])
        XCTAssertEqual(geometry(swapped).frames[.agents], geometry(.standard).frames[.terminal])
        XCTAssertEqual(geometry(swapped).frames[.terminal]?.height, geometry(.standard).frames[.agents]?.height)
    }

    func testClosingGivesTheRoomBackAndReopeningPutsItWhereItWas() {
        let standard = TileLayout.standard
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

    func testChatsOpenBesideTheTerminalAndCloseCleanly() {
        let one = TileLayout.standard.reopening(.chat("a"))
        XCTAssertEqual(one.cards, [.terminal, .chat("a"), .tasks, .agents])
        let two = one.reopening(.chat("b"))
        XCTAssertEqual(two.cards, [.terminal, .chat("a"), .chat("b"), .tasks, .agents])
        XCTAssertEqual(two.chats, ["a", "b"])
        let closed = two.removing(.chat("a")).removing(.chat("b"))
        XCTAssertEqual(closed.root, TileLayout.standard.root)
        XCTAssertTrue(closed.spots.isEmpty, "chats keep no place")
        XCTAssertEqual(two.withoutChats.root, TileLayout.standard.root)
    }

    func testChatsShareTheTerminalsRoomEvenly() {
        let two = TileLayout.standard.reopening(.chat("a")).reopening(.chat("b"))
        let even = two.sharingEvenly(with: .chat("b"), among: [.terminal, .chat("a"), .chat("b")])
        let frames = geometry(even).frames
        XCTAssertEqual(frames[.terminal]!.width, frames[.chat("a")]!.width, accuracy: 1)
        XCTAssertEqual(frames[.chat("a")]!.width, frames[.chat("b")]!.width, accuracy: 1)
        XCTAssertEqual(frames[.tasks]?.width, geometry(two).frames[.tasks]?.width, "the cards' column keeps its width")
    }

    func testFoldingKeepsOneCardOpenPerColumn() {
        let folded = TileLayout.standard.togglingFold(.tasks)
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
        XCTAssertFalse(TileLayout.standard.canFold(.terminal))
    }

    func testHandleDragKeepsMinimumsAndShares() throws {
        let layout = TileLayout.standard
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
        let g = geometry(.standard)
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
        let layout = TileLayout.standard.togglingFold(.agents).removing(.tasks)
        let data = try JSONEncoder().encode(layout)
        XCTAssertEqual(try JSONDecoder().decode(TileLayout.self, from: data), layout)
    }

    func testCardsWithNothingToShowLeaveAndComeBackToTheirPlace() {
        var layout = TileLayout.standard.moving(.tasks, to: .edge(.agents, .left))
        let both: Set<TileCard> = [.tasks, .agents]
        let alone = layout.hiding(both)
        XCTAssertEqual(alone.cards, [.terminal], "nothing to show: the terminal takes it all")
        XCTAssertEqual(alone.restoring(both).root, layout.root)
        XCTAssertEqual(layout.hiding([.agents]).restoring([.agents]).root, layout.root)
        XCTAssertEqual(layout.hiding([.tasks]).restoring([.tasks]).root, layout.root)
        // Rearranged while one was out: it comes back beside its neighbour.
        layout = TileLayout.standard
        let shown = layout.hiding([.tasks]).moving(.agents, to: .outer(.left))
        let back = shown.restoring([.tasks])
        XCTAssertEqual(back.cards.count, 3)
        XCTAssertEqual(back.root.path(to: .tasks)?.dropLast(), back.root.path(to: .agents)?.dropLast(), "in the same column as Agents")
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
