import AppKit
import Combine
import HerdrKit

// Local addition (not upstream): Goat's prompt queue, per agent. HerdrKit's
// `PromptQueue` decides; this gathers what it looks at (herdr's agent state, the end of
// the Claude transcript, keys pressed in the agent's terminal), hands prompts over with
// herdr's `agent.prompt` (bracketed paste and Enter in one go, refused at a question),
// and keeps the queues between launches. Nothing polls: herdr's events, a file event on
// the transcript, a key, or the one wake-up the queue asks for.

/// Which queue: a Claude session's (it follows the session from pane to pane), or a
/// pane's for other agents.
struct PromptQueueKey: Hashable, Codable, RawRepresentable {
    let rawValue: String

    init(rawValue: String) { self.rawValue = rawValue }

    init(_ entry: AppModel.AgentEntry) {
        if let session = entry.agent.agentSession?.sessionID {
            rawValue = "claude:" + session
        } else {
            rawValue = "pane:\(entry.device.id.uuidString):\(entry.agent.paneID)"
        }
    }

    var claudeSession: String? { rawValue.hasPrefix("claude:") ? String(rawValue.dropFirst(7)) : nil }
}

enum PromptQueueDefaults {
    static let queuesKey = "promptQueue.queues"
}

/// Keys pressed in each agent terminal, for the queue's "you're typing" hold. Keyed by
/// the attach id without its kind, `<device>-<pane>`.
@MainActor
enum TerminalTyping {
    struct State: Equatable {
        var last: Date
        /// Typed since the last Return, Ctrl-C or Ctrl-U: a draft may be in the input box.
        var draft: Bool
    }

    private(set) static var states: [String: State] = [:]
    static var onChange: ((String) -> Void)?

    static func key(device: UUID, pane: String) -> String { "\(device.uuidString)-\(pane)" }

    /// One key in the terminal registered as `attachID` ("agent-…" or "terminal-…").
    static func note(_ event: NSEvent, attachID: String?) {
        guard let key = attachID.map(stripKind) else { return }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers.contains(.command) { return } // app shortcuts; ⌘V comes as a paste
        var state = states[key] ?? State(last: .distantPast, draft: false)
        state.last = Date()
        let characters = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if event.keyCode == 36 || event.keyCode == 76 {
            state.draft = false // Return: sent, or a menu choice
        } else if modifiers.contains(.control), characters == "c" || characters == "u" {
            state.draft = false // cleared
        } else if !modifiers.contains(.control), let typed = event.characters, typed.unicodeScalars.contains(where: {
            !CharacterSet.controlCharacters.contains($0) && !(0xF700...0xF8FF).contains($0.value)
        }) {
            state.draft = true
        }
        set(state, key)
    }

    static func notePaste(attachID: String?) {
        guard let key = attachID.map(stripKind) else { return }
        set(State(last: Date(), draft: true), key)
    }

    /// The agent started a turn after the keys: whatever was typed went with it.
    static func clearDraft(_ key: String) {
        guard var state = states[key], state.draft else { return }
        state.draft = false
        states[key] = state
    }

    private static func set(_ state: State, _ key: String) {
        states[key] = state
        onChange?(key)
    }

    private static func stripKind(_ id: String) -> String {
        for prefix in ["agent-", "terminal-"] where id.hasPrefix(prefix) { return String(id.dropFirst(prefix.count)) }
        return id
    }
}

@MainActor
final class PromptQueueCenter: ObservableObject {
    static let shared = PromptQueueCenter()

    @Published private(set) var queues: [PromptQueueKey: PromptQueue] = [:]
    /// Why each queue holds, as last seen; nil when it would send.
    @Published private(set) var holds: [PromptQueueKey: PromptQueueHold] = [:]
    /// The queue whose card is open, if any (the pill, or ⌘⏎).
    @Published private(set) var openKey: PromptQueueKey?

