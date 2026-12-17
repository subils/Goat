import Foundation
import XCTest
@testable import HerdrKit

final class ClaudeUsageTests: XCTestCase {
    private let now = ISO8601DateFormatter().date(from: "2026-12-17T12:00:00Z")!

    func testDecodesTheModsFileLeniently() throws {
        let json = """
        { "fiveHour": { "percent": 36, "resetsAt": "2026-12-17T15:40:00Z" },
          "week": { "percent": "72.5", "resetsAt": "2026-12-20T07:00:00.000Z" },
          "updatedAt": "2026-12-17T11:55:00.000Z", "extra": true }
        """
        let usage = try XCTUnwrap(ClaudeUsage.decode(Data(json.utf8)))
        XCTAssertEqual(usage.fiveHour?.percent, 36)
        XCTAssertEqual(usage.week?.percent, 72.5)
        XCTAssertEqual(usage.fiveHour?.resetsAt, ISO8601DateFormatter().date(from: "2026-12-17T15:40:00Z"))
        XCTAssertNotNil(usage.week?.resetsAt)
        XCTAssertEqual(usage.updatedAt, ISO8601DateFormatter().date(from: "2026-12-17T11:55:00Z"))
        // A window Claude hasn't reported, or one without a reset time.
        let partial = try XCTUnwrap(ClaudeUsage.decode(Data(#"{ "week": { "percent": 140 } }"#.utf8)))
        XCTAssertNil(partial.fiveHour)
        XCTAssertEqual(partial.week?.percent, 100, "clamped")
        XCTAssertNil(partial.week?.resetsAt)
        XCTAssertNil(partial.updatedAt)
        // Nothing usable: no card.
        XCTAssertNil(ClaudeUsage.decode(Data("{}".utf8)))
        XCTAssertNil(ClaudeUsage.decode(Data("not json".utf8)))
        XCTAssertNil(ClaudeUsage.decode(Data(#"{ "fiveHour": { "resetsAt": "x" } }"#.utf8)))
    }

    func testAWindowPastItsResetIsEmpty() {
        let window = ClaudeUsage.Window(percent: 64, resetsAt: now.addingTimeInterval(60))
        XCTAssertEqual(window.at(now).percent, 64)
        XCTAssertEqual(window.at(now.addingTimeInterval(60)).percent, 0)
        XCTAssertNil(window.at(now.addingTimeInterval(61)).resetsAt)
    }

    func testLevelsTurnOnlyNearTheEnd() {
        XCTAssertEqual(ClaudeUsage.Level(0), .normal)
        XCTAssertEqual(ClaudeUsage.Level(79.9), .normal)
        XCTAssertEqual(ClaudeUsage.Level(80), .high)
        XCTAssertEqual(ClaudeUsage.Level(94.9), .high)
        XCTAssertEqual(ClaudeUsage.Level(95), .critical)
        XCTAssertEqual(ClaudeUsage.Level(100), .critical)
    }

    func testStaleAfterTenMinutes() {
        let usage = ClaudeUsage(fiveHour: .init(percent: 1, resetsAt: nil), week: nil, updatedAt: now)
        XCTAssertFalse(usage.isStale(now: now.addingTimeInterval(600)))
        XCTAssertTrue(usage.isStale(now: now.addingTimeInterval(601)))
        XCTAssertFalse(ClaudeUsage(fiveHour: nil, week: nil).isStale(now: now), "no date: never dimmed")
    }

    func testResetTextIsRelativeAndRoundsMinutesUp() {
        func text(_ seconds: TimeInterval) -> String? { ClaudeUsage.resetText(now.addingTimeInterval(seconds), now: now) }
        XCTAssertNil(ClaudeUsage.resetText(nil, now: now))
        XCTAssertNil(text(0))
        XCTAssertNil(text(-5))
        XCTAssertEqual(text(1), "1m")
        XCTAssertEqual(text(60), "1m")
        XCTAssertEqual(text(61), "2m")
        XCTAssertEqual(text(59 * 60), "59m")
        XCTAssertEqual(text(3_600), "1h")
        XCTAssertEqual(text(2 * 3_600 + 7 * 60), "2h 7m")
        XCTAssertEqual(text(2 * 3_600 + 6 * 60 + 1), "2h 7m")
        XCTAssertEqual(text(24 * 3_600), "1d")
        XCTAssertEqual(text(29 * 3_600 + 30 * 60), "1d 5h")
        XCTAssertEqual(text(2 * 86_400 + 4 * 3_600), "2d 4h")
        XCTAssertEqual(text(3 * 86_400 + 20 * 3_600 + 59 * 60), "3d 20h")
    }
}
