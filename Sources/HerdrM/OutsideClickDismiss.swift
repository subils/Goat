import AppKit
import SwiftUI

extension View {
    /// Closes this sheet as Esc does when the window under it is clicked, or when the
    /// app stops being the active one, as Spotlight does. That click is swallowed: it
    /// selects, switches and types nothing below, and the window's focus stays where it
    /// was. Only for sheets with nothing typed to lose.
    func dismissesOnOutsideClick(_ dismiss: @escaping () -> Void) -> some View {
        modifier(OutsideClickDismiss(dismiss: dismiss))
    }
}

private struct OutsideClickDismiss: ViewModifier {
    let dismiss: () -> Void
    @State private var sheet = SheetWindow()

    func body(content: Content) -> some View {
        content
            .background(SheetWindowReader(sheet: sheet))
            .onAppear { sheet.watch(dismiss) }
            .onDisappear { sheet.stop() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                dismiss()
            }
    }
}

@MainActor
private final class SheetWindow {
    weak var window: NSWindow?
    private var monitor: Any?

    func watch(_ dismiss: @escaping () -> Void) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            // Only a click in the window this sheet covers, and only while it is the
            // top sheet there: a sheet opened from this one keeps its own clicks.
            guard let sheet = self?.window, let parent = sheet.sheetParent,
                  event.window === parent, parent.attachedSheet === sheet else { return event }
            dismiss()
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

private struct SheetWindowReader: NSViewRepresentable {
    let sheet: SheetWindow

    func makeNSView(context: Context) -> Probe { Probe(sheet: sheet) }
    func updateNSView(_ view: Probe, context: Context) {}

    final class Probe: NSView {
        let sheet: SheetWindow
        init(sheet: SheetWindow) { self.sheet = sheet; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError() }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { sheet.window = window }
        }
    }
}