    private weak var model: AppModel?
    private var sessionsWatch: AnyCancellable?
    private var trackers: [PromptQueueKey: ClaudeTurnTracker] = [:]
    private var watchers: [PromptQueueKey: DispatchSourceFileSystemObject] = [:]
    private var wakes: [PromptQueueKey: DispatchWorkItem] = [:]
    private var lastStatus: [PromptQueueKey: AgentStatus] = [:]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    /// Starts following the agents of `model`. Called once the window is up.
    func attach(_ model: AppModel) {
        guard self.model !== model else { return }
        self.model = model
        sessionsWatch = model.$sessions
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.evaluateAll() }
        TerminalTyping.onChange = { [weak self] key in self?.typed(key) }
        evaluateAll()
    }

    func toggle(_ key: PromptQueueKey) {
        openKey = openKey == key ? nil : key
        if openKey == nil { model?.focusSelectedTerminal() }
    }

    func close() {
        openKey = nil
        model?.focusSelectedTerminal()
    }

    func queue(_ key: PromptQueueKey) -> PromptQueue { queues[key] ?? PromptQueue() }
    /// Prompts waiting (the one being handed over no longer counts).
    func count(_ key: PromptQueueKey) -> Int { queues[key]?.items.count ?? 0 }

    // MARK: Editing

    func add(_ text: String, to key: PromptQueueKey) { mutate(key) { $0.add(text) } }
    func edit(_ id: UUID, text: String, in key: PromptQueueKey) { mutate(key) { $0.edit(id, text: text) } }
    func remove(_ id: UUID, from key: PromptQueueKey) { mutate(key) { $0.remove(id) } }
    func move(_ id: UUID, to index: Int, in key: PromptQueueKey) { mutate(key) { $0.move(id, to: index) } }
    func pause(_ key: PromptQueueKey) { mutate(key) { $0.paused = true } }
    func resume(_ key: PromptQueueKey) {
        // Resuming over a draft in the terminal means "send anyway": the draft is the user's.
        if let entry = entry(for: key) { TerminalTyping.clearDraft(TerminalTyping.key(device: entry.device.id, pane: entry.agent.paneID)) }
        mutate(key) { $0.resume() }
    }

    private func mutate(_ key: PromptQueueKey, _ change: (inout PromptQueue) -> Void) {
        var queue = self.queue(key)
        change(&queue)
        queues[key] = queue
        save()
        evaluate(key)
    }

    // MARK: Deciding

    private func evaluateAll() {
        for key in queues.keys { evaluate(key) }
    }

    private func typed(_ typingKey: String) {
        for key in queues.keys {
            guard let entry = entry(for: key),
                  TerminalTyping.key(device: entry.device.id, pane: entry.agent.paneID) == typingKey else { continue }
            evaluate(key)
        }
    }

    private func entry(for key: PromptQueueKey) -> AppModel.AgentEntry? {
        guard let model else { return nil }
        for (deviceID, state) in model.sessions {
            guard let device = model.device(deviceID) else { continue }
            for agent in state.agents {
                let entry = model.agentEntry(device: device, agent: agent)
                if PromptQueueKey(entry) == key { return entry }
            }
        }
        return nil
    }

    private func evaluate(_ key: PromptQueueKey) {
        guard var queue = queues[key] else { return }
        if queue.isEmpty {
            stopWatching(key)
            queues[key] = nil
            holds[key] = nil
            save()
            return
        }
        let now = Date()
        let entry = entry(for: key)
        var signals = PromptQueueSignals(status: entry?.agent.status ?? .unknown)
        if let entry {
            let typingKey = TerminalTyping.key(device: entry.device.id, pane: entry.agent.paneID)
            // Idle (or at a question) to working after keys: what was typed went in.
            if signals.status == .working, lastStatus[key].map({ $0 != .working }) == true {
                TerminalTyping.clearDraft(typingKey)
            }
            lastStatus[key] = signals.status
            if let typing = TerminalTyping.states[typingKey] {
                signals.lastKeystroke = typing.last
                signals.draft = typing.draft
            }
            if entry.device.isLocal, let session = key.claudeSession {
                watchTranscript(key, session: session)
                if let tracker = trackers[key] {
                    signals.turnOpen = tracker.open
                    signals.transcriptChanged = tracker.changed
                }
            }
        }
        let action = queue.step(signals, now: now)
        let hold = queue.hold(signals, now: now)
        if queues[key] != queue { queues[key] = queue }
        if holds[key] != hold { holds[key] = hold }
        switch action {
        case .none: wakes[key]?.cancel()
        case .wake(let date): wake(key, at: date)
        case .send(let prompt):
            save()
            guard let entry, let model else {
                mutateSent(key) { $0.sendFailed(blocked: false) }
                return
            }
            let service = model.service(for: entry.device)
            let pane = entry.agent.paneID
            Task { [weak self] in
                do {
                    try await service.prompt(target: pane, text: prompt.text)
                } catch {
                    let blocked: Bool = if case HerdrError.rpc(let code, _) = error { code == "agent_blocked" } else { false }
                    await MainActor.run { self?.mutateSent(key) { $0.sendFailed(blocked: blocked) } }
                }
            }
            // Look again in a moment for the agent taking it.
            wake(key, at: now.addingTimeInterval(PromptQueue.confirmWithin + 0.1))
        }
    }

    private func mutateSent(_ key: PromptQueueKey, _ change: (inout PromptQueue) -> Void) {
        guard var queue = queues[key] else { return }
        change(&queue)
        queues[key] = queue
        save()
        evaluate(key)
    }

    private func wake(_ key: PromptQueueKey, at date: Date) {
        wakes[key]?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.evaluate(key) }
        wakes[key] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.05, date.timeIntervalSinceNow), execute: work)
    }

    // MARK: The transcript

    private func watchTranscript(_ key: PromptQueueKey, session: String) {
        if trackers[key] == nil {
            guard let url = Self.transcript(of: session) else { return }
            var tracker = ClaudeTurnTracker(url: url)
            tracker.update()
            trackers[key] = tracker
        }
        guard watchers[key] == nil, let url = trackers[key]?.url else { return }
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .extend, .delete, .rename], queue: .main
        )
        source.setEventHandler { [weak self, weak source] in
            guard let self else { return }
            MainActor.assumeIsolated {
                if let events = source?.data, events.contains(.delete) || events.contains(.rename) {
                    // Rewritten or moved: start over on the next look.
                    self.stopWatching(key)
                } else if var tracker = self.trackers[key], tracker.update() {
                    self.trackers[key] = tracker
                }
                self.evaluate(key)
            }
        }
        source.setCancelHandler { Darwin.close(descriptor) }
        source.resume()
        watchers[key] = source
    }

    private func stopWatching(_ key: PromptQueueKey) {
        watchers.removeValue(forKey: key)?.cancel()
        trackers[key] = nil
        wakes.removeValue(forKey: key)?.cancel()
    }

    /// `~/.claude/projects/<folder>/<session>.jsonl`, wherever it is.
    static func transcript(of session: String) -> URL? {
        guard ClaudeSessionInspector.isValid(session) else { return nil }
        let projects = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: projects.path)) ?? []
        return folders.lazy
            .map { projects.appendingPathComponent($0).appendingPathComponent(session + ".jsonl") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    // MARK: Keeping

    private func load() {
        guard let data = defaults.data(forKey: PromptQueueDefaults.queuesKey),
              let stored = try? JSONDecoder().decode([String: PromptQueue].self, from: data) else { return }
        queues = Dictionary(uniqueKeysWithValues: stored.map { (PromptQueueKey(rawValue: $0.key), $0.value) })
    }

    private func save() {
        let stored = Dictionary(uniqueKeysWithValues: queues.compactMap { key, queue -> (String, PromptQueue)? in
            let kept = queue.stored
            return kept.items.isEmpty ? nil : (key.rawValue, kept)
        })
        if stored.isEmpty {
            defaults.removeObject(forKey: PromptQueueDefaults.queuesKey)
        } else {
            defaults.set(try? JSONEncoder().encode(stored), forKey: PromptQueueDefaults.queuesKey)
        }
    }
}
