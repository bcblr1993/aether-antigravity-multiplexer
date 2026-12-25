import XCTest
import AppKit
import Sparkle
@testable import AntigravityMultiplexer

final class UpdateTests: XCTestCase {
    @MainActor func testOnlyLatestRelease() async {
        XCTAssertEqual(ReleaseNotesView.lines("## v3.4.0\n### 界面\n- **深色**\n## v3.3.0\n旧版"), ["### 界面", "- **深色**"])
        XCTAssertEqual(ReleaseNotesView.lines("单行说明"), ["单行说明"])
        XCTAssertEqual(ReleaseNotesView.lines(" \n "), ["此版本暂未提供更新说明。"])
    }

    @MainActor func testCheckAndDownloadCancellation() async {
        _ = NSApplication.shared
        let driver = UpdateDriver()
        var calls = 0
        driver.showUserInitiatedUpdateCheck { calls += 1 }
        XCTAssertTrue(driver.isVisible)
        driver.dismiss()
        driver.dismiss()
        XCTAssertFalse(driver.isVisible)
        XCTAssertEqual(calls, 1)
        driver.showDownloadInitiated { calls += 1 }
        driver.showDownloadDidReceiveExpectedContentLength(0)
        XCTAssertNil(driver.progress)
        driver.showDownloadDidReceiveExpectedContentLength(100)
        driver.showDownloadDidReceiveData(ofLength: 37)
        XCTAssertEqual(driver.progress, 0.37)
        driver.showDownloadDidReceiveData(ofLength: 80)
        XCTAssertEqual(driver.progress, 1)
        driver.dismiss()
        XCTAssertEqual(calls, 2)
    }

    @MainActor func testExtractionAndRelaunch() async {
        _ = NSApplication.shared
        let driver = UpdateDriver()
        var choices = [SPUUserUpdateChoice]()
        driver.showDownloadDidStartExtractingUpdate()
        driver.showExtractionReceivedProgress(0.6)
        XCTAssertEqual(driver.progress, 0.6)
        driver.dismiss()
        XCTAssertTrue(driver.isVisible)
        driver.showReady { choices.append($0) }
        driver.dismiss()
        driver.confirm()
        XCTAssertEqual(choices, [.dismiss])
        driver.showReady { choices.append($0) }
        driver.confirm()
        driver.confirm()
        XCTAssertEqual(choices, [.dismiss, .install])
    }

    @MainActor func testAcknowledgementAndReentry() async {
        _ = NSApplication.shared
        let driver = UpdateDriver()
        let error = NSError(domain: "Test", code: 1)
        var calls = 0
        driver.showUpdaterError(error) {
            calls += 1
            driver.showUpdateNotFoundWithError(error) { calls += 1 }
        }
        XCTAssertTrue(driver.page.failure)
        driver.confirm()
        XCTAssertFalse(driver.page.failure)
        XCTAssertTrue(driver.isVisible)
        driver.dismiss()
        XCTAssertEqual(calls, 2)
        driver.showUpdateInstalledAndRelaunched(true) { calls += 1 }
        driver.confirm()
        XCTAssertEqual(calls, 3)
    }

    @MainActor func testOfferChoicesAndCriticalUpdate() async {
        _ = NSApplication.shared
        let driver = UpdateDriver()
        var choices = [SPUUserUpdateChoice]()
        for critical in [false, false, true] {
            driver.offer(version: "4.0", size: 123, notes: "### 版本说明", critical: critical,
                         downloaded: critical, details: nil, activate: false) { choices.append($0) }
            XCTAssertEqual(driver.canSkip, !critical)
            XCTAssertEqual(driver.page.action, critical ? "安装并重启" : "下载更新")
            if choices.isEmpty { driver.dismiss() }
            else if critical { driver.skipVersion(); driver.confirm() }
            else { driver.skipVersion() }
            driver.confirm()
        }
        XCTAssertEqual(choices, [.dismiss, .skip, .install])
    }
}
