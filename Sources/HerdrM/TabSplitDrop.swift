import AppKit
import HerdrKit
import SwiftUI

// Local addition (not upstream): a tab dragged from the bar over the terminal area drops on
// a side of a pane's card to make a split, as editor tabs do in Xcode; a pane's header
// dragged back onto the bar makes it a tab of its own again.
//
// - While a tab is dragged over a card, the card makes room: the tab's own layout is shown
//   with a preview card (`SplitHover.placeholder`) on that side, half the card, a gap
//   apart, through the split cards' own motion (PaneCards.swift). No terminal is resized
//   while hovering: each is held at its size and clipped by its card. The middle third of
//   a card, or anywhere outside the cards, is no split.
// - On the drop the preview stays where it is until herdr has moved the pane
//   (`AppModel.dropPanes`: `pane.move` beside the card, then `pane.swap` for the left and
//   top, which `pane.move` can't do); then the pane's terminal takes the preview's place,
//   the terminals take their sizes once, and the tab leaves the bar as it closes up.
// - A cancelled drag (Esc, or let go outside a card) springs the cards back, nothing resized.

/// What is being dragged right now. A drop target can't read a drag's payload until the
/// drop, so every `PaneDrag` source says what it carries as it starts.
final class PaneDragSession: ObservableObject {
    static let shared = PaneDragSession()

    struct Current: Equatable {
        let refs: [PaneRef]
        let source: PaneDrag.Source
        /// For a tab: where the pointer held it, from the tab's middle, so a drop back on
        /// the bar puts it under the pointer as the drag image was.
        var grab: CGFloat = 0
    }

    @Published private(set) var current: Current?
    /// Off only for the off-screen films, which drag without a mouse.
    static var watchesMouse = true
    private var watch: Timer?

    func began(_ drag: Current) {
        current = drag
        // SwiftUI's drags say nothing when they end: the drag is over once the button is up.
        watch?.invalidate()
        guard Self.watchesMouse else { return }
        watch = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            if NSEvent.pressedMouseButtons & 1 == 0 { self?.ended() }
        }
        if let watch { RunLoop.main.add(watch, forMode: .common) }
    }

    func ended() {
        watch?.invalidate()
        watch = nil
        if current != nil { current = nil }
    }
}

struct PendingPaneDrop: Equatable {
    let id: UUID
    /// The dragged tab, out of the bar from the drop on.
    let stripTabID: String
}

struct PendingPullOut: Equatable {
    let ref: PaneRef
    /// Where it goes among the bar's tabs.
    let index: Int
    /// The tab herdr made for it, once known.
    var tabID: String?
}

/// A tab held over a pane's card: the tab's layout as it would be, the preview in it.
struct SplitHover: Equatable {
    /// The preview card's id in the arrangement; never a herdr pane id.
    static let placeholder = "goat-drop-preview"

    var target: String
    var zone: PaneDropZone
    var arrangement: PaneArrangement
    var title: String
    var kind: String?
    /// Set at the drop: the preview stays as it is until the model's drop is done.
    var dropID: UUID?

    static func arrangement(_ base: PaneArrangement, target: String, zone: PaneDropZone) -> PaneArrangement? {
        guard let tree = base.tree ?? base.single.map({ LayoutNode.pane(paneID: $0) }) else { return nil }
        return PaneArrangement(deviceID: base.deviceID, tabID: base.tabID,
                               tree: tree.splitting(target, with: placeholder, zone: zone), single: nil)
    }
}

extension PaneArrangement {
    var hasDropPreview: Bool { paneIDs.contains(SplitHover.placeholder) }
}

/// The drop over the terminal area, kept by `DetailView`. Its `hover` is the view's own
/// state (never `AppModel`'s); the cards' motion follows it.
@MainActor
final class SplitDropController: ObservableObject {
    /// The window's, for the off-screen films, which drive it without a mouse.
    static weak var current: SplitDropController?

    @Published var hover: SplitHover?
    /// The preview's mark and name, kept after the hover so a preview going away keeps them.
    private(set) var label: (title: String, kind: String?) = ("", nil)
    weak var model: AppModel?
    var size: CGSize = .zero

    init() { Self.current = self }

    /// The tab being dragged, when it can split the tab on screen: from the bar, of the
    /// same machine, not the tab on screen itself, and no other drop on its way.
    private func dragged(onto base: PaneArrangement) -> (refs: [PaneRef], title: String, kind: String?)? {
        guard let model, model.pendingPaneDrop == nil,
              let drag = PaneDragSession.shared.current, drag.source == .tab,
              let first = drag.refs.first, let device = base.deviceID, base.tabID != nil,
              drag.refs.allSatisfy({ $0.deviceID == device && !base.paneIDs.contains($0.paneID) }),
              let entry = model.attachedEntry(for: first)
        else { return nil }
        let kind: String? = if case .agent(let agent) = entry { agent.agent.agent } else { nil }
        return (drag.refs, model.stripTitle(of: entry), kind)
    }

