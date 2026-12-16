import XCTest
@testable import HerdrKit

/// The levels `cloud-dev-load` computes on the dev boxes, so HerdrM and the agents
/// there agree on when a host is too full for another agent.
final class HostCapacityTests: XCTestCase {
    private let gib: UInt64 = 1 << 30

    private struct Reading {
        let capacity: HostCapacity?
    }

    private func snapshot(
        available: UInt64,
        total: UInt64 = 62 << 30,
        swapUsed: UInt64 = 0,
        swapTotal: UInt64 = 16 << 30,
        agents: (UInt64, UInt64)? = nil,
        load: Double = 1,
        cpus: Int = 8
    ) -> Reading {
        var sample = HostSample()
        sample.cpuCount = cpus
        sample.load = load
        sample.memTotalBytes = total
        sample.memAvailableBytes = available
        sample.swapTotalBytes = swapTotal
        sample.swapUsedBytes = swapUsed
        sample.agentsMemBytes = agents?.0
        sample.agentsMemLimitBytes = agents?.1
        return Reading(capacity: HostCapacity(sample: sample))
    }

    /// A small host is not "full" just for being small: on a 4 GB box, 1.5 GB free is fine.
    func testSmallHostScalesTheMemoryLines() throws {
        let fine = try XCTUnwrap(snapshot(available: 1536 << 20, total: 4 * gib, swapTotal: 0).capacity)
        XCTAssertEqual(fine.level, .ok)
        let tight = try XCTUnwrap(snapshot(available: 300 << 20, total: 4 * gib, swapTotal: 0).capacity)
        XCTAssertEqual(tight.level, .critical)
        XCTAssertEqual(tight.reasons, [.lowMemory(available: 300 << 20)])
    }

    /// Big hosts keep the fixed 6 / 10 GiB lines.
    func testBigHostKeepsTheFixedMemoryLines() throws {
        XCTAssertEqual(try XCTUnwrap(snapshot(available: 5 * gib).capacity).level, .critical)
        XCTAssertEqual(try XCTUnwrap(snapshot(available: 8 * gib).capacity).level, .busy)
    }

    func testIdleHostIsOK() throws {
        let capacity = try XCTUnwrap(snapshot(available: 40 * gib, agents: (4 * gib, 32 * gib)).capacity)
        XCTAssertEqual(capacity.level, .ok)
        XCTAssertEqual(capacity.reasons, [])
    }

    /// The 2026-10-18 case: herdr's panes at 31 of 32 GB, plenty of RAM left box-wide.
    func testAgentsNearTheirCapIsCritical() throws {
        let capacity = try XCTUnwrap(snapshot(available: 25 * gib, agents: (31 * gib, 32 * gib)).capacity)
        XCTAssertEqual(capacity.level, .critical)
        XCTAssertEqual(capacity.reasons, [.agentsMemory(used: 31 * gib, limit: 32 * gib)])
    }

    func testAgentsPastSeventyPercentIsBusy() throws {
        XCTAssertEqual(snapshot(available: 40 * gib, agents: (24 * gib, 32 * gib)).capacity?.level, .busy)
    }

    func testLowMemoryLevels() {
        XCTAssertEqual(snapshot(available: 5 * gib).capacity?.level, .critical)
        XCTAssertEqual(snapshot(available: 8 * gib).capacity?.level, .busy)
    }

    /// cloud-dev's usual state: swap two-thirds full, 23 GB free — busy, not critical.
    func testSwapIsCriticalOnlyWhileRAMIsShort() {
        let swapped = snapshot(available: 23 * gib, swapUsed: 10 * gib, swapTotal: 15 * gib)
        XCTAssertEqual(swapped.capacity?.level, .busy)
        let short = snapshot(available: 8 * gib, swapUsed: 10 * gib, swapTotal: 15 * gib)
        XCTAssertEqual(short.capacity?.level, .critical)
    }

    func testLoadAloneNeverMakesAHostCritical() {
        XCTAssertEqual(snapshot(available: 40 * gib, load: 40).capacity?.level, .busy)
    }

    func testCriticalReasonsComeFirst() throws {
        let capacity = try XCTUnwrap(snapshot(available: 8 * gib, agents: (31 * gib, 32 * gib)).capacity)
        XCTAssertEqual(capacity.reasons.first, .agentsMemory(used: 31 * gib, limit: 32 * gib))
        XCTAssertEqual(capacity.reasons.last, .lowMemory(available: 8 * gib))
    }

    // MARK: Reading the script's output

    private let output = """
    ncpu 8
    load 12.70
    mem MemTotal 65792224
    mem MemAvailable 23923008
    mem SwapTotal 16777212
    mem SwapFree 3963680
    """

    func testParsesALinuxHost() throws {
        let sample = try XCTUnwrap(HostSample(output: output + "\nagentcg 27917287424 34359738368\n"))
        XCTAssertEqual(sample.cpuCount, 8)
        XCTAssertEqual(sample.load, 12.70)
        XCTAssertEqual(sample.memTotalBytes, 65_792_224 * 1024)
        XCTAssertEqual(sample.memAvailableBytes, 23_923_008 * 1024)
        XCTAssertEqual(sample.swapUsedBytes, (16_777_212 - 3_963_680) * 1024)
        XCTAssertEqual(sample.agentsMemBytes, 27_917_287_424)
        XCTAssertEqual(sample.agentsMemLimitBytes, 34_359_738_368)
    }

    /// Without MemAvailable (Linux before 3.14, some containers) free memory is
    /// estimated from MemFree + Buffers + Cached instead of reading as none.
    func testEstimatesAvailableMemoryWithoutMemAvailable() throws {
        let old = output.replacingOccurrences(
            of: "mem MemAvailable 23923008", with: "mem MemFree 10000000\nmem Buffers 2000000\nmem Cached 8000000")
        XCTAssertEqual(try XCTUnwrap(HostSample(output: old)).memAvailableBytes, 20_000_000 * 1024)
    }

    /// No line (uncapped herdr, or none) and a zero limit both mean no cap.
    func testNoCapWithoutALimit() throws {
        XCTAssertNil(try XCTUnwrap(HostSample(output: output)).agentsMemLimitBytes)
        XCTAssertNil(try XCTUnwrap(HostSample(output: output + "\nagentcg 5 0")).agentsMemLimitBytes)
    }

    /// The script prints nothing off Linux, so there is nothing to judge.
    func testNotComputedOffLinux() {
        XCTAssertNil(HostSample(output: ""))
        XCTAssertNil(HostSample(output: "garbage"))
    }
}
