import AppKit

/// What "About Goat" and Settings › About say. HerdrM's licence asks that its terms go
/// with every copy; the credit is ours to give.
enum AboutGoat {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    static var credits: AttributedString {
        var text = AttributedString(localized: "A modified version of HerdrM 0.7.4, by missuo, with a design inspired by Herdr. Free for noncommercial use under the PolyForm Noncommercial License 1.0.0.")
        for (name, url) in [
            ("HerdrM", "https://github.com/missuo/herdrm"),
            ("PolyForm Noncommercial License", "https://polyformproject.org/licenses/noncommercial/1.0.0"),
        ] {
            if let range = text.range(of: name) { text[range].link = URL(string: url) }
        }
        // After "HerdrM", which starts the same way.
        if let range = text.range(of: "Herdr", options: .backwards) { text[range].link = URL(string: "https://herdr.dev") }
        return text
    }

    /// The standard panel: the app's icon, name and version, then the credits.
    @MainActor
    static func show() {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let credits = NSMutableAttributedString(attributedString: NSAttributedString(credits))
        credits.addAttributes(
            [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: style],
            range: NSRange(location: 0, length: credits.length)
        )
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits, .version: ""])
        NSApp.activate()
    }
}
