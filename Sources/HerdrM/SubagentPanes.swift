import Foundation
import HerdrKit

// Local addition (not upstream): a subagent from the Agents card, opened in Claude Code
// itself. A click splits the main agent's pane in herdr and runs Claude Code there on a
// fork of the subagent's transcript (HerdrKit `ClaudeSubagentFork`, which says why it is
// done this way): what main asked it and how it worked, drawn by Claude Code, with its
// prompt to go on talking. The same click, or the ✕ in the pane's header, closes it.
//
// The pane is found again by its Claude session, which herdr reports for the pane: the
// fork's id is the same for a subagent every time. Until herdr has reported it, the pane
// just split stands in (`opening`). Which fork belongs to which subagent is kept between
// launches (`links`), so a fork's pane goes by the subagent's name and, while it is
// selected, the cards stay main's.

struct SubagentPanes: Equatable {
    struct Link: Codable, Equatable {
        /// The main session, and the subagent in it.
        let session: String
        let agent: String
        let name: String
        var at: Double
    }

    static let key = "subagentPanes.links"
    static let limit = 200

    /// By fork session id.
    private(set) var links: [String: Link]
    /// Panes split this run, by fork id, until herdr reports their session.
    var opening: [String: PaneRef] = [:]
    /// Forks on their way: a second click meanwhile does nothing.
    var starting: Set<String> = []

    init(defaults: UserDefaults = .standard) {
        links = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([String: Link].self, from: $0) } ?? [:]
    }

    mutating func link(_ fork: String, _ link: Link, defaults: UserDefaults = .standard) {
        guard links[fork].map({ $0.session != link.session || $0.agent != link.agent || $0.name != link.name }) ?? true else { return }
        links[fork] = link
        if links.count > Self.limit {
            for (key, _) in links.sorted(by: { $0.value.at < $1.value.at }).prefix(links.count - Self.limit) { links[key] = nil }
        }
        defaults.set(try? JSONEncoder().encode(links), forKey: Self.key)
    }
}

/// The script the pane runs and a working subagent's transcript so far.
enum SubagentPaneFiles {
    /// Application Support/HerdrM/goat-subagent.sh, written when it isn't what this
    /// build carries.
    static func script() throws -> URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HerdrM/goat-subagent.sh")
        let data = Data(ClaudeSubagentFork.script.utf8)
        if (try? Data(contentsOf: url)) != data {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        }
        return url
    }

    /// Main's permission flags (`ClaudeSubagentFork.permissionArguments`), read off the
    /// main thread; none when its process can't be found.
    static func permissionFlags(of session: String, claude: URL) async -> [String] {
        await Task.detached(priority: .userInitiated) {
            ClaudeSubagentFork.permissionArguments(
                from: ClaudeSubagentFork.mainArguments(session: session, claude: claude) ?? [])
        }.value
    }

    /// The temporary folder for snapshots. The pane's script removes its own when the
    /// pane closes; one left by a crash goes after a day.
    private static var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Goat-subagents", isDirectory: true)
    }

    /// The transcript as far as it is settled (`ClaudeSubagentFork.settled`), read and
    /// written off the main thread.
    static func snapshot(of transcript: URL, fork: String) async throws -> URL {
        let folder = folder
        return try await Task.detached(priority: .userInitiated) {
            let manager = FileManager.default
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            let old = Date().addingTimeInterval(-86_400)
            for file in (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
                if let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, date < old {
                    try? manager.removeItem(at: file)
                }
            }
            let url = folder.appendingPathComponent(fork + ".jsonl")
            try ClaudeSubagentFork.settled(Data(contentsOf: transcript)).write(to: url, options: .atomic)
            return url
        }.value
    }
}

