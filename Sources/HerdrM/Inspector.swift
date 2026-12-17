import CoreServices
import HerdrKit
import SwiftUI

// Local addition (not upstream): the right panel's data. For the Claude session on
// screen it keeps the task list, the subagents and the chats of the subagents that are
// open. FSEvents says what changed and only that is read again. While the panel is
// hidden, or the selection isn't a Claude agent on this Mac, nothing is watched.

enum InspectorDefaults {
    /// The cards, for every Claude session. Off is the plain Claude Code view.
    static let visibleKey = "inspector.visible"
    /// Per session: how the cards tile the window, which are folded and which closed.
    /// (The column layout before tiling used "inspector.sessionLayouts"; it is not read.)
    static let layoutsKey = "inspector.tileLayouts"
}

/// Local addition: the panel's on/off for Claude Code itself. The `goat-panel` mod
/// (Integrations/claude-code-mod) reads it in Goat's panes and, while it says on, hides
/// Claude's own agent rows, which the Agents card already shows. Written when the
/// setting changes and `false` at quit; `GOAT_PANEL_FILE` points a test copy elsewhere.
enum ClaudePanelSignal {
    static var url: URL {
        if let path = ProcessInfo.processInfo.environment["GOAT_PANEL_FILE"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HerdrM/claude-panel.json")
    }

    static func write(_ enabled: Bool) {
        let url = url
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data("{ \"enabled\": \(enabled) }\n".utf8).write(to: url, options: .atomic)
    }
}

enum InspectorSection: String, CaseIterable, Codable, Sendable {
    case tasks, agents

    var title: LocalizedStringKey { self == .tasks ? "Tasks" : "Agents" }
    var symbol: String { self == .tasks ? "checklist" : "person.2" }
    var card: TileCard { self == .tasks ? .tasks : .agents }
}

/// The layouts of the 200 sessions last changed, without their chats. A session left
/// as it started stores nothing.
struct InspectorSessionPreferences {
    var defaults: UserDefaults = .standard
    static let limit = 200

    private struct Entry: Codable {
        var layout: TileLayout
        var at: Double
    }

    private func all() -> [String: Entry] {
        guard let data = defaults.data(forKey: InspectorDefaults.layoutsKey) else { return [:] }
        return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
    }

    func layout(_ session: String) -> TileLayout {
        all()[session]?.layout ?? .standard
    }

    func set(_ layout: TileLayout, for session: String) {
        let layout = layout.withoutChats
        var all = self.all()
        all[session] = layout == .standard ? nil : Entry(layout: layout, at: Date().timeIntervalSince1970)
        if all.count > Self.limit {
            for (key, _) in all.sorted(by: { $0.value.at < $1.value.at }).prefix(all.count - Self.limit) { all[key] = nil }
        }
        defaults.set(try? JSONEncoder().encode(all), forKey: InspectorDefaults.layoutsKey)
    }
}

extension AppModel {
    /// The session the panel is for: the selected agent's, when it's Claude on this Mac.
    /// Other machines keep their transcripts on their own disk.
    var inspectableClaudeSession: String? {
        guard isClaudeHistorySelected, let entry = selectedEntry, entry.device.isLocal,
              let id = entry.agent.agentSession?.sessionID, ClaudeSessionInspector.isValid(id)
        else { return nil }
        return id
    }

    /// Puts the keyboard back in the selected agent's terminal.
    func focusSelectedTerminal() {
        if let selected = selectedAttachedEntry { AttachViewRegistry.focus(selected.id) }
    }
}

@MainActor
final class InspectorModel: ObservableObject {
    /// Chats open at once; a new one past this closes the oldest.
    static let maximumChats = 3

