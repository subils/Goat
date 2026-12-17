import AppKit
import Darwin
import HerdrKit
import SwiftUI

// Local addition (not upstream): the line over each terminal, as Herdr's own app draws it:
// what runs there, the folder it is in, and at the right end what the agent is doing.

/// What an agent or terminal is called and drawn as. Tabs, sidebar, ⌘K search and
/// headers all go through `ProgramMark`, so one session looks the same everywhere.
enum ProgramName {
    static func agent(_ kind: String) -> String {
        let normalized = kind.lowercased().replacingOccurrences(of: "_", with: "-")
        let names = [
            "claude": "Claude Code", "claude-code": "Claude Code", "codex": "Codex",
            "gemini": "Gemini", "opencode": "OpenCode", "cursor": "Cursor", "cursor-agent": "Cursor",
            "copilot": "Copilot", "github-copilot": "Copilot", "qwen-code": "Qwen Code",
        ]
        return names[normalized] ?? kind.prefix(1).uppercased() + kind.dropFirst()
    }
}

struct ProgramMark: View {
    /// The agent's kind, or nil for a plain terminal.
    let kind: String?

    var body: some View {
        if let kind {
            AgentMark(kind: kind)
        } else {
            Image(systemName: "terminal").font(.system(size: ui(11))).foregroundStyle(Theme.textTertiary)
        }
    }
}

struct PaneHeader: View {
    static var height: CGFloat { ui(32) } // Herdr's pane header

    let kind: String?
    let name: String
    let folder: String?
    var status: AgentStatus = .idle
    var unread = false
    /// Whether the keyboard is in this pane; the others are drawn quieter.
    var focused = true
    var onClick: () -> Void = {}
    /// The pane, dragged by its header onto a space in the sidebar to move it there.
    var pane: PaneRef?
    /// A ✕ at the end, for a pane that is only a view of something else: a subagent
    /// opened from the Agents card (SubagentPanes.swift).
    var close: (() -> Void)?

