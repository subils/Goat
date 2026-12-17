import AppKit
import HerdrKit
import SwiftUI
import UniformTypeIdentifiers

// Local addition (not upstream): the two tiles at the top of the sidebar, as Aster's two
// favourites. Each holds an agent the user pinned; a click opens it. An agent row dragged
// onto a tile pins it there; a tile dragged anywhere else in the window unpins it (Pin and
// Unpin are in the context menus too).

/// The pinned agents, oldest first, at most two. Kept in the defaults as
/// "<device UUID>|<pane id>", so they survive a relaunch while herdr keeps the pane.
enum PinnedAgents {
    static let defaultsKey = "sidebar.pinnedAgents"
    static let limit = 2

    static func decode(_ stored: String) -> [PaneRef] {
        stored.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "|", maxSplits: 1)
            guard parts.count == 2, let id = UUID(uuidString: String(parts[0])) else { return nil }
            return PaneRef(deviceID: id, paneID: String(parts[1]))
        }
    }

    static func encode(_ refs: [PaneRef]) -> String {
        refs.map { "\($0.deviceID.uuidString)|\($0.paneID)" }.joined(separator: "\n")
    }

    static func refs(in store: UserDefaults = .standard) -> [PaneRef] {
        decode(store.string(forKey: defaultsKey) ?? "")
    }

    static func isPinned(_ ref: PaneRef, in store: UserDefaults = .standard) -> Bool { refs(in: store).contains(ref) }

    /// Pins an agent. With both tiles taken, it replaces the one pinned longest ago.
    /// Pins whose agent is gone are dropped first, so they never hold a tile.
    static func pin(_ ref: PaneRef, among live: Set<PaneRef>, in store: UserDefaults = .standard) {
        var list = refs(in: store).filter { live.contains($0) && $0 != ref }
        list.append(ref)
        if list.count > limit { list.removeFirst(list.count - limit) }
        store.set(encode(list), forKey: defaultsKey)
    }

    /// A pinned agent moved to another space keeps its tile under its new pane id.
    static func rename(_ old: PaneRef, to new: PaneRef, in store: UserDefaults = .standard) {
        let list = refs(in: store)
        guard list.contains(old) else { return }
        store.set(encode(list.map { $0 == old ? new : $0 }), forKey: defaultsKey)
    }

    /// Puts an agent in one tile: a pinned one moving to the other tile swaps with it, a new
    /// one takes the tile's place (or the first free one).
    static func place(_ ref: PaneRef, at slot: Int, among live: Set<PaneRef>, in store: UserDefaults = .standard) {
        var list = refs(in: store).filter { live.contains($0) || $0 == ref }
        if let from = list.firstIndex(of: ref) {
            if slot < list.count { list.swapAt(from, slot) }
        } else if slot < list.count {
            list[slot] = ref
        } else {
            list.append(ref)
        }
        if list.count > limit { list.removeFirst(list.count - limit) }
        store.set(encode(list), forKey: defaultsKey)
    }

    static func unpin(_ ref: PaneRef, in store: UserDefaults = .standard) {
        store.set(encode(refs(in: store).filter { $0 != ref }), forKey: defaultsKey)
    }
}

extension AppModel {
    /// Every agent's ref on every device, for pruning pins whose agent has closed.
    var liveAgentRefs: Set<PaneRef> {
        Set(devices.flatMap { device in session(device.id).agents.map { PaneRef(deviceID: device.id, paneID: $0.paneID) } })
    }

    func togglePin(_ ref: PaneRef) {
        if PinnedAgents.isPinned(ref) { PinnedAgents.unpin(ref) } else { PinnedAgents.pin(ref, among: liveAgentRefs) }
    }
}

/// Dragging agents, tabs and panes: onto a tile to pin, onto a space to move there, a tile
/// out of the tiles to unpin. The payload is an app-only type (declared in project.yml),
/// so terminals and other apps take nothing.
enum PaneDrag {
    static let type = UTType(exportedAs: "com.gsubils.goat.pane")
    static let pasteboardType = NSPasteboard.PasteboardType(type.identifier)

    enum Source: String { case row, tile, tab, pane }

    static func payload(_ refs: [PaneRef], from source: Source) -> Data {
        Data((source.rawValue + "|" + PinnedAgents.encode(refs)).utf8)
    }

    static func provider(_ refs: [PaneRef], from source: Source) -> NSItemProvider {
        NSItemProvider(item: payload(refs, from: source) as NSData, typeIdentifier: type.identifier)
    }

    /// Reads a drop; `done` runs on the main thread with the panes and where they came from.
    static func load(_ providers: [NSItemProvider], _ done: @escaping @MainActor ([PaneRef], Source) -> Void) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(type.identifier) })
        else { return false }
        provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
            guard let data, let text = String(data: data, encoding: .utf8) else { return }
            let parts = text.split(separator: "|", maxSplits: 1)
            guard parts.count == 2, let source = Source(rawValue: String(parts[0])) else { return }
            let refs = PinnedAgents.decode(String(parts[1]))
            guard !refs.isEmpty else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { done(refs, source) } }
        }
        return true
    }
}

