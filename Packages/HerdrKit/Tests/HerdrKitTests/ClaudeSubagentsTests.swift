#if os(macOS)
@testable import HerdrKit
import XCTest

final class ClaudeSubagentsTests: XCTestCase {
    private let session = "11111111-2222-3333-4444-555555555555"
    private var claude: URL!
    private var folder: URL!

    override func setUpWithError() throws {
        claude = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        folder = claude.appendingPathComponent("projects/-tmp-demo/\(session)/subagents")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: claude.appendingPathComponent("sessions"), withIntermediateDirectories: true)
        try process(pid: 42, startedAt: Date(timeIntervalSinceNow: -600))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: claude) }

    private func process(pid: Int, startedAt: Date) throws {
        try #"{"pid":\#(pid),"sessionId":"\#(session)","startedAt":\#(Int(startedAt.timeIntervalSince1970 * 1000))}"#
            .write(to: claude.appendingPathComponent("sessions/\(pid).json"), atomically: true, encoding: .utf8)
    }

    private func subagent(_ id: String, finished: Bool = false, last: String = #"{"type":"assistant"}"#, age: TimeInterval = 5) throws {
        let mark = finished ? #","finished":true"# : ""
        try #"{"agentType":"general-purpose","description":"\#(id)"\#(mark)}"#
            .write(to: folder.appendingPathComponent("agent-\(id).meta.json"), atomically: true, encoding: .utf8)
        let transcript = folder.appendingPathComponent("agent-\(id).jsonl")
        try (#"{"type":"user"}"# + "\n" + last + "\n").write(to: transcript, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -age)], ofItemAtPath: transcript.path)
    }

    private func names(alive: Bool = true) -> [String] {
        ClaudeSubagentReader(claude: claude, isAlive: { _ in alive }).active(sessionID: session).map(\.name)
    }

    func testOnlyTheWorkingOnesShow() throws {
        try subagent("working")
        try subagent("done", finished: true)
        for (id, text) in [("stopped", "[Request interrupted by user]"), ("tool", "[Request interrupted by user for tool use]")] {
            try subagent(id, last: #"{"type":"user","message":{"role":"user","content":[{"type":"text","text":"\#(text)"}]}}"#)
        }
        // Left over from before this process: its Claude was killed while it ran.
        try subagent("orphan", age: 3600)
        XCTAssertEqual(names(), ["working"])
    }

    func testAQuietOneStaysWhileItsToolRuns() throws {
        try subagent("building", age: 500)
        XCTAssertEqual(names(), ["building"])
    }

    func testNoneWithoutALiveProcess() throws {
        try subagent("working")
        XCTAssertEqual(names(alive: false), [])
    }

    func testRejectsAnythingButASessionID() {
        XCTAssertEqual(ClaudeSubagentReader(claude: claude).active(sessionID: "../../etc"), [])
    }
}
#endif
