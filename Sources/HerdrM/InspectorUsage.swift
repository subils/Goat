import HerdrKit
import SwiftUI

// Local addition (not upstream): the Usage card, under Agents. The Claude subscription's
// 5-hour and weekly use (HerdrKit `ClaudeUsage`, from the goat-panel mod's file), one pill
// per limit in the sidebar's own shape: a row's pill (`Aster.rowHeight`, `rowRadius`) on
// the card's neutral selected fill, painted from the left as far as the limit is used, the
// name and the percentage inside it on the left and the time to the reset on the right.
// Neutral until a limit is nearly used up, then a soft orange, then a soft red. It
// redraws once a minute, on the minute, and only while it is on screen; figures nobody
// has refreshed for ten minutes are dimmed.

enum UsageMetrics {
    static var bottom: CGFloat { ui(4) }

    /// The card's height stacked with other cards: its title bar and two rows. Fixed, so
    /// the column never moves when a figure changes.
    static var cardHeight: CGFloat {
        InspectorMetrics.headerHeight + 2 * Aster.rowPitch + bottom
    }
}

enum InspectorUsage {
    /// The title bar's note while the card is folded: both figures, so folding loses nothing.
    static func summary(_ usage: ClaudeUsage?, now: Date = Date()) -> String? {
        guard let usage else { return nil }
        let parts = [usage.fiveHour, usage.week].compactMap { $0.map { percent($0.at(now).percent) } }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func percent(_ value: Double) -> String { "\(Int(value.rounded()))%" }
}

struct InspectorUsageBody: View {
    let usage: ClaudeUsage?

    var body: some View {
        // On the minute, as the reset times are: "2h 7m" turns to "2h 6m" when the clock
        // does. A TimelineView only ticks while it is on screen.
        TimelineView(.everyMinute) { context in
            // The entry's date is the minute's start, up to a minute ago: use the clock.
            let now = max(context.date, Date())
            let stale = usage?.isStale(now: now) ?? false
            VStack(spacing: 0) {
                UsagePill(label: "5h limit", window: usage?.fiveHour?.at(now), now: now)
                UsagePill(label: "Week limit", window: usage?.week?.at(now), now: now)
            }
            .padding(.horizontal, InspectorMetrics.rowInset)
            .padding(.bottom, UsageMetrics.bottom)
            .opacity(stale ? 0.5 : 1)
            .animation(Motion.quick, value: stale)
            .help(stale ? updatedText(now: now) : "")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Usage")
    }

    private func updatedText(now: Date) -> String {
        guard let updatedAt = usage?.updatedAt else { return "" }
        let minutes = Int(now.timeIntervalSince(updatedAt) / 60)
        if minutes < 120 { return "Last updated \(minutes) min ago" }
        return "Last updated \(updatedAt.formatted(date: .abbreviated, time: .shortened))"
    }
}

/// One limit: the sidebar row's pill, filled from the left as far as it is used.
private struct UsagePill: View {
    let label: LocalizedStringKey
    /// Nil while Claude hasn't reported this limit.
    let window: ClaudeUsage.Window?
    let now: Date

    private var fraction: Double { min(max((window?.percent ?? 0) / 100, 0), 1) }
    private var level: ClaudeUsage.Level { window?.level ?? .normal }

    /// A soft tint, never a solid block: a deeper neutral, then orange, then red.
    private var fill: Color {
        switch level {
        case .normal: Theme.itemWash
        case .high: Color(nsColor: .systemOrange).opacity(0.22)
        case .critical: Theme.danger.opacity(0.24)
        }
    }

    private var percentColor: Color {
        switch level {
        case .normal: Theme.textTertiary
        case .high: Theme.needsInputText
        case .critical: Theme.dangerText
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Aster.rowRadius, style: .continuous)
        HStack(spacing: ui(6)) {
            Text(label)
                .font(.system(size: InspectorMetrics.title))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .fixedSize()
            if let window {
                Text(verbatim: InspectorUsage.percent(window.percent))
                    .font(.system(size: InspectorMetrics.title))
                    .foregroundStyle(percentColor)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: window.percent))
                    .animation(Motion.move, value: window.percent)
                    .animation(Motion.quick, value: level)
            }
            Spacer(minLength: ui(6))
            Text(verbatim: window == nil ? String(localized: "Not reported") : ClaudeUsage.resetText(window?.resetsAt, now: now) ?? "")
                .font(.system(size: InspectorMetrics.detail))
                .foregroundStyle(Theme.textTertiary)
                .monospacedDigit()
                .lineLimit(1)
                // A new minute replaces the text; no cross-fade of two times.
                .contentTransition(.identity)
        }
        .padding(.leading, Aster.iconLeading)
        .padding(.trailing, ui(10))
        .frame(height: Aster.rowHeight)
        .background {
            ZStack(alignment: .leading) {
                shape.fill(Theme.itemWashSelected)
                GeometryReader { proxy in
                    Rectangle()
                        .fill(fill)
                        .frame(width: proxy.size.width * fraction)
                        .animation(Motion.move, value: fraction)
                        .animation(Motion.quick, value: level)
                }
                .clipShape(shape)
            }
        }
        .frame(height: Aster.rowPitch)
        .help(absoluteReset)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(verbatim: accessibilityValue))
    }

    /// The exact moment, for the tooltip: "Resets Thursday at 08:00".
    private var absoluteReset: String {
        guard let at = window?.resetsAt, at > now else { return "" }
        let time = at.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDate(at, inSameDayAs: now)
            ? "Resets at \(time)" : "Resets \(at.formatted(.dateTime.weekday(.wide))) at \(time)"
    }

    private var accessibilityValue: String {
        guard let window else { return String(localized: "Not reported yet") }
        let used = "\(Int(window.percent.rounded())) percent used"
        return ClaudeUsage.resetText(window.resetsAt, now: now).map { "\(used). Resets in \($0)" } ?? used
    }
}
