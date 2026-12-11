import XCTest
@testable import ProfileHop

final class AgentCLITests: XCTestCase {
    func testActivateTakesOneExplicitDirectoryID() throws {
        XCTAssertEqual(try AgentCommand(["activate", "Profile 2"]), .activate("Profile 2"))
        XCTAssertEqual(try AgentCommand(["active"]), .active)
        XCTAssertEqual(try AgentCommand(["list"]), .list)
        for args in [[], ["activate"], ["activate", "../Default"], ["activate", ""], ["list", "Default"], ["activate", "Profile", "2"]] {
            XCTAssertThrowsError(try AgentCommand(args)) { error in
                XCTAssertEqual(AgentFailure(error).code, "usage")
            }
        }
    }

    func testSwitchErrorsHaveMachineReadableCodes() {
        XCTAssertEqual(AgentFailure(SwitchError.permission).code, "accessibility_required")
        XCTAssertEqual(AgentFailure(SwitchError.duplicateName).code, "ambiguous_profile")
        XCTAssertEqual(AgentFailure(SwitchError.verification).code, "activation_unconfirmed")
    }
}
