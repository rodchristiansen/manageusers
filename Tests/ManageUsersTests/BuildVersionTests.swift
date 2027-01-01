import XCTest
@testable import ManageUsersCore

final class BuildVersionTests: XCTestCase {
    func testJoinsTheTwoStoredParts() {
        let info: [String: Any] = ["CFBundleShortVersionString": "2026.10.06", "CFBundleVersion": "1342"]
        XCTAssertEqual(BuildVersion.string(from: info), "2026.10.06.1342")
    }

    func testKeepsALeadingZeroInTheTime() {
        let info: [String: Any] = ["CFBundleShortVersionString": "2026.10.06", "CFBundleVersion": "0905"]
        XCTAssertEqual(BuildVersion.string(from: info), "2026.10.06.0905")
    }

    func testWithoutABundleItSaysDevelopment() {
        XCTAssertEqual(BuildVersion.string(from: nil), BuildVersion.unstamped)
        XCTAssertEqual(BuildVersion.string(from: [:]), BuildVersion.unstamped)
    }

    func testAnUnfilledTemplateIsNotAVersion() {
        let info: [String: Any] = ["CFBundleShortVersionString": "{{MARKETING_VERSION}}", "CFBundleVersion": "{{BUILD_NUMBER}}"]
        XCTAssertEqual(BuildVersion.string(from: info), BuildVersion.unstamped)
    }

    func testAMissingBuildPartLeavesTheDate() {
        XCTAssertEqual(BuildVersion.string(from: ["CFBundleShortVersionString": "2026.10.06"]), "2026.10.06")
    }
}
