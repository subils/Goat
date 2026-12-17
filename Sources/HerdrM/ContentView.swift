import AppKit
import HerdrKit
import SwiftUI

struct RootView: View {
    // Owned by AppDelegate so it outlives the window — see AppDelegate in HerdrMApp.swift.
    @ObservedObject var model: AppModel
    // Deliberately not persisted: the app always launches with the sidebar visible.
    @State private var sidebarCollapsed = false
    @AppStorage(SidebarWidth.storageKey) private var sidebarWidth = SidebarWidth.defaultWidth

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            SidebarSplit(collapsed: sidebarCollapsed) { width in
                SidebarView(model: model, collapsed: $sidebarCollapsed, width: width)
            } detail: {
                DetailView(model: model, sidebarCollapsed: $sidebarCollapsed)
            }
            .background(WindowMaterial().ignoresSafeArea())
            .unpinsDroppedTiles()
            // The sidebar button, then Back and Forward (Navigation.swift), beside the traffic
            // lights, as Arc and Dia have them. With the sidebar hidden the three drop onto
            // the tabs' line and lead the bar (which makes room for them), on the sidebar's
            // own spring, so they move as one.
            .overlay(alignment: .topLeading) {
                let spot = sidebarCollapsed ? TitlebarMetrics.buttonHidden : TitlebarMetrics.buttonShown
                HStack(spacing: TitlebarMetrics.buttonGap) {
                    TitlebarIconButton(systemName: "sidebar.left",
                                       help: sidebarCollapsed ? "Show Sidebar (⌘B)" : "Hide Sidebar (⌘B)") {
                        sidebarCollapsed.toggle()
                    }
                    .accessibilityIdentifier("titlebar.sidebar")
                    TitlebarIconButton(systemName: "chevron.left", help: "Back (⌘[)") { model.goBack() }
                        .disabled(!model.canGoBack)
                        .accessibilityIdentifier("titlebar.back")
                    TitlebarIconButton(systemName: "chevron.right", help: "Forward (⌘])") { model.goForward() }
                        .disabled(!model.canGoForward)
                        .accessibilityIdentifier("titlebar.forward")
                }
                .offset(x: spot.x - ui(13), y: spot.y - ui(13))
                .animation(Motion.move, value: sidebarCollapsed)
            }
            // ⌘K floats over the window as Aster's palette: no sheet, nothing dimmed. A click
            // anywhere else closes it (and is swallowed), and so does leaving the app.
            .overlay {
                if model.showSearch {
                    ZStack(alignment: .top) {
                        Color.black.opacity(0.001)
                            .onTapGesture { model.showSearch = false; focusVisibleTerminal() }
                            .accessibilityHidden(true)
                        SearchSheet(model: model)
                            .padding(.top, Aster.paletteTop)
                    }
                    .ignoresSafeArea()
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                        model.showSearch = false
                    }
                }
            }
            .animation(Motion.quick, value: model.showSearch)

        }
        .background(
            Button("") { sidebarCollapsed.toggle() }
                .keyboardShortcut("b", modifiers: .command)
                .hidden()
        )
        .background(
            // ⌘K opens the palette and closes it again, as Esc does.
            Button("") { model.toggleSearch() }
                .keyboardShortcut("k", modifiers: .command)
                .hidden()
        )
        .modifier(WindowScale(sidebarWidth: sidebarWidth))
        .focusedSceneValue(\.appModel, model)
        .focusedSceneValue(\.tabLayoutActive, model.visibleTabLayout != nil)
        .focusedSceneValue(\.spaceCount, model.visibleSpaces.count)
        .focusedSceneValue(\.claudeHistorySelected, model.isClaudeHistorySelected)
        .focusedSceneValue(\.navigation, NavigationAvailability(back: model.canGoBack, forward: model.canGoForward))
        .ignoresSafeArea(.container, edges: .top)
        .onAppear { model.start() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didHideNotification)) { _ in
            model.refreshConversationHistoryVisibility()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didUnhideNotification)) { _ in
            model.refreshConversationHistoryVisibility()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMiniaturizeNotification)) { _ in
            model.refreshConversationHistoryVisibility()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didDeminiaturizeNotification)) { _ in
            model.refreshConversationHistoryVisibility()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            model.refreshConversationHistoryVisibility()
            model.markVisibleAgentRead()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.markVisibleAgentRead()
        }
        .sheet(isPresented: $model.showAddDevice) { AddDeviceSheet(model: model) }
        .sheet(item: $model.deviceToEdit) { device in EditDeviceSheet(model: model, device: device) }
        .sheet(item: $model.sshAuthenticationRequest) { request in
            SSHAuthenticationSheet(model: model, request: request)
        }
        .overlay(alignment: .bottom) { ErrorBanner(model: model) }
    }
}

/// What the interface scale changes in the window itself: its smallest size, the traffic
/// lights' line and the standard controls.
private struct WindowScale: ViewModifier {
    let sidebarWidth: Double

    /// Room for the sidebar at its width and a usable terminal, as far as the screen goes.
    private var minimumSize: CGSize {
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1280, height: 800)
        return CGSize(
            width: min(ui(SidebarWidth.clamp(sidebarWidth) + 480), screen.width),
            height: min(ui(480), screen.height)
        )
    }

    func body(content: Content) -> some View {
        content
            .frame(minWidth: minimumSize.width, minHeight: minimumSize.height)
            // ⌘+ without Shift where + needs it; the menu has ⌘+ itself.
            .background(
                Button("") { InterfaceScale.shared.step(1) }
                    .keyboardShortcut("=", modifiers: .command)
                    .hidden()
            )
            .background(TrafficLightAligner(line: TitlebarMetrics.line, height: Aster.tilesTop))
            .scaledControls()
    }
}



private struct WindowTitlebarInteraction: NSViewRepresentable {
    func makeNSView(context _: Context) -> NSView {
        WindowTitlebarInteractionView()
    }

    func updateNSView(_: NSView, context _: Context) {}
}

