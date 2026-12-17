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
        // Before any session starts, so a reaped socket can never be one of ours.
        SSHTunnel.reapOrphanedForwards()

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
}

@main
struct HerdrMApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage("app.theme") private var themePreference = "system"
    /// Read here as well as in DetailView and Settings: an @AppStorage on the App
    /// invalidates the commands body, so the menu checkmark follows the setting.
    @AppStorage(TerminalDefaults.tabLayoutKey) private var tabLayoutEnabled = true
    @FocusedValue(\.appModel) private var focusedModel
    @FocusedValue(\.tabLayoutActive) private var focusedTabLayoutActive
    @FocusedValue(\.spaceCount) private var spaceCount
    @FocusedValue(\.claudeHistorySelected) private var claudeHistorySelected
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
            }

            CommandGroup(after: .sidebar) {
                Button("Read full conversation") {
                    if let model = focusedModel, let entry = model.selectedEntry {
                        model.toggleConversationHistory(for: entry.ref)
                    }
                }
                .keyboardShortcut("h", modifiers: [.command, .shift])
                .disabled(claudeHistorySelected != true)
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
                Button("Next Agent") { focusedModel?.selectAgent(offset: 1) }
                    .keyboardShortcut("]", modifiers: .command)
                    .disabled(focusedModel == nil)
                Button("Previous Agent") { focusedModel?.selectAgent(offset: -1) }
                    .keyboardShortcut("[", modifiers: .command)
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
                // Control-shift arrows: no agent CLI binds them (pi takes ctrl-shift
                // up/down for prompt jumps), and they read as "move over" in a column
                // of workers, where directional focus would stop at the first one.
                Button("Next Pane") { focusedModel?.focusPane(offset: 1) }
                    .keyboardShortcut(.rightArrow, modifiers: [.control, .shift])
                    .disabled(!tabLayoutActive)
                Button("Previous Pane") { focusedModel?.focusPane(offset: -1) }
                    .keyboardShortcut(.leftArrow, modifiers: [.control, .shift])
                    .disabled(!tabLayoutActive)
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
        TabView {
            AppearanceSettingsView()
                .tabItem { Label("Appearance", systemImage: "paintbrush") }
            TerminalSettingsView()
                .tabItem { Label("Terminal", systemImage: "terminal") }
            SoundSettingsView()
                .tabItem { Label("Sound", systemImage: "speaker.wave.2") }
            AboutSettingsView()
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: ui(460))
        .scaledControls()
    }
}

struct TerminalSettingsView: View {
    @AppStorage(TerminalDefaults.fontNameKey) private var fontName = TerminalDefaults.defaultFontName
    @AppStorage(TerminalDefaults.fontSizeKey) private var fontSize = TerminalDefaults.defaultFontSize
    @AppStorage(TerminalDefaults.thinStrokesKey) private var thinStrokes = true
    @AppStorage(TerminalDefaults.fontWeightKey) private var fontWeight = TerminalDefaults.defaultFontWeight
    @AppStorage(TerminalDefaults.lineSpacingKey) private var lineSpacing = TerminalDefaults.defaultLineSpacing
    @AppStorage("terminal.mouseReporting") private var mouseReporting = true
    @AppStorage("terminal.copyOnSelect") private var copyOnSelect = true
    @AppStorage(TerminalDefaults.optionAsAltKey) private var optionAsAlt = TerminalOptionAsAlt.both
    @AppStorage(TerminalDefaults.tabLayoutKey) private var tabLayout = true
    @AppStorage(TerminalThemeID.defaultsKey) private var themeID = TerminalThemeID.default

    @State private var importMessage: String?
    @State private var importSucceeded = false
    @State private var showingThemes = false

    private var selectedTheme: GhosttyThemeDefinition? { TerminalThemeLibrary.definition(for: themeID) }

    private let families = TerminalDefaults.monospacedFamilies()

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

