import Foundation

// Local addition (not upstream): Return waits for Claude's turn to end.
//
// Claude Code 2.1.351 takes a message sent from its input box while it works and slips it
// into the running turn at the next tool round ("The user sent a new message while you
// were working"), which can derail the work. Neither a setting nor a mod changes that:
// every prompt typed mid-turn is absorbed (`chat:queueSubmit` included), and a mod's
// `prompt.submit` hook can't hold one for longer than its 10 s budget. So Goat keeps the
// Return instead: the text stays in Claude's own input box, exactly as typed, and Goat
// presses Return for the user once the turn is over. Plain values only here, so the
// rules are tested without herdr or a window.

// MARK: - Claude's input box on screen

/// What Claude Code's input box shows, read from the bottom of the pane's screen as herdr
/// gives it (`pane.read`, colours kept). The box is the `❯` line (a no-break space after
/// it, unlike the prompts quoted in the transcript) under a rule of `─`, down to the next
/// rule; under it the footer. The list a `/` or an `@` opens touches the box, under it
/// (inline view) or over it (fullscreen view).
public enum ClaudePromptBox: Equatable, Sendable {
    /// No input box: a permission prompt or a question replaces it, or it isn't Claude.
    case absent
    /// Nothing typed. A suggestion Claude greys in counts as nothing.
    case empty
    /// The user's text, its lines joined with "\n".
    case typed(String)
    /// A list under the box (commands, files, mentions): Return picks from it.
    case picker

    static let prompt: Character = "❯"