    var body: some View {
        // The text sits on the terminal's background, so it takes the terminal's colour.
        let text = TerminalThemeLibrary.selected.map { Color(nsColor: $0.foregroundColor) }
            ?? Theme.defaultTerminalForeground
        Button(action: onClick) {
            HStack(spacing: ui(8)) {
                ProgramMark(kind: kind)
                    .frame(width: ui(14))
                    .opacity(focused ? 1 : 0.6)
                Text(name)
                    .font(.system(size: ui(12.5), weight: .medium))
                    .foregroundStyle(text.opacity(focused ? 1 : 0.65))
                    .lineLimit(1)
                    .layoutPriority(1)
                if let folder {
                    Text(folder)
                        .font(.system(size: ui(12.5)))
                        .foregroundStyle(text.opacity(0.5))
                        .lineLimit(1)
                        .truncationMode(.head)
                        .help(folder)
                }
                Spacer(minLength: ui(8))
                statusMark
                if let close {
                    TabCloseButton(help: "Close", label: "Close", action: close)
                        .padding(.trailing, ui(-6))
                }
            }
            .padding(.horizontal, ui(14))
            .frame(height: Self.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onDrag {
            pane.map { PaneDrag.provider([$0], from: .pane) } ?? NSItemProvider()
        } preview: {
            HStack(spacing: ui(8)) {
                ProgramMark(kind: kind).frame(width: ui(14))
                Text(name).font(.system(size: ui(12.5), weight: .medium)).foregroundStyle(Theme.text)
            }
            .padding(.horizontal, ui(12))
            .frame(height: ui(28))
            .background(Capsule(style: .continuous).fill(Theme.barPill))
        }
        .accessibilityLabel(Text(verbatim: [name, folder].compactMap { $0 }.joined(separator: ", ")))
        .accessibilityValue(kind == nil ? Text(verbatim: "") : Text(AgentGroup(status: status, unread: unread).title))
        .accessibilityIdentifier("pane.header")
    }

    @ViewBuilder
    private var statusMark: some View {
        switch AgentGroup(status: status, unread: unread) {
        case .working:
            WorkingSpinner(color: AgentGroup.working.color).frame(width: ui(12), height: ui(12))
        case .needsInput:
            Text("Needs you")
                .font(.system(size: ui(11), weight: .medium))
                .foregroundStyle(AgentGroup.needsInput.textColor)
                .padding(.horizontal, ui(7))
                .padding(.vertical, ui(2))
                .background(Capsule().fill(AgentGroup.needsInput.color.opacity(0.15)))
        case .done:
            Circle().fill(AgentGroup.done.color).frame(width: ui(7), height: ui(7))
        case .idle:
            EmptyView()
        }
    }
}

extension View {
    /// Puts a header in its own row above a terminal, never over it, so the terminal
    /// counts its lines from the space really left for it.
    /// `when` false folds the header away without changing the view's structure, so the
    /// terminal under it keeps its identity (and its session) as panes split and join.
    func headed(when shown: Bool = true, by header: some View) -> some View {
        VStack(spacing: 0) {
            header
                .frame(height: shown ? nil : 0, alignment: .top)
                .opacity(shown ? 1 : 0)
                .clipped()
                .allowsHitTesting(shown)
                .accessibilityHidden(!shown)
            self
        }
    }
}

/// Herdr's loader: a faint ring with a quarter arc turning once every 0.9 s. Core
/// Animation turns it, so the app itself does no work while an agent runs.
struct WorkingSpinner: NSViewRepresentable {
    let color: Color

    func makeNSView(context: Context) -> SpinnerLayerView { SpinnerLayerView() }
    func updateNSView(_ view: SpinnerLayerView, context: Context) { view.color = NSColor(color) }

    final class SpinnerLayerView: NSView {
        private let ring = CAShapeLayer()
        private let arc = CAShapeLayer()
        var color: NSColor = .labelColor { didSet { if color != oldValue { needsLayout = true } } }
        /// A hidden loader kept in place (the sidebar keeps every mark in its row) stands still.
        var running = true { didSet { if running != oldValue { updateTurn() } } }

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            for shape in [ring, arc] {
                shape.fillColor = nil
                shape.lineCap = .round
                layer?.addSublayer(shape)
            }
        }

        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidChangeEffectiveAppearance() { needsLayout = true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            updateTurn()
        }

        private func updateTurn() {
            guard window != nil, running, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
                arc.removeAnimation(forKey: "turn")
                return
            }
            guard arc.animation(forKey: "turn") == nil else { return }
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = 0
            turn.toValue = -2 * Double.pi
            turn.duration = 0.9
            turn.repeatCount = .infinity
            // Survives the app being hidden and shown again.
            turn.isRemovedOnCompletion = false
            // Every loader at the same angle, wherever and whenever it appeared: in the
            // sidebar, the tab and the header of one agent they turn as one.
            let now = CACurrentMediaTime()
            turn.beginTime = arc.convertTime(now, from: nil) - fmod(now, turn.duration)
            // A small arc reads the same at 30 frames a second and costs half of 60.
            turn.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
            arc.add(turn, forKey: "turn")
        }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let side = min(bounds.width, bounds.height)
            let width = side * 3.2 / 24
            let circle = CGRect(x: -side / 2, y: -side / 2, width: side, height: side)
                .insetBy(dx: width / 2 + side / 12, dy: width / 2 + side / 12)
            for shape in [ring, arc] {
                shape.position = CGPoint(x: bounds.midX, y: bounds.midY)
                shape.path = CGPath(ellipseIn: circle, transform: nil)
                shape.lineWidth = width
            }
            arc.strokeEnd = 0.25
            effectiveAppearance.performAsCurrentDrawingAppearance {
                ring.strokeColor = color.withAlphaComponent(0.24).cgColor
                arc.strokeColor = color.cgColor
            }
            CATransaction.commit()
        }
    }
}

