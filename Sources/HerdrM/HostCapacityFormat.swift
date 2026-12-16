import Foundation
import HerdrKit

/// Words for `HostCapacity`, for the New Agent warning.
enum HostCapacityFormat {
    private static func bytes(_ value: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: value), countStyle: .memory)
    }

    static func reason(_ reason: HostCapacity.Reason) -> String {
        switch reason {
        case let .agentsMemory(used, limit):
            return String(localized: "agents use \(bytes(used)) of their \(bytes(limit)) cap")
        case let .lowMemory(available):
            return String(localized: "\(bytes(available)) of RAM free")
        case let .swap(used, total):
            return String(localized: "swap \(bytes(used)) of \(bytes(total))")
        case let .load(perCPU):
            return String(localized: "load \(String(format: "%.1f", perCPU)) per CPU")
        }
    }

    static func summary(_ capacity: HostCapacity, device: String) -> String {
        String(localized: "\(device) has no room for another agent: \(capacity.reasons.map(reason).joined(separator: ", ")).")
    }

    static func levelHelp(_ level: HostCapacity.Level) -> String {
        switch level {
        case .critical:
            return String(localized: "A new agent or test run here is likely to be killed for memory.")
        case .busy:
            return String(localized: "Room is getting short. Run one test suite at a time.")
        case .ok:
            return ""
        }
    }
}
