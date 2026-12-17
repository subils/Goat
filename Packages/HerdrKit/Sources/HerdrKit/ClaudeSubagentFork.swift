import CryptoKit
import Foundation

// Local addition (not upstream): a Claude Code subagent opened in Claude Code itself.
//
// Clicking a subagent in the Agents card splits the main agent's pane in herdr and runs
// Claude Code there on the subagent's transcript, `claude --resume <transcript>
// --fork-session`: the real Claude Code view of what main asked it and how it worked,
// and a prompt to go on talking to it. Checked with Claude Code 2.1.351:
//
// - `--resume <agent id>` finds nothing; `--resume <path to agent-<id>.jsonl>` opens it,
//   but without `--fork-session` it runs under the parent's session id (a second
//   process claiming main's session, writing into the subagents folder). So always a
//   fork, under an id of our own (`--session-id`), the same one for a subagent every time
//   (`sessionID(session:agent:)`): Goat finds the pane by it, and after a message has been
//   sent there, opening it again resumes that conversation.
// - A fork writes nothing until a message is sent, so a subagent only looked at leaves
//   no session behind and nothing in /resume. One talked to is a real session and stays,
//   named after the subagent.
// - A resume is a snapshot. A transcript cut mid-call opens with "Interrupted · What
//   should Claude do instead?", which a working subagent isn't, so while it works Goat
//   opens a copy without the calls still waiting for their result (`settled`), in the
//   temporary folder, removed when the pane closes. When the subagent finishes the
//   script opens the finished transcript in its place, unless something was sent.
// - Claude Code's own live view of a running subagent (the agents list under the
//   prompt, "↓ to manage", enter) exists only inside main's own process, in main's
//   pane, and goes once the subagent finishes; no CLI command opens it elsewhere.
//   (`claude agents` and `claude attach` are for background sessions, not subagents.)
// - The fork asks for permission as main does: the script runs a plain `claude`, which
//   knows nothing of how main was started (a shell alias or function adding
//   `--dangerously-skip-permissions`, say), and would fall back to the settings' default
//   mode. So main's own permission flags are read from its process (`mainArguments`,
//   `permissionArguments`) and passed on (`GOAT_SUBAGENT_FLAGS`).
public enum ClaudeSubagentFork {
    /// The session id of `agent`'s fork in `session`: a version-8 UUID from a hash, the
    /// same every time.
    public static func sessionID(session: String, agent: String) -> String {
        var bytes = Array(SHA256.hash(data: Data("goat-subagent|\(session)|\(agent)".utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x80
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        let hex = bytes.map { String(format: "%02x", $0) }.joined()
        let parts = [0..<8, 8..<12, 12..<16, 16..<20, 20..<32].map { range in
            String(hex[hex.index(hex.startIndex, offsetBy: range.lowerBound)..<hex.index(hex.startIndex, offsetBy: range.upperBound)])
        }
        return parts.joined(separator: "-")
    }

    /// `projects/<project>/<session>/subagents/<agent>.jsonl`, if it is there.
    public static func transcript(session: String, agent: String, claude: URL) -> URL? {
        guard ClaudeSessionInspector.isValid(session), agent.hasPrefix("agent-"),
              !agent.contains("/"), !agent.contains("..") else { return nil }
        let projects = claude.appendingPathComponent("projects")
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: projects.path)) ?? []
        return folders.lazy
            .map { projects.appendingPathComponent($0).appendingPathComponent(session)
                .appendingPathComponent("subagents").appendingPathComponent(agent + ".jsonl") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// The transcript without the assistant records whose tool calls have no result yet:
    /// what a working subagent has done so far, ending where Claude Code would otherwise
    /// see an interruption.
    public static func settled(_ transcript: Data) -> Data {
        let lines = transcript.split(separator: 0x0A, omittingEmptySubsequences: false)
        var answered: Set<String> = []
        for line in lines where line.contains("\"tool_result\"" as StaticString) {
            guard let record = TranscriptLine.object(Data(line)), record["type"] as? String == "user" else { continue }
            for block in TranscriptLine.blocks(record) where block["type"] as? String == "tool_result" {
                if let id = block["tool_use_id"] as? String { answered.insert(id) }
            }
        }
        var kept: [Data.SubSequence] = []
        for line in lines {
            if line.contains("\"tool_use\"" as StaticString),
               let record = TranscriptLine.object(Data(line)), record["type"] as? String == "assistant",
               TranscriptLine.blocks(record).contains(where: { block in
                   block["type"] as? String == "tool_use" && !answered.contains(block["id"] as? String ?? "")
               }) {
                continue
            }
            kept.append(line)
        }
        return Data(kept.joined(separator: [0x0A]))
    }

    // MARK: Main's permission flags

    /// Flags that say how Claude Code asks for permission; anything else main was started
    /// with (its prompt, `--resume`, `--name`, the model) stays main's.
    static let permissionSwitches: Set<String> = ["--dangerously-skip-permissions", "--allow-dangerously-skip-permissions"]
    static let permissionValued: Set<String> = ["--permission-mode"]
    /// These take every argument up to the next flag (Claude Code's `<values...>`).
    static let permissionLists: Set<String> = [
        "--allowedTools", "--allowed-tools", "--disallowedTools", "--disallowed-tools", "--add-dir",
    ]

    /// The permission flags in a Claude Code command line (`argv` without the program),
    /// in their order, with their values.
    public static func permissionArguments(from arguments: [String]) -> [String] {
        var kept: [String] = []
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            index += 1
            if argument == "--" { break }
            let name = argument.split(separator: "=", maxSplits: 1).first.map(String.init) ?? argument
            if permissionSwitches.contains(argument) {
                kept.append(argument)
            } else if permissionValued.contains(name) || permissionLists.contains(name) {
                kept.append(argument)
                guard name == argument else { continue }  // `--flag=value`
                if permissionValued.contains(name) {
                    if index < arguments.count { kept.append(arguments[index]); index += 1 }
                } else {
                    while index < arguments.count, !arguments[index].hasPrefix("-") {
                        kept.append(arguments[index]); index += 1
                    }
                }
            }
        }
        return kept
    }

    /// The command line of the live Claude Code process running `session`, without the
    /// program: `sessions/<pid>.json` names the process, the kernel its arguments.
    public static func mainArguments(session: String, claude: URL) -> [String]? {
        guard ClaudeSessionInspector.isValid(session) else { return nil }
        struct Entry: Decodable { let pid: Int32; let sessionId: String; let startedAt: Double? }
        let folder = claude.appendingPathComponent("sessions")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let entry = names.filter { $0.hasSuffix(".json") }
            .compactMap { name -> Entry? in
                guard let data = FileManager.default.contents(atPath: folder.appendingPathComponent(name).path) else { return nil }
                return try? JSONDecoder().decode(Entry.self, from: data)
            }
            .filter { $0.sessionId == session && $0.pid > 0 && kill($0.pid, 0) == 0 }
            .max { ($0.startedAt ?? 0) < ($1.startedAt ?? 0) }
        guard let entry, let arguments = ProcessArguments.of(entry.pid), !arguments.isEmpty else { return nil }
        return Array(arguments.dropFirst())
    }

    /// Arguments as one line for `sh`, each in single quotes.
    public static func shellQuoted(_ arguments: [String]) -> String {
        arguments.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ")
    }

    // MARK: The pane

    /// What the new pane's shell is given to type: the script, whose path and arguments
    /// come in the pane's environment (`environment`), so the line shown is short.
    public static let command = "exec /bin/sh \"$GOAT_SUBAGENT_SCRIPT\""

    /// `flags` are main's permission flags (`permissionArguments`), given to every
    /// `claude` the script runs.
    public static func environment(
        script: URL, transcript: URL, sessionID: String, name: String, snapshot: URL?, flags: [String] = []
    ) -> [String: String] {
        [
            "GOAT_SUBAGENT_SCRIPT": script.path,
            "GOAT_SUBAGENT_TRANSCRIPT": transcript.path,
            "GOAT_SUBAGENT_SESSION": sessionID,
            "GOAT_SUBAGENT_NAME": name,
            "GOAT_SUBAGENT_SNAPSHOT": snapshot?.path ?? "",
            "GOAT_SUBAGENT_FLAGS": shellQuoted(flags),
        ]
    }

    /// Runs Claude Code in the pane, and ends with it: herdr then closes the pane.
    public static let script = #"""
    #!/bin/sh
    # Goat: a Claude Code subagent opened in Claude Code (HerdrKit ClaudeSubagentFork).
    # Written by Goat; it is replaced whenever it differs.
    transcript=$GOAT_SUBAGENT_TRANSCRIPT id=$GOAT_SUBAGENT_SESSION name=$GOAT_SUBAGENT_NAME
    snapshot=$GOAT_SUBAGENT_SNAPSHOT
    # Main's permission flags, quoted by Goat, become "$@" for every claude below.
    eval "set -- $GOAT_SUBAGENT_FLAGS"
    unset GOAT_SUBAGENT_SCRIPT GOAT_SUBAGENT_TRANSCRIPT GOAT_SUBAGENT_SESSION GOAT_SUBAGENT_NAME GOAT_SUBAGENT_SNAPSHOT GOAT_SUBAGENT_FLAGS
    meta="${transcript%.jsonl}.meta.json"
    root="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects"
    reload="${TMPDIR:-/tmp}/goat-subagent-$id.reload"

    finished() { grep -q '"finished": *true' "$meta" 2>/dev/null; }
    # Something was sent in the fork: it is a session of its own now.
    forked() { ls "$root"/*/"$id.jsonl" >/dev/null 2>&1; }
    tidy() { [ -n "$snapshot" ] && rm -f "$snapshot"; rm -f "$reload"; }
    trap tidy EXIT
    trap 'exit 129' HUP
    trap 'exit 143' TERM

    if forked; then tidy; exec claude --resume "$id" "$@"; fi
    while :; do
        if finished || [ -z "$snapshot" ]; then
            tidy
            exec claude --resume "$transcript" --fork-session --session-id "$id" --name "$name" "$@"
        fi
        # Still working: what it has done so far, opened again once it finishes.
        shell=$$
        (
            while kill -0 "$shell" 2>/dev/null; do
                if finished; then
                    forked || { : > "$reload"; pkill -TERM -f -- "--session-id $id"; }
                    exit 0
                fi
                sleep 1
            done
        ) &
        watcher=$!
        claude --resume "$snapshot" --fork-session --session-id "$id" --name "$name" "$@"
        kill "$watcher" 2>/dev/null
        [ -e "$reload" ] || exit 0
        rm -f "$reload"
        clear 2>/dev/null
    done
    """#
}

/// A process's command line, as the kernel keeps it (`KERN_PROCARGS2`): only for the
/// user's own processes.
public enum ProcessArguments {
    public static func of(_ pid: Int32) -> [String]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        // argc, the executable's path, padding NULs, then argc NUL-terminated arguments.
        let argc = buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        var index = MemoryLayout<Int32>.size
        while index < size, buffer[index] != 0 { index += 1 }
        while index < size, buffer[index] == 0 { index += 1 }
        var arguments: [String] = []
        while arguments.count < argc, index < size {
            let start = index
            while index < size, buffer[index] != 0 { index += 1 }
            arguments.append(String(decoding: buffer[start..<index], as: UTF8.self))
            index += 1
        }
        return arguments.count == argc ? arguments : nil
    }
}
