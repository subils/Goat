import HerdrKit
import SwiftUI

// Local addition (not upstream): the right panel's cards. Tasks holds what the agent
// still has to do; Agents holds the session and the agents it started. Each floats on
// its own, as Aster's content card does. Colours come from `Theme` and sizes from
// `InspectorMetrics` through `ui()`, so a restyle or the interface size reaches it all.

enum InspectorMetrics {
    static var headerHeight: CGFloat { ui(38) }
    static var padding: CGFloat { ui(10) }
    static var rowRadius: CGFloat { ui(8) }
    static var glyph: CGFloat { ui(14) }
    static var title: CGFloat { ui(13) }
    static var detail: CGFloat { ui(11.5) }
    static var caption: CGFloat { ui(10.5) }
    /// Finished agents shown before "Show all".
    static let finishedShown = 5
}

/// A card's title bar: what it is, a short state, fold and close. It's also what you
/// drag the card by.
struct InspectorCardHeader: View {
    let section: InspectorSection
    let summary: String?
    var summaryColor: Color = Theme.textTertiary
    let folded: Bool
    /// Nil when it can't fold: it isn't stacked with an open card.
    let fold: (() -> Void)?
    let close: () -> Void
    @State private var hovered = false

    var body: some View {
        HStack(spacing: ui(7)) {
            Image(systemName: section.symbol)
                .font(.system(size: ui(11.5), weight: .medium))
                .foregroundStyle(Theme.textTertiary)
                .frame(width: ui(16))
            Text(section.title)
                .font(.system(size: ui(12.5), weight: .semibold))
                .foregroundStyle(Theme.text)
            if let summary {
                Text(verbatim: summary)
                    .font(.system(size: InspectorMetrics.caption, weight: .medium))
                    .foregroundStyle(summaryColor)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            Spacer(minLength: ui(4))
            if let fold {
                InspectorCardButton(systemName: "chevron.down", help: folded ? "Unfold" : "Fold", action: fold)
                    .rotationEffect(.degrees(folded ? -90 : 0))
                    .accessibilityIdentifier("inspector.\(section.rawValue).fold")
            }
            InspectorCardButton(systemName: "xmark", help: "Close; the title bar puts it back") { close() }
                .opacity(hovered ? 1 : 0.55)
                .accessibilityIdentifier("inspector.\(section.rawValue).close")
        }
        .padding(.leading, ui(12))
        .padding(.trailing, ui(6))
        .frame(height: InspectorMetrics.headerHeight)
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .hoverFade(hovered)
        .onTapGesture(count: 2) { fold?() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(section.title))
    }
}

struct InspectorCardButton: View {
    let systemName: String
    let help: LocalizedStringKey
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: ui(10), weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
                .frame(width: ui(22), height: ui(22))
                .background(Circle().fill(hovered ? AnyShapeStyle(Theme.itemWash) : AnyShapeStyle(.clear)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .hoverFade(hovered)
        .help(help)
        .accessibilityLabel(Text(help))
    }
}

struct InspectorEmptyState: View {
    let symbol: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    var hint: String? = nil

