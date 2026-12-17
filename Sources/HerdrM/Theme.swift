import AppKit
import HerdrKit
import SwiftUI

/// Design tokens from the herdrm design canvas (waku-derived), light/dark adaptive.
enum Theme {
    private static func dynamic(_ light: NSColor, _ dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }

    private static func hex(_ value: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: alpha
        )
    }

    // text ramp
    static let text = dynamic(hex(0x242424), hex(0xE2E2E2))
    static let textSecondary = dynamic(hex(0x666666), hex(0xA3A3A3))
    // 4.5:1 at least on the cards (F7F7F7 / 1E1E1E), the bar and the palette.
    static let textTertiary = dynamic(hex(0x6B6B6B), hex(0x9A9A9A))
    static let textGhost = dynamic(hex(0xA4A4A4), hex(0x575757))

    // accent + status
    /// Local change: the blue of macOS's default buttons instead of upstream's
    /// terracotta. Fixed: `.systemBlue` is lighter on macOS 27, and
    /// `.controlAccentColor` would follow the accent set in System Settings.
    static let accent = dynamic(hex(0x007AFF), hex(0x007AFF))
    static let accentWash = dynamic(hex(0x007AFF, alpha: 0.12), hex(0x007AFF, alpha: 0.18))
    static let working = dynamic(hex(0x2563EB), hex(0x3B82F6))
    static let success = dynamic(hex(0x2FA35F), hex(0x62C987))
    static let warning = dynamic(hex(0xB8862E), hex(0xE0B36A))
    static let danger = dynamic(hex(0xC94F44), hex(0xE2726A))
    // The states as text, 4.5:1 on the cards and the bar. Their icons keep the vivid
    // colours above; in dark these are the same.
    static let needsInputText = dynamic(hex(0xB25000), NSColor.systemOrange)
    static let workingText = dynamic(hex(0x8F6414), hex(0xE0B36A))
    static let doneText = dynamic(hex(0x1B7842), hex(0x62C987))

    // surfaces
    static let itemWash = dynamic(hex(0x141414, alpha: 0.06), hex(0xF0F0F0, alpha: 0.06))
    static let itemWashSelected = dynamic(hex(0x141414, alpha: 0.07), hex(0xF0F0F0, alpha: 0.07))
    /// The card's colour, which the terminal's default palette shares (Aster's #F7F7F7).
    static let contentBackground = dynamic(hex(0xF7F7F7), hex(0x1E1E1E))
    /// The terminal's own background, so padding and overlays around it match:
    /// the selected theme's (issue #77), or HerdrM's light/dark default.
    static var terminalBackground: Color {
        TerminalThemeLibrary.selected.map { Color(nsColor: $0.backgroundColor) } ?? defaultTerminalBackground
    }
    /// HerdrM's own terminal palette background and text (TerminalDefaults' hexes).
    static let defaultTerminalBackground = dynamic(hex(0xF7F7F7), hex(0x1E1E1E))
    static let defaultTerminalForeground = dynamic(hex(0x3A3A3A), hex(0xD6D6D6))
    static let historyPreviewBackground = dynamic(hex(0xE9E9E9), hex(0x2A2A2A))
    static let statusBarBackground = dynamic(hex(0xF1F1F2), hex(0x141416))
    /// The opaque sidebar's colour, for a row lifted over the others.
    static let sidebarSolid = dynamic(hex(0xF0F0F0), hex(0x282828))
    static let sidebarBorder = dynamic(hex(0xD9D9D9), hex(0x292929))
    static let hairline = dynamic(hex(0x000000, alpha: 0.08), hex(0xFFFFFF, alpha: 0.06))

    // Aster's look (AsterChrome.swift): over the window's material.
    // Floating cards, Aster's content card: the terminal's card, each pane of a split, and
    // any panel that floats over the window's material (`floatingCard()`). One look for all.
    static let floatingCard = contentBackground
    static let cardEdge = dynamic(hex(0x000000, alpha: 0.05), hex(0xFFFFFF, alpha: 0.07))
    static let cardShadow = dynamic(hex(0x000000, alpha: 0.06), hex(0x000000, alpha: 0.25))
    static var cardRadius: CGFloat { Aster.cardRadius }
    static var cardShadowRadius: CGFloat { ui(1.5) }
    static var cardShadowY: CGFloat { ui(0.5) }
    /// Between two cards, and between a card and the window's edge.
    static var cardGap: CGFloat { Aster.cardInset }
    /// The selected row's light pill, and a row under the pointer.
    static let rowPill = dynamic(hex(0xFFFFFF, alpha: 0.42), hex(0xFFFFFF, alpha: 0.11))
    static let rowPillShadow = dynamic(hex(0x000000, alpha: 0.06), hex(0x000000, alpha: 0))
    static let rowHover = dynamic(hex(0xFFFFFF, alpha: 0.22), hex(0xFFFFFF, alpha: 0.06))
    /// The two pinned tiles: white, see-through, a step above the veil.
    static let tile = dynamic(hex(0xFFFFFF, alpha: 0.5), hex(0xFFFFFF, alpha: 0.10))
    static let tileHover = dynamic(hex(0xFFFFFF, alpha: 0.66), hex(0xFFFFFF, alpha: 0.15))
    /// Sidebar text: titles, section labels and what is said after a title.
    static let sidebarText = dynamic(hex(0x1D1D1F), hex(0xFFFFFF, alpha: 0.88))
    // Text on the material and on a selected row's pill keeps 4.5:1 (ContrastTests):
    // black 55 % at least in light, white 65 % in dark, measured on the veiled material.
    static let sidebarLabel = dynamic(hex(0x000000, alpha: 0.56), hex(0xFFFFFF, alpha: 0.66))
    static let sidebarDetail = dynamic(hex(0x000000, alpha: 0.56), hex(0xFFFFFF, alpha: 0.66))
    /// Lines and glyphs that decorate (tree branches, the Idle chevron), never text.
    static let sidebarFaint = dynamic(hex(0x000000, alpha: 0.26), hex(0xFFFFFF, alpha: 0.30))
    /// A row being pressed, over whatever it shows.
    static let rowPress = dynamic(hex(0x000000, alpha: 0.06), hex(0xFFFFFF, alpha: 0.06))
    // Icon buttons, as Aster's: a wash on hover, a deeper one while pressed or when on.
    static let controlHover = dynamic(hex(0x000000, alpha: 0.05), hex(0xFFFFFF, alpha: 0.07))
    static let controlOn = dynamic(hex(0x000000, alpha: 0.11), hex(0xFFFFFF, alpha: 0.12))
    static let controlPress = dynamic(hex(0x000000, alpha: 0.14), hex(0xFFFFFF, alpha: 0.17))
    /// The top bar's pill (one tab, or the selected one of several).
    static let barPill = dynamic(hex(0xFAFAFA), hex(0x2A2A2A))
    static let barPillEdge = dynamic(hex(0x000000, alpha: 0.08), hex(0xFFFFFF, alpha: 0.08))
    /// ⌘K, Aster's palette.
    static let palette = dynamic(hex(0xFDFDFD), hex(0x2A2A2C))
    static let paletteEdge = dynamic(hex(0x000000, alpha: 0.09), hex(0xFFFFFF, alpha: 0.10))
    static let paletteShadow = dynamic(hex(0x000000, alpha: 0.10), hex(0x000000, alpha: 0.45))
    static let paletteSelection = dynamic(hex(0x000000, alpha: 0.085), hex(0xFFFFFF, alpha: 0.09))

    /// Distinct tints for device chips (deliberately avoids the status colors).
    static let devicePalette: [Color] = [
        dynamic(hex(0x7C3AED), hex(0x8B5CF6)),  // violet
        dynamic(hex(0x0D9488), hex(0x14B8A6)),  // teal
        dynamic(hex(0xBE185D), hex(0xEC4899)),  // magenta
        dynamic(hex(0x4338CA), hex(0x818CF8)),  // indigo
        dynamic(hex(0x92640C), hex(0xC9964A)),  // bronze
    ]

    /// Stable per-device tint; Local stays neutral.
    static func deviceTint(_ device: Device) -> Color {
        if device.isLocal { return textSecondary }
        let sum = device.id.uuidString.utf8.reduce(0) { $0 &+ Int($1) }
        return devicePalette[sum % devicePalette.count]
    }
}