    @Published private(set) var sessionID: String?
    @Published private(set) var snapshot = ClaudeSessionSnapshot()
    /// What Tasks and Agents list: open work, what finished in the last five minutes and
    /// the rest folded (HerdrKit `RecentWork`).
    @Published private(set) var work = RecentSessionWork()
    @Published private(set) var chats: [String: [ClaudeChatItem]] = [:]
    /// How the cards tile the window, as shown: without Tasks or Agents while they have
    /// nothing to show. The open chats are the chat cards in it.
    @Published private(set) var layout = TileLayout.standard
    /// A layout to spring to, asked for from outside the cards.
    @Published private(set) var layoutRequest: InspectorLayoutRequest?
    /// Cards hidden with ✕ that still have something to show: the bar offers them back.
    @Published private(set) var dismissed: Set<TileCard> = []

    private let worker = InspectorWorker()
    private var preferences = InspectorSessionPreferences()
    /// The session's arrangement with every card in it, shown or not, so a card that
    /// comes back finds its place.
    private var arranged = TileLayout.standard
    /// Each session's arrangement this run, chats included, so going back finds it as it was.
    private var sessionLayouts: [String: TileLayout] = [:]
    /// Tasks and Agents out of the layout now (nothing to show, or ✕).
    private var hidden: Set<TileCard> = Set(TileLayout.automatic)
    /// Per session, this run: whether Tasks and Agents have something to show.
    private var presence: [String: [TileCard: CardPresence]] = [:]
    private var snapshots: [String: ClaudeSessionSnapshot] = [:]
    /// The session's first read is still to come: what it finds shows at once.
    private var awaitingFirstRead = false
    private var presenceWake: DispatchWorkItem?
    /// Per session, this run: when each task and subagent was first seen finished.
    private var clocks: [String: RecentSessionClock] = [:]
    /// The one timer for the lists: when the next finished item crosses five minutes.
    private var foldWake: DispatchWorkItem?

    /// Subagents whose chat is open, in the order they were opened.
    var chatAgentIDs: [String] { layout.chats }

    init() {
        worker.onUpdate = { [weak self] update in
            MainActor.assumeIsolated { self?.apply(update) }
        }
    }

    deinit { worker.stop() }

    func agent(_ id: String) -> ClaudeAgentSummary? { snapshot.agents.first { $0.id == id } }

    /// Starts following `sessionID`; nil stops watching altogether.
    ///
    /// A session seen before this run shows as it was at once. One not seen yet keeps
    /// the cards as they are until its first read (a few milliseconds), so going from a
    /// session with cards to another with cards never folds them away and back.
    func follow(_ sessionID: String?) {
        guard sessionID != self.sessionID else { return }
        // It runs inside a SwiftUI update (the host's onChange), where every published
        // write re-runs the view graph at once: write only what changes.
        self.sessionID = sessionID
        if !chats.isEmpty { chats = [:] }
        if layoutRequest != nil { layoutRequest = nil }
        presenceWake?.cancel()
        foldWake?.cancel()
        guard let sessionID else {
            if snapshot != ClaudeSessionSnapshot() { snapshot = ClaudeSessionSnapshot() }
            if work != RecentSessionWork() { work = RecentSessionWork() }
            worker.follow(nil, chats: [])
            return
        }
        // Every card is in the arrangement; a layout from before cards came and went may
        // have had one closed for good.
        arranged = (sessionLayouts[sessionID] ?? preferences.layout(sessionID)).restoring(Set(TileLayout.automatic))
        if let known = snapshots[sessionID] {
            if snapshot != known { snapshot = known }
            awaitingFirstRead = false
            // Time went on while it was away: what finished since then may have folded.
            refreshWork(sessionID, now: Date(), immediate: true)
            let state = visibleNow(sessionID, now: Date())
            hidden = state.hidden
            if dismissed != state.dismissed { dismissed = state.dismissed }
        } else {
            awaitingFirstRead = true
            if hidden.count == TileLayout.automatic.count {
                if snapshot != ClaudeSessionSnapshot() { snapshot = ClaudeSessionSnapshot() }
                if work != RecentSessionWork() { work = RecentSessionWork() }
            }
        }
        let next = arranged.hiding(hidden)
        if layout != next { layout = next }
        worker.follow(sessionID, chats: layout.chats)
    }

