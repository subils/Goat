import HerdrKit
import SwiftUI
import UniformTypeIdentifiers

// Local addition (not upstream): the prompt queue's face. A small pill in the bar beside
// the tabs while the agent works (or while prompts wait) and, on a click or ⌘⏎, a slim
// card at the terminal's bottom right: the waiting prompts and a field for the next. Enter in
// the terminal itself is left alone: Claude Code's input box, its menus and permission
// prompts all need it, and Goat can't tell from outside which one has the keyboard.

/// What the pill and the card do, so a picture can show them without an app behind.
struct PromptQueueActions {
    var add: (String) -> Void = { _ in }
    var edit: (UUID, String) -> Void = { _, _ in }
    var remove: (UUID) -> Void = { _ in }
    var move: (UUID, Int) -> Void = { _, _ in }
    var pause: () -> Void = {}
    var resume: () -> Void = {}
    var close: () -> Void = {}
    /// A row is open for editing (true) or no longer (false): the queue holds meanwhile.
    var editing: (Bool) -> Void = { _ in }
}

/// The pill for the agent on screen, in the bar beside the tabs: there whenever the
/// agent works, prompts wait or the card is open. (A pane header shows only when panes
/// share the card, so the bar is the one place it always fits without covering Claude.)
struct PromptQueueBarPill: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var center = PromptQueueCenter.shared

    var body: some View {
        if let entry = model.selectedEntry {
            let key = PromptQueueKey(entry)
            let count = center.count(key)
            let open = center.openKey == key
            if entry.agent.status == .working || count > 0 || open {
                PromptQueuePill(count: count, paused: center.holds[key] == .paused, open: open) { center.toggle(key) }
                    .transition(.opacity)
            }
        }
    }
}

/// The open card, at the bottom right of the terminal area.
struct PromptQueueCardHost: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var center = PromptQueueCenter.shared

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.clear.allowsHitTesting(false)
            if let entry = model.selectedEntry, center.openKey == PromptQueueKey(entry) {
                let key = PromptQueueKey(entry)
                PromptQueueTray(
                    agent: ProgramName.agent(entry.agent.agent), queue: center.queue(key), hold: center.holds[key],
                    working: entry.agent.status == .working,
                    actions: PromptQueueActions(
                        add: { center.add($0, to: key) },
                        edit: { center.edit($0, text: $1, in: key) },
                        remove: { center.remove($0, from: key) },
                        move: { center.move($0, to: $1, in: key) },
                        pause: { center.pause(key) },
                        resume: { center.resume(key) },
                        close: { center.close() },
                        editing: { center.setEditing($0, in: key) }
                    )
                )
                .id(key)
                .padding(.trailing, ui(12))
                .padding(.bottom, ui(12))
                .transition(.opacity.combined(with: .offset(y: ui(6))))
            }
        }
        .animation(Motion.quick, value: center.openKey)
    }
}

/// The pill: "Queue", or how many wait.
struct PromptQueuePill: View {
    let count: Int
    var paused = false
    var open = false
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: ui(5)) {
                Image(systemName: paused ? "pause.fill" : "text.line.last.and.arrowtriangle.forward")
                    .font(.system(size: ui(9.5), weight: .semibold))
                Text(count == 0 ? "Queue" : paused ? "\(count) paused" : "\(count) queued")
                    .font(.system(size: ui(11), weight: .medium))
                    .monospacedDigit()
            }
            .foregroundStyle(count > 0 && !paused ? Theme.accent : Theme.textSecondary)
            .padding(.horizontal, ui(8))
            .frame(height: ui(20))
            .background(Capsule().fill(count > 0 && !paused ? AnyShapeStyle(Theme.accentWash)
                                       : open || hovered ? AnyShapeStyle(Theme.itemWashSelected) : AnyShapeStyle(Theme.itemWash)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .hoverFade(hovered)
        .help("Prompts sent when the agent finishes its turn, one per turn (⌘⏎)")
        .accessibilityIdentifier("promptQueue.pill")
    }
}

