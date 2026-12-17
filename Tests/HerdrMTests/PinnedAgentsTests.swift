import Foundation
import HerdrKit
import XCTest
@testable import herdrm

/// The two tiles at the top of the sidebar: which agents they hold as agents are
/// pinned, unpinned and closed.
final class PinnedAgentsTests: XCTestCase {
    private var store: UserDefaults!
    private var suite = ""
    private let device = UUID()

    override func setUp() {
        suite = "PinnedAgentsTests.\(UUID().uuidString)"
        store = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        store.removePersistentDomain(forName: suite)
    }

    private func ref(_ pane: String) -> PaneRef { PaneRef(deviceID: device, paneID: pane) }

    func testStoredPinsReadBackInOrder() {
        let refs = [ref("w1:p1"), ref("w2:p3")]
        XCTAssertEqual(PinnedAgents.decode(PinnedAgents.encode(refs)), refs)
        XCTAssertEqual(PinnedAgents.decode("not a pin\n\(device.uuidString)|w1:p1"), [ref("w1:p1")], "a damaged line is skipped")
    }

    func testAThirdPinReplacesTheOldest() {
        let live: Set = [ref("a"), ref("b"), ref("c")]
        PinnedAgents.pin(ref("a"), among: live, in: store)
        PinnedAgents.pin(ref("b"), among: live, in: store)
        PinnedAgents.pin(ref("c"), among: live, in: store)
        XCTAssertEqual(PinnedAgents.refs(in: store), [ref("b"), ref("c")])
    }

    func testPinningTwiceKeepsOneTile() {
        let live: Set = [ref("a"), ref("b")]
        PinnedAgents.pin(ref("a"), among: live, in: store)
        PinnedAgents.pin(ref("b"), among: live, in: store)
        PinnedAgents.pin(ref("a"), among: live, in: store)
        XCTAssertEqual(PinnedAgents.refs(in: store), [ref("b"), ref("a")])
    }

    func testAClosedAgentGivesUpItsTile() {
        PinnedAgents.pin(ref("gone"), among: [ref("gone")], in: store)
        PinnedAgents.pin(ref("a"), among: [ref("a")], in: store)
        XCTAssertEqual(PinnedAgents.refs(in: store), [ref("a")])
    }

    func testAnAgentDroppedOnATileTakesThatTile() {
        let live: Set = [ref("a"), ref("b"), ref("c")]
        PinnedAgents.place(ref("a"), at: 0, among: live, in: store)
        PinnedAgents.place(ref("b"), at: 1, among: live, in: store)
        PinnedAgents.place(ref("c"), at: 0, among: live, in: store)
        XCTAssertEqual(PinnedAgents.refs(in: store), [ref("c"), ref("b")])
    }

    func testATileDroppedOnTheOtherSwapsThem() {
        let live: Set = [ref("a"), ref("b")]
        PinnedAgents.place(ref("a"), at: 0, among: live, in: store)
        PinnedAgents.place(ref("b"), at: 1, among: live, in: store)
        PinnedAgents.place(ref("b"), at: 0, among: live, in: store)
        XCTAssertEqual(PinnedAgents.refs(in: store), [ref("b"), ref("a")])
    }

    func testADropOnAnEmptyTileFillsTheFirstFreeOne() {
        PinnedAgents.place(ref("a"), at: 1, among: [ref("a")], in: store)
        XCTAssertEqual(PinnedAgents.refs(in: store), [ref("a")])
    }

    func testUnpinFreesTheTile() {
        let live: Set = [ref("a"), ref("b")]
        PinnedAgents.pin(ref("a"), among: live, in: store)
        PinnedAgents.pin(ref("b"), among: live, in: store)
        PinnedAgents.unpin(ref("a"), in: store)
        XCTAssertEqual(PinnedAgents.refs(in: store), [ref("b")])
        XCTAssertFalse(PinnedAgents.isPinned(ref("a"), in: store))
    }
}
