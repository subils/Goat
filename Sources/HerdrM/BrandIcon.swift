import AppKit
import HerdrKit
import SwiftUI

/// Renders a bundled SVG brand icon (Codex from LobeHub; Apple and Linux from Simple
/// Icons). Mono ones render as template images so they tint like SF Symbols.
struct BrandIcon: View {
    let resource: String
    var size: CGFloat = ui(12)
    var fallbackSystemName: String = "terminal"

    var body: some View {
        if let image = BrandIconLoader.image(named: resource) {
            // Color variants keep their brand colors; mono ones tint like SF Symbols.
            Image(nsImage: image)
                .resizable()
                .renderingMode(resource.hasSuffix("-color") ? .original : .template)
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: fallbackSystemName)
                .font(.system(size: size - 1))
        }
    }
}

enum BrandIconLoader {
    private static var cache: [String: NSImage?] = [:]
    private static let lock = NSLock()

    static func image(named name: String) -> NSImage? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[name] { return cached }
        var loaded: NSImage?
        if let url = Bundle.main.url(forResource: name, withExtension: "svg"),
           let image = NSImage(contentsOf: url) {
            image.isTemplate = !name.hasSuffix("-color")
            loaded = image
        }
        cache[name] = loaded
        return loaded
    }

    /// The bundled icon for a herdr agent kind: only Codex has one (Claude is drawn
    /// as its creature, other kinds get a generic terminal).
    static func agentIcon(for kind: String) -> String? {
        let normalized = kind.lowercased().replacingOccurrences(of: "_", with: "-")
        return normalized == "codex" || normalized.hasPrefix("codex-") ? "codex-color" : nil
    }

    /// The bundled icon for a sniffed OS id: Apple for macOS, Tux for any Linux
    /// distribution ("ubuntu", "debian", …), nil for anything else.
    static func osIcon(for osID: String?) -> String? {
        guard let os = osID?.lowercased(), !os.isEmpty else { return nil }
        if os == "macos" || os == "darwin" { return "apple" }
        return os.contains("bsd") ? nil : "linux"
    }
}

/// Small tinted chip naming the device a row belongs to. Each device gets a
/// stable distinct color, so identical OS icons (two Macs) stay tellable apart.
struct DeviceChip: View {
    let device: Device

    private var shortName: String {
        device.name.count > 12 ? String(device.name.prefix(11)) + "…" : device.name
    }

    var body: some View {
        let tint = Theme.deviceTint(device)
        HStack(spacing: ui(3)) {
            DeviceIcon(osID: device.osID, isLocal: device.isLocal, size: ui(8))
            Text(shortName)
                .font(.system(size: ui(9), weight: .medium))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, ui(4))
        .frame(height: ui(15))
        .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: ui(4)))
        .fixedSize()
        .help(device.name)
    }
}

/// Device icon: sniffed-OS brand mark, falling back to a generic machine symbol.
struct DeviceIcon: View {
    let osID: String?
    let isLocal: Bool
    var size: CGFloat = ui(12)

    var body: some View {
        if let resource = BrandIconLoader.osIcon(for: osID) {
            BrandIcon(resource: resource, size: size)
        } else {
            Image(systemName: isLocal ? "laptopcomputer" : "desktopcomputer")
                .font(.system(size: size - 0.5))
        }
    }
}
