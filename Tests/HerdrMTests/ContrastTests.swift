import AppKit
import SwiftUI
import XCTest
@testable import herdrm

/// Text keeps 4.5:1 (WCAG AA) against what it is drawn on, in light and dark. The
/// sidebar's backgrounds are the veiled window material at its lightest, measured on the
/// material rendered over a bright and a dark wallpaper, and the selected row's pill on it.
final class ContrastTests: XCTestCase {
    private struct Case { let name: String; let color: Color; let backgrounds: [String: NSColor] }

    private static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    private static func over(_ top: NSColor, _ bottom: NSColor) -> NSColor {
        let t = top.usingColorSpace(.sRGB)!, b = bottom.usingColorSpace(.sRGB)!
        let a = t.alphaComponent
        return NSColor(srgbRed: t.redComponent * a + b.redComponent * (1 - a),
                       green: t.greenComponent * a + b.greenComponent * (1 - a),
                       blue: t.blueComponent * a + b.blueComponent * (1 - a), alpha: 1)
    }

    private static func luminance(_ color: NSColor) -> Double {
        let c = color.usingColorSpace(.sRGB)!
        func lin(_ v: CGFloat) -> Double { let v = Double(v); return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.redComponent) + 0.7152 * lin(c.greenComponent) + 0.0722 * lin(c.blueComponent)
    }

    private static func ratio(_ a: NSColor, _ b: NSColor) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    private static func resolve(_ color: Color, dark: Bool) -> NSColor {
        var out = NSColor.black
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
            out = NSColor(color).usingColorSpace(.sRGB)!
        }
        return out
    }

    private func check(_ dark: Bool) {
        let material = dark ? Self.rgb(0x2B3C48) : Self.rgb(0xE1E9EF)
        let pill = Self.over(Self.resolve(Theme.rowPill, dark: dark), material)
        let sidebar = ["material": material, "selected row": pill]
        let surfaces: [String: NSColor] = dark
            ? ["card": Self.rgb(0x1E1E1E), "bar": Self.rgb(0x282828), "palette": Self.rgb(0x2A2A2C)]
            : ["card": Self.rgb(0xF7F7F7), "bar": Self.rgb(0xF0F0F0), "palette": Self.rgb(0xFDFDFD)]
        let cases = [
            Case(name: "sidebarText", color: Theme.sidebarText, backgrounds: sidebar),
            Case(name: "sidebarLabel", color: Theme.sidebarLabel, backgrounds: sidebar),
            Case(name: "sidebarDetail", color: Theme.sidebarDetail, backgrounds: sidebar),
            Case(name: "text", color: Theme.text, backgrounds: surfaces),
            Case(name: "textSecondary", color: Theme.textSecondary, backgrounds: surfaces),
            Case(name: "textTertiary", color: Theme.textTertiary, backgrounds: surfaces),
            Case(name: "needsInputText", color: Theme.needsInputText, backgrounds: surfaces),
            Case(name: "workingText", color: Theme.workingText, backgrounds: surfaces),
            Case(name: "doneText", color: Theme.doneText, backgrounds: surfaces),
            Case(name: "dangerText", color: Theme.dangerText, backgrounds: surfaces),
        ]
        for item in cases {
            for (where_, background) in item.backgrounds {
                let shown = Self.over(Self.resolve(item.color, dark: dark), background)
                let value = Self.ratio(shown, background)
                XCTAssertGreaterThanOrEqual(value, 4.5, "\(item.name) on the \(where_), \(dark ? "dark" : "light"): \(String(format: "%.2f", value)):1")
            }
        }
    }

    func testTextIsReadableInLight() { check(false) }
    func testTextIsReadableInDark() { check(true) }
}
