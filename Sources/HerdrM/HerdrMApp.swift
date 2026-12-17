import AppKit
import Darwin
import GhosttyTheme
import HerdrKit
import SwiftUI

/// Holds app termination open long enough to tear the SSH tunnels down: without
/// `.terminateLater` the process dies before the teardown task gets to run, and the
/// `ssh` children survive with PPID 1 along with their sockets.
///
/// The delegate owns the model rather than borrowing it from the window: closing the
/// last window (⌘W) would otherwise drop the only strong reference, and the quit that
/// follows would find nothing left to tear down.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var terminationSignal: DispatchSourceSignal?
    private var terminationRequested = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Off the main thread; every tunnel waits for it, so a reaped socket can never be one of ours.
        SSHTunnel.reapOrphanedForwardsInBackground()

        // Local change: no Keychain secret is read at launch. Each ad-hoc build is a new
        // app to macOS, which would ask about every one of them.

        // `pkill Goat` (and launchd) send SIGTERM, whose default action ends the
        // process on the spot: this delegate never hears of it and every ssh child
        // survives. Route it through the normal quit; a second SIGTERM still ends a
        // quit that hangs.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.terminationRequested else { exit(0) }
                self.terminationRequested = true
                // Not from inside this handler: it runs on the main queue, and
                // terminate waits for applicationShouldTerminate's reply, whose
                // main-actor Task needs that same queue, so the quit never ends
                // (and a second SIGTERM queues behind it). A run-loop block
                // leaves the main queue free.
                RunLoop.main.perform {
                    MainActor.assumeIsolated { NSApp.terminate(nil) }
                }
            }
        }
        source.resume()
        terminationSignal = source
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Local addition: with Goat gone no panel shows the agents, so Claude draws its own.
        ClaudePanelSignal.write(false)
        Task { @MainActor in
            await model.shutdownAllSessions()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

private struct AppModelFocusedValueKey: FocusedValueKey {
    typealias Value = AppModel
}

/// Whether a tab layout is on screen travels as its own focused value, not read off the
/// model. `Commands` gets the AppModel by reference and never subscribes to its
/// objectWillChange, so a property read there is evaluated once and sticks, and a
/// disabled NSMenuItem does not fire its key equivalent. A value type changes identity,
/// which does invalidate the commands body, so the pane-navigation items follow it.
private struct TabLayoutActiveFocusedValueKey: FocusedValueKey {
    typealias Value = Bool
}

/// Same again: how many spaces ⌃1–⌃9 can open. The menu has no items for the rest, so
/// those keys go on to the terminal.
private struct SpaceCountFocusedValueKey: FocusedValueKey {
    typealias Value = Int
}

private struct ClaudeHistorySelectedFocusedValueKey: FocusedValueKey {
    typealias Value = Bool
}

/// Local addition: whether Go › Back and Forward have somewhere to go, as its own value
/// for the same reason.
struct NavigationAvailability: Equatable {
    var back = false
    var forward = false
}

private struct NavigationAvailabilityFocusedValueKey: FocusedValueKey {
    typealias Value = NavigationAvailability
}

extension FocusedValues {
    var appModel: AppModel? {
        get { self[AppModelFocusedValueKey.self] }
        set { self[AppModelFocusedValueKey.self] = newValue }
    }

    var tabLayoutActive: Bool? {
        get { self[TabLayoutActiveFocusedValueKey.self] }
        set { self[TabLayoutActiveFocusedValueKey.self] = newValue }
    }

    var spaceCount: Int? {
        get { self[SpaceCountFocusedValueKey.self] }
        set { self[SpaceCountFocusedValueKey.self] = newValue }
    }

    var claudeHistorySelected: Bool? {
        get { self[ClaudeHistorySelectedFocusedValueKey.self] }
        set { self[ClaudeHistorySelectedFocusedValueKey.self] = newValue }
    }

    var navigation: NavigationAvailability? {
        get { self[NavigationAvailabilityFocusedValueKey.self] }
        set { self[NavigationAvailabilityFocusedValueKey.self] = newValue }
    }
}

@main
struct HerdrMApp: App {
    #if DEBUG
    // Local addition: pictures of the cards offscreen, then quit (InspectorSnapshots).
    private let inspectorSnapshots: Void = InspectorSnapshots.runIfRequested()
    #endif
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage(InspectorDefaults.visibleKey) private var inspectorVisible = true
    @AppStorage("app.theme") private var themePreference = "system"
    /// Read here as well as in DetailView and Settings: an @AppStorage on the App
    /// invalidates the commands body, so the menu checkmark follows the setting.
    @AppStorage(TerminalDefaults.tabLayoutKey) private var tabLayoutEnabled = true
    @FocusedValue(\.appModel) private var focusedModel
    @FocusedValue(\.tabLayoutActive) private var focusedTabLayoutActive
    @FocusedValue(\.spaceCount) private var spaceCount
    @FocusedValue(\.claudeHistorySelected) private var claudeHistorySelected
    @FocusedValue(\.navigation) private var navigation
    private var tabLayoutActive: Bool { focusedTabLayoutActive == true }

    init() {
        if ProcessInfo.processInfo.environment[SSHCredentialStore.askPassModeEnvironmentKey] == "1" {
            Self.runSSHAskPass()
        }
        SSHCredentialStore.purgeAuthorizations()
        TerminalDefaults.registerBundledFonts()
    }

    var body: some Scene {
        WindowGroup {
            RootView(model: appDelegate.model)
                .onAppear { Self.applyTheme(themePreference) }
                .onChange(of: themePreference) { _, newValue in
                    Self.applyTheme(newValue)
                }
                // Local addition: tells Claude Code (the goat-panel mod) whether the panel is on.
                .onChange(of: inspectorVisible, initial: true) { _, visible in
                    ClaudePanelSignal.write(visible)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            // A single-window console: a second window would duplicate the whole device
            // tree, so there is no New Window. Agents start in a terminal (type `claude`).
            CommandGroup(replacing: .newItem) {
                Button("New Terminal") { focusedModel?.newTerminalInCurrentSpace() }
                    .keyboardShortcut("t", modifiers: .command)
                    .disabled(focusedModel == nil)
                Button("New Space") { focusedModel?.newSpaceNow() }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                    .disabled(focusedModel == nil)
                // App-owned shells, outside herdr: they end with Goat.
                if let model = focusedModel {
                    ForEach(model.devices.filter { !$0.isNamedSession }) { device in
                        Button(device.isLocal ? "New Standalone Terminal" : "New Standalone Terminal on \(device.name)") {
                            model.newShellSession(on: device)
                        }
                    }
                }
            }

            CommandGroup(after: .sidebar) {
                Button("Read Full Conversation") {
                    if let model = focusedModel, let entry = model.selectedEntry {
                        model.toggleConversationHistory(for: entry.ref)
                    }
                }
                .keyboardShortcut("h", modifiers: [.command, .shift])
                .disabled(claudeHistorySelected != true)

                // Local addition: the cards beside Claude, or the plain Claude Code view.
                Button(inspectorVisible ? "Claude Code View" : "Show Tasks and Agents") {
                    inspectorVisible.toggle()
                    if !inspectorVisible { focusedModel?.focusSelectedTerminal() }
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
                Divider()
                // The whole interface, terminals included, as Herdr's zoom.
                Button("Zoom In") { InterfaceScale.shared.step(1) }
                    .keyboardShortcut("+", modifiers: .command)
                Button("Zoom Out") { InterfaceScale.shared.step(-1) }
                    .keyboardShortcut("-", modifiers: .command)
                Button("Default Size") { InterfaceScale.shared.reset() }
                    .keyboardShortcut("0", modifiers: .command)
            }

            // No updater: upstream's would install HerdrM over this app.
            CommandGroup(replacing: .appInfo) {
                Button("About Goat") { AboutGoat.show() }
            }

            CommandMenu("Tabs") {
                Button("Next Tab") { focusedModel?.selectStripTab(offset: 1) }
                    .keyboardShortcut("]", modifiers: [.command, .shift])
                    .disabled(focusedModel == nil)
                Button("Previous Tab") { focusedModel?.selectStripTab(offset: -1) }
                    .keyboardShortcut("[", modifiers: [.command, .shift])
                    .disabled(focusedModel == nil)
                Divider()
                ForEach(1..<10, id: \.self) { number in
                    Button(number == 9 ? "Last Tab" : "Tab \(number)") { focusedModel?.selectStripTab(number: number) }
                        .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: .command)
                        .disabled(focusedModel == nil)
                }
            }

            CommandMenu("Go") {
                // Where you were, across spaces and tabs, as a browser's Back and Forward
                // (the buttons beside the sidebar's). ⌘[ / ⌘] as in Safari, Arc and Dia.
                Button("Back") { focusedModel?.goBack() }
                    .keyboardShortcut("[", modifiers: .command)
                    .disabled(navigation?.back != true)
                Button("Forward") { focusedModel?.goForward() }
                    .keyboardShortcut("]", modifiers: .command)
                    .disabled(navigation?.forward != true)
                Divider()
                Button("Next Agent") { focusedModel?.selectAgent(offset: 1) }
                    .keyboardShortcut("]", modifiers: [.command, .option])
                    .disabled(focusedModel == nil)
                Button("Previous Agent") { focusedModel?.selectAgent(offset: -1) }
                    .keyboardShortcut("[", modifiers: [.command, .option])
                    .disabled(focusedModel == nil)
                Divider()
                // Only the spaces there are: a disabled item would still take its key
                // from the terminal.
                ForEach(1..<(min(spaceCount ?? 0, 9) + 1), id: \.self) { number in
                    Button("Space \(number)") { focusedModel?.openSpace(number: number) }
                        .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: .control)
                }
            }

            CommandMenu("Terminal") {
                // ⌘D splits the herdr pane, as it does in the herdr TUI: the new
                // shell joins the tab, shows in the sidebar under its pane, and is
                // reachable with the pane keys.
                Button("Split Pane Right") { focusedModel?.splitSelectedPane(.right) }
                    .keyboardShortcut("d", modifiers: .command)
                    .disabled(focusedModel?.selectedAttachedEntry == nil)
                Button("Split Pane Down") { focusedModel?.splitSelectedPane(.down) }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                    .disabled(focusedModel?.selectedAttachedEntry == nil)

                Divider()

                // The toggle is the Settings switch; Zoom Pane is herdr's pane.zoom,
                // so the TUI zooms too.
                Toggle("Show Tab Panes", isOn: $tabLayoutEnabled)
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                Button("Zoom Pane") { focusedModel?.toggleSelectedPaneZoom() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(focusedModel == nil)
                // Closes the pane that has the keyboard, without asking.
                Button("Close Pane") { focusedModel?.closeSelectedPane() }
                    .keyboardShortcut("w", modifiers: [.command, .shift])
                    .disabled(focusedModel?.selectedAttachedEntry == nil)

                Divider()

                // Directional focus moves to the neighbouring herdr pane of a tab layout.
                Button("Focus Left Pane") { focusedModel?.focusNeighbourPane(.left) }
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                    .disabled(!tabLayoutActive)
                Button("Focus Right Pane") { focusedModel?.focusNeighbourPane(.right) }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                    .disabled(!tabLayoutActive)
                Button("Focus Top Pane") { focusedModel?.focusNeighbourPane(.up) }
                    .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                    .disabled(!tabLayoutActive)
                Button("Focus Bottom Pane") { focusedModel?.focusNeighbourPane(.down) }
                    .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                    .disabled(!tabLayoutActive)
            }

            CommandGroup(replacing: .saveItem) {
                // ⌘W closes the most local thing first: the selected standalone
                // terminal, then the selected tab, then the window.
                Button(closeButtonTitle) {
                    if let model = focusedModel, let shell = model.selectedShell {
                        model.closeShellSession(shell.id)
                    } else if let model = focusedModel,
                              let tab = model.stripTabs.first(where: { $0.id == model.selectedStripTabID }) {
                        model.closeStripTab(tab)
                    } else {
                        NSApp.keyWindow?.performClose(nil)
                    }
                }
                .keyboardShortcut("w", modifiers: .command)
            }
        }

        Settings {
            SettingsView(model: appDelegate.model)
        }
    }

    private var closeButtonTitle: String {
        if focusedModel?.selectedShell != nil { return String(localized: "Close Terminal") }
        return String(localized: "Close")
    }

    static func applyTheme(_ preference: String) {
        switch preference {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }

    private static func runSSHAskPass() -> Never {
        let environment = ProcessInfo.processInfo.environment
        guard let rawID = environment[SSHCredentialStore.authorizationIDEnvironmentKey],
              let authorizationID = UUID(uuidString: rawID),
              let password = try? SSHCredentialStore.consumePassword(authorizationID: authorizationID)
        else {
            Darwin.exit(EXIT_FAILURE)
        }
        FileHandle.standardOutput.write(Data("\(password)\n".utf8))
        Darwin.exit(EXIT_SUCCESS)
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        // Two panes: what the app looks and sounds like, and the terminal. About is the
        // app menu's; split panes are Terminal › Show Tab Panes.
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
            TerminalSettingsView()
                .tabItem { Label("Terminal", systemImage: "terminal") }
        }
        .frame(width: ui(460))
        .scaledControls()
    }
}

struct TerminalSettingsView: View {
    @AppStorage(TerminalDefaults.fontSizeKey) private var fontSize = TerminalDefaults.defaultFontSize
    @AppStorage(TerminalDefaults.optionAsAltKey) private var optionAsAlt = TerminalOptionAsAlt.off
    @AppStorage(TerminalThemeID.defaultsKey) private var themeID = TerminalThemeID.default

    @State private var showingThemes = false

    private var selectedTheme: GhosttyThemeDefinition? { TerminalThemeLibrary.definition(for: themeID) }

    var body: some View {
        VStack(alignment: .leading, spacing: ui(14)) {
            Form {
                LabeledContent("Theme") {
                    HStack(spacing: ui(8)) {
                        TerminalThemeSwatch(theme: selectedTheme)
                        Text(verbatim: selectedTheme?.name ?? String(localized: "Goat Default"))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Button(String(localized: "Choose…")) { showingThemes = true }
                            .accessibilityLabel(String(localized: "Choose terminal theme"))
                    }
                }
                .popover(isPresented: $showingThemes, arrowEdge: .trailing) {
                    TerminalThemePickerSheet(selection: $themeID)
                }

                HStack {
                    Slider(value: $fontSize, in: 9...22, step: 0.5) {
                        Text("Size")
                    }
                    Text(String(format: "%.1f pt", ui(fontSize)))
                        .font(.system(size: ui(11.5)).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: ui(52), alignment: .trailing)
                    Stepper("", value: $fontSize, in: 9...22, step: 0.5)
                        .labelsHidden()
                }

                Toggle(isOn: Binding(
                    get: { optionAsAlt == .both },
                    set: { optionAsAlt = $0 ? .both : .off }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Use Option as Meta key")
                        Text("Turn off if your keyboard types characters with Option, like ⌥L for @.")
                            .font(.system(size: ui(10.5)))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Button("Reset to Defaults") {
                    fontSize = TerminalDefaults.defaultFontSize
                    optionAsAlt = .off
                    themeID = TerminalThemeID.default
                }
            }

            // Outside the Form: its two-column layout has no label for these
            // rows and would indent them by the whole label column.
            VStack(alignment: .leading, spacing: ui(6)) {
                Text("Preview")
                    .font(.system(size: ui(11)))
                    .foregroundStyle(.secondary)
                Text(verbatim: "❯ claude  Fix the failing tests {0123}")
                    .font(Font(TerminalDefaults.font(name: TerminalDefaults.defaultFontName, size: ui(fontSize))))
                    .foregroundStyle(selectedTheme.map { Color(nsColor: $0.foregroundColor) } ?? Theme.defaultTerminalForeground)
                    .lineLimit(1)
                    .padding(ui(8))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.terminalBackground, in: RoundedRectangle(cornerRadius: ui(6)))
            }
        }
        .padding(ui(20))
    }
}

struct GeneralSettingsView: View {
    @AppStorage("app.theme") private var themePreference = "system"
    @AppStorage(AgentSound.key) private var sound = true
    @AppStorage(TurnWaitCenter.enabledKey) private var waitForTurn = true

    var body: some View {
        Form {
            Picker("Theme", selection: $themePreference) {
                Text("System").tag("system")
                Text("Light").tag("light")
                Text("Dark").tag("dark")
            }
            .pickerStyle(.segmented)

            LabeledContent("Interface size") {
                HStack(spacing: ui(8)) {
                    // Steps, not a slider: this window resizes with the setting, and a
                    // slider would slide from under the pointer.
                    Text(InterfaceScale.shared.factor, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                    Stepper("Interface size", value: Binding(
                        get: { InterfaceScale.shared.factor },
                        set: { InterfaceScale.shared.set($0) }
                    ), in: InterfaceScale.range, step: InterfaceScale.step)
                        .labelsHidden()
                    .accessibilityIdentifier("settings.interfaceSize")
                    Button("Default") { InterfaceScale.shared.reset() }
                        .disabled(InterfaceScale.shared.factor == InterfaceScale.defaultFactor)
                }
            }

            Toggle("Play a sound when an agent finishes or needs you", isOn: $sound)

            // Return pressed while Claude works is sent when its turn ends (TurnWaitCenter).
            Toggle("Wait for Claude's turn on Return", isOn: $waitForTurn)
                .accessibilityIdentifier("settings.waitForTurn")
        }
        .padding(ui(20))
    }
}