    var body: some View {
        VStack(spacing: ui(6)) {
            Image(systemName: symbol)
                .font(.system(size: ui(18), weight: .regular))
                .foregroundStyle(Theme.textGhost)
                .padding(.bottom, ui(2))
            Text(title)
                .font(.system(size: ui(12.5), weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            Text(detail)
                .font(.system(size: InspectorMetrics.detail))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            if let hint {
                Text(verbatim: hint)
                    .font(.system(size: InspectorMetrics.caption, design: .monospaced))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, ui(6))
                    .padding(.vertical, ui(3))
                    .background(RoundedRectangle(cornerRadius: ui(5)).fill(Theme.itemWash))
                    .textSelection(.enabled)
                    .padding(.top, ui(2))
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, ui(14))
        .padding(.horizontal, ui(8))
    }
}

// MARK: - Tasks

enum InspectorTasks {
    static func summary(_ list: ClaudeTaskList) -> String? {
        list.tasks.isEmpty ? nil : "\(list.completed)/\(list.tasks.count)"
    }
}

struct InspectorTasksBody: View {
    let list: ClaudeTaskList

    var body: some View {
        VStack(alignment: .leading, spacing: ui(8)) {
            if list.tasks.isEmpty {
                InspectorEmptyState(
                    symbol: "checklist",
                    title: "No task list yet",
                    detail: "When Claude plans work in steps, they show here and tick off as it goes.",
                    hint: "CLAUDE_CODE_ENABLE_TODO_TOOLS=1"
                )
            } else {
                InspectorProgress(done: list.completed, total: list.tasks.count)
                    .padding(.horizontal, ui(6))
                    .padding(.bottom, ui(2))
                VStack(alignment: .leading, spacing: ui(1)) {
                    ForEach(list.tasks) { task in
                        InspectorTaskRow(task: task, blocked: list.isBlocked(task), current: task.id == list.current?.id)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tasks")
    }
}

struct InspectorProgress: View {
    let done: Int
    let total: Int

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.itemWash)
                Capsule()
                    .fill(done == total ? Theme.success : Theme.accent)
                    .frame(width: total == 0 ? 0 : geometry.size.width * CGFloat(done) / CGFloat(total))
            }
        }
        .frame(height: ui(3))
        .animation(Motion.move, value: done)
        .accessibilityHidden(true)
    }
}

struct InspectorTaskRow: View {
    let task: ClaudeTask
    let blocked: Bool
    let current: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: ui(8)) {
            glyph
                .frame(width: InspectorMetrics.glyph, height: InspectorMetrics.glyph)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + ui(4.5) }
            VStack(alignment: .leading, spacing: ui(2)) {
                Text(verbatim: current ? (task.activeForm ?? task.subject) : task.subject)
                    .font(.system(size: InspectorMetrics.title, weight: current ? .medium : .regular))
                    .foregroundStyle(color)
                    .strikethrough(task.status == .completed, color: Theme.textGhost)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                if blocked {
                    Label {
                        Text("Waiting for \(task.blockedBy.map { "#\($0)" }.joined(separator: ", "))")
                    } icon: {
                        Image(systemName: "lock")
                    }
                    .font(.system(size: InspectorMetrics.caption))
                    .foregroundStyle(Theme.textTertiary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, ui(6))
        .padding(.vertical, ui(5))
        .background(
            RoundedRectangle(cornerRadius: InspectorMetrics.rowRadius, style: .continuous)
                .fill(current ? AnyShapeStyle(Theme.accentWash) : AnyShapeStyle(.clear))
        )
        .animation(Motion.quick, value: task.status)
        .accessibilityElement(children: .combine)
        .accessibilityValue(statusText)
        .accessibilityIdentifier("inspector.task.\(task.id)")
    }

    private var color: Color {
        switch task.status {
        case .completed: return Theme.textTertiary
        case .inProgress: return Theme.text
        case .pending: return blocked ? Theme.textTertiary : Theme.textSecondary
        }
    }

    private var statusText: Text {
        switch task.status {
        case .completed: return Text("Done")
        case .inProgress: return Text("In progress")
        case .pending: return blocked ? Text("Waiting") : Text("To do")
        }
    }

    @ViewBuilder private var glyph: some View {
        switch task.status {
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: InspectorMetrics.glyph))
                .foregroundStyle(Theme.success)
        case .inProgress:
            WorkingSpinner(color: Theme.working)
        case .pending:
            Circle()
                .strokeBorder(Theme.textGhost, lineWidth: 1.5)
                .padding(ui(1))
        }
    }
}

// MARK: - Agents

enum InspectorAgents {
    static func working(_ agents: [ClaudeAgentSummary]) -> Int { agents.filter { $0.status == .working }.count }
    static func summary(_ agents: [ClaudeAgentSummary]) -> String? {
        let working = working(agents)
        return working > 0 ? String(localized: "\(working) working") : (agents.isEmpty ? nil : "\(agents.count)")
    }
}

struct InspectorAgentsBody: View {
    let main: ClaudeMainAgent
    let agents: [ClaudeAgentSummary]
    let openAgentIDs: [String]
    let openMain: () -> Void
    let toggle: (String) -> Void
    @State private var showAllFinished = false

    private var active: [ClaudeAgentSummary] { agents.filter { $0.status != .done } }
    /// Newest first: the one that just ended is the one you look for.
    private var finished: [ClaudeAgentSummary] { agents.filter { $0.status == .done }.reversed() }