/// Codex-style conversation marks: spinner while running, a filled unread
/// dot after a finish you have not opened, nothing once you have looked.
/// With Settings › Appearance › *herdr status symbols* on, herdr's own
/// symbols instead (× ◐ ✓ ○ ·), as its sidebar draws them.
struct AgentStatusGlyph: View {
    let status: AgentStatus
    var unreadDone: Bool = false
    @AppStorage(SidebarDefaults.statusSymbolsKey) private var symbols = false

    /// herdr's symbol for a status, as `status_icon` picks it in its
    /// "distinct symbols" style. A finish counts as done until it is read,
    /// the way herdr keeps done until you view the pane; then it is idle.
    static func herdrSymbol(_ status: AgentStatus, unreadDone: Bool) -> (symbol: String, color: Color) {
        switch status {
        case .blocked: return ("×", Theme.warning)
        case .working: return ("◐", Theme.working)
        case .done, .idle, .unknown:
            if unreadDone { return ("✓", Theme.success) }
            return status == .unknown ? ("·", Theme.textGhost) : ("○", Theme.textTertiary)
        }
    }

    var body: some View {
        if symbols {
            let mark = Self.herdrSymbol(status, unreadDone: unreadDone)
            Text(verbatim: mark.symbol)
                .font(.system(size: ui(12), weight: .semibold))
                .foregroundStyle(mark.color)
                .frame(width: ui(12), height: ui(12))
                .accessibilityHidden(true)
        } else {
            codexMark
        }
    }

    @ViewBuilder private var codexMark: some View {
        switch status {
        case .working:
            SpinnerView(color: Theme.working)
                .frame(width: ui(12), height: ui(12))
        case .blocked:
            Image(systemName: "exclamationmark.circle")
                .font(.system(size: ui(11), weight: .semibold))
                .foregroundStyle(Theme.warning)
        case .done, .idle, .unknown:
            if unreadDone {
                Circle()
                    .fill(Theme.working)
                    .frame(width: ui(7), height: ui(7))
            }
        }
    }
}