extension AppModel {
    private var claudeFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude").resolvingSymlinksInPath()
    }

    /// The local Claude agent running `session`.
    func claudeAgent(session: String) -> AgentEntry? {
        for device in devices where device.isLocal {
            if let agent = self.session(device.id).agents.first(where: { $0.agentSession?.sessionID == session }) {
                return agentEntry(device: device, agent: agent)
            }
        }
        return nil
    }

    /// The pane showing `agent` of `session` in Claude Code, if one is open.
    func subagentPane(session: String, agent: String) -> PaneRef? {
        let fork = ClaudeSubagentFork.sessionID(session: session, agent: agent)
        if let entry = claudeAgent(session: fork) { return entry.ref }
        guard let ref = subagentPanes.opening[fork],
              self.session(ref.deviceID).panes.contains(where: { $0.paneID == ref.paneID }) else { return nil }
        return ref
    }

    /// What a pane shows, when it is a subagent opened from the Agents card.
    func subagentLink(of ref: PaneRef) -> SubagentPanes.Link? {
        if let id = session(ref.deviceID).agents.first(where: { $0.paneID == ref.paneID })?.agentSession?.sessionID,
           let link = subagentPanes.links[id] {
            return link
        }
        guard let fork = subagentPanes.opening.first(where: { $0.value == ref })?.key else { return nil }
        return subagentPanes.links[fork]
    }

    /// The Agents card's click: `agent` of the session on screen opened in Claude Code
    /// beside main, or closed when it is open.
    func toggleSubagentPane(_ agent: ClaudeAgentSummary) {
        guard let session = inspectableClaudeSession, let main = claudeAgent(session: session) else { return }
        let fork = ClaudeSubagentFork.sessionID(session: session, agent: agent.id)
        if let open = subagentPane(session: session, agent: agent.id) {
            closeSubagentPane(open, of: SubagentPanes.Link(session: session, agent: agent.id, name: agent.name, at: 0))
            return
        }
        guard !subagentPanes.starting.contains(fork) else { return }
        guard let transcript = ClaudeSubagentFork.transcript(session: session, agent: agent.id, claude: claudeFolder) else {
            actionError = String(localized: "Claude Code hasn't written this agent's conversation yet.")
            return
        }
        subagentPanes.link(fork, SubagentPanes.Link(
            session: session, agent: agent.id, name: agent.name, at: Date().timeIntervalSince1970))
        subagentPanes.opening = subagentPanes.opening.filter { opening in
            self.session(opening.value.deviceID).panes.contains { $0.paneID == opening.value.paneID }
        }
        subagentPanes.starting.insert(fork)
        let device = main.device
        let service = service(for: device)
        let working = agent.status == .working
        let claude = claudeFolder
        Task { @MainActor [weak self] in
            defer { self?.subagentPanes.starting.remove(fork) }
            do {
                let script = try SubagentPaneFiles.script()
                // A working subagent opens as far as it has got, without the call it is in.
                let snapshot = working ? try await SubagentPaneFiles.snapshot(of: transcript, fork: fork) : nil
                // The fork asks for permission as main does (main's own flags, from its process).
                let flags = await SubagentPaneFiles.permissionFlags(of: session, claude: claude)
                let environment = ClaudeSubagentFork.environment(
                    script: script, transcript: transcript, sessionID: fork, name: agent.name, snapshot: snapshot,
                    flags: flags)
                let paneID = try await service.splitPane(
                    paneID: main.ref.paneID, direction: .right, cwd: main.agent.cwd, environment: environment)
                self?.subagentPanes.opening[fork] = PaneRef(deviceID: device.id, paneID: paneID)
                try await service.runCommand(paneID: paneID, command: ClaudeSubagentFork.command)
                guard let self else { return }
                await self.refresh(device.id)
                self.refreshTabLayout(TabRef(deviceID: device.id, tabID: main.agent.tabID))
            } catch {
                self?.actionError = self?.actionErrorMessage(error, device: device)
            }
        }
    }

    /// Closes a subagent's pane; the keyboard goes back to main when it was there.
    func closeSubagentPane(_ ref: PaneRef, of link: SubagentPanes.Link) {
        closePane(ref, selectAfter: claudeAgent(session: link.session)?.ref)
    }
}
