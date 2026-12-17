@testable import HerdrKit
import XCTest

/// The fork's id and the cut transcript, and the pane's script run against a stand-in
/// `claude` that only writes down how it was called.
final class ClaudeSubagentForkTests: XCTestCase {
    private let session = "11111111-2222-3333-4444-555555555555"
    private var root: URL!
    private var claude: URL!
    private var transcript: URL!
    private var log: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("fork-" + UUID().uuidString)
        claude = root.appendingPathComponent("claude")
        let folder = claude.appendingPathComponent("projects/-tmp-demo/\(session)/subagents")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        transcript = folder.appendingPathComponent("agent-a1.jsonl")
        try #"{"type":"user"}"#.write(to: transcript, atomically: true, encoding: .utf8)
        log = root.appendingPathComponent("calls.log")
        // The stand-in: the first call waits to be stopped when FAKE_WAIT is set.
        let bin = root.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let fake = bin.appendingPathComponent("claude")
        try """
        #!/bin/sh
        echo "$*" >> "\(log.path)"
        if [ -n "$FAKE_WAIT" ] && [ ! -e "$FAKE_WAIT" ]; then
            : > "$FAKE_WAIT"; trap 'exit 0' TERM
            while :; do sleep 0.1; done
        fi
        """.write(to: fake, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    // MARK: Ids and transcripts

    func testTheForkIdIsAStableUUIDOfItsOwn() {
        let id = ClaudeSubagentFork.sessionID(session: session, agent: "agent-a1")
        XCTAssertNotNil(UUID(uuidString: id))
        XCTAssertEqual(id, id.lowercased())
        XCTAssertEqual(id, ClaudeSubagentFork.sessionID(session: session, agent: "agent-a1"))
        XCTAssertNotEqual(id, ClaudeSubagentFork.sessionID(session: session, agent: "agent-a2"))
        XCTAssertNotEqual(id, session)
        XCTAssertEqual(Array(id)[14], "8", "version 8")
    }

    func testTheTranscriptIsFoundInAnyProject() {
        XCTAssertEqual(ClaudeSubagentFork.transcript(session: session, agent: "agent-a1", claude: claude)?.path, transcript.path)
        XCTAssertNil(ClaudeSubagentFork.transcript(session: session, agent: "agent-zz", claude: claude))
        XCTAssertNil(ClaudeSubagentFork.transcript(session: session, agent: "../agent-a1", claude: claude))
        XCTAssertNil(ClaudeSubagentFork.transcript(session: "nope", agent: "agent-a1", claude: claude))
    }

    func testAWorkingTranscriptEndsBeforeTheCallsStillWaiting() {
        let lines = [
            #"{"type":"user","message":{"content":"Look around"}}"#,
            #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"Read"}]}}"#,
            #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"ok"}]}}"#,
            #"{"type":"assistant","message":{"content":[{"type":"text","text":"Reading on."}]}}"#,
            #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t2","name":"Bash"}]}}"#,
            #"{"type":"attachment","attachment":{"type":"date"}}"#,
        ]
        let settled = ClaudeSubagentFork.settled(Data((lines.joined(separator: "\n") + "\n").utf8))
        let expected = [lines[0], lines[1], lines[2], lines[3], lines[5]].joined(separator: "\n") + "\n"
        XCTAssertEqual(String(decoding: settled, as: UTF8.self), expected)
    }

    // MARK: The script

    private func meta(finished: Bool) throws {
        try (finished ? #"{"description":"Scout","finished":true}"# : #"{"description":"Scout"}"#)
            .write(to: transcript.deletingPathExtension().appendingPathExtension("meta.json"), atomically: true, encoding: .utf8)
    }

    private func run(snapshot: URL?, flags: [String] = [], wait: Bool = false, whileRunning: (() throws -> Void)? = nil) throws -> [String] {
        let script = root.appendingPathComponent("goat-subagent.sh")
        try ClaudeSubagentFork.script.write(to: script, atomically: true, encoding: .utf8)
        let id = ClaudeSubagentFork.sessionID(session: session, agent: "agent-a1")
        var environment = ClaudeSubagentFork.environment(
            script: script, transcript: transcript, sessionID: id, name: "Scout", snapshot: snapshot, flags: flags)
        environment["PATH"] = root.appendingPathComponent("bin").path + ":/usr/bin:/bin"
        environment["CLAUDE_CONFIG_DIR"] = claude.path
        environment["TMPDIR"] = root.path + "/"
        if wait { environment["FAKE_WAIT"] = root.appendingPathComponent("waiting").path }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", ClaudeSubagentFork.command]
        process.environment = environment
        try process.run()
        if let whileRunning {
            let deadline = Date().addingTimeInterval(5)
            while !FileManager.default.fileExists(atPath: root.appendingPathComponent("waiting").path), Date() < deadline {
                Thread.sleep(forTimeInterval: 0.05)
            }
            try whileRunning()
        }
        let deadline = Date().addingTimeInterval(10)
        while process.isRunning, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertFalse(process.isRunning, "the script ends with Claude Code")
        if process.isRunning { process.terminate() }
        let calls = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        return calls.split(separator: "\n").map(String.init)
    }

    private var id: String { ClaudeSubagentFork.sessionID(session: session, agent: "agent-a1") }

    func testAFinishedSubagentOpensAsAFork() throws {
        try meta(finished: true)
        let snapshot = root.appendingPathComponent("snapshot.jsonl")
        try Data().write(to: snapshot)
        XCTAssertEqual(try run(snapshot: snapshot), ["--resume \(transcript.path) --fork-session --session-id \(id) --name Scout"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: snapshot.path), "an unused copy goes")
    }

    func testAForkTalkedToBeforeIsResumed() throws {
        try meta(finished: true)
        let project = claude.appendingPathComponent("projects/-tmp-demo")
        try "{}".write(to: project.appendingPathComponent("\(id).jsonl"), atomically: true, encoding: .utf8)
        XCTAssertEqual(try run(snapshot: nil), ["--resume \(id)"])
    }

    func testAWorkingSubagentOpensAgainWhenItFinishes() throws {
        try meta(finished: false)
        let snapshot = root.appendingPathComponent("snapshot.jsonl")
        try Data().write(to: snapshot)
        let calls = try run(snapshot: snapshot, wait: true) { try self.meta(finished: true) }
        XCTAssertEqual(calls, [
            "--resume \(snapshot.path) --fork-session --session-id \(id) --name Scout",
            "--resume \(transcript.path) --fork-session --session-id \(id) --name Scout",
        ])
        XCTAssertFalse(FileManager.default.fileExists(atPath: snapshot.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("goat-subagent-\(id).reload").path))
    }

    func testLeavingClaudeCodeEndsThePane() throws {
        try meta(finished: false)
        let snapshot = root.appendingPathComponent("snapshot.jsonl")
        try Data().write(to: snapshot)
        XCTAssertEqual(try run(snapshot: snapshot), ["--resume \(snapshot.path) --fork-session --session-id \(id) --name Scout"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: snapshot.path))
    }

    // MARK: Main's permission flags

    func testOnlyThePermissionFlagsAreTakenFromMain() {
        XCTAssertEqual(ClaudeSubagentFork.permissionArguments(from: [
            "--dangerously-skip-permissions", "--resume", "768ed2e8-9ec3-43c0-bb45-be25ff10b802",
        ]), ["--dangerously-skip-permissions"])
        XCTAssertEqual(ClaudeSubagentFork.permissionArguments(from: [
            "--model", "haiku", "--permission-mode", "plan", "--name", "Fix", "--allowedTools", "Bash(git *)", "Read",
            "--add-dir=/tmp/x", "--verbose", "Do the thing",
        ]), ["--permission-mode", "plan", "--allowedTools", "Bash(git *)", "Read", "--add-dir=/tmp/x"])
        XCTAssertEqual(ClaudeSubagentFork.permissionArguments(from: ["--permission-mode=acceptEdits", "--", "--dangerously-skip-permissions"]),
                       ["--permission-mode=acceptEdits"])
        XCTAssertEqual(ClaudeSubagentFork.permissionArguments(from: ["--resume", "x"]), [])
    }

    func testAProcessesArgumentsAreRead() {
        let own = ProcessArguments.of(getpid())
        XCTAssertEqual(own, CommandLine.arguments)
        XCTAssertNil(ProcessArguments.of(-1))
    }

    func testMainsArgumentsComeFromItsLiveProcess() throws {
        let sessions = claude.appendingPathComponent("sessions")
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        try #"{"pid":\#(getpid()),"sessionId":"\#(session)","startedAt":2}"#
            .write(to: sessions.appendingPathComponent("\(getpid()).json"), atomically: true, encoding: .utf8)
        // A dead process for the same session is passed over.
        try #"{"pid":999999,"sessionId":"\#(session)","startedAt":3}"#
            .write(to: sessions.appendingPathComponent("999999.json"), atomically: true, encoding: .utf8)
        XCTAssertEqual(ClaudeSubagentFork.mainArguments(session: session, claude: claude), Array(CommandLine.arguments.dropFirst()))
        XCTAssertNil(ClaudeSubagentFork.mainArguments(session: "22222222-2222-3333-4444-555555555555", claude: claude))
    }

    func testTheForkRunsWithMainsPermissionFlags() throws {
        try meta(finished: true)
        let calls = try run(snapshot: nil, flags: ["--dangerously-skip-permissions", "--allowedTools", "Bash(it's *)"])
        XCTAssertEqual(calls, ["--resume \(transcript.path) --fork-session --session-id \(id) --name Scout --dangerously-skip-permissions --allowedTools Bash(it's *)"])
    }
}
