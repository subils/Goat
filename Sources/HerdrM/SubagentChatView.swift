import HerdrKit
import SwiftUI

// Local addition (not upstream): a subagent's conversation as a chat, in its own
// floating card beside Claude's terminal. What it was asked, what it answers, and its tool calls folded to one line
// per run that opens on a click. It follows the agent live while it works.

struct SubagentChatView: View {
    let agent: ClaudeAgentSummary?
    let items: [ClaudeChatItem]
    var folded = false
    /// Nil when it can't fold: it isn't stacked with an open card.
    var fold: (() -> Void)? = nil
    /// Back to the plain Claude Code view: the terminal alone, with the keyboard in it.
    let showInClaude: () -> Void
    let close: () -> Void

    private static let bottom = "chat.bottom"

    /// A spinning step already says it's at work.
    private var stepRunning: Bool {
        if case .steps(let steps)? = items.last?.kind { return steps.contains { $0.state == .running } }
        return false
    }

    /// Who answers: its kind ("fork", "Explore"), or just "Agent".
    private var speaker: String {
        guard let kind = agent?.kind, kind != "general-purpose" else { return String(localized: "Agent") }
        return kind
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: ui(16)) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            SubagentChatItemView(item: item, first: index == 0, agentName: speaker)
                        }
                        if agent?.status == .working, !stepRunning {
                            HStack(spacing: ui(7)) {
                                WorkingSpinner(color: Theme.working).frame(width: ui(12), height: ui(12))
                                Text("Working…")
                                    .font(.system(size: InspectorMetrics.detail))
                                    .foregroundStyle(Theme.textTertiary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .padding(.leading, ui(2))
                        }
                        Color.clear.frame(height: 1).id(Self.bottom)
                    }
                    .padding(.horizontal, ui(16))
                    .padding(.top, ui(4))
                    .padding(.bottom, ui(16))
                    .frame(maxWidth: ui(760), alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: items.count) { _, _ in reader.scrollTo(Self.bottom, anchor: .bottom) }
                .overlay {
                    if items.isEmpty {
                        InspectorEmptyState(symbol: "text.bubble", title: "Nothing to read yet", detail: "The chat fills in as the agent works.")
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: agent?.name ?? "Agent"))
        .accessibilityIdentifier("inspector.chat")
    }

    private var header: some View {
        HStack(spacing: ui(9)) {
            InspectorAgentMark(status: agent?.status ?? .stopped)
                .frame(width: InspectorMetrics.glyph, height: InspectorMetrics.glyph)
            VStack(alignment: .leading, spacing: ui(1)) {
                Text(verbatim: agent?.name ?? "Agent")
                    .font(.system(size: InspectorMetrics.title, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                if let agent {
                    TimelineView(.periodic(from: .now, by: agent.status == .working ? 1 : 3600)) { context in
                        Text(verbatim: [agent.kind == "general-purpose" ? nil : agent.kind, InspectorFormat.details(agent, now: context.date, includeStatus: true)]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: InspectorMetrics.detail))
                            .foregroundStyle(Theme.textTertiary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: ui(4))
            if let fold {
                InspectorCardButton(systemName: "chevron.down", help: folded ? "Unfold" : "Fold", action: fold)
                    .rotationEffect(.degrees(folded ? -90 : 0))
            }
            InspectorCardButton(systemName: "terminal", help: "Claude Code view: only the terminal (⌥⌘I)", action: showInClaude)
                .accessibilityIdentifier("inspector.chat.claudeView")
            InspectorCardButton(systemName: "xmark", help: "Close the chat", action: close)
                .accessibilityIdentifier("inspector.chat.close")
        }
        .padding(.leading, ui(14))
        .padding(.trailing, ui(8))
        .frame(height: InspectorMetrics.headerHeight)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { fold?() }
    }
}

struct SubagentChatItemView: View {
    let item: ClaudeChatItem
    let first: Bool
    let agentName: String

    var body: some View {
        switch item.kind {
        case .prompt(let text):
            SubagentPromptBubble(text: text, label: first ? "Task from main" : "Message")
        case .reply(let text):
            VStack(alignment: .leading, spacing: ui(5)) {
                Text(verbatim: agentName)
                    .font(.system(size: InspectorMetrics.caption, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
                ChatMarkdown(text: text)
            }
        case .steps(let steps):
            SubagentStepsRow(steps: steps)
        case .notice(let text):
            HStack {
                Spacer()
                Label(text, systemImage: "pause.circle")
                    .font(.system(size: InspectorMetrics.detail, weight: .medium))
                    .foregroundStyle(Theme.warning)
                    .padding(.horizontal, ui(10))
                    .frame(height: ui(24))
                    .background(Capsule().fill(Theme.itemWash))
                Spacer()
            }
        }
    }
}

/// What the agent was asked. A long brief opens on a click instead of filling the view.
struct SubagentPromptBubble: View {
    let text: String
    let label: LocalizedStringKey
    @State private var expanded = false
    private static let foldedLines = 8

    private var isLong: Bool {
        text.count > 700 || text.split(separator: "\n", omittingEmptySubsequences: false).count > Self.foldedLines
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ui(6)) {
            Text(label)
                .font(.system(size: InspectorMetrics.caption, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
            Text(verbatim: text)
                .font(.system(size: InspectorMetrics.title))
                .foregroundStyle(Theme.text)
                .lineSpacing(ui(2))
                .lineLimit(expanded || !isLong ? nil : Self.foldedLines)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if isLong {
                Button(expanded ? "Show less" : "Show all") { expanded.toggle() }
                    .buttonStyle(.plain)
                    .font(.system(size: InspectorMetrics.detail, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .focusEffectDisabled()
            }
        }
        .padding(.horizontal, ui(12))
        .padding(.vertical, ui(10))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: ui(10), style: .continuous).fill(Theme.itemWash))
    }
}

/// A run of tool calls on one line ("Read TabStrip.swift and 3 more"); a click lists them.
struct SubagentStepsRow: View {
    let steps: [ClaudeToolStep]
    @State private var expanded = false
    @State private var hovered = false

    private var running: Bool { steps.contains { $0.state == .running } }
    private var failed: Int { steps.filter { $0.state == .failed }.count }

    private var summary: String {
        guard let last = steps.last else { return "" }
        let what = last.summary.isEmpty ? last.tool : "\(last.tool) \(last.summary)"
        return steps.count == 1 ? what : String(localized: "\(what) and \(steps.count - 1) more")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ui(4)) {
            Button { expanded.toggle() } label: {
                HStack(spacing: ui(6)) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: ui(9), weight: .semibold))
                        .foregroundStyle(Theme.textGhost)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                    Image(systemName: "wrench.and.screwdriver")
                        .font(.system(size: ui(10.5)))
                        .foregroundStyle(Theme.textTertiary)
                    Text(verbatim: summary)
                        .font(.system(size: InspectorMetrics.detail))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if failed > 0 {
                        Text("\(failed) failed")
                            .font(.system(size: InspectorMetrics.caption, weight: .medium))
                            .foregroundStyle(Theme.danger)
                    }
                    Spacer(minLength: 0)
                    if running { WorkingSpinner(color: Theme.working).frame(width: ui(11), height: ui(11)) }
                }
                .padding(.horizontal, ui(8))
                .frame(height: ui(26))
                .background(
                    RoundedRectangle(cornerRadius: ui(7), style: .continuous)
                        .fill(hovered || expanded ? AnyShapeStyle(Theme.itemWash) : AnyShapeStyle(.clear))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .onHover { hovered = $0 }
            .hoverFade(hovered)
            .accessibilityLabel(Text(verbatim: summary))
            .accessibilityValue(expanded ? Text("Expanded") : Text("Collapsed"))
            .accessibilityIdentifier("inspector.chat.steps")

            if expanded {
                VStack(alignment: .leading, spacing: ui(3)) {
                    ForEach(steps) { step in
                        HStack(alignment: .firstTextBaseline, spacing: ui(6)) {
                            stepMark(step.state)
                            Text(verbatim: step.tool)
                                .font(.system(size: InspectorMetrics.detail, weight: .medium))
                                .foregroundStyle(Theme.textSecondary)
                            Text(verbatim: step.summary)
                                .font(.system(size: InspectorMetrics.detail, design: step.tool == "Bash" ? .monospaced : .default))
                                .foregroundStyle(Theme.textTertiary)
                                .lineLimit(2)
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(.leading, ui(30))
                .padding(.bottom, ui(2))
            }
        }
    }

    @ViewBuilder private func stepMark(_ state: ClaudeToolStep.State) -> some View {
        switch state {
        case .running:
            WorkingSpinner(color: Theme.working).frame(width: ui(9), height: ui(9))
        case .done:
            Image(systemName: "checkmark").font(.system(size: ui(8.5), weight: .bold)).foregroundStyle(Theme.success)
        case .failed:
            Image(systemName: "xmark").font(.system(size: ui(8.5), weight: .bold)).foregroundStyle(Theme.danger)
        }
    }
}

/// Markdown as a chat shows it: inline styles, and fenced code as a block.
struct ChatMarkdown: View {
    let text: String

    private enum Part: Hashable {
        case prose(String)
        case code(String)
    }

    private var parts: [Part] {
        var parts: [Part] = []
        var prose: [Substring] = []
        var code: [Substring]?
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                if let block = code {
                    parts.append(.code(block.joined(separator: "\n")))
                    code = nil
                } else {
                    if !prose.isEmpty { parts.append(.prose(prose.joined(separator: "\n"))); prose = [] }
                    code = []
                }
            } else if code != nil {
                code!.append(line)
            } else {
                prose.append(Self.listItem(line))
            }
        }
        if let code { parts.append(.code(code.joined(separator: "\n"))) }
        if !prose.isEmpty { parts.append(.prose(prose.joined(separator: "\n"))) }
        return parts.filter {
            if case .prose(let text) = $0 { return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            return true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ui(8)) {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                switch part {
                case .prose(let text):
                    Text(Self.inline(text))
                        .font(.system(size: InspectorMetrics.title))
                        .foregroundStyle(Theme.text)
                        .lineSpacing(ui(2.5))
                        .tint(Theme.accent)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                case .code(let code):
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(verbatim: code)
                            .font(.system(size: ui(11.5), design: .monospaced))
                            .foregroundStyle(Theme.text)
                            .textSelection(.enabled)
                            .padding(ui(10))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: ui(8), style: .continuous).fill(Theme.itemWash))
                }
            }
        }
    }

    /// "- item" and "* item" as bullets, "# Title" as plain bold: the inline parser
    /// keeps block syntax as typed.
    static func listItem(_ line: Substring) -> Substring {
        let trimmed = line.drop { $0 == " " }
        let indent = String(repeating: " ", count: line.count - trimmed.count)
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") { return Substring(indent + "•  " + trimmed.dropFirst(2)) }
        if trimmed.hasPrefix("#") {
            let title = trimmed.drop { $0 == "#" }.drop { $0 == " " }
            if !title.isEmpty { return Substring("**\(title)**") }
        }
        return line
    }

    /// Links open on a click only, never by themselves.
    static func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)
        var value = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
        for run in value.runs where run.inlinePresentationIntent?.contains(.code) == true {
            value[run.range].font = .system(size: ui(12), design: .monospaced)
        }
        return value
    }
}