    /// ✕ on Tasks or Agents: hidden in this session until something new turns up.
    func dismiss(_ card: TileCard) {
        guard let sessionID, TileLayout.automatic.contains(card) else { return }
        presence[sessionID, default: [:]][card, default: CardPresence()].dismiss()
        refreshVisibility()
    }

    /// The layout with `agentID`'s chat opened, or closed when it's open. Opening one
    /// past the limit closes the oldest.
    func togglingChat(_ agentID: String) -> TileLayout {
        let card = TileCard.chat(agentID)
        if layout.contains(card) { return layout.removing(card) }
        var next = layout
        for old in layout.chats.prefix(max(0, layout.chats.count + 1 - Self.maximumChats)) { next = next.removing(.chat(old)) }
        next = next.reopening(card)
        // The terminal and its chats side by side get equal widths.
        return next.sharingEvenly(with: card, among: Set([.terminal] + next.cards.filter(\.isChat)))
    }

    func setLayout(_ layout: TileLayout) {
        guard let sessionID, layout != self.layout else { return }
        let chatsChanged = layout.chats != self.layout.chats
        self.layout = layout
        arranged = layout.restoring(hidden)
        sessionLayouts[sessionID] = arranged
        preferences.set(arranged, for: sessionID)
        if chatsChanged {
            chats = chats.filter { layout.chats.contains($0.key) }
            worker.set(chats: layout.chats)
        }
    }

    /// Brings back a card hidden with ✕, springing into place as if done on the cards.
    func reopen(_ card: TileCard) {
        guard let sessionID, !layout.contains(card) else { return }
        presence[sessionID, default: [:]][card, default: CardPresence()].restore()
        refreshVisibility()
    }

    private func apply(_ update: InspectorWorker.Update) {
        guard update.session == sessionID else { return }
        if let snapshot = update.snapshot {
            if snapshot != self.snapshot { self.snapshot = snapshot }
            snapshots[update.session] = snapshot
            let first = awaitingFirstRead
            awaitingFirstRead = false
            let now = Date()
            clocks[update.session, default: RecentSessionClock()].observe(snapshot, now: now)
            refreshWork(update.session, now: now, immediate: first)
            refreshVisibility()
        }
        for (agent, items) in update.chats where layout.chats.contains(agent) && chats[agent] != items {
            chats[agent] = items
        }
    }

    // MARK: Cards that come and go

    /// The lists as they are at `now`, and whether each card has something to show: open
    /// work or something finished in the last five minutes (the user's order: only what
    /// is under way and what just ended). A card whose work all finished earlier hides.
    /// One timer wakes this again when the next finished item crosses five minutes.
    private func refreshWork(_ session: String, now: Date, immediate: Bool) {
        let snapshot = snapshots[session] ?? ClaudeSessionSnapshot()
        let next = (clocks[session] ?? RecentSessionClock()).work(snapshot, now: now)
        if session == sessionID, next != work { work = next }
        var cards = presence[session] ?? [:]
        cards[.tasks, default: CardPresence()].update(
            Set(next.tasks.shown.map { "\($0.id)|\($0.subject)" }), now: now, immediate: immediate)
        cards[.agents, default: CardPresence()].update(Set(next.agents.shown.map(\.id)), now: now, immediate: immediate)
        presence[session] = cards
        guard session == sessionID else { return }
        foldWake?.cancel()
        foldWake = nil
        if let due = next.nextChange {
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.sessionID == session else { return }
                self.refreshWork(session, now: Date(), immediate: false)
                self.refreshVisibility()
            }
            foldWake = work
            // A hair past the mark, so the item is past it when the timer fires.
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0.02, due.timeIntervalSince(now) + 0.01), execute: work)
        }
    }

    private func visibleNow(_ session: String, now: Date) -> (hidden: Set<TileCard>, dismissed: Set<TileCard>, due: Date?) {
        let cards = presence[session] ?? [:]
        var hidden: Set<TileCard> = []
        var dismissed: Set<TileCard> = []
        var due: Date?
        for card in TileLayout.automatic {
            let presence = cards[card] ?? CardPresence()
            if !presence.shown(now: now) { hidden.insert(card) }
            if presence.isDismissedWithContent { dismissed.insert(card) }
            if let next = presence.due(now: now) { due = min(due ?? next, next) }
        }
        return (hidden, dismissed, due)
    }

    /// Tasks and Agents in or out as they have something to show; a change springs.
    private func refreshVisibility() {
        guard let sessionID, !awaitingFirstRead else { return }
        let now = Date()
        let state = visibleNow(sessionID, now: now)
        if dismissed != state.dismissed { dismissed = state.dismissed }
        presenceWake?.cancel()
        if let due = state.due {
            let work = DispatchWorkItem { [weak self] in self?.refreshVisibility() }
            presenceWake = work
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0.02, due.timeIntervalSince(now)), execute: work)
        }
        guard state.hidden != hidden else { return }
        hidden = state.hidden
        let next = arranged.hiding(hidden)
        if next != layout { layoutRequest = InspectorLayoutRequest(layout: next) }
    }
}

