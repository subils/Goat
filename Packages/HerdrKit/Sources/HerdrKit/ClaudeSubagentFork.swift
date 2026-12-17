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

    // MARK: The pane

    /// What the new pane's shell is given to type: the script, whose path and arguments
    /// come in the pane's environment (`environment`), so the line shown is short.
    public static let command = "exec /bin/sh \"$GOAT_SUBAGENT_SCRIPT\""

    public static func environment(script: URL, transcript: URL, sessionID: String, name: String, snapshot: URL?) -> [String: String] {
        [
            "GOAT_SUBAGENT_SCRIPT": script.path,
            "GOAT_SUBAGENT_TRANSCRIPT": transcript.path,
            "GOAT_SUBAGENT_SESSION": sessionID,
            "GOAT_SUBAGENT_NAME": name,
            "GOAT_SUBAGENT_SNAPSHOT": snapshot?.path ?? "",
        ]
    }

    /// Runs Claude Code in the pane, and ends with it: herdr then closes the pane.
    public static let script = #"""
    #!/bin/sh
    # Goat: a Claude Code subagent opened in Claude Code (HerdrKit ClaudeSubagentFork).
    # Written by Goat; it is replaced whenever it differs.
    transcript=$GOAT_SUBAGENT_TRANSCRIPT id=$GOAT_SUBAGENT_SESSION name=$GOAT_SUBAGENT_NAME
    snapshot=$GOAT_SUBAGENT_SNAPSHOT
    unset GOAT_SUBAGENT_SCRIPT GOAT_SUBAGENT_TRANSCRIPT GOAT_SUBAGENT_SESSION GOAT_SUBAGENT_NAME GOAT_SUBAGENT_SNAPSHOT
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

    if forked; then tidy; exec claude --resume "$id"; fi
    while :; do
        if finished || [ -z "$snapshot" ]; then
            tidy
            exec claude --resume "$transcript" --fork-session --session-id "$id" --name "$name"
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
        claude --resume "$snapshot" --fork-session --session-id "$id" --name "$name"
        kill "$watcher" 2>/dev/null
        [ -e "$reload" ] || exit 0
        rm -f "$reload"
        clear 2>/dev/null
    done
    """#
}