    public static func read(_ screen: String) -> ClaudePromptBox {
        // By scalars: "\r\n" is one Character, so a split on Characters would miss it.
        let lines = screen.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false)
            .map { ScreenLine(String(String.UnicodeScalarView($0))) }
        guard let top = lines.indices.last(where: { index in
            index > 0 && lines[index].isPromptStart && lines[index - 1].isRule
        }) else { return .absent }
        guard let bottom = lines[(top + 1)...].firstIndex(where: \.isRule) else { return .absent }
        var plain: [String] = []
        var userTyped = false
        for (offset, line) in lines[top..<bottom].enumerated() {
            let text = offset == 0 ? line.afterPrompt : line.plain.dropLeading(2)
            plain.append(text.trimmingTrailingWhitespace())
            if line.hasUserCharacters(skippingPrompt: offset == 0) { userTyped = true }
        }
        let text = plain.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty || !userTyped { return .empty }
        // A list opens only for a command being typed or a mention (`@`). Its rows touch
        // the box: under it in Claude's inline view, over it in the fullscreen one.
        if text.hasPrefix("/") || text.contains("@") {
            let above = top >= 2 ? lines[top - 2] : nil
            let below = bottom + 1 < lines.count ? lines[bottom + 1] : nil
            if above?.isPickerRow == true || below?.isPickerRow == true { return .picker }
        }
        return .typed(text)
    }

    /// One row of the screen: its text without escape sequences, and which characters
    /// were drawn as typed text is (the terminal's own colour, not faint) or greyed in.
    struct ScreenLine {
        let plain: String
        /// Per character of `plain`: drawn in a grey or faint, as Claude's placeholders are.
        let greyed: [Bool]

        init(_ raw: String) {
            var plain = ""
            var greyed: [Bool] = []
            var style = Style()
            var iterator = raw.unicodeScalars.makeIterator()
            var pending: Unicode.Scalar? = nil
            func next() -> Unicode.Scalar? {
                if let scalar = pending { pending = nil; return scalar }
                return iterator.next()
            }
            while let scalar = next() {
                if scalar == "\u{1B}" {
                    guard let kind = next() else { break }
                    if kind == "[" {
                        var body = ""
                        while let c = next() {
                            if (0x40...0x7E).contains(c.value) {
                                if c == "m" { style.apply(body) }
                                break
                            }
                            body.unicodeScalars.append(c)
                        }
                    } else if kind == "]" {
                        // OSC: up to BEL or ST.
                        while let c = next() {
                            if c == "\u{07}" { break }
                            if c == "\u{1B}" { _ = next(); break }
                        }
                    }
                    continue
                }
                if scalar == "\r" { continue }
                plain.unicodeScalars.append(scalar)
                greyed.append(style.greyed)
            }
            self.plain = plain
            // One flag per Character; a scalar that joined the one before it adds none.
            self.greyed = Self.perCharacter(plain, greyed)
        }

        private static func perCharacter(_ plain: String, _ scalars: [Bool]) -> [Bool] {
            var out: [Bool] = []
            var index = 0
            for character in plain {
                out.append(index < scalars.count ? scalars[index] : false)
                index += character.unicodeScalars.count
            }
            return out
        }

        var isRule: Bool {
            let trimmed = plain.trimmingCharacters(in: .whitespaces)
            guard trimmed.count >= 10, trimmed.first == "─", trimmed.last == "─" else { return false }
            return trimmed.filter { $0 == "─" }.count * 2 >= trimmed.count
        }

        var isPromptStart: Bool {
            guard plain.first == ClaudePromptBox.prompt else { return false }
            let rest = plain.dropFirst()
            return rest.isEmpty || rest.first == "\u{00A0}"
        }

        var afterPrompt: String { String(plain.dropFirst(2)) }

        /// A list's rows are drawn four spaces in (the footer two, its right-hand part far
        /// more), or start with the list's own `❯` on the row picked.
        var isPickerRow: Bool {
            if plain.hasPrefix("  \(ClaudePromptBox.prompt) ") { return true }
            let rest = plain.dropFirst(4)
            return plain.hasPrefix("    ") && rest.first.map { !$0.isWhitespace } == true
        }

        func hasUserCharacters(skippingPrompt: Bool) -> Bool {
            for (index, character) in plain.enumerated() {
                if skippingPrompt, index < 2 { continue }
                if character.isWhitespace { continue }
                if index < greyed.count, greyed[index] { continue }
                return true
            }
            return false
        }
    }

    /// Just enough of SGR to tell a grey or faint run from text in the terminal's colour.
    struct Style {
        var faint = false
        var grey = false
        var greyed: Bool { faint || grey }

        mutating func apply(_ body: String) {
            let codes = body.isEmpty ? [0] : body.split(separator: ";", omittingEmptySubsequences: false).map { Int($0) ?? 0 }
            var index = 0
            while index < codes.count {
                let code = codes[index]
                switch code {
                case 0: faint = false; grey = false
                case 2: faint = true
                case 22: faint = false
                case 30...37: grey = code == 37 || code == 30
                case 90...97: grey = code == 90 || code == 97
                case 39: grey = false
                case 38, 48, 58:
                    var isGrey = false
                    if index + 1 < codes.count, codes[index + 1] == 5, index + 2 < codes.count {
                        let n = codes[index + 2]
                        isGrey = (232...255).contains(n) || n == 7 || n == 8
                        index += 2
                    } else if index + 1 < codes.count, codes[index + 1] == 2, index + 4 < codes.count {
                        let (r, g, b) = (codes[index + 2], codes[index + 3], codes[index + 4])
                        isGrey = max(r, g, b) - min(r, g, b) <= 12
                        index += 4
                    }
                    if code == 38 { grey = isGrey }
                default: break
                }
                index += 1
            }
        }
    }
}

private extension String {
    func dropLeading(_ count: Int) -> String {
        var rest = Substring(self)
        var dropped = 0
        while dropped < count, rest.first == " " { rest = rest.dropFirst(); dropped += 1 }
        return String(rest)
    }

    func trimmingTrailingWhitespace() -> String {
        var end = endIndex
        while end > startIndex, self[index(before: end)].isWhitespace { end = index(before: end) }
        return String(self[..<end])
    }
}

// MARK: - The held Return

