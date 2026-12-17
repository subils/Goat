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
            footer
        }
        .frame(width: width)
        .background(VisualEffectView(material: .sidebar).ignoresSafeArea())
    }

    // MARK: - Footer (devices)

    /// Every device, shown directly: its icon and a connection dot, its name on
    /// hover, Edit and Remove on right-click. + adds one; Settings sits at the end.
    private var footer: some View {
        HStack(spacing: ui(2)) {
            ForEach(model.devices) { device in
                DeviceFooterItem(device: device, connection: model.session(device.id).connection)
                    .contextMenu {
                        if !device.isLocal {
                            Button(String(localized: "Edit \(device.name)…")) {
                                model.deviceToEdit = device
                            }
                            Button(String(localized: "Remove \(device.name)"), role: .destructive) {
                                model.removeDevice(device)
                            }
                        }
                    }
            }
            SidebarHeaderButton(systemName: "plus", title: "Add Device…") {
                model.showAddDevice = true
            }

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
}

/// One device in the sidebar footer: its icon with the connection dot.
struct DeviceFooterItem: View {
    let device: Device
    let connection: ConnectionState

    private var dotColor: Color {
        switch connection {
        case .connected: return Theme.success
        case .connecting: return Theme.warning
        case .failed: return Theme.danger
        case .idle: return Theme.textGhost
        }
    }

    var body: some View {
        DeviceIcon(osID: device.osID, isLocal: device.isLocal, size: ui(14))
            .foregroundStyle(Theme.textSecondary)
            .frame(width: ui(26), height: ui(26))
            .overlay(alignment: .bottomTrailing) {
                Circle()
                    .fill(dotColor)
                    .frame(width: ui(6), height: ui(6))
                    .padding(ui(4))
            }
            .contentShape(Rectangle())
            .help("\(device.name) · \(device.subtitle)")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: device.name))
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
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: ui(13)))
                .foregroundStyle(Theme.textTertiary)
                .frame(width: ui(26), height: ui(26))
                .background(
                    RoundedRectangle(cornerRadius: ui(7))
                        .fill(hovered ? AnyShapeStyle(Theme.itemWash) : AnyShapeStyle(.clear))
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

