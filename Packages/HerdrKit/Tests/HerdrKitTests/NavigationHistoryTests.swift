import Foundation
import XCTest
@testable import HerdrKit

final class NavigationHistoryTests: XCTestCase {
    private typealias History = NavigationHistory<String>
    private let start = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private let everything: (String) -> Bool = { _ in true }

    /// Visits each place five seconds after the one before.
    private func history(_ places: [String]) -> History {
        var history = History()
        for (n, place) in places.enumerated() { history.visit(place, at: start + Double(n) * 5) }
        return history
    }

    /// Well after the last visit of `history(_:)`.
    private var later: Date { start + 1000 }

    // MARK: - Push

    func testVisitsPushInOrder() {
        let history = history(["a", "b", "c"])
        XCTAssertEqual(history.entries, ["a", "b", "c"])
        XCTAssertEqual(history.current, "c")
        XCTAssertTrue(history.canGoBack(isAlive: everything))
        XCTAssertFalse(history.canGoForward(isAlive: everything))
    }

    func testVisitingThePlaceOnScreenChangesNothing() {
        var history = history(["a", "b"])
        let before = history
        history.visit("b", at: later)
        XCTAssertEqual(history, before)
    }

    func testEmptyHistoryGoesNowhere() {
        var history = History()
        XCTAssertNil(history.current)
        XCTAssertFalse(history.canGoBack(isAlive: everything))
        XCTAssertNil(history.goBack(isAlive: everything))
        XCTAssertNil(history.goForward(isAlive: everything))
    }

    func testCapacityDropsTheOldest() {
        let places = (0..<(History.capacity + 5)).map { "p\($0)" }
        let history = history(places)
        XCTAssertEqual(history.entries.count, History.capacity)
        XCTAssertEqual(history.entries.first, "p5")
        XCTAssertEqual(history.current, places.last)
    }

    // MARK: - Coalesce

    func testABriefStopIsReplacedByTheNext() {
        var history = History()
        history.visit("a", at: start)
        history.visit("b", at: start + 5)
        history.visit("c", at: start + 5.3) // b lasted 0.3 s
        history.visit("d", at: start + 5.6) // c too
        XCTAssertEqual(history.entries, ["a", "d"])
        XCTAssertEqual(history.goBack(isAlive: everything), "a")
    }

    func testAStopOfASecondOrMoreStays() {
        var history = History()
        history.visit("a", at: start)
        history.visit("b", at: start + 5)
        history.visit("c", at: start + 6)
        XCTAssertEqual(history.entries, ["a", "b", "c"])
    }

    func testABriefStopAndBackAgainLeavesTheOlderStopAsItWas() {
        var history = History()
        history.visit("a", at: start)
        history.visit("b", at: start + 5)
        history.visit("a", at: start + 5.2) // b was a glance
        XCTAssertEqual(history.entries, ["a"])
        // a is an old stop, not a new brief one: going on from it at once keeps it.
        history.visit("c", at: start + 5.4)
        XCTAssertEqual(history.entries, ["a", "c"])
    }

    func testAPlaceReachedWithBackIsNeverReplaced() {
        var history = history(["a", "b", "c"])
        XCTAssertEqual(history.goBack(isAlive: everything), "b")
        XCTAssertEqual(history.goBack(isAlive: everything), "a")
        // Straight after Back (a is old, so this checks the Back flag, not the time).
        history.visit("d", at: start + 10.1)
        XCTAssertEqual(history.entries, ["a", "d"])
    }

    // MARK: - Back and forward

    func testBackAndForwardWalkTheEntries() {
        var history = history(["a", "b", "c"])
        XCTAssertEqual(history.goBack(isAlive: everything), "b")
        XCTAssertEqual(history.goBack(isAlive: everything), "a")
        XCTAssertNil(history.goBack(isAlive: everything))
        XCTAssertFalse(history.canGoBack(isAlive: everything))
        XCTAssertTrue(history.canGoForward(isAlive: everything))
        XCTAssertEqual(history.goForward(isAlive: everything), "b")
        XCTAssertEqual(history.goForward(isAlive: everything), "c")
        XCTAssertNil(history.goForward(isAlive: everything))
        XCTAssertEqual(history.entries, ["a", "b", "c"])
    }

