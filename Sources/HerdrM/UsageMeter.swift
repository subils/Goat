import Foundation
import SwiftUI

// Local addition (not upstream): the Claude subscription's usage, out of Claude's
// terminal footer and into the sidebar's foot. A Claude Code mod (outside this repo)
// writes `~/Library/Application Support/HerdrM/claude-usage.json` with an atomic rename;
// Goat watches the folder (no polling) and shows nothing while there is no file (API-key
// users, or the mod not installed).

/// What the file says. Lenient: unknown keys are ignored, a percent may be a whole number
/// or not, a missing or unreadable window is just not shown.
struct ClaudeUsage: Equatable {
    struct Window: Equatable {
        let percent: Double
        let resetsAt: Date?

        /// As of `date`: a window past its reset time is back at 0.
        func at(_ date: Date) -> Window {
            guard let resetsAt, resetsAt <= date else { return self }
            return Window(percent: 0, resetsAt: nil)
        }
    }
    let fiveHour: Window?
    let week: Window?

    var isEmpty: Bool { fiveHour == nil && week == nil }

    static func decode(_ data: Data) -> ClaudeUsage? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func window(_ key: String) -> Window? {
            guard let item = object[key] as? [String: Any],
                  let percent = (item["percent"] as? NSNumber)?.doubleValue
                    ?? (item["percent"] as? String).flatMap(Double.init)
            else { return nil }
            return Window(percent: min(max(percent, 0), 100), resetsAt: (item["resetsAt"] as? String).flatMap(date))
        }
        let usage = ClaudeUsage(fiveHour: window("fiveHour"), week: window("week"))
        return usage.isEmpty ? nil : usage
    }

    private static func date(_ text: String) -> Date? {
        let plain = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text) ?? plain.date(from: text)
    }
}

/// Watches the file. One for the app; the sidebar's meter reads it.
@MainActor
final class ClaudeUsageWatcher: ObservableObject {
    static let shared = ClaudeUsageWatcher()

    @Published private(set) var usage: ClaudeUsage?
    private var source: DispatchSourceFileSystemObject?
    private var fixed = false

    static var fileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HerdrM", isDirectory: true)
            .appendingPathComponent("claude-usage.json")
    }

    /// Starts once. The folder is watched, not the file: an atomic rename replaces the file,
    /// and a watch on the old one would go quiet.
    func start() {
        guard source == nil, !fixed else { return }
        reload()
        let folder = Self.fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let watch = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .rename, .delete], queue: .main
        )
        watch.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.reload() } }
        watch.setCancelHandler { close(descriptor) }
        watch.resume()
        source = watch
    }

    private func reload() {
        let read = (try? Data(contentsOf: Self.fileURL)).flatMap(ClaudeUsage.decode)
        if read != usage { usage = read }
    }

    /// For the offscreen renders: fixed figures, no file.
    func show(_ usage: ClaudeUsage?) {
        fixed = true
        source?.cancel()
        source = nil
        self.usage = usage
    }
}

/// "5h" and "Week" side by side above the bottom bar: a label, a hairline bar and the
/// percentage. Grey up to 75 %, the accent past it, a warm orange past 90 %. The reset
/// time is in the tooltip. No card: drawn as the sidebar is.
struct UsageMeter: View {
    @ObservedObject var watcher = ClaudeUsageWatcher.shared

    var body: some View {
        Group {
            if let usage = watcher.usage {
                // Once a minute, so a window whose reset time has passed shows 0 % (as the mod
                // does) and the tooltip's countdown stays right, before the file changes.
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    HStack(spacing: ui(14)) {
                        if let window = usage.fiveHour {
                            UsageGauge(label: "5h", window: window.at(context.date), now: context.date)
                        }
                        if let window = usage.week {
                            UsageGauge(label: "Week", window: window.at(context.date), now: context.date)
                        }
                    }
                }
                .padding(.horizontal, Aster.labelLeading)
                .padding(.top, ui(10))
                .padding(.bottom, ui(2))
                .transition(.opacity)
            }
        }
        .animation(Motion.quick, value: watcher.usage == nil)
        .onAppear { watcher.start() }
    }
}

private struct UsageGauge: View {
    let label: LocalizedStringKey
    let window: ClaudeUsage.Window
    let now: Date

    private var fill: Color {
        if window.percent >= 90 { return Color(nsColor: .systemOrange) }
        if window.percent >= 75 { return Theme.accent }
        return Theme.sidebarLabel
    }

    var body: some View {
        HStack(spacing: ui(6)) {
            Text(label)
                .foregroundStyle(Theme.sidebarDetail)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.sidebarFaint.opacity(0.45))
                    Capsule().fill(fill)
                        .frame(width: max(ui(2), proxy.size.width * window.percent / 100))
                }
            }
            .frame(height: ui(2.5))
            .animation(Motion.move, value: window.percent)
            .animation(Motion.quick, value: fill)
            Text(verbatim: "\(Int(window.percent.rounded()))%")
                .monospacedDigit()
                .foregroundStyle(window.percent >= 90 ? Theme.needsInputText : Theme.sidebarDetail)
                .contentTransition(.numericText(value: window.percent))
                .animation(Motion.move, value: window.percent)
                .frame(minWidth: ui(28), alignment: .trailing)
        }
        .font(.system(size: ui(10.5), weight: .medium))
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .help(resetText)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(verbatim: "\(Int(window.percent.rounded())) percent. \(resetText)"))
    }

    private var resetText: String {
        guard let at = window.resetsAt else { return "" }
        let minutes = max(0, Int(at.timeIntervalSince(now) / 60))
        if minutes < 60 { return String(localized: "Resets in \(minutes)m") }
        let hours = minutes / 60
        if hours < 48 { return String(localized: "Resets in \(hours)h \(minutes % 60)m") }
        return String(localized: "Resets in \(hours / 24)d \(hours % 24)h")
    }
}
