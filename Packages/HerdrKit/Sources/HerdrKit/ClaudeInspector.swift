import Darwin
import Foundation

// Local addition (not upstream): what Goat's right panel shows for a Claude Code session,
// meaning its task list, its subagents and a subagent's conversation as a chat.
//
// All of it comes from files Claude Code writes under ~/.claude. They are only read,
// never written, and always incrementally: a transcript is read once up to its end,
// and after that only the bytes added since.
//
// Where Claude Code 2.1 keeps each thing:
// - Task list: `tasks/<session>/<n>.json`, one file per task, written by TaskCreate and
//   TaskUpdate: Claude's own (off unless `CLAUDE_CODE_ENABLE_TODO_TOOLS=1`) or, inside
//   Goat, the goat-panel mod's, which write the same files. Older
//   versions and other setups used TodoWrite, whose whole list is in the transcript.
//   When there is no task folder the list is rebuilt from the transcript, either
//   from the last TodoWrite or by replaying TaskCreate/TaskUpdate.
// - Subagents: `projects/<project>/<session>/subagents/agent-<id>.meta.json` and the
//   transcript beside it (`agent-<id>.jsonl`).
// - Whether the session is working: `sessions/<pid>.json` (`status`: busy or idle).

// MARK: - Model

public struct ClaudeTask: Equatable, Identifiable, Sendable {
    public enum Status: String, Sendable {
        case pending
        case inProgress = "in_progress"
        case completed
    }

    public let id: String
    public var subject: String
    /// What Claude shows while it works on it ("Running the tests").
    public var activeForm: String?
    public var status: Status
    /// Ids of the tasks this one waits for.
    public var blockedBy: [String]
    /// When its file was last written (task folder only). The files carry no completion
    /// time, so this stands in for one when a task is first seen already done
    /// (`FinishTimes`).
    public var modified: Date?

    public init(id: String, subject: String, activeForm: String? = nil, status: Status, blockedBy: [String] = [], modified: Date? = nil) {
        self.id = id
        self.subject = subject
        self.activeForm = activeForm
        self.status = status
        self.blockedBy = blockedBy
        self.modified = modified
    }
}

public struct ClaudeTaskList: Equatable, Sendable {
    public enum Source: String, Sendable {
        /// `~/.claude/tasks/<session>/`.
        case taskFolder
        /// TaskCreate and TaskUpdate replayed from the transcript.
        case taskTools
        /// The last TodoWrite in the transcript.
        case todoWrite
    }

    public var tasks: [ClaudeTask]
    public var source: Source?

    public init(tasks: [ClaudeTask] = [], source: Source? = nil) {
        self.tasks = tasks
        self.source = source
    }

    public static let empty = ClaudeTaskList()
    public var completed: Int { tasks.filter { $0.status == .completed }.count }
    /// The task being worked on now: the first in progress.
    public var current: ClaudeTask? { tasks.first { $0.status == .inProgress } }

    /// True when a task this one waits for isn't done yet.
    public func isBlocked(_ task: ClaudeTask) -> Bool {
        task.status != .completed && task.blockedBy.contains { id in
            tasks.first { $0.id == id }.map { $0.status != .completed } ?? false
        }
    }
}

public struct ClaudeAgentSummary: Equatable, Identifiable, Sendable {
    public enum Status: String, Sendable {
        case working, done, interrupted
        /// Its Claude process ended before it finished.
        case stopped
    }

    /// `agent-<id>`, as the files are named.
    public let id: String
    /// The short description Claude gave it.
    public var name: String
    /// `general-purpose`, `fork`, `Explore`…
    public var kind: String?
    public var status: Status
    public var started: Date?
    /// Its last record; for a working agent the elapsed time runs to now instead.
    public var lastActivity: Date?
    /// Context tokens of its latest reply, the figure Claude Code reports for an agent.
    public var tokens: Int
    public var toolUses: Int
    /// What it's doing now: its latest tool step, as a short line.
    public var activity: String?
    /// 1 for an agent the session started, 2 for one that agent started…
    public var depth: Int

