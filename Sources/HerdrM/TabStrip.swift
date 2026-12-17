import AppKit
import HerdrKit
import SwiftUI

// Local addition (not upstream): the tabs of the current space, at the top of the card as
// Aster's address bar. One tab alone is a centred pill with its name, folder and state;
// several share the bar in equal widths as Safari's, the selected one
// in the pill. Going from one to several and back slides. One tab per herdr tab, then
// the app-owned standalone shells.

enum TabStripMetrics {
    // Aster's address bar, in the card (AsterChrome.swift).
    static var height: CGFloat { Aster.barHeight }
    static var tabHeight: CGFloat { Aster.barHeight }
    static var minTabWidth: CGFloat { ui(96) }
    /// Room at the trailing end for +; the same is kept at the leading end while there is
    /// one tab, so its pill sits in the middle of the card.
    static var trailingRoom: CGFloat { ui(40) }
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
    @ObservedObject private var drags = PaneDragSession.shared

    var body: some View {
        // The row keeps the pointer and drag state itself, so a mouse move redraws the
        // row alone instead of rebuilding the space's tabs from the model each time.
        TabRow(model: model, tabs: tabs, selectedID: model.selectedStripTabID,
               space: model.currentSpace,
               renaming: { if case .pane(let ref, .tab) = model.renaming { ref } else { nil } }(),
               dragged: drags.current,
               pulled: pulled)
    }

    /// The space's tabs, less one dropped into a split (gone from the drop on) and the tab
    /// herdr is making for a pane pulled out of a split (its slot is `pulled` until then).
    private var tabs: [StripTab] {
        let dropped = model.pendingPaneDrop?.stripTabID
        let pulled = model.pendingPullOut?.ref
        return model.stripTabs.filter { tab in
            guard tab.id != dropped else { return false }
            if let pulled, case .pane(_, let main, let panes) = tab.kind, main == pulled, panes.count <= 1 { return false }
            return true
        }
    }

    /// A pane on its way out of a split into a tab of its own: its slot in the bar.
    private var pulled: PulledTab? {
        guard let pending = model.pendingPullOut, let tab = model.stripTab(pulling: pending.ref) else { return nil }
        return PulledTab(tab: tab, index: pending.index, faint: false,
                         realID: pending.tabID.map { "tab-\(pending.ref.deviceID.uuidString)-\($0)" })
    }
}

/// The slot a pane pulled out of a split takes in the bar, shown before herdr has made its
/// tab. It keeps one identity (`tab.id`) into the real tab (`realID`), so nothing jumps.
private struct PulledTab: Equatable {
    var tab: StripTab
    var index: Int
    /// While it is only hovered over the bar.
    var faint: Bool
    var realID: String?
}

private struct TabDrag: Equatable {
    let id: String
    var offset: CGFloat
}

private struct TabRow: View {
    /// For actions only; what the row shows comes in the values below.
    let model: AppModel
    let tabs: [StripTab]
    let selectedID: String?
    let space: SpaceRef?
    /// The pane whose tab title is being edited in place, if any.
    let renaming: PaneRef?
    /// What is being dragged in the app (`PaneDragSession`), for drops on the bar.
    let dragged: PaneDragSession.Current?
    /// A pane pulled out of a split, until its tab is there.
    let pulled: PulledTab?
    @State private var hoveredID: String?
    @State private var drag: TabDrag?
    /// The tab just dropped, on its way from where the mouse let go to its new slot.
    @State private var settle: TabDrag?
    /// The tab dragged out of the bar (towards a space): faint here until it lands.
    @State private var outID: String?
    /// After a close with the mouse, the tabs keep their width until the pointer leaves
    /// the strip, as in Chrome: the next tab's close button comes to rest under it.
    @State private var frozenWidth: CGFloat?
    /// A tab dragged out of the bar and back over it: its neighbours stand aside under the
    /// pointer, the drag's own picture standing in for it.
    @State private var overBar = false
    /// A pane's header held over the bar: the slot it would open.
    @State private var incoming: PulledTab?
    /// Tabs that began as a pulled pane's slot keep that slot's identity.
    @State private var aliases: [String: String] = [:]

