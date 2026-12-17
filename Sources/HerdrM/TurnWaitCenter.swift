import AppKit
import Combine
import HerdrKit
import os

// Local addition (not upstream): Return in Claude's own input box waits for the turn to
// end (HerdrKit `TurnWait`). A plain Return pressed while Claude is surely in a turn (its
// own state in `~/.claude/sessions/<pid>.json`, its transcript and herdr all agree) is
// kept from the terminal, so the text stays in Claude's box as typed; once the turn is
// over, the user has stopped typing and that has held for a moment, Goat presses Return
// in the pane (herdr's `pane.send_keys`) and Claude takes it as a new prompt. A question
// meanwhile gets the text stashed (⌃S) and put back. Any doubt lets Return through at
// once. Off with Settings → General → "Wait for Claude's turn on Return". No other UI.
// Nothing polls: herdr's events, file events on Claude's process file and transcript, a
// key, or the one wake-up the hold asks for.

/// Keys pressed in each agent terminal, for "the user is typing". Keyed as the terminal
/// views are registered: the attach id without its kind, `<device>-<terminal>`
/// (`AttachedEntry.id`, which a move to another space keeps).
@MainActor
enum TerminalTyping {
    struct State: Equatable {
        var last: Date
        /// Typed since the last Return that went to the terminal, Ctrl-C or Ctrl-U: text
        /// may be in the input box.
        var draft: Bool
    }

    private(set) static var states: [String: State] = [:]
    static var onChange: ((String) -> Void)?

    /// The key `entry`'s terminal view records its keys under.
    static func key(_ entry: AppModel.AgentEntry) -> String { stripKind(AppModel.AttachedEntry.agent(entry).id) }