/// Claude Code's own word on its main loop, in `~/.claude/sessions/<pid>.json`
/// (`status`): busy for the whole turn, tool calls and waits for the model included,
/// waiting at a question or a permission prompt, idle once the turn is over. It changes
/// before herdr's state does, and never shows idle between two tool calls, as herdr's can
/// (seen for 22 s while Claude prepared a permission prompt).
public enum ClaudeState: String, Equatable, Sendable {
    case busy, waiting, idle

    /// The process file of a live Claude Code process running `session`, if any.
    public static func file(of session: String, in folder: URL,
                            isAlive: (Int32) -> Bool = { kill($0, 0) == 0 || errno == EPERM }) -> URL? {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        var best: (url: URL, started: Double)?
        for name in names where name.hasSuffix(".json") {
            let url = folder.appendingPathComponent(name)
            guard let record = record(url), record.sessionId == session, isAlive(record.pid) else { continue }
            if best == nil || record.startedAt > best!.started { best = (url, record.startedAt) }
        }
        return best?.url
    }

    /// The state the process file says now; nil when it can't be read or says something else.
    public static func read(_ url: URL) -> ClaudeState? {
        record(url)?.status.flatMap(ClaudeState.init(rawValue:))
    }

    private struct Record: Decodable {
        let pid: Int32
        let sessionId: String
        let startedAt: Double
        let status: String?
    }

    private static func record(_ url: URL) -> Record? {
        guard let data = FileManager.default.contents(atPath: url.path) else { return nil }
        return try? JSONDecoder().decode(Record.self, from: data)
    }
}

/// What the hold looks at, gathered by the app each time something changes.
public struct TurnWaitSignals: Equatable, Sendable {
    /// herdr's state for the pane.
    public var status: AgentStatus
    /// Claude Code's own state, when its process file is on this Mac. It wins over
    /// herdr's state and the transcript.
    public var claude: ClaudeState?
    /// From the transcript: a prompt with no end of turn after it. Nil when there is no
    /// transcript to read (another machine, no session yet).
    public var turnOpen: Bool?
    /// When the transcript last grew.
    public var transcriptChanged: Date?
    /// The last key pressed in the agent's terminal.
    public var lastKeystroke: Date?

    public init(status: AgentStatus, claude: ClaudeState? = nil, turnOpen: Bool? = nil,
                transcriptChanged: Date? = nil, lastKeystroke: Date? = nil) {
        self.status = status
        self.claude = claude
        self.turnOpen = turnOpen
        self.transcriptChanged = transcriptChanged
        self.lastKeystroke = lastKeystroke
    }

    /// The agent's state: Claude's own when known, else herdr's.
    public var state: AgentStatus {
        switch claude {
        case .busy: return .working
        case .waiting: return .blocked
        case .idle: return .idle
        case nil: return status
        }
    }
}

/// One Return held for one agent terminal, from the press to the moment Goat presses it.
///
/// - At the press (`holds`): only a plain Return in a Claude pane whose turn runs is taken
///   (Claude's own state when known, else herdr's and the transcript's); every other key,
///   and Return at any other moment, goes straight through.
/// - Then the box is read (`verdict`): typed text arms the hold; an empty box, a picker,
///   a slash command or no box at all (a question) gets the Return at once, as before.
/// - Armed (`step`): it waits for the turn to end (Claude idle; without its word, herdr
///   idle or done and the transcript's turn closed), for the user to stop typing (`typingQuiet`) and for all of that to hold
///   for `settle`; then the box is read again (`atSend`): text there is sent, an empty box
///   disarms (the user cleared it), anything else waits on.
public struct TurnWait: Equatable, Sendable {
    /// After the turn ends, how long it must stay ended before Return goes. Claude Code can
    /// go idle for a moment between a turn and a background agent's report; this rides
    /// those out.
    public static let settle: TimeInterval = 1.5
    /// Keys pressed this recently hold the send: whatever is being typed goes with it.
    public static let typingQuiet: TimeInterval = 1.5
    /// A transcript that says "turn open" but hasn't grown for this long is not trusted
    /// over herdr's idle: a turn that ended without its end mark (an API error, a local
    /// command) mustn't hold the Return for good.
    public static let staleTranscript: TimeInterval = 20
    /// A box that can't take the Return yet (a question on screen, a picker open) is read
    /// again after this, or at the next change.
    public static let recheck: TimeInterval = 2

