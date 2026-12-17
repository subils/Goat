import Foundation
import HerdrKit

// Local addition (not upstream): an agent, a tab or a pane dragged onto a space in the
// sidebar moves there running (herdr's `pane.move`). herdr gives the pane a new id and
// keeps its terminal; everything Goat keeps by pane id follows it, and the terminal view,
// keyed by terminal (`AttachedEntry.id`), stays as it is, its attach still streaming.
extension AppModel {
    /// Moves panes to another space of their machine. The first opens a tab at the end of
    /// the space, the others join it side by side (a tab's panes, in order). The selection
    /// follows a selected pane; a space left empty is closed by herdr.
    func movePanes(_ refs: [PaneRef], to space: SpaceRef) {
        guard let device = device(space.deviceID) else { return }
        let state = session(space.deviceID)
        func workspace(of ref: PaneRef) -> String? {
            state.agents.first { $0.paneID == ref.paneID }?.workspaceID
                ?? state.panes.first { $0.paneID == ref.paneID }?.workspaceID
        }
        let moving = refs.filter { $0.deviceID == space.deviceID && workspace(of: $0).map { $0 != space.workspaceID } == true }
        guard !moving.isEmpty else { return }
        let selected = selectedPane
        Task {
            do {
                var first: PaneMoveOutcome?
                for ref in moving {
                    let destination: PaneMoveDestination = first.map {
                        .split(tabID: $0.tabID, beside: $0.paneID, direction: .right)
                    } ?? .newTab(workspaceID: space.workspaceID)
                    let outcome = try await service(for: device).movePane(
                        paneID: ref.paneID, to: destination, focus: ref == selected
                    )
                    if first == nil { first = outcome }
                }
            } catch {
                actionError = actionErrorMessage(error, device: device)
            }
            await refresh(device.id)
        }
    }

    /// Before a snapshot is applied: the panes it shows under new ids, and everything kept by
    /// pane id moved to them, so no state, time, unread mark or pin is lost or replayed.
    func beginPaneMoves(deviceID: UUID, agents: [AgentInfo], panes: [PaneInfo]) -> [String: String] {
        let old = session(deviceID)
        let moves = PaneMoves.renames(
            from: old.agents.map { ($0.paneID, $0.terminalID) } + old.panes.map { ($0.paneID, $0.terminalID) },
            to: agents.map { ($0.paneID, $0.terminalID) } + panes.map { ($0.paneID, $0.terminalID) }
        )
        guard !moves.isEmpty else { return [:] }
        func moved(_ ref: PaneRef) -> PaneRef {
            guard ref.deviceID == deviceID, let new = moves[ref.paneID] else { return ref }
            return PaneRef(deviceID: deviceID, paneID: new)
        }
        if var statuses = previousStatuses[deviceID] {
            for (from, to) in moves { if let status = statuses.removeValue(forKey: from) { statuses[to] = status } }
            previousStatuses[deviceID] = statuses
        }
        statusSince = Dictionary(statusSince.map { (moved($0.key), $0.value) }, uniquingKeysWith: { a, _ in a })
        paneShells = Dictionary(paneShells.map { (moved($0.key), $0.value) }, uniquingKeysWith: { a, _ in a })
        renameUnread(deviceID: deviceID, moves)
        for (from, to) in moves {
            completionTrackers[deviceID]?.renamePane(from: from, to: to)
            PinnedAgents.rename(PaneRef(deviceID: deviceID, paneID: from), to: PaneRef(deviceID: deviceID, paneID: to))
        }
        renameRecentPanes(deviceID: deviceID, moves)
        renameNavigation(deviceID: deviceID, moves)
        return moves
    }

    /// After it is applied: the kept terminal views take their entries' new panes (same
    /// views), and a selected pane stays selected in its new space.
    func finishPaneMoves(_ moves: [String: String], deviceID: UUID) {
        guard !moves.isEmpty else { return }
        attachSessions = attachSessions.map { entry in
            guard entry.device.id == deviceID, let new = moves[entry.ref.paneID],
                  let moved = attachedEntry(for: PaneRef(deviceID: deviceID, paneID: new)),
                  moved.id == entry.id
            else { return entry }
            return moved
        }
        if let selected = selectedPane, selected.deviceID == deviceID, let new = moves[selected.paneID] {
            let ref = PaneRef(deviceID: deviceID, paneID: new)
            if let space = attachedEntry(for: ref)?.workspaceID {
                selectedSpace = SpaceRef(deviceID: deviceID, workspaceID: space)
            }
            selectedPane = ref
        }
    }
}
