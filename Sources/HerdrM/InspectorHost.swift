import AppKit
import HerdrKit
import SwiftUI

// Local addition (not upstream): beside a Claude session every pane is a floating card,
// Aster's one card (`floatingCard()`): the terminal, Tasks and Agents, `Theme.cardGap`
// apart on the window's material. They tile the
// window (HerdrKit's `TileLayout`): no gaps, a card alone in a column is as tall as it.
// Any card moves by its title bar onto another card's side, or into its place; the gaps
// between cards are handles that resize them.
//
// The terminal is the same view throughout and never resizes on every frame: while
// cards spring around, it keeps the smaller of where it was and where it goes, and takes
// its final size once at the end. ⌥⌘I or the titlebar button gives the plain Claude Code
// view, the terminal alone, and back to how it was.

struct InspectorHost<Content: View>: View {
    @ObservedObject var model: AppModel
    @ObservedObject var inspector: InspectorModel
    @ObservedObject private var usage = ClaudeUsageWatcher.shared
    var terminalCard = true
    @ViewBuilder let content: Content
    @AppStorage(InspectorDefaults.visibleKey) private var visible = true

    private var session: String? { model.inspectableClaudeSession }
    private var shown: Bool { visible && session != nil }

    var body: some View {
        InspectorFloatingLayout(
            terminal: content,
            floating: shown,
            terminalCard: terminalCard,
            resetKey: inspector.sessionID,
            snapshot: inspector.snapshot,
            work: inspector.work,
            usage: usage.usage,
            layout: inspector.layout,
            request: inspector.layoutRequest,
            openAgentIDs: session.map { session in
                inspector.snapshot.agents.map(\.id).filter { model.subagentPane(session: session, agent: $0) != nil }
            } ?? [],
            actions: InspectorActions(
                setLayout: { inspector.setLayout($0) },
                dismiss: { inspector.dismiss($0) },
                toggleAgent: { id in
                    if let agent = inspector.agent(id) { model.toggleSubagentPane(agent) }
                }
            )
        )
        .onChange(of: shown ? session : nil, initial: true) { _, session in inspector.follow(session) }
    }
}

struct InspectorActions {
    var setLayout: (TileLayout) -> Void = { _ in }
    /// ✕ on a card: hidden in this session until something new turns up.
    var dismiss: (TileCard) -> Void = { _ in }
    /// A subagent opened in Claude Code beside main, or closed when it is open.
    var toggleAgent: (String) -> Void = { _ in }
}

/// A layout asked for from outside the cards (the titlebar's reopen buttons), to be
/// reached the way the cards' own changes are: springing, with the terminal held.
struct InspectorLayoutRequest: Equatable {
    let id = UUID()
    let layout: TileLayout
}

/// Pictures only: one moment of an interaction, held still.
struct InspectorStill {
    var drag: (card: TileCard, pointer: CGPoint)?
    var hoveredHandle: Int?
}

enum InspectorTiling {
    static var gap: CGFloat { Theme.cardGap }
    /// The strip a card is dragged by (never the terminal's, see the card drag).
    static func grabHeight(_ card: TileCard) -> CGFloat {
        InspectorMetrics.headerHeight
    }
    static func minimum(_ card: TileCard) -> CGSize {
        switch card {
        case .terminal: CGSize(width: ui(260), height: ui(140))
        case .usage: CGSize(width: ui(200), height: UsageMetrics.cardHeight)
        case .tasks, .agents: CGSize(width: ui(200), height: InspectorMetrics.headerHeight + ui(56))
        }
    }

    /// Where every card goes: Usage, stacked with other cards, is as tall as its content;
    /// the only card beside the terminal, it is the narrow strip.
    static func geometry(_ layout: TileLayout, in area: CGRect) -> TileGeometry {
        TileGeometry(layout, in: area, gap: gap, header: InspectorMetrics.headerHeight, compact: UsageMetrics.cardHeight,
                     strip: UsageMetrics.stripWidth)
    }
    /// Within this of the window's side, a dragged card docks along all of it.
    static var outerZone: CGFloat { ui(14) }
    /// How long a layout change springs, for taking the terminal's size after it.
    static let settle: Double = 0.42 * Motion.slowMotion
}