    func accepts() -> Bool {
        guard let model else { return false }
        return dragged(onto: model.paneArrangement) != nil
    }

    /// The pointer moved over the area: the card under it and the side it is nearest to.
    func hover(at point: CGPoint) {
        guard let model, hover?.dropID == nil else { return }
        let base = model.paneArrangement
        guard let drag = dragged(onto: base), size.width > 0 else { return set(nil) }
        let frames = base.frames(in: size)
        // In a gap between cards, still the card it was over.
        let target = frames.first { $0.value.contains(point) }?.key
            ?? hover.flatMap { frames[$0.target] != nil && !frames.values.contains { $0.contains(point) } ? $0.target : nil }
        guard let target, let rect = frames[target] else { return set(nil) }
        let zone = rect.contains(point) ? PaneDropZone.at(point, in: rect) : hover?.zone
        // Room for two cards on that side, or no split.
        guard let zone,
              zone.direction == .right ? rect.width >= 2 * ui(150) : rect.height >= 2 * ui(110),
              let arrangement = SplitHover.arrangement(base, target: target, zone: zone)
        else { return set(nil) }
        if hover == nil { model.keepAttached(drag.refs) }
        set(SplitHover(target: target, zone: zone, arrangement: arrangement, title: drag.title, kind: drag.kind))
    }

    /// The drag left the area, or was cancelled.
    func exit() {
        if hover?.dropID == nil { set(nil) }
    }

    /// Let go over the area. True: the drop is the area's (even in the middle, where it
    /// does nothing), so the drag image doesn't fly back.
    @discardableResult
    func drop(at point: CGPoint) -> Bool {
        hover(at: point)
        guard let model, var hover, hover.dropID == nil, let base = Optional(model.paneArrangement),
              let device = base.deviceID, let drag = dragged(onto: base),
              let id = model.dropPanes(drag.refs, onto: PaneRef(deviceID: device, paneID: hover.target), zone: hover.zone)
        else { set(nil); return true }
        hover.dropID = id
        self.hover = hover
        return true
    }

    /// The model's drop is done (or failed): the cards go to herdr's layout.
    func release() {
        if hover?.dropID != nil { hover = nil }
    }

    private func set(_ next: SplitHover?) {
        if let next { label = (next.title, next.kind) }
        if hover != next { hover = next }
    }
}

/// SwiftUI's side of the drop: the area's overlay while a tab is dragged.
struct SplitDropDelegate: DropDelegate {
    let controller: SplitDropController

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [PaneDrag.type]) && controller.accepts()
    }

    func dropEntered(info: DropInfo) { controller.hover(at: info.location) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        controller.hover(at: info.location)
        return DropProposal(operation: .move)
    }

    func dropExited(info _: DropInfo) { controller.exit() }

    func performDrop(info: DropInfo) -> Bool { controller.drop(at: info.location) }
}

/// The card a dropped tab will become, where it will be: the floating card's shape, edge
/// and shadow, see-through, with the tab's mark and name in the middle.
struct SplitDropPreview: View {
    let title: String
    let kind: String?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        ZStack {
            shape.fill(Theme.floatingCard.opacity(0.55))
            shape.fill(Theme.accent.opacity(0.10))
            HStack(spacing: ui(8)) {
                ProgramMark(kind: kind).frame(width: ui(15), height: ui(14))
                Text(title)
                    .font(.system(size: ui(13), weight: .medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
            }
            .padding(.horizontal, ui(14))
            .frame(height: Aster.barHeight)
            .background(Capsule(style: .continuous).fill(Theme.barPill)
                .overlay(Capsule(style: .continuous).strokeBorder(Theme.barPillEdge, lineWidth: 1)))
            .fixedSize()
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.accent.opacity(0.45), lineWidth: ui(1)))
        .background(shape.fill(Color.clear).shadow(color: Theme.cardShadow, radius: Theme.cardShadowRadius, y: Theme.cardShadowY))
        .accessibilityHidden(true)
    }
}

// MARK: - Model

extension AppModel {
    /// What the bar calls a pane's tab.
    func stripTitle(of entry: AttachedEntry) -> String {
        switch entry {
        case .agent(let agent): return agent.title
        case .terminal(let terminal): return terminal.title
        }
    }

    /// Panes about to be shown get their terminal view now, hidden, so a drop shows a
    /// terminal already attached (no attach starting in front of the user).
    func keepAttached(_ refs: [PaneRef]) {
        let missing = refs.compactMap { attachedEntry(for: $0) }.filter { entry in !attachSessions.contains { $0.id == entry.id } }
        if !missing.isEmpty { attachSessions += missing }
    }

