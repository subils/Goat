import AppKit
import SwiftUI

/// What is being renamed in place, as the Finder does it: a space in its row, a tab's
/// agent or terminal in the tab, or in its sidebar row. No sheet.
enum RenameTarget: Equatable {
    case space(SpaceRef)
    case pane(PaneRef, Place)

    enum Place: Equatable { case tab, sidebar }
}

extension AppModel {
    func beginRename(_ entry: SpaceEntry) { renaming = .space(entry.ref) }

    func beginRename(_ pane: PaneRef, in place: RenameTarget.Place) { renaming = .pane(pane, place) }

    /// Return keeps the name; Esc or a click elsewhere leaves it as it was.
    func finishRename(_ name: String?) {
        guard let target = renaming else { return }
        renaming = nil
        guard let name else { return }
        switch target {
        case .space(let ref):
            if let entry = visibleSpaces.first(where: { $0.ref == ref }) { renameSpace(entry, label: name) }
        case .pane(let ref, _):
            switch attachedEntry(for: ref) {
            case .agent(let agent): renameAgent(agent, name: name)
            case .terminal(let terminal): renameTerminal(terminal, name: name)
            case nil: break
            }
        }
    }
}

/// The text field a name turns into. It opens with the whole name selected; Return keeps
/// what was typed, Esc or a click anywhere outside it puts the old name back. Then the
/// keyboard goes back to the terminal on screen.
struct InlineRenameField: View {
    let name: String
    let font: Font
    let finish: (String?) -> Void
    @State private var text = ""
    @State private var probe = FieldProbe()
    @State private var hadFocus = false
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $text)
            .textFieldStyle(.plain)
            .font(font)
            .foregroundStyle(Theme.text)
            .focused($focused)
            .onSubmit { end(text) }
            .onExitCommand { end(nil) }
            .background(FieldProbeView(probe: probe))
            .onAppear {
                text = name
                probe.watch { end(nil) }
                // A turn later: the click that started it may be handing the keyboard to
                // a terminal (selecting a space does), and that must not end it.
                DispatchQueue.main.async { focused = true }
            }
            .onDisappear { probe.stop() }
            .onChange(of: focused) { _, now in
                if now { hadFocus = true } else if hadFocus { end(nil) }
            }
    }

    private func end(_ value: String?) {
        guard probe.active else { return }
        probe.stop()
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        finish(trimmed.flatMap { $0.isEmpty || $0 == name ? nil : $0 })
        focusVisibleTerminal()
    }
}

/// Where the field is, to tell a click outside it from one inside.
@MainActor
private final class FieldProbe {
    weak var view: NSView?
    private var monitor: Any?
    var active: Bool { monitor != nil }

    func watch(_ outside: @escaping () -> Void) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            guard let view = self?.view, event.window === view.window else { return event }
            let point = view.convert(event.locationInWindow, from: nil)
            // The click still does what it does: select another row, focus a terminal.
            if !view.bounds.contains(point) { outside() }
            return event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

private struct FieldProbeView: NSViewRepresentable {
    let probe: FieldProbe

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        probe.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { probe.view = view }
}

/// After a rename the keyboard goes back to the terminal on screen, unless the click that
/// ended it already gave it to something else.
private func focusVisibleTerminal() {
    DispatchQueue.main.async {
        guard let window = NSApp.keyWindow, window.firstResponder === window
                || window.firstResponder is NSTextView else { return }
        func visible(_ view: NSView) -> LineBreakTerminalView? {
            if let terminal = view as? LineBreakTerminalView, !terminal.isHiddenOrHasHiddenAncestor,
               !terminal.visibleRect.isEmpty { return terminal }
            for subview in view.subviews { if let found = visible(subview) { return found } }
            return nil
        }
        if let terminal = window.contentView.flatMap(visible) { window.makeFirstResponder(terminal) }
    }
}