/// The card: what waits, and the field for the next one.
struct PromptQueueTray: View {
    let agent: String
    let queue: PromptQueue
    let hold: PromptQueueHold?
    let working: Bool
    let actions: PromptQueueActions
    @State private var draft = ""
    @State private var editing: UUID?
    @State private var editText = ""
    @FocusState private var fieldFocused: Bool
    @FocusState private var editFocused: Bool

    static var width: CGFloat { ui(380) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if !queue.items.isEmpty {
                ScrollView {
                    VStack(spacing: ui(2)) {
                        ForEach(Array(queue.items.enumerated()), id: \.element.id) { index, item in
                            row(item, index: index)
                        }
                    }
                    .padding(.horizontal, ui(6))
                }
                .frame(maxHeight: ui(220))
                .fixedSize(horizontal: false, vertical: true)
            }
            field
        }
        .frame(width: Self.width)
        .floatingCard()
        .shadow(color: Theme.cardShadow, radius: ui(10), y: ui(4))
        .onAppear { fieldFocused = true }
        .onChange(of: editing) { _, id in actions.editing(id != nil) }
        .onDisappear { if editing != nil { actions.editing(false) } }
        .onExitCommand(perform: actions.close)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("promptQueue.tray")
    }

    // MARK: Parts

    private var header: some View {
        HStack(spacing: ui(7)) {
            Circle().fill(stateColor).frame(width: ui(6), height: ui(6))
            Text(stateText)
                .font(.system(size: InspectorMetrics.detail, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: ui(4))
            if !queue.items.isEmpty {
                switch hold {
                case .paused:
                    PromptQueueTextButton(title: "Resume", action: actions.resume)
                case .typing:
                    PromptQueueTextButton(title: "Send anyway", action: actions.resume)
                        .help("The text in the terminal will go along with the next prompt")
                default:
                    PromptQueueTextButton(title: "Pause", action: actions.pause)
                }
            }
            InspectorCardButton(systemName: "xmark", help: "Close (esc)", action: actions.close)
        }
        .padding(.leading, ui(12))
        .padding(.trailing, ui(6))
        .frame(height: ui(34))
    }

    private var stateText: String {
        switch hold {
        case .paused: return String(localized: "Paused")
        case .needsInput: return String(localized: "Waiting: \(agent) is asking you something")
        case .typing: return String(localized: "Waiting: you're typing in the terminal")
        case .unknown: return String(localized: "Waiting for the agent")
        case .editing: return String(localized: "Waiting while you edit")
        case nil:
            if queue.items.isEmpty { return working ? String(localized: "Sent when \(agent) finishes this turn") : String(localized: "Sent in a moment") }
            return working ? String(localized: "Next goes when \(agent) finishes this turn") : String(localized: "Sending in a moment")
        }
    }

    private var stateColor: Color {
        switch hold {
        case .paused, .unknown, .editing: Theme.textTertiary
        case .needsInput, .typing: AgentGroup.needsInput.color
        case nil: working ? Theme.working : AgentGroup.done.color
        }
    }

    private func row(_ item: QueuedPrompt, index: Int) -> some View {
        PromptQueueRow(
            item: item, index: index, editing: editing == item.id, editText: $editText, editFocused: $editFocused,
            startEdit: {
                editText = item.text
                editing = item.id
                editFocused = true
            },
            commitEdit: {
                actions.edit(item.id, editText)
                editing = nil
                fieldFocused = true
            },
            remove: { actions.remove(item.id) }
        )
        .draggable(item.id.uuidString)
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first.flatMap(UUID.init(uuidString:)) else { return false }
            actions.move(id, index)
            return true
        }
    }

    private var field: some View {
        HStack(alignment: .bottom, spacing: ui(8)) {
            TextField("Queue a prompt for after this turn", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: ui(12.5)))
                .lineLimit(1...6)
                .focused($fieldFocused)
                .onSubmit(submit)
                .dropDestination(for: URL.self) { urls, _ in
                    // Files as paths, as dropping them on the terminal does.
                    let paths = urls.filter(\.isFileURL).map { $0.path.contains(" ") ? "\"\($0.path)\"" : $0.path }
                    guard !paths.isEmpty else { return false }
                    draft += (draft.isEmpty || draft.hasSuffix(" ") ? "" : " ") + paths.joined(separator: " ")
                    return true
                }
                .accessibilityIdentifier("promptQueue.field")
            Text(verbatim: "⏎")
                .font(.system(size: InspectorMetrics.caption, weight: .medium))
                .foregroundStyle(draft.isEmpty ? Theme.textGhost : Theme.accent)
                .padding(.bottom, ui(1))
                .help("Return queues it; ⌥Return starts a new line")
        }
        .padding(.horizontal, ui(12))
        .padding(.vertical, ui(9))
        .background(Theme.itemWash.opacity(0.6))
    }

    private func submit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        actions.add(text)
        draft = ""
        fieldFocused = true
    }
}