/// Keeps the headers' folders in step with `cd`. herdr always knows a pane's folder but
/// sends no event when it changes, so the app asks just after Return is pressed in a
/// terminal, and when another pane is shown. Nothing runs while nobody types.
@MainActor
final class FolderFollower: ObservableObject {
    /// Folder of each shell the app runs itself (not in herdr), by session.
    @Published private(set) var ownShells: [UUID: String] = [:]

    private weak var model: AppModel?
    private var monitor: Any?
    private var pending: Task<Void, Never>?

    func start(_ model: AppModel) {
        self.model = model
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 36 || event.keyCode == 76,
               event.window?.firstResponder is LineBreakTerminalView {
                MainActor.assumeIsolated { self?.check() }
            }
            return event
        }
        check()
    }

    /// Reads the folders now and twice more, for a shell that takes a moment.
    func check() {
        pending?.cancel()
        pending = Task { [weak self] in
            for wait in [150, 500, 1500] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard !Task.isCancelled, let self, let model = self.model else { return }
                self.readOwnShells(model)
                for ref in model.visiblePaneRefs { await model.refreshFolder(of: ref) }
            }
        }
    }

    private func readOwnShells(_ model: AppModel) {
        var folders: [UUID: String] = [:]
        for session in model.shellSessions where session.device.isLocal {
            folders[session.id] = ShellViewRegistry.view(for: session.id).flatMap(Self.folder)
        }
        if folders != ownShells { ownShells = folders }
    }

    private static func folder(of view: LineBreakTerminalView) -> String? {
        guard let pid = view.processHost?.process.shellPid, pid > 0 else { return nil }
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        return path.isEmpty ? nil : path
    }
}

extension AppModel {
    /// Asks herdr for one pane's folder, and takes a new snapshot only if it moved.
    func refreshFolder(of ref: PaneRef) async {
        guard case .connected = session(ref.deviceID).connection, let device = device(ref.deviceID) else { return }
        let service = service(for: device)
        if paneShells[ref] == nil, let shell = try? await service.paneShellName(paneID: ref.paneID) {
            paneShells[ref] = shell
        }
        guard let folder = try? await service.paneFolder(paneID: ref.paneID),
              folder != workingDirectory(for: ref) else { return }
        await refresh(ref.deviceID)
    }

    /// `path` as a header shows it: the home folder as `~`. On another device the home is
    /// not this Mac's, so the usual `/home/name` and `/Users/name` are shortened instead.
    static func headerFolder(_ path: String?, on device: Device) -> String? {
        guard let path, !path.isEmpty else { return nil }
        if device.isLocal { return (path as NSString).abbreviatingWithTildeInPath }
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        if parts.count >= 2, ["home", "Users"].contains(String(parts[0])) {
            return (["~"] + parts.dropFirst(2).map(String.init)).joined(separator: "/")
        }
        return path == "/root" || path.hasPrefix("/root/") ? "~" + path.dropFirst(5) : path
    }

    /// The header of a herdr pane, from the live session: `entry` was captured when the
    /// pane was first shown and its status and folder have moved on since.
    func paneHeader(for entry: AttachedEntry, focused: Bool) -> PaneHeader {
        let folder = Self.headerFolder(workingDirectory(for: entry.ref), on: entry.device)
        let onClick = { [weak self] in
            self?.focusVisiblePane(entry.ref)
            AttachViewRegistry.focus(entry.id)
        }
        if case .agent(let agent)? = attachedEntry(for: entry.ref) {
            // A subagent opened from the Agents card goes by its own name and closes here.
            let link = subagentLink(of: entry.ref)
            return PaneHeader(
                kind: agent.agent.agent, name: link?.name ?? ProgramName.agent(agent.agent.agent), folder: folder,
                status: agent.agent.status, unread: isUnread(agent), focused: focused, onClick: onClick,
                pane: entry.ref, close: link.map { link in { [weak self] in self?.closeSubagentPane(entry.ref, of: link) } }
            )
        }
        return PaneHeader(kind: nil, name: paneShells[entry.ref] ?? String(localized: "Terminal"),
                          folder: folder, focused: focused, onClick: onClick, pane: entry.ref)
    }
}