private final class WindowTitlebarInteractionView: NSView {
    private static let fillRestoreFrames =
        NSMapTable<NSWindow, NSValue>(keyOptions: .weakMemory, valueOptions: .strongMemory)
    private var rememberFrameWorkItem: DispatchWorkItem?

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        rememberFrameWorkItem?.cancel()
        NotificationCenter.default.removeObserver(self)
        guard let window else { return }
        Self.rememberNonFilledFrame(of: window)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowFrameDidChange(_:)),
            name: NSWindow.didMoveNotification,
            object: window
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowFrameDidChange(_:)),
            name: NSWindow.didResizeNotification,
            object: window
        )
    }

    deinit {
        rememberFrameWorkItem?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func windowFrameDidChange(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        rememberFrameWorkItem?.cancel()
        let item = DispatchWorkItem { [weak window] in
            guard let window else { return }
            Self.rememberNonFilledFrame(of: window)
        }
        rememberFrameWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: item)
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        guard event.clickCount == 2 else {
            window.performDrag(with: event)
            return
        }
        guard !window.styleMask.contains(.fullScreen) else { return }

        let action = UserDefaults.standard
            .string(forKey: "AppleActionOnDoubleClick")?
            .lowercased()
        switch action {
        case "fill":
            Self.toggleFill(window)
        case nil:
            if #available(macOS 15.0, *) {
                Self.toggleFill(window)
            } else {
                Self.fillRestoreFrames.removeObject(forKey: window)
                window.performZoom(nil)
            }
        case "minimize":
            Self.fillRestoreFrames.removeObject(forKey: window)
            window.performMiniaturize(nil)
        case "none":
            break
        default:
            Self.fillRestoreFrames.removeObject(forKey: window)
            window.performZoom(nil)
        }
    }

    private static func toggleFill(_ window: NSWindow) {
        guard let visibleFrame = (window.screen ?? NSScreen.main)?.visibleFrame else {
            return
        }
        if framesApproximatelyEqual(window.frame, visibleFrame) {
            let previous = fillRestoreFrames.object(forKey: window)?.rectValue
                ?? fallbackRestoreFrame(in: visibleFrame)
            fillRestoreFrames.removeObject(forKey: window)
            let restored = constrainedRestoreFrame(previous, for: window)
            window.setFrame(restored, display: true, animate: true)
        } else {
            fillRestoreFrames.setObject(NSValue(rect: window.frame), forKey: window)
            window.setFrame(visibleFrame, display: true, animate: true)
        }
    }

    private static func rememberNonFilledFrame(of window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen),
              let visibleFrame = (window.screen ?? NSScreen.main)?.visibleFrame,
              !framesApproximatelyEqual(window.frame, visibleFrame)
        else { return }
        fillRestoreFrames.setObject(NSValue(rect: window.frame), forKey: window)
    }

    private static func fallbackRestoreFrame(in visibleFrame: NSRect) -> NSRect {
        visibleFrame.insetBy(
            dx: visibleFrame.width * 0.1,
            dy: visibleFrame.height * 0.1
        )
    }

    private static func framesApproximatelyEqual(_ lhs: NSRect, _ rhs: NSRect) -> Bool {
        abs(lhs.minX - rhs.minX) < 1
            && abs(lhs.minY - rhs.minY) < 1
            && abs(lhs.width - rhs.width) < 1
            && abs(lhs.height - rhs.height) < 1
    }

    private static func constrainedRestoreFrame(_ frame: NSRect, for window: NSWindow) -> NSRect {
        let intersectingScreen = NSScreen.screens
            .map { screen in
                let intersection = frame.intersection(screen.visibleFrame)
                let area = intersection.isNull ? 0 : intersection.width * intersection.height
                return (screen, area)
            }
            .max { $0.1 < $1.1 }
        let screen = if let intersectingScreen, intersectingScreen.1 > 0 {
            intersectingScreen.0
        } else {
            window.screen ?? NSScreen.main
        }
        guard let screen else { return frame }
        return window.constrainFrameRect(frame, to: screen)
    }
}

private struct WindowTitlebarInteractionModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(WindowTitlebarInteraction())
    }
}

extension View {
    func windowTitlebarInteraction() -> some View {
        modifier(WindowTitlebarInteractionModifier())
    }
}

struct DetailView: View {
    @ObservedObject var model: AppModel
    @Binding var sidebarCollapsed: Bool
    @Environment(\.sidebarShownCollapsed) private var sidebarShownCollapsed
    @Environment(\.heldDetailWidth) private var heldWidth
    @StateObject private var folders = FolderFollower()
    /// Persisted here (Settings toggles the same key); the model mirrors it because
    /// selection logic there decides which panes stay attached.
    @AppStorage(TerminalDefaults.tabLayoutKey) private var tabLayoutEnabled = true
    /// Local addition: Tasks and Agents beside a Claude session.
    @StateObject private var inspector = InspectorModel(usage: .shared)
    /// Local addition: split panes as cards, and their motion (PaneCards.swift).
    @State private var paneMotion = PaneCardMotion()
    /// Where the cards are going while they move; the only state that carries the animation.
    @State private var paneShown = PaneArrangement()
    @State private var paneAreaSize: CGSize = .zero
    /// Local addition: a tab dragged over the cards to make a split (TabSplitDrop.swift).
    @StateObject private var splitDrop = SplitDropController()
    @ObservedObject private var drags = PaneDragSession.shared

    /// Where the cards go: the model's arrangement, or, while a tab is held over a card
    /// (and until herdr has moved it there), that arrangement with the tab's preview in it.
    private var targetPanes: PaneArrangement {
        splitDrop.hover?.arrangement ?? model.paneArrangement
    }

    /// What the terminal area draws now: the model's arrangement, or the one the cards
    /// are moving to.
    private var shownPanes: PaneArrangement {
        paneMotion.arrangement(target: targetPanes, shown: paneShown)
    }

    var body: some View {
        // Local addition: the bar and the terminal are one tile among the inspector's
        // cards (InspectorHost); herdr's split panes stay inside that tile, as cards of
        // their own when the tile's card gives way (a split on screen, PaneCards.swift).
        InspectorHost(model: model, inspector: inspector, terminalCard: !paneCardsShown) {
            content
        }
        .onAppear { TurnWaitCenter.shared.attach(model) }
        .padding([.top, .trailing, .bottom], Aster.cardInset)
        .padding(.leading, sidebarShownCollapsed ? Aster.cardInset : 0)
    }