private struct PromptQueueRow: View {
    let item: QueuedPrompt
    let index: Int
    let editing: Bool
    @Binding var editText: String
    var editFocused: FocusState<Bool>.Binding
    let startEdit: () -> Void
    let commitEdit: () -> Void
    let remove: () -> Void
    @State private var hovered = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: ui(8)) {
            Text(verbatim: "\(index + 1)")
                .font(.system(size: InspectorMetrics.caption, weight: .semibold).monospacedDigit())
                .foregroundStyle(index == 0 ? Theme.accent : Theme.textTertiary)
                .frame(width: ui(14), alignment: .trailing)
            if editing {
                TextField("", text: $editText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: ui(12.5)))
                    .lineLimit(1...8)
                    .focused(editFocused)
                    .onSubmit(commitEdit)
                    .onChange(of: editFocused.wrappedValue) { _, focused in if !focused { commitEdit() } }
            } else {
                Text(verbatim: item.text)
                    .font(.system(size: ui(12.5)))
                    .foregroundStyle(Theme.text)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: startEdit)
                    .help("Click to edit; drag to reorder")
            }
            InspectorCardButton(systemName: "xmark", help: "Remove", action: remove)
                .opacity(hovered || editing ? 1 : 0)
        }
        .padding(.leading, ui(4))
        .padding(.vertical, ui(5))
        .background(RoundedRectangle(cornerRadius: InspectorMetrics.rowRadius).fill(hovered ? Theme.itemWash : .clear))
        .onHover { hovered = $0 }
        .accessibilityElement(children: .contain)
    }
}

private struct PromptQueueTextButton: View {
    let title: LocalizedStringKey
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: InspectorMetrics.caption, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, ui(8))
                .frame(height: ui(22))
                .background(Capsule().fill(hovered ? AnyShapeStyle(Theme.accentWash) : AnyShapeStyle(.clear)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .hoverFade(hovered)
    }
}

/// How many prompts wait for an agent, beside it in the sidebar.
struct PromptQueueBadge: View {
    let entry: AppModel.AgentEntry
    @ObservedObject private var center = PromptQueueCenter.shared

    var body: some View {
        let key = PromptQueueKey(entry)
        let count = center.count(key)
        if count > 0 {
            let paused = center.holds[key] == .paused
            HStack(spacing: ui(3)) {
                Image(systemName: paused ? "pause.fill" : "text.line.last.and.arrowtriangle.forward")
                    .font(.system(size: ui(8.5), weight: .semibold))
                Text(verbatim: "\(count)").font(.system(size: ui(10.5), weight: .semibold).monospacedDigit())
            }
            .foregroundStyle(paused ? Theme.textTertiary : Theme.accent)
            .padding(.horizontal, ui(5))
            .frame(height: ui(16))
            .background(Capsule().fill(paused ? Theme.itemWash : Theme.accentWash))
            .help(paused ? "\(count) prompts queued, paused" : "\(count) prompts queued for when it finishes")
            .accessibilityLabel(Text("\(count) queued"))
        }
    }
}