    func testTheSelectionFollowingBackChangesNothing() {
        var history = history(["a", "b", "c"])
        let place = history.goBack(isAlive: everything)
        let before = history
        history.visit(place!, at: later)
        XCTAssertEqual(history, before)
        XCTAssertTrue(history.canGoForward(isAlive: everything))
    }

    // MARK: - Branch truncation

    func testAVisitAfterBackDropsWhatWasAhead() {
        var history = history(["a", "b", "c", "d"])
        _ = history.goBack(isAlive: everything)
        _ = history.goBack(isAlive: everything)
        history.visit("e", at: later)
        XCTAssertEqual(history.entries, ["a", "b", "e"])
        XCTAssertFalse(history.canGoForward(isAlive: everything))
        XCTAssertEqual(history.goBack(isAlive: everything), "b")
    }

    func testVisitingTheNextEntryAfterBackStillTruncates() {
        var history = history(["a", "b", "c"])
        _ = history.goBack(isAlive: everything)
        _ = history.goBack(isAlive: everything)
        history.visit("b", at: later)
        XCTAssertEqual(history.entries, ["a", "b"])
    }

    // MARK: - Skipping closed places

    func testBackAndForwardSkipClosedPlaces() {
        var history = history(["a", "b", "c", "d"])
        let open: (String) -> Bool = { $0 != "b" && $0 != "c" }
        XCTAssertEqual(history.goBack(isAlive: open), "a")
        XCTAssertEqual(history.goForward(isAlive: open), "d")
    }

    func testNothingToGoBackToWhenEverythingBeforeIsClosed() {
        let history = history(["a", "b", "c"])
        let open: (String) -> Bool = { $0 == "c" }
        XCTAssertFalse(history.canGoBack(isAlive: open))
    }

    func testBackSkipsAnEarlierCopyOfThePlaceOnScreen() {
        // a, b, a with b closed: going back to the first a would show nothing new.
        let history = history(["a", "b", "a", "c"])
        var walk = history
        _ = walk.goBack(isAlive: everything) // a
        XCTAssertFalse(walk.canGoBack(isAlive: { $0 != "b" }))
    }

    func testRemovingClosedPlacesKeepsTheCurrentOne() {
        var history = history(["a", "b", "c", "d"])
        _ = history.goBack(isAlive: everything) // c
        history.removeAll { $0 == "b" }
        XCTAssertEqual(history.entries, ["a", "c", "d"])
        XCTAssertEqual(history.current, "c")
        XCTAssertEqual(history.goBack(isAlive: everything), "a")
    }

    func testRemovingTheCurrentPlaceFallsBackToTheOneBefore() {
        var history = history(["a", "b", "c"])
        _ = history.goBack(isAlive: everything) // b
        history.removeAll { $0 == "b" }
        XCTAssertEqual(history.entries, ["a", "c"])
        XCTAssertEqual(history.current, "a")
    }

    func testRemovingMergesNeighboursLeftEqual() {
        var history = history(["a", "b", "a", "c"])
        history.removeAll { $0 == "b" }
        XCTAssertEqual(history.entries, ["a", "c"])
        XCTAssertEqual(history.current, "c")
    }

    func testRemovingEverything() {
        var history = history(["a", "b"])
        history.removeAll { _ in true }
        XCTAssertNil(history.current)
        XCTAssertFalse(history.canGoBack(isAlive: everything))
    }

    func testRenamingFollowsAMovedPlace() {
        var history = history(["a", "b", "c"])
        history.rename { $0 == "b" ? "b2" : $0 }
        XCTAssertEqual(history.entries, ["a", "b2", "c"])
        XCTAssertEqual(history.current, "c")
    }

    func testRenamingIntoANeighbourMergesThem() {
        var history = history(["a", "b", "c"])
        history.rename { $0 == "c" ? "b" : $0 }
        XCTAssertEqual(history.entries, ["a", "b"])
        XCTAssertEqual(history.current, "b")
    }
}