/// The arrangement itself, from plain values, so a picture renders it the same way.
struct InspectorFloatingLayout<Terminal: View>: View {
    let terminal: Terminal
    /// False: the terminal alone, edge to edge, as before.
    let floating: Bool
    /// False while herdr's split panes are cards of their own: the terminal's tile then
    /// lends them its place on the window's material instead of a card around them.
    var terminalCard = true
    /// Changes when the cards are for another session: any drag in progress ends.
    var resetKey: String? = nil
    let snapshot: ClaudeSessionSnapshot
    /// What Tasks and Agents list now; nil works it out from `snapshot` alone (pictures).
    var work: RecentSessionWork? = nil
    /// The subscription's use, for the Usage card.
    var usage: ClaudeUsage? = nil
    let layout: TileLayout
    var request: InspectorLayoutRequest? = nil
    /// Subagents open in a pane of their own beside main (SubagentPanes.swift).
    var openAgentIDs: [String] = []
    let actions: InspectorActions
    var still: InspectorStill? = nil

    private struct CardDrag: Equatable {
        let card: TileCard
        var pointer: CGPoint
        /// Where it lands if let go now; nil keeps everything as it is.
        var drop: TileDrop?
        /// Once it has left its own card, everywhere is a place to drop it.
        var left = false
    }

    private struct HandleDrag {
        let handle: TileGeometry.Handle
        let start: TileGeometry
        let layout: TileLayout
    }

    @State private var drag: CardDrag?
    @State private var resize: HandleDrag?
    /// The layout while a handle moves.
    @State private var live: TileLayout?
    /// What was just handed to `setLayout`, shown until it comes back as `layout`, so
    /// letting go never shows the old arrangement for a frame.
    @State private var pending: TileLayout?
    @State private var hoveredHandle: [Int]?
    /// The card just let go of, while its wash fades.
    @State private var landed: TileCard?
    /// The terminal's size while cards move; nil follows its card.
    @State private var heldTerminal: CGSize?
    /// False while the Usage strip is still to slide in, the panel just opened with it
    /// alone: the terminal keeps the whole width and the strip waits past the edge.
    @State private var stripIn = true
    /// While Usage turns into the strip or back: it is drawn over Tasks and Agents, which
    /// fade in or out under it, instead of showing through them.
    @State private var stripMorph = false
    @State private var morphGeneration = 0
    @State private var holdGeneration = 0
    @State private var size: CGSize = .zero
    /// True while a card's or a handle's drag gesture runs. SwiftUI puts these back by
    /// itself when a gesture is cancelled (a window losing focus, the view rebuilt) with
    /// no `onEnded`, which is when the drag's own state is let go here.
    @GestureState private var carrying = false
    @GestureState private var resizing = false

    private static var space: String { "inspector.cards" }
    private var gap: CGFloat { InspectorTiling.gap }

    private var activeDrag: CardDrag? {
        if let drag { return drag }
        guard let still = still?.drag else { return nil }
        let geometry = InspectorTiling.geometry(layout.removing(still.card), in: area(size))
        return CardDrag(card: still.card, pointer: still.pointer,
                        drop: geometry.drop(at: still.pointer, area: area(size), outer: InspectorTiling.outerZone), left: true)
    }

    private var shown: TileLayout {
        if let live { return live }
        if let pending { return pending }
        if let drag = activeDrag, let drop = drag.drop { return layout.moving(drag.card, to: drop) }
        return layout
    }