/// Reads on its own queue and hands finished snapshots to the main thread.
final class InspectorWorker: @unchecked Sendable {
    struct Update: Sendable {
        let session: String
        let snapshot: ClaudeSessionSnapshot?
        let chats: [String: [ClaudeChatItem]]
    }

    var onUpdate: ((Update) -> Void)?

    private let queue = DispatchQueue(label: "goat.inspector", qos: .utility)
    // Only touched on `queue`.
    private var inspector: ClaudeSessionInspector?
    private var readers: [String: (url: URL, chat: ClaudeAgentChat)] = [:]
    /// The chats asked for; one whose transcript can't be found yet waits here.
    private var wanted: [String] = []
    private var stream: FSEventStreamRef?
    private var streamPaths: [String] = []

    deinit { if let stream { Self.stop(stream) } }

    /// Stops watching for good, on the worker's queue: the stream lets go of the worker.
    func stop() {
        queue.async { [self] in
            if let stream { Self.stop(stream); self.stream = nil; streamPaths = [] }
            inspector = nil
            readers = [:]
        }
    }

    func follow(_ session: String?, chats: [String]) {
        queue.async { [self] in
            readers = [:]
            wanted = chats
            if let stream { Self.stop(stream); self.stream = nil; streamPaths = [] }
            guard let session else { inspector = nil; return }
            // FSEvents reports real paths, so compare against the resolved folder.
            let claude = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".claude").resolvingSymlinksInPath()
            inspector = ClaudeSessionInspector(sessionID: session, claude: claude)
            refresh(nil)
        }
    }

    func set(chats: [String]) {
        queue.async { [self] in
            wanted = chats
            readers = readers.filter { chats.contains($0.key) }
            let opened = openWanted()
            guard let session = inspector?.sessionID, !opened.isEmpty else { return }
            deliver(Update(session: session, snapshot: nil, chats: opened))
        }
    }

    /// Opens the wanted chats that aren't open yet; returns what they hold.
    private func openWanted() -> [String: [ClaudeChatItem]] {
        var opened: [String: [ClaudeChatItem]] = [:]
        for agent in wanted where readers[agent] == nil {
            guard let url = inspector?.transcript(ofAgent: agent) else { continue }
            var chat = ClaudeAgentChat(transcript: url)
            chat.update()
            readers[agent] = (url, chat)
            opened[agent] = chat.items
        }
        return opened
    }

    private func refresh(_ paths: [String]?) {
        guard var inspector else { return }
        let before = inspector.snapshot
        let snapshot = inspector.refresh(changed: paths)
        self.inspector = inspector
        var chats = openWanted()
        for (agent, reader) in readers where chats[agent] == nil && (paths == nil || paths!.contains(reader.url.path)) {
            var chat = reader.chat
            if chat.update() || paths == nil { chats[agent] = chat.items }
            readers[agent] = (reader.url, chat)
        }
        if inspector.watchedPaths != streamPaths { watch(inspector.watchedPaths) }
        if snapshot != before || !chats.isEmpty || paths == nil {
            deliver(Update(session: inspector.sessionID, snapshot: snapshot, chats: chats))
        }
    }

    /// The model drops an update for a session it has since left.
    private func deliver(_ update: Update) {
        DispatchQueue.main.async { [weak self] in self?.onUpdate?(update) }
    }

    // MARK: FSEvents

    private func watch(_ paths: [String]) {
        if let stream { Self.stop(stream); self.stream = nil }
        streamPaths = paths
        guard !paths.isEmpty else { return }
        // The stream holds the worker for as long as it lives, so a callback already on
        // its way never finds it freed; `stop()` (from the model's deinit) ends the stream.
        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        context.retain = { info in
            guard let info else { return nil }
            _ = Unmanaged<InspectorWorker>.fromOpaque(info).retain()
            return info
        }
        context.release = { info in
            guard let info else { return }
            Unmanaged<InspectorWorker>.fromOpaque(info).release()
        }
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info, let paths = unsafeBitCast(paths, to: NSArray.self) as? [String] else { return }
            let worker = Unmanaged<InspectorWorker>.fromOpaque(info).takeUnretainedValue()
            let rescan = (0..<count).contains { index in
                let flag = flags[index]
                return flag & FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs) != 0
                    || flag & FSEventStreamEventFlags(kFSEventStreamEventFlagRootChanged) != 0
            }
            worker.changed(rescan ? nil : paths)
        }
        guard let stream = FSEventStreamCreate(
            nil, callback, &context, paths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.15,
            FSEventStreamCreateFlags(
                kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer
            )
        ) else { return }
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
        self.stream = stream
    }

    /// On `queue`, from the stream. ~/.claude is watched whole only until the session's
    /// own folders exist, so most events here concern this session.
    private func changed(_ paths: [String]?) {
        guard let inspector else { return }
        guard let paths else { refresh(nil); return }
        let claude = inspector.claude.path
        let relevant = paths.filter { path in
            path.contains(inspector.sessionID) || path.hasPrefix(claude + "/sessions")
                || path == claude + "/tasks" || path == claude + "/projects"
        }
        if !relevant.isEmpty { refresh(relevant) }
    }

    private static func stop(_ stream: FSEventStreamRef) {
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}