    /// The tabs as drawn: with the slot of a pane coming out of a split.
    private var shownTabs: [StripTab] {
        guard let slot = pulled ?? incoming else { return tabs }
        var shown = tabs
        shown.insert(slot.tab, at: min(slot.index, movableCount))
        return shown
    }

    private func key(_ id: String) -> String {
        if let pulled, pulled.realID == id { return pulled.tab.id }
        return aliases[id] ?? id
    }

    var body: some View {
        GeometryReader { geometry in
            let shown = shownTabs
            let strip = StripGeometry(count: shown.count, width: geometry.size.width, frozen: frozenWidth)
            let single = strip.single
            let width = strip.tabWidth
            let pitch = strip.pitch
            let count = CGFloat(max(1, shown.count))
            let available = strip.available
            let leading = strip.leading
            let edge = ui(4)
            HStack(spacing: 0) {
                Spacer(minLength: 0).frame(width: leading)
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Aster.tabGap) {
                            ForEach(shown.map { StripItem(key: key($0.id), tab: $0) }) { item in
                                let tab = item.tab
                                let slot = (pulled ?? incoming)?.tab.id == tab.id ? (pulled ?? incoming) : nil
                                // Its place among the bar's own tabs, which reorders count in.
                                let index = tabs.firstIndex { $0.id == tab.id } ?? 0
                                tabView(tab, index: index, width: width, pitch: pitch, single: single)
                                    .opacity(slot?.faint == true ? 0.55 : 1)
                                    .animation(Motion.quick, value: slot?.faint)
                                    .allowsHitTesting(slot == nil)
                                    .id(key(tab.id))
                                    .transition(TabSlot.transition)
                            }
                        }
                        .frame(height: TabStripMetrics.height)
                        // Room for the pill's edge and shadow, which the scroll view would cut.
                        .padding(edge)
                        // Another space's tabs are another strip: they replace these in one
                        // go, without the tabs' own fade-out (which ignores the transaction).
                        .id(space)
                    }
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                    .frame(width: min(count * pitch - Aster.tabGap, available) + 2 * edge)
                    .padding(-edge)
                    // A shortcut must land at once, so the strip never scrolls with animation.
                    .onChange(of: selectedID) { _, id in
                        if let id { proxy.scrollTo(key(id)) }
                    }
                }
                .frame(maxWidth: .infinity)
                HStack(spacing: 0) {
                    TitlebarIconButton(systemName: "plus", help: "New Terminal (⌘T)") {
                        model.newTerminalInCurrentSpace()
                    }
                    .accessibilityIdentifier("tabstrip.new")
                    Spacer(minLength: 0)
                }
                .frame(width: TabStripMetrics.trailingRoom, height: TabStripMetrics.height)
            }
            // Another space's tabs replace these at once; only tabs of the same space
            // opening, closing or moving slide, and so does one tab turning into several.
            .transaction(value: space) { $0.animation = nil }
            .animation(Motion.move, value: shown.map { key($0.id) })
            .onHover { inside in
                if !inside, frozenWidth != nil { withAnimation(Motion.move) { frozenWidth = nil } }
            }
            // A tab dragged out and back, or a pane's header out of a split: the bar takes it.
            .overlay {
                if dropSource != nil {
                    let delegate = StripDropDelegate(
                        accepts: { dropSource != nil },
                        update: { stripHover(at: $0, width: geometry.size.width) },
                        exit: { stripExit() },
                        drop: { stripDrop(at: $0, width: geometry.size.width) }
                    )
                    Color.clear
                        .contentShape(Rectangle())
                        .onDrop(of: [PaneDrag.type], delegate: delegate)
                        .onAppear { StripDropDelegate.current = delegate }
                        .onDisappear { StripDropDelegate.current = nil }
                }
            }
        }
        .frame(height: TabStripMetrics.height)
        .onChange(of: pulled?.realID) { _, real in
            if let real, let pulled { aliases[real] = pulled.tab.id }
        }
        .onChange(of: tabs.map(\.id)) { _, ids in
            let live = Set(ids)
            let kept = aliases.filter { live.contains($0.key) || $0.key == pulled?.realID }
            if kept.count != aliases.count { aliases = kept }
        }
        .onChange(of: dragged == nil) { _, ended in
            // However the drag ended, nothing it showed here stays.
            if ended { stripExit() }
        }
    }

    // MARK: Drops on the bar

    private enum DropSource {
        /// A tab of the bar, dragged out and back: it reorders.
        case tab(StripTab, index: Int)
        /// A pane of the split on screen: it becomes a tab of its own.
        case pane(PaneRef)
    }

    private var dropSource: DropSource? {
        guard let dragged, pulled == nil, let first = dragged.refs.first else { return nil }
        switch dragged.source {
        case .tab:
            guard let index = tabs.firstIndex(where: { tab in
                if case .pane(_, let main, let panes) = tab.kind { return main == first || panes.contains(first) }
                return false
            }), index < movableCount else { return nil }
            return .tab(tabs[index], index: index)
        case .pane:
            guard dragged.refs.count == 1, model.visibleTabLayout?.root.paneIDs.contains(first.paneID) == true,
                  model.visiblePaneRefs.contains(first)
            else { return nil }
            return .pane(first)
        case .row, .tile:
            return nil
        }
    }

    private func stripHover(at point: CGPoint, width: CGFloat) {
        switch dropSource {
        case .tab(let tab, let index):
            // As the bar is laid out without the slot of a pulled pane (there is none now).
            let strip = StripGeometry(count: tabs.count, width: width, frozen: frozenWidth)
            let centre = strip.origin + CGFloat(index) * strip.pitch + strip.tabWidth / 2
            let offset = held(point.x - (dragged?.grab ?? 0) - centre, index: index, width: strip.pitch)
            overBar = true
            drag = TabDrag(id: tab.id, offset: offset)
        case .pane(let ref):
            // Measured without the slot, so it doesn't move the place it is measured from.
            let strip = StripGeometry(count: tabs.count, width: width, frozen: frozenWidth)
            let index = min(max(Int(((point.x - strip.origin) / strip.pitch).rounded()), 0), movableCount)
            guard let tab = model.stripTab(pulling: ref) else { return }
            let next = PulledTab(tab: tab, index: index, faint: true)
            if incoming != next { incoming = next }
        case nil:
            break
        }
    }

    private func stripExit() {
        if incoming != nil { incoming = nil }
        guard overBar || drag != nil, let id = drag?.id else { overBar = false; return }
        overBar = false
        // The neighbours go back to their places, then the drag lets go of the tab.
        drag = TabDrag(id: id, offset: 0)
        DispatchQueue.main.asyncAfter(deadline: .now() + InspectorTiling.settle) {
            if drag?.id == id, drag?.offset == 0, !overBar { drag = nil }
        }
    }

    private func stripDrop(at point: CGPoint, width: CGFloat) -> Bool {
        stripHover(at: point, width: width)
        switch dropSource {
        case .tab(let tab, let index):
            let strip = StripGeometry(count: tabs.count, width: width, frozen: frozenWidth)
            overBar = false
            outID = nil
            drop(tab, index: index, offset: drag?.offset ?? 0, width: strip.pitch)
        case .pane(let ref):
            guard let slot = incoming else { return true }
            // The model's slot (`pulled`) takes over this one in the same update.
            model.pullPaneOut(ref, at: slot.index)
            incoming = nil
        case nil:
            break
        }
        return true
    }

    /// Where a dragged tab would land. herdr's tabs come first and only move among
    /// themselves; the app's own shells stay where they are.
    private var movableCount: Int {
        tabs.prefix { if case .pane = $0.kind { true } else { false } }.count
    }

    private func target(from index: Int, offset: CGFloat, width: CGFloat) -> Int {
        guard index < movableCount, width > 0 else { return index }
        return min(max(index + Int((offset / width).rounded()), 0), movableCount - 1)
    }

    /// A click selects the tab and nothing else; on the selected one it gives its terminal
    /// the keyboard back. ⌘K opens from the sidebar's search bar or the shortcut only
    /// (user, 17/12/2026: a click on a tab opened it).
    private func clicked(_ tab: StripTab) {
        guard tab.id == selectedID, case .pane = tab.kind else { return model.selectStripTab(tab) }
        model.focusSelectedTerminal()
    }

    private func doubleClicked(_ tab: StripTab) {
        model.renameStripTab(tab)
    }

    /// How far the neighbours of a dragged tab stand aside: one slot, toward where it came from.
    private func shift(of index: Int, width: CGFloat) -> CGFloat {
        guard let drag, let from = tabs.firstIndex(where: { $0.id == drag.id }), from != index else { return 0 }
        let to = target(from: from, offset: drag.offset, width: width)
        if index > from, index <= to { return -width }
        if index < from, index >= to { return width }
        return 0
    }

    private func tabView(_ tab: StripTab, index: Int, width: CGFloat, pitch: CGFloat, single: Bool) -> some View {
        let selected = tab.id == selectedID
        let hovered = hoveredID == tab.id
        let dragging = drag?.id == tab.id
        let lifted = dragging || settle?.id == tab.id
        let closeShown = hovered && !single
        let shift = shift(of: index, width: pitch)
        let editing: Bool = { if case .pane(_, let main, _) = tab.kind { main == renaming } else { false } }()
        // The folder fits beside the name in the wide pill of one tab.
        let showsFolder = single && width >= ui(300) && tab.path != nil
        let pill = Capsule(style: .continuous)
        return ZStack(alignment: .leading) {
            HStack(spacing: ui(8)) {
                ProgramMark(kind: tab.agentKind)
                    .frame(width: ui(15), height: ui(14))
                    .opacity(selected ? 1 : 0.7)
                if editing {
                    InlineRenameField(name: tab.title, font: .system(size: ui(13))) { model.finishRename($0) }
                        .frame(maxWidth: ui(220))
                } else {
                    Text(tab.title)
                        .font(.system(size: ui(13), weight: selected ? .medium : .regular))
                        .foregroundStyle(selected ? Theme.text : Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        // While a tab's width springs, the title takes its new truncation at
                        // once (interpolated, its letters would scatter for a few frames).
                        .contentTransition(.identity)
                        .layoutPriority(1)
                    if showsFolder, let path = tab.path {
                        Text(path)
                            .font(.system(size: ui(13)))
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.head)
                            .transition(.opacity)
                    }
                }
                StripTabStatus(tab: tab)
            }
            // On hover the close button takes the leading end.
            .padding(.leading, closeShown ? ui(28) : ui(14))
            .padding(.trailing, ui(14))
            .frame(width: width, height: TabStripMetrics.tabHeight)
            .clipped()
            .background {
                ZStack {
                    pill.fill(Theme.itemWash)
                        .opacity(hovered && !selected ? 1 : 0)
                        .hoverFade(hovered)
                    pill.fill(Theme.barPill)
                        .overlay(pill.strokeBorder(Theme.barPillEdge, lineWidth: 1))
                        .opacity(selected || lifted ? 1 : 0)
                        // Selecting is instant, whatever else is moving.
                        .animation(nil, value: selected)
                }
            }
            .overlay {
                // While the title is edited, clicks belong to the field.
                if !editing { TabMouseHost(
                    onClick: { clicked(tab) },
                    onDoubleClick: { doubleClicked(tab) },
                    onMiddleClick: { close(tab, width: width) },
                    onDrag: { offset in
                        if settle?.id == tab.id { settle = nil }
                        drag = TabDrag(id: tab.id, offset: held(offset, index: index, width: pitch))
                    },
                    // The release point too: AppKit can fold the last drag into it.
                    onDragEnd: { offset in drop(tab, index: index, offset: held(offset, index: index, width: pitch), width: pitch) },
                    menu: menuItems(tab),
                    // Out of the bar, the tab is a drag to a space in the sidebar.
                    payload: {
                        guard case .pane(_, let main, let panes) = tab.kind else { return nil }
                        return PaneDrag.payload(panes.isEmpty ? [main] : panes, from: .tab)
                    }(),
                    onDragOut: { out in
                        drag = nil
                        outID = out ? tab.id : nil
                    }
                ) }
            }

            // At the leading end on hover, as Safari's.
            TabCloseButton { close(tab, width: width) }
                .padding(.leading, ui(8))
                .opacity(closeShown ? 1 : 0)
                .allowsHitTesting(closeShown)
                .hoverFade(closeShown)
        }
        .frame(width: width, height: TabStripMetrics.tabHeight)
        .opacity(outID == tab.id ? (overBar && dragging ? 0 : 0.45) : 1)
        .animation(Motion.quick, value: outID)
        .offset(x: shift)
        .animation(drag == nil ? nil : Motion.move, value: shift)
        .offset(x: dragging ? drag?.offset ?? 0 : settle?.id == tab.id ? settle?.offset ?? 0 : 0)
        .zIndex(lifted ? 2 : (selected ? 1 : 0))
        .onHover { inside in
            if inside { hoveredID = tab.id } else if hoveredID == tab.id { hoveredID = nil }
        }
        .help([tab.title, tab.path].compactMap { $0 }.joined(separator: "\n"))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.selectStripTab(tab) }
    }

    /// Reorders at once and keeps the tab where the mouse let go, then lets it settle
    /// into its slot: no jump, and the neighbours are already where they belong.
    /// A dragged tab stays inside the strip: past its ends there is nowhere to drop.
    private func held(_ offset: CGFloat, index: Int, width: CGFloat) -> CGFloat {
        min(max(offset, -CGFloat(index) * width), CGFloat(tabs.count - 1 - index) * width)
    }

    private func drop(_ tab: StripTab, index: Int, offset: CGFloat, width: CGFloat) {
        let to = target(from: index, offset: offset, width: width)
        Motion.instantly {
            if to != index { model.moveStripTab(tab, onto: tabs[to], placeAfter: to > index) }
            settle = TabDrag(id: tab.id, offset: offset - CGFloat(to - index) * width)
            drag = nil
        }
        DispatchQueue.main.async {
            withAnimation(Motion.move, completionCriteria: .logicallyComplete) {
                settle = TabDrag(id: tab.id, offset: 0)
            } completion: {
                if settle?.id == tab.id, settle?.offset == 0 { settle = nil }
            }
        }
    }

    private func close(_ tab: StripTab, width: CGFloat) {
        frozenWidth = width
        model.closeStripTab(tab)
    }

    private func menuItems(_ tab: StripTab) -> [(String, () -> Void)] {
        var items: [(String, () -> Void)] = []
        if case .pane = tab.kind {
            items.append(("Rename", { model.renameStripTab(tab) }))
        }
        items.append(("Close Tab", { model.closeStripTab(tab) }))
        return items
    }
}

