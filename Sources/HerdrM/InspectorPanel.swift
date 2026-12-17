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

// MARK: - Lists that fold

/// Tasks' and Agents' lists: open work, then what finished in the last five minutes
/// (newest first), then one quiet "N done" row that folds away everything older (HerdrKit
/// `RecentWork`). One `ForEach` keyed by item, the disclosure row among them, so a row
/// that changes place slides there as itself, and one that crosses five minutes while
/// folded shrinks into the "N done" row below it as the count rolls.
struct InspectorFoldingList<Element: Identifiable & Equatable & Sendable, Row: View>: View where Element.ID == String {
    let work: RecentWork<Element>
    let name: String
    /// A row; `older` for one behind the disclosure row.
    @ViewBuilder let row: (Element, _ older: Bool) -> Row
    /// Folded by default, and again for another session (the card's body is keyed by it).
    /// Not remembered: what finished long ago is rarely what you came for.
    @State private var expandedHere = false
    /// Pictures only: films open and close it as the button does.
    @Environment(\.inspectorDoneExpanded) private var forced
    private var expanded: Bool { forced ?? expandedHere }

    private enum Entry: Identifiable {
        case item(Element, older: Bool)
        case disclosure(Int)

        var id: String {
            switch self {
            case .item(let element, _): "item." + element.id
            case .disclosure: "disclosure"
            }
        }
    }

    private var entries: [Entry] {
        var entries = work.shown.map { Entry.item($0, older: false) }
        guard !work.older.isEmpty else { return entries }
        entries.append(.disclosure(work.older.count))
        if expanded { entries += work.older.map { Entry.item($0, older: true) } }
        return entries
    }

    var body: some View {
        let entries = entries
        VStack(alignment: .leading, spacing: ui(1)) {
            ForEach(entries) { entry in
                switch entry {
                case .item(let element, let older):
                    row(element, older)
                        // Above the "N done" row it folds down into it; below it, it comes
                        // out from under it.
                        .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: older ? .top : .bottom)))
                case .disclosure(let count):
                    InspectorDisclosureRow(count: count, expanded: expanded) {
                        withAnimation(Motion.move) { expandedHere.toggle() }
                    }
                    .transition(.opacity)
                    // Above the rows: one that folds slides under it, older ones come out
                    // from under it.
                    .zIndex(3)
                    .accessibilityIdentifier("inspector.\(name).done")
                }
            }
        }
        // The list's own value: the cards around it and AppModel are untouched.
        .animation(Motion.move, value: entries.map(\.id))
        .onChange(of: work.older.isEmpty) { _, empty in if empty { expandedHere = false } }
    }
}

private struct InspectorDoneExpandedKey: EnvironmentKey {
    static let defaultValue: Bool? = nil
}

extension EnvironmentValues {
    /// Pictures only: holds the "N done" rows open or shut instead of their own state.
    var inspectorDoneExpanded: Bool? {
        get { self[InspectorDoneExpandedKey.self] }
        set { self[InspectorDoneExpandedKey.self] = newValue }
    }
}

