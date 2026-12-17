#if DEBUG
import AppKit
import HerdrKit
import SwiftUI

// Local addition, Debug builds only: renders the floating cards, a subagent open in a
// pane beside main, a card being carried and frame-by-frame layout changes to PNG files, in light and dark, from made-up data, then quits. Nothing appears
// on screen (no Dock icon, an invisible window off every display) and nothing is read
// from ~/.claude. The terminal in the split is a picture of one: Ghostty draws with
// Metal, which a window capture doesn't see.
//
//   GOAT_INSPECTOR_SNAPSHOT=/some/folder build.noindex/Build/Products/Debug/Goat.app/Contents/MacOS/Goat
//   (GOAT_INSPECTOR_SNAPSHOT_ONLY=lists for Tasks' and Agents' lists alone, =usage for the
//   Usage card alone; add
//   `-interface.scale "<real>1.8</real>"` to see another interface size without saving it)
enum InspectorSnapshots {
    static func runIfRequested() {
        guard let folder = ProcessInfo.processInfo.environment["GOAT_INSPECTOR_SNAPSHOT"], !folder.isEmpty else { return }
        MainActor.assumeIsolated { render(to: URL(fileURLWithPath: folder, isDirectory: true)) }
        exit(0)
    }

    @MainActor
    private static func render(to folder: URL) {
        NSApplication.shared.setActivationPolicy(.prohibited)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = Sample(now: Date())
        let wide = CGSize(width: 1440, height: 860)
        // GOAT_INSPECTOR_SNAPSHOT_ONLY=lists: only Tasks' and Agents' lists and their films.
        if ProcessInfo.processInfo.environment["GOAT_INSPECTOR_SNAPSHOT_ONLY"] == "usage" {
            let film = folder.appendingPathComponent("film", isDirectory: true)
            try? FileManager.default.createDirectory(at: film, withIntermediateDirectories: true)
            usage(data, to: folder, film: film, wide)
            return
        }
        if ProcessInfo.processInfo.environment["GOAT_INSPECTOR_SNAPSHOT_ONLY"] == "lists" {
            let film = folder.appendingPathComponent("film", isDirectory: true)
            try? FileManager.default.createDirectory(at: film, withIntermediateDirectories: true)
            lists(to: folder, film: film, wide)
            return
        }
        let side = TileLayout.standard.moving(.tasks, to: .edge(.agents, .left))
        // Carrying Agents from beside Tasks to under it, the way the user tried it.
        let under = point(in: side.removing(.agents), wide, card: .tasks) { CGPoint(x: $0.midX + 20, y: $0.maxY - 70) }
        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            shot(scene(data, layout: .standard, still: InspectorStill(hoveredHandle: 1)), wide, dark, folder, "tiles-stacked-\(suffix)")
            shot(scene(data, layout: side), wide, dark, folder, "tiles-side-\(suffix)")
            shot(scene(data, layout: side, still: InspectorStill(drag: (.agents, under))), wide, dark, folder, "tiles-drag-\(suffix)")
            shot(panesScene(data), wide, dark, folder, "tiles-panes-\(suffix)")
            shot(scene(data, layout: TileLayout.standard.hiding(Set(TileLayout.automatic))), wide, dark, folder, "tiles-nothing-\(suffix)")
            shot(scene(data, layout: TileLayout.standard.hiding([.agents])), wide, dark, folder, "tiles-tasks-only-\(suffix)")
            shot(scene(data, layout: TileLayout.standard.togglingFold(.tasks)), wide, dark, folder, "tiles-folded-\(suffix)")
            shot(scene(ClaudeSessionSnapshot(main: .init(status: .idle, tokens: 12_400), found: true), layout: .standard),
                 CGSize(width: 1200, height: 700), dark, folder, "tiles-empty-\(suffix)")
        }
        // Motion, frame by frame, in light: each change from the layout before it.
        let both = Set(TileLayout.automatic)
        let film = folder.appendingPathComponent("film", isDirectory: true)
        try? FileManager.default.createDirectory(at: film, withIntermediateDirectories: true)
        let steps: [(String, TileLayout, TileLayout)] = [
            ("stack", side, TileLayout.standard),
            ("close", TileLayout.standard, TileLayout.standard.removing(.tasks)),
            ("reopen", TileLayout.standard.removing(.tasks), TileLayout.standard),
            ("fold", TileLayout.standard, TileLayout.standard.togglingFold(.tasks)),
            ("resize", TileLayout.standard, TileLayout.standard.resizing([], shares: [0.6, 0.4])),
            // Cards that come and go with what they show.
            ("appear", TileLayout.standard.hiding(both), TileLayout.standard),
            ("disappear", TileLayout.standard, TileLayout.standard.hiding(both)),
            ("tasks-appear", TileLayout.standard.hiding(both), TileLayout.standard.hiding([.agents])),
            ("agents-appear", TileLayout.standard.hiding([.agents]), TileLayout.standard),
        ]
        for (name, from, to) in steps { filmed(data, from: from, to: to, wide, folder: film, name: name) }
        // A whole carry: picked up, over Tasks' lower edge, over the terminal's left,
        // back under Tasks, let go there.
        let terminalLeft = point(in: side.removing(.agents), wide, card: .terminal) { CGPoint(x: $0.minX + 60, y: $0.midY) }
        carried(data, side, card: .agents, path: [under, terminalLeft, under], wide, folder: film)
        lists(to: folder, film: film, wide)
        usage(data, to: folder, film: film, wide)
    }

    // MARK: Usage

    @MainActor
    private static func usage(_ data: Sample, to folder: URL, film: URL, _ size: CGSize) {
        let now = data.now
        func usage(_ five: Double, _ week: Double, updated: TimeInterval = -60) -> ClaudeUsage {
            ClaudeUsage(
                fiveHour: .init(percent: five, resetsAt: now.addingTimeInterval(2 * 3_600 + 7 * 60 - 1)),
                week: .init(percent: week, resetsAt: now.addingTimeInterval(2 * 86_400 + 5 * 3_600)),
                updatedAt: now.addingTimeInterval(updated)
            )
        }
        let calm = usage(36, 72.5)
        let high = usage(86, 97)
        let stale = usage(36, 72.5, updated: -25 * 60)
        let partial = ClaudeUsage(fiveHour: nil, week: .init(percent: 4, resetsAt: now.addingTimeInterval(6 * 86_400)), updatedAt: now)
        let alone = TileLayout.standard.hiding([.tasks, .agents])
        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            shot(scene(data, layout: .standard, usage: calm), size, dark, folder, "usage-stacked-\(suffix)")
            shot(scene(data, layout: .standard, usage: high), size, dark, folder, "usage-high-\(suffix)")
            shot(scene(data, layout: .standard, usage: stale), size, dark, folder, "usage-stale-\(suffix)")
            shot(scene(data, layout: .standard, usage: partial), size, dark, folder, "usage-partial-\(suffix)")
            // Alone beside the terminal: the narrow strip, calm, high and stale.
            shot(scene(data, layout: alone, usage: calm), size, dark, folder, "usage-strip-\(suffix)")
            shot(scene(data, layout: alone, usage: high), size, dark, folder, "usage-strip-high-\(suffix)")
            shot(scene(data, layout: alone, usage: stale), size, dark, folder, "usage-strip-stale-\(suffix)")
            shot(scene(data, layout: alone, usage: partial), size, dark, folder, "usage-strip-partial-\(suffix)")
            shot(scene(data, layout: TileLayout.standard.togglingFold(.usage), usage: calm), size, dark, folder, "usage-folded-\(suffix)")
            shot(scene(data, layout: TileLayout.standard.moving(.usage, to: .outer(.bottom)), usage: calm), size, dark, folder,
                 "usage-bottom-\(suffix)")
        }
        // The card coming in under Agents, and alone beside the terminal.
        filmed(data, from: TileLayout.standard.hiding([.usage]), to: .standard, size, folder: film, name: "usage-appear", usage: calm, column: true)
        let nothing = TileLayout.standard.hiding(Set(TileLayout.automatic))
        filmed(data, from: .standard, to: TileLayout.standard.togglingFold(.usage), size, folder: film, name: "usage-fold", usage: calm, column: true)
        // The strip: Tasks and Agents leaving Usage alone (the card turns into the strip) and
        // coming back (the strip turns back into the card), the same change turned back
        // halfway, ✕ (it slides out through the window's edge), the file coming back (in
        // again) and the panel turned on with Usage alone (it slides in).
        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            filmed(data, from: .standard, to: alone, size, folder: film, name: "usage-strip-in-\(suffix)", usage: high, column: true, dark: dark)
            filmed(data, from: alone, to: .standard, size, folder: film, name: "usage-strip-out-\(suffix)", usage: high, column: true, dark: dark)
            filmed(data, from: alone, to: TileLayout.standard.hiding([.agents]), size, folder: film, name: "usage-strip-tasks-\(suffix)",
                   usage: calm, column: true, dark: dark)
            filmed(data, from: alone, to: .standard, size, folder: film, name: "usage-strip-interrupted-\(suffix)", usage: calm,
                   column: true, dark: dark, back: (3, alone))
            filmed(data, from: alone, to: nothing, size, folder: film, name: "usage-strip-close-\(suffix)", usage: calm, column: true, dark: dark)
            filmed(data, from: nothing, to: alone, size, folder: film, name: "usage-strip-reopen-\(suffix)", usage: calm, column: true, dark: dark)
            filmed(data, from: alone, to: alone, size, folder: film, name: "usage-strip-open-\(suffix)", usage: calm, column: true, dark: dark,
                   opening: true)
        }
        // The whole window, the terminal included, for its resize.
        filmed(data, from: alone, to: .standard, size, folder: film, name: "usage-strip-out-window", usage: calm)
        filmed(data, from: alone, to: alone, size, folder: film, name: "usage-strip-open-window", usage: calm, opening: true)
        // New figures: the bars spring, the numbers roll, the colour turns past 80 %.
        let stage = Stage(.standard)
        stage.usage = usage(36, 72.5)
        let host = NSHostingView(rootView: StageView(stage: stage, data: data).frame(width: size.width, height: size.height))
        let window = offscreenWindow(host, size, dark: false)
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        let column = CGRect(x: size.width - 430, y: size.height - 260, width: 430, height: 260)
        let start = Date()
        var times: [String] = []
        for frame in 0..<16 {
            RunLoop.current.run(until: start.addingTimeInterval(Double(frame) * 0.04))
            if frame == 0 { stage.usage = usage(52, 84) }
            times.append(String(format: "%02d %4.0f", frame, Date().timeIntervalSince(start) * 1000))
            capture(host, film.appendingPathComponent(String(format: "usage-change-%02d.png", frame)), rect: column)
        }
        try? (times.joined(separator: "\n") + "\n").write(to: film.appendingPathComponent("usage-change.times"), atomically: true, encoding: .utf8)
        window.orderOut(nil)
        window.close()
    }

    // MARK: Lists that fold

    /// A session's lists over time, as InspectorModel keeps them: each read observed at
    /// its own moment, the lists worked out at that moment.
    private struct ListScript {
        var clock = RecentSessionClock()
        var snapshot: ClaudeSessionSnapshot
        var now: Date

        init(_ snapshot: ClaudeSessionSnapshot, now: Date) {
            self.snapshot = snapshot
            self.now = now
            clock.observe(snapshot, now: now)
        }

        var work: RecentSessionWork { clock.work(snapshot, now: now) }

        /// `seconds` later, with `change` read from disk.
        mutating func later(_ seconds: TimeInterval, _ change: (inout ClaudeSessionSnapshot) -> Void = { _ in }) {
            now = now.addingTimeInterval(seconds)
            change(&snapshot)
            clock.observe(snapshot, now: now)
        }

        mutating func task(_ id: String, _ status: ClaudeTask.Status) {
            guard let index = snapshot.tasks.tasks.firstIndex(where: { $0.id == id }) else { return }
            snapshot.tasks.tasks[index].status = status
            snapshot.tasks.tasks[index].modified = now
        }

        mutating func agent(_ id: String, _ status: ClaudeAgentSummary.Status) {
            guard let index = snapshot.agents.firstIndex(where: { $0.id == id }) else { return }
            snapshot.agents[index].status = status
            snapshot.agents[index].lastActivity = now
        }
    }

    @MainActor
    private final class ListStage: ObservableObject {
        @Published var snapshot: ClaudeSessionSnapshot
        @Published var work: RecentSessionWork
        @Published var expanded = false
        init(_ script: ListScript, expanded: Bool) {
            snapshot = script.snapshot
            work = script.work
            self.expanded = expanded
        }
        /// As the model publishes a read: no animation of its own.
        func show(_ script: ListScript) {
            snapshot = script.snapshot
            work = script.work
        }
        /// As the "N done" button does it.
        func toggle() { withAnimation(Motion.move) { expanded.toggle() } }
    }

    private struct ListStageView: View {
        @ObservedObject var stage: ListStage

        var body: some View {
            Window {
                InspectorFloatingLayout(
                    terminal: FakeClaudeTerminal(), floating: true, snapshot: stage.snapshot, work: stage.work,
                    usage: Sample(now: Date()).usage, layout: .standard, actions: InspectorActions()
                )
            }
            .environment(\.inspectorDoneExpanded, stage.expanded)
        }
    }

    /// A long session: four tasks done long ago, one a minute ago, one under way, two to
    /// do; two agents working, one just done, three long done.
    private static func longSession(now: Date) -> ClaudeSessionSnapshot {
        let old = now.addingTimeInterval(-3_600)
        let tasks = ClaudeTaskList(tasks: [
            ClaudeTask(id: "1", subject: "Read how Settings is built", status: .completed, modified: old),
            ClaudeTask(id: "2", subject: "Sketch the Appearance section", status: .completed, modified: old.addingTimeInterval(300)),
            ClaudeTask(id: "3", subject: "Add an Appearance section", status: .completed, modified: old.addingTimeInterval(900)),
            ClaudeTask(id: "4", subject: "Store the choice in ThemeStore", status: .completed, modified: old.addingTimeInterval(1_500)),
            ClaudeTask(id: "5", subject: "Wire the dark mode toggle", status: .completed, modified: now.addingTimeInterval(-60)),
            ClaudeTask(id: "6", subject: "Write tests for the theme switch", activeForm: "Writing tests for the theme switch", status: .inProgress),
            ClaudeTask(id: "7", subject: "Check contrast in both modes", activeForm: "Checking contrast in both modes", status: .pending, blockedBy: ["6"]),
            ClaudeTask(id: "8", subject: "Update the README", activeForm: "Updating the README", status: .pending),
        ], source: .taskFolder)
        func agent(_ id: String, _ name: String, _ kind: String, _ status: ClaudeAgentSummary.Status, started: TimeInterval, last: TimeInterval,
                   tokens: Int, tools: Int, activity: String? = nil) -> ClaudeAgentSummary {
            ClaudeAgentSummary(id: id, name: name, kind: kind, status: status, started: now.addingTimeInterval(started),
                               lastActivity: now.addingTimeInterval(last), tokens: tokens, toolUses: tools, activity: activity)
        }
        let agents = [
            agent("agent-explore", "Explore the settings code", "Explore", .done, started: -3_500, last: -3_430, tokens: 38_400, tools: 12),
            agent("agent-store", "Find where the theme is saved", "Explore", .done, started: -3_000, last: -2_950, tokens: 21_000, tools: 7),
            agent("agent-icons", "Try other toggle icons", "fork", .interrupted, started: -2_400, last: -2_300, tokens: 9_300, tools: 2),
            agent("agent-review", "Review the toggle's wiring", "general-purpose", .done, started: -200, last: -45, tokens: 30_200, tools: 8),
            agent("agent-tests", "Write the theme tests", "general-purpose", .working, started: -130, last: 0, tokens: 41_800, tools: 9,
                  activity: "Bash · Run the test suite"),
            agent("agent-contrast", "Measure text contrast", "fork", .working, started: -48, last: 0, tokens: 12_100, tools: 3,
                  activity: "Read · Theme/Colors.swift"),
        ]
        return ClaudeSessionSnapshot(
            tasks: tasks, main: ClaudeMainAgent(status: .working, tokens: 84_200, started: now.addingTimeInterval(-3_700)),
            agents: agents, found: true
        )
    }

    @MainActor
    private static func lists(to folder: URL, film: URL, _ size: CGSize) {
        let now = Date()
        let base = ListScript(longSession(now: now), now: now)
        // Stills: folded and open, light and dark.
        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            for expanded in [false, true] {
                let stage = ListStage(base, expanded: expanded)
                shot(ListStageView(stage: stage), size, dark, folder, "lists-\(expanded ? "open" : "folded")-\(suffix)")
            }
        }
        // A task finishes: it slides under the one to do, the next starts.
        var done = base
        done.later(2) { _ in }
        done.task("6", .completed)
        done.task("7", .inProgress)
        done.clock.observe(done.snapshot, now: done.now)
        filmedList("tasks-complete", base, film, size) { stage, frame in if frame == 0 { stage.show(done) } }
        // The task done a minute ago crosses five minutes: it folds into "N done".
        var crossed = base
        crossed.later(241)
        var before = base
        before.later(239)
        filmedList("tasks-fold", before, film, size) { stage, frame in if frame == 0 { stage.show(crossed) } }
        // The same while open: it moves to the top of the older ones.
        filmedList("tasks-fold-open", before, film, size, expanded: true) { stage, frame in if frame == 0 { stage.show(crossed) } }
        // The first to cross: "1 done" comes in.
        var fresh = ListScript(longSession(now: now), now: now)
        fresh.snapshot.tasks.tasks = fresh.snapshot.tasks.tasks.filter { Int($0.id)! >= 5 }
        fresh.snapshot.agents = fresh.snapshot.agents.filter { $0.status == .working }
        fresh.clock = RecentSessionClock()
        fresh.clock.observe(fresh.snapshot, now: fresh.now)
        var freshBefore = fresh
        freshBefore.later(239)
        var freshCrossed = fresh
        freshCrossed.later(241)
        filmedList("tasks-fold-first", freshBefore, film, size) { stage, frame in if frame == 0 { stage.show(freshCrossed) } }
        // Open and shut, and shut halfway through opening.
        filmedList("done-open", base, film, size) { stage, frame in if frame == 0 { stage.toggle() } }
        filmedList("done-close", base, film, size, expanded: true) { stage, frame in if frame == 0 { stage.toggle() } }
        filmedList("done-open-interrupted", base, film, size, frames: 20) { stage, frame in
            if frame == 0 || frame == 2 { stage.toggle() }
        }
        // An agent finishes: it slides under the working one, above the one done earlier.
        var agentDone = base
        agentDone.later(2) { _ in }
        agentDone.agent("agent-tests", .done)
        agentDone.clock.observe(agentDone.snapshot, now: agentDone.now)
        filmedList("agents-finish", base, film, size) { stage, frame in if frame == 0 { stage.show(agentDone) } }
        // The agent done 45 s ago crosses five minutes.
        var agentBefore = base
        agentBefore.later(254)
        var agentCrossed = base
        agentCrossed.later(256)
        filmedList("agents-fold", agentBefore, film, size) { stage, frame in if frame == 0 { stage.show(agentCrossed) } }
    }

    /// Captures every 40 ms from the moment `change` runs at frame 0 (and any later frame
    /// it acts on).
    @MainActor
    private static func filmedList(_ name: String, _ script: ListScript, _ folder: URL, _ size: CGSize, expanded: Bool = false,
                                   frames: Int = 16, change: (ListStage, Int) -> Void) {
        let stage = ListStage(script, expanded: expanded)
        let host = NSHostingView(rootView: ListStageView(stage: stage).frame(width: size.width, height: size.height))
        let window = offscreenWindow(host, size, dark: false)
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        // Only the cards' column: a whole window takes longer than a frame to capture,
        // and the film would skip most of the motion. The real time of each frame goes
        // in `<name>.times` (milliseconds from the change), to check the spacing.
        let column = CGRect(x: size.width - 430, y: 0, width: 430, height: size.height)
        let start = Date()
        var times: [String] = []
        for frame in 0..<frames {
            RunLoop.current.run(until: start.addingTimeInterval(Double(frame) * 0.04))
            change(stage, frame)
            if frame == 0 { RunLoop.current.run(until: Date().addingTimeInterval(0.001)) }
            times.append(String(format: "%02d %4.0f", frame, Date().timeIntervalSince(start) * 1000))
            capture(host, folder.appendingPathComponent(String(format: "%@-%02d.png", name, frame)), rect: column)
        }
        try? (times.joined(separator: "\n") + "\n").write(to: folder.appendingPathComponent(name + ".times"), atomically: true, encoding: .utf8)
        window.orderOut(nil)
        window.close()
    }

    @MainActor
    private static func carried(_ data: Sample, _ layout: TileLayout, card: TileCard, path: [CGPoint], _ size: CGSize, folder: URL,
                                name: String = "carry") {
        let stage = Stage(layout)
        let host = NSHostingView(rootView: StageView(stage: stage, data: data).frame(width: size.width, height: size.height))
        let window = offscreenWindow(host, size, dark: false)
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        var frame = 0
        func roll(_ count: Int) {
            let start = Date()
            for step in 0..<count {
                RunLoop.current.run(until: start.addingTimeInterval(Double(step) * 0.04))
                capture(host, folder.appendingPathComponent(String(format: "%@-%02d.png", name, frame)))
                frame += 1
            }
        }
        for point in path {
            // As moved() does it: a new place to land springs.
            withAnimation(Motion.move) { stage.still = InspectorStill(drag: (card, point)) }
            roll(5)
        }
        // Let go: the drag ends and the layout becomes what was shown.
        let area = inner(size)
        let geometry = InspectorTiling.geometry(layout.removing(card), in: area)
        if let drop = geometry.drop(at: path.last!, area: area, outer: InspectorTiling.outerZone) {
            // As dropped() does it: no animation for the hand-over.
            stage.still = nil
            stage.layout = layout.moving(card, to: drop)
        }
        roll(5)
        window.orderOut(nil)
        window.close()
    }

    /// herdr's split panes beside the cards: the terminal's tile gives its card up and
    /// each pane is a card of its own, with its header, all `Theme.cardGap` apart. The
    /// second pane is a subagent opened from the Agents card: its row is selected and its
    /// header has the subagent's name and a ✕.
    @MainActor
    private static func panesScene(_ data: Sample) -> some View {
        let panes = VStack(spacing: 0) {
            FakeClaudeTerminal.Bar()
            HStack(spacing: Theme.cardGap) {
                FakeClaudeTerminal(headed: true).floatingCard()
                FakeSubagent().floatingCard()
            }
            .padding(.top, Theme.cardGap - (Aster.barZone - Aster.barTop - Aster.barHeight))
        }
        return Window {
            InspectorFloatingLayout(
                terminal: panes, floating: true, terminalCard: false, snapshot: data.snapshot, usage: data.usage, layout: .standard,
                openAgentIDs: ["agent-tests"], actions: InspectorActions()
            )
        }
    }

    private struct FakeSubagent: View {
        var body: some View {
            VStack(spacing: 0) {
                PaneHeader(kind: "claude", name: "Write the theme tests", folder: "~/Developer/settings-demo",
                           focused: false, close: {})
                Text(verbatim: "❯ Write tests for the new dark mode toggle in Settings.\n\n  Read 3 files, ran 1 shell command\n\n⏺ The choice lives in ThemeStore, saved under app.theme.")
                    .font(.system(size: ui(12.5), design: .monospaced))
                    .foregroundStyle(Theme.defaultTerminalForeground)
                    .padding(.horizontal, ui(16))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .background(Theme.defaultTerminalBackground)
        }
    }

    /// A point in the card's frame, as laid out in `layout` at `size`.
    @MainActor
    private static func point(in layout: TileLayout, _ size: CGSize, card: TileCard, _ pick: (CGRect) -> CGPoint) -> CGPoint {
        let area = inner(size)
        let frame = InspectorTiling.geometry(layout, in: area).frames[card] ?? area
        return pick(frame)
    }

    /// The content area inside the window, as DetailView pads it: Aster's card inset on
    /// every side (the sidebar, hidden here, would take the leading one).
    private static func inner(_ size: CGSize) -> CGRect {
        CGRect(x: 0, y: 0, width: size.width - 2 * Aster.cardInset, height: size.height - 2 * Aster.cardInset)
    }

    @MainActor
    private static func scene(_ data: Sample, layout: TileLayout, still: InspectorStill? = nil, usage: ClaudeUsage? = nil) -> some View {
        scene(data.snapshot, layout: layout, still: still, usage: usage ?? data.usage)
    }

    @MainActor
    private static func scene(_ snapshot: ClaudeSessionSnapshot, layout: TileLayout,
                              still: InspectorStill? = nil, usage: ClaudeUsage? = Sample(now: Date()).usage) -> some View {
        Window {
            InspectorFloatingLayout(
                terminal: FakeClaudeTerminal(),
                floating: true, snapshot: snapshot, usage: usage, layout: layout,
                actions: InspectorActions(), still: still
            )
        }
    }

    /// Holds the layout a filmed scene shows, so changing it animates as in the app.
    @MainActor
    private final class Stage: ObservableObject {
        @Published var layout: TileLayout
        @Published var still: InspectorStill?
        @Published var request: InspectorLayoutRequest?
        @Published var usage: ClaudeUsage?
        @Published var floating = true
        init(_ layout: TileLayout) { self.layout = layout }
    }

    private struct StageView: View {
        @ObservedObject var stage: Stage
        let data: Sample

        var body: some View {
            Window {
                InspectorFloatingLayout(
                    terminal: FakeClaudeTerminal(),
                    floating: stage.floating, snapshot: data.snapshot, usage: stage.usage ?? data.usage, layout: stage.layout,
                    request: stage.request,
                    actions: InspectorActions(setLayout: { stage.layout = $0 }), still: stage.still
                )
            }
        }
    }

    /// Changes the layout and captures what's on screen every 40 ms until it settles.
    @MainActor
    private static func filmed(_ data: Sample, from: TileLayout, to: TileLayout, _ size: CGSize, folder: URL, name: String,
                               usage: ClaudeUsage? = nil, column: Bool = false, dark: Bool = false,
                               back: (frame: Int, layout: TileLayout)? = nil, opening: Bool = false) {
        let stage = Stage(from)
        stage.usage = usage
        // `opening`: the panel turned on (⌥⌘I) rather than a change of cards.
        stage.floating = !opening
        let host = NSHostingView(rootView: StageView(stage: stage, data: data).frame(width: size.width, height: size.height))
        let window = offscreenWindow(host, size, dark: dark)
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        if opening { stage.floating = true } else { stage.request = InspectorLayoutRequest(layout: to) }
        let start = Date()
        // `column`: only the cards' column, so every 40 ms frame is caught (a whole window
        // takes longer than a frame to capture), with each frame's time in `<name>.times`.
        let rect = column ? CGRect(x: size.width - 430, y: 0, width: 430, height: size.height) : nil
        var times: [String] = []
        // In slow motion (GOAT_SLOWMO) frames come 16 ms of real time apart, and as many
        // as it takes to cover the same stretch.
        let slow = Motion.slowMotion
        let step = 0.04 * max(1, slow / 2.5)
        let frames = Int((Double(column ? (back == nil ? 16 : 22) : 14) * slow * 0.04 / step).rounded())
        let backFrame = back.map { Int((Double($0.frame) * slow * 0.04 / step).rounded()) }
        for frame in 0..<frames {
            RunLoop.current.run(until: start.addingTimeInterval(Double(frame) * step))
            // `back`: the change turned back halfway, as a card that comes and goes at once.
            if let back, frame == backFrame { stage.request = InspectorLayoutRequest(layout: back.layout) }
            times.append(String(format: "%02d %4.0f", frame, Date().timeIntervalSince(start) * 1000))
            capture(host, folder.appendingPathComponent(String(format: "%@-%02d.png", name, frame)), rect: rect)
        }
        if column {
            try? (times.joined(separator: "\n") + "\n").write(to: folder.appendingPathComponent(name + ".times"), atomically: true, encoding: .utf8)
        }
        window.orderOut(nil)
        window.close()
    }

    @MainActor
    private static func offscreenWindow(_ host: NSView, _ size: CGSize, dark: Bool) -> NSWindow {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.appearance = appearance
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: CGRect(x: -30_000, y: -30_000, width: size.width, height: size.height),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.appearance = appearance
        window.contentView = host
        window.orderFrontRegardless()
        return window
    }

    @MainActor
    private static func capture(_ host: NSView, _ url: URL, rect: CGRect? = nil) {
        host.layoutSubtreeIfNeeded()
        let rect = rect ?? host.bounds
        if rect == host.bounds { host.display() }
        if let bitmap = host.bitmapImageRepForCachingDisplay(in: rect) {
            host.cacheDisplay(in: rect, to: bitmap)
            try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
        }
    }

    @MainActor
    private static func shot<V: View>(_ view: V, _ size: CGSize, _ dark: Bool, _ folder: URL, _ name: String) {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        let window = offscreenWindow(host, size, dark: dark)
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        capture(host, folder.appendingPathComponent(name + ".png"))
        window.orderOut(nil)
        window.close()
    }

    /// A made-up session: a settings change with a plan and three helpers.
    private struct Sample {
        let snapshot: ClaudeSessionSnapshot
        let now: Date
        let usage: ClaudeUsage

        init(now: Date) {
            self.now = now
            usage = ClaudeUsage(
                fiveHour: .init(percent: 36, resetsAt: now.addingTimeInterval(2 * 3_600 + 7 * 60 - 1)),
                week: .init(percent: 72.5, resetsAt: now.addingTimeInterval(2 * 86_400 + 5 * 3_600)),
                updatedAt: now.addingTimeInterval(-60)
            )
            let tasks = ClaudeTaskList(tasks: [
                ClaudeTask(id: "1", subject: "Read how Settings is built", status: .completed),
                ClaudeTask(id: "2", subject: "Add an Appearance section", status: .completed, modified: now.addingTimeInterval(-90)),
                ClaudeTask(id: "3", subject: "Wire the dark mode toggle", activeForm: "Wiring the dark mode toggle", status: .inProgress),
                ClaudeTask(id: "4", subject: "Write tests for the theme switch", status: .pending),
                ClaudeTask(id: "5", subject: "Check contrast in both modes", status: .pending, blockedBy: ["3"]),
                ClaudeTask(id: "6", subject: "Update the README", status: .pending),
            ], source: .taskFolder)
            let tests = ClaudeAgentSummary(
                id: "agent-tests", name: "Write the theme tests", kind: "general-purpose", status: .working,
                started: now.addingTimeInterval(-130), lastActivity: now, tokens: 41_800, toolUses: 9,
                activity: "Bash · Run the test suite"
            )
            let agents = [
                ClaudeAgentSummary(id: "agent-explore", name: "Explore the settings code", kind: "Explore", status: .done,
                                   started: now.addingTimeInterval(-600), lastActivity: now.addingTimeInterval(-536), tokens: 38_400, toolUses: 12),
                tests,
                ClaudeAgentSummary(id: "agent-contrast", name: "Measure text contrast", kind: "fork", status: .working,
                                   started: now.addingTimeInterval(-48), lastActivity: now, tokens: 12_100, toolUses: 3,
                                   activity: "Read · Theme/Colors.swift", depth: 2),
                ClaudeAgentSummary(id: "agent-icons", name: "Try other toggle icons", kind: "fork", status: .interrupted,
                                   started: now.addingTimeInterval(-900), lastActivity: now.addingTimeInterval(-840), tokens: 9_300, toolUses: 2),
            ]
            snapshot = ClaudeSessionSnapshot(
                tasks: tasks, main: ClaudeMainAgent(status: .working, tokens: 84_200, started: now.addingTimeInterval(-3_000)),
                agents: agents, found: true
            )
        }
    }

    /// Stands in for Claude's terminal in the split picture.
    private struct FakeClaudeTerminal: View {
        private let lines: [(String, Color)] = [
            ("> Add a dark mode toggle to Settings", Theme.defaultTerminalForeground),
            ("", .clear),
            ("⏺ I'll plan this in steps and split the testing off.", Theme.defaultTerminalForeground),
            ("", .clear),
            ("⏺ Explore(Explore the settings code)", Theme.defaultTerminalForeground),
            ("  ⎿  Done (12 tool uses · 38.4k tokens · 1m 4s)", Theme.textTertiary),
            ("", .clear),
            ("⏺ Update(Settings/AppearanceView.swift)", Theme.defaultTerminalForeground),
            ("  ⎿  Updated with 24 additions and 3 removals", Theme.textTertiary),
            ("", .clear),
            ("⏺ Agent(Write the theme tests)", Theme.defaultTerminalForeground),
            ("  ⎿  Running in the background", Theme.textTertiary),
            ("", .clear),
            ("✶ Wiring the dark mode toggle… (2m 10s · ↓ 4.1k tokens)", Theme.warning),
        ]

        /// In a split, with the pane header and no bar of its own.
        var headed = false

        var body: some View {
            VStack(spacing: 0) {
                if headed {
                    PaneHeader(kind: "claude", name: "Claude Code", folder: "~/Developer/settings-demo", status: .working)
                } else {
                    Bar()
                }
                content
            }
            .background(Theme.defaultTerminalBackground)
        }

        /// Aster's bar as TabStrip draws one tab alone, with the cards' button at its end.
        struct Bar: View {
          var body: some View {
            HStack(spacing: ui(6)) {
                ZStack {
                    let shape = Capsule(style: .continuous)
                    HStack(spacing: ui(8)) {
                        ProgramMark(kind: "claude").frame(width: ui(15), height: ui(14))
                        Text(verbatim: "Claude Code").font(.system(size: ui(13), weight: .medium)).foregroundStyle(Theme.text)
                        Text(verbatim: "~/Developer/settings-demo").font(.system(size: ui(13))).foregroundStyle(Theme.textTertiary)
                            .lineLimit(1).truncationMode(.head)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, ui(14))
                    .frame(maxWidth: Aster.pillWidth)
                    .frame(height: Aster.barHeight)
                    .background(shape.fill(Theme.barPill).overlay(shape.strokeBorder(Theme.barPillEdge, lineWidth: 1)))
                }
                .frame(maxWidth: .infinity)
                HStack(spacing: ui(2)) {
                    TitlebarIconButton(systemName: "sidebar.right", help: "") {}
                }
            }
            .padding(.horizontal, ui(10))
            .padding(.top, Aster.barTop)
            .frame(height: Aster.barZone, alignment: .top)
          }
        }

        private var content: some View {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: ui(3)) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(verbatim: line.0.isEmpty ? " " : line.0).foregroundStyle(line.1)
                    }
                }
                Spacer()
                Rectangle().fill(Theme.textGhost).frame(height: 1)
                Text(verbatim: "> ").foregroundStyle(Theme.defaultTerminalForeground).padding(.vertical, ui(6))
                Rectangle().fill(Theme.textGhost).frame(height: 1)
                Text(verbatim: "  ⏵⏵ accept edits on").foregroundStyle(Theme.textTertiary).padding(.top, ui(4))
            }
            .font(.system(size: ui(12.5), design: .monospaced))
            .padding(.horizontal, ui(16))
            .padding(.top, headed ? ui(10) : 0)
            .padding(.bottom, ui(16))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.defaultTerminalBackground)
        }
    }

    /// The window around the cards: Aster's inset, on a stand-in for the window's
    /// material. Offscreen there is no desktop to blur, so a soft desktop-like wash sits
    /// under WindowMaterial's own veil (white 62 % light, black 50 % dark).
    private struct Window<Content: View>: View {
        @ViewBuilder let content: Content
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            content
                .padding(Aster.cardInset)
                .background {
                    ZStack {
                        LinearGradient(colors: [Color(red: 0.42, green: 0.52, blue: 0.66), Color(red: 0.62, green: 0.56, blue: 0.62),
                                                Color(red: 0.70, green: 0.62, blue: 0.52)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                        (scheme == .dark ? Color.black.opacity(0.5 + 0.25) : Color.white.opacity(0.62 + 0.18))
                    }
                }
        }
    }
}
#endif
