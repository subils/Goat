import Foundation

/// Local addition (not upstream): where the user has been, for Back and Forward, as a
/// browser keeps it. A place is whatever the app shows (Goat: a pane, which names its
/// space and tab, or a standalone terminal). Kept in memory for the app's run only.
///
/// - A visit after Back drops what was ahead, as in a browser.
/// - A place left within `coalesceInterval` of arriving there by a visit is replaced by the
///   next one, so jumping through agents (⌥⌘], ⌘K) leaves only where it stopped. A place
///   reached with Back or Forward is never replaced that way: it was a stop before.
/// - Places that are gone (a closed pane or tab) are skipped by Back and Forward, and
///   `removeAll(where:)` drops them for good.
public struct NavigationHistory<Place: Equatable> {
    public static var coalesceInterval: TimeInterval { 1 }
    public static var capacity: Int { 100 }

    public private(set) var entries: [Place] = []
    /// The entry on screen; meaningless while `entries` is empty.
    public private(set) var index = 0
    /// When the current entry was reached by a visit, or nil when it can't be replaced:
    /// reached with Back or Forward, or an older entry it was merged into.
    private var arrived: Date?

    public init() {}

    public var current: Place? { entries.indices.contains(index) ? entries[index] : nil }

    /// The user is now looking at `place`.
    public mutating func visit(_ place: Place, at now: Date = Date()) {
        if current == place { return }
        if !entries.isEmpty {
            entries.removeSubrange((index + 1)...)
            if let arrived, now.timeIntervalSince(arrived) < Self.coalesceInterval {
                entries.removeLast()
            }
        }
        if entries.last == place {
            // Back where the brief stop came from: that older stop stays as it was.
            index = entries.count - 1
            arrived = nil
            return
        }
        entries.append(place)
        if entries.count > Self.capacity { entries.removeFirst(entries.count - Self.capacity) }
        index = entries.count - 1
        arrived = now
    }

    /// The place Back goes to: the nearest earlier entry still there and not the one on screen.
    public func back(isAlive: (Place) -> Bool) -> Int? {
        guard let current else { return nil }
        return entries.indices.reversed().first { $0 < index && entries[$0] != current && isAlive(entries[$0]) }
    }

    /// The place Forward goes to.
    public func forward(isAlive: (Place) -> Bool) -> Int? {
        guard let current else { return nil }
        return entries.indices.first { $0 > index && entries[$0] != current && isAlive(entries[$0]) }
    }

    public func canGoBack(isAlive: (Place) -> Bool) -> Bool { back(isAlive: isAlive) != nil }
    public func canGoForward(isAlive: (Place) -> Bool) -> Bool { forward(isAlive: isAlive) != nil }

    /// Moves to Back's place and returns it, for the app to show. Visiting it afterwards
    /// (the selection follows) changes nothing.
    public mutating func goBack(isAlive: (Place) -> Bool) -> Place? {
        guard let target = back(isAlive: isAlive) else { return nil }
        return go(to: target)
    }

    public mutating func goForward(isAlive: (Place) -> Bool) -> Place? {
        guard let target = forward(isAlive: isAlive) else { return nil }
        return go(to: target)
    }

    private mutating func go(to target: Int) -> Place {
        index = target
        arrived = nil
        return entries[target]
    }

    /// Drops places that are gone for good. If the one on screen goes, the entry before it
    /// becomes current; neighbours left equal are merged.
    public mutating func removeAll(where gone: (Place) -> Bool) {
        guard entries.contains(where: gone) else { return }
        var kept: [Place] = []
        var newIndex = -1
        var currentKept = false
        for (position, place) in entries.enumerated() {
            let keep = !gone(place) && kept.last != place
            if keep { kept.append(place) }
            if position == index {
                newIndex = kept.count - 1
                currentKept = keep && !gone(place)
            }
        }
        entries = kept
        index = max(0, min(newIndex, kept.count - 1))
        if !currentKept { arrived = nil }
    }

    /// Renames places in place (a pane moved to another space gets a new id).
    public mutating func rename(_ transform: (Place) -> Place) {
        let renamed = entries.map(transform)
        guard renamed != entries else { return }
        // Two neighbours that became one place are merged.
        var merged: [Place] = []
        var newIndex = 0
        for (position, place) in renamed.enumerated() {
            if merged.last != place { merged.append(place) }
            if position == index { newIndex = merged.count - 1 }
        }
        entries = merged
        index = newIndex
    }
}

extension NavigationHistory: Equatable {}
