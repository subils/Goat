import Foundation

// Local addition (not upstream): the Claude subscription's 5-hour and weekly use, as the
// goat-panel mod (Integrations/claude-code-mod) writes it to
// `~/Library/Application Support/HerdrM/claude-usage.json`:
// `{ fiveHour: { percent, resetsAt }, week: { percent, resetsAt }, updatedAt }`.
// The Usage card shows it; only plain values live here, so the rules are tested.

/// What the file says. Lenient: unknown keys are ignored, a percent may be a whole number
/// or not, a missing or unreadable window is just left out.
public struct ClaudeUsage: Equatable, Sendable {
    public struct Window: Equatable, Sendable {
        /// Used, 0 to 100.
        public let percent: Double
        public let resetsAt: Date?

        public init(percent: Double, resetsAt: Date?) {
            self.percent = min(max(percent, 0), 100)
            self.resetsAt = resetsAt
        }

        /// As of `date`: a window past its reset time is back at 0 (as the mod draws it).
        public func at(_ date: Date) -> Window {
            guard let resetsAt, resetsAt <= date else { return self }
            return Window(percent: 0, resetsAt: nil)
        }

        public var level: Level { Level(percent) }
    }

    /// How full a window is: calm until it's nearly used up.
    public enum Level: Equatable, Sendable {
        case normal, high, critical

        /// Where it turns orange, then red.
        public static let highFrom: Double = 80
        public static let criticalFrom: Double = 95

        public init(_ percent: Double) {
            self = percent >= Self.criticalFrom ? .critical : percent >= Self.highFrom ? .high : .normal
        }
    }

    public let fiveHour: Window?
    public let week: Window?
    /// When a session last saw the figures change; not a heartbeat.
    public let updatedAt: Date?

    /// Older than this, the figures may have moved without Goat hearing of it.
    public static let staleAfter: TimeInterval = 10 * 60

    public init(fiveHour: Window?, week: Window?, updatedAt: Date? = nil) {
        self.fiveHour = fiveHour
        self.week = week
        self.updatedAt = updatedAt
    }

    public var isEmpty: Bool { fiveHour == nil && week == nil }

    public func isStale(now: Date) -> Bool {
        guard let updatedAt else { return false }
        return now.timeIntervalSince(updatedAt) > Self.staleAfter
    }

    public static func decode(_ data: Data) -> ClaudeUsage? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func window(_ key: String) -> Window? {
            guard let item = object[key] as? [String: Any],
                  let percent = (item["percent"] as? NSNumber)?.doubleValue
                    ?? (item["percent"] as? String).flatMap(Double.init),
                  percent.isFinite
            else { return nil }
            return Window(percent: percent, resetsAt: (item["resetsAt"] as? String).flatMap(date))
        }
        let usage = ClaudeUsage(fiveHour: window("fiveHour"), week: window("week"),
                                updatedAt: (object["updatedAt"] as? String).flatMap(date))
        return usage.isEmpty ? nil : usage
    }

    static func date(_ text: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    /// The time left until `resetsAt`, short: "45m", "2h 7m", "2h", "2d 4h", "3d"; nil
    /// without a reset time or once it has passed. Minutes round up, so it says "1m" until
    /// the moment it resets, and it changes on the minute.
    public static func resetText(_ resetsAt: Date?, now: Date) -> String? {
        guard let resetsAt else { return nil }
        let seconds = resetsAt.timeIntervalSince(now)
        guard seconds > 0 else { return nil }
        let minutes = Int((seconds / 60).rounded(.up))
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return minutes % 60 == 0 ? "\(hours)h" : "\(hours)h \(minutes % 60)m" }
        return hours % 24 == 0 ? "\(hours / 24)d" : "\(hours / 24)d \(hours % 24)h"
    }
}
