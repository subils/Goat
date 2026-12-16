import AppKit
import HerdrKit
import SwiftUI

// Local addition (not upstream): Chrome-style tabs for the current space, drawn
// in the title bar. One tab per herdr tab, then the app-owned standalone shells.

enum TabStripMetrics {
    static let height: CGFloat = 38
    static let tabHeight: CGFloat = 32
    static let maxTabWidth: CGFloat = 210
    static let minTabWidth: CGFloat = 64
    static let flare: CGFloat = 8
}

/// One tab of the strip.
struct StripTab: Identifiable, Equatable {
    enum Kind: Equatable {
        case pane(TabRef, main: PaneRef, panes: [PaneRef])
        case shell(UUID)
    }

    let kind: Kind
    let title: String
    let agentKind: String?
    let status: AgentStatus
    let unread: Bool
    let path: String?

    var id: String {
        switch kind {
        case .pane(let ref, _, _): return "tab-\(ref.deviceID.uuidString)-\(ref.tabID)"
        case .shell(let id): return "shell-\(id.uuidString)"
        }
    }
}

struct TabStrip: View {
    @ObservedObject var model: AppModel
    @State private var hoveredID: String?
    @State private var drag: (id: String, offset: CGFloat)?

    var body: some View {
        let tabs = model.stripTabs
        let selectedID = model.selectedStripTabID
        GeometryReader { geometry in
            let plusWidth: CGFloat = 34
            let available = max(0, geometry.size.width - plusWidth - TabStripMetrics.flare * 2)
            let width = min(TabStripMetrics.maxTabWidth,
                            max(TabStripMetrics.minTabWidth, available / CGFloat(max(1, tabs.count))))
            HStack(alignment: .bottom, spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .bottom, spacing: 0) {
                            ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                                tabView(tab, index: index, tabs: tabs, width: width, selectedID: selectedID)
                                    .id(tab.id)
                            }
                        }
                        .padding(.horizontal, TabStripMetrics.flare)
                        .frame(height: TabStripMetrics.height, alignment: .bottom)
                    }
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                    .frame(width: min(CGFloat(tabs.count) * width + TabStripMetrics.flare * 2,
                                      available + TabStripMetrics.flare * 2))
                    .onChange(of: selectedID) { _, id in
                        if let id { withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) } }
                    }
                }
                TitlebarIconButton(systemName: "plus", help: "New Terminal (⌘T)") {
                    model.newTerminalInCurrentSpace()
                }
                .contextMenu {
                    Button("New Terminal") { model.newTerminalInCurrentSpace() }
                    Button("New Agent…") { model.showNewAgent = true }
                }
                .frame(width: plusWidth, height: TabStripMetrics.tabHeight)
                .accessibilityIdentifier("tabstrip.new")
                Spacer(minLength: 0)
            }
        }
        .frame(height: TabStripMetrics.height)
    }

    private func tabView(_ tab: StripTab, index: Int, tabs: [StripTab], width: CGFloat, selectedID: String?) -> some View {
        let selected = tab.id == selectedID
        let hovered = hoveredID == tab.id
        let dragging = drag?.id == tab.id
        let nextSelected = index + 1 < tabs.count && tabs[index + 1].id == selectedID
        return ZStack(alignment: .trailing) {
            HStack(spacing: 7) {
                StripTabIcon(tab: tab)
                Text(tab.title)
                    .font(.system(size: 12.5, weight: selected ? .medium : .regular))
                    .foregroundStyle(selected ? Theme.text : Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 11)
            .padding(.trailing, selected || hovered ? 27 : 10)
            .frame(width: width, height: TabStripMetrics.tabHeight)
            .background {
                if selected {
                    ChromeTabShape(radius: 9, flare: TabStripMetrics.flare)
                        .fill(Theme.terminalBackground)
                        .padding(.horizontal, -TabStripMetrics.flare)
                } else if hovered {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Theme.itemWash)
                        .padding(.horizontal, 2)
                        .padding(.vertical, 3)
                }
            }
            .overlay(alignment: .trailing) {
                // A thin divider between two resting tabs, as Chrome and Safari draw it.
                if !selected, !nextSelected, !hovered, index + 1 < tabs.count {
                    Rectangle().fill(Theme.hairline).frame(width: 1, height: 14)
                }
            }
            .overlay {
                TabMouseHost(
                    onClick: { model.selectStripTab(tab) },
                    onDoubleClick: { model.renameStripTab(tab) },
                    onMiddleClick: { model.closeStripTab(tab) },
                    onDrag: { drag = (tab.id, $0) },
                    onDragEnd: { offset in
                        drag = nil
                        let steps = Int((offset / width).rounded())
                        let target = min(max(index + steps, 0), tabs.count - 1)
                        guard target != index else { return }
                        model.moveStripTab(tab, onto: tabs[target], placeAfter: target > index)
                    },
                    menu: menuItems(tab)
                )
            }

            if selected || hovered {
                TabCloseButton { model.closeStripTab(tab) }
                    .padding(.trailing, 7)
            }
        }
        .frame(width: width, height: TabStripMetrics.tabHeight)
        .offset(x: dragging ? drag?.offset ?? 0 : 0)
        .opacity(dragging ? 0.85 : 1)
        .zIndex(dragging ? 2 : (selected ? 1 : 0))
        .onHover { inside in
            if inside { hoveredID = tab.id } else if hoveredID == tab.id { hoveredID = nil }
        }
        .help([tab.title, tab.path].compactMap { $0 }.joined(separator: "\n"))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.selectStripTab(tab) }
    }

    private func menuItems(_ tab: StripTab) -> [(String, () -> Void)] {
        var items: [(String, () -> Void)] = []
        if case .pane = tab.kind {
            items.append((String(localized: "Rename…"), { model.renameStripTab(tab) }))
        }
        items.append((String(localized: "Close Tab"), { model.closeStripTab(tab) }))
        return items
    }
}