                Picker("Font", selection: $fontName) {
                    Text("System Mono (SF Mono)").tag("")
                    Divider()
                    ForEach(families, id: \.self) { family in
                        Text(family).tag(family)
                    }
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

                let weights = TerminalDefaults.availableWeights(for: fontName)
                Picker("Weight", selection: Binding(
                    // A weight the chosen font lacks shows, and draws, as Regular.
                    get: { weights.first { abs($0 - fontWeight) < 0.01 } ?? TerminalDefaults.regularFontWeight },
                    set: { fontWeight = $0 }
                )) {
                    ForEach(weights.isEmpty ? [TerminalDefaults.regularFontWeight] : weights, id: \.self) { weight in
                        Text(weightName(weight)).tag(weight)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(weights.count < 2)
                .help("Only the weights this font has.")

                HStack {
                    Slider(value: $lineSpacing, in: 1.0...1.4, step: 0.05) {
                        Text("Line spacing")
                    }
                    Text(String(format: "%.0f%%", lineSpacing * 100))
                        .font(.system(size: ui(11.5)).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: ui(52), alignment: .trailing)
                }

                Toggle(isOn: $thinStrokes) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Thin strokes")
                        Text("Turns off extra font thickening in the terminal, which can make agent output — especially Claude Code's bold text — look heavy and smudged.")
                            .font(.system(size: ui(10.5)))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Toggle(isOn: $mouseReporting) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Mouse reporting")
                        Text("Forwards clicks to TUI apps that ask for them, while a drag still selects text. Turn off to keep clicks local too — Shift-drag selects either way.")
                            .font(.system(size: ui(10.5)))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Toggle(isOn: $copyOnSelect) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Copy on select")
                        Text("Copies text to the clipboard as soon as you finish selecting it with the mouse, like herdr's copy_on_select.")
                            .font(.system(size: ui(10.5)))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Toggle(isOn: Binding(
                    get: { optionAsAlt == .both },
                    set: { optionAsAlt = $0 ? .both : .off }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Use Option as Meta key")
                        Text("Option chords like ⌥B and ⌥F reach the terminal as Esc sequences. Turn off if your keyboard layout types characters with Option, like ⌥L for @ on a German layout.")
                            .font(.system(size: ui(10.5)))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Toggle(isOn: $tabLayout) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Show every pane of the selected tab")
                        Text("When a herdr tab is split, lay its panes out like the herdr TUI does and attach to each one. Off shows one pane at a time.")
                            .font(.system(size: ui(10.5)))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(spacing: ui(10)) {
                    Button("Reset to Defaults") {
                        fontName = TerminalDefaults.defaultFontName
                        fontSize = TerminalDefaults.defaultFontSize
                        fontWeight = TerminalDefaults.defaultFontWeight
                        lineSpacing = TerminalDefaults.defaultLineSpacing
                        thinStrokes = true
                        mouseReporting = true
                        copyOnSelect = true
                        optionAsAlt = .both
                        themeID = TerminalThemeID.default
                        importMessage = nil
                    }
                    Button("Import from Ghostty…") { importFromGhostty() }
                        .help("Reads font-family, font-size and theme from ~/.config/ghostty/config. A one-time copy — Goat's settings stay in charge afterward.")
                }

                if let importMessage {
                    Text(importMessage)
                        .font(.system(size: ui(10.5)))
                        .foregroundStyle(importSucceeded ? Color.secondary : Color.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            // Outside the Form: its two-column layout has no label for these
            // rows and would indent them by the whole label column.
            VStack(alignment: .leading, spacing: ui(6)) {
                Text("Preview")
                    .font(.system(size: ui(11)))
                    .foregroundStyle(.secondary)
                Text("❯ herdr agent attach w1:p1 — ABC 0123 {}")
                    .font(Font(TerminalDefaults.font(name: fontName, size: ui(fontSize), weight: fontWeight)))
                    .foregroundStyle(selectedTheme.map { Color(nsColor: $0.foregroundColor) } ?? Theme.defaultTerminalForeground)
                    .lineLimit(1)
                    .padding(ui(8))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.terminalBackground, in: RoundedRectangle(cornerRadius: ui(6)))
            }
        }
        .padding(ui(20))
    }

    private func weightName(_ weight: Double) -> String {
        if weight < TerminalDefaults.regularFontWeight { return "Light" }
        if weight > TerminalDefaults.regularFontWeight { return "Medium" }
        return "Regular"
    }

    /// One-time import of the terminal font from `~/.config/ghostty/config`, so a
    /// Ghostty user isn't jarred by a different face (#73). Only the family and
    /// size are copied; herdrm's settings own everything from then on.
    private func importFromGhostty() {
        guard let config = GhosttyConfigImporter.load() else {
            importSucceeded = false
            importMessage = "No Ghostty config found at ~/.config/ghostty/config."
            return
        }
        var applied: [String] = []
        var skipped: [String] = []

        if let family = config.fontFamily {
            let normalized = family.lowercased().replacingOccurrences(of: " ", with: "")
            if normalized == "sfmono" || normalized == "sfmono-regular" {
                // macOS doesn't expose SF Mono as a pickable family; it is
                // the empty selection.
                fontName = ""
                applied.append("font System Mono (SF Mono)")
            } else if let resolved = TerminalDefaults.resolveFamily(family) {
                fontName = resolved
                applied.append("font \(resolved)")
            } else {
                skipped.append("font “\(family)” isn't installed")
            }
        }
        if let size = config.fontSize {
            let clamped = min(max(size, 9), 22)
            fontSize = clamped
            applied.append(String(format: "size %.1f pt", clamped))
        }
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if let name = config.themeName(dark: dark) {
            if let id = TerminalThemeLibrary.id(forGhosttyThemeNamed: name) {
                themeID = id
                applied.append("theme \(name)")
            } else {
                skipped.append("theme “\(name)” wasn't found")
            }
        }

        if applied.isEmpty && skipped.isEmpty {
            importSucceeded = false
            importMessage = "Ghostty config has no font or theme settings to import."
        } else if applied.isEmpty {
            importSucceeded = false
            importMessage = "Couldn't import: " + skipped.joined(separator: "; ") + "."
        } else {
            importSucceeded = true
            var message = "Imported " + applied.joined(separator: ", ")
            if !skipped.isEmpty { message += " (skipped: " + skipped.joined(separator: "; ") + ")" }
            importMessage = message + "."
        }
    }
}

struct AppearanceSettingsView: View {
    @AppStorage("app.theme") private var themePreference = "system"
    @AppStorage(SidebarDefaults.statusSymbolsKey) private var statusSymbols = false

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
            Text("Sidebar, tabs, sheets and terminals together. ⌘+, ⌘− and ⌘0 change it too.")
                .font(.system(size: ui(11)))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Text("The terminal's default theme follows the app theme. Pick another in Terminal settings.")
                .font(.system(size: ui(11)))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle(isOn: $statusSymbols) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Use herdr status symbols")
                    Text("Mark agents the way herdr's sidebar does: × needs input, ◐ working, ✓ done and not yet read, ○ idle, · unknown.")
                        .font(.system(size: ui(10.5)))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityIdentifier("settings.statusSymbols")
        }
        .padding(ui(20))
    }
}

struct SoundSettingsView: View {
    @AppStorage(AgentSound.key) private var sound = true

    var body: some View {
        Form {
            Toggle("Play a sound when an agent finishes or needs input", isOn: $sound)
            Text("Goat sends no macOS notifications. With Droppy installed, the alerts show in the notch.")
                .font(.system(size: ui(11)))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(ui(20))
    }
}

struct AboutSettingsView: View {
    var body: some View {
        Form {
            HStack(spacing: ui(12)) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().interpolation(.high)
                    .frame(width: ui(64), height: ui(64))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: ui(2)) {
                    Text(verbatim: "Goat").font(.system(size: ui(20), weight: .semibold))
                    Text("Version \(AboutGoat.version)")
                        .font(.system(size: ui(11.5)))
                        .foregroundStyle(.secondary)
                }
            }
            Text(AboutGoat.credits)
                .font(.system(size: ui(11.5)))
                .foregroundStyle(.secondary)
                .tint(Theme.accent)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(ui(20))
    }
}
