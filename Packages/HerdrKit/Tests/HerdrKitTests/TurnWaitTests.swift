import XCTest
@testable import HerdrKit

final class TurnWaitTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }
    private func signals(_ status: AgentStatus, claude: ClaudeState? = nil, open: Bool? = nil,
                         key: TimeInterval? = nil) -> TurnWaitSignals {
        TurnWaitSignals(status: status, claude: claude, turnOpen: open, lastKeystroke: key.map(at))
    }
    /// All three sources agree that a turn runs.
    private func turn(_ status: AgentStatus = .working, claude: ClaudeState = .busy, key: TimeInterval? = nil) -> TurnWaitSignals {
        signals(status, claude: claude, open: true, key: key)
    }

    // MARK: Screens, as herdr's pane.read gives them with colours kept (shortened rules)

    private static let esc = "\u{1B}"
    private static func grey(_ text: String) -> String { "\(esc)[0m\(esc)[38;2;136;136;136m\(text)\(esc)[0m" }
    private static let rule = grey(String(repeating: "─", count: 60))
    private static let labelled = grey(String(repeating: "─", count: 54) + " TW ─")
    private static let cursor = "\(esc)[0m\(esc)[7m \(esc)[0m"
    private static let footer = "  \(esc)[0m\(esc)[38;2;175;135;255m⏵⏵ accept edits on\(esc)[0m\(esc)[38;2;168;168;168m (shift+tab to cycle)\(esc)[0m"
    private static func box(_ lines: [String], above: [String] = [], below: [String] = [footer]) -> String {
        var rows = ["❯ Earlier prompt, quoted in the transcript", "", "⏺ Bash(sleep 4)", "  ⎿  Running…", ""]
        rows += above
        rows.append(labelled)
        for (index, line) in lines.enumerated() { rows.append(index == 0 ? "❯\u{00A0}" + line : "  " + line) }
        rows.append(rule)
        rows += below
        return rows.map { $0 + "\r" }.joined(separator: "\n")
    }

    func testReadsTypedTextAndAnEmptyBox() {
        XCTAssertEqual(ClaudePromptBox.read(Self.box(["hello draft" + Self.cursor])), .typed("hello draft"))
        XCTAssertEqual(ClaudePromptBox.read(Self.box([Self.cursor])), .empty)
        XCTAssertEqual(ClaudePromptBox.read(Self.box([""])), .empty)
        // Several lines (⇧⏎), a paste's placeholder, a mention-free address.
        XCTAssertEqual(ClaudePromptBox.read(Self.box(["first line", "second line" + Self.cursor])), .typed("first line\nsecond line"))
        XCTAssertEqual(ClaudePromptBox.read(Self.box(["[Pasted text #1 +29 lines] and more" + Self.cursor])),
                       .typed("[Pasted text #1 +29 lines] and more"))
        let hint = String(repeating: " ", count: 60) + Self.grey("ctrl+y to paste deleted text")
        XCTAssertEqual(ClaudePromptBox.read(Self.box(["write to x@example.com" + Self.cursor], above: [hint])),
                       .typed("write to x@example.com"))
    }

    func testAGreySuggestionIsNoText() {
        let suggestion = "\(Self.cursor)\(Self.esc)[2mrun the tests\(Self.esc)[22m"
        XCTAssertEqual(ClaudePromptBox.read(Self.box([suggestion])), .empty)
        XCTAssertEqual(ClaudePromptBox.read(Self.box([Self.grey("Try \"fix lint errors\"")])), .empty)
        // Coloured, not grey (bash mode's pink): typed.
        XCTAssertEqual(ClaudePromptBox.read(Self.box(["\(Self.esc)[38;2;253;93;177m! ls\(Self.esc)[0m"])), .typed("! ls"))
    }

    // Screens taken from Claude Code 2.1.351 with the user's plugins and prompt suggestions
    // on (17/12/2026): the suggestion is faint (SGR 2) after the prompt; mid-turn the
    // prompt mark itself is grey and the typed text plain.
    func testTheUsersScreens() {
        let rows = { (line: String) in
            ["⏺ Done.", "", Self.labelled, line, Self.rule, Self.footer].map { $0 + "\r" }.joined(separator: "\n")
        }
        XCTAssertEqual(ClaudePromptBox.read(rows("❯\u{00A0}\(Self.esc)[0m\(Self.esc)[2mTry \"fix typecheck errors\"\(Self.esc)[0m")), .empty)
        XCTAssertEqual(ClaudePromptBox.read(rows("\(Self.esc)[0m\(Self.esc)[38;2;168;168;168m❯\u{00A0}\(Self.esc)[0mmid draft words")),
                       .typed("mid draft words"))
        XCTAssertEqual(ClaudePromptBox.read(rows("❯\u{00A0}hello draft")), .typed("hello draft"))
    }

    func testPickersOverOrUnderTheBox() {
        // Inline view: the list replaces the footer under the box.
        let slashBelow = ["    /update-config                Change settings", "    /add-dir                      Add a working directory"]
        XCTAssertEqual(ClaudePromptBox.read(Self.box(["/" + Self.cursor], below: slashBelow)), .picker)
        let filesBelow = ["  ❯ ./f1.txt", "    ./f2.txt"]
        XCTAssertEqual(ClaudePromptBox.read(Self.box(["read @./f" + Self.cursor], below: filesBelow)), .picker)
        // Fullscreen view: the list sits over the box.
        let slashAbove = ["  \(Self.esc)[0m\(Self.esc)[38;2;177;185;249m❯ /compact      Free up context\(Self.esc)[0m",
                          "  " + Self.grey("  /autocompact   Set how full the context gets")]
        XCTAssertEqual(ClaudePromptBox.read(Self.box(["/comp" + Self.cursor], above: slashAbove)), .picker)
        let mentions = ["  " + Self.grey("  @fm16dec   message session"), "  " + Self.grey("  @f16dec    message session")]
        XCTAssertEqual(ClaudePromptBox.read(Self.box(["read @f" + Self.cursor], above: mentions)), .picker)
        // No list for plain text, whatever sits near the box.
        XCTAssertEqual(ClaudePromptBox.read(Self.box(["plain" + Self.cursor], below: ["    indented footer?"])), .typed("plain"))
    }

    func testAQuestionOrPermissionPromptHasNoBox() {
        let dialog = [Self.rule, " Bash command", " python3 -c 'print(1)'", "", " Do you want to proceed?", " ❯ 1. Yes", "   2. No", "", " esc to cancel"]
            .map { $0 + "\r" }.joined(separator: "\n")
        XCTAssertEqual(ClaudePromptBox.read(dialog), .absent)
        XCTAssertEqual(ClaudePromptBox.read("proj % claude\n"), .absent)
        XCTAssertEqual(ClaudePromptBox.read(""), .absent)
    }

    // MARK: The press

    func testOnlyASureTurnHoldsReturn() {
        XCTAssertTrue(TurnWait.holds(turn()))
        XCTAssertTrue(TurnWait.holds(turn(.blocked, claude: .waiting)), "held until the box shows the question is drawn")
        XCTAssertTrue(TurnWait.holds(turn(.working, claude: .waiting)), "Claude says waiting before herdr does")
        XCTAssertEqual(TurnWait.verdict(.typed("also check the docs")), .arm)
        XCTAssertEqual(TurnWait.verdict(.typed("/compact")), .pass, "slash commands are Claude's own")
        XCTAssertEqual(TurnWait.verdict(.empty), .pass)
        XCTAssertEqual(TurnWait.verdict(.picker), .pass, "Return picks from the list")
        XCTAssertEqual(TurnWait.verdict(.absent), .pass, "a question is answered with Return; a failed read too")
    }

    // Regression (build 672, 17/12/2026): the user's main session runs background agents
    // for most of the day. After each turn Claude shows "Waiting for 1 background agent to
    // finish", its process file stays busy and herdr says working, yet Claude takes a new
    // prompt at once. Goat held Return there until every agent finished: "no puede enviar
    // con Enter". Only Claude's state, the transcript and herdr together hold it now.
    func testAnyDoubtLetsReturnThrough() {
        XCTAssertFalse(TurnWait.holds(signals(.working, claude: .busy, open: false)), "background agent after the turn")
        XCTAssertFalse(TurnWait.holds(signals(.working, claude: .busy)), "no transcript")
        XCTAssertFalse(TurnWait.holds(signals(.working, open: true)), "no process file, or a state like \"shell\"")
        XCTAssertFalse(TurnWait.holds(signals(.working)), "nothing known")
        XCTAssertFalse(TurnWait.holds(signals(.working, claude: .idle, open: true)), "Claude idle")
        for status in [AgentStatus.idle, .done, .unknown] {
            XCTAssertFalse(TurnWait.holds(turn(status)), "herdr \(status)")
        }
        XCTAssertFalse(TurnWait.inTurn(signals(.working, claude: .busy, open: false)))
        XCTAssertTrue(TurnWait.inTurn(signals(.idle, claude: .busy, open: true)), "herdr's flicker doesn't end a held turn")
    }

    func testFindsTheLiveProcessFileOfASession() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sessions-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        func write(_ pid: Int32, _ session: String, _ started: Double, _ status: String) throws {
            let json = #"{"pid":\#(pid),"sessionId":"\#(session)","startedAt":\#(started),"status":"\#(status)","kind":"interactive"}"#
            try json.write(to: folder.appendingPathComponent("\(pid).json"), atomically: true, encoding: .utf8)
        }
        try write(10, "s1", 1, "idle")
        try write(11, "s1", 2, "busy")
        try write(12, "s2", 3, "waiting")
        try write(13, "s1", 4, "busy") // dead
        try write(14, "s4", 5, "shell") // a background command running
        let alive: (Int32) -> Bool = { $0 != 13 }
        let file = try XCTUnwrap(ClaudeState.file(of: "s1", in: folder, isAlive: alive))
        XCTAssertEqual(file.lastPathComponent, "11.json", "the newest live one")
        XCTAssertEqual(ClaudeState.read(file), .busy)
        XCTAssertEqual(ClaudeState.file(of: "s2", in: folder, isAlive: alive).flatMap(ClaudeState.read), .waiting)
        XCTAssertNil(ClaudeState.file(of: "s3", in: folder, isAlive: alive))
        XCTAssertNil(ClaudeState.file(of: "s4", in: folder, isAlive: alive).flatMap(ClaudeState.read), "unknown word: unknown")
    }

    // Regression: Claude says "waiting" seconds before its permission prompt is drawn; a
    // Return let through then went to the box and into the running turn.
    func testAReturnAgainIsKeptWhileSureElseLetThrough() {
        XCTAssertEqual(TurnWait.again(turn()), .keep)
        XCTAssertEqual(TurnWait.again(turn(.working, claude: .waiting)), .forwardIfQuestion)
        XCTAssertEqual(TurnWait.again(turn(.blocked, claude: .waiting)), .forwardIfQuestion)
        XCTAssertEqual(TurnWait.again(signals(.working, claude: .busy, open: false)), .release, "turn over")
        XCTAssertEqual(TurnWait.again(turn(.done)), .release)
        XCTAssertEqual(TurnWait.again(turn(.idle)), .release, "either source idle")
        XCTAssertEqual(TurnWait.again(signals(.working, claude: .idle, open: true)), .release)
        XCTAssertEqual(TurnWait.again(signals(.unknown)), .release, "unknown")
        XCTAssertTrue(TurnWait.forwards(.absent), "the question replaced the box")
        XCTAssertTrue(TurnWait.forwards(.picker))
        XCTAssertFalse(TurnWait.forwards(.typed("draft")), "the draft blocks the question: Return would send it")
        XCTAssertTrue(TurnWait.forwards(.empty), "stashed: the question takes it")
    }

    // MARK: Waiting for the turn

    private func armed() -> TurnWait {
        var wait = TurnWait()
        XCTAssertEqual(wait.step(turn(), now: t0), .none, "nothing before the box is read")
        wait.armed()
        return wait
    }

    func testWaitsForTheTurnThenSettlesThenChecks() {
        var wait = armed()
        XCTAssertEqual(wait.step(turn(), now: at(1)), .none)
        XCTAssertEqual(wait.step(signals(.done, claude: .idle, open: false), now: at(10)), .wake(at(11.5)))
        XCTAssertEqual(wait.step(signals(.done, claude: .idle, open: false), now: at(11)), .wake(at(11.5)))
        XCTAssertEqual(wait.step(signals(.done, claude: .idle, open: false), now: at(11.5)), .check)
        XCTAssertEqual(wait.phase, .checking)
        XCTAssertEqual(wait.step(signals(.idle), now: at(12)), .none, "one check at a time")
        XCTAssertEqual(TurnWait.atSend(.typed("go")), .send)
        XCTAssertEqual(TurnWait.atSend(.empty), .disarm, "cleared: nothing to send")
        XCTAssertEqual(TurnWait.atSend(.absent), .wait)
        XCTAssertEqual(TurnWait.atSend(.picker), .wait)
        wait.checked()
        XCTAssertEqual(wait.phase, .waiting)
    }

    // The background-agent case once held: the turn closed in the transcript is the end,
    // whatever the process file and herdr say.
    func testAClosedTurnSendsEvenWithBackgroundAgentsBusy() {
        var wait = armed()
        XCTAssertEqual(wait.step(signals(.working, claude: .busy, open: false), now: at(5)), .wake(at(6.5)))
        XCTAssertEqual(wait.step(signals(.working, claude: .busy, open: false), now: at(6.5)), .check)
        // Signals lost (process file gone, transcript unreadable): no reason left to hold.
        var lost = armed()
        XCTAssertEqual(lost.step(signals(.unknown), now: at(5)), .wake(at(6.5)))
    }

    func testAShortIdleBetweenStepsSendsNothing() {
        var wait = armed()
        // herdr flickers idle between tool calls; Claude and the transcript still say turn.
        XCTAssertEqual(wait.step(turn(.idle), now: at(5)), .none)
        XCTAssertEqual(wait.step(signals(.working, claude: .idle, open: true), now: at(6)), .wake(at(7.5)))
        XCTAssertEqual(wait.step(turn(), now: at(7)), .none)
        XCTAssertEqual(wait.phase, .waiting)
        XCTAssertEqual(wait.step(signals(.idle, claude: .idle, open: false), now: at(9)), .wake(at(10.5)), "the settle starts over")
    }

    func testNoBoxAfterTheTurnGivesUp() {
        var wait = armed()
        XCTAssertFalse(wait.boxNotReady(now: at(20)))
        XCTAssertEqual(wait.phase, .waiting)
        XCTAssertFalse(wait.boxNotReady(now: at(29)))
        XCTAssertTrue(wait.boxNotReady(now: at(30)), "after boxPatience the hold goes; the text stays in the box")
    }

    // Claude 2.1.351 draws a question over a non-empty box and won't take an answer
    // ("Send or clear your message to answer · ctrl+s to stash"): the held text is
    // stashed for the question and put back once it is answered.
    func testAQuestionStashesTheTextAndPutsItBack() {
        var wait = armed()
        XCTAssertEqual(wait.step(turn(.working, claude: .waiting), now: at(3)), .stash)
        XCTAssertEqual(wait.phase, .checking)
        XCTAssertEqual(wait.step(turn(.working, claude: .waiting), now: at(3.1)), .none, "one at a time")
        XCTAssertTrue(TurnWait.stashes(.typed("draft")))
        XCTAssertFalse(TurnWait.stashes(.empty))
        XCTAssertFalse(TurnWait.stashes(.absent))
        wait.stashDone(true)
        XCTAssertTrue(wait.stashed)
        XCTAssertEqual(wait.step(turn(.blocked, claude: .waiting), now: at(4)), .none, "stashed: wait for the answer")
        XCTAssertEqual(wait.step(turn(), now: at(9)), .restore)
        XCTAssertEqual(TurnWait.restore(.empty), .press)
        XCTAssertEqual(TurnWait.restore(.typed("new")), .keepTyped)
        XCTAssertEqual(TurnWait.restore(.absent), .later)
        wait.restoreDone(false)
        XCTAssertEqual(wait.step(turn(), now: at(10)), .restore, "again until it's back")
        wait.restoreDone(true)
        XCTAssertFalse(wait.stashed)
        XCTAssertEqual(wait.step(turn(), now: at(11)), .none)
        XCTAssertEqual(wait.step(signals(.idle, claude: .idle, open: false), now: at(20)), .wake(at(21.5)))
        // Nothing to stash (the box was already empty): the hold waits for the answer.
        var empty = armed()
        XCTAssertEqual(empty.step(turn(.blocked, claude: .waiting), now: at(3)), .stash)
        empty.stashDone(false)
        XCTAssertEqual(empty.step(turn(.blocked, claude: .waiting), now: at(4)), .stash, "looked at again at each change")
    }

    func testTypingDelaysTheSend() {
        let over = { (key: TimeInterval) in self.signals(.idle, claude: .idle, open: false, key: key) }
        var wait = armed()
        XCTAssertEqual(wait.step(over(9.5), now: at(10)), .wake(at(11)))
        XCTAssertEqual(wait.phase, .waiting)
        XCTAssertEqual(wait.step(over(9.5), now: at(11)), .wake(at(12.5)))
        XCTAssertEqual(wait.step(over(12), now: at(12.5)), .wake(at(13.5)), "typing again holds again")
        XCTAssertEqual(wait.step(over(12), now: at(13.5)), .wake(at(15)))
        XCTAssertEqual(wait.step(over(12), now: at(15)), .check)
    }

    private func transcript(_ lines: [String]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("turn-\(UUID().uuidString).jsonl")
        try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func append(_ url: URL, _ line: String) throws {
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data((line + "\n").utf8))
        try handle.close()
    }

    func testTurnTrackerFollowsPromptsEndsAndInterruptions() throws {
        let prompt = #"{"type":"user","message":{"role":"user","content":"Add a toggle"},"uuid":"1"}"#
        let reply = #"{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"Sure"}]},"uuid":"2"}"#
        let end = #"{"type":"system","subtype":"turn_duration","durationMs":1200,"uuid":"3"}"#
        let url = try transcript([prompt, reply])
        var tracker = ClaudeTurnTracker(url: url)
        tracker.update()
        XCTAssertEqual(tracker.open, true)
        try append(url, end)
        XCTAssertTrue(tracker.update())
        XCTAssertEqual(tracker.open, false)
        // Tool results, meta records and local commands say nothing.
        try append(url, #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"x","content":"ok"}]}}"#)
        try append(url, #"{"type":"user","isMeta":true,"message":{"content":"<system-reminder>"}}"#)
        try append(url, #"{"type":"user","message":{"content":"<command-name>/model</command-name>"}}"#)
        try append(url, #"{"type":"user","isSidechain":true,"message":{"content":"sub prompt"}}"#)
        tracker.update()
        XCTAssertEqual(tracker.open, false)
        try append(url, prompt)
        tracker.update()
        XCTAssertEqual(tracker.open, true)
        try append(url, #"{"type":"user","message":{"content":[{"type":"text","text":"[Request interrupted by user]"}]}}"#)
        tracker.update()
        XCTAssertEqual(tracker.open, false, "an interrupted turn writes no turn_duration")
        XCTAssertNotNil(tracker.changed)
    }

    func testPeekReadsTheTurnAtOnce() throws {
        let prompt = #"{"type":"user","message":{"role":"user","content":"Go"},"uuid":"1"}"#
        let url = try transcript([prompt])
        XCTAssertEqual(ClaudeTurnTracker.peek(url: url).open, true)
        try append(url, #"{"type":"system","subtype":"turn_duration","durationMs":5}"#)
        XCTAssertEqual(ClaudeTurnTracker.peek(url: url).open, false)
        XCTAssertNotNil(ClaudeTurnTracker.peek(url: url).changed)
    }

    func testTurnTrackerReadsOnlyTheTail() throws {
        let filler = #"{"type":"assistant","message":{"content":[{"type":"text","text":"\#(String(repeating: "x", count: 4000))"}]}}"#
        var lines = Array(repeating: filler, count: 400) // ~1.6 MB
        lines.append(#"{"type":"system","subtype":"turn_duration","durationMs":5}"#)
        let url = try transcript(lines)
        var tracker = ClaudeTurnTracker(url: url)
        let start = Date()
        tracker.update()
        XCTAssertEqual(tracker.open, false)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
    }
}
