import AppKit
import HerdrKit
import SwiftUI

// Local addition (not upstream): the sidebar in Herdr's arrangement. Search on
// top, spaces with a colour each, and every agent below grouped by its state.

/// Agent states as the sidebar groups them, in display order.
enum AgentGroup: Int, CaseIterable, Identifiable {
    case needsInput, done, working, idle

    var id: Int { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .needsInput: return "Needs input"
        case .done: return "Done"
        case .working: return "Working"
        case .idle: return "Idle"
        }
    }

    var color: Color {
        switch self {
        case .needsInput: return Color(nsColor: .systemOrange)
        case .done: return Theme.success
        case .working: return Theme.warning
        case .idle: return Theme.textTertiary
        }
    }

    init(status: AgentStatus, unread: Bool) {
        switch status {
        case .blocked: self = .needsInput
        case .working: self = .working
        case .done, .idle, .unknown: self = unread ? .done : .idle
        }
    }
}

/// Soft, evenly weighted tints; a space keeps its own while it exists.
enum SpaceTint {
    private static let palette: [NSColor] = [
        .init(srgbRed: 0.56, green: 0.76, blue: 0.77, alpha: 1), // teal
        .init(srgbRed: 0.86, green: 0.77, blue: 0.52, alpha: 1), // sand
        .init(srgbRed: 0.61, green: 0.70, blue: 0.87, alpha: 1), // blue
        .init(srgbRed: 0.85, green: 0.63, blue: 0.70, alpha: 1), // rose
        .init(srgbRed: 0.64, green: 0.78, blue: 0.60, alpha: 1), // green
        .init(srgbRed: 0.73, green: 0.65, blue: 0.86, alpha: 1), // violet
    ]

    static func color(_ workspaceID: String) -> Color {
        let digits = Int(workspaceID.drop { !$0.isNumber }.prefix { $0.isNumber })
        let seed = digits.map { $0 - 1 } ?? workspaceID.utf8.reduce(0) { $0 + Int($1) }
        return Color(nsColor: palette[((seed % palette.count) + palette.count) % palette.count])
    }
}

/// What an agent is: the Claude Code creature, or the kind's brand icon.
struct AgentMark: View {
    let kind: String
    var width: CGFloat = ui(15)

    var body: some View {
        if ["claude", "claude-code"].contains(kind.lowercased()) {
            ClaudeCreature().frame(width: width, height: width * 8 / 12)
        } else if let icon = BrandIconLoader.agentIcon(for: kind) {
            BrandIcon(resource: icon, size: ui(13)).foregroundStyle(Theme.textSecondary)
        } else {
            Image(systemName: "sparkle").font(.system(size: ui(11))).foregroundStyle(Theme.textTertiary)
        }
    }
}

private struct ClaudeCreature: View {
    private static let rows = [
        "..########..",
        "..########..",
        "..#.####.#..",
        "############",
        "############",
        "..########..",
        "..#.#..#.#..",
        "..#.#..#.#..",
    ]

    var body: some View {
        Canvas { context, size in
            let cell = size.width / 12
            var path = Path()
            for (y, row) in Self.rows.enumerated() {
                for (x, mark) in row.enumerated() where mark == "#" {
                    // A hair of overlap hides the seams between cells.
                    path.addRect(CGRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell,
                                        width: cell + 0.15, height: cell + 0.15))
                }
            }
            context.fill(path, with: .color(Color(red: 0.85, green: 0.47, blue: 0.34)))
        }
        .accessibilityHidden(true)
    }
}

extension SidebarView {
    /// Search, spaces, then every agent by state. Replaces the upstream lists.
    var workspaceSections: some View {
        VStack(spacing: 0) {
            SidebarSearchField { model.showSearch = true }
                .padding(.horizontal, ui(8))
                .padding(.bottom, ui(1))

            SidebarListHeader(title: "Spaces") {
                SidebarHeaderButton(systemName: "plus", title: "New Space") { model.showNewSpace = true }
            }
            .padding(.horizontal, ui(8))

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.visibleSpaces) { entry in
                        TintedSpaceRow(entry: entry, model: model)
                    }
                }
                .padding(.horizontal, ui(8))
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: .infinity)

            Rectangle().fill(Theme.hairline).frame(height: 1)

            // Half each, as in Herdr: agents stay in the same place however many spaces there are.
            AgentGroupList(model: model)
                .frame(maxHeight: .infinity)
        }
    }
}

