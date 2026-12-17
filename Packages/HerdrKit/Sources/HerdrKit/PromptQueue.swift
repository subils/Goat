import Foundation

// Local addition (not upstream): Goat's own prompt queue. Claude Code's queue slips a
// message typed mid-turn into the turn that is running (steering), which can derail it.
// Goat holds prompts instead, and hands each one over only once the turn is truly over:
// the agent idle, no question or permission prompt on screen, nobody typing in its
// terminal, and all of that still true after a short settle. One prompt per finished
// turn. Plain values only here, so the rules are tested without herdr or a window.

public struct QueuedPrompt: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var text: String
    public let created: Date

    public init(id: UUID = UUID(), text: String, created: Date = Date()) {
        self.id = id
        self.text = text
        self.created = created
    }
}

/// Why a queue with prompts in it isn't sending.
public enum PromptQueueHold: String, Codable, Sendable {
    /// Paused by hand, or after a send that couldn't be confirmed, or found waiting
    /// after Goat started with the agent already idle.
    case paused
    /// The agent shows a question or a permission prompt: the user answers it first.
    case needsInput
    /// The user typed in the agent's terminal and may have a draft there, which a sent
    /// prompt would be glued to.
    case typing
    /// What the agent is doing isn't known (no agent in the pane, or herdr can't tell).
    case unknown
    /// A waiting prompt is being edited: it mustn't go half-changed, or as it was.
    case editing
}

/// What the queue looks at, gathered by the app each time something changes.
public struct PromptQueueSignals: Equatable, Sendable {
    public var status: AgentStatus
    /// From the transcript: a prompt with no end of turn after it. Nil when there is no
    /// transcript to read (another agent, another machine).
    public var turnOpen: Bool?
    /// When the transcript last grew.
    public var transcriptChanged: Date?
    /// The last key pressed in the agent's terminal.
    public var lastKeystroke: Date?
    /// Something typed in the terminal since the last Return, Ctrl-C or Ctrl-U.
    public var draft: Bool

    public init(status: AgentStatus, turnOpen: Bool? = nil, transcriptChanged: Date? = nil,
                lastKeystroke: Date? = nil, draft: Bool = false) {
        self.status = status
        self.turnOpen = turnOpen
        self.transcriptChanged = transcriptChanged
        self.lastKeystroke = lastKeystroke
        self.draft = draft
    }
}

public struct PromptQueue: Codable, Equatable, Sendable {
    /// After the agent goes idle, how long it must stay so before a prompt goes. Claude
    /// Code can go idle for a moment between a turn and its own queued message or a
    /// background agent's report; this rides those out.
    public static let settle: TimeInterval = 1.5
    /// Keys pressed this recently hold the queue even with no draft known.
    public static let typingQuiet: TimeInterval = 3
    /// A sent prompt must show up (the agent working, or the transcript growing) within
    /// this; otherwise it goes back to the front, paused, so it is never lost.
    public static let confirmWithin: TimeInterval = 8
    /// A transcript that says "turn open" but hasn't grown for this long is not trusted
    /// over herdr's idle: a turn that ended without its end mark (an API error, a local
    /// command) mustn't hold the queue for good.
    public static let staleTranscript: TimeInterval = 20

    public enum Phase: Codable, Equatable, Sendable {
        /// Waiting for a turn to end.
        case watching
        /// The agent went idle at `since`; sends once that has held for `settle`.
        case settling(since: Date)
        /// `prompt` was handed over at `at`; waiting to see the agent take it. Nothing
        /// counts as taken before herdr has answered the hand-over (`delivered`): a
        /// question shown meanwhile may be the very reason it is refused.
        case sent(QueuedPrompt, at: Date, delivered: Bool)
    }

    public enum Action: Equatable, Sendable {
        case none
        /// Look again then, even if nothing changes.
        case wake(Date)
        /// Hand this prompt to the agent now.
        case send(QueuedPrompt)
    }

    public var items: [QueuedPrompt] = []
    public var paused = false
    /// Restored from disk: nothing goes until a turn is seen to end, or the user resumes.
    public var waitsForTurn = false
    /// A waiting prompt is open for editing in the card: nothing goes meanwhile.
    public var editing = false
    public private(set) var phase: Phase = .watching

    private enum CodingKeys: String, CodingKey { case items, paused, waitsForTurn }

    public init(items: [QueuedPrompt] = [], paused: Bool = false) {
        self.items = items
        self.paused = paused
    }

    // MARK: Editing