// MARK: - Formatting

enum InspectorFormat {
    /// "830", "45.2k", "1.3M", as Claude Code writes them.
    static func tokens(_ count: Int) -> String {
        switch count {
        case ..<1_000: return "\(count)"
        case ..<1_000_000: return String(format: "%.1fk", Double(count) / 1_000).replacingOccurrences(of: ".0k", with: "k")
        default: return String(format: "%.1fM", Double(count) / 1_000_000).replacingOccurrences(of: ".0M", with: "M")
        }
    }

    /// "45s", "2m 10s", "1h 3m".
    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.down))
        if total < 60 { return "\(total)s" }
        if total < 3600 { return "\(total / 60)m \(total % 60)s" }
        return "\(total / 3600)h \((total % 3600) / 60)m"
    }

    static func status(_ status: ClaudeAgentSummary.Status) -> String {
        switch status {
        case .working: return String(localized: "Working")
        case .done: return String(localized: "Done")
        case .interrupted: return String(localized: "Interrupted")
        case .stopped: return String(localized: "Stopped")
        }
    }

    /// "2m 10s · 12 tools · 45.2k tokens", with the status first when asked.
    static func details(_ agent: ClaudeAgentSummary, now: Date = Date(), includeStatus: Bool = false) -> String {
        var parts: [String] = []
        if includeStatus { parts.append(status(agent.status)) }
        if let elapsed = agent.elapsed(now: now) { parts.append(duration(elapsed)) }
        if agent.toolUses > 0 { parts.append(agent.toolUses == 1 ? "1 tool" : "\(agent.toolUses) tools") }
        if agent.tokens > 0 { parts.append("\(tokens(agent.tokens)) tokens") }
        return parts.joined(separator: " · ")
    }
}