    var body: some View {
        GeometryReader { proxy in
            let area = area(proxy.size)
            let geometry = floating
                ? InspectorTiling.geometry(shown, in: area)
                : nil
            let frames = geometry.map(entering) ?? [.terminal: CGRect(origin: .zero, size: proxy.size)]
            let strip = geometry?.strip
            let drag = activeDrag
            ZStack(alignment: .topLeading) {
                ForEach(Self.order(frames.keys), id: \.self) { card in
                    let frame = frames[card] ?? .zero
                    cardView(card, frame: frame, strip: strip == card)
                        .frame(width: frame.width, height: frame.height)
                        .overlay { dropMark.opacity(drag?.card == card && drag?.drop != nil || landed == card ? 1 : 0) }
                        .offset(x: frame.minX, y: frame.minY)
                        // The strip comes and goes through its edge of the window; the
                        // other cards fade in and out where they are.
                        .transition(strip == card ? slide(frame, terminal: frames[.terminal])
                                    : .opacity.combined(with: .scale(scale: 0.97)))
                        // A card leaving fades above the terminal growing into its place.
                        // Usage, under the others: coming in, it shows from under Agents as
                        // Agents makes room, instead of fading in over Agents' rows.
                        .zIndex(card == .terminal ? 0 : card == .usage ? (stripMorph ? 1.5 : 0.5) : 1)
                        // The terminal's top is the bar of tabs, which drag themselves (and the window):
                        // it moves when the others move around it, or swap into its place.
                        .simultaneousGesture(cardDrag(card), including: floating && card != .terminal ? .all : .subviews)
                }
                // Always there, so a drag starting or ending inserts nothing among the
                // cards; while a card is carried they just don't take the pointer.
                ForEach(geometry?.handles ?? [], id: \.key) { handle in
                    handleView(handle, geometry: geometry!)
                        .allowsHitTesting(drag == nil)
                }
                if let drag {
                    // Beside the pointer, on whichever side keeps it in the window.
                    let flip = drag.pointer.x > proxy.size.width - InspectorDragLabel.room - ui(16)
                    InspectorDragLabel(card: drag.card, title: title(drag.card))
                        .frame(width: InspectorDragLabel.room, alignment: flip ? .trailing : .leading)
                        .offset(x: flip ? drag.pointer.x - ui(10) - InspectorDragLabel.room : drag.pointer.x + ui(10),
                                y: min(drag.pointer.y + ui(12), proxy.size.height - ui(34)))
                        .animation(nil, value: drag.pointer)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }
            .coordinateSpace(name: Self.space)
            .onChange(of: proxy.size, initial: true) { _, new in size = new }
        }
        .transaction(value: floating) { $0.animation = nil }
        .onChange(of: carrying) { _, active in if !active { DispatchQueue.main.async(execute: dragCancelled) } }
        .onChange(of: resizing) { _, active in if !active { DispatchQueue.main.async(execute: resizeCancelled) } }
        .onChange(of: floating) { _, on in
            letGo()
            enter(on)
        }
        // Shown with the panel already on (launch, a rebuilt view): the strip is just there.
        .onAppear { stripIn = floating }
        .onChange(of: resetKey) { _, _ in letGo() }
        .onDisappear(perform: letGo)
        .onChange(of: layout) { _, _ in pending = nil }
        .onChange(of: request) { _, request in if let request { change(to: request.layout) } }
    }

    /// The terminal first, then the cards: a stable order, so the
    /// terminal's view is never moved in the hierarchy.
    private static func order(_ cards: some Sequence<TileCard>) -> [TileCard] {
        func rank(_ card: TileCard) -> String {
            switch card {
            case .terminal: "0"
            case .tasks: "1"
            case .agents: "2"
            case .usage: "3"
            }
        }
        return cards.sorted { rank($0) < rank($1) }
    }

    /// The frames as drawn: as tiled, except while the strip slides in (`stripIn`).
    private func entering(_ geometry: TileGeometry) -> [TileCard: CGRect] {
        var frames = geometry.frames
        guard !stripIn, let card = geometry.strip, let strip = frames[card], let terminal = frames[.terminal] else { return frames }
        frames[.terminal] = terminal.union(strip)
        frames[card] = strip.offsetBy(dx: outside(strip, terminal: terminal), dy: 0)
        return frames
    }

    /// How far the strip moves to be past its edge of the window, shadow and all.
    private func outside(_ strip: CGRect, terminal: CGRect?) -> CGFloat {
        let distance = strip.width + gap + Aster.cardInset + Theme.cardShadowRadius
        return strip.minX >= (terminal?.minX ?? 0) ? distance : -distance
    }

    private func slide(_ frame: CGRect, terminal: CGRect?) -> AnyTransition {
        .offset(x: outside(frame, terminal: terminal), y: 0)
    }

    /// The panel turned on with the strip alone: it slides in from its edge as the
    /// terminal's card makes room, the terminal resized once, at the start. Anything else
    /// shows at once, as the panel always has.
    private func enter(_ on: Bool) {
        // Off, it waits past the edge, so the frame that turns the panel on already draws
        // it there.
        guard on else { stripIn = false; return }
        guard InspectorTiling.geometry(shown, in: area(size)).strip != nil else {
            stripIn = true
            return
        }
        // A turn later, from a frame that drew the strip past the edge.
        DispatchQueue.main.async {
            guard floating, !stripIn else { return }
            hold(toward: shown)
            withAnimation(Motion.move) { stripIn = true }
            release(after: InspectorTiling.settle)
        }
    }

    /// The whole content area: DetailView already keeps `Theme.cardGap` to the window's
    /// edges, as for Aster's one card.
    private func area(_ size: CGSize) -> CGRect {
        CGRect(origin: .zero, size: size)
    }

    // MARK: Cards

    @ViewBuilder private func cardView(_ card: TileCard, frame: CGRect, strip: Bool) -> some View {
        switch card {
        case .terminal:
            // Held, its size never changes inside an animation, so it never redraws on a
            // frame of one; its card around it moves and resizes freely.
            // Never larger than its card: the window can shrink while a change holds it,
            // and a held terminal taller than the card would lose its last rows under it.
            let size = heldTerminal.map {
                CGSize(width: min($0.width, frame.width), height: min($0.height, frame.height))
            } ?? frame.size
            terminal
                .frame(width: max(0, size.width), height: max(0, size.height), alignment: .topLeading)
                .frame(width: frame.width, height: frame.height, alignment: .topLeading)
                // Aster's one card system: the same card as Tasks and Agents.
                .floatingCard(shown: terminalCard)
        case .usage:
            // Its own height, nothing to scroll; or the strip, with no title at all.
            InspectorUsageCard(usage: usage, strip: strip, size: frame.size, header: header(.usage, closeHidden: true),
                               close: { actions.dismiss(.usage) })
                .clipped()
                .frame(width: frame.width, height: frame.height, alignment: .top)
                .floatingCard()
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("inspector.card.usage")
        case .tasks, .agents:
            let section = InspectorSection(card) ?? .tasks
            VStack(spacing: 0) {
                header(section)
                ScrollView {
                    cardBody(section)
                        // Another session starts with its done rows folded.
                        .id(resetKey)
                        .padding(.horizontal, InspectorMetrics.rowInset)
                        .padding(.bottom, UsageMetrics.bottom)
                }
                .scrollIndicators(.automatic)
            }
            .clipped()
            .frame(width: frame.width, height: frame.height, alignment: .top)
            .floatingCard()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("inspector.card.\(section.rawValue)")
        }
    }

    private func header(_ section: InspectorSection, closeHidden: Bool = false) -> some View {
        let summary: String?
        let color = Theme.textTertiary
        switch section {
        case .tasks: summary = InspectorTasks.summary(snapshot.tasks)
        case .agents:
            summary = InspectorAgents.summary(snapshot.agents)
        case .usage:
            // The figures beside the title, seen only while folded: open, the rows say it.
            summary = InspectorUsage.summary(usage)
        }
        let card = section.card
        return InspectorCardHeader(
            section: section, summary: summary, summaryColor: color,
            summaryVisible: section != .usage || shown.folded.contains(card),
            folded: shown.folded.contains(card),
            fold: shown.canFold(card) ? { change(to: layout.togglingFold(card)) } : nil,
            close: { actions.dismiss(card) },
            closeHidden: closeHidden
        )
        .help(layout.cards.count > 1 ? "Drag onto another card's side, or into its place" : "")
    }

    private var listed: RecentSessionWork {
        if let work { return work }
        var clock = RecentSessionClock()
        clock.observe(snapshot, now: Date())
        return clock.work(snapshot, now: Date())
    }

    @ViewBuilder private func cardBody(_ section: InspectorSection) -> some View {
        switch section {
        case .tasks:
            InspectorTasksBody(list: snapshot.tasks, work: listed.tasks)
        case .agents:
            InspectorAgentsBody(work: listed.agents, openAgentIDs: openAgentIDs, toggle: actions.toggleAgent)
        case .usage:
            EmptyView()
        }
    }

    private func title(_ card: TileCard) -> String {
        switch card {
        case .terminal: String(localized: "Terminal")
        case .tasks: String(localized: "Tasks")
        case .agents: String(localized: "Agents")
        case .usage: String(localized: "Usage")
        }
    }

    /// Over the card being moved, in the place it would land: a soft accent wash.
    private var dropMark: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        return shape.fill(Theme.accent.opacity(0.10))
            .overlay(shape.strokeBorder(Theme.accent.opacity(0.55), lineWidth: 1.5))
            .allowsHitTesting(false)
    }

