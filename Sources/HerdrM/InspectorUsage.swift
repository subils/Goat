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

    /// The strip: a bar is a row's pill turned upright (`Aster.rowHeight` thick), this far
    /// from the card's sides and foot, the rows' own gap between the two.
    static var stripInset: CGFloat { ui(6) }
    static var barGap: CGFloat { Aster.rowPitch - Aster.rowHeight }
    static var stripWidth: CGFloat { Aster.rowHeight + 2 * stripInset }
    /// Turning into or out of the strip, the arriving text waits this long, until the
    /// pill has mostly taken its new shape.
    static var textDelay: Double { 0.14 * Motion.slowMotion }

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

/// The whole Usage card: its title bar and the two pills, or, as the panel's only card
/// beside the terminal, a narrow strip of two upright bars filling its height
/// (`TileLayout.strip`). One view for both, so going from one to the other is a morph on
/// the cards' spring: each pill keeps its thickness and turns a quarter, lengthening into
/// its half of the strip; the title fades and the ✕ glides to the strip's top.
struct InspectorUsageCard<Header: View>: View {
    let usage: ClaudeUsage?
    /// Drawn as the narrow strip.
    let strip: Bool
    /// The card's size, as tiled: the pills are placed from it.
    let size: CGSize
    /// The title bar (its own ✕ hidden: the card draws the one that moves).
    let header: Header
    let close: () -> Void
    @State private var hovered = false

