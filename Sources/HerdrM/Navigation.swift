import Foundation
import HerdrKit

// Local addition (not upstream): Back and Forward, as in a browser with a sidebar (Arc,
// Dia). The buttons sit beside the sidebar button (RootView), the keys are Go › Back (⌘[)
// and Forward (⌘]). The rules (coalescing, truncating, skipping) are HerdrKit's
// `NavigationHistory`, tested in `NavigationHistoryTests`.

/// What the user looks at: a pane (which names its space and tab) or a standalone terminal.
enum NavigationPlace: Hashable {
    case pane(PaneRef)
    case shell(UUID)
}

extension AppModel {
    /// The place on screen now.
    var navigationPlace: NavigationPlace? {
        if let shell = selectedShellID { return .shell(shell) }
        return selectedPane.map { .pane($0) }
    }

    /// Whether a place in the history is still there to go back to.
    func navigationPlaceIsOpen(_ place: NavigationPlace) -> Bool {
        switch place {
        case .pane(let ref): return attachedEntry(for: ref) != nil
        case .shell(let id): return shellSessions.contains { $0.id == id }
        }
    }

    var canGoBack: Bool { navigation.canGoBack(isAlive: navigationPlaceIsOpen) }
    var canGoForward: Bool { navigation.canGoForward(isAlive: navigationPlaceIsOpen) }

    func goBack() {
        var history = navigation
        guard let place = history.goBack(isAlive: navigationPlaceIsOpen) else { return }
        navigation = history
        show(place)
    }

    func goForward() {
        var history = navigation
        guard let place = history.goForward(isAlive: navigationPlaceIsOpen) else { return }
        navigation = history
        show(place)
    }

    /// The same paths as a click: an agent's row in the sidebar, a standalone terminal's tab.
    private func show(_ place: NavigationPlace) {
        switch place {
        case .pane(let ref): selectAgent(ref)
        case .shell(let id): selectShell(id)
        }
    }

    /// Notes the place on screen once the action that changed the selection is over, so
    /// the steps inside one action (a space chosen, then its pane) aren't places of their own.
    func noteNavigationSoon() {
        guard !navigationNotePending else { return }
        navigationNotePending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.navigationNotePending = false
            guard let place = self.navigationPlace else { return }
            var history = self.navigation
            history.visit(place)
            // Published only when it changed: every view reads the model.
            if history != self.navigation { self.navigation = history }
        }
    }

    /// Panes that are gone for good (closed, or their machine removed).
    func forgetNavigation(_ gone: (PaneRef) -> Bool) {
        var history = navigation
        history.removeAll { if case .pane(let ref) = $0 { gone(ref) } else { false } }
        if history != navigation { navigation = history }
    }

    func forgetNavigation(shell id: UUID) {
        var history = navigation
        history.removeAll { $0 == .shell(id) }
        if history != navigation { navigation = history }
    }

    /// A pane moved to another space keeps its place under its new id.
    func renameNavigation(deviceID: UUID, _ moves: [String: String]) {
        var history = navigation
        history.rename { place in
            guard case .pane(let ref) = place, ref.deviceID == deviceID, let new = moves[ref.paneID] else { return place }
            return .pane(PaneRef(deviceID: deviceID, paneID: new))
        }
        if history != navigation { navigation = history }
    }
}
