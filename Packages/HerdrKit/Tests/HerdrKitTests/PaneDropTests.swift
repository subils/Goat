import CoreGraphics
import XCTest
@testable import HerdrKit

final class PaneDropTests: XCTestCase {
    private let card = CGRect(x: 100, y: 50, width: 600, height: 300)

    func testTheNearestSideInTheCardsOwnProportions() {
        XCTAssertEqual(PaneDropZone.at(CGPoint(x: 110, y: 200), in: card), .left)
        XCTAssertEqual(PaneDropZone.at(CGPoint(x: 690, y: 200), in: card), .right)
        XCTAssertEqual(PaneDropZone.at(CGPoint(x: 400, y: 60), in: card), .top)
        XCTAssertEqual(PaneDropZone.at(CGPoint(x: 400, y: 340), in: card), .bottom)
        // A wide card: a point a sixth in from the left and a quarter down is still left.
        XCTAssertEqual(PaneDropZone.at(CGPoint(x: 200, y: 125), in: card), .left)
        XCTAssertEqual(PaneDropZone.at(CGPoint(x: 260, y: 75), in: card), .top)
    }

    func testTheMiddleThirdAndOutsideAreNoSplit() {
        XCTAssertNil(PaneDropZone.at(CGPoint(x: 400, y: 200), in: card))
        XCTAssertNil(PaneDropZone.at(CGPoint(x: 301, y: 151), in: card))
        XCTAssertNil(PaneDropZone.at(CGPoint(x: 50, y: 200), in: card))
        XCTAssertNil(PaneDropZone.at(CGPoint(x: 400, y: 200), in: .zero))
        XCTAssertEqual(PaneDropZone.at(CGPoint(x: 299, y: 200), in: card), .left)
    }

    func testHerdrsMoveAndSwap() {
        XCTAssertEqual(PaneDropZone.left.direction, .right)
        XCTAssertEqual(PaneDropZone.right.direction, .right)
        XCTAssertEqual(PaneDropZone.top.direction, .down)
        XCTAssertEqual(PaneDropZone.bottom.direction, .down)
        XCTAssertEqual(PaneDropZone.allCases.filter(\.leading), [.left, .top])
    }

    func testAPaneAloneSplitsInHalves() {
        let alone = LayoutNode.pane(paneID: "q")
        XCTAssertEqual(alone.splitting("q", with: "p", zone: .right),
                       .split(direction: .right, ratio: 0.5, first: .pane(paneID: "q"), second: .pane(paneID: "p")))
        XCTAssertEqual(alone.splitting("q", with: "p", zone: .top),
                       .split(direction: .down, ratio: 0.5, first: .pane(paneID: "p"), second: .pane(paneID: "q")))
        XCTAssertEqual(alone.splitting("x", with: "p", zone: .left), alone)
    }

    func testOnlyTheTargetsLeafSplitsInATree() {
        let tree = LayoutNode.split(direction: .right, ratio: 0.6, first: .pane(paneID: "a"), second: .pane(paneID: "b"))
        let dropped = tree.splitting("b", with: "p", zone: .left)
        XCTAssertEqual(dropped, .split(direction: .right, ratio: 0.6, first: .pane(paneID: "a"),
                                       second: .split(direction: .right, ratio: 0.5, first: .pane(paneID: "p"), second: .pane(paneID: "b"))))
        XCTAssertEqual(dropped.paneIDs, ["a", "p", "b"])
    }
}