    var body: some View {
        // On the minute, as the reset times are: "2h 7m" turns to "2h 6m" when the clock
        // does. A TimelineView only ticks while it is on screen.
        TimelineView(.everyMinute) { context in
            // The entry's date is the minute's start, up to a minute ago: use the clock.
            let now = max(context.date, Date())
            let stale = usage?.isStale(now: now) ?? false
            let updated = stale ? updatedText(now: now) : ""
            ZStack(alignment: .topLeading) {
                Color.clear
                Group {
                    pill(0, short: "5h", window: usage?.fiveHour?.at(now), now: now, updated: updated)
                    pill(1, short: "Week", window: usage?.week?.at(now), now: now, updated: updated)
                }
                .opacity(stale ? 0.5 : 1)
                .animation(Motion.quick, value: stale)
                InspectorCardButton(systemName: "xmark", help: "Close; the title bar puts it back", action: close)
                    .opacity(hovered ? 1 : 0.55)
                    .hoverFade(hovered)
                    .position(closeCentre)
                    .accessibilityIdentifier("inspector.usage.close")
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .overlay(alignment: .topLeading) {
                // Laid out at a card's width even in the strip, so it never reflows while
                // it fades: the card clips it.
                header
                    .frame(width: max(size.width, ui(200)), alignment: .leading)
                    .animation(strip ? Motion.quick : Motion.quick.delay(UsageMetrics.textDelay)) { $0.opacity(strip ? 0 : 1) }
                    .allowsHitTesting(!strip)
                    .accessibilityHidden(strip)
            }
            .help(strip ? "" : updated)
        }
        // As the other cards' headers: the ✕ comes up with the pointer over the title bar,
        // over the whole strip when it is one.
        .onContinuousHover { phase in
            switch phase {
            case .active(let point): hovered = strip || point.y <= InspectorMetrics.headerHeight
            case .ended: hovered = false
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Usage")
    }

    private var closeCentre: CGPoint {
        // In the title bar: its trailing padding and half the button. In the strip: centred.
        CGPoint(x: strip ? size.width / 2 : size.width - ui(6) - ui(11), y: InspectorMetrics.headerHeight / 2)
    }

    /// Pill `index`: a row's pill, or upright in the strip, placed by its centre, so its
    /// size and place are the spring's values and it reshapes with the card around it.
    private func pill(_ index: Int, short: String, window: ClaudeUsage.Window?, now: Date, updated: String) -> some View {
        let thickness = Aster.rowHeight
        let length: CGFloat
        let centre: CGPoint
        if strip {
            let top = InspectorMetrics.headerHeight
            let room = size.height - top - UsageMetrics.stripInset
            length = max(thickness, (room - UsageMetrics.barGap) / 2)
            centre = CGPoint(x: size.width / 2, y: top + CGFloat(index) * (length + UsageMetrics.barGap) + length / 2)
        } else {
            length = max(thickness, size.width - 2 * InspectorMetrics.rowInset)
            centre = CGPoint(x: size.width / 2,
                             y: InspectorMetrics.headerHeight + CGFloat(index) * Aster.rowPitch + Aster.rowPitch / 2)
        }
        let size = strip ? CGSize(width: thickness, height: length) : CGSize(width: length, height: thickness)
        return UsagePill(short: short, window: window, now: now, strip: strip, size: size, updated: updated)
            .frame(width: size.width, height: size.height)
            .position(centre)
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
    /// "5h" or "Week"; "limit" follows it, except in the strip.
    let short: String
    /// Nil while Claude hasn't reported this limit.
    let window: ClaudeUsage.Window?
    let now: Date
    /// Upright: filled from the foot, its text a quarter turn back (read upwards, like a
    /// book's spine), "limit" left out.
    var strip = false
    /// The pill as placed: `Aster.rowHeight` thick either way.
    let size: CGSize
    /// "Last updated N min ago" when the figures are stale, for the strip's tooltip.
    var updated = ""

    private var label: String { "\(short) limit" }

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
        let length = strip ? size.height : size.width
        ZStack(alignment: .bottomLeading) {
            shape.fill(Theme.itemWashSelected)
            // From the left, or from the foot: one rectangle whose size springs, so turning
            // into the strip reshapes it rather than redrawing it.
            Rectangle()
                .fill(fill)
                .frame(width: strip ? size.width : size.width * fraction, height: strip ? size.height * fraction : size.height)
                .animation(Motion.quick, value: level)
            // Each way of reading has its own text, laid out at its own length: the one
            // leaving fades at once, the one arriving once the pill has mostly turned.
            line(full: true, length: length)
                // Too long for the pill mid-change, it runs off its far end, never its start.
                .frame(width: size.width, height: size.height, alignment: .leading)
                .animation(strip ? Motion.quick : Motion.quick.delay(UsageMetrics.textDelay)) { $0.opacity(strip ? 0 : 1) }
            line(full: false, length: length)
                .frame(width: size.height, height: size.width, alignment: .leading)
                .rotationEffect(.degrees(-90))
                .frame(width: size.width, height: size.height)
                .animation(strip ? Motion.quick.delay(UsageMetrics.textDelay) : Motion.quick) { $0.opacity(strip ? 1 : 0) }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .contentShape(shape)
        .help(strip ? stripHelp : absoluteReset)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityValue(Text(verbatim: accessibilityValue))
    }

    /// The label, the percentage and the reset along `length`. Never truncated while the
    /// pill reshapes: too short, it overflows, clipped by the pill, as it fades.
    private func line(full: Bool, length: CGFloat) -> some View {
        HStack(spacing: ui(6)) {
            Text(verbatim: full ? label : short)
                .font(.system(size: InspectorMetrics.title))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .fixedSize()
            if let window {
                Text(verbatim: InspectorUsage.percent(window.percent))
                    .font(.system(size: InspectorMetrics.title))
                    .foregroundStyle(percentColor)
                    .monospacedDigit()
                    .fixedSize()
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
                .fixedSize()
                // A new minute replaces the text; no cross-fade of two times.
                .contentTransition(.identity)
        }
        .padding(.leading, Aster.iconLeading)
        .padding(.trailing, ui(10))
    }

    /// The strip's tooltip says what its short labels leave out: "5h limit: 34% used",
    /// the exact reset, and how old stale figures are.
    private var stripHelp: String {
        guard let window else { return "\(label): not reported yet" }
        let lines = ["\(label): \(InspectorUsage.percent(window.percent)) used", absoluteReset, updated]
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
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