    public init(id: String, name: String, kind: String? = nil, status: Status, started: Date? = nil, lastActivity: Date? = nil, tokens: Int = 0, toolUses: Int = 0, activity: String? = nil, depth: Int = 1) {
        self.id = id
        self.name = name
        self.kind = kind
        self.status = status
        self.started = started
        self.lastActivity = lastActivity
        self.tokens = tokens
        self.toolUses = toolUses
        self.activity = activity
        self.depth = depth
    }

    public func elapsed(now: Date = Date()) -> TimeInterval? {
        guard let started else { return nil }
        let end = status == .working ? now : (lastActivity ?? started)
        return max(0, end.timeIntervalSince(started))
    }
}

/// The session itself, the "main" line above its subagents.
public struct ClaudeMainAgent: Equatable, Sendable {
    public enum Status: String, Sendable { case working, idle, notRunning }
    public var status: Status
    public var tokens: Int
    public var started: Date?

    public init(status: Status = .notRunning, tokens: Int = 0, started: Date? = nil) {
        self.status = status
        self.tokens = tokens
        self.started = started
    }
}

public struct ClaudeSessionSnapshot: Equatable, Sendable {
    public var tasks: ClaudeTaskList
    public var main: ClaudeMainAgent
    /// In the order they were started.
    public var agents: [ClaudeAgentSummary]
    /// False until the session's transcript has been found.
    public var found: Bool

    public init(tasks: ClaudeTaskList = .empty, main: ClaudeMainAgent = .init(), agents: [ClaudeAgentSummary] = [], found: Bool = false) {
        self.tasks = tasks
        self.main = main
        self.agents = agents
        self.found = found
    }
}

// MARK: - Chat

public struct ClaudeToolStep: Equatable, Identifiable, Sendable {
    public enum State: String, Sendable { case running, done, failed }
    public let id: String
    public let tool: String
    /// One line: the file, the command's description, the search…
    public let summary: String
    public var state: State

    public init(id: String, tool: String, summary: String, state: State = .running) {
        self.id = id
        self.tool = tool
        self.summary = summary
        self.state = state
    }
}

public struct ClaudeChatItem: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// What the agent was asked: by the session that started it, or a later message.
        case prompt(String)
        /// The agent's own text.
        case reply(String)
        /// Tools it used in a row, folded into one line.
        case steps([ClaudeToolStep])
        /// "Interrupted" and the like.
        case notice(String)
    }

    public let id: String
    public var kind: Kind
    public let timestamp: Date?

    public init(id: String, kind: Kind, timestamp: Date? = nil) {
        self.id = id
        self.kind = kind
        self.timestamp = timestamp
    }
}

// MARK: - Reading a growing JSONL file

/// Reads a JSONL file that keeps growing, from where the last read stopped. A file that
/// got shorter or was replaced is read again from the start (`restarted`).
public struct JSONLFollower: Sendable {
    public let url: URL
    public private(set) var offset: UInt64 = 0
    private var partial = Data()
    private var inode: UInt64?
    /// Read in pieces this big, so a large transcript never sits in memory whole.
    static let chunk = 4 << 20

    /// The first line read is cut (the follower started inside it): dropped.
    private var skipsFirstLine = false

    public init(url: URL) { self.url = url }

    /// Starts `bytes` before the end of the file, from the first whole line there, for a
    /// reader that only needs what's recent.
    public mutating func startNearEnd(_ bytes: UInt64) {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return }
        let size = UInt64(info.st_size)
        guard size > bytes else { return }
        offset = size - bytes
        inode = UInt64(info.st_ino)
        partial.removeAll()
        skipsFirstLine = true
    }

    public var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    /// Calls `line` for every complete line added since the last call.
    /// Returns true when the file was read again from the start.
    @discardableResult
    public mutating func read(_ line: (Data) -> Void) -> Bool {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return false }
        let size = UInt64(info.st_size)
        let node = UInt64(info.st_ino)
        var restarted = false
        if size < offset || (inode != nil && inode != node) {
            offset = 0
            partial.removeAll()
            skipsFirstLine = false
            restarted = true
        }
        inode = node
        guard size > offset, let handle = try? FileHandle(forReadingFrom: url) else { return restarted }
        defer { try? handle.close() }
        do { try handle.seek(toOffset: offset) } catch { return restarted }
        while offset < size {
            let want = Int(min(UInt64(Self.chunk), size - offset))
            guard let data = try? handle.read(upToCount: want), !data.isEmpty else { break }
            offset += UInt64(data.count)
            // memchr finds the line ends; Data's own search is many times slower.
            let ends: [Int] = data.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return [] }
                var found: [Int] = []
                var position = 0
                while position < raw.count, let hit = memchr(base + position, 0x0A, raw.count - position) {
                    let index = base.distance(to: UnsafeRawPointer(hit))
                    found.append(index)
                    position = index + 1
                }
                return found
            }
            var start = 0
            for end in ends {
                let range = data.startIndex + start ..< data.startIndex + end
                if skipsFirstLine {
                    skipsFirstLine = false
                    partial = Data()
                    start = end + 1
                    continue
                }
                if partial.isEmpty {
                    line(data[range])
                } else {
                    partial.append(data[range])
                    line(partial)
                    partial = Data()
                }
                start = end + 1
            }
            partial.append(data[(data.startIndex + start)...])
        }
        return restarted
    }
}

