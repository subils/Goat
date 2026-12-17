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

            // Title and one row each at least: spaces' 30 + 30, agents' 36 + a group's 30 + 30.
            SidebarListSplit(topMinimum: ui(60), bottomMinimum: ui(96)) {
                VStack(spacing: 0) {
                    SidebarListHeader(title: "Spaces") {
                        SidebarHeaderButton(systemName: "plus", title: "New Space (⇧⌘N)") { model.newSpaceNow() }
                            .contextMenu {
                                Button("New Space") { model.newSpaceNow() }
                                if model.devices.count > 1 {
                                    ForEach(model.devices) { device in
                                        Button("New Space on \(device.name)") { model.newSpaceNow(on: device) }
                                    }
                                }
                                Divider()
                                Button("New Space in Folder…") { model.showNewSpace = true }
                            }
                            .popover(isPresented: $model.showNewSpace, arrowEdge: .bottom) {
                                NewSpaceFolderPopover(model: model)
                            }
                    }
                    .padding(.horizontal, ui(8))

                    ScrollView {
                        SpaceList(model: model)
                            .padding(.horizontal, ui(8))
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            } bottom: {
                AgentGroupList(model: model)
            }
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

private struct SpaceDrag: Equatable {
    let id: String
    var offset: CGFloat
}

/// The spaces, dragged up and down to reorder them as tabs are: the rows in between
/// stand aside with `Motion.move`, and on release the list reorders at once while the
/// row settles from where the mouse let go. A space moves among its own device's.
private struct SpaceList: View {
    @ObservedObject var model: AppModel
    @State private var drag: SpaceDrag?
    @State private var settle: SpaceDrag?

    var body: some View {
        let spaces = model.visibleSpaces
        let row = ui(30)
        VStack(spacing: 0) {
            ForEach(Array(spaces.enumerated()), id: \.element.id) { index, entry in
                let lifted = drag?.id == entry.id || settle?.id == entry.id
                let shift = shift(of: index, in: spaces, row: row)
                TintedSpaceRow(
                    entry: entry,
                    model: model,
                    lifted: lifted,
                    siblings: spaces.filter { $0.device.id == entry.device.id && !$0.indented },
                    onDrag: { offset in
                        if settle?.id == entry.id { settle = nil }
                        drag = SpaceDrag(id: entry.id, offset: held(offset, index: index, in: spaces, row: row))
                    },
                    onDragEnd: { offset in
                        drop(entry, index: index, offset: held(offset, index: index, in: spaces, row: row), in: spaces, row: row)
                    }
                )
                .offset(y: shift)
                .animation(drag == nil ? nil : Motion.move, value: shift)
                .offset(y: drag?.id == entry.id ? drag?.offset ?? 0 : settle?.id == entry.id ? settle?.offset ?? 0 : 0)
                .zIndex(lifted ? 2 : 0)
            }
        }
        // Showing another device's spaces is a new list, not a reorder.
        .transaction(value: model.deviceFilter) { $0.animation = nil }
        .animation(Motion.move, value: spaces.map(\.id))
    }

    /// The rows of the dragged space's device, which is as far as it can go.
    private func range(of index: Int, in spaces: [AppModel.SpaceEntry]) -> ClosedRange<Int> {
        let device = spaces[index].device.id
        let first = spaces.firstIndex { $0.device.id == device } ?? index
        let last = spaces.lastIndex { $0.device.id == device } ?? index
        return first...last
    }

    private func target(from index: Int, offset: CGFloat, in spaces: [AppModel.SpaceEntry], row: CGFloat) -> Int {
        let bounds = range(of: index, in: spaces)
        return min(max(index + Int((offset / row).rounded()), bounds.lowerBound), bounds.upperBound)
    }

    private func held(_ offset: CGFloat, index: Int, in spaces: [AppModel.SpaceEntry], row: CGFloat) -> CGFloat {
        let bounds = range(of: index, in: spaces)
        return min(max(offset, CGFloat(bounds.lowerBound - index) * row), CGFloat(bounds.upperBound - index) * row)
    }

    private func shift(of index: Int, in spaces: [AppModel.SpaceEntry], row: CGFloat) -> CGFloat {
        guard let drag, let from = spaces.firstIndex(where: { $0.id == drag.id }), from != index else { return 0 }
        let to = target(from: from, offset: drag.offset, in: spaces, row: row)
        if index > from, index <= to { return -row }
        if index < from, index >= to { return row }
        return 0
    }

    private func drop(_ entry: AppModel.SpaceEntry, index: Int, offset: CGFloat, in spaces: [AppModel.SpaceEntry], row: CGFloat) {
        let to = target(from: index, offset: offset, in: spaces, row: row)
        Motion.instantly {
            // A move that would split a repository from its worktrees is refused: back home.
            let moved = to != index && model.moveSpace(entry, onto: spaces[to], placeAfter: to > index)
            settle = SpaceDrag(id: entry.id, offset: moved ? offset - CGFloat(to - index) * row : offset)
            drag = nil
        }
        DispatchQueue.main.async {
            withAnimation(Motion.move, completionCriteria: .logicallyComplete) {
                settle = SpaceDrag(id: entry.id, offset: 0)
            } completion: {
                if settle?.id == entry.id, settle?.offset == 0 { settle = nil }
            }
        }
    }
}

private struct TintedSpaceRow: View {
    let entry: AppModel.SpaceEntry
    @ObservedObject var model: AppModel
    let lifted: Bool
    let siblings: [AppModel.SpaceEntry]
    let onDrag: (CGFloat) -> Void
    let onDragEnd: (CGFloat) -> Void
    @State private var hovered = false

    var body: some View {
        let selected = model.currentSpace == entry.ref
        HStack(spacing: ui(9)) {
            RoundedRectangle(cornerRadius: ui(3))
                .fill(SpaceTint.color(entry.workspace.workspaceID))
                .frame(width: ui(9), height: ui(9))
                .frame(width: ui(15))
            if model.renaming == .space(entry.ref) {
                InlineRenameField(name: entry.workspace.label, font: .system(size: ui(13), weight: .medium)) {
                    model.finishRename($0)
                }
            } else {
                Text(entry.workspace.label)
                    .font(.system(size: ui(13), weight: selected ? .medium : .regular))
                    .foregroundStyle(selected ? Theme.text : Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if model.showsRowDeviceBadges { DeviceChip(device: entry.device) }
        }
        .padding(.leading, entry.indented ? SidebarDefaults.indentWidth : 0)
        .padding(.horizontal, ui(8))
        .frame(height: ui(30))
        .background(RoundedRectangle(cornerRadius: ui(7))
            .fill(selected || lifted ? AnyShapeStyle(Theme.itemWashSelected)
                  : hovered ? AnyShapeStyle(Theme.itemWash) : AnyShapeStyle(.clear)))
        // Lifted, the row is solid and casts a little shadow, so it passes over the others.
        .background {
            RoundedRectangle(cornerRadius: ui(7))
                .fill(Theme.sidebarSolid)
                .shadow(color: .black.opacity(0.18), radius: ui(5), y: ui(1.5))
                .opacity(lifted ? 1 : 0)
        }
        .contentShape(Rectangle())
        .overlay {
            // While the name is edited, clicks belong to the field.
            if model.renaming != .space(entry.ref) { RowMouseHost(
                onClick: { model.openSpace(entry.ref) },
                onDoubleClick: { model.beginRename(entry) },
                onDrag: onDrag,
                onDragEnd: onDragEnd,
                menu: { menu }
            ) }
        }
        .onHover { hovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.openSpace(entry.ref) }
    }

    private var menu: [RowMouseHost.MenuItem] {
        var items: [RowMouseHost.MenuItem] = [
            .init(title: "New Terminal") { model.openSpace(entry.ref); model.newTerminalInCurrentSpace() },
            .separator,
            .init(title: "Rename") { model.beginRename(entry) },
        ]
        if let index = siblings.firstIndex(where: { $0.id == entry.id }) {
            if index > 0 {
                items.append(.init(title: "Move Up") { model.moveSpace(entry, onto: siblings[index - 1], placeAfter: false) })
            }
            if index + 1 < siblings.count {
                items.append(.init(title: "Move Down") { model.moveSpace(entry, onto: siblings[index + 1], placeAfter: true) })
            }
        }
        items += [.separator, .init(title: "Close Space") { model.closeSpace(entry) }]
        return items
    }
}

private struct AgentGroupList: View {
    @ObservedObject var model: AppModel
    @AppStorage("sidebar.idleCollapsed") private var idleCollapsed = false

    var body: some View {
        let agents = model.allAgents
        VStack(spacing: 0) {
            SidebarListHeader(title: "Agents", count: agents.count) { EmptyView() }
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
                                                model.selectAgent(entry.ref)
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
        let renaming = model.renaming == .pane(entry.ref, .sidebar)
        // While the name is edited, the row is no button: clicks belong to the field.
        Group {
            if renaming {
                label(group: group, selected: selected, space: space, renaming: true)
            } else {
                Button { model.selectAgent(entry.ref) } label: {
                    label(group: group, selected: selected, space: space, renaming: false)
                }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture(count: 2).onEnded { model.beginRename(entry.ref, in: .sidebar) })
            }
        }
        .onHover { hovered = $0 }
        .help(entry.title)
        .accessibilityLabel(Text(verbatim: "\(space), \(entry.title)"))
        .accessibilityValue(Text(group.title))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            Button("Rename") { model.beginRename(entry.ref, in: .sidebar) }
            if ["claude", "claude-code"].contains(entry.agent.agent.lowercased()) {
                Button("Read full conversation") {
                    model.toggleConversationHistory(for: entry.ref)
                }
            }
            Divider()
            Button("Close", role: .destructive) { model.closePane(entry.ref) }
        }
    }

    private func label(group: AgentGroup, selected: Bool, space: String, renaming: Bool) -> some View {
        HStack(spacing: ui(7)) {
            ProgramMark(kind: entry.agent.agent).frame(width: ui(15))
            if renaming {
                HStack(spacing: ui(3.5)) {
                    (Text(space).foregroundStyle(Theme.text) + Text(verbatim: " ·").foregroundStyle(Theme.textTertiary))
                        .font(.system(size: ui(13)))
                        .fixedSize()
                    InlineRenameField(name: entry.title, font: .system(size: ui(13))) { model.finishRename($0) }
                }
            } else {
                (Text(space).foregroundStyle(selected || group != .idle ? Theme.text : Theme.textSecondary)
                    + Text(verbatim: " · \(entry.title)").foregroundStyle(Theme.textTertiary))
                    .font(.system(size: ui(13)))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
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
            selectAgent(offset > 0 ? list[0] : list[list.count - 1])
            return
        }
        let target = list[(index + offset + list.count) % list.count]
        if target != shown { selectAgent(target) }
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