    /// One key in the terminal registered as `attachID` ("agent-…" or "terminal-…").
    /// `held`: a Return Goat kept, which submitted nothing.
    static func note(_ event: NSEvent, attachID: String?, held: Bool = false) {
        guard let key = attachID.map(stripKind) else { return }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers.contains(.command) { return } // app shortcuts; ⌘V comes as a paste
        var state = states[key] ?? State(last: .distantPast, draft: false)
        state.last = Date()
        let characters = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if event.keyCode == 36 || event.keyCode == 76 {
            // Return alone sends, or picks in a menu; ⌥ or ⇧ with it is a new line in Claude.
            if held { } else if modifiers.isDisjoint(with: [.option, .shift, .control]) { state.draft = false } else { state.draft = true }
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

    private static func set(_ state: State, _ key: String) {
        states[key] = state
        onChange?(key)
    }

    static func stripKind(_ id: String) -> String {
        for prefix in ["agent-", "terminal-"] where id.hasPrefix(prefix) { return String(id.dropFirst(prefix.count)) }
        return id
    }
}

@MainActor
final class TurnWaitCenter {
    static let shared = TurnWaitCenter()

    /// One kept Return. The terminal is the hold's key (`TerminalTyping.key`), so it
    /// follows a pane moved to another space; the pane id is looked up at each use.
    private struct Hold {
        var wait = TurnWait()
        /// When the agent was last not found (a move between snapshots); dropped after
        /// `lostAfter`.
        var missingSince: Date?
        /// When the box was last sent for (a read, a key): a hold stuck there longer than
        /// `stuckAfter` lets the next Return through.
        var busySince = Date()
    }

    /// The setting (Settings → General), on unless turned off.
    static let enabledKey = "turnWait.enabled"
    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    /// A press being decided, or a send under way, for this long is stuck (herdr slow or
    /// gone): the next Return goes straight through.
    static let stuckAfter: TimeInterval = 3

    /// How long a hold whose agent is gone (closed pane, Claude quit) is kept.
    static let lostAfter: TimeInterval = 30
    /// After a key in a held terminal, the box is read again this much later: an emptied
    /// box drops the hold.
    static let clearCheckDelay: TimeInterval = 0.4
    /// At the press, an empty-looking box right after typing may only be late to draw.
    static let pressRetry: TimeInterval = 0.08

    private var holds: [String: Hold] = [:]
    private weak var model: AppModel?
    private var sessionsWatch: AnyCancellable?
    private var watchers: [String: (session: String, source: DispatchSourceFileSystemObject)] = [:]
    private var wakes: [String: DispatchWorkItem] = [:]
    private var clearChecks: [String: DispatchWorkItem] = [:]
    /// The turn's state from each transcript, read off the main thread by `turnQueue`.
    private var turns: [String: (open: Bool?, changed: Date?)] = [:]
    private let turnQueue = DispatchQueue(label: "goat.turnWait.turns", qos: .utility)
    private let log = Logger(subsystem: "com.gsubils.goat", category: "turn-wait")

    /// Starts following the agents of `model`. Called once the window is up.
    func attach(_ model: AppModel) {
        guard self.model !== model else { return }
        self.model = model
        sessionsWatch = model.$sessions
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.evaluateAll() }
        TerminalTyping.onChange = { [weak self] key in self?.typed(key) }
        // The old prompt queue's stored prompts and homes: nothing reads them now.
        for key in ["promptQueue.queues", "promptQueue.homes"] { UserDefaults.standard.removeObject(forKey: key) }
    }

    /// Whether the terminal of `attachID` has a Return held (for tests and logs).
    func isHolding(_ attachID: String) -> Bool { holds[TerminalTyping.stripKind(attachID)] != nil }

    // MARK: The press

    /// A plain Return in the terminal registered as `attachID`. True: Goat keeps it, and
    /// the terminal must not get it.
    func interceptReturn(attachID: String?) -> Bool {
        guard Self.isEnabled else {
            for key in Array(holds.keys) { drop(key, "turned off") }
            return false
        }
        guard let attachID, attachID.hasPrefix("agent-") else { return false }
        let key = TerminalTyping.stripKind(attachID)
        let entry = entry(forTyping: key)
        if let hold = holds[key] {
            guard let entry else {
                drop(key, "agent gone")
                return false
            }
            switch hold.wait.phase {
            case .pressed, .checking:
                // Being decided, or about to be sent: once is enough. Unless it's stuck.
                guard Date().timeIntervalSince(hold.busySince) < Self.stuckAfter else {
                    drop(key, "stuck, Return let through")
                    return false
                }
                return true
            case .waiting, .settling:
                switch TurnWait.again(signals(key, entry, watch: true)) {
                case .keep:
                    return true // one Return sends it all
                case .forwardIfQuestion:
                    // A question drawn takes the Return (the hold stays for the text under
                    // it); not drawn yet, the Return would send the text mid-turn.
                    Task { await forwardIfQuestion(key) }
                    return true
                case .release:
                    drop(key, "sent by the user") // the turn is over or unsure: Return goes as usual
                    return false
                }
            }
        }
        guard let entry, Self.isClaude(entry), TurnWait.holds(signals(key, entry, watch: false)) else { return false }
        holds[key] = Hold()
        log.notice("press held \(key, privacy: .public)")
        let draft = TerminalTyping.states[key]?.draft ?? false
        Task { await checkPress(key, draft: draft) }
        return true
    }

    /// What the hold looks at. On this Mac: Claude's own state (its process file) and the
    /// transcript's turn, watched while a hold has them, else read now. Another Mac, or no
    /// session herdr knows of, leaves both unknown: nothing is held there. Reads happen
    /// only for a Return in a Claude pane, or while a Return is held.
    private func signals(_ key: String, _ entry: AppModel.AgentEntry, watch: Bool) -> TurnWaitSignals {
        var signals = TurnWaitSignals(status: entry.agent.status)
        signals.lastKeystroke = TerminalTyping.states[key]?.last
        guard entry.device.isLocal, let session = entry.agent.agentSession?.sessionID else { return signals }
        if watch {
            watchProcess(key, session: session)
            watchTranscript(key, session: session)
        }
        if let process = processes[key], process.session == session {
            signals.claude = process.state
        } else if let url = processURL(session) {
            signals.claude = ClaudeState.read(url)
        }
        // Without Claude's word (or with it saying idle) the transcript can't make a turn.
        guard let claude = signals.claude, claude != .idle else { return signals }
        if watchers[key]?.session == session, let turn = turns[key] {
            signals.turnOpen = turn.open
        } else if let url = transcriptURL(session) {
            signals.turnOpen = ClaudeTurnTracker.peek(url: url).open
        }
        return signals
    }

    private var transcriptURLs: [String: URL] = [:]

    private func transcriptURL(_ session: String) -> URL? {
        if let url = transcriptURLs[session], FileManager.default.fileExists(atPath: url.path) { return url }
        let url = Self.transcript(of: session)
        transcriptURLs[session] = url
        return url
    }

    private func forwardIfQuestion(_ key: String) async {
        guard let target = target(key) else { return }
        let box = await read(target)
        guard TurnWait.forwards(box) else {
            log.notice("kept at a question not drawn yet \(key, privacy: .public)")
            return
        }
        log.notice("forwarded to a question \(key, privacy: .public)")
        try? await press(target)
    }

    /// Reads the box to decide between holding and letting the Return through.
    private func checkPress(_ key: String, draft: Bool) async {
        var box = ClaudePromptBox.absent
        for attempt in 0..<3 {
            guard holds[key]?.wait.phase == .pressed, let target = target(key) else { return }
            box = await read(target)
            guard holds[key]?.wait.phase == .pressed else { return }
            if box == .empty, draft, attempt < 2 {
                try? await Task.sleep(for: .seconds(Self.pressRetry))
                continue
            }
            break
        }
        switch TurnWait.verdict(box) {
        case .arm:
            holds[key]?.wait.armed()
            log.notice("armed \(key, privacy: .public)")
            evaluate(key)
        case .pass:
            holds[key] = nil
            log.notice("press passed \(key, privacy: .public) box \(String(describing: box), privacy: .public)")
            if let target = target(key) { try? await press(target) }
        }
    }

    // MARK: Deciding

    private func evaluateAll() {
        for key in holds.keys { evaluate(key) }
    }

    private func typed(_ key: String) {
        guard let hold = holds[key] else { return }
        evaluate(key)
        // Emptied by hand (⌃U, ⌃C, backspace, Esc twice): the hold goes with it.
        switch hold.wait.phase {
        case .waiting, .settling: break
        case .pressed, .checking: return
        }
        clearChecks[key]?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            Task { await self.checkCleared(key) }
        }
        clearChecks[key] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.clearCheckDelay, execute: work)
    }

    private func checkCleared(_ key: String) async {
        // Stashed for a question, the box is empty on purpose.
        guard let hold = holds[key], !hold.wait.stashed else { return }
        guard hold.wait.phase == .waiting || isSettling(hold.wait.phase), let target = target(key) else { return }
        let box = await read(target)
        guard let now = holds[key], !now.wait.stashed, now.wait.phase == .waiting || isSettling(now.wait.phase) else { return }
        if box == .empty { drop(key, "box emptied") }
    }

    private func isSettling(_ phase: TurnWait.Phase) -> Bool {
        if case .settling = phase { return true }
        return false
    }

    private func evaluate(_ key: String) {
        guard var hold = holds[key] else { return }
        guard Self.isEnabled else { drop(key, "turned off"); return }
        let now = Date()
        guard let entry = entry(forTyping: key) else {
            let since = hold.missingSince ?? now
            if now.timeIntervalSince(since) >= Self.lostAfter { drop(key, "agent gone"); return }
            hold.missingSince = since
            holds[key] = hold
            wake(key, at: since.addingTimeInterval(Self.lostAfter))
            return
        }
        hold.missingSince = nil
        let action = hold.wait.step(signals(key, entry, watch: true), now: now)
        holds[key] = hold
        switch action {
        case .none: wakes.removeValue(forKey: key)?.cancel()
        case .wake(let date): wake(key, at: date)
        case .check:
            wakes.removeValue(forKey: key)?.cancel()
            holds[key]?.busySince = now
            Task { await send(key) }
        case .stash:
            holds[key]?.busySince = now
            Task { await stash(key) }
        case .restore:
            holds[key]?.busySince = now
            Task { await restore(key) }
        }
    }

    /// Claude asks something with the held text in its box, which keeps the question from
    /// being answered: ⌃S puts the text in Claude's stash meanwhile.
    private func stash(_ key: String) async {
        guard holds[key]?.wait.phase == .checking, let target = target(key) else { return }
        let box = await read(target)
        guard holds[key]?.wait.phase == .checking else { return }
        var didStash = false
        if TurnWait.stashes(box) {
            do {
                try await target.service.sendKeys(paneID: target.pane, keys: ["ctrl+s"])
                didStash = true
                log.notice("stashed for a question \(key, privacy: .public)")
            } catch {
                log.error("stash failed \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        holds[key]?.wait.stashDone(didStash)
    }

    /// The question is answered: ⌃S on the empty box brings the text back.
    private func restore(_ key: String) async {
        guard holds[key]?.wait.phase == .checking, let target = target(key) else { return }
        let box = await read(target)
        guard holds[key]?.wait.phase == .checking else { return }
        switch TurnWait.restore(box) {
        case .press:
            do {
                try await target.service.sendKeys(paneID: target.pane, keys: ["ctrl+s"])
                log.notice("restored after the question \(key, privacy: .public)")
                holds[key]?.wait.restoreDone(true)
            } catch {
                holds[key]?.wait.restoreDone(false)
                wake(key, at: Date().addingTimeInterval(TurnWait.recheck))
                return
            }
        case .keepTyped:
            log.notice("new text typed over the stash \(key, privacy: .public)")
            holds[key]?.wait.restoreDone(true)
        case .later:
            holds[key]?.wait.restoreDone(false)
            wake(key, at: Date().addingTimeInterval(TurnWait.recheck))
            return
        }
        evaluate(key)
    }

    /// The turn is over: reads the box once more and presses Return if the text is there.
    private func send(_ key: String) async {
        guard holds[key]?.wait.phase == .checking, let target = target(key) else { return }
        let box = await read(target)
        guard holds[key]?.wait.phase == .checking else { return }
        switch TurnWait.atSend(box) {
        case .send:
            do {
                try await press(target)
                drop(key, "sent")
            } catch {
                log.error("send failed \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
                holds[key]?.wait.checked()
                wake(key, at: Date().addingTimeInterval(TurnWait.recheck))
            }
        case .disarm:
            drop(key, "box empty at the end of the turn")
        case .wait:
            if holds[key]?.wait.boxNotReady(now: Date()) == true {
                drop(key, "no box to send from")
                return
            }
            log.notice("not yet \(key, privacy: .public) box \(String(describing: box), privacy: .public)")
            wake(key, at: Date().addingTimeInterval(TurnWait.recheck))
        }
    }

    private func drop(_ key: String, _ why: String) {
        guard holds.removeValue(forKey: key) != nil else { return }
        log.notice("released \(key, privacy: .public): \(why, privacy: .public)")
        wakes.removeValue(forKey: key)?.cancel()
        clearChecks.removeValue(forKey: key)?.cancel()
        stopWatching(key)
        stopWatchingProcess(key)
    }

    private func wake(_ key: String, at date: Date) {
        wakes[key]?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.evaluate(key) }
        wakes[key] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.05, date.timeIntervalSinceNow), execute: work)
    }

    // MARK: The pane

    private struct Target {
        let service: HerdrService
        let pane: String
    }

    private func target(_ key: String) -> Target? {
        guard let model, let entry = entry(forTyping: key) else { return nil }
        return Target(service: model.service(for: entry.device), pane: entry.agent.paneID)
    }

    private func read(_ target: Target) async -> ClaudePromptBox {
        guard let screen = try? await target.service.readPaneScreen(paneID: target.pane) else { return .absent }
        return ClaudePromptBox.read(screen)
    }

    private func press(_ target: Target) async throws {
        try await target.service.sendKeys(paneID: target.pane, keys: ["enter"])
    }

    static func isClaude(_ entry: AppModel.AgentEntry) -> Bool {
        ["claude", "claude-code"].contains(entry.agent.agent.lowercased())
    }

    private func entry(forTyping key: String) -> AppModel.AgentEntry? {
        guard let model else { return nil }
        for (deviceID, state) in model.sessions {
            guard let device = model.device(deviceID) else { continue }
            for agent in state.agents {
                let entry = model.agentEntry(device: device, agent: agent)
                if TerminalTyping.key(entry) == key { return entry }
            }
        }
        return nil
    }

    // MARK: Claude's process file

    private var processes: [String: (session: String, source: DispatchSourceFileSystemObject, state: ClaudeState?)] = [:]
    private var processURLs: [String: URL] = [:]
    private static let processFolder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/sessions")

    /// The live process file of `session`, found once and kept while it's there.
    private func processURL(_ session: String) -> URL? {
        if let url = processURLs[session], FileManager.default.fileExists(atPath: url.path) { return url }
        let url = ClaudeState.file(of: session, in: Self.processFolder)
        processURLs[session] = url
        return url
    }

    /// Follows Claude's own state while a Return is held. Claude rewrites the small file
    /// in place when its state changes; it goes when the process ends.
    private func watchProcess(_ key: String, session: String) {
        if let current = processes[key], current.session == session { return }
        stopWatchingProcess(key)
        guard let url = processURL(session) else { return }
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .extend, .delete, .rename], queue: .main
        )
        source.setEventHandler { [weak self, weak source] in
            MainActor.assumeIsolated {
                guard let self, let source, self.processes[key]?.source === source else { return }
                if source.data.contains(.delete) || source.data.contains(.rename) {
                    self.stopWatchingProcess(key)
                    self.processURLs[session] = nil
                } else {
                    let state = ClaudeState.read(url)
                    guard state != self.processes[key]?.state else { return }
                    self.processes[key]?.state = state
                }
                self.evaluate(key)
            }
        }
        source.setCancelHandler { Darwin.close(descriptor) }
        processes[key] = (session, source, ClaudeState.read(url))
        source.resume()
    }

    private func stopWatchingProcess(_ key: String) {
        processes.removeValue(forKey: key)?.source.cancel()
    }

    // MARK: The transcript

    /// Follows the end of the session's transcript while a Return is held. The lines are
    /// read and parsed on `turnQueue` (the tracker lives there alone); the main thread
    /// gets the turn's state. A new session in the same terminal (/clear) starts over.
    private func watchTranscript(_ key: String, session: String) {
        if let current = watchers[key], current.session == session { return }
        stopWatching(key)
        guard let url = transcriptURL(session) else { return }
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let box = TrackerBox()
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .extend, .delete, .rename], queue: turnQueue
        )
        let read: @Sendable (Bool) -> Void = { [weak self, weak source] rewritten in
            // On turnQueue.
            if rewritten || box.tracker == nil { box.tracker = ClaudeTurnTracker(url: url) }
            guard var tracker = box.tracker else { return }
            tracker.update()
            box.tracker = tracker
            let turn = (open: tracker.open, changed: tracker.changed)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let source, self.watchers[key]?.source === source else { return }
                    self.turns[key] = turn
                    self.evaluate(key)
                }
            }
        }
        source.setEventHandler { [weak self, weak source] in
            guard let events = source?.data else { return }
            if events.contains(.delete) || events.contains(.rename) {
                // Rewritten or moved: start over on the next look.
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, let source, self.watchers[key]?.source === source else { return }
                        self.stopWatching(key)
                        self.evaluate(key)
                    }
                }
            } else {
                read(false)
            }
        }
        source.setCancelHandler { Darwin.close(descriptor) }
        watchers[key] = (session, source)
        source.resume()
        turnQueue.async { read(true) }
    }

    private func stopWatching(_ key: String) {
        watchers.removeValue(forKey: key)?.source.cancel()
        turns[key] = nil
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
}

/// The transcript's tracker, touched only on the center's `turnQueue`.
private final class TrackerBox: @unchecked Sendable {
    var tracker: ClaudeTurnTracker?
}
