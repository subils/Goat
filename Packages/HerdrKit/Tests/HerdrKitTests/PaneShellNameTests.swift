import XCTest
@testable import HerdrKit

/// The shell a terminal's header names, from herdr's `pane.process_info`.
final class PaneShellNameTests: XCTestCase {
    private func info(_ processes: [(Double, String)]) -> JSONValue {
        .object([
            "shell_pid": .number(200),
            "foreground_processes": .array(processes.map {
                .object(["pid": .number($0.0), "name": .string($0.1)])
            }),
        ])
    }

    func testNamesTheShellAtItsPrompt() {
        XCTAssertEqual(HerdrService.shellName(info([(200, "zsh")])), "zsh")
        XCTAssertEqual(HerdrService.shellName(info([(200, "-bash")])), "bash")
    }

    /// With vim in front the shell is not listed; vim is not the shell.
    func testUnknownWhileAProgramIsInFront() {
        XCTAssertNil(HerdrService.shellName(info([(300, "vim")])))
        XCTAssertNil(HerdrService.shellName(.object([:])))
    }
}
