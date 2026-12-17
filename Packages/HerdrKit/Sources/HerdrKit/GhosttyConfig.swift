import Foundation

/// The colors of a Ghostty theme file (`~/.config/ghostty/themes/<name>`, the
/// iTerm2-Color-Schemes `ghostty/` exports): the same `key = value` syntax as the
/// config, limited to color keys. Colors are stored as lowercase six-digit hex
/// without `#`, the form libghostty-spm's theme catalog uses.
public struct GhosttyThemeColors: Sendable, Equatable {
    public var background: String
    public var foreground: String
    public var cursorColor: String?
    public var cursorText: String?
    public var selectionBackground: String?
    public var selectionForeground: String?
    public var palette: [Int: String]

    public init(
        background: String,
        foreground: String,
        cursorColor: String? = nil,
        cursorText: String? = nil,
        selectionBackground: String? = nil,
        selectionForeground: String? = nil,
        palette: [Int: String] = [:]
    ) {
        self.background = background
        self.foreground = foreground
        self.cursorColor = cursorColor
        self.cursorText = cursorText
        self.selectionBackground = selectionBackground
        self.selectionForeground = selectionForeground
        self.palette = palette
    }

    /// Parses a theme file. Unknown keys, comments and colors that aren't hex
    /// (Ghostty also takes X11 names) are skipped; nil when the file sets no
    /// background or no foreground, since then it isn't a usable theme.
    public static func parse(_ text: String) -> GhosttyThemeColors? {
        var background: String?
        var foreground: String?
        var cursorColor: String?
        var cursorText: String?
        var selectionBackground: String?
        var selectionForeground: String?
        var palette: [Int: String] = [:]
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#"),
                  let equals = line.firstIndex(of: "=")
            else { continue }
            let key = line[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            let value = GhosttyConfigImporter.unquote(
                line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            )
            if key == "palette" {
                // `palette = 4=#5555ff`
                let entry = value.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if entry.count == 2, let index = Int(entry[0]), (0...255).contains(index),
                   let color = hexColor(entry[1]) {
                    palette[index] = color
                }
                continue
            }
            guard let color = hexColor(value) else { continue }
            switch key {
            case "background": background = color
            case "foreground": foreground = color
            case "cursor-color": cursorColor = color
            case "cursor-text": cursorText = color
            case "selection-background": selectionBackground = color
            case "selection-foreground": selectionForeground = color
            default: break
            }
        }
        guard let background, let foreground else { return nil }
        return GhosttyThemeColors(
            background: background,
            foreground: foreground,
            cursorColor: cursorColor,
            cursorText: cursorText,
            selectionBackground: selectionBackground,
            selectionForeground: selectionForeground,
            palette: palette
        )
    }

    /// `#RRGGBB`, `RRGGBB` or `#RGB` → `rrggbb`; nil for anything else.
    static func hexColor(_ raw: String) -> String? {
        var hex = raw.hasPrefix("#") ? String(raw.dropFirst()) : raw
        guard hex.allSatisfy(\.isHexDigit) else { return nil }
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6 else { return nil }
        return hex.lowercased()
    }
}

/// Value quoting shared with Ghostty's `key = value` syntax. Goat no longer imports
/// Ghostty's config; only its theme files are read.
public enum GhosttyConfigImporter {
    static func unquote(_ value: String) -> String {
        guard value.count >= 2 else { return value }
        let quotes: [Character] = ["\"", "'"]
        if let first = value.first, quotes.contains(first), value.last == first {
            return String(value.dropFirst().dropLast())
        }
        return value
    }
}
