import AppKit
import HerdrKit
import SwiftUI

struct SidebarView: View {
    @ObservedObject var model: AppModel
    @Binding var collapsed: Bool
    var width: CGFloat = SidebarWidth.defaultWidth

    var body: some View {
        VStack(spacing: 0) {
            // The traffic lights' row; the sidebar button lies over it (RootView), so it
            // doesn't slide away with the sidebar: it drops onto the tabs' line instead.
            Color.clear
                .frame(height: Aster.tilesTop)
                .windowTitlebarInteraction()

            SidebarSearchBar(model: model)
                .padding(.horizontal, Aster.sideInset)
                .padding(.bottom, Aster.tileGap)

            workspaceSections

            Spacer(minLength: 0)
            footer
        }
        .frame(width: width)
    }

    // MARK: - Footer: Settings, the machines, add a machine

    /// Aster's bottom bar. Settings at the left, a button per machine in the middle (this
    /// Mac, then the SSH servers), switched as Aster switches profiles, and + to add one.
    private var footer: some View {
        HStack(spacing: 0) {
            SettingsLink {
                Image(systemName: "gearshape")
                    .font(.system(size: ui(13), weight: .medium))
                    .foregroundStyle(Theme.sidebarText.opacity(0.85))
                    .frame(width: ui(28), height: ui(28))
                    .contentShape(Rectangle())
            }
            .buttonStyle(AsterIconButtonStyle())
            .focusEffectDisabled()
            .help("Settings (⌘,)")
            .accessibilityLabel(Text("Settings"))
            .frame(width: ui(48))

            Spacer(minLength: 0)
            HStack(spacing: ui(5.4)) {
                ForEach(model.devices) { device in
                    MachineButton(device: device, model: model)
                }
            }
            Spacer(minLength: 0)

            Button { model.showAddDevice = true } label: {
                Image(systemName: "plus")
                    .font(.system(size: ui(13)))
                    .foregroundStyle(Theme.sidebarText.opacity(0.75))
                    .frame(width: ui(28), height: ui(28))
                    .contentShape(Rectangle())
            }
            .buttonStyle(AsterIconButtonStyle())
            .focusEffectDisabled()
            .help("Add Machine…")
            .accessibilityLabel("Add Machine")
            .frame(width: ui(60))
        }
        .frame(height: Aster.footerHeight)
    }
}

/// The search bar over the pinned tiles: a click opens ⌘K's palette, as the shortcut does.
/// Drawn as the tiles (their fill, radius and press), its glass in the rows' icon column.
struct SidebarSearchBar: View {
    @ObservedObject var model: AppModel
    @State private var hovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Aster.tileRadius, style: .continuous)
        // The palette open keeps the bar lit, as an icon button that is on.
        let lit = hovered || model.showSearch
        Button { model.toggleSearch() } label: {
            HStack(spacing: Aster.iconGap) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: ui(12), weight: .medium))
                    .frame(width: Aster.iconBox, height: Aster.iconBox)
                Text("Search")
                    .font(.system(size: ui(13)))
                Spacer(minLength: ui(8))
                Text(verbatim: "⌘K")
                    .font(.system(size: ui(11.5)))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Theme.sidebarLabel)
            .padding(.leading, Aster.iconLeading)
            .padding(.trailing, ui(10))
            .frame(maxWidth: .infinity, minHeight: Aster.searchBarHeight, maxHeight: Aster.searchBarHeight)
            .background(shape.fill(lit ? Theme.tileHover : Theme.tile).hoverFade(lit))
            .contentShape(shape)
        }
        .buttonStyle(TileButtonStyle())
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .help("Search (⌘K)")
        .accessibilityLabel("Search")
        .accessibilityHint("Searches agents, terminals and spaces. Command K.")
        .accessibilityIdentifier("sidebar.search")
    }
}

enum SidebarDefaults {
    /// Status marks as herdr's own symbols (× ◐ ✓ ○ ·) instead of the
    /// spinner and unread dot.
}

/// The small "new" button at the right end of a section header. `title` is the tooltip
/// and what VoiceOver reads (an icon alone is read by its symbol name).
struct SidebarHeaderButton: View {
    let systemName: String
    let title: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // The section title's color: ghost gray was under 2.2:1 on the sidebar.
            Image(systemName: systemName)
                .font(.system(size: ui(13)))
                .foregroundStyle(Theme.sidebarLabel)
                .frame(width: ui(26), height: ui(26))
                .contentShape(Rectangle())
        }
        .buttonStyle(AsterIconButtonStyle())
        .help(title)
        .accessibilityLabel(title)
        .focusEffectDisabled()
    }
}

