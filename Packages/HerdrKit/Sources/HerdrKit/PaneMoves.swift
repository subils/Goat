import Foundation

/// Where `HerdrService.movePane` puts a pane.
public enum PaneMoveDestination: Sendable, Equatable {
    /// A tab of its own at the end of a workspace, with a label if given.
    case newTab(workspaceID: String, label: String? = nil)
    /// Beside a pane of an existing tab.
    case split(tabID: String, beside: String, direction: SplitDirection)

    public enum SplitDirection: String, Sendable { case right, down }
}

public struct PaneMoveOutcome: Sendable, Equatable {
    public let paneID: String
    public let tabID: String
    /// The workspace herdr closed because the pane was its last.
    public let closedWorkspaceID: String?

    public init(paneID: String, tabID: String, closedWorkspaceID: String?) {
        self.paneID = paneID
        self.tabID = tabID
        self.closedWorkspaceID = closedWorkspaceID
    }
}

/// A pane that moved keeps its terminal and gets a new pane id. Seen between two
/// snapshots, that is the same terminal under another id, whoever moved it (Goat or
/// herdr's own TUI), and everything kept by pane id follows it.
public enum PaneMoves {
    /// Old pane id to new pane id, for every terminal now under a pane id it didn't have.
    /// A terminal id seen twice in either snapshot is ambiguous and skipped.
    public static func renames(
        from old: [(paneID: String, terminalID: String?)],
        to new: [(paneID: String, terminalID: String?)]
    ) -> [String: String] {
        func index(_ panes: [(paneID: String, terminalID: String?)]) -> [String: String] {
            var seen: [String: String] = [:], twice: Set<String> = []
            for pane in panes {
                guard let terminal = pane.terminalID else { continue }
                if seen[terminal] != nil, seen[terminal] != pane.paneID { twice.insert(terminal) }
                seen[terminal] = pane.paneID
            }
            for terminal in twice { seen[terminal] = nil }
            return seen
        }
        let before = index(old), after = index(new)
        var result: [String: String] = [:]
        for (terminal, oldPane) in before {
            guard let newPane = after[terminal], newPane != oldPane else { continue }
            result[oldPane] = newPane
        }
        return result
    }
}