    // MARK: Changing the layout

    /// Every change made here: the terminal keeps its size while the cards spring, and
    /// takes the new one once they've settled.
    private func change(to next: TileLayout) {
        guard next != layout else { return }
        // The terminal's size first and without animation; then the cards spring.
        hold(toward: next)
        if shown.strip != next.strip { morphing() }
        withAnimation(Motion.move) { pending = next }
        actions.setLayout(next)
        release(after: InspectorTiling.settle)
    }

    /// Usage over the others until the change has settled.
    private func morphing() {
        stripMorph = true
        morphGeneration += 1
        let generation = morphGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + InspectorTiling.settle) {
            if generation == morphGeneration { stripMorph = false }
        }
    }

    private func terminalFrame(_ layout: TileLayout) -> CGSize {
        InspectorTiling.geometry(layout, in: area(size)).frames[.terminal]?.size ?? size
    }

    /// Holds the terminal at no more than it is now, nor than it will be.
    private func hold(toward next: TileLayout) {
        let now = heldTerminal ?? terminalFrame(shown)
        let then = terminalFrame(next)
        heldTerminal = CGSize(width: min(now.width, then.width), height: min(now.height, then.height))
        holdGeneration += 1
    }

    private func release(after delay: Double) {
        let generation = holdGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard generation == holdGeneration, drag == nil, resize == nil else { return }
            heldTerminal = nil
        }
    }

    // MARK: Dragging a card

    private func cardDrag(_ card: TileCard) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.space))
            .updating($carrying) { _, active, _ in active = true }
            .onChanged { moved(card, $0) }
            .onEnded { _ in dropped() }
    }

    /// A carry that ended without `onEnded`: everything as it was.
    private func dragCancelled() {
        guard drag != nil else { return }
        withAnimation(Motion.move) { drag = nil }
        release(after: InspectorTiling.settle)
    }

    private func resizeCancelled() {
        guard resize != nil else { return }
        live = nil
        resize = nil
        heldTerminal = nil
        if hoveredHandle == nil { NSCursor.arrow.set() }
    }

    /// Another session, the panel off, or the cards gone: no drag survives that.
    private func letGo() {
        drag = nil
        resize = nil
        live = nil
        pending = nil
        landed = nil
        heldTerminal = nil
        holdGeneration += 1
    }

    private func moved(_ card: TileCard, _ value: DragGesture.Value) {
        guard floating, layout.cards.count > 1, resize == nil else { return }
        let frames = InspectorTiling.geometry(layout, in: area(size)).frames
        guard let own = frames[card] else { return }
        if drag == nil {
            // Only by the title bar: inside, a drag selects text or scrolls.
            guard value.startLocation.y - own.minY <= InspectorTiling.grabHeight(card) else { return }
            hold(toward: layout)
            withAnimation(Motion.quick) { drag = CardDrag(card: card, pointer: value.location) }
        }
        guard var current = drag, current.card == card else { return }
        current.pointer = value.location
        if !current.left, own.contains(value.location) {
            current.drop = nil
        } else {
            current.left = true
            // Measured against the others without this card, which don't move while it's
            // carried, so the answer doesn't flicker as they make room.
            let others = InspectorTiling.geometry(layout.removing(card), in: area(size))
            var drop = others.drop(at: value.location, area: area(size), outer: InspectorTiling.outerZone)
            if let landing = drop, layout.moving(card, to: landing).root == layout.root { drop = nil }
            if drop != current.drop {
                hold(toward: drop.map { layout.moving(card, to: $0) } ?? layout)
                current.drop = drop
                withAnimation(Motion.move) { drag = current }
                return
            }
        }
        drag = current
    }

    private func dropped() {
        guard let current = drag else { return }
        let next = current.drop.map { layout.moving(current.card, to: $0) } ?? layout
        // What's shown stays exactly as it is, so this happens without animation (an
        // animated hand-over from the carried state rebuilt the cards for a few frames);
        // the wash then fades on its own.
        drag = nil
        if next != layout { pending = next }
        landed = current.drop == nil ? nil : current.card
        if next != layout { actions.setLayout(next) }
        DispatchQueue.main.async { withAnimation(Motion.quick) { landed = nil } }
        release(after: InspectorTiling.settle)
    }

    // MARK: Resizing

    private func handleView(_ handle: TileGeometry.Handle, geometry: TileGeometry) -> some View {
        let thickness = max(gap + ui(4), ui(12))
        let rect = handle.axis == .row
            ? handle.rect.insetBy(dx: (handle.rect.width - thickness) / 2, dy: 0)
            : handle.rect.insetBy(dx: 0, dy: (handle.rect.height - thickness) / 2)
        let key = handle.key
        let active = resize?.handle.key == key || hoveredHandle == key
            || still?.hoveredHandle.map { geometry.handles.indices.contains($0) && geometry.handles[$0].key == key } == true
        return InspectorHandle(axis: handle.axis, active: active)
            .frame(width: rect.width, height: rect.height)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active:
                    hoveredHandle = key
                    (handle.axis == .row ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).set()
                case .ended:
                    if hoveredHandle == key { hoveredHandle = nil }
                    if resize == nil { NSCursor.arrow.set() }
                }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.space))
                    .updating($resizing) { _, active, _ in active = true }
                    .onChanged { resized(handle, $0) }
                    .onEnded { _ in resizeEnded() }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { change(to: layout.equalising(handle.path)) })
            .offset(x: rect.minX, y: rect.minY)
            .help("Drag to resize; double-click to make them equal")
            .accessibilityIdentifier("inspector.handle")
    }

    private func resized(_ handle: TileGeometry.Handle, _ value: DragGesture.Value) {
        if resize == nil {
            resize = HandleDrag(
                handle: handle,
                start: InspectorTiling.geometry(layout, in: area(size)),
                layout: layout
            )
            heldTerminal = terminalFrame(layout)
            holdGeneration += 1
        }
        guard let resize else { return }
        let delta = resize.handle.axis == .row ? value.translation.width : value.translation.height
        guard let shares = TileResize.shares(
            for: resize.layout, path: resize.handle.path, index: resize.handle.index, delta: delta, start: resize.start,
            gap: gap, header: InspectorMetrics.headerHeight, compact: UsageMetrics.cardHeight, strip: UsageMetrics.stripWidth,
            card: InspectorTiling.minimum
        ) else { return }
        let next = resize.layout.resizing(resize.handle.path, shares: shares)
        live = next
        // Smaller now, it follows; bigger, it waits for the end, so it never spills out.
        let target = terminalFrame(next)
        if let held = heldTerminal {
            heldTerminal = CGSize(width: min(held.width, target.width), height: min(held.height, target.height))
        }
        (resize.handle.axis == .row ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).set()
    }

    private func resizeEnded() {
        if let live, live != layout {
            pending = live
            actions.setLayout(live)
        }
        live = nil
        resize = nil
        heldTerminal = nil
        if hoveredHandle == nil { NSCursor.arrow.set() }
    }
}