/// The quiet row that holds what finished earlier, as Finder's sidebar sections or
/// Reminders' Show Completed: a light chevron in the marks' column that turns as it opens,
/// "12 done" in the titles' column in a secondary grey, a wash on hover like the rows'.
struct InspectorDisclosureRow: View {
    let count: Int
    let expanded: Bool
    let toggle: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: ui(8)) {
                Image(systemName: "chevron.right")
                    .font(.system(size: ui(9), weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
                    .rotationEffect(.degrees(expanded ? 90 : 0))
                    .frame(width: InspectorMetrics.glyph, height: InspectorMetrics.glyph)
                // Only the number rolls.
                HStack(spacing: ui(3.5)) {
                    Text(verbatim: "\(count)")
                        .contentTransition(.numericText(value: Double(count)))
                    Text("done")
                }
                .font(.system(size: InspectorMetrics.detail, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
                Spacer(minLength: 0)
            }
            .padding(.horizontal, ui(6))
            .frame(height: ui(28))
            .background(
                RoundedRectangle(cornerRadius: InspectorMetrics.rowRadius, style: .continuous)
                    .fill(Theme.itemWash)
                    .opacity(hovered ? 1 : 0)
                    .hoverFade(hovered)
            )
            // The card's own colour, unseen at rest: a row folding into it goes under it.
            .background(Rectangle().fill(Theme.floatingCard))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .help(expanded ? "Hide what finished more than 5 minutes ago" : "Show what finished more than 5 minutes ago")
        .accessibilityLabel(Text("\(count) done"))
        .accessibilityValue(expanded ? Text("Expanded") : Text("Collapsed"))
    }
}

/// A row on its way to another place passes over the rows between: solid in the card's
/// colour and a touch lifted from the first frame, settling with `quick`, as the
/// sidebar's agent rows do.
struct InspectorTravel: ViewModifier {
    /// What sends the row across others: finished or not, folded or not. A change among
    /// open states (to do, in progress) moves a row at most past the ones that rise
    /// with it, under the lifted one, so it doesn't lift.
    let trigger: String
    @State private var travelling = false
    @State private var trip = 0

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: InspectorMetrics.rowRadius, style: .continuous)
                    .fill(Theme.floatingCard)
                    .shadow(color: .black.opacity(0.12), radius: ui(4), y: ui(1))
                    .opacity(travelling ? 1 : 0)
                    .animation(travelling ? nil : Motion.quick, value: travelling)
            }
            .zIndex(travelling ? 2 : 1)
            .onChange(of: trigger) { _, _ in travel() }
    }

    private func travel() {
        guard Motion.move != nil else { return }
        trip += 1
        let this = trip
        travelling = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { if trip == this { travelling = false } }
    }
}

// MARK: - Tasks

enum InspectorTasks {
    static func summary(_ list: ClaudeTaskList) -> String? {
        list.tasks.isEmpty ? nil : "\(list.completed)/\(list.tasks.count)"
    }
}

/// In progress, then to do, then done in the last five minutes; older ones behind "N done".
/// The header's count says how far along it is, so there is no progress bar.
struct InspectorTasksBody: View {
    let list: ClaudeTaskList
    let work: RecentWork<ClaudeTask>

    var body: some View {
        InspectorFoldingList(work: work, name: "tasks") { task, older in
            InspectorTaskRow(task: task, blocked: list.isBlocked(task), current: task.id == list.current?.id)
                .modifier(InspectorTravel(trigger: "\(task.status == .completed)|\(older)"))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tasks")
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
                .animation(Motion.quick, value: task.status)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + ui(4.5) }
            VStack(alignment: .leading, spacing: ui(2)) {
                Text(verbatim: current ? (task.activeForm ?? task.subject) : task.subject)
                    .font(.system(size: InspectorMetrics.title, weight: current ? .medium : .regular))
                    .foregroundStyle(color)
                    // "Writing tests" becomes "Write tests" at once: two lines fading
                    // across each other read as a blur.
                    .contentTransition(.identity)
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
                .fill(Theme.accentWash)
                .opacity(current ? 1 : 0)
                .animation(Motion.quick, value: current)
        )
        .accessibilityElement(children: .combine)
        .accessibilityValue(statusText)
        .accessibilityIdentifier("inspector.task.\(task.id)")
    }

    /// Done is softer than to do: the check says it, no strike-through.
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
                .transition(.opacity)
        case .inProgress:
            WorkingSpinner(color: Theme.working)
                .transition(.opacity)
        case .pending:
            Circle()
                .strokeBorder(Theme.textGhost, lineWidth: 1.5)
                .padding(ui(1))
                .transition(.opacity)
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

/// main, then working agents, then the ones that ended in the last five minutes; older
/// ones behind "N done", as Tasks.
struct InspectorAgentsBody: View {
    let main: ClaudeMainAgent
    let work: RecentWork<ClaudeAgentSummary>
    let openAgentIDs: [String]
    let openMain: () -> Void
    let toggle: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: ui(1)) {
            InspectorMainRow(main: main, action: openMain)
            InspectorFoldingList(work: work, name: "agents") { agent, older in
                InspectorAgentRow(agent: agent, selected: openAgentIDs.contains(agent.id)) { toggle(agent.id) }
                    .modifier(InspectorTravel(trigger: "\(agent.status != .working)|\(older)"))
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
                            // Gone with the row's state: fading, it would trail outside
                            // the row as it slides.
                            .transition(.identity)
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