    public mutating func add(_ text: String, now: Date = Date()) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        items.append(QueuedPrompt(text: text, created: now))
        // Asked for now: it goes at the next right moment, whatever came before.
        waitsForTurn = false
    }

    public mutating func edit(_ id: UUID, text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        if text.isEmpty { items.remove(at: index) } else { items[index].text = text }
    }

    public mutating func remove(_ id: UUID) { items.removeAll { $0.id == id } }

    /// Moves `id` to `index` in the list as it is without it.
    public mutating func move(_ id: UUID, to index: Int) {
        guard let from = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items.remove(at: from)
        items.insert(item, at: min(max(index, 0), items.count))
    }

    public mutating func resume() {
        paused = false
        waitsForTurn = false
    }

    /// The copy kept between launches: what's waiting, the one in flight back in front.
    public var stored: PromptQueue {
        var copy = PromptQueue(items: items, paused: paused)
        if case .sent(let prompt, _, _) = phase { copy.items.insert(prompt, at: 0) }
        copy.waitsForTurn = !copy.items.isEmpty
        return copy
    }

    public var isEmpty: Bool {
        if case .sent = phase { return false }
        return items.isEmpty
    }

    // MARK: Deciding

    /// Whether the agent is in a turn.
    public static func busy(_ signals: PromptQueueSignals, now: Date) -> Bool {
        if signals.status == .working { return true }
        if signals.turnOpen == true, let changed = signals.transcriptChanged,
           now.timeIntervalSince(changed) < staleTranscript { return true }
        return false
    }

    /// What holds the queue now, if anything.
    public func hold(_ signals: PromptQueueSignals, now: Date) -> PromptQueueHold? {
        if paused { return .paused }
        if editing { return .editing }
        switch signals.status {
        case .blocked: return .needsInput
        case .unknown: return .unknown
        default: break
        }
        if signals.draft { return .typing }
        if let key = signals.lastKeystroke, now.timeIntervalSince(key) < Self.typingQuiet { return .typing }
        if waitsForTurn, !Self.busy(signals, now: now) { return .paused }
        return nil
    }

    /// One look at the agent. Call it whenever a signal changes and when a `wake` is due.
    public mutating func step(_ signals: PromptQueueSignals, now: Date) -> Action {
        let busy = Self.busy(signals, now: now)
        if busy { waitsForTurn = false }
        switch phase {
        case .sent(let prompt, let at, let delivered):
            let grew = signals.transcriptChanged.map { $0 > at } ?? false
            if delivered, signals.status == .working || signals.status == .blocked || grew {
                // Taken: the agent started on it. The next one waits for this turn to end.
                phase = .watching
                return .none
            }
            if now.timeIntervalSince(at) >= Self.confirmWithin {
                items.insert(prompt, at: 0)
                paused = true
                phase = .watching
                return .none
            }
            return .wake(at.addingTimeInterval(Self.confirmWithin))
        case .watching:
            guard !items.isEmpty else { return .none }
            if busy { return staleWake(signals) }
            if let hold = hold(signals, now: now) { return wake(for: hold, signals) }
            phase = .settling(since: now)
            return .wake(now.addingTimeInterval(Self.settle))
        case .settling(let since):
            if items.isEmpty || busy {
                phase = .watching
                return items.isEmpty ? .none : staleWake(signals)
            }
            if let hold = hold(signals, now: now) {
                phase = .watching
                return wake(for: hold, signals)
            }
            let due = since.addingTimeInterval(Self.settle)
            guard now >= due else { return .wake(due) }
            let prompt = items.removeFirst()
            phase = .sent(prompt, at: now, delivered: false)
            return .send(prompt)
        }
    }

    /// herdr took the hand-over. If it answered only after `confirmWithin` had put the
    /// prompt back, it went in after all: it leaves the list again.
    public mutating func sendSucceeded(_ prompt: QueuedPrompt) {
        if case .sent(let sent, let at, _) = phase, sent.id == prompt.id {
            phase = .sent(sent, at: at, delivered: true)
        } else {
            items.removeAll { $0.id == prompt.id }
        }
    }

    /// The hand-over failed. The prompt goes back to the front, whatever happened
    /// meanwhile; unless the agent turned out to be at a question (which holds the
    /// queue anyway), it also pauses.
    public mutating func sendFailed(_ prompt: QueuedPrompt, blocked: Bool) {
        if case .sent(let sent, _, _) = phase, sent.id == prompt.id { phase = .watching }
        if !items.contains(where: { $0.id == prompt.id }) { items.insert(prompt, at: 0) }
        if !blocked { paused = true }
    }

    /// Busy only because the transcript says a turn is open: look again once that
    /// can no longer be trusted, as a turn that ended without its mark never says so.
    private func staleWake(_ signals: PromptQueueSignals) -> Action {
        guard signals.status != .working, signals.turnOpen == true, let changed = signals.transcriptChanged else { return .none }
        return .wake(changed.addingTimeInterval(Self.staleTranscript))
    }

    private func wake(for hold: PromptQueueHold, _ signals: PromptQueueSignals) -> Action {
        if hold == .typing, !signals.draft, let key = signals.lastKeystroke {
            return .wake(key.addingTimeInterval(Self.typingQuiet))
        }
        return .none
    }
}

// MARK: - Which queue is whose

