import XCTest
@testable import HerdrKit

final class PaneMovesTests: XCTestCase {
    func testATerminalUnderANewPaneIDIsAMove() {
        let renames = PaneMoves.renames(
            from: [("w1:p1", "term_a"), ("w1:p2", "term_b")],
            to: [("w2:p3", "term_a"), ("w1:p2", "term_b")]
        )
        XCTAssertEqual(renames, ["w1:p1": "w2:p3"])
    }

    func testNothingMovedNothingRenamed() {
        let panes: [(paneID: String, terminalID: String?)] = [("w1:p1", "term_a"), ("w1:p2", nil)]
        XCTAssertEqual(PaneMoves.renames(from: panes, to: panes), [:])
    }

    func testAClosedPaneAndANewOneAreNotAMove() {
        let renames = PaneMoves.renames(from: [("w1:p1", "term_a")], to: [("w1:p2", "term_b")])
        XCTAssertEqual(renames, [:])
    }

    func testPanesWithoutATerminalAreLeftAlone() {
        XCTAssertEqual(PaneMoves.renames(from: [("w1:p1", nil)], to: [("w2:p1", nil)]), [:])
    }

    func testAnOldIDReusedForAnotherTerminalStillMovesTheFirst() {
        let renames = PaneMoves.renames(
            from: [("w1:p1", "term_a")],
            to: [("w2:p1", "term_a"), ("w1:p1", "term_b")]
        )
        XCTAssertEqual(renames, ["w1:p1": "w2:p1"])
    }

    func testTheTrackerFollowsARename() throws {
        func agent(_ pane: String) throws -> AgentInfo {
            try JSONDecoder().decode(AgentInfo.self, from: Data("""
                {"terminal_id": "term_a", "agent": "claude", "agent_status": "idle", "workspace_id": "w1",
                 "tab_id": "w1:t1", "pane_id": "\(pane)", "focused": false, "revision": 0, "completion_seq": 3}
                """.utf8))
        }
        var tracker = AgentCompletionTracker()
        _ = tracker.update(agents: [try agent("w1:p1")])
        XCTAssertEqual(tracker.sequencedPaneIDs, ["w1:p1"])
        tracker.renamePane(from: "w1:p1", to: "w2:p3")
        XCTAssertEqual(tracker.sequencedPaneIDs, ["w2:p3"])
        // Its completion isn't new where it landed: nothing becomes unread.
        XCTAssertEqual(tracker.update(agents: [try agent("w2:p3")]), [])
    }

    func testRecentPanesKeepTheirPlace() {
        let device = UUID()
        let list = [RecentPane(deviceID: device, paneID: "w1:p1"), RecentPane(deviceID: device, paneID: "w1:p2")]
        XCTAssertEqual(
            RecentPanes.renaming(list, deviceID: device, ["w1:p1": "w2:p3"]).map(\.paneID),
            ["w2:p3", "w1:p2"]
        )
    }
}
