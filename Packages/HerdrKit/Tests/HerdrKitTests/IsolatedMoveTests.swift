import XCTest
@testable import HerdrKit

/// `pane.move` against a herdr server started only for the test, never the user's:
/// `HERDRM_E2E_ISOLATED_SOCKET` names its socket. Skipped without it.
final class IsolatedMoveTests: XCTestCase {
    private var socket: String? { ProcessInfo.processInfo.environment["HERDRM_E2E_ISOLATED_SOCKET"] }

    private func service() throws -> HerdrService {
        guard let socket else { throw XCTSkip("HERDRM_E2E_ISOLATED_SOCKET not set") }
        let mine = (NSHomeDirectory() as NSString).appendingPathComponent(".config/herdr/herdr.sock")
        try XCTSkipIf(socket == mine, "that is the user's own server")
        let device = Device(id: UUID(), name: "isolated", kind: .local, socketPath: socket)
        return HerdrService(device: device, autoStartLocalServer: false)
    }

    func testAMovedPaneKeepsItsTerminalAndItsSpaceIfOthersRemain() async throws {
        let service = try service()
        _ = try await service.connect()
        let from = try await service.createWorkspace(label: "goat-move-from", cwd: "/tmp")
        let to = try await service.createWorkspace(label: "goat-move-to", cwd: "/tmp")
        defer { Task { try? await service.closeWorkspace(workspaceID: from.workspaceID); try? await service.closeWorkspace(workspaceID: to.workspaceID) } }
        let moving = try await service.createTab(workspaceID: from.workspaceID, cwd: "/tmp", label: nil)
        let before = try await service.snapshot()
        let terminal = try XCTUnwrap(before.panes?.first { $0.paneID == moving }?.terminalID)

        let outcome = try await service.movePane(paneID: moving, to: .newTab(workspaceID: to.workspaceID), focus: false)

        let after = try await service.snapshot()
        let moved = try XCTUnwrap(after.panes?.first { $0.paneID == outcome.paneID })
        XCTAssertEqual(moved.terminalID, terminal)
        XCTAssertEqual(moved.workspaceID, to.workspaceID)
        XCTAssertNil(outcome.closedWorkspaceID)
        XCTAssertTrue(after.workspaces.contains { $0.workspaceID == from.workspaceID })
        let renames = PaneMoves.renames(
            from: (before.panes ?? []).map { ($0.paneID, $0.terminalID) },
            to: (after.panes ?? []).map { ($0.paneID, $0.terminalID) }
        )
        XCTAssertEqual(renames, [moving: outcome.paneID])
    }

    func testMovingASpacesLastPaneClosesTheSpace() async throws {
        let service = try service()
        _ = try await service.connect()
        let from = try await service.createWorkspace(label: "goat-move-last", cwd: "/tmp")
        let to = try await service.createWorkspace(label: "goat-move-into", cwd: "/tmp")
        defer { Task { try? await service.closeWorkspace(workspaceID: to.workspaceID) } }
        let snapshot = try await service.snapshot()
        let only = try XCTUnwrap(snapshot.panes?.first { $0.workspaceID == from.workspaceID }?.paneID)

        let outcome = try await service.movePane(paneID: only, to: .newTab(workspaceID: to.workspaceID), focus: false)

        XCTAssertEqual(outcome.closedWorkspaceID, from.workspaceID)
        let after = try await service.snapshot()
        XCTAssertFalse(after.workspaces.contains { $0.workspaceID == from.workspaceID })
    }

    func testASecondPaneJoinsTheFirstInItsNewTab() async throws {
        let service = try service()
        _ = try await service.connect()
        let to = try await service.createWorkspace(label: "goat-move-split", cwd: "/tmp")
        let from = try await service.createWorkspace(label: "goat-move-pair", cwd: "/tmp")
        defer { Task { try? await service.closeWorkspace(workspaceID: to.workspaceID); try? await service.closeWorkspace(workspaceID: from.workspaceID) } }
        let a = try await service.createTab(workspaceID: from.workspaceID, cwd: "/tmp", label: nil)
        let b = try await service.createTab(workspaceID: from.workspaceID, cwd: "/tmp", label: nil)

        let first = try await service.movePane(paneID: a, to: .newTab(workspaceID: to.workspaceID), focus: false)
        let second = try await service.movePane(
            paneID: b, to: .split(tabID: first.tabID, beside: first.paneID, direction: .right), focus: false
        )

        XCTAssertEqual(second.tabID, first.tabID)
    }

    /// A tab dropped on the left of a pane: herdr splits only right or down, so a move to the
    /// right and then a swap. Both panes keep their ids within the space.
    func testATabDroppedOnTheLeftOfAPaneIsAMoveAndASwap() async throws {
        let service = try service()
        _ = try await service.connect()
        let space = try await service.createWorkspace(label: "goat-drop-left", cwd: "/tmp")
        defer { Task { try? await service.closeWorkspace(workspaceID: space.workspaceID) } }
        let snapshot = try await service.snapshot()
        let target = try XCTUnwrap(snapshot.panes?.first { $0.workspaceID == space.workspaceID })
        let dropped = try await service.createTab(workspaceID: space.workspaceID, cwd: "/tmp", label: nil)
        let tabID = try XCTUnwrap(target.tabID)

        let outcome = try await service.movePane(
            paneID: dropped, to: .split(tabID: tabID, beside: target.paneID, direction: PaneDropZone.left.moveDirection), focus: false
        )
        try await service.swapPanes(source: outcome.paneID, target: target.paneID)

        XCTAssertEqual(outcome.paneID, dropped, "same space, same id")
        let layout = try await service.exportLayout(tabID: tabID)
        XCTAssertEqual(layout.root, LayoutNode.pane(paneID: target.paneID).splitting(target.paneID, with: dropped, zone: .left))
        let after = try await service.snapshot()
        XCTAssertEqual(after.tabs?.filter { $0.workspaceID == space.workspaceID }.count, 1, "the dropped tab is gone")

        // Pulled back out: a tab of its own again, at the end of the space, with its label back.
        let out = try await service.movePane(paneID: dropped, to: .newTab(workspaceID: space.workspaceID, label: "server"), focus: false)
        XCTAssertNotEqual(out.tabID, tabID)
        let pulled = try await service.snapshot().tabs?.first { $0.tabID == out.tabID }
        XCTAssertEqual(pulled?.customLabel, "server")
        let single = try await service.exportLayout(tabID: tabID)
        XCTAssertEqual(single.root, .pane(paneID: target.paneID))
    }
}
