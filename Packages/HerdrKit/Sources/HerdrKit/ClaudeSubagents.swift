#if os(macOS)
import Darwin
import Foundation

// Local addition (not upstream): the subagents a Claude Code session has running now.

public struct ClaudeSubagent: Equatable, Identifiable, Sendable {
    public let id: String
    /// The short description Claude gave it when it started it.
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// Reads `~/.claude/projects/<project>/<session>/subagents/agent-<id>.meta.json`.
///
/// Checked against about 160 real ones: Claude writes `"finished": true` when a subagent
/// ends. One that was interrupted never gets it, but its transcript then ends in
/// "[Request interrupted by user…]"; one whose Claude was killed gets neither, and its
/// transcript is older than the running process. So a subagent is at work when it isn't
/// finished, wasn't interrupted, and wrote something since its session's process started.
///
/// Only metadata leaves this type: from a transcript it takes the date, and whether the
/// last line is that marker. Nothing is written.
public struct ClaudeSubagentReader: Sendable {
    let claude: URL
    let isAlive: @Sendable (Int32) -> Bool

    public init(
        claude: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude"),
        isAlive: @escaping @Sendable (Int32) -> Bool = { kill($0, 0) == 0 || errno == EPERM }
    ) {
        self.claude = claude
        self.isAlive = isAlive
    }

    public var projects: URL { claude.appendingPathComponent("projects") }

    private struct Meta: Decodable {
        let description: String?
        let agentType: String?
        let finished: Bool?
    }

    private struct Process: Decodable {
        let pid: Int32
        let sessionId: String
        /// Milliseconds since 1970.
        let startedAt: Double
    }

    private struct Line: Decodable {
        struct Message: Decodable { let content: [Block] }
        struct Block: Decodable { let text: String? }
        let type: String
        let message: Message
    }

    /// The session's working subagents, oldest first.
    public func active(sessionID: String) -> [ClaudeSubagent] {
        // It becomes part of a path, so nothing but a session id gets through.
        guard UUID(uuidString: sessionID) != nil,
              let folder = folder(sessionID: sessionID),
              let started = processStart(sessionID: sessionID)
        else { return [] }
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.creationDateKey]
        )) ?? []
        return files
            .filter { $0.lastPathComponent.hasPrefix("agent-") && $0.lastPathComponent.hasSuffix(".meta.json") }
            .compactMap { file -> (Date, ClaudeSubagent)? in
                guard let data = try? Data(contentsOf: file),
                      let meta = try? JSONDecoder().decode(Meta.self, from: data), meta.finished != true
                else { return nil }
                let id = String(file.lastPathComponent.dropLast(".meta.json".count))
                let transcript = folder.appendingPathComponent(id + ".jsonl")
                guard (modified(transcript) ?? modified(file) ?? .distantPast) >= started,
                      !wasInterrupted(transcript)
                else { return nil }
                let name = [meta.description, meta.agentType].compactMap { $0 }.first { !$0.isEmpty } ?? "Agent"
                let created = try? file.resourceValues(forKeys: [.creationDateKey]).creationDate
                return (created ?? .distantPast, ClaudeSubagent(id: id, name: name))
            }
            .sorted { ($0.0, $0.1.id) < ($1.0, $1.1.id) }
            .map(\.1)
    }

    private func folder(sessionID: String) -> URL? {
        let all = (try? FileManager.default.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? []
        return all.lazy
            .map { $0.appendingPathComponent(sessionID).appendingPathComponent("subagents") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// When the live process that has this session open started; nil when none has.
    private func processStart(sessionID: String) -> Date? {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: claude.appendingPathComponent("sessions"), includingPropertiesForKeys: nil
        )) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(Process.self, from: Data(contentsOf: $0)) }
            .filter { $0.sessionId == sessionID && isAlive($0.pid) }
            .map { Date(timeIntervalSince1970: $0.startedAt / 1000) }
            .max()
    }

    private func modified(_ file: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
    }

    private func wasInterrupted(_ transcript: URL) -> Bool {
        guard let file = try? FileHandle(forReadingFrom: transcript) else { return false }
        defer { try? file.close() }
        // The marker's own line is about 600 bytes; a longer last line is something else.
        let size = (try? file.seekToEnd()) ?? 0
        try? file.seek(toOffset: size > 4096 ? size - 4096 : 0)
        guard let tail = try? file.readToEnd(),
              let last = tail.split(separator: UInt8(ascii: "\n")).last,
              let line = try? JSONDecoder().decode(Line.self, from: last)
        else { return false }
        return line.type == "user" && line.message.content.first?.text?.hasPrefix("[Request interrupted by user") == true
    }
}
#endif