    /// Moves a tab's panes beside `target` (a pane of the tab on screen), on `zone`'s side:
    /// the first takes half the target's card, the others join it. herdr's `pane.move`
    /// splits only right or down, so the left and top are a move and a `pane.swap`. The
    /// tab leaves the bar at once; the first pane gets the keyboard once it is there.
    /// Returns the drop's id, which `pendingPaneDrop` keeps until it is done.
    func dropPanes(_ refs: [PaneRef], onto target: PaneRef, zone: PaneDropZone) -> UUID? {
        guard let device = device(target.deviceID), let tabID = selectedTabRef?.tabID, visiblePaneRefs.contains(target) || selectedPane == target,
              let first = refs.first, let stripTab = stripTabs.first(where: {
                  if case .pane(_, _, let panes) = $0.kind { return panes.contains(first) || $0.isMain(first) }
                  return false
              })
        else { return nil }
        let id = UUID()
        if case .pane(let dropped, _, _) = stripTab.kind,
           let label = session(device.id).tabs.first(where: { $0.tabID == dropped.tabID })?.customLabel {
            droppedTabLabels[first] = label
        }
        pendingPaneDrop = PendingPaneDrop(id: id, stripTabID: stripTab.id)
        let tab = TabRef(deviceID: device.id, tabID: tabID)
        Task {
            var moved: [String] = []
            do {
                var beside = target.paneID
                for (index, ref) in refs.enumerated() {
                    // The first on the zone's side; the others beside it, along the same axis.
                    let outcome = try await service(for: device).movePane(
                        paneID: ref.paneID, to: .split(tabID: tabID, beside: beside, direction: zone.moveDirection), focus: false
                    )
                    if index == 0, zone.leading {
                        try await service(for: device).swapPanes(source: outcome.paneID, target: target.paneID)
                    }
                    beside = outcome.paneID
                    moved.append(outcome.paneID)
                }
            } catch {
                actionError = actionErrorMessage(error, device: device)
            }
            await refresh(device.id)
            await fetchTabLayout(tab)
            if let first = moved.first {
                // A refresh already under way can answer with the tab as it was: the pane
                // shows a moment later, and gets the keyboard then (unless the tab changed).
                let ref = PaneRef(deviceID: device.id, paneID: first)
                for _ in 0..<10 where !visiblePaneRefs.contains(ref) && selectedTabRef?.tabID == tabID {
                    try? await Task.sleep(for: .milliseconds(100))
                    if !visiblePaneRefs.contains(ref) { await refresh(device.id); await fetchTabLayout(tab) }
                }
                focusVisiblePane(ref)
            }
            if pendingPaneDrop?.id == id { pendingPaneDrop = nil }
        }
        return id
    }

    /// A pane dragged out of a split onto the bar: a tab of its own at `index` among the
    /// space's tabs. The split folds from the drop (as a close does) and the bar holds the
    /// new tab's slot until herdr has made it. The keyboard stays in the tab on screen.
    func pullPaneOut(_ ref: PaneRef, at index: Int) {
        guard let device = device(ref.deviceID), let entry = attachedEntry(for: ref),
              let layout = visibleTabLayout, layout.root.paneIDs.contains(ref.paneID), layout.root.paneCount > 1
        else { return }
        let workspaceID = entry.workspaceID
        if selectedPane == ref, let other = layout.root.paneIDs.first(where: { $0 != ref.paneID }) {
            focusVisiblePane(PaneRef(deviceID: device.id, paneID: other))
        }
        pendingPullOut = PendingPullOut(ref: ref, index: index)
        closingPanes.insert(ref)
        let label = droppedTabLabels[ref]
        Task {
            defer { closingPanes.remove(ref) }
            do {
                let outcome = try await service(for: device).movePane(
                    paneID: ref.paneID, to: .newTab(workspaceID: workspaceID, label: label), focus: false
                )
                droppedTabLabels[ref] = nil
                pendingPullOut?.tabID = outcome.tabID
                await refresh(device.id)
                // In the same turn as the refresh, so the bar never draws it at the end first.
                let tabs = stripTabs.compactMap { tab -> String? in
                    if case .pane(let ref, _, _) = tab.kind, ref.tabID != outcome.tabID { return ref.tabID }
                    return nil
                }
                if index < tabs.count {
                    moveTab(device: device, workspaceID: workspaceID, moving: outcome.tabID, onto: tabs[index], placeAfter: false)
                }
            } catch {
                actionError = actionErrorMessage(error, device: device)
                await refresh(device.id)
            }
            pendingPullOut = nil
        }
    }
}

extension StripTab {
    func isMain(_ ref: PaneRef) -> Bool {
        if case .pane(_, let main, _) = kind { return main == ref }
        return false
    }
}
