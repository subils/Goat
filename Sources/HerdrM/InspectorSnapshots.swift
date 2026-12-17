#if DEBUG
import AppKit
import HerdrKit
import SwiftUI

// Local addition, Debug builds only: renders the floating cards, a subagent's chat, a
// card being carried and frame-by-frame layout changes to PNG files, in light and dark, from made-up data, then quits. Nothing appears
// on screen (no Dock icon, an invisible window off every display) and nothing is read
// from ~/.claude. The terminal in the split is a picture of one: Ghostty draws with
// Metal, which a window capture doesn't see.
//
//   GOAT_INSPECTOR_SNAPSHOT=/some/folder build.noindex/Build/Products/Debug/Goat.app/Contents/MacOS/Goat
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
        let side = TileLayout.standard.moving(.tasks, to: .edge(.agents, .left))
        let chat = TileLayout.standard.reopening(.chat(data.chat.id))
        let twoChats = chat.reopening(.chat(data.secondChat.id)).removing(.tasks)
            .sharingEvenly(with: .terminal, among: [.terminal, .chat(data.chat.id), .chat(data.secondChat.id)])
        // Carrying Agents from beside Tasks to under it, the way the user tried it.
        let under = point(in: side.removing(.agents), wide, card: .tasks) { CGPoint(x: $0.midX + 20, y: $0.maxY - 70) }
        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            shot(scene(data, layout: .standard, still: InspectorStill(hoveredHandle: 1)), wide, dark, folder, "tiles-stacked-\(suffix)")
            shot(scene(data, layout: side), wide, dark, folder, "tiles-side-\(suffix)")
            shot(scene(data, layout: chat), CGSize(width: 1600, height: 860), dark, folder, "tiles-chat-\(suffix)")
            shot(scene(data, layout: twoChats), CGSize(width: 1680, height: 860), dark, folder, "tiles-two-chats-\(suffix)")
            shot(scene(data, layout: side, still: InspectorStill(drag: (.agents, under))), wide, dark, folder, "tiles-drag-\(suffix)")
            shot(panesScene(data), wide, dark, folder, "tiles-panes-\(suffix)")
            shot(scene(data, layout: TileLayout.standard.hiding(Set(TileLayout.automatic))), wide, dark, folder, "tiles-nothing-\(suffix)")
            shot(scene(data, layout: TileLayout.standard.hiding([.agents])), wide, dark, folder, "tiles-tasks-only-\(suffix)")
            shot(scene(data, layout: TileLayout.standard.togglingFold(.tasks)), wide, dark, folder, "tiles-folded-\(suffix)")
            shot(scene(ClaudeSessionSnapshot(main: .init(status: .idle, tokens: 12_400), found: true), layout: .standard),
                 CGSize(width: 1200, height: 700), dark, folder, "tiles-empty-\(suffix)")
        }
        // The prompt queue: its icon alone, its icon with a count, the card with prompts
        // waiting, and the card held because the user is typing in the terminal.
        var waiting = PromptQueue()
        for text in ["Now run the whole test suite and fix anything that fails",
                     "Update the README's Settings section with the new toggle",
                     "Commit with a short message"] { waiting.add(text) }
        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            shot(queueScene(data, queue: PromptQueue(), hold: nil, open: false), wide, dark, folder, "queue-button-\(suffix)")
            shot(queueScene(data, queue: waiting, hold: nil, open: false), wide, dark, folder, "queue-count-\(suffix)")
            shot(queueScene(data, queue: waiting, hold: nil, open: true), wide, dark, folder, "queue-card-\(suffix)")
            shot(queueScene(data, queue: waiting, hold: .typing, open: true), wide, dark, folder, "queue-typing-\(suffix)")
        }
        // Motion, frame by frame, in light: each change from the layout before it.
        let both = Set(TileLayout.automatic)
        let film = folder.appendingPathComponent("film", isDirectory: true)
        try? FileManager.default.createDirectory(at: film, withIntermediateDirectories: true)
        let steps: [(String, TileLayout, TileLayout)] = [
            ("stack", side, TileLayout.standard),
            ("close", TileLayout.standard, TileLayout.standard.removing(.tasks)),
            ("reopen", TileLayout.standard.removing(.tasks), TileLayout.standard),
            ("chat", TileLayout.standard, chat),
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
        let geometry = TileGeometry(layout.removing(card), in: area, gap: InspectorTiling.gap, header: InspectorMetrics.headerHeight)
        if let drop = geometry.drop(at: path.last!, area: area, outer: InspectorTiling.outerZone) {
            // As dropped() does it: no animation for the hand-over.
            stage.still = nil
            stage.layout = layout.moving(card, to: drop)
        }
        roll(5)
        window.orderOut(nil)
        window.close()
    }

    @MainActor
    private static func queueScene(_ data: Sample, queue: PromptQueue, hold: PromptQueueHold?, open: Bool) -> some View {
        let pill = PromptQueueButton(count: queue.items.count, paused: hold == .paused, open: open) {}
        let terminal = FakeClaudeTerminal(pill: AnyView(pill))
            .overlay(alignment: .bottomTrailing) {
                if open {
                    PromptQueueTray(agent: "Claude Code", queue: queue, hold: hold, working: true, actions: PromptQueueActions())
                        .padding(.trailing, ui(12))
                        .padding(.bottom, ui(12))
                }
            }
        return Window {
            InspectorFloatingLayout(
                terminal: terminal, floating: true, snapshot: data.snapshot, layout: .standard,
                chats: [:], actions: InspectorActions()
            )
        }
    }

    /// herdr's split panes beside the cards: the terminal's tile gives its card up and
    /// each pane is a card of its own, with its header, all `Theme.cardGap` apart.
    @MainActor
    private static func panesScene(_ data: Sample) -> some View {
        let panes = VStack(spacing: 0) {
            FakeClaudeTerminal.Bar(pill: nil)
            HStack(spacing: Theme.cardGap) {
                FakeClaudeTerminal(headed: true).floatingCard()
                FakeShell().floatingCard()
            }
            .padding(.top, Theme.cardGap - (Aster.barZone - Aster.barTop - Aster.barHeight))
        }
        return Window {
            InspectorFloatingLayout(
                terminal: panes, floating: true, terminalCard: false, snapshot: data.snapshot, layout: .standard,
                chats: [:], actions: InspectorActions()
            )
        }
    }

    private struct FakeShell: View {
        var body: some View {
            VStack(spacing: 0) {
                PaneHeader(kind: nil, name: "zsh", folder: "~/Developer/settings-demo")
                Text(verbatim: "~/Developer/settings-demo % swift test\nBuilding for debugging...\n[12/12] Linking\nTest Suite 'All tests' passed")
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
        let frame = TileGeometry(layout, in: area, gap: InspectorTiling.gap, header: InspectorMetrics.headerHeight).frames[card] ?? area
        return pick(frame)
    }

    /// The content area inside the window, as DetailView pads it: Aster's card inset on
    /// every side (the sidebar, hidden here, would take the leading one).
    private static func inner(_ size: CGSize) -> CGRect {
        CGRect(x: 0, y: 0, width: size.width - 2 * Aster.cardInset, height: size.height - 2 * Aster.cardInset)
    }

    @MainActor
    private static func scene(_ data: Sample, layout: TileLayout, still: InspectorStill? = nil) -> some View {
        scene(data.snapshot, layout: layout, chats: [data.chat, data.secondChat], still: still)
    }

    @MainActor
    private static func scene(_ snapshot: ClaudeSessionSnapshot, layout: TileLayout, chats: [InspectorChatCard] = [],
                              still: InspectorStill? = nil) -> some View {
        Window {
            InspectorFloatingLayout(
                terminal: FakeClaudeTerminal(),
                floating: true, snapshot: snapshot, layout: layout,
                chats: Dictionary(uniqueKeysWithValues: chats.map { ($0.id, $0) }),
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
        init(_ layout: TileLayout) { self.layout = layout }
    }

    private struct StageView: View {
        @ObservedObject var stage: Stage
        let data: Sample

        var body: some View {
            Window {
                InspectorFloatingLayout(
                    terminal: FakeClaudeTerminal(),
                    floating: true, snapshot: data.snapshot, layout: stage.layout, request: stage.request,
                    chats: Dictionary(uniqueKeysWithValues: [data.chat, data.secondChat].map { ($0.id, $0) }),
                    actions: InspectorActions(setLayout: { stage.layout = $0 }), still: stage.still
                )
            }
        }
    }

    /// Changes the layout and captures what's on screen every 40 ms until it settles.
    @MainActor
    private static func filmed(_ data: Sample, from: TileLayout, to: TileLayout, _ size: CGSize, folder: URL, name: String) {
        let stage = Stage(from)
        let host = NSHostingView(rootView: StageView(stage: stage, data: data).frame(width: size.width, height: size.height))
        let window = offscreenWindow(host, size, dark: false)
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        stage.request = InspectorLayoutRequest(layout: to)
        let start = Date()
        for frame in 0..<14 {
            RunLoop.current.run(until: start.addingTimeInterval(Double(frame) * 0.04))
            capture(host, folder.appendingPathComponent(String(format: "%@-%02d.png", name, frame)))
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
    private static func capture(_ host: NSView, _ url: URL) {
        host.layoutSubtreeIfNeeded()
        host.display()
        if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: bitmap)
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
        let chat: InspectorChatCard
        let secondChat: InspectorChatCard

        init(now: Date) {
            let tasks = ClaudeTaskList(tasks: [
                ClaudeTask(id: "1", subject: "Read how Settings is built", status: .completed),
                ClaudeTask(id: "2", subject: "Add an Appearance section", status: .completed),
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
            let contrast = agents[2]
            func steps(_ list: [(String, String, ClaudeToolStep.State)]) -> ClaudeChatItem.Kind {
                .steps(list.enumerated().map { ClaudeToolStep(id: "\($0.offset)-\($0.element.1)", tool: $0.element.0, summary: $0.element.1, state: $0.element.2) })
            }
            chat = InspectorChatCard(id: tests.id, agent: tests, items: [
                ClaudeChatItem(id: "1", kind: .prompt("""
                    Write tests for the new dark mode toggle in Settings. Cover: the default follows the system, \
                    choosing Dark or Light sticks after a relaunch, and the toggle updates open windows at once. \
                    Use the existing XCTest target and keep each test short.
                    """)),
                ClaudeChatItem(id: "2", kind: .reply("I'll look at how Settings stores the theme first, then write the tests.")),
                ClaudeChatItem(id: "3", kind: steps([("Grep", "appTheme", .done), ("Read", "Settings/AppearanceView.swift", .done), ("Read", "Theme/ThemeStore.swift", .done)])),
                ClaudeChatItem(id: "4", kind: .reply("""
                    The choice lives in `ThemeStore`, saved under **app.theme**. Its default is `system`, so the first test is:

                    ```swift
                    func testDefaultFollowsTheSystem() {
                        XCTAssertEqual(ThemeStore(defaults: .empty).choice, .system)
                    }
                    ```
                    """)),
                ClaudeChatItem(id: "5", kind: steps([("Write", "Tests/ThemeStoreTests.swift", .done), ("Edit", "Tests/ThemeStoreTests.swift", .failed), ("Edit", "Tests/ThemeStoreTests.swift", .done), ("Bash", "Run the test suite", .running)])),
            ])
            secondChat = InspectorChatCard(id: contrast.id, agent: contrast, items: [
                ClaudeChatItem(id: "c1", kind: .prompt("Measure the contrast of the text colours against both backgrounds and list any below 4.5:1.")),
                ClaudeChatItem(id: "c2", kind: steps([("Read", "Theme/Colors.swift", .done), ("Bash", "Compute contrast ratios", .done)])),
                ClaudeChatItem(id: "c3", kind: .reply("""
                    Two fall short in dark mode:

                    - **Secondary text** on the sidebar: 4.1:1
                    - **Tertiary text** on cards: 3.6:1

                    Raising each by about 8 % lightness clears 4.5:1.
                    """)),
                ClaudeChatItem(id: "c4", kind: steps([("Read", "Theme/Colors.swift", .running)])),
            ])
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

        var pill: AnyView? = nil
        /// In a split, with the pane header and no bar of its own.
        var headed = false

        var body: some View {
            VStack(spacing: 0) {
                if headed {
                    PaneHeader(kind: "claude", name: "Claude Code", folder: "~/Developer/settings-demo", status: .working)
                } else {
                    Bar(pill: pill)
                }
                content
            }
            .background(Theme.defaultTerminalBackground)
        }

        /// Aster's bar as TabStrip draws one tab alone, with the queue's icon and the
        /// cards' button at its end.
        struct Bar: View {
          let pill: AnyView?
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
                    if let pill { pill }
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