private struct SidebarListHeader<Trailing: View>: View {
    let title: LocalizedStringKey
    var count: Int?
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: ui(6)) {
            Text(title).foregroundStyle(Theme.textTertiary)
            if let count { Text("\(count)").foregroundStyle(Theme.textGhost) }
            Spacer(minLength: 0)
            trailing()
        }
        .font(.system(size: ui(11.5), weight: .medium))
        .padding(.horizontal, ui(8))
        .frame(height: ui(30))
    }
}

private struct SidebarSearchField: View {
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: ui(7)) {
                Image(systemName: "magnifyingglass").font(.system(size: ui(12)))
                Text("Search").font(.system(size: ui(12.5)))
                Spacer(minLength: 0)
                Text(verbatim: "⌘K").font(.system(size: ui(11)))
            }
            .foregroundStyle(Theme.textTertiary)
            .padding(.horizontal, ui(9))
            .frame(height: ui(28))
            .background(RoundedRectangle(cornerRadius: ui(7)).fill(hovered ? Theme.itemWashSelected : Theme.itemWash))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .accessibilityLabel("Search")
    }
}

private struct TintedSpaceRow: View {
    let entry: AppModel.SpaceEntry
    @ObservedObject var model: AppModel
    @State private var hovered = false

    var body: some View {
        let selected = model.currentSpace == entry.ref
        Button { model.openSpace(entry.ref) } label: {
            HStack(spacing: ui(9)) {
                RoundedRectangle(cornerRadius: ui(3))
                    .fill(SpaceTint.color(entry.workspace.workspaceID))
                    .frame(width: ui(9), height: ui(9))
                    .frame(width: ui(15))
                Text(entry.workspace.label)
                    .font(.system(size: ui(13), weight: selected ? .medium : .regular))
                    .foregroundStyle(selected ? Theme.text : Theme.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if model.showsRowDeviceBadges { DeviceChip(device: entry.device) }
            }
            .padding(.leading, entry.indented ? SidebarDefaults.indentWidth : 0)
            .padding(.horizontal, ui(8))
            .frame(height: ui(30))
            .background(RoundedRectangle(cornerRadius: ui(7))
                .fill(selected ? AnyShapeStyle(Theme.itemWashSelected)
                      : hovered ? AnyShapeStyle(Theme.itemWash) : AnyShapeStyle(.clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            Button("New Agent…") { model.showNewAgent(in: entry.ref) }
            Button("New Terminal") { model.openSpace(entry.ref); model.newTerminalInCurrentSpace() }
            Divider()
            Button("Rename…") { model.spaceToRename = entry }
            if let index = siblings.firstIndex(where: { $0.id == entry.id }) {
                if index > 0 {
                    Button("Move Up") { model.moveSpace(entry, onto: siblings[index - 1], placeAfter: false) }
                }
                if index + 1 < siblings.count {
                    Button("Move Down") { model.moveSpace(entry, onto: siblings[index + 1], placeAfter: true) }
                }
            }
            Divider()
            Button("Close Space…", role: .destructive) { model.requestCloseSpace(entry) }
        }
    }

    private var siblings: [AppModel.SpaceEntry] {
        model.visibleSpaces.filter { $0.device.id == entry.device.id && !$0.indented }
    }
}

private struct AgentGroupList: View {
    @ObservedObject var model: AppModel
    @AppStorage("sidebar.idleCollapsed") private var idleCollapsed = false

    var body: some View {
        let agents = model.allAgents
        VStack(spacing: 0) {
            SidebarListHeader(title: "Agents", count: agents.count) {
                SidebarHeaderButton(systemName: "plus", title: "New Agent") { model.showNewAgent = true }
            }
            .padding(.horizontal, ui(8))
            .padding(.top, ui(6))

            ScrollView {
                // Redraws the "2m" labels; state changes redraw on their own.
                TimelineView(.periodic(from: .now, by: 20)) { context in
                    VStack(spacing: 0) {
                        if agents.isEmpty {
                            Text("No agents")
                                .font(.system(size: ui(12)))
                                .foregroundStyle(Theme.textGhost)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(ui(8))
                        }
                        let groups = model.agentsByGroup
                        ForEach(AgentGroup.allCases) { group in
                            let members = groups[group] ?? []
                            if !members.isEmpty {
                                groupHeader(group, count: members.count)
                                if group != .idle || !idleCollapsed {
                                    ForEach(members) { entry in
                                        GroupedAgentRow(entry: entry, now: context.date, model: model)
                                        let subagents = model.subagents(of: entry)
                                        ForEach(subagents) { subagent in
                                            SubagentRow(subagent: subagent, isLast: subagent == subagents.last) {
                                                model.selectAgent(entry.ref, revealInSidebar: false)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, ui(8))
                    .padding(.bottom, ui(8))
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .onChange(of: model.localClaudeSessions, initial: true) { _, sessions in model.watchSubagents(sessions) }
    }

    @ViewBuilder
    private func groupHeader(_ group: AgentGroup, count: Int) -> some View {
        let label = HStack(spacing: ui(6)) {
            Text(group.title).foregroundStyle(group.color)
            Text("\(count)").foregroundStyle(Theme.textGhost)
            Spacer(minLength: 0)
            if group == .idle {
                Image(systemName: "chevron.down")
                    .font(.system(size: ui(9), weight: .semibold))
                    .foregroundStyle(Theme.textGhost)
                    .rotationEffect(.degrees(idleCollapsed ? -90 : 0))
            }
        }
        .font(.system(size: ui(11.5), weight: .medium))
        .padding(.horizontal, ui(8))
        .frame(height: ui(26))
        .contentShape(Rectangle())
        .padding(.top, ui(4))

        if group == .idle {
            Button { withAnimation(.easeInOut(duration: 0.2)) { idleCollapsed.toggle() } } label: { label }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .accessibilityValue(idleCollapsed ? "Collapsed" : "Expanded")
        } else {
            label
        }
    }
}

private struct GroupedAgentRow: View {
    let entry: AppModel.AgentEntry
    let now: Date
    @ObservedObject var model: AppModel
    @State private var hovered = false

    var body: some View {
        // Its own state: an idle agent whose subagents work is listed under Working.
        let group = AgentGroup(status: entry.agent.status, unread: model.isUnread(entry))
        let selected = !model.isDetailCovered && model.selectedShellID == nil && model.selectedPane == entry.ref
        let space = model.spaceName(deviceID: entry.device.id, workspaceID: entry.agent.workspaceID)
        Button { model.selectAgent(entry.ref, revealInSidebar: false) } label: {
            HStack(spacing: ui(7)) {
                ProgramMark(kind: entry.agent.agent).frame(width: ui(15))
                (Text(space).foregroundStyle(selected || group != .idle ? Theme.text : Theme.textSecondary)
                    + Text(verbatim: " · \(entry.title)").foregroundStyle(Theme.textTertiary))
                    .font(.system(size: ui(13)))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: ui(4))
                if let since = model.statusSince[entry.ref] {
                    Text(verbatim: Self.elapsed(from: since, to: now))
                        .font(.system(size: ui(11.5)).monospacedDigit())
                        .foregroundStyle(Theme.textTertiary)
                }
                mark(group).frame(width: ui(12), height: ui(12))
            }
            .padding(.horizontal, ui(8))
            .frame(height: ui(30))
            .background(RoundedRectangle(cornerRadius: ui(7))
                .fill(selected ? AnyShapeStyle(Theme.itemWashSelected)
                      : hovered ? AnyShapeStyle(Theme.itemWash) : AnyShapeStyle(.clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(entry.title)
        .accessibilityLabel(Text(verbatim: "\(space), \(entry.title)"))
        .accessibilityValue(Text(group.title))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            Button("Rename…") { model.agentToRename = entry }
            if ["claude", "claude-code"].contains(entry.agent.agent.lowercased()) {
                Button("Read full conversation") {
                    model.toggleConversationHistory(for: entry.ref, revealInSidebar: false)
                }
            }
            Divider()
            Button("Close…", role: .destructive) { model.requestClosePane(entry.ref, name: entry.title) }
        }
    }

    @ViewBuilder
    private func mark(_ group: AgentGroup) -> some View {
        switch group {
        case .working:
            WorkingSpinner(color: group.color).frame(width: ui(12), height: ui(12))
        case .needsInput:
            Image(systemName: "exclamationmark.circle.fill").font(.system(size: ui(11.5))).foregroundStyle(group.color)
        case .done:
            Circle().fill(group.color).frame(width: ui(7), height: ui(7))
        case .idle:
            Circle().strokeBorder(Theme.textGhost, lineWidth: 1.5).frame(width: ui(8), height: ui(8))
        }
    }

    static func elapsed(from start: Date, to now: Date) -> String {
        let minutes = Int(max(0, now.timeIntervalSince(start)) / 60)
        if minutes < 1 { return "<1m" }
        if minutes < 60 { return "\(minutes)m" }
        if minutes < 60 * 24 { return "\(minutes / 60)h" }
        return "\(minutes / 60 / 24)d"
    }
}

extension AppModel {
    /// Every agent in the device scope, whatever space is open, in tab order.
    var allAgents: [AgentEntry] {
        let devices = deviceFilter.flatMap { device($0) }.map { [$0] } ?? self.devices
        return devices.flatMap { device in
            let state = session(device.id)
            let spaceRank = Dictionary(state.workspaces.enumerated().map { ($1.workspaceID, $0) }, uniquingKeysWith: { a, _ in a })
            let tabRank = Dictionary(state.tabs.enumerated().map { ($1.tabID, $0) }, uniquingKeysWith: { a, _ in a })
            return state.agents
                .map { agentEntry(device: device, agent: $0) }
                .sorted {
                    let a = (spaceRank[$0.agent.workspaceID] ?? .max, tabRank[$0.agent.tabID] ?? .max)
                    let b = (spaceRank[$1.agent.workspaceID] ?? .max, tabRank[$1.agent.tabID] ?? .max)
                    return a < b
                }
        }
    }

    var agentsByGroup: [AgentGroup: [AgentEntry]] {
        Dictionary(grouping: allAgents) { entry in
            let group = AgentGroup(status: entry.agent.status, unread: isUnread(entry))
            // As Herdr does with helpers: an agent waiting on its subagents isn't idle.
            return group == .idle && !subagents(of: entry).isEmpty ? .working : group
        }
    }

    /// The next or previous agent down the sidebar's list, whatever space it is in. As in
    /// Herdr, a folded Idle group still takes part. From a plain terminal it enters the
    /// list at the end it is heading away from.
    func selectAgent(offset: Int) {
        let groups = agentsByGroup
        let list = AgentGroup.allCases.flatMap { groups[$0] ?? [] }.map(\.ref)
        guard !list.isEmpty else { return }
        let shown = selectedShellID == nil && !isDetailCovered ? selectedPane : nil
        guard let index = list.firstIndex(where: { $0 == shown }) else {
            selectAgent(offset > 0 ? list[0] : list[list.count - 1], revealInSidebar: false)
            return
        }
        let target = list[(index + offset + list.count) % list.count]
        if target != shown { selectAgent(target, revealInSidebar: false) }
    }

    /// Spaces by their place in the sidebar, worktrees included.
    func openSpace(number: Int) {
        guard visibleSpaces.indices.contains(number - 1) else { return }
        openSpace(visibleSpaces[number - 1].ref)
    }

    /// Records when an agent's state last changed. Changes from before the app
    /// opened are unknown, so those rows show no time instead of a made-up one.
    func noteStatusTimes(_ agents: [AgentInfo], deviceID: UUID) {
        func bucket(_ status: AgentStatus) -> Int {
            switch status {
            case .blocked: return 0
            case .working: return 1
            case .done, .idle, .unknown: return 2 // reading a result is not a change
            }
        }
        let old = Dictionary(session(deviceID).agents.map { ($0.paneID, $0.status) }, uniquingKeysWith: { a, _ in a })
        for agent in agents {
            guard let before = old[agent.paneID], bucket(before) != bucket(agent.status) else { continue }
            statusSince[PaneRef(deviceID: deviceID, paneID: agent.paneID)] = Date()
        }
    }
}
