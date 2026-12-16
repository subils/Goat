import XCTest

@testable import HerdrKit

final class DeviceStoreTests: XCTestCase {
    /// HerdrM writes the same file. A device of a kind Goat no longer has must neither
    /// hide the others nor be lost when Goat saves.
    func testEntriesOfAnUnknownKindAreSkippedAndKept() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("devices.json")
        let old = UUID().uuidString, host = UUID().uuidString
        try Data("""
        [{"id":"\(old)","kind":{"tailcat":{}},"name":"old"},
         {"id":"\(host)","kind":{"ssh":{"target":"me@host"}},"name":"host"}]
        """.utf8).write(to: file)

        let store = DeviceStore(directory: directory)
        var devices = store.load()
        XCTAssertEqual(devices.map(\.name), ["Local", "host"])
        devices[1].name = "renamed"
        store.save(devices)

        XCTAssertEqual(DeviceStore(directory: directory).load().map(\.name), ["Local", "renamed"])
        let text = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(text.contains(old) && text.contains("tailcat"))
    }
}
