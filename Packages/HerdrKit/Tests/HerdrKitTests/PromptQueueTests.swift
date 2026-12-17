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
        XCTAssertEqual(q.step(signals(.idle, open: true, changed: 9), now: at(10)), .none)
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
        guard case .send = quick.step(signals(.idle, open: false, changed: -5), now: at(2)) else { return XCTFail() }
        XCTAssertEqual(quick.step(signals(.done, open: false, changed: 4), now: at(6)), .none)
        XCTAssertTrue(quick.isEmpty)
        XCTAssertFalse(quick.paused)
    }

    func testFailedSendReturnsToTheFront() {
        var q = queue("a", "b")
        _ = q.step(signals(.idle), now: at(0))
        _ = q.step(signals(.idle), now: at(2))
        q.sendFailed(blocked: true)
        XCTAssertEqual(q.items.map(\.text), ["a", "b"])
        XCTAssertFalse(q.paused, "a question on screen holds it anyway")
        _ = q.step(signals(.idle), now: at(3))
        _ = q.step(signals(.idle), now: at(5))
        q.sendFailed(blocked: false)
        XCTAssertTrue(q.paused)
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
