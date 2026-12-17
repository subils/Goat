import AppKit
import HerdrKit
import SwiftUI

// Local addition (not upstream): the sidebar, drawn as Aster's (AsterChrome.swift). Two
// pinned agents on top, spaces with a colour each, and every agent below grouped by its
// state, all in Aster's rows: a small icon, the name, the selected row in a light pill.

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

    /// The state's colour for text, which needs more contrast than an icon.
    var textColor: Color {
        switch self {
        case .needsInput: return Theme.needsInputText
        case .done: return Theme.doneText
        case .working: return Theme.workingText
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

/// What an agent is: the Claude Code creature, Codex's icon, or a generic terminal.
struct AgentMark: View {
    let kind: String
    var width: CGFloat = ui(15)

    var body: some View {
        if kind.lowercased() == "claude" || kind.lowercased().hasPrefix("claude-") {
            ClaudeCreature().frame(width: width, height: width * 8 / 12)
        } else if let icon = BrandIconLoader.agentIcon(for: kind) {
            BrandIcon(resource: icon, size: ui(13)).foregroundStyle(Theme.textSecondary)
        } else {
            Image(systemName: "terminal").font(.system(size: ui(11))).foregroundStyle(Theme.textTertiary)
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
            PinnedTiles(model: model)
                .padding(.bottom, ui(3))

            // Title and one row each at least: a label and a row, and for agents a group's too.
            SidebarListSplit(topMinimum: Aster.labelHeight + Aster.rowPitch,
                             bottomMinimum: Aster.rowPitch + ui(8),
                             headerHeight: Aster.labelHeight + ui(6)) {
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

                    ScrollView {
                        SpaceList(model: model)
                            .padding(.horizontal, Aster.sideInset)
                            .padding(.top, ui(2))
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            } header: { active, dragging in
                AgentsHeader(model: model, active: active, dragging: dragging)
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
        // Aster's section label: small, semibold, grey, from 12 pt in.
        HStack(spacing: ui(6)) {
            Text(title).foregroundStyle(Theme.sidebarLabel)
            if let count { Text("\(count)").foregroundStyle(Theme.sidebarDetail) }
            Spacer(minLength: 0)
            trailing()
        }
        .font(.system(size: ui(11), weight: .semibold))
        .padding(.leading, Aster.labelLeading)
        .padding(.trailing, Aster.sideInset)
        .frame(height: Aster.labelHeight)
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
        let row = Aster.rowPitch
        VStack(spacing: 0) {
            ForEach(Array(spaces.enumerated()), id: \.element.id) { index, entry in
                let lifted = drag?.id == entry.id || settle?.id == entry.id
                let shift = shift(of: index, in: spaces, row: row)
                TintedSpaceRow(
                    entry: entry,
                    model: model,
                    lifted: lifted,
                    siblings: spaces.filter { $0.device.id == entry.device.id },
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
            // A drop that changes nothing settles back home.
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
    @State private var pressed = false
    /// An agent, tab or pane held over the row: it lifts a little, to take it.
    @State private var dropTarget = false

    var body: some View {
        let selected = model.currentSpace == entry.ref
        HStack(spacing: Aster.iconGap) {
            RoundedRectangle(cornerRadius: ui(3.5), style: .continuous)
                .fill(SpaceTint.color(entry.workspace.workspaceID))
                .frame(width: ui(12), height: ui(12))
                .frame(width: Aster.iconBox)
            if model.renaming == .space(entry.ref) {
                InlineRenameField(name: entry.workspace.label, font: .system(size: ui(13))) {
                    model.finishRename($0)
                }
            } else {
                Text(entry.workspace.label)
                    .font(.system(size: ui(13)))
                    .foregroundStyle(Theme.sidebarText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if model.showsDeviceBadges { DeviceChip(device: entry.device) }
        }
        .padding(.leading, Aster.iconLeading)
        .padding(.trailing, ui(10))
        .asterRow(selected: selected, hovered: hovered || dropTarget, lifted: lifted || dropTarget,
                  pressed: pressed && !lifted)
        .overlay {
            // While the name is edited, clicks belong to the field.
            if model.renaming != .space(entry.ref) { RowMouseHost(
                onClick: { model.openSpace(entry.ref) },
                onDoubleClick: { model.beginRename(entry) },
                onDrag: onDrag,
                onDragEnd: onDragEnd,
                onPress: { pressed = $0 },
                menu: { menu }
            ) }
        }
        .onHover { hovered = $0 }
        // Dropped here, an agent, a tab or a pane moves to this space, running. A pinned
        // tile dragged out of the tiles unpins, wherever it lands, as everywhere else.
        .onDrop(of: [PaneDrag.type], isTargeted: $dropTarget) { providers in
            PaneDrag.load(providers) { refs, source in
                if source == .tile {
                    if let ref = refs.first { PinnedAgents.unpin(ref) }
                    return
                }
                model.movePanes(refs, to: entry.ref)
            }
        }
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

/// One line of the agent list. The list is one flat `ForEach` over these, with ids that
/// stay put, so a row moving from Working to Needs input slides there as itself, icon and
/// loader with it, instead of fading out of one group and into another.
/// By terminal, not pane: an agent moved to another space keeps its row, which slides.
private enum AgentListItem: Hashable {
    case agent(String)
    case subagent(String, String)
    /// The folded idle agents, as one quiet row (flat list).
    case idleFold

    static func key(_ entry: AppModel.AgentEntry) -> String {
        "\(entry.device.id.uuidString)-\(entry.agent.terminalID ?? entry.agent.paneID)"
    }
}

/// The Agents header, which is also the divider between Spaces and Agents: drag it to
/// share the sidebar, double-click it to share it in half.
struct AgentsHeader: View {
    @ObservedObject var model: AppModel
    let active: Bool
    let dragging: Bool

    var body: some View {
        let waiting = model.agentsByGroup[.needsInput]?.count ?? 0
        HStack(spacing: ui(6)) {
            Text("Agents").foregroundStyle(Theme.sidebarLabel)
            Spacer(minLength: 0)
            if waiting > 0 {
                Text("\(waiting) needs you")
                    .foregroundStyle(Theme.needsInputText)
                    .contentTransition(.numericText(value: Double(waiting)))
                    .animation(Motion.quick, value: waiting)
                    .transition(.opacity)
            }
        }
        .font(.system(size: ui(11), weight: .semibold))
        .padding(.leading, Aster.labelLeading)
        .padding(.trailing, Aster.labelLeading)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .top) {
            SidebarSplitGrabber(active: active, dragging: dragging).padding(.top, ui(3))
        }
        .animation(Motion.quick, value: waiting > 0)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Drag to give Agents or Spaces more room")
    }
}

private struct AgentGroupList: View {
    @ObservedObject var model: AppModel
    @AppStorage("sidebar.idleCollapsed") private var idleCollapsed = false
    /// Off for the first drawing, so the list doesn't fly in when the app opens.
    @State private var animates = false

    var body: some View {
        let groups = model.agentsByGroup
        let entries = Dictionary(groups.values.joined().map { (AgentListItem.key($0), $0) }, uniquingKeysWith: { a, _ in a })
        let items = items(groups)
        ScrollView {
            // Redraws the "2m" labels; state changes redraw on their own.
            TimelineView(.periodic(from: .now, by: 20)) { context in
                VStack(spacing: 0) {
                    if items.isEmpty {
                        Text("No agents")
                            .font(.system(size: ui(12)))
                            .foregroundStyle(Theme.sidebarDetail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, Aster.labelLeading - Aster.sideInset)
                            .frame(height: Aster.rowPitch)
                    }
                    ForEach(items, id: \.self) { item in
                        switch item {
                        case .idleFold:
                            idleFold(count: groups[.idle]?.count ?? 0)
                                .zIndex(-1)
                                .transition(.opacity)
                        case .agent(let key):
                            if let entry = entries[key] {
                                // Its own zIndex: above the others while it travels.
                                AgentRow(entry: entry, now: context.date, model: model)
                                    .transition(.opacity)
                            }
                        case .subagent(let key, let id):
                            if let entry = entries[key], let subagents = Optional(model.subagents(of: entry)),
                               let subagent = subagents.first(where: { $0.id == id }) {
                                SubagentRow(subagent: subagent, isLast: subagent == subagents.last) {
                                    model.selectAgent(entry.ref)
                                }
                                .zIndex(1)
                                .transition(.opacity)
                            }
                        }
                    }
                }
                .animation(animates ? Motion.move : nil, value: items)
                .padding(.horizontal, Aster.sideInset)
                .padding(.bottom, ui(8))
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        // Rows scrolled under the foot fade out instead of being cut.
        .mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: ui(12))
            }
        }
        .onChange(of: model.localClaudeSessions, initial: true) { _, sessions in model.watchSubagents(sessions) }
        .onChange(of: items.isEmpty, initial: true) { _, empty in
            if !empty, !animates { DispatchQueue.main.async { animates = true } }
        }
    }

    private func items(_ groups: [AgentGroup: [AppModel.AgentEntry]]) -> [AgentListItem] {
        func rows(_ members: [AppModel.AgentEntry]) -> [AgentListItem] {
            members.flatMap { entry in
                [.agent(AgentListItem.key(entry))] + model.subagents(of: entry).map { .subagent(AgentListItem.key(entry), $0.id) }
            }
        }
        // Most urgent first, no headers: each row shows its own state. Idle agents fold
        // into one row at the end.
        let active = [AgentGroup.needsInput, .done, .working].flatMap { rows(groups[$0] ?? []) }
        guard let idle = groups[.idle], !idle.isEmpty else { return active }
        return active + [.idleFold] + (idleCollapsed ? [] : rows(idle))
    }

    /// "Idle 3" and a chevron, quieter than the rows; a click folds them in or out.
    private func idleFold(count: Int) -> some View {
        Button { idleCollapsed.toggle() } label: {
            HStack(spacing: ui(6)) {
                Text("Idle").foregroundStyle(Theme.sidebarLabel)
                Text("\(count)")
                    .foregroundStyle(Theme.sidebarDetail)
                    .contentTransition(.numericText(value: Double(count)))
                    .animation(Motion.quick, value: count)
                Image(systemName: "chevron.right")
                    .font(.system(size: ui(8.5), weight: .bold))
                    .foregroundStyle(Theme.sidebarDetail)
                    .rotationEffect(.degrees(idleCollapsed ? 0 : 90))
                    .animation(Motion.move, value: idleCollapsed)
                Spacer(minLength: 0)
            }
            .font(.system(size: ui(11.5), weight: .medium))
            .padding(.leading, Aster.labelLeading - Aster.sideInset)
            .frame(height: ui(30))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .padding(.top, ui(4))
        .accessibilityValue(idleCollapsed ? "Collapsed" : "Expanded")
    }

}

/// One agent: its own title first, its space as a dot in the space's colour and a quiet
/// name (which gives way first), the time only where it tells something (waiting for you,
/// finished), and its state as a mark at the end.
private struct AgentRow: View {
    let entry: AppModel.AgentEntry
    let now: Date
    @ObservedObject var model: AppModel
    @State private var hovered = false
    /// Moving to another place: lifted above the rows it crosses, as a dragged space is.
    @State private var travelling = false
    @State private var trip = 0

    var body: some View {
        let group = AgentGroup(status: entry.agent.status, unread: model.isUnread(entry))
        let selected = model.selectedShellID == nil && model.selectedPane == entry.ref
        let space = model.spaceName(deviceID: entry.device.id, workspaceID: entry.agent.workspaceID)
        let renaming = model.renaming == .pane(entry.ref, .sidebar)
        // While the name is edited, the row is no button: clicks belong to the field.
        Group {
            if renaming {
                label(group: group, space: space, renaming: true)
                    .asterRow(selected: selected, hovered: hovered)
            } else {
                Button { model.selectAgent(entry.ref) } label: {
                    label(group: group, space: space, renaming: false)
                }
                .buttonStyle(AsterRowButtonStyle(selected: selected, hovered: hovered, lifted: travelling))
                .simultaneousGesture(TapGesture(count: 2).onEnded { model.beginRename(entry.ref, in: .sidebar) })
                // Onto a tile at the top to pin it, onto a space to move it there.
                .onDrag { PaneDrag.provider([entry.ref], from: .row) } preview: {
                    label(group: group, space: space, renaming: false)
                        .asterRow(selected: true, hovered: false)
                        .frame(width: ui(240))
                }
            }
        }
        // Close on hover at the row's end, over the state mark, as tabs show theirs.
        .overlay(alignment: .trailing) {
            TabCloseButton(help: "Close", label: "Close") { model.closePane(entry.ref) }
                .padding(.trailing, Aster.rowCloseTrailing)
                .opacity(closeShown ? 1 : 0)
                .allowsHitTesting(closeShown)
                .hoverFade(closeShown)
        }
        .onHover { hovered = $0 }
        .zIndex(travelling ? 2 : 1)
        .onChange(of: group) { _, _ in travel() }
        // Moved to another space, it can change place too.
        .onChange(of: entry.agent.workspaceID) { _, _ in travel() }
        .help("\(entry.title) · \(space)")
        .accessibilityLabel(Text(verbatim: "\(entry.title), \(space)"))
        .accessibilityValue(Text(group.title))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var closeShown: Bool { hovered && model.renaming != .pane(entry.ref, .sidebar) }

    /// Lifted above the rows it crosses while it slides to its new place.
    private func travel() {
        guard Motion.move != nil else { return }
        trip += 1
        let this = trip
        travelling = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { if trip == this { travelling = false } }
    }

    private func label(group: AgentGroup, space: String, renaming: Bool) -> some View {
        let idle = group == .idle
        return HStack(spacing: Aster.iconGap) {
            ProgramMark(kind: entry.agent.agent)
                .frame(width: Aster.iconBox)
                .opacity(idle ? 0.6 : 1)
            if renaming {
                InlineRenameField(name: entry.title, font: .system(size: ui(13))) { model.finishRename($0) }
            } else {
                HStack(spacing: ui(7)) {
                    Text(verbatim: entry.title)
                        .font(.system(size: ui(13), weight: group == .needsInput ? .medium : .regular))
                        .foregroundStyle(idle ? Theme.sidebarLabel : Theme.sidebarText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(1)
                    // The space gives way before the title does.
                    HStack(spacing: ui(4)) {
                        Circle()
                            .fill(SpaceTint.color(entry.agent.workspaceID))
                            .frame(width: ui(6), height: ui(6))
                        Text(verbatim: space)
                            .font(.system(size: ui(11.5)))
                            .foregroundStyle(Theme.sidebarDetail)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                // Another space's name is there at once and travels with the row.
                .contentTransition(.identity)
            }
            Spacer(minLength: ui(4))
            PromptQueueBadge(entry: entry)
            if group == .needsInput || group == .done, let since = model.statusSince[entry.ref] {
                Text(verbatim: Self.elapsed(from: since, to: now))
                    .font(.system(size: ui(11.5)).monospacedDigit())
                    .foregroundStyle(group == .needsInput ? Theme.needsInputText : Theme.sidebarDetail)
                    .transition(.opacity)
            }
            // Every mark stays in the row, so they travel with it; the new one springs in
            // (only fades with Reduce Motion).
            ZStack {
                ForEach(AgentGroup.allCases) { kind in
                    // The spring only for the swap: where the mark is follows the row.
                    mark(kind, shown: kind == group)
                        .animation(Motion.notice) { content in
                            content
                                .opacity(kind == group ? 1 : 0)
                                .scaleEffect(kind == group || Motion.reduced ? 1 : 0.5)
                        }
                }
            }
            .frame(width: ui(14), height: ui(14))
            // The ✕ takes its place on hover.
            .opacity(closeShown ? 0 : 1)
            .hoverFade(closeShown)
        }
        .padding(.leading, Aster.iconLeading)
        .padding(.trailing, ui(10))
    }

    @ViewBuilder
    private func mark(_ group: AgentGroup, shown: Bool) -> some View {
        switch group {
        case .working:
            RowSpinner(color: group.color, running: shown).frame(width: ui(12), height: ui(12))
        case .needsInput:
            Image(systemName: "exclamationmark.circle.fill").font(.system(size: ui(13))).foregroundStyle(group.color)
        case .done:
            Image(systemName: "checkmark.circle.fill").font(.system(size: ui(12))).foregroundStyle(group.color)
        case .idle:
            Circle().fill(Theme.sidebarFaint).frame(width: ui(5), height: ui(5))
        }
    }

    static func elapsed(from start: Date, to now: Date) -> String {
        let minutes = Int(max(0, now.timeIntervalSince(start)) / 60)
        if minutes < 1 { return "now" }
        if minutes < 60 { return "\(minutes)m" }
        if minutes < 60 * 24 { return "\(minutes / 60)h" }
        return "\(minutes / 60 / 24)d"
    }
}

extension AppModel {
    /// Every agent on every device, whatever space is open, in tab order.
    var allAgents: [AgentEntry] {
        devices.flatMap { device in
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
        let shown = selectedShellID == nil ? selectedPane : nil
        guard let index = list.firstIndex(where: { $0 == shown }) else {
            selectAgent(offset > 0 ? list[0] : list[list.count - 1])
            return
        }
        let target = list[(index + offset + list.count) % list.count]
        if target != shown { selectAgent(target) }
    }

    /// Spaces by their place in the sidebar.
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
