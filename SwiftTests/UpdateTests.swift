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

    func testProgressLineAndDecoder() {
        let parsed = InstanceStore.parseProgressLine("[PROGRESS:62] 正在验证副本\r")
        XCTAssertEqual(parsed?.progress, 0.62)
        XCTAssertEqual(parsed?.message, "正在验证副本")
        XCTAssertEqual(InstanceStore.parseProgressLine("[PROGRESS:140] done")?.progress, 1.0)
        XCTAssertNil(InstanceStore.parseProgressLine("normal output line"))

        var decoder = ScriptOutputDecoder()
        let utf8Bytes = Array("中文进度\n".utf8)
        XCTAssertEqual(decoder.append(Data(utf8Bytes.prefix(4))), "")
        XCTAssertEqual(decoder.append(Data(utf8Bytes.dropFirst(4))), "中文进度\n")
        XCTAssertEqual(decoder.append(Data("tail".utf8), finishing: true), "tail")
    }

    func testTaskRunStateSortPriorityAndSortOrder() {
        XCTAssertGreaterThan(TaskRunState.needsAttention.sortPriority, TaskRunState.error.sortPriority)
        XCTAssertGreaterThan(TaskRunState.error.sortPriority, TaskRunState.stalled.sortPriority)
        XCTAssertGreaterThan(TaskRunState.stalled.sortPriority, TaskRunState.runningTask.sortPriority)
        XCTAssertGreaterThan(TaskRunState.runningTask.sortPriority, TaskRunState.idle.sortPriority)
        XCTAssertGreaterThan(TaskRunState.idle.sortPriority, TaskRunState.stopped.sortPriority)
        XCTAssertEqual(InstanceSortOrder.allCases.count, 5)
    }

    func testLogAnalyzerParsing() {
        let mainErr = InstanceLogAnalyzer.parseMainLine("[2026-12-28 10:00:01] [error] Failed to proxy request", id: 1)
        XCTAssertEqual(mainErr.level, .error)
        XCTAssertEqual(mainErr.timestamp, "2026-12-28 10:00:01")
        XCTAssertEqual(mainErr.message, "Failed to proxy request")

        let lsWarn = InstanceLogAnalyzer.parseServerLine("ERROR: logging before google.Init: W1228 10:01:02.123456 999 auth.go:42] token source missing", id: 2)
        XCTAssertEqual(lsWarn.level, .warning)
        XCTAssertEqual(lsWarn.message, "token source missing")
    }
}
