import HerdrKit
import SwiftUI
import UniformTypeIdentifiers

// Local addition (not upstream): the prompt queue's face. An icon in the bar beside the
// cards' toggle and, on a click or ⌘⏎, a card like ⌘K's palette at the terminal's bottom
// right: a field for the next prompt and the ones waiting. Enter in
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

/// The queue's button in the bar, beside the cards' toggle and the same as it: an icon,
/// with a small count only while prompts wait. There whenever an agent is on screen, so the
/// bar never shifts as the agent starts and stops working.
struct PromptQueueBarButton: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var center = PromptQueueCenter.shared

    var body: some View {
        if let entry = model.selectedEntry {
            let key = PromptQueueKey(entry)
            PromptQueueButton(count: center.count(key), paused: center.holds[key] == .paused,
                              open: center.openKey == key) { center.toggle(key) }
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

/// The icon, as `TitlebarIconButton` draws the sidebar's: 13 pt symbol, 26 pt target, the
/// same hover and press. Open, it keeps the deeper wash; a count sits on its corner.
struct PromptQueueButton: View {
    let count: Int
    var paused = false
    var open = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "text.line.last.and.arrowtriangle.forward")
                .font(.system(size: ui(13)))
                .foregroundStyle(Theme.textTertiary)
                .frame(width: ui(26), height: ui(26))
                .contentShape(Rectangle())
        }
        .buttonStyle(AsterIconButtonStyle(on: open))
        .focusEffectDisabled()
        .overlay(alignment: .topTrailing) {
            if count > 0 {
                Text(verbatim: "\(count)")
                    .font(.system(size: ui(8.5), weight: .semibold).monospacedDigit())
                    .foregroundStyle(Theme.palette)
                    .padding(.horizontal, ui(3.5))
                    .frame(minWidth: ui(13), minHeight: ui(13))
                    // Quiet grey, not a notification: paused is fainter still.
                    .background(Capsule().fill(paused ? Theme.textGhost : Theme.textTertiary))
                    .offset(x: ui(3), y: ui(-2))
                    .allowsHitTesting(false)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(Motion.quick, value: count > 0)
        .help("Queue (⌘⏎)")
        .accessibilityLabel(Text(count == 0 ? "Queue" : paused ? "Queue, \(count) paused" : "Queue, \(count) waiting"))
        .accessibilityIdentifier("promptQueue.button")
    }
}

/// The card, drawn as ⌘K's palette: the field on top, what waits under it, one quiet line
/// at the foot while the queue holds. Esc or the bar's icon closes it.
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

    static var width: CGFloat { ui(400) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            field
            if !queue.items.isEmpty {
                ScrollView {
                    VStack(spacing: ui(2)) {
                        ForEach(Array(queue.items.enumerated()), id: \.element.id) { index, item in
                            row(item, index: index)
                        }
                    }
                    .padding(.horizontal, ui(5.4))
                }
                .frame(maxHeight: ui(220))
                .fixedSize(horizontal: false, vertical: true)
                footer
            }
        }
        .frame(width: Self.width)
        .background(RoundedRectangle(cornerRadius: Aster.paletteRadius, style: .continuous).fill(Theme.palette))
        .overlay(RoundedRectangle(cornerRadius: Aster.paletteRadius, style: .continuous)
            .strokeBorder(Theme.paletteEdge, lineWidth: 0.75))
        .compositingGroup()
        .shadow(color: Theme.paletteShadow, radius: ui(12), y: ui(4))
        .onAppear { fieldFocused = true }
        .onChange(of: editing) { _, id in actions.editing(id != nil) }
        .onDisappear { if editing != nil { actions.editing(false) } }
        .onExitCommand(perform: actions.close)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("promptQueue.tray")
    }

    // MARK: Parts

    private var field: some View {
        TextField(working ? "Queue a prompt for after this turn" : "Queue a prompt", text: $draft, axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: ui(15)))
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
            .help("Return queues it; ⌥Return starts a new line")
            .accessibilityIdentifier("promptQueue.field")
            .padding(.horizontal, ui(14))
            .padding(.vertical, ui(13))
            .frame(minHeight: ui(46))
    }

    /// When the next prompt goes, and Pause or Resume. Only while something waits.
    private var footer: some View {
        HStack(spacing: ui(6)) {
            Text(stateText)
                .font(.system(size: InspectorMetrics.detail))
                .foregroundStyle(hold == .needsInput || hold == .typing ? AgentGroup.needsInput.textColor : Theme.textTertiary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: ui(4))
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
        .padding(.leading, ui(14))
        .padding(.trailing, ui(8))
        .frame(height: ui(34))
    }

    private var stateText: String {
        switch hold {
        case .paused: return String(localized: "Paused")
        case .needsInput: return String(localized: "Waiting: \(agent) is asking you something")
        case .typing: return String(localized: "Waiting while you type in the terminal")
        case .unknown: return String(localized: "Waiting for the agent")
        case .editing: return String(localized: "Waiting while you edit")
        case nil: return working ? String(localized: "Next goes when \(agent) finishes this turn") : String(localized: "Sending in a moment")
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
        HStack(alignment: .firstTextBaseline, spacing: ui(9)) {
            Text(verbatim: "\(index + 1)")
                .font(.system(size: ui(11), weight: .medium).monospacedDigit())
                .foregroundStyle(Theme.textGhost)
                .frame(width: ui(12), alignment: .trailing)
            if editing {
                TextField("", text: $editText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: ui(13)))
                    .lineLimit(1...8)
                    .focused(editFocused)
                    .onSubmit(commitEdit)
                    .onChange(of: editFocused.wrappedValue) { _, focused in if !focused { commitEdit() } }
            } else {
                Text(verbatim: item.text)
                    .font(.system(size: ui(13)))
                    .foregroundStyle(Theme.text)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: startEdit)
                    .help("Click to edit; drag to reorder")
            }
            InspectorCardButton(systemName: "xmark", help: "Remove", action: remove)
                .opacity(hovered || editing ? 1 : 0)
                .hoverFade(hovered || editing)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + ui(4) }
        }
        .padding(.leading, ui(9.5))
        .padding(.trailing, ui(4))
        .padding(.vertical, ui(7))
        .frame(minHeight: Aster.paletteRowHeight)
        .background(RoundedRectangle(cornerRadius: ui(8), style: .continuous)
            .fill(Theme.paletteSelection).opacity(hovered || editing ? 1 : 0).hoverFade(hovered || editing))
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