/// Where the bar's tabs are, as `TabRow` lays them out: one alone is the centred pill, several
/// share the room in equal widths, centred in it.
private struct StripGeometry {
    let single: Bool
    let leading: CGFloat
    let available: CGFloat
    let tabWidth: CGFloat
    let pitch: CGFloat
    /// The first tab's leading edge.
    let origin: CGFloat

    init(count: Int, width: CGFloat, frozen: CGFloat?) {
        single = count <= 1
        leading = single ? TabStripMetrics.trailingRoom : 0
        available = max(0, width - leading - TabStripMetrics.trailingRoom)
        let n = CGFloat(max(1, count))
        let fitted = single ? min(Aster.pillWidth, available)
            : max(TabStripMetrics.minTabWidth, (available - (n - 1) * Aster.tabGap) / n)
        tabWidth = frozen.map { min($0, fitted) } ?? fitted
        pitch = tabWidth + Aster.tabGap
        let strip = min(n * pitch - Aster.tabGap, available)
        origin = leading + (available - strip) / 2
    }
}

private struct StripItem: Identifiable {
    let key: String
    let tab: StripTab
    var id: String { key }
}

/// SwiftUI's side of a drop on the bar.
struct StripDropDelegate: DropDelegate {
    /// The bar's, while it takes a drag: the off-screen films drive it without a mouse.
    @MainActor static var current: StripDropDelegate?