extension Data {
    /// Byte search without building a String; transcripts run to tens of megabytes.
    func contains(_ needle: StaticString) -> Bool {
        let count = needle.utf8CodeUnitCount
        guard count > 0, self.count >= count else { return false }
        return withUnsafeBytes { haystack in
            memmem(haystack.baseAddress, haystack.count, needle.utf8Start, count) != nil
        }
    }

    func contains(_ needle: String) -> Bool {
        var needle = needle
        return needle.withUTF8 { bytes in
            guard !bytes.isEmpty, self.count >= bytes.count else { return false }
            return withUnsafeBytes { haystack in
                memmem(haystack.baseAddress, haystack.count, bytes.baseAddress, bytes.count) != nil
            }
        }
    }

    /// Claude Code also logs every API request, and those lines repeat the conversation.
    var isRequestLog: Bool {
        prefix(32).contains("{\"type\":\"api-request" as StaticString)
    }
}

enum TranscriptLine {
    static func object(_ line: Data) -> [String: Any]? {
        guard !line.isEmpty, !line.isRequestLog else { return nil }
        return (try? JSONSerialization.jsonObject(with: line)) as? [String: Any]
    }

    static func blocks(_ record: [String: Any]) -> [[String: Any]] {
        guard let message = record["message"] as? [String: Any] else { return [] }
        if let text = message["content"] as? String { return [["type": "text", "text": text]] }
        return message["content"] as? [[String: Any]] ?? []
    }

    private static let iso = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let isoWhole = Date.ISO8601FormatStyle()

    static func date(_ record: [String: Any]) -> Date? {
        guard let text = record["timestamp"] as? String else { return nil }
        return (try? iso.parse(text)) ?? (try? isoWhole.parse(text))
    }

    /// The record's time, found without decoding the line.
    static func fastDate(_ line: Data) -> Date? {
        let key = "\"timestamp\":\""
        return key.utf8.withContiguousStorageIfAvailable { needle -> Date? in
            line.withUnsafeBytes { raw -> Date? in
                guard let base = raw.baseAddress,
                      let hit = memmem(base, raw.count, needle.baseAddress, needle.count) else { return nil }
                let start = base.distance(to: UnsafeRawPointer(hit)) + needle.count
                let end = min(raw.count, start + 40)
                guard start < end, let close = raw[start..<end].firstIndex(of: 0x22) else { return nil }
                let text = String(decoding: raw[start..<close], as: UTF8.self)
                return (try? iso.parse(text)) ?? (try? isoWhole.parse(text))
            }
        } ?? nil
    }

    /// Context tokens of a reply: everything sent plus what came back.
    static func tokens(_ record: [String: Any]) -> Int? {
        guard let usage = (record["message"] as? [String: Any])?["usage"] as? [String: Any] else { return nil }
        return ["input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens", "output_tokens"]
            .reduce(0) { $0 + ((usage[$1] as? NSNumber)?.intValue ?? 0) }
    }

    static func isInterruption(_ text: String) -> Bool {
        text.hasPrefix("[Request interrupted by user")
    }