/// Queues follow their agent when its key changes under them: a pane moved to another
/// space gets a new pane id (an older `pane:` key), and `/clear` gives a Claude agent a
/// new session in the same terminal. A queue no agent claims would hold prompts nobody
/// sees, so it moves to the agent now in its place.
public enum PromptQueueRouting {
    public struct Agent: Equatable, Sendable {
        /// The queue's key for this agent now (`claude:<session>`, `term:…`).
        public let key: String
        /// The terminal it runs in, which a move to another space keeps.
        public let terminal: String
        /// Older spellings of the same agent's key.
        public let formerKeys: [String]

        public init(key: String, terminal: String, formerKeys: [String] = []) {
            self.key = key
            self.terminal = terminal
            self.formerKeys = formerKeys
        }
    }

    public struct Move: Equatable, Sendable {
        public let from: String
        public let to: String
        /// A Claude session was replaced: the queue waits, paused, for the user to see it.
        public let sessionChanged: Bool
    }

    /// Moves every queue no agent has the key of to the agent that took its place, and
    /// records in `homes` the terminal each queue's agent was last seen in.
    public static func reconcile(_ queues: inout [String: PromptQueue], homes: inout [String: String],
                                 agents: [Agent]) -> [Move] {
        let current = Set(agents.map(\.key))
        for agent in agents where queues[agent.key] != nil { homes[agent.key] = agent.terminal }
        var moves: [Move] = []
        for key in queues.keys.sorted() where !current.contains(key) {
            var target = agents.first { $0.formerKeys.contains(key) }
            if target == nil, let home = homes[key] { target = agents.first { $0.terminal == home } }
            guard let target, var queue = queues.removeValue(forKey: key) else { continue }
            let sessionChanged = key.hasPrefix("claude:") && target.key != key
            if sessionChanged {
                queue.paused = true
                queue.waitsForTurn = false
            }
            if var existing = queues[target.key] {
                existing.items += queue.items.filter { item in !existing.items.contains { $0.id == item.id } }
                existing.paused = existing.paused || queue.paused
                queues[target.key] = existing
            } else {
                queues[target.key] = queue
            }
            homes[key] = nil
            homes[target.key] = target.terminal
            moves.append(Move(from: key, to: target.key, sessionChanged: sessionChanged))
        }
        homes = homes.filter { queues[$0.key] != nil }
        return moves
    }
}

// MARK: - The turn in a Claude transcript

/// Whether a Claude Code session is in a turn, from the end of its transcript. A turn
/// opens with the user's prompt and closes with Claude Code's `turn_duration` record, or
/// with "[Request interrupted by user" when it was stopped (no `turn_duration` then).
public struct ClaudeTurnTracker: Sendable {
    /// Only the transcript's last part is read at first: the state is in its latest lines.
    public static let tail: UInt64 = 512 << 10

    public private(set) var open: Bool?
    public private(set) var changed: Date?
    private var follower: JSONLFollower

    public init(url: URL) {
        follower = JSONLFollower(url: url)
        follower.startNearEnd(Self.tail)
    }

    public var url: URL { follower.url }

    /// Reads what was added. Returns true when the state or the change time moved.
    @discardableResult
    public mutating func update() -> Bool {
        let before = (open, changed)
        var reader = follower
        var state = open
        let restarted = reader.read { line in
            if let next = Self.state(after: line) { state = next }
        }
        if restarted {
            reader = JSONLFollower(url: reader.url)
            reader.startNearEnd(Self.tail)
            state = nil
            reader.read { line in if let next = Self.state(after: line) { state = next } }
        }
        follower = reader
        open = state
        var info = stat()
        if stat(follower.url.path, &info) == 0 {
            changed = Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec) + TimeInterval(info.st_mtimespec.tv_nsec) / 1e9)
        }
        return before.0 != open || before.1 != changed
    }

    /// The turn's state after `line`, or nil when the line says nothing about it.
    static func state(after line: Data) -> Bool? {
        guard !line.isRequestLog, !line.contains("\"isSidechain\":true" as StaticString) else { return nil }
        if line.contains("\"subtype\":\"turn_duration\"" as StaticString) { return false }
        if line.contains("\"type\":\"assistant\"" as StaticString) { return true }
        guard line.contains("\"type\":\"user\"" as StaticString),
              let record = TranscriptLine.object(line) else { return nil }
        if record["isMeta"] as? Bool == true { return nil }
        let message = record["message"] as? [String: Any]
        var text = ""
        if let content = message?["content"] as? String {
            text = content
        } else if let blocks = message?["content"] as? [[String: Any]] {
            if blocks.contains(where: { $0["type"] as? String == "tool_result" }) { return nil }
            text = blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined()
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("[Request interrupted by user") { return false }
        // A local slash command (/model, /clear…) records itself but starts no turn.
        if trimmed.hasPrefix("<command-name>") || trimmed.hasPrefix("<local-command") { return nil }
        return trimmed.isEmpty ? nil : true
    }
}
