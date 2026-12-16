import CoreServices
import HerdrKit
import SwiftUI

// Local addition (not upstream): Claude Code's working subagents under their agent.

/// Keeps `AppModel.subagents` current for the local Claude sessions herdr reports.
/// FSEvents wakes it when a session's `subagents` folder changes; nothing is polled, and
/// with no local Claude session it doesn't watch at all.
final class SubagentWatcher {
    var onChange: (([String: [ClaudeSubagent]]) -> Void)?

    private let reader: ClaudeSubagentReader
    private let queue = DispatchQueue(label: "goat.subagents", qos: .utility)
    // Only touched on `queue`.
    private var sessions: Set<String> = []
    private var found: [String: [ClaudeSubagent]] = [:]
    private var stream: FSEventStreamRef?

    init(reader: ClaudeSubagentReader = ClaudeSubagentReader()) { self.reader = reader }

    deinit { if let stream { Self.stop(stream) } }

    func watch(_ sessions: Set<String>) {
        queue.async { [self] in
            self.sessions = sessions
            if sessions.isEmpty, let stream {
                Self.stop(stream)
                self.stream = nil
            } else if !sessions.isEmpty, stream == nil {
                start()
            }
            found = found.filter { sessions.contains($0.key) }
            read(sessions, always: true)
        }
    }

    private func start() {
        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        let callback: FSEventStreamCallback = { _, info, _, paths, _, _ in
            guard let info, let paths = unsafeBitCast(paths, to: NSArray.self) as? [String] else { return }
            Unmanaged<SubagentWatcher>.fromOpaque(info).takeUnretainedValue().changed(paths)
        }
        guard let stream = FSEventStreamCreate(
            nil, callback, &context, [reader.projects.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)
        ) else { return }
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
        self.stream = stream
    }

    private static func stop(_ stream: FSEventStreamRef) {
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    /// Every session's transcript changes in there all day; only `subagents` matters.
    private func changed(_ paths: [String]) {
        let parts = paths.map { $0.split(separator: "/") }.filter { $0.contains("subagents") }
        read(sessions.filter { id in parts.contains { $0.contains(Substring(id)) } }, always: false)
    }

    private func read(_ ids: Set<String>, always: Bool) {
        let before = found
        for id in ids {
            let active = reader.active(sessionID: id)
            found[id] = active.isEmpty ? nil : active
        }
        guard always || found != before else { return }
        let result = found
        DispatchQueue.main.async { [weak self] in self?.onChange?(result) }
    }
}

extension AppModel {
    /// The Claude sessions open on this Mac. Other devices keep theirs on their own disk.
    var localClaudeSessions: Set<String> {
        Set(devices.filter(\.isLocal).flatMap { session($0.id).agents }.compactMap { $0.agentSession?.sessionID })
    }

    func subagents(of entry: AgentEntry) -> [ClaudeSubagent] {
        guard entry.device.isLocal, let id = entry.agent.agentSession?.sessionID else { return [] }
        return subagents[id] ?? []
    }

    func watchSubagents(_ sessions: Set<String>) {
        subagentWatcher.onChange = { [weak self] found in
            MainActor.assumeIsolated {
                if self?.subagents != found { self?.subagents = found }
            }
        }
        subagentWatcher.watch(sessions)
    }
}

/// One working subagent: the tree line, what it is doing, the loader. A click opens the
/// agent it belongs to, where its work is shown.
struct SubagentRow: View {
    let subagent: ClaudeSubagent
    let isLast: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                TreeBranch(continues: !isLast)
                    .stroke(Theme.textGhost, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .frame(width: 9)
                    // Across the gap between rows, so the line reads as one.
                    .padding(.vertical, -1)
                Text(verbatim: subagent.name)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                WorkingSpinner(color: AgentGroup.working.color).frame(width: 12, height: 12)
            }
            .padding(.leading, 15)
            .padding(.trailing, 8)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 7).fill(hovered ? AnyShapeStyle(Theme.itemWash) : AnyShapeStyle(.clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(subagent.name)
        .accessibilityLabel(Text(verbatim: subagent.name))
        .accessibilityValue(Text("Working"))
        .accessibilityIdentifier("sidebar.subagent")
    }
}

/// └, or ├ when another row follows, with a rounded corner.
struct TreeBranch: Shape {
    let continues: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let corner = min(5, rect.width)
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.midY - corner))
        path.addQuadCurve(to: CGPoint(x: rect.minX + corner, y: rect.midY), control: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        if continues {
            path.move(to: CGPoint(x: rect.minX, y: rect.midY - corner))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        }
        return path
    }
}