    /// One readable line for a tool call.
    static func summary(tool: String, input: [String: Any]) -> String {
        func string(_ key: String) -> String? {
            (input[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        }
        func file(_ path: String) -> String {
            let parts = path.split(separator: "/")
            return parts.suffix(2).joined(separator: "/")
        }
        let text: String?
        switch tool {
        case "Bash": text = string("description") ?? string("command")
        case "Read", "Write", "Edit", "MultiEdit", "NotebookEdit":
            text = (string("file_path") ?? string("notebook_path")).map(file)
        case "Grep", "Glob": text = string("pattern")
        case "WebFetch": text = string("url").map { URL(string: $0)?.host ?? $0 }
        case "WebSearch", "ToolSearch": text = string("query")
        case "Agent", "Task": text = string("description")
        case "Skill": text = string("skill")
        case "SendMessage": text = string("to").map { "to \($0)" }
        case "TaskCreate": text = string("subject")
        case "TaskUpdate": text = string("taskId").map { "#\($0)" + (string("status").map { " \($0)" } ?? "") }
        default:
            text = input.keys.sorted().lazy.compactMap { string($0) }.first
        }
        let line = (text ?? "").split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? ""
        return line.count > 160 ? String(line.prefix(159)) + "…" : line
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

// MARK: - Task list

/// Reads `tasks/<session>/`: small JSON files, read whole each time one changes.
public struct ClaudeTaskFolder: Sendable {
    public let url: URL
    public init(url: URL) { self.url = url }

    private struct File: Decodable {
        let id: String
        let subject: String?
        let description: String?
        let activeForm: String?
        let status: String?
        let blockedBy: [String]?
    }

    /// Nil when the folder doesn't exist or holds no task.
    public func read() -> ClaudeTaskList? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: url.path) else { return nil }
        let tasks = names
            .filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }
            .compactMap { name -> ClaudeTask? in
                let path = url.appendingPathComponent(name).path
                guard let data = FileManager.default.contents(atPath: path),
                      let file = try? JSONDecoder().decode(File.self, from: data),
                      let status = ClaudeTask.Status(rawValue: file.status ?? "pending")
                else { return nil }
                return ClaudeTask(
                    id: file.id,
                    subject: file.subject ?? file.description ?? "Task \(file.id)",
                    activeForm: file.activeForm,
                    status: status,
                    blockedBy: file.blockedBy ?? [],
                    modified: (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
                )
            }
            .sorted(by: ClaudeTaskReplay.order)
        return tasks.isEmpty ? nil : ClaudeTaskList(tasks: tasks, source: .taskFolder)
    }
}

/// The task list as the transcript records it, for when there is no task folder.
/// Only lines that name a task tool are decoded.
public struct ClaudeTaskReplay: Sendable {
    private var todos: [ClaudeTask]?
    private var todosLine = -1
    private var tools: [String: ClaudeTask] = [:]
    private var toolsLine = -1
    /// TaskCreate calls waiting for the result that carries the new task's id.
    private var creating: [String: (subject: String, activeForm: String?)] = [:]
    private var seen: Set<String> = []
    private var line = 0

    public init() {}

    static func order(_ a: ClaudeTask, _ b: ClaudeTask) -> Bool {
        switch (Int(a.id), Int(b.id)) {
        case let (x?, y?): return x < y
        default: return a.id < b.id
        }
    }

    public var list: ClaudeTaskList {
        if toolsLine > todosLine, !tools.isEmpty {
            return ClaudeTaskList(tasks: tools.values.sorted(by: Self.order), source: .taskTools)
        }
        if let todos, !todos.isEmpty { return ClaudeTaskList(tasks: todos, source: .todoWrite) }
        return .empty
    }

    public mutating func consume(_ data: Data) {
        line += 1
        let todo = data.contains("\"name\":\"TodoWrite\"" as StaticString)
        let create = data.contains("\"name\":\"TaskCreate\"" as StaticString)
        let update = data.contains("\"name\":\"TaskUpdate\"" as StaticString)
        let result = !creating.isEmpty && creating.keys.contains { data.contains($0) }
        guard todo || create || update || result, let record = TranscriptLine.object(data) else { return }
        for block in TranscriptLine.blocks(record) {
            let type = block["type"] as? String
            if type == "tool_use", let id = block["id"] as? String, let name = block["name"] as? String,
               let input = block["input"] as? [String: Any] {
                guard seen.insert(id).inserted else { continue }
                switch name {
                case "TodoWrite": applyTodos(input)
                case "TaskCreate":
                    let subject = (input["subject"] as? String) ?? (input["description"] as? String) ?? "Task"
                    creating[id] = (subject, input["activeForm"] as? String)
                case "TaskUpdate": applyUpdate(input)
                default: break
                }
            } else if type == "tool_result", let id = block["tool_use_id"] as? String,
                      let pending = creating.removeValue(forKey: id) {
                guard block["is_error"] as? Bool != true else { continue }
                let result = record["toolUseResult"] as? [String: Any]
                let task = result?["task"] as? [String: Any]
                let taskID = (task?["id"] as? String) ?? Self.createdID(block)
                guard let taskID else { continue }
                tools[taskID] = ClaudeTask(id: taskID, subject: pending.subject, activeForm: pending.activeForm, status: .pending)
                toolsLine = line
            }
        }
    }

    /// "Task #3 created successfully: …" when the result carries no structured copy.
    private static func createdID(_ block: [String: Any]) -> String? {
        let text = (block["content"] as? String)
            ?? ((block["content"] as? [[String: Any]])?.first?["text"] as? String)
        guard let text, let hash = text.firstIndex(of: "#") else { return nil }
        let digits = text[text.index(after: hash)...].prefix { $0.isNumber }
        return digits.isEmpty ? nil : String(digits)
    }

    private mutating func applyTodos(_ input: [String: Any]) {
        guard let items = input["todos"] as? [[String: Any]] else { return }
        todos = items.enumerated().map { index, item in
            ClaudeTask(
                id: (item["id"] as? String) ?? String(index + 1),
                subject: (item["content"] as? String) ?? "",
                activeForm: item["activeForm"] as? String,
                status: ClaudeTask.Status(rawValue: (item["status"] as? String) ?? "") ?? .pending
            )
        }
        todosLine = line
    }

    private mutating func applyUpdate(_ input: [String: Any]) {
        guard let id = (input["taskId"] as? String) ?? (input["taskId"] as? NSNumber)?.stringValue,
              var task = tools[id] else { return }
        if let status = input["status"] as? String {
            if status == "deleted" { tools[id] = nil; toolsLine = line; return }
            if let value = ClaudeTask.Status(rawValue: status) { task.status = value }
        }
        if let subject = input["subject"] as? String, !subject.isEmpty { task.subject = subject }
        if let form = input["activeForm"] as? String { task.activeForm = form }
        if let added = input["addBlockedBy"] as? [String] { task.blockedBy += added.filter { !task.blockedBy.contains($0) } }
        tools[id] = task
        toolsLine = line
    }
}

// MARK: - One subagent

/// What the panel shows for one subagent, kept up to date from its transcript.
struct ClaudeAgentTrack: Sendable {
    var follower: JSONLFollower
    var started: Date?
    var last: Date?
    var tokens = 0
    var tools: Set<String> = []
    var interrupted = false
    var activity: String?

    init(transcript: URL) { follower = JSONLFollower(url: transcript) }

    mutating func update() {
        var reader = follower
        if reader.read({ consume($0) }) {
            // Read again from the start: what was counted belongs to the old file.
            self = ClaudeAgentTrack(transcript: reader.url)
            reader = JSONLFollower(url: reader.url)
            reader.read { consume($0) }
        }
        follower = reader
    }

    private mutating func consume(_ line: Data) {
        // Tool output is most of a transcript's bytes and only its time matters here.
        if line.contains("\"tool_result\"" as StaticString), !line.contains("\"type\":\"assistant\"" as StaticString),
           let date = TranscriptLine.fastDate(line) {
            if started == nil { started = date }
            last = date
            interrupted = false
            return
        }
        guard let record = TranscriptLine.object(line) else { return }
        let type = record["type"] as? String
        guard type == "user" || type == "assistant" else { return }
        if let date = TranscriptLine.date(record) {
            if started == nil { started = date }
            last = date
        }
        if type == "assistant" {
            if let tokens = TranscriptLine.tokens(record) { self.tokens = tokens }
            for block in TranscriptLine.blocks(record) where block["type"] as? String == "tool_use" {
                guard let id = block["id"] as? String, tools.insert(id).inserted else { continue }
                let name = block["name"] as? String ?? "Tool"
                let summary = TranscriptLine.summary(tool: name, input: block["input"] as? [String: Any] ?? [:])
                activity = summary.isEmpty ? name : "\(name) · \(summary)"
            }
            interrupted = false
        } else if record["isMeta"] as? Bool != true {
            let text = TranscriptLine.blocks(record).first { $0["type"] as? String == "text" }?["text"] as? String
            interrupted = text.map(TranscriptLine.isInterruption) ?? false
        }
    }
}

// MARK: - The chat

/// A subagent's transcript as a chat: what it was asked, what it answered, and its tool
/// calls folded into one line per run. Thinking, tool output and meta records stay out.
public struct ClaudeAgentChat: Sendable {
    public private(set) var items: [ClaudeChatItem] = []
    private var follower: JSONLFollower
    private var steps: [String: (item: Int, step: Int)] = [:]
    private var replyMessage: String?
    /// Longest text kept for one message, so a runaway reply can't stall the view.
    public static let textLimit = 24_000

    public init(transcript: URL) { follower = JSONLFollower(url: transcript) }

    /// Reads what was added. Returns true when the chat changed.
    @discardableResult
    public mutating func update() -> Bool {
        let before = items
        var reader = follower
        if reader.read({ consume($0) }) {
            self = ClaudeAgentChat(transcript: reader.url)
            reader = JSONLFollower(url: reader.url)
            reader.read { consume($0) }
        }
        follower = reader
        return items != before
    }

    public mutating func consume(_ line: Data) {
        guard let record = TranscriptLine.object(line), record["isMeta"] as? Bool != true else { return }
        let type = record["type"] as? String
        let uuid = record["uuid"] as? String ?? UUID().uuidString
        let date = TranscriptLine.date(record)
        let messageID = (record["message"] as? [String: Any])?["id"] as? String
        if type == "assistant" {
            for (index, block) in TranscriptLine.blocks(record).enumerated() {
                switch block["type"] as? String {
                case "text":
                    guard let text = (block["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
                    else { continue }
                    if let messageID, messageID == replyMessage, case .reply(let earlier)? = items.last?.kind {
                        items[items.count - 1].kind = .reply(Self.clip(earlier + "\n\n" + text))
                    } else {
                        items.append(ClaudeChatItem(id: "\(uuid)-\(index)", kind: .reply(Self.clip(text)), timestamp: date))
                    }
                    replyMessage = messageID
                case "tool_use":
                    guard let id = block["id"] as? String, steps[id] == nil else { continue }
                    let name = block["name"] as? String ?? "Tool"
                    let step = ClaudeToolStep(
                        id: id, tool: name,
                        summary: TranscriptLine.summary(tool: name, input: block["input"] as? [String: Any] ?? [:])
                    )
                    if case .steps(var run)? = items.last?.kind {
                        run.append(step)
                        items[items.count - 1].kind = .steps(run)
                        steps[id] = (items.count - 1, run.count - 1)
                    } else {
                        items.append(ClaudeChatItem(id: "\(uuid)-\(index)", kind: .steps([step]), timestamp: date))
                        steps[id] = (items.count - 1, 0)
                    }
                    replyMessage = nil
                default: continue
                }
            }
        } else if type == "user" {
            var texts: [String] = []
            for block in TranscriptLine.blocks(record) {
                switch block["type"] as? String {
                case "tool_result":
                    guard let id = block["tool_use_id"] as? String, let place = steps[id],
                          case .steps(var run) = items[place.item].kind else { continue }
                    run[place.step].state = block["is_error"] as? Bool == true ? .failed : .done
                    items[place.item].kind = .steps(run)
                case "text":
                    if let text = block["text"] as? String { texts.append(text) }
                default: continue
                }
            }
            let text = texts.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            replyMessage = nil
            if TranscriptLine.isInterruption(text) {
                items.append(ClaudeChatItem(id: uuid, kind: .notice("Interrupted"), timestamp: date))
            } else {
                items.append(ClaudeChatItem(id: uuid, kind: .prompt(Self.clip(text)), timestamp: date))
            }
        }
    }

    static func clip(_ text: String) -> String {
        text.count > textLimit ? String(text.prefix(textLimit)) + "\n\n…" : text
    }
}

// MARK: - The whole session

/// Everything the panel shows for one session. Call `refresh` with the paths that
/// changed (from FSEvents) or with nil to look at everything; it reads only what's new.
public struct ClaudeSessionInspector: Sendable {
    public let sessionID: String
    public let claude: URL
    private let isAlive: @Sendable (Int32) -> Bool

    private var transcript: URL?
    private var mainFollower: JSONLFollower?
    private var replay = ClaudeTaskReplay()
    private var mainTokens = 0
    private var agents: [String: ClaudeAgentTrack] = [:]
    private var metas: [String: Meta] = [:]
    private var folderTasks: ClaudeTaskList?
    private var process: Process?
    public private(set) var snapshot = ClaudeSessionSnapshot()

    public init(
        sessionID: String,
        claude: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude"),
        isAlive: @escaping @Sendable (Int32) -> Bool = { kill($0, 0) == 0 || errno == EPERM }
    ) {
        self.sessionID = sessionID
        self.claude = claude
        self.isAlive = isAlive
    }

    /// Session ids become part of paths, so nothing else gets through.
    public static func isValid(_ sessionID: String) -> Bool { UUID(uuidString: sessionID) != nil }

    public var tasksFolder: URL { claude.appendingPathComponent("tasks").appendingPathComponent(sessionID) }
    public var sessionsFolder: URL { claude.appendingPathComponent("sessions") }
    /// `projects/<project>`, once the transcript is found.
    public var projectFolder: URL? { transcript?.deletingLastPathComponent() }
    public var subagentsFolder: URL? {
        projectFolder?.appendingPathComponent(sessionID).appendingPathComponent("subagents")
    }

    /// The folders to watch. Before the transcript or the task folder exist, ~/.claude.
    public var watchedPaths: [String] {
        let tasks = claude.appendingPathComponent("tasks")
        guard let projectFolder, FileManager.default.fileExists(atPath: tasks.path) else { return [claude.path] }
        return [projectFolder.path, sessionsFolder.path, tasks.path]
    }

    public func transcript(ofAgent id: String) -> URL? {
        guard id.hasPrefix("agent-"), !id.contains("/"), !id.contains("..") else { return nil }
        return subagentsFolder?.appendingPathComponent(id + ".jsonl")
    }

    private struct Meta: Decodable, Sendable {
        let description: String?
        let agentType: String?
        let finished: Bool?
        let spawnDepth: Int?
    }

    private struct Process: Decodable, Sendable {
        let pid: Int32
        let sessionId: String
        let startedAt: Double
        let status: String?
    }

    @discardableResult
    public mutating func refresh(changed paths: [String]? = nil) -> ClaudeSessionSnapshot {
        guard Self.isValid(sessionID) else { return snapshot }
        if transcript == nil { transcript = locateTranscript() }
        guard let transcript else { return snapshot }
        let all = paths == nil
        let changed = paths ?? []
        func touched(_ folder: URL) -> Bool { all || changed.contains { $0.hasPrefix(folder.path) } }

        if all || changed.contains(transcript.path) { readMain(transcript) }
        if touched(tasksFolder) || (all || changed.contains { $0.hasSuffix("/tasks") }) {
            folderTasks = ClaudeTaskFolder(url: tasksFolder).read()
        }
        if touched(sessionsFolder) { process = currentProcess() }
        if let folder = subagentsFolder, touched(folder) {
            readAgents(folder, changed: all ? nil : changed.filter { $0.hasPrefix(folder.path) })
        }
        snapshot = makeSnapshot()
        return snapshot
    }

    private func locateTranscript() -> URL? {
        let projects = claude.appendingPathComponent("projects")
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: projects.path)) ?? []
        return folders.lazy
            .map { projects.appendingPathComponent($0).appendingPathComponent(sessionID + ".jsonl") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    private mutating func readMain(_ url: URL) {
        var reader = mainFollower ?? JSONLFollower(url: url)
        var replay = self.replay
        var tokens = mainTokens
        // Of every line only the newest reply's usage matters, so only that one is decoded.
        var lastUsage: Data?
        let restarted = reader.read { line in
            replay.consume(line)
            if !line.isRequestLog, line.contains("\"usage\"" as StaticString),
               line.contains("\"type\":\"assistant\"" as StaticString) { lastUsage = line }
        }
        if restarted {
            // A rewritten transcript: what was replayed came from the old one.
            reader = JSONLFollower(url: url)
            replay = ClaudeTaskReplay()
            lastUsage = nil
            reader.read { line in
                replay.consume(line)
                if !line.isRequestLog, line.contains("\"usage\"" as StaticString),
                   line.contains("\"type\":\"assistant\"" as StaticString) { lastUsage = line }
            }
        }
        if let lastUsage, let record = TranscriptLine.object(lastUsage), let value = TranscriptLine.tokens(record) {
            tokens = value
        }
        mainFollower = reader
        self.replay = replay
        mainTokens = tokens
    }

    private func currentProcess() -> Process? {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: sessionsFolder.path)) ?? []
        return files.filter { $0.hasSuffix(".json") }
            .compactMap { name -> Process? in
                guard let data = FileManager.default.contents(atPath: sessionsFolder.appendingPathComponent(name).path) else { return nil }
                return try? JSONDecoder().decode(Process.self, from: data)
            }
            .filter { $0.sessionId == sessionID && isAlive($0.pid) }
            .max { $0.startedAt < $1.startedAt }
    }

    private mutating func readAgents(_ folder: URL, changed: [String]?) {
        let ids: [String]
        if let changed {
            ids = Array(Set(changed.compactMap { path -> String? in
                let name = (path as NSString).lastPathComponent
                guard name.hasPrefix("agent-") else { return nil }
                if name.hasSuffix(".meta.json") { return String(name.dropLast(".meta.json".count)) }
                if name.hasSuffix(".jsonl") { return String(name.dropLast(".jsonl".count)) }
                return nil
            }))
        } else {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            ids = names.filter { $0.hasPrefix("agent-") && $0.hasSuffix(".meta.json") }
                .map { String($0.dropLast(".meta.json".count)) }
        }
        for id in ids {
            let metaURL = folder.appendingPathComponent(id + ".meta.json")
            guard let data = FileManager.default.contents(atPath: metaURL.path),
                  let meta = try? JSONDecoder().decode(Meta.self, from: data)
            else {
                if !FileManager.default.fileExists(atPath: metaURL.path) { metas[id] = nil; agents[id] = nil }
                continue
            }
            metas[id] = meta
            var track = agents[id] ?? ClaudeAgentTrack(transcript: folder.appendingPathComponent(id + ".jsonl"))
            track.update()
            agents[id] = track
        }
    }

    private func makeSnapshot() -> ClaudeSessionSnapshot {
        let processStart = process.map { Date(timeIntervalSince1970: $0.startedAt / 1000) }
        let main = ClaudeMainAgent(
            status: process == nil ? .notRunning : (process?.status == "busy" ? .working : .idle),
            tokens: mainTokens,
            started: processStart
        )
        let list = agents.compactMap { id, track -> ClaudeAgentSummary? in
            guard let meta = metas[id] else { return nil }
            let status: ClaudeAgentSummary.Status
            if meta.finished == true {
                status = .done
            } else if track.interrupted {
                status = .interrupted
            } else if let processStart, (track.last ?? .distantPast) >= processStart.addingTimeInterval(-1) {
                status = .working
            } else {
                status = .stopped
            }
            let name = [meta.description, meta.agentType].compactMap { $0 }.first { !$0.isEmpty } ?? "Agent"
            return ClaudeAgentSummary(
                id: id, name: name, kind: meta.agentType, status: status,
                started: track.started, lastActivity: track.last,
                tokens: track.tokens, toolUses: track.tools.count,
                activity: status == .working ? track.activity : nil,
                depth: max(1, meta.spawnDepth ?? 1)
            )
        }
        .sorted { ($0.started ?? .distantFuture, $0.id) < ($1.started ?? .distantFuture, $1.id) }
        return ClaudeSessionSnapshot(tasks: folderTasks ?? replay.list, main: main, agents: list, found: true)
    }
}
