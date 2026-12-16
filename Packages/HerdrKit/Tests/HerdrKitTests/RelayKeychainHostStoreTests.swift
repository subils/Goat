#if os(macOS)
@testable import HerdrKit
import XCTest

final class RelayKeychainHostStoreTests: XCTestCase {
    func testKeysAreNotReadOrCreatedUntilUsed() {
        let keychain = RelayKeychain(service: "sb.moe.herdrm.tests.\(UUID().uuidString)")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            keychain.remove("host.signing")
            keychain.remove("host.noise")
            try? FileManager.default.removeItem(at: folder)
        }
        let store = RelayKeychainHostStore(keychain: keychain, directory: folder)
        XCTAssertTrue(store.phones().isEmpty)
        XCTAssertNil(keychain.data("host.signing"))
        XCTAssertNil(keychain.data("host.noise"))

        let first = store.signingKey.rawRepresentation
        XCTAssertEqual(keychain.data("host.signing"), first)
        XCTAssertEqual(store.signingKey.rawRepresentation, first)
    }
}
#endif
