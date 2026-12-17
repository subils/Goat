import HerdrKit
import SwiftUI

/// Command-palette style search over agents, terminals, and spaces across all devices (⌘K),
/// drawn as Aster's: a card floating over the window, no sheet (RootView places it).
struct SearchSheet: View {
    @ObservedObject var model: AppModel
    @State private var query = ""
    @State private var highlighted = 0
    @FocusState private var fieldFocused: Bool

    enum Result: Identifiable {
        case agent(AppModel.AgentEntry)
        case terminal(AppModel.TerminalEntry)
        case space(AppModel.SpaceEntry)

        var id: String {
            switch self {
            case .agent(let entry): return "agent-\(entry.id)"
            case .terminal(let entry): return "terminal-\(entry.id)"
            case .space(let entry): return "space-\(entry.id)"
            }
        }
    }

    private var results: [Result] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let agents = model.devices.flatMap { device in
            model.session(device.id).agents.map { model.agentEntry(device: device, agent: $0) }
        }.filter { entry in
            q.isEmpty
                || entry.title.lowercased().contains(q)
                || entry.agent.title.lowercased().contains(q)
                || entry.agent.agent.lowercased().contains(q)
                || (entry.agent.name?.lowercased().contains(q) ?? false)
                || (entry.tabLabel?.lowercased().contains(q) ?? false)
                || (entry.agent.terminalTitleStripped ?? entry.agent.terminalTitle)?
                    .lowercased().contains(q) == true
                || entry.device.name.lowercased().contains(q)
                || model.spaceName(deviceID: entry.device.id, workspaceID: entry.agent.workspaceID)
                    .lowercased().contains(q)
        }
        let spaces = model.devices.flatMap { device in
            model.session(device.id).workspaces.map { AppModel.SpaceEntry(device: device, workspace: $0) }
        }.filter { entry in
            q.isEmpty
                || entry.workspace.label.lowercased().contains(q)
                || entry.device.name.lowercased().contains(q)
        }
        let terminals = model.devices.flatMap { model.terminalEntries(for: $0) }.filter { entry in
            q.isEmpty
                || entry.title.lowercased().contains(q)
                || (entry.pane.cwd?.lowercased().contains(q) ?? false)
                || (entry.tab?.label.lowercased().contains(q) ?? false)
                || entry.device.name.lowercased().contains(q)
                || model.spaceName(deviceID: entry.device.id, workspaceID: entry.pane.workspaceID)
                    .lowercased().contains(q)
        }
        // Sidebar follows herdr tab order so drag-reorder sticks. ⌘K still
        // ranks by urgency: needs input, unread, working, then the rest.
        let ranked = agents.sorted {
            let r0 = searchRank($0)
            let r1 = searchRank($1)
            if r0 != r1 { return r0 < r1 }
            return ($0.agent.revision ?? 0) > ($1.agent.revision ?? 0)
        }
        return ranked.map(Result.agent) + terminals.map(Result.terminal) + spaces.map(Result.space)
    }

    private func searchRank(_ entry: AppModel.AgentEntry) -> Int {
        // An unread result ranks the same whether it reads done, idle or unknown.
        let status = entry.agent.status
        if status != .blocked, status != .working, model.isUnread(entry) { return 1 }
        switch status {
        case .blocked: return 0
        case .working: return 2
        case .done: return 3
        case .idle: return 4
        case .unknown: return 5
        }
    }

    /// Closed with Esc, a click outside or leaving the app: the terminal on screen gets
    /// the keyboard back. A choice gives it to the terminal chosen instead.
    private func dismiss(refocus: Bool = true) {
        model.showSearch = false
        if refocus { focusVisibleTerminal() }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                TextField("Search agents, terminals and spaces", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: ui(21)))
                    .focused($fieldFocused)
                    .onSubmit { chooseHighlighted() }
                    .onKeyPress(.downArrow) {
                        highlighted = min(highlighted + 1, max(results.count - 1, 0))
                        return .handled
                    }
                    .onKeyPress(.upArrow) {
                        highlighted = max(highlighted - 1, 0)
                        return .handled
                    }
                    .onKeyPress(.escape) {
                        dismiss()
                        return .handled
                    }
            }
            .padding(.horizontal, ui(16))
            .frame(height: ui(58))

            if results.isEmpty {
                Text("No matches")
                    .font(.system(size: ui(13)))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, ui(16))
                    .padding(.bottom, ui(16))
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: ui(2)) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { index, result in
                                row(result, isHighlighted: index == highlighted)
                                    .onTapGesture { choose(result) }
                                    .onHover { if $0 { highlighted = index } }
                            }
                        }
                        .padding(.horizontal, ui(5.4))
                        .padding(.bottom, ui(5.4))
                    }
                    // Six rows show, as in Aster's palette; the rest scroll.
                    .frame(maxHeight: ui(36 * 6 + 4))
                    // anchor: nil moves the minimum to reveal the row — a no-op when it
                    // is already visible, so hovering never yanks the scroll position.
                    .onChange(of: highlighted) { _, index in
                        guard results.indices.contains(index) else { return }
                        proxy.scrollTo(results[index].id, anchor: nil)
                    }
                    // Reopening ⌘K starts at the top even if the sheet was left
                    // scrolled to the bottom.
                    .onAppear {
                        if let first = results.first { proxy.scrollTo(first.id, anchor: .top) }
                    }
                }
            }

        }
        .frame(width: Aster.paletteWidth)
        .background(RoundedRectangle(cornerRadius: Aster.paletteRadius, style: .continuous).fill(Theme.palette))
        .overlay(RoundedRectangle(cornerRadius: Aster.paletteRadius, style: .continuous)
            .strokeBorder(Theme.paletteEdge, lineWidth: 0.75))
        .compositingGroup()
        .shadow(color: Theme.paletteShadow, radius: ui(12), y: ui(4))
        .onAppear { fieldFocused = true }
        .onChange(of: query) { _, _ in highlighted = 0 }
    }

    @ViewBuilder
    private func row(_ result: Result, isHighlighted: Bool) -> some View {
        HStack(spacing: ui(9)) {
            switch result {
            case .agent(let entry):
                PaneRowLabel(model: model, entry: .agent(entry))
            case .terminal(let entry):
                PaneRowLabel(model: model, entry: .terminal(entry))
            case .space(let entry):
                Image(systemName: "folder")
                    .font(.system(size: ui(12)))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: ui(16))
                Text(entry.workspace.label)
                    .font(.system(size: ui(13)))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Spacer(minLength: ui(8))
                RowTrailing(
                    model: model,
                    text: model.agentCount(in: entry) == 1
                        ? String(localized: "Space · 1 agent")
                        : String(localized: "Space · \(model.agentCount(in: entry)) agents"),
                    device: entry.device
                )
            }
        }
        .padding(.leading, ui(9.5))
        .padding(.trailing, ui(10.5))
        .frame(height: Aster.paletteRowHeight)
        .background(
            RoundedRectangle(cornerRadius: ui(8), style: .continuous)
                .fill(isHighlighted ? AnyShapeStyle(Theme.paletteSelection) : AnyShapeStyle(.clear))
        )
        .contentShape(Rectangle())
    }

    private func chooseHighlighted() {
        guard results.indices.contains(highlighted) else { return }
        choose(results[highlighted])
    }

    private func choose(_ result: Result) {
        switch result {
        case .agent(let entry):
            model.reveal(entry.ref)
        case .terminal(let entry):
            model.reveal(entry.ref)
        case .space(let entry):
            model.selectSpace(entry.ref)
        }
        dismiss(refocus: false)
    }
}

extension AppModel {
    /// ⌘K: opens the palette, or closes it and gives the keyboard back to the terminal on
    /// screen. The sidebar's search bar opens it too; a click on a tab never does.
    func toggleSearch() {
        if showSearch {
            showSearch = false
            focusVisibleTerminal()
        } else {
            showSearch = true
        }
    }
}
