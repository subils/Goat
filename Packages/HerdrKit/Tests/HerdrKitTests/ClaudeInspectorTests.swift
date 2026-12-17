import Foundation
import XCTest
@testable import HerdrKit

/// Every transcript here is written by the test, in the shapes Claude Code 2.1 uses:
/// one record per content block, API request logs that repeat the conversation,
/// `toolUseResult` beside a tool result.
final class ClaudeInspectorTests: XCTestCase {
    private var root: URL!
    private let session = "11111111-2222-4333-8444-555555555555"

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("goat-inspector-\(UUID().uuidString)", isDirectory: true)
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("sessions"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private var project: URL { root.appendingPathComponent("projects/-Users-me-work") }
    private var transcript: URL { project.appendingPathComponent(session + ".jsonl") }
    private var subagents: URL { project.appendingPathComponent(session).appendingPathComponent("subagents") }
    private var tasks: URL { root.appendingPathComponent("tasks").appendingPathComponent(session) }

    // MARK: Writing fixtures

    private func json(_ object: Any) -> String {
        String(data: try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]), encoding: .utf8)!
    }

    private func append(_ url: URL, _ records: [Any]) throws {
        let text = records.map(json).joined(separator: "\n") + "\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(text.utf8))
            try handle.close()
        } else {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
    }

    private func time(_ seconds: Int) -> String {
        let style = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        return Date(timeIntervalSince1970: 1_800_000_000 + Double(seconds)).formatted(style)
    }

    private func user(_ text: String, at second: Int, sidechain: Bool = false) -> [String: Any] {
        ["type": "user", "uuid": UUID().uuidString, "isSidechain": sidechain, "timestamp": time(second),
         "message": ["role": "user", "content": text]]
    }

    private func assistant(_ block: [String: Any], message: String, at second: Int, tokens: Int = 100) -> [String: Any] {
        ["type": "assistant", "uuid": UUID().uuidString, "timestamp": time(second),
         "message": ["id": message, "role": "assistant", "content": [block],
                     "usage": ["input_tokens": 2, "cache_read_input_tokens": tokens - 12, "cache_creation_input_tokens": 0, "output_tokens": 10]]]
    }

    private func toolUse(_ id: String, _ name: String, _ input: [String: Any]) -> [String: Any] {
        ["type": "tool_use", "id": id, "name": name, "input": input]
    }

    private func result(_ id: String, at second: Int, error: Bool = false, extra: [String: Any]? = nil, text: String = "ok") -> [String: Any] {
        var record: [String: Any] = ["type": "user", "uuid": UUID().uuidString, "timestamp": time(second),
                                     "message": ["role": "user", "content": [["type": "tool_result", "tool_use_id": id, "is_error": error, "content": text]]]]
        if let extra { record["toolUseResult"] = extra }
        return record
    }

    /// What Claude Code logs per API call; it repeats earlier blocks and must be ignored.
    private func requestLog(repeating block: [String: Any]) -> [String: Any] {
        ["type": "api-request-blob", "message": ["content": [block]]]
    }

    private func writeTask(_ id: String, _ subject: String, _ status: String, blockedBy: [String] = [], activeForm: String? = nil) throws {
        try FileManager.default.createDirectory(at: tasks, withIntermediateDirectories: true)
        var object: [String: Any] = ["id": id, "subject": subject, "description": subject, "status": status, "blocks": [], "blockedBy": blockedBy]
        if let activeForm { object["activeForm"] = activeForm }
        try Data(json(object).utf8).write(to: tasks.appendingPathComponent("\(id).json"))
    }

    private func writeMeta(_ id: String, _ description: String, finished: Bool = false, depth: Int = 1) throws {
        try FileManager.default.createDirectory(at: subagents, withIntermediateDirectories: true)
        var object: [String: Any] = ["agentType": "general-purpose", "description": description, "spawnDepth": depth]
        if finished { object["finished"] = true }
        try Data(json(object).utf8).write(to: subagents.appendingPathComponent("agent-\(id).meta.json"))
    }

    private func writeProcess(pid: Int32, startedAt second: Int, status: String) throws {
        let object: [String: Any] = ["pid": Int(pid), "sessionId": session, "cwd": "/Users/me/work",
                                     "startedAt": (1_800_000_000 + Double(second)) * 1000, "status": status]
        try Data(json(object).utf8).write(to: root.appendingPathComponent("sessions/\(pid).json"))
    }

    private func inspector(alive: Set<Int32> = [4242]) -> ClaudeSessionInspector {
        ClaudeSessionInspector(sessionID: session, claude: root, isAlive: { alive.contains($0) })
    }

    // MARK: Task list

    func testTaskFolderFollowsAListThatChanges() throws {
        try append(transcript, [user("Plan it", at: 0)])
        var inspector = inspector()
        XCTAssertEqual(inspector.refresh().tasks, .empty)

        try writeTask("1", "Read the code", "pending")
        try writeTask("2", "Write the panel", "pending", blockedBy: ["1"])
        var list = inspector.refresh(changed: [tasks.appendingPathComponent("1.json").path]).tasks
        XCTAssertEqual(list.source, .taskFolder)
        XCTAssertEqual(list.tasks.map(\.subject), ["Read the code", "Write the panel"])
        XCTAssertTrue(list.isBlocked(list.tasks[1]))
        XCTAssertNil(list.current)

        try writeTask("1", "Read the code", "in_progress", activeForm: "Reading the code")
        list = inspector.refresh(changed: [tasks.appendingPathComponent("1.json").path]).tasks
        XCTAssertEqual(list.current?.activeForm, "Reading the code")

        try writeTask("1", "Read the code", "completed")
        try writeTask("2", "Write the panel", "in_progress", blockedBy: ["1"])
        try writeTask("10", "Ship it", "pending")
        list = inspector.refresh(changed: [tasks.path]).tasks
        XCTAssertEqual(list.tasks.map(\.id), ["1", "2", "10"], "numeric order, as Claude numbers them")
        XCTAssertEqual(list.completed, 1)
        XCTAssertFalse(list.isBlocked(list.tasks[1]))
        XCTAssertEqual(list.current?.id, "2")

        // Paths that aren't the task folder leave it alone.
        try writeTask("10", "Ship it", "completed")
        XCTAssertEqual(inspector.refresh(changed: ["/elsewhere"]).tasks.completed, 1)
    }

    func testTaskToolsAreReplayedFromTheTranscriptWhenThereIsNoFolder() throws {
        let create1 = toolUse("toolu_c1", "TaskCreate", ["subject": "alpha", "description": "alpha", "activeForm": "Doing alpha"])
        let create2 = toolUse("toolu_c2", "TaskCreate", ["subject": "beta", "description": "beta"])
        try append(transcript, [
            user("go", at: 0),
            assistant(create1, message: "m1", at: 1),
            requestLog(repeating: create1),
            result("toolu_c1", at: 2, extra: ["task": ["id": "1", "subject": "alpha"]], text: "Task #1 created successfully: alpha"),
            assistant(create2, message: "m2", at: 3),
            // No structured copy: the id comes from the text.
            result("toolu_c2", at: 4, text: "Task #2 created successfully: beta"),
            assistant(toolUse("toolu_u1", "TaskUpdate", ["taskId": "1", "status": "in_progress"]), message: "m3", at: 5),
            result("toolu_u1", at: 6),
        ])
        var inspector = inspector()
        var list = inspector.refresh().tasks
        XCTAssertEqual(list.source, .taskTools)
        XCTAssertEqual(list.tasks.map(\.subject), ["alpha", "beta"], "the request log's copy adds nothing")
        XCTAssertEqual(list.current?.activeForm, "Doing alpha")

        try append(transcript, [
            assistant(toolUse("toolu_u2", "TaskUpdate", ["taskId": "1", "status": "completed"]), message: "m4", at: 7),
            assistant(toolUse("toolu_u3", "TaskUpdate", ["taskId": "2", "status": "deleted"]), message: "m4", at: 7),
        ])
        list = inspector.refresh(changed: [transcript.path]).tasks
        XCTAssertEqual(list.tasks.map(\.id), ["1"])
        XCTAssertEqual(list.completed, 1)

        // Once the folder exists it wins: it's what Claude itself reads.
        try writeTask("1", "alpha", "completed")
        try writeTask("2", "gamma", "pending")
        XCTAssertEqual(inspector.refresh(changed: [tasks.path]).tasks.source, .taskFolder)
    }

    func testTheLatestTodoWriteIsTheList() throws {
        let first = toolUse("toolu_t1", "TodoWrite", ["todos": [
            ["content": "Find the bug", "status": "in_progress", "activeForm": "Finding the bug"],
            ["content": "Fix it", "status": "pending", "activeForm": "Fixing it"],
        ]])
        try append(transcript, [user("fix", at: 0), assistant(first, message: "m1", at: 1), result("toolu_t1", at: 2)])
        var inspector = inspector()
        XCTAssertEqual(inspector.refresh().tasks.current?.activeForm, "Finding the bug")
        XCTAssertEqual(inspector.snapshot.tasks.source, .todoWrite)

        let second = toolUse("toolu_t2", "TodoWrite", ["todos": [
            ["content": "Find the bug", "status": "completed", "activeForm": "Finding the bug"],
            ["content": "Fix it", "status": "in_progress", "activeForm": "Fixing it"],
        ]])
        try append(transcript, [assistant(second, message: "m2", at: 3)])
        let list = inspector.refresh(changed: [transcript.path]).tasks
        XCTAssertEqual(list.completed, 1)
        XCTAssertEqual(list.current?.subject, "Fix it")
    }

    // MARK: Subagents

    func testSubagentsThatStartFinishAndAreInterrupted() throws {
        try append(transcript, [user("go", at: 0)])
        try writeProcess(pid: 4242, startedAt: 0, status: "busy")
        var inspector = inspector()
        var snapshot = inspector.refresh()
        XCTAssertEqual(snapshot.main.status, .working)
        XCTAssertTrue(snapshot.agents.isEmpty)

        // Two start.
        try writeMeta("a1", "Read the docs")
        try append(subagents.appendingPathComponent("agent-a1.jsonl"), [
            user("Read the docs please", at: 10, sidechain: true),
            assistant(toolUse("toolu_r1", "Read", ["file_path": "/Users/me/work/docs/guide.md"]), message: "s1", at: 12, tokens: 5_000),
        ])
        try writeMeta("b2", "Run the tests")
        try append(subagents.appendingPathComponent("agent-b2.jsonl"), [
            user("Run the tests", at: 20, sidechain: true),
            assistant(toolUse("toolu_b1", "Bash", ["command": "swift test", "description": "Run the test suite"]), message: "s2", at: 21, tokens: 9_000),
        ])
        snapshot = inspector.refresh(changed: [subagents.appendingPathComponent("agent-a1.meta.json").path,
                                               subagents.appendingPathComponent("agent-b2.jsonl").path])
        XCTAssertEqual(snapshot.agents.map(\.name), ["Read the docs", "Run the tests"])
        XCTAssertEqual(snapshot.agents.map(\.status), [.working, .working])
        XCTAssertEqual(snapshot.agents[0].activity, "Read · docs/guide.md")
        XCTAssertEqual(snapshot.agents[1].tokens, 9_000)
        XCTAssertEqual(snapshot.agents[1].toolUses, 1)

        // One finishes: Claude writes `finished` into its meta.
        try append(subagents.appendingPathComponent("agent-a1.jsonl"), [
            result("toolu_r1", at: 13),
            assistant(["type": "text", "text": "The guide says…"], message: "s3", at: 15, tokens: 6_500),
        ])
        try writeMeta("a1", "Read the docs", finished: true)
        snapshot = inspector.refresh(changed: [subagents.appendingPathComponent("agent-a1.meta.json").path,
                                               subagents.appendingPathComponent("agent-a1.jsonl").path])
        let done = try XCTUnwrap(snapshot.agents.first { $0.id == "agent-a1" })
        XCTAssertEqual(done.status, .done)
        XCTAssertEqual(done.tokens, 6_500, "the latest reply's context, as Claude reports it")
        XCTAssertEqual(done.elapsed(), 5, "first record to last")
        XCTAssertNil(done.activity)

        // The other is interrupted.
        try append(subagents.appendingPathComponent("agent-b2.jsonl"), [
            user("[Request interrupted by user for tool use]", at: 30, sidechain: true),
        ])
        snapshot = inspector.refresh(changed: [subagents.appendingPathComponent("agent-b2.jsonl").path])
        XCTAssertEqual(snapshot.agents.first { $0.id == "agent-b2" }?.status, .interrupted)

        // Its Claude quits: the session stops, and an unfinished agent with it.
        try writeMeta("c3", "Left behind")
        try append(subagents.appendingPathComponent("agent-c3.jsonl"), [user("hello", at: 40, sidechain: true)])
        var gone = ClaudeSessionInspector(sessionID: session, claude: root, isAlive: { _ in false })
        snapshot = gone.refresh()
        XCTAssertEqual(snapshot.main.status, .notRunning)
        XCTAssertEqual(snapshot.agents.first { $0.id == "agent-c3" }?.status, .stopped)
    }

    func testMainTokensAndIdleStatus() throws {
        try append(transcript, [
            user("hi", at: 0),
            assistant(["type": "text", "text": "Hello"], message: "m1", at: 1, tokens: 31_000),
            requestLog(repeating: ["type": "text", "text": "usage"]),
        ])
        try writeProcess(pid: 4242, startedAt: 0, status: "idle")
        var inspector = inspector()
        let snapshot = inspector.refresh()
        XCTAssertEqual(snapshot.main.status, .idle)
        XCTAssertEqual(snapshot.main.tokens, 31_000)
        XCTAssertTrue(snapshot.found)
    }

    func testAnUnknownSessionShowsNothingAndBadIdsNeverReachAPath() {
        var missing = ClaudeSessionInspector(sessionID: "99999999-2222-4333-8444-555555555555", claude: root)
        XCTAssertFalse(missing.refresh().found)
        var bad = ClaudeSessionInspector(sessionID: "../../etc", claude: root)
        XCTAssertFalse(bad.refresh().found)
        XCTAssertNil(inspector().transcript(ofAgent: "agent-../x"))
    }

    // MARK: Reading incrementally

    func testFollowerReadsOnlyWhatWasAddedAndStartsOverWhenRewritten() throws {
        let url = root.appendingPathComponent("grow.jsonl")
        try Data("{\"a\":1}\n{\"a\":2}\n{\"a\":".utf8).write(to: url)
        var follower = JSONLFollower(url: url)
        var lines: [String] = []
        follower.read { lines.append(String(decoding: $0, as: UTF8.self)) }
        XCTAssertEqual(lines, ["{\"a\":1}", "{\"a\":2}"], "a half-written line waits")

        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("3}\n".utf8))
        try handle.close()
        lines = []
        XCTAssertFalse(follower.read { lines.append(String(decoding: $0, as: UTF8.self)) })
        XCTAssertEqual(lines, ["{\"a\":3}"])

        try Data("{\"b\":1}\n".utf8).write(to: url)
        lines = []
        XCTAssertTrue(follower.read { lines.append(String(decoding: $0, as: UTF8.self)) })
        XCTAssertEqual(lines, ["{\"b\":1}"])
    }

    // MARK: Chat

    func testASubagentReadsAsAChat() throws {
        let url = subagents.appendingPathComponent("agent-a1.jsonl")
        try append(url, [
            user("Find where the tabs are drawn", at: 0, sidechain: true),
            ["type": "attachment", "uuid": UUID().uuidString],
            assistant(["type": "thinking", "thinking": "hmm"], message: "s1", at: 1),
            assistant(["type": "text", "text": "Looking at the sources."], message: "s1", at: 1),
            assistant(toolUse("toolu_1", "Grep", ["pattern": "TabStrip"]), message: "s1", at: 2),
            assistant(toolUse("toolu_2", "Read", ["file_path": "/x/Sources/HerdrM/TabStrip.swift"]), message: "s1", at: 2),
            result("toolu_1", at: 3),
            result("toolu_2", at: 3, error: true),
            assistant(toolUse("toolu_3", "Bash", ["command": "ls", "description": "List the folder"]), message: "s2", at: 4),
        ])
        var chat = ClaudeAgentChat(transcript: url)
        XCTAssertTrue(chat.update())
        XCTAssertEqual(chat.items.count, 3)
        XCTAssertEqual(chat.items[0].kind, .prompt("Find where the tabs are drawn"))
        XCTAssertEqual(chat.items[1].kind, .reply("Looking at the sources."))
        guard case .steps(let steps) = chat.items[2].kind else { return XCTFail("tools fold into one item") }
        XCTAssertEqual(steps.map(\.summary), ["TabStrip", "HerdrM/TabStrip.swift", "List the folder"])
        XCTAssertEqual(steps.map(\.state), [.done, .failed, .running])

        XCTAssertFalse(chat.update(), "nothing new, nothing changes")

        try append(url, [
            result("toolu_3", at: 5),
            assistant(["type": "text", "text": "It's in TabStrip.swift."], message: "s3", at: 6),
            assistant(["type": "text", "text": "Line 40."], message: "s3", at: 6),
            user("[Request interrupted by user]", at: 7, sidechain: true),
        ])
        XCTAssertTrue(chat.update())
        guard case .steps(let after) = chat.items[2].kind else { return XCTFail() }
        XCTAssertEqual(after.last?.state, .done)
        XCTAssertEqual(chat.items[3].kind, .reply("It's in TabStrip.swift.\n\nLine 40."), "one reply, split in two records")
        XCTAssertEqual(chat.items[4].kind, .notice("Interrupted"))
    }

    // MARK: Cost

    /// A transcript of about 30 MB, the size of a long day's session.
    func testALargeTranscriptIsReadOnceAndThenOnlyItsEnd() throws {
        let filler = String(repeating: "x", count: 20_000)
        var records: [Any] = []
        for index in 0..<1_500 {
            records.append(user("question \(index) \(filler)", at: index))
            records.append(assistant(["type": "text", "text": filler], message: "m\(index)", at: index, tokens: 1_000 + index))
        }
        try append(transcript, records)
        let size = try FileManager.default.attributesOfItem(atPath: transcript.path)[.size] as! Int
        XCTAssertGreaterThan(size, 25_000_000)

        var inspector = inspector()
        let first = Date()
        XCTAssertEqual(inspector.refresh().main.tokens, 2_499)
        let full = Date().timeIntervalSince(first)

        try append(transcript, [assistant(["type": "text", "text": "more"], message: "last", at: 2_000, tokens: 50_000)])
        let second = Date()
        XCTAssertEqual(inspector.refresh(changed: [transcript.path]).main.tokens, 50_000)
        let tail = Date().timeIntervalSince(second)
        print("inspector cost: first read of \(size / 1_000_000) MB took \(Int(full * 1000)) ms, the next change \(Int(tail * 1000)) ms")
        XCTAssertLessThan(tail, 0.05)
    }
}
