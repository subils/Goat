import AppKit
import HerdrKit
import SwiftUI

struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        // Drawn without blending, the sidebar material is the system's opaque
        // sidebar color (the one Finder shows in a background window). Blending
        // let a white window behind HerdrM lift the dark sidebar from gray ~42
        // to ~81, where the section text and header buttons wash out.
        view.state = .inactive
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
    }
}

struct SidebarView: View {
    @ObservedObject var model: AppModel
    @Binding var collapsed: Bool
    var width: CGFloat = SidebarWidth.defaultWidth
    /// Whether the footer shows the usage row (View ▸ Show Agent Usage).
    /// Off by default: on, it runs provider commands on the selected device.
    @AppStorage(UsageDefaults.showKey) private var showsUsageStats = false
    @AppStorage(UsageDefaults.agentsKey) private var usageAgents = UsageDefaults.defaultAgents
    @State private var deviceButtonHovered = false

    var body: some View {
        VStack(spacing: 0) {
            // Traffic lights and the collapse toggle, on the tab labels' line.
            HStack(spacing: ui(2)) {
                Spacer()
                TitlebarIconButton(systemName: "sidebar.left", help: "Hide Sidebar (⌘B)") {
                    collapsed = true
                }
            }
            .padding(.horizontal, ui(8))
            .onTitlebarLine()
            .windowTitlebarInteraction()

            workspaceSections
            Rectangle().fill(Theme.hairline).frame(height: 1)

            Spacer(minLength: 0)
            if showsUsageStats, let device = model.usageDevice {
                Rectangle().fill(Theme.hairline).frame(height: 1)
                // Reads the selected device only — turning the row on never
                // means reads on every configured host.
                SidebarUsageRow(
                    usage: model.usage,
                    device: device,
                    providers: UsageDefaults.providers(from: usageAgents)
                )
                .padding(.horizontal, ui(6))
                // The row sizes to its content; without explicit clearance
                // its edges would sit flush against the hairlines.
                .padding(.vertical, ui(6))
                Rectangle().fill(Theme.hairline).frame(height: 1)
            }
            footer
        }
        .frame(width: width)
        .background(VisualEffectView(material: .sidebar).ignoresSafeArea())
    }

    // MARK: - Footer (device filter)

    /// The device card: the device's icon beside its name. Clicking switches
    /// devices. Settings sits beside it.
    private var footer: some View {
        HStack(spacing: ui(6)) {
            Button {
                model.showDevicePanel.toggle()
            } label: {
                HStack(spacing: ui(8)) {
                    Group {
                        if let device = model.filteredDevice {
                            DeviceIcon(osID: device.osID, isLocal: device.isLocal, size: ui(15))
                        } else {
                            Image(systemName: "square.stack.3d.up")
                                .font(.system(size: ui(15)))
                        }
                    }
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: ui(20))
                    Text(model.filteredDevice?.name ?? "All Devices")
                        .font(.system(size: ui(12.5), weight: .medium))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .layoutPriority(1)
                    Circle()
                        .fill(connectionDotColor)
                        .frame(width: ui(6), height: ui(6))
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: ui(8.5), weight: .semibold))
                        .foregroundStyle(Theme.textGhost)
                }
                .padding(.horizontal, ui(8))
                .frame(height: ui(28))
                .contentShape(RoundedRectangle(cornerRadius: ui(7)))
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: ui(7))
                    .fill(deviceButtonHovered || model.showDevicePanel
                          ? AnyShapeStyle(Theme.itemWashSelected)
                          : AnyShapeStyle(.clear))
            )
            .animation(.easeOut(duration: 0.15), value: deviceButtonHovered)
            .onHover { deviceButtonHovered = $0 }
            .help(String(localized: "Switch device"))
            .accessibilityLabel(model.filteredDevice?.name ?? String(localized: "All Devices"))
            .accessibilityIdentifier("sidebar.deviceCard")
            // The card takes the width its name needs before the spacer does;
            // only a name too long for the sidebar is shortened.
            .layoutPriority(1)

            Spacer(minLength: 0)

            SettingsLink {
                Image(systemName: "gearshape")
                    .font(.system(size: ui(12.5)))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: ui(26), height: ui(26))
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .accessibilityLabel(Text("Settings"))
        }
        .padding(.horizontal, ui(8))
        .frame(height: SidebarFooterMetrics.height)
    }

    private var connectionDotColor: Color {
        switch model.connection {
        case .connected: return Theme.success
        case .connecting: return Theme.warning
        case .failed: return Theme.danger
        case .idle: return Theme.textGhost
        }
    }
}

enum SidebarDefaults {
    /// Status marks as herdr's own symbols (× ◐ ✓ ○ ·) instead of the
    /// spinner and unread dot.
    static let statusSymbolsKey = "sidebar.statusSymbols"
    /// Leading inset per level of the pane tree.
    static var indentWidth: CGFloat { ui(14) }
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
                .foregroundStyle(Theme.textTertiary)
                .frame(width: ui(26), height: ui(26))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .focusEffectDisabled()
    }
}

