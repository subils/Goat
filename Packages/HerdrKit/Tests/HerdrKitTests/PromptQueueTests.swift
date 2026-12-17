import XCTest
@testable import HerdrKit

final class PromptQueueTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }
    private func signals(_ status: AgentStatus, open: Bool? = nil, changed: TimeInterval? = nil,
                         key: TimeInterval? = nil, draft: Bool = false) -> PromptQueueSignals {
        PromptQueueSignals(status: status, turnOpen: open, transcriptChanged: changed.map(at),
                           lastKeystroke: key.map(at), draft: draft)
    }

    private func queue(_ texts: String...) -> PromptQueue {
        var queue = PromptQueue()
        for text in texts { queue.add(text, now: t0) }
        return queue
    }

    func testBusyThenIdleThenSettleThenSendOnePerTurn() {
        var q = queue("first", "second")
        XCTAssertEqual(q.step(signals(.working), now: at(1)), .none, "nothing goes mid-turn")
        XCTAssertEqual(q.step(signals(.idle), now: at(10)), .wake(at(10 + PromptQueue.settle)))
        XCTAssertEqual(q.step(signals(.idle), now: at(10.5)), .wake(at(10 + PromptQueue.settle)), "still settling")
        guard case .send(let first) = q.step(signals(.idle), now: at(10 + PromptQueue.settle)) else { return XCTFail() }
        XCTAssertEqual(first.text, "first")
        XCTAssertEqual(q.items.map(\.text), ["second"])
        q.sendSucceeded(first)
        // Idle a moment longer before herdr reports the new turn: nothing else goes.
        XCTAssertEqual(q.step(signals(.idle), now: at(12)), .wake(at(10 + PromptQueue.settle + PromptQueue.confirmWithin)))
        XCTAssertEqual(q.step(signals(.working), now: at(12.2)), .none, "taken")
        XCTAssertEqual(q.phase, .watching)
        XCTAssertEqual(q.step(signals(.working), now: at(40)), .none)
        XCTAssertEqual(q.step(signals(.done), now: at(50)), .wake(at(50 + PromptQueue.settle)), "done counts as the end of a turn")
        guard case .send(let second) = q.step(signals(.done), now: at(52)) else { return XCTFail() }
        XCTAssertEqual(second.text, "second")
        XCTAssertTrue(q.items.isEmpty)
    }

    func testAShortIdleBetweenTurnsSendsNothing() {
        var q = queue("later")
        _ = q.step(signals(.working), now: at(0))
        XCTAssertEqual(q.step(signals(.idle), now: at(5)), .wake(at(5 + PromptQueue.settle)))
        // Claude Code picks up its own queued message (or a background report) at once.
        XCTAssertEqual(q.step(signals(.working), now: at(5.4)), .none)
        XCTAssertEqual(q.phase, .watching)
        XCTAssertEqual(q.items.count, 1)
    }

    func testNeedsInputHoldsAndAnsweringReleases() {
        var q = queue("after the question")
        XCTAssertEqual(q.step(signals(.blocked), now: at(1)), .none)
        XCTAssertEqual(q.hold(signals(.blocked), now: at(1)), .needsInput)
        // Settling, then a permission prompt appears: back to watching.
        _ = q.step(signals(.idle), now: at(2))
        XCTAssertEqual(q.step(signals(.blocked), now: at(3)), .none)
        XCTAssertEqual(q.phase, .watching)
        // Answered, the agent works and finishes: now it goes.
        _ = q.step(signals(.working), now: at(4))
        _ = q.step(signals(.idle), now: at(20))
        guard case .send = q.step(signals(.idle), now: at(22)) else { return XCTFail() }
    }

    func testTypingInTheTerminalHolds() {
        var q = queue("mine")
        _ = q.step(signals(.working), now: at(0))
        // Keys a second ago: wait until three seconds of quiet.
        XCTAssertEqual(q.step(signals(.idle, key: 9), now: at(10)), .wake(at(9 + PromptQueue.typingQuiet)))
        XCTAssertEqual(q.hold(signals(.idle, key: 9), now: at(10)), .typing)
        XCTAssertEqual(q.step(signals(.idle, key: 9), now: at(12)), .wake(at(12 + PromptQueue.settle)))
        // A draft left in Claude's input box holds for as long as it's there.
        var drafted = queue("mine")
        XCTAssertEqual(drafted.step(signals(.idle, key: -60, draft: true), now: at(10)), .none)
        XCTAssertEqual(drafted.hold(signals(.idle, key: -60, draft: true), now: at(10)), .typing)
        // Typing while settling stops it.
        var settling = queue("mine")
        _ = settling.step(signals(.idle), now: at(0))
        XCTAssertEqual(settling.step(signals(.idle, key: 1), now: at(1)), .wake(at(1 + PromptQueue.typingQuiet)))
        XCTAssertEqual(settling.phase, .watching)
    }

    func testPausedAndUnknownHold() {
        var q = queue("x")
        q.paused = true
        XCTAssertEqual(q.step(signals(.idle), now: at(0)), .none)
        XCTAssertEqual(q.hold(signals(.idle), now: at(0)), .paused)
        q.resume()
        XCTAssertEqual(q.hold(signals(.unknown), now: at(0)), .unknown)
        XCTAssertEqual(q.step(signals(.unknown), now: at(0)), .none)
    }

    func testTranscriptKeepsAQuickIdleFromCountingUntilItGoesStale() {
        var q = queue("x")
        // herdr says idle but the transcript shows the turn still running and growing.
        XCTAssertTrue(PromptQueue.busy(signals(.idle, open: true, changed: 9), now: at(10)))
        XCTAssertEqual(q.step(signals(.idle, open: true, changed: 9), now: at(10)), .wake(at(9 + PromptQueue.staleTranscript)),
                       "and looks again when that stops being trusted")
        // The turn's end mark lands: it may go.
        XCTAssertEqual(q.step(signals(.idle, open: false, changed: 11), now: at(11)), .wake(at(11 + PromptQueue.settle)))
        // A turn that never wrote its end mark doesn't hold forever.
        XCTAssertFalse(PromptQueue.busy(signals(.idle, open: true, changed: 0), now: at(PromptQueue.staleTranscript + 1)))
    }

    func testAnUnconfirmedSendComesBackPausedAndNothingIsLost() {
        var q = queue("one", "two")
        _ = q.step(signals(.idle), now: at(0))
        guard case .send = q.step(signals(.idle), now: at(2)) else { return XCTFail() }
        XCTAssertEqual(q.step(signals(.idle), now: at(2 + PromptQueue.confirmWithin)), .none)
        XCTAssertEqual(q.items.map(\.text), ["one", "two"])
        XCTAssertTrue(q.paused)
        // A transcript that grows after the send confirms it, even if herdr never says working.
        var quick = queue("fast")
        _ = quick.step(signals(.idle, open: false, changed: -5), now: at(0))
        guard case .send(let fast) = quick.step(signals(.idle, open: false, changed: -5), now: at(2)) else { return XCTFail() }
        quick.sendSucceeded(fast)
        XCTAssertEqual(quick.step(signals(.done, open: false, changed: 4), now: at(6)), .none)
        XCTAssertTrue(quick.isEmpty)
        XCTAssertFalse(quick.paused)
    }

    func testFailedSendReturnsToTheFront() {
        var q = queue("a", "b")
        _ = q.step(signals(.idle), now: at(0))
        guard case .send(let a) = q.step(signals(.idle), now: at(2)) else { return XCTFail() }
        q.sendFailed(a, blocked: true)
        XCTAssertEqual(q.items.map(\.text), ["a", "b"])
        XCTAssertFalse(q.paused, "a question on screen holds it anyway")
        _ = q.step(signals(.idle), now: at(3))
        guard case .send(let again) = q.step(signals(.idle), now: at(5)) else { return XCTFail() }
        q.sendFailed(again, blocked: false)
        XCTAssertTrue(q.paused)
    }

    // Regression: herdr's blocked event arrived before the `agent_blocked` answer, the
    // blocked status counted as "taken", and the failure then found nothing to put back.
    func testABlockedStatusBeforeTheAnswerNeverLosesThePrompt() {
        var q = queue("keep me", "after")
        _ = q.step(signals(.idle), now: at(0))
        guard case .send(let sent) = q.step(signals(.idle), now: at(2)) else { return XCTFail() }
        XCTAssertEqual(q.step(signals(.blocked), now: at(2.1)), .wake(at(2 + PromptQueue.confirmWithin)),
                       "not taken before herdr answered")
        XCTAssertEqual(q.step(signals(.idle, open: false, changed: 2.2), now: at(2.3)), .wake(at(2 + PromptQueue.confirmWithin)),
                       "nor by the transcript growing")
        q.sendFailed(sent, blocked: true)
        XCTAssertEqual(q.items.map(\.text), ["keep me", "after"])
        // Even if the phase had moved on (put back after confirmWithin), it is there once.
        var late = queue("slow")
        _ = late.step(signals(.idle), now: at(0))
        guard case .send(let slow) = late.step(signals(.idle), now: at(2)) else { return XCTFail() }
        _ = late.step(signals(.idle), now: at(2 + PromptQueue.confirmWithin))
        late.sendFailed(slow, blocked: false)
        XCTAssertEqual(late.items.map(\.text), ["slow"])
        // And an answer that comes after it was put back takes it out again: it went in.
        var through = queue("went in")
        _ = through.step(signals(.idle), now: at(0))
        guard case .send(let went) = through.step(signals(.idle), now: at(2)) else { return XCTFail() }
        _ = through.step(signals(.idle), now: at(2 + PromptQueue.confirmWithin))
        through.sendSucceeded(went)
        XCTAssertTrue(through.items.isEmpty)
    }

    // Regression: busy only because a fresh transcript said "turn open", the queue asked
    // for no wake-up, and a turn that ended without its mark stalled it for good.
    func testATurnWithoutItsEndMarkWakesTheQueueWhenTheTranscriptGoesStale() {
        var q = queue("next")
        let stale = at(5 + PromptQueue.staleTranscript)
        XCTAssertEqual(q.step(signals(.idle, open: true, changed: 5), now: at(6)), .wake(stale))
        XCTAssertEqual(q.step(signals(.idle), now: at(7)), .wake(at(7 + PromptQueue.settle)))
        XCTAssertEqual(q.step(signals(.idle, open: true, changed: 5), now: at(8)), .wake(stale), "settling, then busy again")
        XCTAssertEqual(q.step(signals(.idle, open: true, changed: 5), now: stale), .wake(stale.addingTimeInterval(PromptQueue.settle)))
        XCTAssertEqual(q.step(signals(.working), now: at(9)), .none, "herdr's working needs no wake: its end is an event")
    }

    // Regression: a row being edited when the turn ended went out with its old text.
    func testEditingARowHoldsTheQueue() {
        var q = queue("draft")
        q.editing = true
        XCTAssertEqual(q.hold(signals(.idle), now: at(0)), .editing)
        XCTAssertEqual(q.step(signals(.idle), now: at(0)), .none)
        XCTAssertEqual(q.step(signals(.idle), now: at(5)), .none)
        q.editing = false
        q.edit(q.items[0].id, text: "draft, edited")
        _ = q.step(signals(.idle), now: at(6))
        guard case .send(let sent) = q.step(signals(.idle), now: at(8)) else { return XCTFail() }
        XCTAssertEqual(sent.text, "draft, edited")
    }

    func testRestoredQueueWaitsForARealTurnEnd() throws {
        var q = queue("from yesterday")
        let data = try JSONEncoder().encode(q.stored)
        var restored = try JSONDecoder().decode(PromptQueue.self, from: data)
        XCTAssertTrue(restored.waitsForTurn)
        // Goat starts with the agent idle: it doesn't fire on its own.
        XCTAssertEqual(restored.step(signals(.idle), now: at(0)), .none)
        XCTAssertEqual(restored.hold(signals(.idle), now: at(0)), .paused)
        // A turn runs and ends: then it goes.
        _ = restored.step(signals(.working), now: at(1))
        _ = restored.step(signals(.idle), now: at(9))
        guard case .send = restored.step(signals(.idle), now: at(11)) else { return XCTFail() }
        // The one in flight is kept in front when stored.
        XCTAssertEqual(restored.stored.items.first?.text, "from yesterday")
        _ = q
    }

    func testEditing() {
        var q = queue("a", "b", "c")
        q.move(q.items[2].id, to: 0)
        XCTAssertEqual(q.items.map(\.text), ["c", "a", "b"])
        q.edit(q.items[1].id, text: "  A  ")
        XCTAssertEqual(q.items[1].text, "A")
        q.edit(q.items[1].id, text: " ")
        XCTAssertEqual(q.items.map(\.text), ["c", "b"], "emptied is removed")
        q.remove(q.items[0].id)
        XCTAssertEqual(q.items.map(\.text), ["b"])
        q.add("   ")
        XCTAssertEqual(q.items.count, 1, "blank isn't queued")
    }

    // MARK: Turn tracker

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

    // Regression: a pane moved to another space (new pane id) or a Claude session
    // replaced by /clear left its queue under a key no agent had: invisible prompts.
    func testQueuesFollowTheirAgentAcrossMovesAndNewSessions() {
        var queues = ["pane:D:w1:p1": queue("old spelling"), "claude:s1": queue("before clear"),
                      "term:D:t9": queue("gone")]
        var homes: [String: String] = [:]
        // First seen: the Claude agent in terminal t2 under session s1.
        _ = PromptQueueRouting.reconcile(&queues, homes: &homes, agents: [
            PromptQueueRouting.Agent(key: "claude:s1", terminal: "D-t2"),
        ])
        XCTAssertEqual(homes["claude:s1"], "D-t2")
        // Now the other agent shows its terminal key, and /clear gave t2 session s2.
        let moves = PromptQueueRouting.reconcile(&queues, homes: &homes, agents: [
            PromptQueueRouting.Agent(key: "term:D:t1", terminal: "D-t1", formerKeys: ["pane:D:w1:p1"]),
            PromptQueueRouting.Agent(key: "claude:s2", terminal: "D-t2"),
        ])
        XCTAssertEqual(Set(moves.map(\.to)), ["term:D:t1", "claude:s2"])
        XCTAssertEqual(queues["term:D:t1"]?.items.map(\.text), ["old spelling"])
        XCTAssertEqual(queues["term:D:t1"]?.paused, false)
        XCTAssertEqual(queues["claude:s2"]?.items.map(\.text), ["before clear"])
        XCTAssertEqual(queues["claude:s2"]?.paused, true, "a new session waits for the user")
        XCTAssertNil(queues["claude:s1"])
        XCTAssertEqual(queues["term:D:t9"]?.items.map(\.text), ["gone"], "kept until its agent comes back")
        // Into a queue that already exists: appended, nothing lost.
        var merged = ["claude:a": queue("one"), "claude:b": queue("two")]
        var mergedHomes = ["claude:a": "D-t5"]
        _ = PromptQueueRouting.reconcile(&merged, homes: &mergedHomes, agents: [PromptQueueRouting.Agent(key: "claude:b", terminal: "D-t5")])
        XCTAssertEqual(merged["claude:b"]?.items.map(\.text), ["two", "one"])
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
