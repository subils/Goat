import Foundation

/// A pane recently selected. Pane ids like "w1:p1" repeat
/// across devices, so the device is part of the identity.
public struct RecentPane: Codable, Hashable, Sendable {
    public let deviceID: UUID
    public let paneID: String

    public init(deviceID: UUID, paneID: String) {
        self.deviceID = deviceID
        self.paneID = paneID
    }
}

/// Panes in the order they were last selected, newest first.
public enum RecentPanes {
    public static let limit = 50
    public static let defaultsKey = "switcher.recentPanes"

    public static func recording(_ pane: RecentPane, into list: [RecentPane]) -> [RecentPane] {
        Array(([pane] + list.filter { $0 != pane }).prefix(limit))
    }

    /// Drops the device's panes that its latest snapshot no longer has (closed).
    /// Other devices are untouched: one that is disconnected or not loaded yet
    /// keeps its panes until it reports.
    public static func pruning(_ list: [RecentPane], deviceID: UUID, keeping paneIDs: Set<String>) -> [RecentPane] {
        list.filter { $0.deviceID != deviceID || paneIDs.contains($0.paneID) }
    }

    /// Panes that moved keep their place in the list under their new ids.
    public static func renaming(_ list: [RecentPane], deviceID: UUID, _ renames: [String: String]) -> [RecentPane] {
        list.map { pane in
            guard pane.deviceID == deviceID, let new = renames[pane.paneID] else { return pane }
            return RecentPane(deviceID: deviceID, paneID: new)
        }
    }

    public static func removingDevice(_ deviceID: UUID, from list: [RecentPane]) -> [RecentPane] {
        list.filter { $0.deviceID != deviceID }
    }

    public static func load(from defaults: UserDefaults = .standard) -> [RecentPane] {
        guard let data = defaults.data(forKey: defaultsKey),
              let list = try? JSONDecoder().decode([RecentPane].self, from: data)
        else { return [] }
        return list
    }

    public static func save(_ list: [RecentPane], to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(Array(list.prefix(limit))) else { return }
        defaults.set(data, forKey: defaultsKey)
    }
}