    public enum Phase: Equatable, Sendable {
        /// Just pressed: the box is being read to see whether to hold at all.
        case pressed
        /// Armed, the turn still running (or the user typing).
        case waiting
        /// The turn ended at `since`; reads the box once that has held for `settle`.
        case settling(since: Date)
        /// The box is being read before the send.
        case checking
    }

    public enum Action: Equatable, Sendable {
        case none
        /// Look again then, even if nothing changes.
        case wake(Date)
        /// Read the box now and hand the result to `checked`.
        case check
        /// Claude asks something with the held text still in its box, where Claude 2.1.351
        /// keeps the question from being answered ("Send or clear your message to answer
        /// · ctrl+s to stash"): read the box and, with the text there, stash it (⌃S).
        /// Then `stashDone`.
        case stash
        /// The question is answered: put the stashed text back (⌃S on an empty box), then
        /// `restoreDone`.
        case restore
    }

    public enum Verdict: Equatable, Sendable {
        /// Keep the Return until the turn ends.
        case arm
        /// Give it to Claude now, as a plain Return would have gone.
        case pass
    }

    public enum Decision: Equatable, Sendable {
        /// Press Return now.
        case send
        /// The box was cleared: nothing to send.
        case disarm
        /// Not yet (a question on screen, a picker open): look again later.
        case wait
    }

    public private(set) var phase: Phase = .pressed
    /// The held text is in Claude's stash while a question is answered.
    public private(set) var stashed = false

    public init() {}

    // MARK: The press

    /// Whether a plain Return in a Claude pane is held at all, until the box is read: only
    /// while the turn runs. Working, or at a question (blocked): Claude says it waits a few
    /// seconds before the question is drawn, and a Return then would go to the box. Read,
    /// the box decides (`verdict`): a question on screen has no box, so its Return goes on.
    /// herdr's idle with the transcript's turn open and fresh holds too (herdr shows idle
    /// for a moment between two tool calls); with nothing known it goes through.
    public static func holds(_ signals: TurnWaitSignals, now: Date) -> Bool {
        switch signals.state {
        case .working, .blocked: return true
        case .unknown: return false
        case .idle, .done: return busy(signals, now: now)
        }
    }

    /// A Return pressed again while held: kept while the turn runs, except that a
    /// question gets it once the box is read (`forwards`: no held text in the box, which
    /// `stash` moved aside, so Return answers the question).
    public enum Again: Equatable, Sendable {
        /// Nothing more: the held one sends it all.
        case keep
        /// Read the box: a question drawn there takes the Return, else keep it.
        case forwardIfQuestion
        /// The turn is over: the Return goes as usual, and the hold with it.
        case release
        /// Not known: the Return goes, the hold stays.
        case pass
    }

    public static func again(_ signals: TurnWaitSignals, now: Date) -> Again {
        switch signals.state {
        case .working: return .keep
        case .blocked: return .forwardIfQuestion
        case .unknown: return .pass
        case .idle, .done: return busy(signals, now: now) ? .keep : .release
        }
    }

    /// After `forwardIfQuestion`: whether the box read lets the Return through.
    public static func forwards(_ box: ClaudePromptBox) -> Bool {
        switch box {
        case .absent, .picker, .empty: return true
        case .typed: return false
        }
    }

    /// What the box shows at the press decides between holding and letting it through.
    /// Slash commands are Claude's own (some run at once mid-turn), so they pass.
    public static func verdict(_ box: ClaudePromptBox) -> Verdict {
        guard case .typed(let text) = box, !text.hasPrefix("/") else { return .pass }
        return .arm
    }

    public mutating func armed() { phase = .waiting }

    // MARK: Waiting for the turn

