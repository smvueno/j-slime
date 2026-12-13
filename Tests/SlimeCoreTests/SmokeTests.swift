import XCTest
@testable import SlimeCore

final class SmokeTests: XCTestCase {
    func testPackageBuilds() {
        XCTAssertEqual(SlimeCoreVersion.value, 1)
    }
}