import Foundation

// Local addition (not upstream): what the right panel's Tasks and Agents cards list.
// The user cares about what is under way and what ended a moment ago, so each card shows
// open work first, then what finished in the last five minutes (newest first), and folds
// everything older behind one "N done" row. A card with nothing open or recent hides.

/// When each item of a session was first seen finished, for this run of the app.
///
/// Neither a task file nor a subagent's metadata says when it finished, so the time is
/// taken once, the first time an item is seen finished, and kept:
/// - the item's own date when it has one (`hint`): a task file's modification date, which
///   is when TaskUpdate wrote "completed", or a subagent's last record;
/// - otherwise the moment it was seen, when the session had been read before (it finished
///   while Goat watched);
/// - otherwise, on the session's first read, long ago: with nothing to go by, work that was
///   already done when the app opened doesn't count as recent.
/// An item that turns open again loses its time; one that is gone is forgotten.
public struct FinishTimes: Equatable, Sendable {
    public struct Item: Equatable, Sendable {
        public let id: String
        public let finished: Bool
        public let hint: Date?

        public init(id: String, finished: Bool, hint: Date? = nil) {
            self.id = id
            self.finished = finished
            self.hint = hint
        }
    }

    private var times: [String: Date] = [:]
    private var observed = false

    public init() {}

    public mutating func observe(_ items: [Item], now: Date) {
        var kept: [String: Date] = [:]
        for item in items where item.finished {
            if let time = times[item.id] {
                kept[item.id] = time
            } else if let hint = item.hint {
                kept[item.id] = min(hint, now)
            } else {
                kept[item.id] = observed ? now : .distantPast
            }
        }
        times = kept
        observed = true
    }

    public func finished(_ id: String) -> Date? { times[id] }
}

/// A card's list, split: open work, what finished in the last `RecentWork.window`
/// (newest first) and what finished before (newest first, behind "N done").
public struct RecentWork<Element: Identifiable & Equatable & Sendable>: Equatable, Sendable where Element.ID == String {
    /// How long a finished item stays in view.
    public static var window: TimeInterval { 300 }

    public var open: [Element]
    public var recent: [Element]
    public var older: [Element]
    /// When the oldest recent item crosses `window` and folds: the one moment the list
    /// changes by itself. Nil when nothing is recent.
    public var nextChange: Date?

    public init(open: [Element] = [], recent: [Element] = [], older: [Element] = [], nextChange: Date? = nil) {
        self.open = open
        self.recent = recent
        self.older = older
        self.nextChange = nextChange
    }

    /// Open and recent: what makes the card worth showing.
    public var shown: [Element] { open + recent }

    /// `finished` items in `items` (kept in their order), split by `times` at `now`.
    init(open: [Element], finished: [Element], times: FinishTimes, now: Date) {
        self.open = open
        // Newest first; the same time keeps the later item first.
        let dated = finished.enumerated().map { (offset: $0.offset, element: $0.element, at: times.finished($0.element.id) ?? .distantPast) }
            .sorted { $0.at != $1.at ? $0.at > $1.at : $0.offset > $1.offset }
        recent = dated.filter { now.timeIntervalSince($0.at) < Self.window }.map(\.element)
        older = dated.filter { now.timeIntervalSince($0.at) >= Self.window }.map(\.element)
        nextChange = dated.filter { now.timeIntervalSince($0.at) < Self.window }.map { $0.at.addingTimeInterval(Self.window) }.min()
    }
}

extension RecentWork where Element == ClaudeTask {
    /// In progress first, then pending, each in the list's order; then completed.
    public init(_ list: ClaudeTaskList, times: FinishTimes, now: Date) {
        self.init(
            open: list.tasks.filter { $0.status == .inProgress } + list.tasks.filter { $0.status == .pending },
            finished: list.tasks.filter { $0.status == .completed },
            times: times, now: now
        )
    }

    public static func items(_ list: ClaudeTaskList) -> [FinishTimes.Item] {
        list.tasks.map { FinishTimes.Item(id: $0.id, finished: $0.status == .completed, hint: $0.modified) }
    }
}

extension RecentWork where Element == ClaudeAgentSummary {
    /// Working agents first, in the order they started; then the ones that ended (done,
    /// interrupted or stopped: none of them is working any more).
    public init(_ agents: [ClaudeAgentSummary], times: FinishTimes, now: Date) {
        self.init(
            open: agents.filter { $0.status == .working },
            finished: agents.filter { $0.status != .working },
            times: times, now: now
        )
    }

    public static func items(_ agents: [ClaudeAgentSummary]) -> [FinishTimes.Item] {
        agents.map { FinishTimes.Item(id: $0.id, finished: $0.status != .working, hint: $0.lastActivity) }
    }
}

/// Both cards' lists for one session at one moment.
public struct RecentSessionWork: Equatable, Sendable {
    public var tasks: RecentWork<ClaudeTask>
    public var agents: RecentWork<ClaudeAgentSummary>

    public init(tasks: RecentWork<ClaudeTask> = .init(), agents: RecentWork<ClaudeAgentSummary> = .init()) {
        self.tasks = tasks
        self.agents = agents
    }

    /// The next moment either list changes by itself.
    public var nextChange: Date? {
        [tasks.nextChange, agents.nextChange].compactMap { $0 }.min()
    }
}

/// One session's finish times for both cards, kept for the app's run.
public struct RecentSessionClock: Equatable, Sendable {
    public private(set) var tasks = FinishTimes()
    public private(set) var agents = FinishTimes()

    public init() {}

    public mutating func observe(_ snapshot: ClaudeSessionSnapshot, now: Date) {
        tasks.observe(RecentWork<ClaudeTask>.items(snapshot.tasks), now: now)
        agents.observe(RecentWork<ClaudeAgentSummary>.items(snapshot.agents), now: now)
    }

    public func work(_ snapshot: ClaudeSessionSnapshot, now: Date) -> RecentSessionWork {
        RecentSessionWork(
            tasks: RecentWork(snapshot.tasks, times: tasks, now: now),
            agents: RecentWork(snapshot.agents, times: agents, now: now)
        )
    }
}