/// The tab's leading mark: what needs attention first, otherwise what runs in it.
private struct StripTabIcon: View {
    let tab: StripTab

    var body: some View {
        Group {
            if tab.status == .working {
                SpinnerView(color: AgentGroup.working.color).frame(width: 11, height: 11)
            } else if tab.status == .blocked {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(AgentGroup.needsInput.color)
            } else if let kind = tab.agentKind {
                AgentMark(kind: kind)
                    .overlay(alignment: .topTrailing) {
                        if tab.unread {
                            Circle().fill(AgentGroup.done.color)
                                .frame(width: 6, height: 6)
                                .offset(x: 3, y: -2)
                        }
                    }
            } else {
                Image(systemName: "terminal")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .frame(width: 16, height: 14)
    }
}

private struct TabCloseButton: View {
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(hovered ? Theme.text : Theme.textTertiary)
                .frame(width: 17, height: 17)
                .background(Circle().fill(hovered ? AnyShapeStyle(Theme.itemWashSelected) : AnyShapeStyle(.clear)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .help("Close Tab (⌘W)")
        .accessibilityLabel("Close Tab")
    }
}

/// Rounded top corners, and feet that curve out into the content below.
struct ChromeTabShape: Shape {
    let radius: CGFloat
    let flare: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let left = rect.minX + flare
        let right = rect.maxX - flare
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: left, y: rect.maxY - flare), control: CGPoint(x: left, y: rect.maxY))
        path.addLine(to: CGPoint(x: left, y: rect.minY + radius))
        path.addQuadCurve(to: CGPoint(x: left + radius, y: rect.minY), control: CGPoint(x: left, y: rect.minY))
        path.addLine(to: CGPoint(x: right - radius, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: right, y: rect.minY + radius), control: CGPoint(x: right, y: rect.minY))
        path.addLine(to: CGPoint(x: right, y: rect.maxY - flare))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: right, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Mouse handling for one tab. AppKit rather than gestures: the strip lies in the
/// title bar, where a drag moves the window unless the hit view refuses it.
private struct TabMouseHost: NSViewRepresentable {
    let onClick: () -> Void
    let onDoubleClick: () -> Void
    let onMiddleClick: () -> Void
    let onDrag: (CGFloat) -> Void
    let onDragEnd: (CGFloat) -> Void
    let menu: [(String, () -> Void)]

    func makeNSView(context _: Context) -> HostView { HostView() }
    func updateNSView(_ view: HostView, context _: Context) { view.host = self }

    final class HostView: NSView {
        var host: TabMouseHost?
        private var startX: CGFloat = 0
        private var dragged = false

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            startX = event.locationInWindow.x
            dragged = false
            if event.clickCount == 2 { host?.onDoubleClick() } else { host?.onClick() }
        }

        override func mouseDragged(with event: NSEvent) {
            let offset = event.locationInWindow.x - startX
            guard dragged || abs(offset) > 5 else { return }
            dragged = true
            host?.onDrag(offset)
        }

        override func mouseUp(with event: NSEvent) {
            guard dragged else { return }
            dragged = false
            host?.onDragEnd(event.locationInWindow.x - startX)
        }

        override func otherMouseUp(with event: NSEvent) {
            if event.buttonNumber == 2 { host?.onMiddleClick() }
        }

        override func menu(for _: NSEvent) -> NSMenu? {
            guard let items = host?.menu, !items.isEmpty else { return nil }
            let menu = NSMenu()
            for (index, item) in items.enumerated() {
                let entry = NSMenuItem(title: item.0, action: #selector(pick(_:)), keyEquivalent: "")
                entry.target = self
                entry.tag = index
                menu.addItem(entry)
            }
            return menu
        }

        @objc private func pick(_ sender: NSMenuItem) {
            guard let items = host?.menu, items.indices.contains(sender.tag) else { return }
            items[sender.tag].1()
        }
    }
}

// MARK: - Model

extension AppModel {
    /// The space whose tabs the strip shows: the selected pane's, else the sidebar's.
    var currentSpace: SpaceRef? {
        if selectedShellID == nil, let entry = selectedAttachedEntry {
            return SpaceRef(deviceID: entry.device.id, workspaceID: entry.workspaceID)
        }
        return selectedSpace
            ?? selectedAttachedEntry.map { SpaceRef(deviceID: $0.device.id, workspaceID: $0.workspaceID) }
            ?? visibleSpaces.first?.ref
    }

    var stripTabs: [StripTab] {
        var tabs: [StripTab] = []
        if let space = currentSpace, let device = device(space.deviceID),
           let group = sidebarTree(for: device).first(where: { $0.workspaceID == space.workspaceID }) {
            for tab in group.tabs {
                let refs = ([tab.main.leaf] + tab.main.children.map(\.leaf))
                    .map { PaneRef(deviceID: device.id, paneID: $0.paneID) }
                let entries = refs.compactMap { attachedEntry(for: $0) }
                guard let main = entries.first, let tabID = Self.tabID(of: main) else { continue }
                let agents: [AgentEntry] = entries.compactMap { if case .agent(let agent) = $0 { agent } else { nil } }
                let status: AgentStatus = agents.contains { $0.agent.status == .blocked } ? .blocked
                    : agents.contains { $0.agent.status == .working } ? .working : .idle
                tabs.append(StripTab(
                    kind: .pane(TabRef(deviceID: device.id, tabID: tabID), main: main.ref, panes: refs),
                    title: Self.title(of: main),
                    agentKind: agents.first?.agent.agent,
                    status: status,
                    unread: agents.contains { isUnread($0) },
                    path: workingDirectory(for: main.ref).map { ($0 as NSString).abbreviatingWithTildeInPath }
                ))
            }
        }
        tabs += shellSessions.map {
            StripTab(kind: .shell($0.id), title: $0.title, agentKind: nil, status: .idle, unread: false, path: nil)
        }
        return tabs
    }

    var selectedStripTabID: String? {
        guard !isDetailCovered else { return nil }
        if let shell = selectedShellID { return "shell-\(shell.uuidString)" }
        return selectedTabRef.map { "tab-\($0.deviceID.uuidString)-\($0.tabID)" }
    }

    private static func tabID(of entry: AttachedEntry) -> String? {
        switch entry {
        case .agent(let agent): return agent.agent.tabID
        case .terminal(let terminal): return terminal.tabID
        }
    }

    private static func title(of entry: AttachedEntry) -> String {
        switch entry {
        case .agent(let agent): return agent.title
        case .terminal(let terminal): return terminal.title
        }
    }

    func selectStripTab(_ tab: StripTab) {
        switch tab.kind {
        case .shell(let id):
            selectShell(id)
        case .pane(_, let main, let panes):
            if tab.id == selectedStripTabID { return }
            // Back to the pane last used in a split tab, not always its first one.
            let recent = recentPanes.lazy
                .map { PaneRef(deviceID: $0.deviceID, paneID: $0.paneID) }
                .first { panes.contains($0) }
            selectAgent(recent ?? main, revealInSidebar: false)
        }
    }

    /// Opens a space on the tab last used in it.
    func openSpace(_ ref: SpaceRef) {
        let recent = recentPanes.lazy
            .map { PaneRef(deviceID: $0.deviceID, paneID: $0.paneID) }
            .first { pane in
                pane.deviceID == ref.deviceID
                    && self.attachedEntry(for: pane)?.workspaceID == ref.workspaceID
            }
        guard let recent else {
            selectSpace(ref, revealInSidebar: false)
            return
        }
        selectedSpace = ref
        selectAgent(recent, revealInSidebar: false)
    }

    /// ⌘1 … ⌘8, and ⌘9 for the last tab, as browsers do.
    func selectStripTab(number: Int) {
        let tabs = stripTabs
        guard let tab = number == 9 ? tabs.last : tabs.dropFirst(number - 1).first else { return }
        selectStripTab(tab)
    }

    func selectStripTab(offset: Int) {
        let tabs = stripTabs
        guard tabs.count > 1 else { return }
        let index = tabs.firstIndex { $0.id == selectedStripTabID } ?? 0
        selectStripTab(tabs[(index + offset + tabs.count) % tabs.count])
    }

    func renameStripTab(_ tab: StripTab) {
        guard case .pane(_, let main, _) = tab.kind, let entry = attachedEntry(for: main) else { return }
        switch entry {
        case .agent(let agent): agentToRename = agent
        case .terminal(let terminal): terminalToRename = terminal
        }
    }

    /// Server-owned panes close through the app's own confirmation.
    func closeStripTab(_ tab: StripTab) {
        switch tab.kind {
        case .shell(let id): closeShellSession(id)
        case .pane(_, let main, let panes):
            // In a split tab, one pane at a time: the active one when the tab is showing.
            let target = selectedPane.flatMap { panes.contains($0) ? $0 : nil } ?? main
            if target == selectedPane, selectedShellID == nil, panes.count > 1 {
                requestCloseSelectedPane()
            } else {
                let name = attachedEntry(for: target).map(Self.title(of:)) ?? tab.title
                requestClosePane(target, name: name, selectAfter: target == selectedPane ? neighbour(of: tab) : nil)
            }
        }
    }

    private func neighbour(of tab: StripTab) -> PaneRef? {
        let tabs = stripTabs.filter { if case .pane = $0.kind { true } else { false } }
        guard tabs.count > 1, let index = tabs.firstIndex(where: { $0.id == tab.id }) else { return nil }
        let next = index + 1 < tabs.count ? tabs[index + 1] : tabs[index - 1]
        if case .pane(_, let main, _) = next.kind { return main }
        return nil
    }

    func moveStripTab(_ tab: StripTab, onto target: StripTab, placeAfter: Bool) {
        guard case .pane(let moving, let main, _) = tab.kind,
              case .pane(let onto, _, _) = target.kind,
              moving.deviceID == onto.deviceID,
              let entry = attachedEntry(for: main)
        else { return }
        moveTab(device: entry.device, workspaceID: entry.workspaceID,
                moving: moving.tabID, onto: onto.tabID, placeAfter: placeAfter)
    }
}