extension View {
    /// Where a tile dropped outside the tiles unpins its agent: the whole window.
    func unpinsDroppedTiles() -> some View {
        onDrop(of: [PaneDrag.type], isTargeted: nil) { providers in
            PaneDrag.load(providers) { refs, source in
                if source == .tile, let ref = refs.first { PinnedAgents.unpin(ref) }
            }
        }
    }
}

/// Two tiles side by side. A slot with no agent shows a faint pin and says how to fill it.
struct PinnedTiles: View {
    @ObservedObject var model: AppModel
    @AppStorage(PinnedAgents.defaultsKey) private var stored = ""
    @State private var targeted: Int?

    var body: some View {
        let agents = Dictionary(model.allAgentsEverywhere.map { ($0.ref, $0) }, uniquingKeysWith: { a, _ in a })
        let pinned = PinnedAgents.decode(stored).compactMap { agents[$0] }
        HStack(spacing: Aster.tileGap) {
            ForEach(0..<PinnedAgents.limit, id: \.self) { slot in
                Group {
                    if slot < pinned.count {
                        PinnedTile(entry: pinned[slot], model: model)
                    } else {
                        EmptyTile()
                    }
                }
                .overlay {
                    // Where the dragged agent would land.
                    RoundedRectangle(cornerRadius: Aster.tileRadius, style: .continuous)
                        .strokeBorder(Theme.accent, lineWidth: 1.5)
                        .opacity(targeted == slot ? 1 : 0)
                        .animation(Motion.quick, value: targeted)
                        .allowsHitTesting(false)
                }
                .onDrop(of: [PaneDrag.type], isTargeted: Binding(
                    get: { targeted == slot },
                    set: { inside in
                        if inside { targeted = slot } else if targeted == slot { targeted = nil }
                    }
                )) { providers in
                    PaneDrag.load(providers) { refs, _ in
                        // A tab or pane brings its agent; a plain terminal can't be pinned.
                        guard let ref = refs.first(where: model.liveAgentRefs.contains) else { return }
                        withAnimation(Motion.move) { PinnedAgents.place(ref, at: slot, among: model.liveAgentRefs) }
                    }
                }
            }
        }
        .padding(.horizontal, Aster.sideInset)
        .frame(height: Aster.tileHeight)
    }
}

private struct PinnedTile: View {
    let entry: AppModel.AgentEntry
    @ObservedObject var model: AppModel
    @State private var hovered = false

    var body: some View {
        let selected = model.selectedShellID == nil && model.selectedPane == entry.ref
        let group = AgentGroup(status: entry.agent.status, unread: model.isUnread(entry))
        Button { model.selectAgent(entry.ref) } label: {
            VStack(spacing: ui(4)) {
                AgentMark(kind: entry.agent.agent, width: ui(21))
                    .frame(height: ui(16))
                Text(entry.title)
                    .font(.system(size: ui(11), weight: .medium))
                    .foregroundStyle(selected ? Theme.sidebarText : Theme.sidebarLabel)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, ui(8))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                AgentStateMark(group: group)
                    .padding(.top, ui(7))
                    .padding(.trailing, ui(7))
            }
            .background(RoundedRectangle(cornerRadius: Aster.tileRadius, style: .continuous)
                .fill(hovered || selected ? Theme.tileHover : Theme.tile)
                .hoverFade(hovered))
            .contentShape(RoundedRectangle(cornerRadius: Aster.tileRadius, style: .continuous))
        }
        .buttonStyle(TileButtonStyle())
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        // Out of the tiles to unpin, onto the other tile to swap.
        .onDrag { PaneDrag.provider([entry.ref], from: .tile) }
        .help("\(model.spaceName(deviceID: entry.device.id, workspaceID: entry.agent.workspaceID)) · \(entry.title)")
        .accessibilityLabel(Text(verbatim: "Pinned: \(entry.title)"))
        .accessibilityValue(Text(group.title))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            Button("Unpin") { PinnedAgents.unpin(entry.ref) }
            Button("Rename") { model.beginRename(entry.ref, in: .sidebar) }
            Divider()
            Button("Close", role: .destructive) { model.closePane(entry.ref) }
        }
    }
}

private struct EmptyTile: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Aster.tileRadius, style: .continuous)
            .fill(Theme.tile.opacity(0.5))
            .overlay {
                Image(systemName: "pin")
                    .font(.system(size: ui(12)))
                    .foregroundStyle(Theme.sidebarFaint)
            }
            .help("Drag an agent here to pin it")
            .accessibilityLabel("Empty pin. Drag an agent here, or choose Pin in its menu, to keep it here.")
    }
}

/// What an agent is doing, as the rows, tabs and tiles mark it.
struct AgentStateMark: View {
    let group: AgentGroup

    var body: some View {
        switch group {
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

extension AppModel {
    /// Every agent on every device, whatever the device filter: a pin stays reachable.
    var allAgentsEverywhere: [AgentEntry] {
        devices.flatMap { device in session(device.id).agents.map { agentEntry(device: device, agent: $0) } }
    }
}

/// A tile darkens a little while pressed, at once, and lets go with `quick`.
private struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.overlay {
            RoundedRectangle(cornerRadius: Aster.tileRadius, style: .continuous)
                .fill(Theme.rowPress)
                .opacity(configuration.isPressed ? 1 : 0)
                .hoverFade(configuration.isPressed)
                .allowsHitTesting(false)
        }
    }
}