/// Small icon button that sits in the titlebar strip.
struct TitlebarIconButton: View {
    let systemName: String
    let help: LocalizedStringKey
    /// A toggle that is on: accent glyph on a wash, so the state reads at a glance.
    var active = false
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: ui(13)))
                .foregroundStyle(active ? Theme.accent : Theme.textTertiary)
                .frame(width: ui(26), height: ui(26))
                .background(
                    RoundedRectangle(cornerRadius: ui(7))
                        .fill(hovered || active ? AnyShapeStyle(Theme.itemWash) : AnyShapeStyle(.clear))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .help(help)
        // Without it VoiceOver reads the symbol's own name ("Gear Shape").
        .accessibilityLabel(Text(help))
    }
}

/// Custom device switcher popover, matching the DeviceSwitcher design artboard:
/// two-line device rows with OS icon, status dot, and a check on the current device.
struct DevicePopover: View {
    @ObservedObject var model: AppModel
    @Binding var isPresented: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("DEVICES")
                .font(.system(size: ui(10.5), weight: .medium))
                .kerning(0.3)
                .foregroundStyle(Theme.textTertiary)
                .padding(.horizontal, ui(9))
                .frame(height: ui(24), alignment: .leading)

            // aggregate view across every connected device
            Button {
                isPresented = false
                model.setDeviceFilter(nil)
            } label: {
                HStack(spacing: ui(9)) {
                    Image(systemName: "square.stack.3d.up")
                        .font(.system(size: ui(13)))
                        .foregroundStyle(model.deviceFilter == nil ? Theme.text : Theme.textSecondary)
                        .frame(width: ui(16))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("All Devices")
                            .font(.system(size: ui(13)))
                            .foregroundStyle(Theme.text)
                        Text(String(localized: "\(model.devices.count) devices · \(connectedCount) connected"))
                            .font(.system(size: ui(11)))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    Spacer(minLength: 0)
                    if model.deviceFilter == nil {
                        Image(systemName: "checkmark")
                            .font(.system(size: ui(11), weight: .bold))
                            .foregroundStyle(Theme.text)
                    }
                }
                .padding(.horizontal, ui(9))
                .frame(height: ui(42))
                .contentShape(Rectangle())
            }
            .buttonStyle(SidebarRowButtonStyle(selected: model.deviceFilter == nil))

            ForEach(model.devices) { device in
                DevicePopoverRow(
                    device: device,
                    isActive: device.id == model.deviceFilter,
                    connection: model.session(device.id).connection
                ) {
                    isPresented = false
                    model.setDeviceFilter(device.id)
                }
                .contextMenu {
                    if !device.isLocal {
                        Button(String(localized: "Edit \(device.name)…")) {
                            isPresented = false
                            model.deviceToEdit = device
                        }
                        Button(String(localized: "Remove \(device.name)"), role: .destructive) {
                            isPresented = false
                            model.removeDevice(device)
                        }
                    }
                }
            }

            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 1)
                .padding(.vertical, ui(4))
                .padding(.horizontal, ui(6))

            actionRow(icon: "plus", label: "Add Device…") {
                isPresented = false
                model.showAddDevice = true
            }
        }
        .padding(ui(5))
        .frame(width: ui(252))
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: ui(10)))
        .overlay(
            RoundedRectangle(cornerRadius: ui(10))
                .strokeBorder(Theme.hairline, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.25), radius: ui(18), y: 8)
    }

    private var connectedCount: Int {
        model.devices.filter {
            if case .connected = model.session($0.id).connection { return true }
            return false
        }.count
    }

    private func actionRow(icon: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: ui(9)) {
                Image(systemName: icon)
                    .font(.system(size: ui(11.5)))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: ui(16))
                Text(label)
                    .font(.system(size: ui(13)))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
            }
            .padding(.horizontal, ui(9))
            .frame(height: ui(30))
            .contentShape(Rectangle())
        }
        .buttonStyle(SidebarRowButtonStyle())
    }
}

struct DevicePopoverRow: View {
    let device: Device
    let isActive: Bool
    let connection: ConnectionState
    let action: () -> Void
    @State private var hovered = false

    private var dotColor: Color {
        switch connection {
        case .connected: return Theme.success
        case .connecting: return Theme.warning
        case .failed: return Theme.danger
        case .idle: return Theme.textGhost
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: ui(9)) {
                DeviceIcon(osID: device.osID, isLocal: device.isLocal, size: ui(13))
                    .foregroundStyle(isActive ? Theme.text : Theme.textSecondary)
                    .frame(width: ui(16))
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: ui(6)) {
                        Text(device.name)
                            .font(.system(size: ui(13)))
                            .foregroundStyle(Theme.text)
                        Circle()
                            .fill(dotColor)
                            .frame(width: ui(6), height: ui(6))
                    }
                    Text(device.localizedSubtitle)
                        .font(.system(size: ui(11)))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if isActive {
                    Image(systemName: "checkmark")
                        .font(.system(size: ui(11), weight: .bold))
                        .foregroundStyle(Theme.text)
                }
            }
            .padding(.horizontal, ui(9))
            .frame(height: ui(42))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(
            RoundedRectangle(cornerRadius: ui(6))
                .fill(hovered || isActive ? AnyShapeStyle(Theme.itemWashSelected) : AnyShapeStyle(.clear))
        )
        .onHover { hovered = $0 }
    }
}

struct SidebarRowButtonStyle: ButtonStyle {
    var selected: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: ui(7))
                    .fill(selected || configuration.isPressed ? AnyShapeStyle(Theme.itemWashSelected) : AnyShapeStyle(.clear))
            )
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

