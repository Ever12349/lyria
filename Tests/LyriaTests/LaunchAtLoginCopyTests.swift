import XCTest
import LyriaCore

final class LaunchAtLoginCopyTests: XCTestCase {
    func testDetail() {
        XCTAssertEqual(LaunchAtLoginCopy.detail, "登录 Mac 后自动打开 Lyria")
    }

    func testIsOnOnlyWhenEnabled() {
        XCTAssertTrue(LaunchAtLoginRules.isOn(statusEnabled: true))
        XCTAssertFalse(LaunchAtLoginRules.isOn(statusEnabled: false))
    }

    func testEnableSuccess() {
        XCTAssertEqual(
            LaunchAtLoginRules.toast(wantedOn: true, nowEnabled: true, requiresApproval: false, threw: false),
            LaunchAtLoginCopy.enabledToast
        )
    }

    func testDisableSuccess() {
        XCTAssertEqual(
            LaunchAtLoginRules.toast(wantedOn: false, nowEnabled: false, requiresApproval: false, threw: false),
            LaunchAtLoginCopy.disabledToast
        )
    }

    func testNeedsApprovalBeatsSuccessToast() {
        XCTAssertEqual(
            LaunchAtLoginRules.toast(wantedOn: true, nowEnabled: false, requiresApproval: true, threw: false),
            LaunchAtLoginCopy.needsApproval
        )
        XCTAssertTrue(
            LaunchAtLoginRules.shouldOpenSystemSettings(wantedOn: true, requiresApproval: true, threw: false)
        )
    }

    func testEnableFailed() {
        XCTAssertEqual(
            LaunchAtLoginRules.toast(wantedOn: true, nowEnabled: false, requiresApproval: false, threw: true),
            LaunchAtLoginCopy.enableFailed
        )
        XCTAssertFalse(
            LaunchAtLoginRules.shouldOpenSystemSettings(wantedOn: true, requiresApproval: true, threw: true)
        )
    }

    func testDisableFailed() {
        XCTAssertEqual(
            LaunchAtLoginRules.toast(wantedOn: false, nowEnabled: true, requiresApproval: false, threw: true),
            LaunchAtLoginCopy.disableFailed
        )
    }
}
