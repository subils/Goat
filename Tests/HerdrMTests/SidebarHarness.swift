import AppKit
import HerdrKit
import SwiftUI
import XCTest
@testable import herdrm

/// Hosts the real `SidebarView` with fake data and answers questions about
/// what a user would see. All rendering and click mechanics live here so tests
/// read as specs.
@MainActor
final class SidebarHarness {
    enum ScrollTarget { case top, bottom, offset(CGFloat) }

    let model: AppModel
    private let attentionSuiteName: String?
    private let root: NSHostingView<AnyView>
    private let window: NSWindow
    private let scroll: NSScrollView

    /// - Parameters: number of fake workspaces / agents shown in the sidebar.
    /// - Parameter agentTokens: pane `tokens` map given to every fake agent
    ///   (what grazr / herdr-agent-quota publish); nil leaves the agents untagged.
    /// - Parameter sheets: attach the app's New Agent / New Terminal / New Space
    ///   sheets, so a button press can be followed to the sheet it opens.
    init(spaces: Int, agents: Int, terminals: Int = 0, agentTokens: [String: String]? = nil, agentKinds: [String] = [], device: Device = .local, sheets: Bool = false, appearance: NSAppearance.Name = .darkAqua, width: CGFloat = 260, height: CGFloat = 600, attentionDefaults: UserDefaults? = nil, configureModel: ((AppModel) throws -> Void)? = nil) throws {
        let suiteName = attentionDefaults == nil ? "SidebarHarness.attention.\(UUID().uuidString)" : nil
        attentionSuiteName = suiteName
        let defaults = attentionDefaults ?? UserDefaults(suiteName: suiteName!)!
        model = try Self.fakeModel(spaces: spaces, agents: agents, terminals: terminals, agentTokens: agentTokens, agentKinds: agentKinds, device: device, attentionDefaults: defaults)
        try configureModel?(model)
        let sidebar = SidebarView(model: model, collapsed: .constant(false), width: width).frame(width: width, height: height)
        root = NSHostingView(rootView: sheets ? AnyView(sidebar.newItemSheets(model: model)) : AnyView(sidebar))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.title = "SidebarHarness \(UUID().uuidString)" // AccessibilityProbe finds the window by title
        window.contentView = root
        window.orderFrontRegardless()
        root.layoutSubtreeIfNeeded()
        scroll = try XCTUnwrap(Self.firstScrollView(in: root), "sidebar scroll view")
        settle()
    }

    deinit {
        if let attentionSuiteName { UserDefaults.standard.removePersistentDomain(forName: attentionSuiteName) }
        window.sheets.forEach { window.endSheet($0) }
        window.close()
    }

    // MARK: - Actions

    func showReconnectOverlay(_ view: TerminalReconnectOverlay) {
        root.rootView = AnyView(view)
        root.layoutSubtreeIfNeeded()
        settle()
    }

    /// Click a named action at the top of the sidebar through real hit-testing.
    func clickAction(named name: String) throws {
        let button = try XCTUnwrap(AccessibilityProbe.elements(in: window).first {
            $0.role == "AXButton" && $0.name == name && $0.frame != nil
        }, "no sidebar action \(name)")
        try click(atScreen: XCTUnwrap(button.frame))
        settle(seconds: 0.8)
    }

    func scroll(_ target: ScrollTarget) {
        let y: CGFloat
        switch target {
        case .top: y = 0
        case .bottom: y = maxOffset
        case .offset(let o): y = o
        }
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
        settle()
    }

    /// Select the first fake agent, the way clicking its row does.
    func selectFirstAgent() {
        guard let device = model.devices.first, let agent = model.sessions[device.id]?.agents.first else { return }
        model.selectedPane = PaneRef(deviceID: device.id, paneID: agent.paneID)
        settle()
    }

    /// Inspect focus immediately after the row click, before SwiftUI has time to
    /// mount a terminal for an agent that has never been opened.
    func clickAgentTitleWithoutSettling(_ title: String) throws {
        try click(atScreen: paneRowFrame(title))
    }

    func paneRowFrame(_ title: String) throws -> CGRect {
        try XCTUnwrap(paneTitle(title).frame)
    }