/// Small icon button that sits in the titlebar strip.
struct TitlebarIconButton: View {
    let systemName: String
    let help: LocalizedStringKey
    let action: () -> Void
    /// Back or Forward with nowhere to go: dimmed, no hover (`AsterIconButtonStyle`).
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: ui(13)))
                .foregroundStyle(Theme.textTertiary)
                .opacity(isEnabled ? 1 : 0.4)
                .animation(Motion.quick, value: isEnabled)
                .frame(width: ui(26), height: ui(26))
                .contentShape(Rectangle())
        }
        .buttonStyle(AsterIconButtonStyle())
        .focusEffectDisabled()
        .help(help)
        // Without it VoiceOver reads the symbol's own name ("Gear Shape").
        .accessibilityLabel(Text(help))
    }
}

struct SpinnerView: View {
    let color: Color
    @State private var spinning = false

    var body: some View {
        Circle()
            .trim(from: 0.12, to: 1)
            .stroke(color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            .rotationEffect(.degrees(spinning ? 360 : 0))
            .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: spinning)
            .onAppear { spinning = true }
    }
}


/// One machine in the bottom bar, with a dot in its state's colour when it is not
/// connected. A click shows what it is and, for a server, Edit and Remove: no context menu.
private struct MachineButton: View {
    let device: Device
    @ObservedObject var model: AppModel
    @State private var showing = false

    var body: some View {
        let connection = model.session(device.id).connection
        let connected: Bool = { if case .connected = connection { true } else { false } }()
        Button { showing.toggle() } label: {
            DeviceIcon(osID: device.osID, isLocal: device.isLocal, size: ui(12))
                .foregroundStyle(Theme.sidebarText.opacity(connected || device.isLocal ? 0.85 : 0.45))
                .frame(width: ui(21.6), height: ui(21.6))
                .background(Circle().fill(showing ? Theme.rowPill : .clear))
                .overlay(alignment: .bottomTrailing) {
                    if !connected, !device.isLocal {
                        Circle().fill(dot(connection)).frame(width: ui(5), height: ui(5))
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(AsterIconButtonStyle(radius: nil))
        .focusEffectDisabled()
        .help(device.isLocal ? device.name : "\(device.name) · \(device.subtitle)")
        .accessibilityLabel(Text(verbatim: device.name))
        .popover(isPresented: $showing, arrowEdge: .top) {
            MachineCard(device: device, connection: connection, model: model) { showing = false }
        }
    }

    private func dot(_ connection: ConnectionState) -> Color {
        switch connection {
        case .connected: return Theme.success
        case .connecting: return Theme.warning
        case .failed: return Theme.danger
        case .idle: return Theme.textGhost
        }
    }
}

/// What a machine is, and what can be done with it.
private struct MachineCard: View {
    let device: Device
    let connection: ConnectionState
    @ObservedObject var model: AppModel
    let close: () -> Void

    private var state: String {
        switch connection {
        case .connected: return String(localized: "Connected")
        case .connecting: return String(localized: "Connecting…")
        case .failed: return String(localized: "Not connected")
        case .idle: return String(localized: "Not connected")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ui(10)) {
            HStack(spacing: ui(10)) {
                DeviceIcon(osID: device.osID, isLocal: device.isLocal, size: ui(16))
                    .foregroundStyle(Theme.text)
                VStack(alignment: .leading, spacing: ui(2)) {
                    Text(verbatim: device.name)
                        .font(.system(size: ui(13), weight: .medium))
                        .foregroundStyle(Theme.text)
                    Text(device.isLocal ? state : "\(device.subtitle) · \(state)")
                        .font(.system(size: ui(11.5)))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            if !device.isLocal {
                HStack(spacing: ui(8)) {
                    if case .failed = connection {
                        Button("Reconnect") { model.reconnectFailedDevices(); close() }
                    }
                    Button("Edit…") { close(); model.deviceToEdit = device }
                    Spacer(minLength: ui(12))
                    Button("Remove", role: .destructive) { close(); model.removeDevice(device) }
                }
                .controlSize(.small)
            }
        }
        .padding(ui(14))
        .frame(minWidth: ui(220), alignment: .leading)
    }
}