    private var content: some View {
        VStack(spacing: 0) {
            titlebar
                .zIndex(1)
            // The selected tab runs into the terminal below it, so no line there.
            // Clipped a little outside, so split panes' cards keep their shadow at the edges.
            // Their gap under the bar is in their frames (PaneArrangement.topInset).
            terminal
                .clipShape(Rectangle().inset(by: -ui(4)))
                .heldWidth(heldWidth)
                .onAppear { model.showsTabLayout = tabLayoutEnabled }
                .onAppear { folders.start(model) }
                .onChange(of: model.visiblePaneRefs) { _, _ in folders.check() }
                .onChange(of: model.selectedShellID) { _, _ in folders.check() }
                .onChange(of: targetPanes) { _, next in arrangementChanged(to: next) }
                .onAppear { splitDrop.model = model }
                // herdr has moved the dropped tab (or couldn't): the cards go to its layout.
                .onChange(of: model.pendingPaneDrop == nil) { _, done in if done { splitDrop.release() } }
                // However a drag ended, no preview stays behind.
                .onChange(of: drags.current == nil) { _, ended in if ended { splitDrop.exit() } }
                .onChange(of: tabLayoutEnabled) { _, enabled in model.showsTabLayout = enabled }
                .onChange(of: model.selectedAttachedEntry?.id) { _, id in
                    if id == nil {
                        // The placeholder tore every kept-alive attach down. Empty the
                        // session list and per-entry state
                        // so a later selection doesn't resurrect them all at once.
                        model.attachSessions = []
                        endedAttach = [:]
                        attachRetry = [:]
                    }
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The card itself (one for the bar and the terminal; split panes are cards of
        // their own) is the inspector's terminal tile: InspectorFloatingLayout.
    }

    // MARK: - Titlebar strip (the tabs, see TabStrip.swift)

    private var titlebar: some View {
        HStack(spacing: ui(6)) {
            TabStrip(model: model)
            // Local addition: the cards' buttons.
            HStack(spacing: ui(2)) {
                InspectorToggleButton(model: model, inspector: inspector)
            }
        }
        .animation(Motion.quick, value: model.selectedEntry?.agent.status)
        // As drawn, so the tabs make room for the lights and the sidebar button while
        // the sidebar slides away.
        .padding(.leading, sidebarShownCollapsed ? TitlebarMetrics.leading : ui(10))
        .padding(.trailing, ui(10))
        .padding(.top, Aster.barTop)
        .frame(height: Aster.barZone, alignment: .top)
        .windowTitlebarInteraction()
    }

    // MARK: - Terminal

    @AppStorage(TerminalDefaults.fontSizeKey) private var terminalFontSize = TerminalDefaults.defaultFontSize
    @AppStorage(TerminalDefaults.optionAsAltKey) private var terminalOptionAsAlt = TerminalOptionAsAlt.off
    @AppStorage(TerminalThemeID.defaultsKey) private var terminalThemeID = TerminalThemeID.default
    @Environment(\.colorScheme) private var colorScheme
    /// Per-entry attach state, keyed by `AttachedEntry.id`. `endedAttach` holds the exit
    /// code of a dead attach (nil code = no status, e.g. killed by a signal); a present
    /// key drives that entry's reconnect overlay. `attachRetry` is a generation the
    /// Reconnect button bumps to rebuild failed terminals. Per-entry so one dead
    /// terminal's overlay never covers another; SSH recovery retries that device's
    /// disconnected attaches together while preserving healthy attaches.
    @State private var endedAttach: [String: Int32?] = [:]
    @State private var attachRetry: [String: Int] = [:]
    @State private var uploadingAttachment = false
    @State private var splitTracker = SplitFocusTracker()

    @ViewBuilder
    private var terminal: some View {
        ZStack {
            attachedTerminal
            // Standalone shells stay in the hierarchy while deselected: unlike a
            // herdr pane, an app-owned shell has no server side to reattach to,
            // so tearing the view down would kill whatever is running in it.
            ForEach(model.shellSessions) { session in
                ShellTerminalView(
                    sessionID: session.id,
                    device: session.device,
                    fontSize: ui(terminalFontSize),
                    dark: colorScheme == .dark,
                    optionAsAlt: terminalOptionAsAlt,
                    themeID: terminalThemeID,
                    isVisible: model.selectedShellID == session.id,
                    onAttachmentError: { model.actionError = $0 },
                    onAttachmentUploadingChanged: { uploadingAttachment = $0 },
                    onExit: { _ in model.closeShellSession(session.id) }
                )
                    .id("shell-\(session.id)")
                    .terminalInsets()
                    // Alone in the card: the bar's pill already names it.
                    .headed(when: false, by: PaneHeader(
                        kind: nil, name: ownShellName(session.device),
                        folder: session.device.isLocal
                            ? AppModel.headerFolder(folders.ownShells[session.id], on: session.device)
                            : session.device.name,
                        onClick: { ShellViewRegistry.focus(session.id) }
                    ))
                    // Solid backdrop inside the opacity compositing group so
                    // glyph AA on Ghostty's non-opaque Metal layer stays crisp
                    // (see attachChild) instead of rendering pale.
                    .background(Theme.terminalBackground)
                    .opacity(model.selectedShellID == session.id ? 1 : 0)
                    .allowsHitTesting(model.selectedShellID == session.id)
            }
        }
        .background(areaBackground)
        .overlay(alignment: .bottomTrailing) {
            // The attach side shows its own; this covers standalone shells.
            if uploadingAttachment, model.selectedShellID != nil { uploadIndicator }
        }
    }

    @ViewBuilder
    private var attachedTerminal: some View {
        if let entry = model.selectedAttachedEntry {
            // One structural position holding every kept-alive attach. Each child
            // keeps a stable identity and is toggled by opacity, so switching the
            // selection never tears a terminal down: its content survives the round trip.
            // Do not key this on the selection; that rebuild-on-switch is exactly what
            // this removes.
            tabLayoutArea(selected: entry)
                // Reserve a column for history so its marks cannot intercept
                // selection at the beginning of a terminal line. Keep padding
                // structural so the retained terminal views keep their identity.
                // Split tabs keep it inside the first pane's card instead (attachChild).
                .padding(.leading, model.isClaudeHistorySelected && shownPanes.tree == nil
                    ? ConversationHistoryOverlay.reservedWidth : 0)
                .overlay {
                    if model.isClaudeHistorySelected {
                        ConversationHistoryOverlay(
                            controller: model.conversationHistory,
                            onClose: {
                                if let selected = model.selectedAttachedEntry { AttachViewRegistry.focus(selected.id) }
                            },
                            onJump: { model.jumpToConversationTurn($0) },
                            canReturnToLive: model.conversationCanReturnToLive,
                            onReturnToLive: { model.returnConversationToLive() }
                        )
                        // Below the pane's header, when panes are cards and it has one.
                        .padding(.top, shownPanes.tree != nil ? PaneArrangement.topInset + PaneHeader.height : 0)
                        .onAppear { model.setConversationHistoryVisible(true) }
                        .onDisappear { model.setConversationHistoryVisible(false) }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(areaBackground)
                .overlay(alignment: .bottomTrailing) {
                    if uploadingAttachment { uploadIndicator }
                }
                .onAppear {
                    splitTracker.isAgentView = { view in
                        AttachViewRegistry.liveViews.contains { $0 === view }
                    }
                    // A click into a neighbouring pane of the shown tab moves the selection
                    // there, so the sidebar row and unread marks follow the keyboard.
                    splitTracker.onAttachViewFocused = { view in
                        guard let id = AttachViewRegistry.id(for: view),
                              let session = model.attachSessions.first(where: { $0.id == id })
                        else { return }
                        model.focusVisiblePane(session.ref)
                    }
                    splitTracker.start()
                }
                .onChange(of: entry.id) { _, newID in
                    uploadingAttachment = false
                    // A re-selected kept-alive view does not self-focus (makeNSView ran once
                    // at creation), so hand it the keyboard explicitly — matching how every
                    // selection used to focus the freshly built terminal.
                    AttachViewRegistry.focus(newID)
                }
        } else {
            VStack(spacing: ui(10)) {
                Image(systemName: "terminal")
                    .font(.system(size: ui(28), weight: .light))
                    .foregroundStyle(Theme.textGhost)
                Text(placeholderText)
                    .font(.system(size: ui(13)))
                    .foregroundStyle(Theme.textTertiary)
                if model.hasReconnectableDevice {
                    Button("Reconnect") {
                        model.reconnectFailedDevices()
                    }
                    .controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.terminalBackground)
        }
    }

    private static let tabLayoutSpace = "tabLayout"

    /// Behind a pane alone, the terminal's colour, as the card around it; nothing behind
    /// split panes, whose gaps and corners show the window's glass. It fades with the card
    /// around (`floatingCard(shown:)`), its bottom corners the card's.
    private var areaBackground: some View {
        UnevenRoundedRectangle(bottomLeadingRadius: Theme.cardRadius, bottomTrailingRadius: Theme.cardRadius,
                               style: .continuous)
            .fill(Theme.terminalBackground)
            .opacity(paneCardsShown ? 0 : 1)
            .animation(Motion.quick, value: paneCardsShown)
    }

    /// Panes are cards of their own: a split is shown, or its last panes are still
    /// folding into one. The card around a pane alone (and the colour behind it) comes
    /// back once the fold has settled, not as it starts, so it never covers the motion.
    private var paneCardsShown: Bool {
        shownPanes.tree != nil || (paneMotion.moving && paneMotion.settled.tree == nil)
    }

    /// Every kept-alive attach in one structural position (see the identity note in
    /// `attachedTerminal`). With a split showing, the tab's panes are cards in the frames
    /// herdr's split tree gives them and the rest hide at full size; without one, the
    /// selected pane fills the area as before. Only frames change here, never identity, so
    /// a pane joining or leaving the tab re-sizes its neighbours without re-attaching them.
    /// A pane joining or leaving springs (PaneCards.swift); a pane closed leaves an empty
    /// card that shrinks away as the others take the room.
    @ViewBuilder
    private func tabLayoutArea(selected entry: AppModel.AttachedEntry) -> some View {
        GeometryReader { proxy in
            let bounds = CGRect(origin: .zero, size: proxy.size)
            let shown = shownPanes
            // A tab held over the cards: no dividers or ratios of the tree it isn't yet.
            let previewing = shown.hasDropPreview
            let overrides = paneMotion.moving || previewing ? [:] : model.visibleSplitOverrides
            let frames = shown.frames(in: proxy.size, overrides: overrides)
            let device = shown.deviceID ?? entry.device.id
            let cards = shown.tree != nil
            // By entry id, not pane: a pane whose kind just changed has a new entry, and
            // the old one must not share its slot while the next snapshot prunes it.
            let visibleIDs = Set(shown.paneIDs.compactMap {
                model.attachedEntry(for: PaneRef(deviceID: device, paneID: $0))?.id
            })
            let attached = Set(model.attachSessions.filter { $0.device.id == device }.map(\.ref.paneID))
            let cardIDs = Set((cards ? Array(frames.keys) : []) + Array(paneMotion.edges.keys)).sorted()
            // Closed: its card empties at once (no last words from the terminal's end).
            let leaving = Set(paneMotion.edges.keys).subtracting(paneMotion.settled.paneIDs)
            ZStack(alignment: .topLeading) {
                // Every card of the arrangement, under its terminal and hidden by it while
                // it has one. Kept by pane id across the motion, so a closed pane's card,
                // its terminal gone with the pane (herdr drops it a moment after the click),
                // goes on shrinking into its edge from where it was, instead of vanishing.
                ForEach(cardIDs, id: \.self) { id in
                    let rect = frames[id] ?? paneMotion.edges[id] ?? .zero
                    Group {
                        if id == SplitHover.placeholder {
                            // The card a tab held over this one will be.
                            SplitDropPreview(title: splitDrop.label.title, kind: splitDrop.label.kind)
                        } else {
                            Theme.terminalBackground
                                .floatingCard()
                                .opacity(attached.contains(id) && !leaving.contains(id) ? 0 : 1)
                        }
                    }
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                        .opacity(shown.paneIDs.contains(id) ? 1 : 0)
                        .allowsHitTesting(false)
                }
                ForEach(model.attachSessions) { session in
                    // Pane ids repeat across devices; only the shown device's tab is laid out.
                    let onDevice = session.device.id == device
                    let id = session.ref.paneID
                    // A pane joining or leaving is at its edge while the arrangement shown
                    // doesn't have it, so it grows out of it or shrinks into it.
                    let edge = onDevice ? paneMotion.edges[id] : nil
                    let rect = onDevice ? frames[id] ?? edge ?? bounds : bounds
                    let visible = visibleIDs.contains(session.id)
                    attachChild(
                        session,
                        isVisible: visible,
                        isSelected: session.id == entry.id,
                        inTabLayout: cards || edge != nil,
                        carded: paneCardsShown || edge != nil,
                        held: onDevice ? paneMotion.held[id] : nil,
                        // The history column beside Claude starts below the header.
                        headerOutset: model.isClaudeHistorySelected && cards && shown.tree?.paneIDs.first == id
                            ? ConversationHistoryOverlay.reservedWidth : 0
                    )
                    .frame(width: rect.width, height: rect.height, alignment: .topLeading)
                    .offset(x: rect.minX, y: rect.minY)
                    .opacity(visible && !(onDevice && leaving.contains(id)) ? 1 : 0)
                    .allowsHitTesting(visible && !paneMotion.moving)
                }
                ForEach(previewing ? [] : shown.dividers(in: proxy.size, overrides: overrides), id: \.path) { divider in
                    PaneDivider(
                        divider: divider,
                        coordinateSpace: Self.tabLayoutSpace,
                        onDrag: { model.updateSplitDrag(path: divider.path, ratio: $0) },
                        onEnd: { model.endSplitDrag(path: divider.path, ratio: $0) }
                    )
                    .allowsHitTesting(!paneMotion.moving)
                    .zIndex(2)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            // While a tab of the bar is dragged, the whole area takes it: on a card's side it
            // splits that card. Only then, so it never stands in a click's way.
            .overlay {
                if drags.current?.source == .tab {
                    Color.clear
                        .contentShape(Rectangle())
                        .onDrop(of: [PaneDrag.type], delegate: SplitDropDelegate(controller: splitDrop))
                }
            }
            .coordinateSpace(name: Self.tabLayoutSpace)
            .onChange(of: proxy.size, initial: true) { _, size in
                paneAreaSize = size
                splitDrop.size = size
            }
        }
    }

    /// The model's arrangement changed. Panes joining or leaving the tab on screen spring
    /// to their places, each terminal held at the smaller of its two sizes until they have
    /// settled; anything else (another tab, a divider, the window) shows at once.
    private func arrangementChanged(to next: PaneArrangement) {
        let from = paneMotion.moving ? paneShown : paneMotion.settled
        let size = paneAreaSize
        let sameTab = from.deviceID == next.deviceID && from.tabID == next.tabID && next.tabID != nil
        // A tab held over a card, going to another side, let go there or taken away.
        let preview = sameTab && from != next && (from.hasDropPreview || next.hasDropPreview)
        guard from.moves(to: next) || (paneMotion.moving && sameTab && from != next) || preview,
              Motion.move != nil, size.width > 0, size.height > 0
        else {
            if paneMotion.moving || paneMotion.settled != next {
                Motion.instantly {
                    var motion = PaneCardMotion(settled: next, generation: paneMotion.generation + 1)
                    // A tab held over the cards resizes no terminal, even without the motion.
                    if next.hasDropPreview { motion.held = Self.keeping(paneMotion.held, from.terminalSizes(in: size)) }
                    paneMotion = motion
                    paneShown = next
                }
            }
            return
        }
        let before = from.terminalSizes(in: size)
        let after = next.terminalSizes(in: size)
        let added = next.paneIDs.subtracting(from.paneIDs)
        let removed = from.paneIDs.subtracting(next.paneIDs)
        // The dropped tab's panes take the preview's place: they are where they go already.
        let handover = from.hasDropPreview && !next.hasDropPreview && !added.isEmpty
        // First, at once: the terminals held, and the panes joining put at their edge
        // (still hidden), while the cards show where they start from.
        Motion.instantly {
            var motion = paneMotion
            motion.settled = next
            let current = motion.moving || from.hasDropPreview ? motion.held : [:]
            if next.hasDropPreview || (from.hasDropPreview && !handover) {
                // While a tab is held over the cards, and as it leaves: no terminal resizes;
                // each keeps the size it has, clipped by its card as the cards make room.
                motion.held = Self.keeping(current, before)
            } else {
                motion.held = PaneCardMotion.held(before: before, after: after, current: current)
            }
            for id in added {
                motion.edges[id] = handover && id != SplitHover.placeholder ? next.frames(in: size)[id] : next.edge(of: id, in: size)
            }
            for id in removed {
                motion.edges[id] = handover && id == SplitHover.placeholder ? from.frames(in: size)[id] : from.edge(of: id, in: size)
            }
            if !motion.moving { paneShown = from }
            motion.moving = true
            motion.generation += 1
            paneMotion = motion
        }
        // Then the cards spring, from a frame that has drawn the joining panes at their
        // edge: an animation runs between two drawn states.
        let generation = paneMotion.generation
        DispatchQueue.main.async {
            guard paneMotion.generation == generation else { return }
            withAnimation(Motion.move) { paneShown = next }
            DispatchQueue.main.asyncAfter(deadline: .now() + InspectorTiling.settle) {
                guard paneMotion.generation == generation else { return }
                // Settled: the terminals take their final size, once; not while a tab is
                // still held over the cards.
                let holding = paneMotion.settled.hasDropPreview ? paneMotion.held : [:]
                Motion.instantly {
                    var motion = paneMotion
                    motion.held = holding
                    motion.edges = [:]
                    paneMotion = motion
                    paneShown = motion.settled
                }
                // Then, outside that, so the card around a pane alone fades in with
                // `quick` (`paneCardsShown`) instead of popping.
                var settled = PaneCardMotion(settled: paneMotion.settled, generation: generation + 1)
                settled.held = holding
                paneMotion = settled
            }
        }
    }

    /// Every terminal at the size it has now: `held` where it is held, else `sizes`.
    private static func keeping(_ held: [String: CGSize], _ sizes: [String: CGSize]) -> [String: CGSize] {
        var kept = held
        for (id, size) in sizes where kept[id] == nil { kept[id] = size }
        kept[SplitHover.placeholder] = nil
        return kept
    }

    /// The app's own shells run the login shell; on another device, whichever it has.
    private func ownShellName(_ device: Device) -> String {
        guard device.isLocal, let shell = ProcessInfo.processInfo.environment["SHELL"], !shell.isEmpty
        else { return String(localized: "Terminal") }
        return (shell as NSString).lastPathComponent
    }

    /// A click into a terminal's input. It selects that pane in place and never
    /// reveals it in the sidebar: the user is looking at the terminal, not the
    /// list. `SidebarHarness` binds its input terminals through this same
    /// function, so the sidebar tests cover this exact wiring.
    static func inputActivation(for ref: PaneRef, in model: AppModel) -> () -> Void {
        { [weak model] in model?.focusVisiblePane(ref) }
    }

    /// One kept-alive attach. Stays in the hierarchy while hidden (opacity 0, no hit
    /// testing) so its content survives; visible panes are interactive. In a tab layout
    /// each pane is a floating card and the ones without the keyboard are veiled.
    /// `headerOutset` is the history column's width beside Claude: outside the pane
    /// (under its header) when it fills the card, inside its card in a tab layout.
    @ViewBuilder
    private func attachChild(
        _ session: AppModel.AttachedEntry,
        isVisible: Bool,
        isSelected: Bool,
        inTabLayout: Bool,
        carded: Bool? = nil,
        held: CGSize? = nil,
        headerOutset: CGFloat
    ) -> some View {
        let attachmentCapabilities: AgentAttachmentCapabilities? = {
            guard case .agent(let agentEntry) = session else { return nil }
            return model.attachmentCapabilities(for: agentEntry)
        }()
        ZStack {
            AttachTerminalView(
                device: session.device,
                target: session.attachTarget,
                sessionID: session.id,
                workingDirectory: model.workingDirectory(for: session.ref),
                serverVersion: model.serverVersion(deviceID: session.device.id),
                attachmentCapabilities: attachmentCapabilities,
                agentKind: { if case .agent(let agentEntry) = session { agentEntry.agent.agentKindRaw } else { nil } }(),
                fontSize: ui(terminalFontSize),
                dark: colorScheme == .dark,
                optionAsAlt: terminalOptionAsAlt,
                themeID: terminalThemeID,
                // A selected shell or a covering detail mode hides the attach side.
                isVisible: isVisible && model.selectedShellID == nil,
                historyService: model.service(for: session.device),
                onAttachmentError: { model.actionError = $0 },
                onAttachmentUploadingChanged: { uploadingAttachment = $0 },
                onExit: { code in endedAttach[session.id] = code },
                onActivate: Self.inputActivation(for: session.ref, in: model)
            )
                // Keyed on the retry generation only — NOT colorScheme. A theme toggle
                // must re-theme live via updateNSView (as the standalone shells do);
                // rebuilding here would tear down every kept-alive terminal at once and
                // throw away the very content this keeps alive.
                .id("attach-\(session.id)-\(attachRetry[session.id] ?? 0)")
                .terminalInsets()
            if isVisible, endedAttach[session.id] != nil {
                attachEndedOverlay(session)
            }
        }
        .padding(.leading, inTabLayout ? headerOutset : 0)
        // While split panes move, the terminal keeps the size it's held at (never resized
        // on a frame of the motion); its card moves and resizes around it.
        // `minWidth: 0` lets a card narrower than its held terminal (one growing out of
        // its edge) stay that narrow and clip it, instead of growing to fit.
        .frame(width: held?.width, height: held?.height, alignment: .topLeading)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        // Split tabs. The header quiets itself.
        .veiled(isVisible && inTabLayout && !isSelected)
        // A header only where panes share the card; one pane alone is named by the bar's pill.
        // Laid out at least as wide as the terminal is held, so a card growing out of
        // its edge brings its header in whole (the card clips it) instead of squeezed.
        .headed(when: inTabLayout, by: Color.clear.frame(height: PaneHeader.height).overlay(alignment: .leading) {
            model.paneHeader(for: session, focused: isSelected)
                .padding(.leading, inTabLayout ? 0 : -headerOutset)
                .frame(minWidth: held?.width, maxWidth: .infinity, alignment: .leading)
        })
        // Ghostty's Metal layer is non-opaque (clear background), and the
        // `.opacity` below forces SwiftUI to composite this child offscreen —
        // where glyph anti-aliasing falls back to a transparent backdrop and
        // renders pale (worst on dense CJK strokes). A solid backdrop inside
        // the compositing group gives the text an opaque background to blend
        // against, matching the pre-keep-alive single-view rendering.
        .background(Theme.terminalBackground)
        // Each pane of a split tab is its own card; the one without the keyboard is veiled.
        // Shown or hidden by the caller (tabLayoutArea), which fades panes in and out.
        // `carded`: still a card while a split folds into this pane alone.
        .floatingCard(shown: carded ?? inTabLayout)
    }

    /// ssh exits 255 for transport failures; everything else is the far end closing
    /// (takeover by another client, the pane going away, herdr stopping).
    private func attachEndedOverlay(_ entry: AppModel.AttachedEntry) -> some View {
        TerminalReconnectOverlay(entry: entry, sessions: model.attachSessions,
                                 endedAttach: $endedAttach, attachRetry: $attachRetry)
    }

    private var uploadIndicator: some View {
        HStack(spacing: ui(6)) {
            ProgressView().controlSize(.small)
            Text("Uploading…")
                .font(.system(size: ui(11), weight: .medium))
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, ui(10))
        .padding(.vertical, ui(6))
        .background(.regularMaterial, in: Capsule())
        .padding(.trailing, ui(20))
        .padding(.bottom, ui(18))
    }

    private var placeholderText: String {
        switch model.connection {
        case .connecting: return String(localized: "Connecting…")
        case .failed(let reason): return reason
        default:
            if model.selectedSpace != nil
                && model.visibleAgents.isEmpty
                && model.visibleTerminals.isEmpty {
                return String(localized: "No agents or terminals in this space yet")
            }
            return String(localized: "Select an agent or terminal, or open one with ⌘T")
        }
    }

}

/// Recovery controls shared by every attached terminal. A network drop is
/// different from a normal exit or a pane taken over by another client.
struct TerminalReconnectOverlay: View {
    let entry: AppModel.AttachedEntry
    let sessions: [AppModel.AttachedEntry]
    @Binding var endedAttach: [String: Int32?]
    @Binding var attachRetry: [String: Int]

    var body: some View {
        let dropped = entry.device.sshTarget != nil && (endedAttach[entry.id] ?? nil) == 255
        return VStack(spacing: ui(10)) {
            Image(systemName: dropped ? "bolt.horizontal.circle" : "rectangle.slash")
                .font(.system(size: ui(28), weight: .light))
                .foregroundStyle(Theme.textGhost)
            Text(dropped ? String(localized: "Connection to \(entry.device.name) dropped") : String(localized: "Terminal session ended"))
                .font(.system(size: ui(13), weight: .medium))
                .foregroundStyle(Theme.text)
            Text(dropped
                ? String(localized: "The SSH connection behind this terminal went away.")
                : String(localized: "Another client took this pane over, or the attach closed."))
                .font(.system(size: ui(11.5)))
                .foregroundStyle(Theme.textTertiary)
            Button(dropped ? String(localized: "Reconnect device terminals") : String(localized: "Reconnect")) {
                let targets = dropped ? sessions.filter {
                    $0.device.id == entry.device.id && (endedAttach[$0.id] ?? nil) == 255
                }.map(\.id) : [entry.id]
                for id in targets {
                    endedAttach[id] = nil
                    attachRetry[id, default: 0] += 1
                }
            }
            .controlSize(.small)
            .keyboardShortcut(.defaultAction)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.terminalBackground.opacity(0.94))
    }
}

/// The gap between two panes' cards in a tab layout: no line, the resize cursor and a grabber on hover,
/// and a drag sets the real herdr split ratio. Reports ratios, not positions, so the model can
/// preview locally and commit with `layout.set_split_ratio` on release.
private struct PaneDivider: View {
    let divider: DividerFrame
    /// Name of the coordinate space `divider.containerRect` is expressed in.
    let coordinateSpace: String
    let onDrag: (Double) -> Void
    let onEnd: (Double) -> Void
    @State private var hovered = false
    @GestureState private var dragging = false

    var body: some View {
        // The gap between two cards is the handle, a little wider than the gap so it is
        // easy to catch, with the right panel's grabber on hover (`InspectorHandle`).
        let rect = divider.rect
        let thickness = max(Theme.cardGap + ui(4), ui(12))
        let frame = divider.direction == .right
            ? rect.insetBy(dx: (rect.width - thickness) / 2, dy: 0)
            : rect.insetBy(dx: 0, dy: (rect.height - thickness) / 2)
        InspectorHandle(axis: divider.direction == .right ? .row : .column, active: hovered || dragging)
            .frame(width: frame.width, height: frame.height)
            .contentShape(Rectangle())
            .gesture(
                // A small threshold so a plain click on the gap does not begin a
                // drag and fire a no-op `set_split_ratio` on release.
                DragGesture(minimumDistance: 2, coordinateSpace: .named(coordinateSpace))
                    .updating($dragging) { _, active, _ in active = true }
                    .onChanged { value in
                        onDrag(divider.ratio(at: value.location))
                    }
                    .onEnded { value in
                        onEnd(divider.ratio(at: value.location))
                    }
            )
            // set() instead of push()/pop(): a divider can
            // vanish under the pointer when the tab's layout changes, and an
            // unbalanced push leaves the resize cursor stuck app-wide.
            .onHover { inside in
                hovered = inside
                if inside {
                    (divider.direction == .right ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).set()
                } else if !dragging {
                    NSCursor.arrow.set()
                }
            }
            .offset(x: frame.minX, y: frame.minY)
            .accessibilityLabel("Resize panes")
    }
}

/// A plain native form: the fields, then Cancel and Add. No header (the user's rule: no
/// modal chrome); it stays a sheet because it has several fields to type into.
struct AddDeviceSheet: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var target = ""

    private var canAdd: Bool {
        !target.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        DeviceForm(name: $name, target: $target,
                   confirm: "Add Device", canConfirm: canAdd, cancel: { dismiss() }) {
            let trimmedName = name.trimmingCharacters(in: .whitespaces)
            let trimmedTarget = target.trimmingCharacters(in: .whitespaces)
            model.addDevice(
                name: trimmedName.isEmpty ? trimmedTarget : trimmedName,
                sshTarget: trimmedTarget
            )
            dismiss()
        }
    }
}

/// Name and SSH target as a grouped native form, with the two buttons.
struct DeviceForm: View {
    @Binding var name: String
    @Binding var target: String
    let confirm: LocalizedStringKey
    let canConfirm: Bool
    let cancel: () -> Void
    let save: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Form {
                TextField("Name", text: $name, prompt: Text(verbatim: "mac-studio"))
                TextField("SSH target", text: $target, prompt: Text(verbatim: "user@host"))
                    .help("user@host, a ~/.ssh/config alias, or user@host:port. OpenSSH config, agent, Tailscale SSH or a password all work.")
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            HStack {
                Spacer()
                Button("Cancel", action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button(confirm, action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canConfirm)
            }
            .padding(.horizontal, ui(20))
            .padding(.bottom, ui(16))
        }
        .frame(width: ui(420))
        .fixedSize(horizontal: false, vertical: true)
        .scaledControls()
    }
}

/// The password for an SSH host, asked when the host wants one: a plain native form.
struct SSHAuthenticationSheet: View {
    @ObservedObject var model: AppModel
    let request: SSHAuthenticationRequest
    @State private var password = ""
    @FocusState private var passwordFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    SecureField("Password", text: $password)
                        .focused($passwordFocused)
                } header: {
                    Text(verbatim: request.target)
                } footer: {
                    Text("Saved in your login Keychain.")
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            HStack {
                Spacer()
                Button("Cancel") { model.cancelSSHAuthentication(for: request) }
                    .keyboardShortcut(.cancelAction)
                Button("Connect") { model.saveSSHPassword(password, for: request) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(password.isEmpty)
            }
            .padding(.horizontal, ui(20))
            .padding(.bottom, ui(16))
        }
        .frame(width: ui(380))
        .fixedSize(horizontal: false, vertical: true)
        .scaledControls()
        .onAppear { passwordFocused = true }
    }
}

/// "New Space in Folder…", from the + beside Spaces: the device and the folder, picked
/// in a popover anchored to the button. The name is edited in the new row, as for any
/// new space; herdr names it after the folder until then.
struct NewSpaceFolderPopover: View {
    @ObservedObject var model: AppModel
    @State private var deviceID = Device.local.id
    // The trailing slash keeps typing in filter position from the first keystroke.
    @State private var directory = "~/"

    private var chosenDevice: Device {
        model.device(deviceID) ?? .local
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ui(10)) {
            if model.devices.count > 1 {
                Picker("Device", selection: $deviceID) {
                    ForEach(model.devices) { device in
                        Text(device.name).tag(device.id)
                    }
                }
                .fixedSize()
            }
            DirectoryPickerField(model: model, device: chosenDevice, path: $directory)
            HStack {
                Spacer()
                Button("Create Space") {
                    model.showNewSpace = false
                    model.createNewSpace(device: chosenDevice, directory: directory, label: nil, editingName: true)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(directory.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(ui(14))
        .frame(width: ui(380))
        .scaledControls()
        .onAppear {
            deviceID = model.currentSpace?.deviceID ?? model.devices.first?.id ?? Device.local.id
        }
    }
}

/// Path field with an inline folder browser: type freely, click a row to descend,
/// arrow-up to the parent. Local devices list through FileManager (and keep the
/// native panel behind Browse…); remote devices list over one-shot SSH. A path
/// segment that isn't a directory yet filters its parent's listing instead, so
/// "~/de" narrows to Desktop and Developer as you type.
struct DirectoryPickerField: View {
    @ObservedObject var model: AppModel
    let device: Device
    @Binding var path: String

    /// The directory whose children are on screen. Clicks resolve against it, so a
    /// half-typed path keeps showing (and completing from) its parent's folders.
    @State private var listedRoot = ""
    /// The device `listedRoot`/`entries` belong to. Without this, switching the
    /// device picker while the path still reads "~" matches the stale root and
    /// keeps showing the previous device's folders.
    @State private var listedDeviceID: UUID?
    @State private var entries: [String] = []
    /// Case-insensitive prefix applied to `entries` while the last typed segment
    /// isn't a directory of its own.
    @State private var filter = ""
    @State private var isListing = false
    @State private var hoveredEntry: String?

    var body: some View {
        VStack(alignment: .leading, spacing: ui(6)) {
            HStack(spacing: ui(6)) {
                Button {
                    path = Self.parent(of: listedRoot.isEmpty ? path : listedRoot)
                } label: {
                    Image(systemName: "arrow.up")
                }
                .help("Up to the parent folder")
                .disabled(atRoot)
                TextField("~/Projects/foo", text: $path)
                    .textFieldStyle(.roundedBorder)
                if device.isLocal {
                    Button("Browse…") {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        panel.allowsMultipleSelection = false
                        if panel.runModal() == .OK, let url = panel.url {
                            path = (url.path as NSString).abbreviatingWithTildeInPath
                        }
                    }
                }
            }
            browser
        }
        .task(id: "\(device.id.uuidString)|\(path)") {
            // Debounce: retyping cancels this task before the sleep ends.
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            await refreshListing()
        }
    }

    private var visibleEntries: [String] {
        guard !filter.isEmpty else { return entries }
        return entries.filter { $0.range(of: filter, options: [.caseInsensitive, .anchored]) != nil }
    }

    private var browser: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                ForEach(visibleEntries, id: \.self) { name in
                    Button {
                        // Trailing slash so the next keystrokes filter inside the
                        // folder instead of rewriting its name.
                        path = (listedRoot == "/" ? "/\(name)" : "\(listedRoot)/\(name)") + "/"
                    } label: {
                        HStack(spacing: ui(6)) {
                            Image(systemName: "folder")
                                .font(.system(size: ui(11)))
                                .foregroundStyle(Theme.textTertiary)
                            Text(name)
                                .font(.system(size: ui(12.5)))
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, ui(8))
                        .padding(.vertical, ui(4))
                        .contentShape(Rectangle())
                        .background(
                            RoundedRectangle(cornerRadius: ui(5))
                                .fill(hoveredEntry == name ? Theme.itemWash : .clear)
                        )
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        if hovering {
                            hoveredEntry = name
                        } else if hoveredEntry == name {
                            hoveredEntry = nil
                        }
                    }
                }
                if visibleEntries.isEmpty && !isListing {
                    Text(entries.isEmpty ? String(localized: "No subfolders") : String(localized: "No folders match \"\(filter)\""))
                        .font(.system(size: ui(11.5)))
                        .foregroundStyle(Theme.textGhost)
                        .padding(ui(8))
                }
            }
            .padding(ui(4))
        }
        .frame(height: ui(150))
        .background(RoundedRectangle(cornerRadius: ui(7)).fill(Theme.contentBackground))
        .overlay(RoundedRectangle(cornerRadius: ui(7)).strokeBorder(Theme.hairline, lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            if isListing {
                ProgressView()
                    .controlSize(.small)
                    .padding(ui(6))
            }
        }
    }

    private var atRoot: Bool {
        let current = Self.normalized(listedRoot.isEmpty ? path : listedRoot)
        return current == "/" || current == "~"
    }

    @MainActor
    private func refreshListing() async {
        let service = model.service(for: device)
        if listedDeviceID != device.id {
            listedDeviceID = device.id
            listedRoot = ""
            entries = []
            filter = ""
        }
        let typed = path.trimmingCharacters(in: .whitespaces)
        let root = Self.normalized(typed.isEmpty ? "~" : typed)
        if root == listedRoot {
            filter = ""
            return
        }
        let partial = Self.lastComponent(of: root)
        // Typing inside the directory already on screen filters it right away; the
        // fetch below still lets a fully typed (or dot-hidden) folder take over. A
        // trailing slash is an explicit "list this folder", never a filter.
        if !typed.hasSuffix("/"), Self.parent(of: root) == listedRoot {
            filter = partial
        }
        isListing = true
        defer { isListing = false }
        for candidate in [root, Self.parent(of: root)] {
            if candidate == listedRoot {
                // Already on screen; keep the listing, keep the filter, skip the fetch.
                filter = partial
                return
            }
            guard let names = try? await service.listDirectories(at: candidate) else { continue }
            // A slow reply for a path the user already left must not clobber the new one.
            guard !Task.isCancelled else { return }
            listedRoot = candidate
            entries = names
            filter = candidate == root ? "" : partial
            return
        }
        guard !Task.isCancelled else { return }
        entries = []
        filter = ""
    }

    /// "~/a/b" → "b"; the segment the filter matches against.
    static func lastComponent(of path: String) -> String {
        (normalized(path) as NSString).lastPathComponent
    }

    /// "~/a/b" → "~/a"; stops at "~" and "/".
    static func parent(of path: String) -> String {
        let normalized = normalized(path)
        if normalized == "~" || normalized == "/" { return normalized }
        let parent = (normalized as NSString).deletingLastPathComponent
        return parent.isEmpty ? "~" : parent
    }

    /// Trims trailing slashes so paths compose predictably ("/" itself survives).
    static func normalized(_ path: String) -> String {
        var trimmed = path
        while trimmed.count > 1 && trimmed.hasSuffix("/") { trimmed.removeLast() }
        return trimmed
    }
}

struct EditDeviceSheet: View {
    @ObservedObject var model: AppModel
    let device: Device
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var target = ""

    private var canSave: Bool {
        !target.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        DeviceForm(name: $name, target: $target,
                   confirm: "Save", canConfirm: canSave, cancel: { dismiss() }) {
            let trimmedName = name.trimmingCharacters(in: .whitespaces)
            let trimmedTarget = target.trimmingCharacters(in: .whitespaces)
            model.updateDevice(
                device.id,
                name: trimmedName.isEmpty ? trimmedTarget : trimmedName,
                sshTarget: trimmedTarget
            )
            dismiss()
        }
        .onAppear {
            name = device.name
            target = device.sshTarget ?? ""
        }
    }
}
