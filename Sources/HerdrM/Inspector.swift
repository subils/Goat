import Combine
import CoreServices
import HerdrKit
import SwiftUI

// Local addition (not upstream): the right panel's data. For the Claude session on
// screen it keeps the task list and the subagents. FSEvents says what changed and only that is read again. While the panel is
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
    case tasks, agents, usage

    init?(_ card: TileCard) {
        switch card {
        case .terminal: return nil
        case .tasks: self = .tasks
        case .agents: self = .agents
        case .usage: self = .usage
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .tasks: "Tasks"
        case .agents: "Agents"
        case .usage: "Usage"
        }
    }

    var symbol: String {
        switch self {
        case .tasks: "checklist"
        case .agents: "person.2"
        case .usage: "gauge.with.dots.needle.33percent"
        }
    }

    var card: TileCard {
        switch self {
        case .tasks: .tasks
        case .agents: .agents
        case .usage: .usage
        }
    }
}

/// The layouts of the 200 sessions last changed. A session left as it started stores
/// nothing.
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
    /// Other machines keep their transcripts on their own disk. A subagent opened beside
    /// its main (SubagentPanes.swift) shows main's cards.
    var inspectableClaudeSession: String? {
        guard isClaudeHistorySelected, let entry = selectedEntry, entry.device.isLocal,
              let id = entry.agent.agentSession?.sessionID, ClaudeSessionInspector.isValid(id)
        else { return nil }
        return subagentPanes.links[id]?.session ?? id
    }

    /// Puts the keyboard back in the selected agent's terminal.
    func focusSelectedTerminal() {
        if let selected = selectedAttachedEntry { AttachViewRegistry.focus(selected.id) }
    }
}

@MainActor
final class InspectorModel: ObservableObject {
    @Published private(set) var sessionID: String?
    @Published private(set) var snapshot = ClaudeSessionSnapshot()
    /// What Tasks and Agents list: open work, what finished in the last five minutes and
    /// the rest folded (HerdrKit `RecentWork`).
    @Published private(set) var work = RecentSessionWork()
    /// How the cards tile the window, as shown: without Tasks or Agents while they have
    /// nothing to show.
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
    /// Each session's arrangement this run, so going back finds it as it was.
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
    /// Whether the usage file has something to show. Not per session: the same figures
    /// for every one, but ✕ hides the card in one session only.
    private var hasUsage = false
    private var usageWatch: AnyCancellable?

    init(usage: ClaudeUsageWatcher? = nil) {
        worker.onUpdate = { [weak self] update in
            MainActor.assumeIsolated { self?.apply(update) }
        }
        guard let usage else { return }
        usage.start()
        hasUsage = usage.usage != nil
        usageWatch = usage.$usage.map { $0 != nil }.removeDuplicates().dropFirst().sink { [weak self] has in
            MainActor.assumeIsolated { self?.usageChanged(has) }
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
        if layoutRequest != nil { layoutRequest = nil }
        presenceWake?.cancel()
        foldWake?.cancel()
        guard let sessionID else {
            if snapshot != ClaudeSessionSnapshot() { snapshot = ClaudeSessionSnapshot() }
            if work != RecentSessionWork() { work = RecentSessionWork() }
            worker.follow(nil)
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
        worker.follow(sessionID)
    }

    /// ✕ on Tasks or Agents: hidden in this session until something new turns up.
    func dismiss(_ card: TileCard) {
        guard let sessionID, TileLayout.automatic.contains(card) else { return }
        presence[sessionID, default: [:]][card, default: CardPresence()].dismiss()
        refreshVisibility()
    }

    func setLayout(_ layout: TileLayout) {
        guard let sessionID, layout != self.layout else { return }
        self.layout = layout
        arranged = layout.restoring(hidden)
        sessionLayouts[sessionID] = arranged
        preferences.set(arranged, for: sessionID)
    }

    /// Brings back a card hidden with ✕, springing into place as if done on the cards.
    func reopen(_ card: TileCard) {
        guard let sessionID, !layout.contains(card) else { return }
        presence[sessionID, default: [:]][card, default: CardPresence()].restore()
        refreshVisibility()
    }

    private func apply(_ update: InspectorWorker.Update) {
        guard update.session == sessionID else { return }
        let snapshot = update.snapshot
        if snapshot != self.snapshot { self.snapshot = snapshot }
        snapshots[update.session] = snapshot
        let first = awaitingFirstRead
        awaitingFirstRead = false
        let now = Date()
        clocks[update.session, default: RecentSessionClock()].observe(snapshot, now: now)
        refreshWork(update.session, now: now, immediate: first)
        refreshVisibility()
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
        // The file comes and goes rarely, and never half-written: no wait.
        cards[.usage, default: CardPresence()].update(hasUsage ? ["usage"] : [], now: now, immediate: true)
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

    /// The usage file appeared or went: Usage in or out, in the session on screen now and
    /// in the others when they're next shown.
    private func usageChanged(_ has: Bool) {
        hasUsage = has
        for session in presence.keys {
            presence[session]?[.usage, default: CardPresence()].update(has ? ["usage"] : [], now: Date(), immediate: true)
        }
        refreshVisibility()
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
        let snapshot: ClaudeSessionSnapshot
    }

    var onUpdate: ((Update) -> Void)?

    private let queue = DispatchQueue(label: "goat.inspector", qos: .utility)
    // Only touched on `queue`.
    private var inspector: ClaudeSessionInspector?
    private var stream: FSEventStreamRef?
    private var streamPaths: [String] = []

    deinit { if let stream { Self.stop(stream) } }

    /// Stops watching for good, on the worker's queue: the stream lets go of the worker.
    func stop() {
        queue.async { [self] in
            if let stream { Self.stop(stream); self.stream = nil; streamPaths = [] }
            inspector = nil
        }
    }

    func follow(_ session: String?) {
        queue.async { [self] in
            if let stream { Self.stop(stream); self.stream = nil; streamPaths = [] }
            guard let session else { inspector = nil; return }
            // FSEvents reports real paths, so compare against the resolved folder.
            let claude = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".claude").resolvingSymlinksInPath()
            inspector = ClaudeSessionInspector(sessionID: session, claude: claude)
            refresh(nil)
        }
    }

    private func refresh(_ paths: [String]?) {
        guard var inspector else { return }
        let before = inspector.snapshot
        let snapshot = inspector.refresh(changed: paths)
        self.inspector = inspector
        if inspector.watchedPaths != streamPaths { watch(inspector.watchedPaths) }
        if snapshot != before || paths == nil {
            deliver(Update(session: inspector.sessionID, snapshot: snapshot))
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