    let accepts: () -> Bool
    let update: (CGPoint) -> Void
    let exit: () -> Void
    let drop: (CGPoint) -> Bool

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [PaneDrag.type]) && accepts() }
    func dropEntered(info: DropInfo) { update(info.location) }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        update(info.location)
        return DropProposal(operation: .move)
    }
    func dropExited(info _: DropInfo) { exit() }
    func performDrop(info: DropInfo) -> Bool { drop(info.location) }
}

/// A tab opening or closing: its slot grows from nothing or closes up, and it fades.
/// The tab keeps its own width inside, so its title never squeezes.
private struct TabSlot: ViewModifier {
    let open: Bool

    func body(content: Content) -> some View {
        content.frame(width: open ? nil : 0, alignment: .leading)
    }

    /// A closing tab is gone before its slot has closed, so it never shows over its neighbour.
    static var transition: AnyTransition {
        let slot = AnyTransition.modifier(active: TabSlot(open: false), identity: TabSlot(open: true))
        return .asymmetric(insertion: slot.combined(with: .opacity),
                           removal: slot.combined(with: .opacity.animation(Motion.quick)))
    }
}

/// After the title, as in Herdr: what the tab's agent is doing. Its icon stays.
private struct StripTabStatus: View {
    let tab: StripTab