extension TileGeometry.Handle {
    /// Stable while the layout's shape stays: the split and the gap in it.
    var key: [Int] { path + [-1, index] }
}

/// The gap between two cards: empty, until the pointer is on it. Split panes' gaps too.
struct InspectorHandle: View {
    let axis: TileAxis
    let active: Bool

    var body: some View {
        ZStack {
            Color.clear
            Capsule()
                .fill(Theme.textTertiary.opacity(0.55))
                .frame(width: axis == .row ? ui(3) : ui(30), height: axis == .row ? ui(30) : ui(3))
                .opacity(active ? 1 : 0)
                .scaleEffect(active ? 1 : 0.6)
                .animation(Motion.quick, value: active)
        }
    }
}

/// What follows the pointer while a card is carried.
private struct InspectorDragLabel: View {
    /// The most it takes, for keeping it inside the window.
    static var room: CGFloat { ui(220) }
    let card: TileCard
    let title: String

    private var symbol: String {
        switch card {
        case .terminal: "terminal"
        case .tasks: InspectorSection.tasks.symbol
        case .agents: InspectorSection.agents.symbol
        case .usage: InspectorSection.usage.symbol
        }
    }

    var body: some View {
        HStack(spacing: ui(6)) {
            Image(systemName: symbol).font(.system(size: ui(10.5), weight: .medium)).foregroundStyle(Theme.textTertiary)
            Text(verbatim: title.count > 28 ? title.prefix(27) + "…" : title)
                .font(.system(size: ui(12), weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
        }
        .padding(.horizontal, ui(10))
        .frame(height: ui(26))
        .background(Capsule().fill(Theme.floatingCard).shadow(color: Theme.cardShadow, radius: ui(8), y: ui(3)))
        .overlay(Capsule().strokeBorder(Theme.cardEdge, lineWidth: 0.5))
        .fixedSize()
    }
}

/// The titlebar's switch between the cards and the plain Claude Code view, and a button
/// for each closed card that puts it back. Only there for a Claude agent on this Mac.
struct InspectorToggleButton: View {
    @ObservedObject var model: AppModel
    @ObservedObject var inspector: InspectorModel
    @AppStorage(InspectorDefaults.visibleKey) private var visible = true

    var body: some View {
        if model.inspectableClaudeSession != nil {
            HStack(spacing: ui(2)) {
                if visible {
                    // Only a card hidden with ✕ that still has something to show.
                    ForEach(InspectorSection.allCases.filter { inspector.dismissed.contains($0.card) }, id: \.self) { section in
                        TitlebarIconButton(systemName: section.symbol, help: "Show \(Text(section.title))") {
                            inspector.reopen(section.card)
                        }
                        .accessibilityIdentifier("titlebar.reopen.\(section.rawValue)")
                        .transition(.opacity)
                    }
                }
                TitlebarIconButton(
                    systemName: "sidebar.right",
                    help: visible ? "Claude Code view: only the terminal (⌥⌘I)" : "Show tasks and agents (⌥⌘I)"
                ) {
                    visible.toggle()
                    if !visible { model.focusSelectedTerminal() }
                }
                .accessibilityIdentifier("titlebar.inspector")
            }
            .animation(Motion.quick, value: inspector.dismissed)
        }
    }
}