    var body: some View {
        VStack(alignment: .leading, spacing: ui(1)) {
            InspectorMainRow(main: main, action: openMain)
            ForEach(active) { agent in
                InspectorAgentRow(agent: agent, selected: openAgentIDs.contains(agent.id)) { toggle(agent.id) }
            }
            let shown = showAllFinished ? finished : Array(finished.prefix(InspectorMetrics.finishedShown))
            ForEach(shown) { agent in
                InspectorAgentRow(agent: agent, selected: openAgentIDs.contains(agent.id)) { toggle(agent.id) }
            }
            if finished.count > InspectorMetrics.finishedShown {
                Button {
                    showAllFinished.toggle()
                } label: {
                    Text(showAllFinished ? "Show fewer" : "Show all \(finished.count) finished")
                        .font(.system(size: InspectorMetrics.detail, weight: .medium))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, ui(6))
                        .frame(height: ui(26))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .accessibilityIdentifier("inspector.agents.showAll")
            }
            if agents.isEmpty {
                Text("Subagents Claude starts show here. Click one to read its chat.")
                    .font(.system(size: InspectorMetrics.detail))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, ui(6))
                    .padding(.vertical, ui(4))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Agents")
    }
}

/// A row of the agents list: a mark, a title and a line of details. Selected means its
/// chat is open.
struct InspectorRowChrome<Mark: View, Title: View, Details: View>: View {
    let selected: Bool
    var indent: CGFloat = 0
    let action: () -> Void
    @ViewBuilder let mark: Mark
    @ViewBuilder let title: Title
    @ViewBuilder let details: Details
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: ui(8)) {
                mark
                    .frame(width: InspectorMetrics.glyph, height: InspectorMetrics.glyph)
                    .padding(.top, ui(2))
                VStack(alignment: .leading, spacing: ui(2)) {
                    title
                    details
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, ui(6) + indent)
            .padding(.trailing, ui(6))
            .padding(.vertical, ui(6))
            .background(
                RoundedRectangle(cornerRadius: InspectorMetrics.rowRadius, style: .continuous)
                    .fill(selected ? AnyShapeStyle(Theme.itemWashSelected) : (hovered ? AnyShapeStyle(Theme.itemWash) : AnyShapeStyle(.clear)))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .hoverFade(hovered)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct InspectorMainRow: View {
    let main: ClaudeMainAgent
    let action: () -> Void

    var body: some View {
        InspectorRowChrome(selected: false, action: action) {
            if main.status == .working {
                WorkingSpinner(color: Theme.working)
            } else {
                Image(systemName: "terminal")
                    .font(.system(size: ui(11), weight: .medium))
                    .foregroundStyle(Theme.textTertiary)
            }
        } title: {
            Text("main")
                .font(.system(size: InspectorMetrics.title, weight: .medium))
                .foregroundStyle(Theme.text)
        } details: {
            Text(verbatim: details)
                .font(.system(size: InspectorMetrics.detail))
                .foregroundStyle(Theme.textTertiary)
                .monospacedDigit()
                .lineLimit(1)
        }
        .help("The session itself: a click puts the keyboard in its terminal")
        .accessibilityIdentifier("inspector.agent.main")
    }

    private var details: String {
        let status: String
        switch main.status {
        case .working: status = String(localized: "Working")
        case .idle: status = String(localized: "Waiting for you")
        case .notRunning: status = String(localized: "Not running")
        }
        return main.tokens > 0 ? "\(status) · \(InspectorFormat.tokens(main.tokens)) tokens" : status
    }
}

struct InspectorAgentRow: View {
    let agent: ClaudeAgentSummary
    let selected: Bool
    let action: () -> Void

    var body: some View {
        InspectorRowChrome(selected: selected, indent: ui(12) * CGFloat(agent.depth - 1), action: action) {
            InspectorAgentMark(status: agent.status)
        } title: {
            HStack(spacing: ui(5)) {
                if let kind = agent.kind, kind != "general-purpose" {
                    Text(verbatim: kind)
                        .font(.system(size: InspectorMetrics.detail, weight: .medium))
                        .foregroundStyle(Theme.textTertiary)
                }
                Text(verbatim: agent.name)
                    .font(.system(size: InspectorMetrics.title, weight: agent.status == .working ? .medium : .regular))
                    .foregroundStyle(agent.status == .done ? Theme.textSecondary : Theme.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        } details: {
            VStack(alignment: .leading, spacing: ui(2)) {
                // Only a working agent's time moves, once a second, and only while shown.
                if agent.status == .working {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        detailLine(InspectorFormat.details(agent, now: context.date))
                    }
                    if let activity = agent.activity {
                        Text(verbatim: activity)
                            .font(.system(size: InspectorMetrics.detail))
                            .foregroundStyle(Theme.textGhost)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                } else {
                    detailLine(InspectorFormat.details(agent, includeStatus: agent.status != .done))
                }
            }
        }
        .help(selected ? "Close its chat" : "Open its chat beside the terminal")
        .accessibilityLabel(Text(verbatim: agent.name))
        .accessibilityValue(Text(verbatim: InspectorFormat.details(agent, includeStatus: true)))
        .accessibilityIdentifier("inspector.agent.\(agent.id)")
    }

    private func detailLine(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: InspectorMetrics.detail))
            .foregroundStyle(Theme.textTertiary)
            .monospacedDigit()
            .lineLimit(1)
    }
}

struct InspectorAgentMark: View {
    let status: ClaudeAgentSummary.Status

    var body: some View {
        switch status {
        case .working:
            WorkingSpinner(color: Theme.working)
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: InspectorMetrics.glyph))
                .foregroundStyle(Theme.success)
        case .interrupted:
            Image(systemName: "pause.circle.fill")
                .font(.system(size: InspectorMetrics.glyph))
                .foregroundStyle(Theme.warning)
        case .stopped:
            Image(systemName: "stop.circle")
                .font(.system(size: InspectorMetrics.glyph))
                .foregroundStyle(Theme.textGhost)
        }
    }
}