    /// Whether the agent is in a turn.
    public static func busy(_ signals: TurnWaitSignals, now: Date) -> Bool {
        if let claude = signals.claude { return claude == .busy }
        if signals.status == .working { return true }
        if signals.turnOpen == true, let changed = signals.transcriptChanged,
           now.timeIntervalSince(changed) < staleTranscript { return true }
        return false
    }

    /// One look at the agent. Call it whenever a signal changes and when a `wake` is due.
    public mutating func step(_ signals: TurnWaitSignals, now: Date) -> Action {
        switch phase {
        case .pressed, .checking: return .none
        case .waiting, .settling: break
        }
        if signals.state == .blocked {
            // A question: its Return goes through. The held text mustn't block it.
            if stashed { phase = .waiting; return .none }
            phase = .checking
            return .stash
        }
        if stashed {
            phase = .checking
            return .restore
        }
        if Self.busy(signals, now: now) {
            phase = .waiting
            return staleWake(signals)
        }
        if signals.state == .unknown {
            // Nothing known: wait for the next change.
            phase = .waiting
            return .none
        }
        if let key = signals.lastKeystroke, now.timeIntervalSince(key) < Self.typingQuiet {
            phase = .waiting
            return .wake(key.addingTimeInterval(Self.typingQuiet))
        }
        if case .settling(let since) = phase {
            let due = since.addingTimeInterval(Self.settle)
            guard now >= due else { return .wake(due) }
            phase = .checking
            return .check
        }
        phase = .settling(since: now)
        return .wake(now.addingTimeInterval(Self.settle))
    }

    /// What to do with the box read before the send.
    public static func atSend(_ box: ClaudePromptBox) -> Decision {
        switch box {
        case .typed: return .send
        case .empty: return .disarm
        case .absent, .picker: return .wait
        }
    }

    /// The box was read (`atSend` said `wait`), or the send failed: back to waiting.
    public mutating func checked() { phase = .waiting }

    /// After `stash`: whether the text went to Claude's stash (no text, nothing to stash).
    public mutating func stashDone(_ didStash: Bool) {
        stashed = didStash
        phase = .waiting
    }

    /// After `restore`: the text is back, or can't be (the user typed something new in the
    /// box meanwhile, which the hold now carries; the old text stays in Claude's stash).
    /// `false`: not yet (another question on screen).
    public mutating func restoreDone(_ done: Bool) {
        if done { stashed = false }
        phase = .waiting
    }

    /// What to do with the box read for `stash`: stash only typed text.
    public static func stashes(_ box: ClaudePromptBox) -> Bool {
        if case .typed = box { return true }
        return false
    }

    /// What to do with the box read for `restore`.
    public enum Restore: Equatable, Sendable {
        /// The box is empty: ⌃S brings the text back.
        case press
        /// The user typed new text meanwhile: ⌃S would stash that; the hold goes on with it.
        case keepTyped
        /// A question or a list is on screen: later.
        case later
    }

    public static func restore(_ box: ClaudePromptBox) -> Restore {
        switch box {
        case .empty: return .press
        case .typed: return .keepTyped
        case .absent, .picker: return .later
        }
    }

    /// Busy only because the transcript says a turn is open: look again once that can no
    /// longer be trusted, as a turn that ended without its mark never says so.
    private func staleWake(_ signals: TurnWaitSignals) -> Action {
        guard signals.claude == nil, signals.status != .working, signals.turnOpen == true,
              let changed = signals.transcriptChanged else { return .none }
        return .wake(changed.addingTimeInterval(Self.staleTranscript))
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

    public init(url: URL, tail: UInt64 = ClaudeTurnTracker.tail) {
        follower = JSONLFollower(url: url)
        follower.startNearEnd(tail)
    }

    /// The turn's state from the transcript's last `tail` bytes, read now: for a decision
    /// that can't wait for a watcher (a key press).
    public static func peek(url: URL, tail: UInt64 = 64 << 10) -> (open: Bool?, changed: Date?) {
        var tracker = ClaudeTurnTracker(url: url, tail: tail)
        tracker.update()
        return (tracker.open, tracker.changed)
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