    private func paneTitle(_ title: String) throws -> AccessibilityProbe.Element {
        try XCTUnwrap(AccessibilityProbe.elements(in: window)
            .filter {
                let name = $0.name ?? ""
                return $0.role == "AXButton" && (name == title || name.hasPrefix(title + ", "))
                    && $0.frame != nil
            }
            .max { $0.frame!.width < $1.frame!.width },
            "no pane row \(title)\n\(accessibilityDump)")
    }

    /// Let synchronous sidebar tests finish layout and scroll animations.
    func settleSidebar() {
        settle()
    }

    func mountTerminal(_ view: LineBreakTerminalView, focus: Bool = false) {
        root.addSubview(view)
        if focus { window.makeFirstResponder(view) }
    }

    var terminalFirstResponder: NSResponder? { window.firstResponder }

    func activateWindow() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        // The command-line test host has no NSApplication.run() loop. Drain
        // its AppKit events so the requested activation actually takes effect.
        let deadline = Date().addingTimeInterval(1)
        while Date() < deadline && !(NSApp.isActive && window.isKeyWindow) {
            if let event = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.05),
                                          inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
        }
        settle()
    }

    func settleTerminalFocus() async {
        // Let deferred AppKit focus run even when the test itself is executing
        // on the main dispatch queue, where a nested RunLoop cannot drain it.
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        settle()
    }

    /// Click, with the mouse, the title of a space's row.
    func clickSpaceTitle(_ space: String) throws {
        try click(atScreen: spaceTitle(space).frame!)
        settle()
    }

    /// Right-click a space's row and choose `title` from its menu.
    func chooseFromSpaceMenu(_ space: String, _ title: String) throws {
        let menu = try spaceRowMenu(space)
        let index = menu.indexOfItem(withTitle: title)
        XCTAssertNotEqual(index, -1, "no \(title) in \(menu.items.map(\.title))")
        guard index != -1 else { return }
        menu.performActionForItem(at: index)
        settle(seconds: 0.8) // a sheet slides in
    }

    private static func popup(named title: String, in view: NSView) -> NSPopUpButton? {
        if let popup = view as? NSPopUpButton, popup.titleOfSelectedItem == title { return popup }
        return view.subviews.lazy.compactMap { popup(named: title, in: $0) }.first
    }

    /// The texts on the sheet attached to the sidebar's window; empty when there is none.
    var sheetTexts: [String] {
        let all = AccessibilityProbe.elements(in: window)
        guard let start = all.firstIndex(where: { $0.role == "AXSheet" }) else { return [] }
        return all[start...].filter { $0.role == "AXStaticText" }.compactMap { $0.value ?? $0.name }
    }

    var sheetButtonNames: [String] {
        let all = AccessibilityProbe.elements(in: window)
        guard let start = all.firstIndex(where: { $0.role == "AXSheet" }) else { return [] }
        return all[start...].filter { $0.role == "AXButton" }.compactMap(\.name)
    }

    /// Hit-test the actual sheet, so a clipped or covered agent choice cannot
    /// pass just because its accessibility action exists.
    func clickSheetButton(named name: String) throws {
        let sheet = try XCTUnwrap(window.sheets.first)
        let all = AccessibilityProbe.elements(in: window)
        let start = try XCTUnwrap(all.firstIndex { $0.role == "AXSheet" })
        let button = try XCTUnwrap(all[start...].first { $0.role == "AXButton" && $0.name == name })
        let frame = try XCTUnwrap(button.frame)
        XCTAssertGreaterThan(frame.height, 0)
        let screenTop = try XCTUnwrap(NSScreen.screens.first).frame.maxY
        let point = sheet.convertPoint(fromScreen: NSPoint(x: frame.midX, y: screenTop - frame.midY))
        let content = try XCTUnwrap(sheet.contentView)
        let target = try XCTUnwrap(content.hitTest(content.superview?.convert(point, from: nil) ?? point))
        let down = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: sheet.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        let up = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseUp, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime + 0.05,
            windowNumber: sheet.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 0))
        if target.acceptsFirstMouse(for: down) {
            sheet.sendEvent(down)
            sheet.sendEvent(up)
        } else {
            target.mouseDown(with: down)
            target.mouseUp(with: up)
        }
        settle()
    }

    var accessibilityDump: String {
        AccessibilityProbe.elements(in: window).map { "\($0.role) \($0.name ?? "-") \($0.identifier ?? "-") \($0.frame.map { "\($0)" } ?? "-")" }.joined(separator: "\n")
    }

    /// The menu AppKit asks the view under the space's title for on a right-click.
    private func spaceRowMenu(_ space: String) throws -> NSMenu {
        let (point, target) = try hit(atScreen: spaceTitle(space).frame!)
        let rightDown = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        return try XCTUnwrap(target.menu(for: rightDown), "no menu on \(space)")
    }

    /// The widest element named for the space: its title, or the row content holding it.
    private func spaceTitle(_ space: String) throws -> AccessibilityProbe.Element {
        try XCTUnwrap(
            AccessibilityProbe.elements(in: window)
                .filter { ($0.name == space || $0.name?.hasPrefix(space + ",") == true) && $0.frame != nil }
                .max { $0.frame!.width < $1.frame!.width },
            "no row \(space)\n\(accessibilityDump)"
        )
    }

    /// Open an individual card's history through its independent AX action.
    func pressAgentHistoryButton(for entry: AppModel.AgentEntry) throws {
        AccessibilityProbe.press(try historyButton(for: entry))
        settle()
    }

    /// Send ordinary mouse events to the actual footer button. This catches a
    /// full-row native drag host accidentally intercepting its pointer events.
    func clickAgentHistoryButton(for entry: AppModel.AgentEntry) throws {
        let frame = try XCTUnwrap(try historyButton(for: entry).frame, "history button's screen frame")
        let screenTop = try XCTUnwrap(NSScreen.screens.first).frame.maxY
        let screenPoint = NSPoint(x: frame.midX, y: screenTop - frame.midY)
        try click(at: window.convertPoint(fromScreen: screenPoint))
        settle()
    }

    // MARK: - Observations

    func spaceRowIsSelected(_ name: String) throws -> Bool {
        try spaceTitle(name).isSelected == true
    }

    func spaceRowFrame(_ name: String) throws -> CGRect {
        try XCTUnwrap(spaceTitle(name).frame)
    }

    /// The controls VoiceOver lists in the sidebar, without the scroll bar's own parts.
    var controls: [AccessibilityProbe.Element] {
        let all = AccessibilityProbe.elements(in: window)
        let scrollBars = all.filter { $0.role == "AXScrollBar" }.compactMap(\.frame)
        let roles: Set<String> = ["AXButton", "AXCheckBox", "AXPopUpButton", "AXMenuButton", "AXRadioButton", "AXTextField"]
        return all.filter { e in
            guard roles.contains(e.role), let f = e.frame, f.width > 0, f.height > 0 else { return false }
            return !scrollBars.contains { $0.contains(CGPoint(x: f.midX, y: f.midY)) }
        }
    }

    var agentHistoryButtons: [AccessibilityProbe.Element] {
        AccessibilityProbe.elements(in: window).filter {
            $0.role == "AXButton" && $0.identifier?.hasPrefix("sidebar.agent.history.") == true
        }
    }

    private func historyButton(for entry: AppModel.AgentEntry) throws -> AccessibilityProbe.Element {
        try XCTUnwrap(agentHistoryButtons.first { $0.identifier == "sidebar.agent.history.\(entry.id)" }, "history button for \(entry.agent.paneID)")
    }

    /// Names of the sidebar's top action rows (New Agent … Search), top to bottom.
    func actionRowNames() -> [String] {
        AccessibilityProbe.elements(in: window)
            .filter { $0.role == "AXButton" && $0.identifier == nil }
            .compactMap(\.name)
    }


    /// Every system-material surface drawn in the sidebar (the body and each
    /// section header's background), and whether it blends what is behind the window.
    var materialSurfaces: [(blending: NSVisualEffectView.BlendingMode, state: NSVisualEffectView.State)] {
        func walk(_ view: NSView) -> [NSVisualEffectView] {
            let own = (view as? NSVisualEffectView).map { [$0] } ?? []
            return own + view.subviews.flatMap(walk)
        }
        return walk(root).map { ($0.blendingMode, $0.state) }
    }

    /// Render the whole sidebar to a PNG (for eyeballing a layout change).
    func writeSnapshot(to url: URL) throws {
        let rep = try XCTUnwrap(root.bitmapImageRepForCachingDisplay(in: root.bounds))
        root.cacheDisplay(in: root.bounds, to: rep)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try png.write(to: url)
    }

    var scrollOffset: CGFloat { scroll.contentView.bounds.origin.y }
    var listHeight: CGFloat { scroll.documentView?.bounds.height ?? 0 }
    var listWidth: CGFloat { scroll.frame.width }
    var maxOffset: CGFloat { max(listHeight - scroll.contentView.bounds.height, 0) }

    // MARK: - Fake data

    private static func fakeModel(spaces: Int, agents: Int, terminals: Int, agentTokens: [String: String]?, agentKinds: [String], device: Device, attentionDefaults: UserDefaults) throws -> AppModel {
        let model = AppModel(attentionDefaults: attentionDefaults)
        model.devices = device == .local ? [device] : [.local, device]
        var state = DeviceSessionState()
        state.workspaces = try (0..<spaces).map { i in
            try decode(WorkspaceInfo.self, ["workspace_id": "ws-\(i)", "number": i + 1, "label": "Space \(i + 1)"])
        }
        state.agents = try (0..<agents).map { i in
            let kind = agentKinds.indices.contains(i) ? agentKinds[i] : "claude"
            var json: [String: Any] = ["agent": kind, "name": "Agent \(i + 1)", "workspace_id": "ws-0", "tab_id": "tab-\(i)", "pane_id": "pane-\(i)"]
            if let agentTokens { json["tokens"] = agentTokens }
            return try decode(AgentInfo.self, json)
        }
        state.panes = try (0..<terminals).map { i in
            try decode(PaneInfo.self, ["pane_id": "term-pane-\(i)", "terminal_id": "term-\(i)", "workspace_id": "ws-0", "tab_id": "term-tab-\(i)"])
        }
        model.sessions[device.id] = state
        return model
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ json: [String: Any]) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: json))
    }

    // MARK: - Mechanics

    /// Click the middle of a rect given in accessibility screen coordinates.
    /// The press goes to whichever view AppKit hit-tests there, the way a real
    /// click picks its target. The test window is never key, so for a view that
    /// does not accept first mouse (the row's drag view) `sendEvent` would spend
    /// the click on activating the window; such a view gets the press directly.
    private func click(atScreen rect: CGRect) throws {
        let (point, target) = try hit(atScreen: rect)
        let (down, up) = try mouseClick(at: point)
        if target.acceptsFirstMouse(for: down) {
            try click(at: point)
            return
        }
        target.mouseDown(with: down)
        settle()
        target.mouseUp(with: up)
    }

    /// The window point at the middle of a rect in accessibility screen
    /// coordinates, and the view AppKit hit-tests there.
    private func hit(atScreen rect: CGRect) throws -> (NSPoint, NSView) {
        let mainHeight = try XCTUnwrap(NSScreen.screens.first).frame.height
        let point = window.convertPoint(fromScreen: NSPoint(x: rect.midX, y: mainHeight - rect.midY))
        let content = try XCTUnwrap(window.contentView)
        let target = try XCTUnwrap(content.hitTest(content.superview?.convert(point, from: nil) ?? point), "nothing under \(point)")
        return (point, target)
    }

    private func mouseClick(at point: NSPoint) throws -> (NSEvent, NSEvent) {
        let down = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        let up = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseUp, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime + 0.05,
            windowNumber: window.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 0))
        return (down, up)
    }

    private func click(at point: NSPoint) throws {
        let (down, up) = try mouseClick(at: point)
        window.sendEvent(down)
        settle()
        window.sendEvent(up)
    }

    private func settle(seconds: TimeInterval = 0.2) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            NSApp?.windows.forEach { $0.contentView?.layoutSubtreeIfNeeded() }
        }
    }

    private static func firstScrollView(in root: NSView) -> NSScrollView? {
        if let s = root as? NSScrollView { return s }
        for child in root.subviews { if let found = firstScrollView(in: child) { return found } }
        return nil
    }
}