    var body: some View {
        switch AgentGroup(status: tab.status, unread: tab.unread) {
        case .working:
            WorkingSpinner(color: AgentGroup.working.color).frame(width: ui(12), height: ui(12))
        case .needsInput:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: ui(11.5)))
                .foregroundStyle(AgentGroup.needsInput.color)
        case .done:
            Circle().fill(AgentGroup.done.color).frame(width: ui(7), height: ui(7))
        case .idle:
            EmptyView()
        }
    }
}

/// The small round ✕ shown on hover: tabs at their leading end, agent rows at theirs.
struct TabCloseButton: View {
    var help: LocalizedStringKey = "Close Tab (⌘W)"
    var label: LocalizedStringKey = "Close Tab"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: ui(8.5), weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: ui(17), height: ui(17))
                .contentShape(Circle())
        }
        .buttonStyle(AsterIconButtonStyle(radius: nil))
        .focusEffectDisabled()
        .help(help)
        .accessibilityLabel(Text(label))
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
    /// What a drag out of the bar carries (`PaneDrag`); nil for a tab that can't move.
    var payload: Data?
    /// The drag left the bar (true) or that drag ended (false).
    var onDragOut: (Bool) -> Void = { _ in }

    func makeNSView(context _: Context) -> HostView { HostView() }
    func updateNSView(_ view: HostView, context _: Context) { view.host = self }

    final class HostView: NSView, NSDraggingSource {
        var host: TabMouseHost?
        private var startX: CGFloat = 0
        private var startY: CGFloat = 0
        private var dragged = false
        private var draggedOut = false

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            startX = event.locationInWindow.x
            startY = event.locationInWindow.y
            dragged = false
            draggedOut = false
            // A click selects on release, not on press: a tab pulled down out of the bar to
            // split the one on screen must not replace it first.
            if event.clickCount == 2 { host?.onDoubleClick() }
        }

        override func mouseDragged(with event: NSEvent) {
            guard !draggedOut else { return }
            // Down out of the bar: the tab leaves the reorder and goes where it's dropped.
            if startY - event.locationInWindow.y > ui(26), let payload = host?.payload {
                beginDragOut(event, payload: payload)
                return
            }
            let offset = event.locationInWindow.x - startX
            guard dragged || abs(offset) > 5 else { return }
            dragged = true
            host?.onDrag(offset)
        }

        private func beginDragOut(_ event: NSEvent, payload: Data) {
            draggedOut = true
            dragged = false
            host?.onDragOut(true)
            if let (refs, source) = PaneDrag.decode(payload) {
                PaneDragSession.shared.began(.init(refs: refs, source: source,
                                                   grab: startX - convert(bounds, to: nil).midX))
            }
            let item = NSPasteboardItem()
            item.setData(payload, forType: PaneDrag.pasteboardType)
            let dragging = NSDraggingItem(pasteboardWriter: item)
            dragging.setDraggingFrame(bounds, contents: snapshot())
            beginDraggingSession(with: [dragging], event: event, source: self)
        }

        /// The tab as drawn, for the image under the pointer.
        private func snapshot() -> NSImage {
            let image = NSImage(size: bounds.size)
            guard let root = window?.contentView?.superview ?? window?.contentView else { return image }
            let rect = convert(bounds, to: root)
            guard let rep = root.bitmapImageRepForCachingDisplay(in: rect) else { return image }
            root.cacheDisplay(in: rect, to: rep)
            image.addRepresentation(rep)
            return image
        }

        func draggingSession(_: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .withinApplication ? .move : []
        }

        func draggingSession(_: NSDraggingSession, endedAt _: NSPoint, operation _: NSDragOperation) {
            draggedOut = false
            host?.onDragOut(false)
            PaneDragSession.shared.ended()
        }

        override func mouseUp(with event: NSEvent) {
            guard dragged else {
                if !draggedOut, event.clickCount < 2 { host?.onClick() }
                return
            }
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

    /// The title the pane's own tab will have: the label it had before it was dropped into
    /// the split, or none, as the split's label stays with the split.
    private func pulledTitle(of entry: AttachedEntry) -> String {
        let label = droppedTabLabels[entry.ref]
        switch entry {
        case .agent(let agent): return agent.agent.title(tabLabel: label)
        case .terminal(let terminal):
            return label ?? TerminalEntry(device: terminal.device, pane: terminal.pane, tab: nil, terminalID: terminal.terminalID).title
        }
    }

    /// The tab a pane of a split will be once pulled out of it, for the bar to hold its slot.
    func stripTab(pulling ref: PaneRef) -> StripTab? {
        guard let entry = attachedEntry(for: ref) else { return nil }
        let agent: AgentEntry? = if case .agent(let agent) = entry { agent } else { nil }
        return StripTab(
            kind: .pane(TabRef(deviceID: ref.deviceID, tabID: "pull-\(ref.paneID)"), main: ref, panes: [ref]),
            title: pulledTitle(of: entry),
            agentKind: agent?.agent.agent,
            status: agent?.agent.status ?? .idle,
            unread: agent.map { isUnread($0) } ?? false,
            path: workingDirectory(for: ref).map { ($0 as NSString).abbreviatingWithTildeInPath }
        )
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
            selectAgent(recent ?? main)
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
            selectSpace(ref)
            return
        }
        selectedSpace = ref
        selectAgent(recent)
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
        _ = entry
        beginRename(main, in: .tab)
    }

    func closeStripTab(_ tab: StripTab) {
        switch tab.kind {
        case .shell(let id): closeShellSession(id)
        case .pane(_, let main, let panes):
            // In a split tab, one pane at a time: the active one when the tab is showing.
            let target = selectedPane.flatMap { panes.contains($0) ? $0 : nil } ?? main
            if target == selectedPane, selectedShellID == nil, panes.count > 1 {
                closeSelectedPane()
            } else {
                closePane(target, selectAfter: target == selectedPane ? neighbour(of: tab) : nil)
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
