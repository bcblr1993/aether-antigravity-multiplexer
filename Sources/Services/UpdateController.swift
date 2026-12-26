import AppKit
import Sparkle
import SwiftUI

@MainActor
final class UpdateController {
    private let driver = UpdateDriver()
    private let delegate = MultiplexerUpdaterDelegate()
    private(set) lazy var updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: delegate)
    private var started = false

    init() { start() }

    private func start() {
        do { try updater.start(); started = true }
        catch { driver.showUpdaterError(error, acknowledgement: {}) }
    }

    func checkForUpdates() {
        if driver.isVisible { driver.showUpdateInFocus(); return }
        if !started { start() }
        if started { updater.checkForUpdates() }
    }

    func about() {
        if driver.isVisible { driver.showUpdateInFocus(); return }
        driver.about { [weak self] in self?.checkForUpdates() }
    }
}

@MainActor
final class UpdateDriver: NSObject, SPUUserDriver, ObservableObject, NSWindowDelegate {
    struct Page {
        let title, symbol, message: String
        var action: String?
        var cancel: String?
        var busy = false
        var version: String?
        var size: UInt64 = 0
        var failure = false
    }

    @Published private(set) var page = Page(title: "", symbol: "arrow.down.circle", message: "")
    @Published private(set) var notes = ""
    @Published private(set) var progress: Double?
    private var expected: UInt64 = 0
    private var received: UInt64 = 0
    private var accept, cancel, skip: (() -> Void)?
    private var panel: NSPanel?
    private var hostView: NSHostingView<UpdatePage>?
    var isVisible: Bool { panel?.isVisible == true }
    var canSkip: Bool { skip != nil }
    var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—" }

    private func present(_ next: Page, notes: String = "", accept: (() -> Void)? = nil,
                         cancel: (() -> Void)? = nil, skip: (() -> Void)? = nil, activate: Bool = true) {
        self.accept = accept
        self.cancel = cancel
        self.skip = skip
        self.notes = notes
        progress = nil
        page = next
        let window = panel ?? NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        let first = panel == nil
        panel = window
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.hidesOnDeactivate = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = next.title
        window.appearance = AppearanceStore.shared.resolvedNSAppearance
        window.delegate = self
        window.standardWindowButton(.closeButton)?.isHidden = true
        let host = hostView ?? NSHostingView(rootView: UpdatePage(driver: self, appearance: .shared))
        host.rootView = UpdatePage(driver: self, appearance: .shared)
        hostView = host
        let size = host.fittingSize
        host.sizingOptions = []
        if window.contentView !== host { window.contentView = host }
        window.setContentSize(size)
        if first { window.center() }
        if activate { showUpdateInFocus() } else { window.orderFront(nil) }
    }

    func showUpdateInFocus() {
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { dismiss(); return false }
    func confirm() { finish(accept) }
    func dismiss() { finish(cancel) }
    func skipVersion() { finish(skip) }

    private func finish(_ callback: (() -> Void)?) {
        guard let callback else { return }
        // Sparkle can synchronously present the next step from a reply.
        dismissUpdateInstallation()
        callback()
    }

    func dismissUpdateInstallation() {
        accept = nil
        cancel = nil
        skip = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        hostView = nil
        panel = nil
    }

    func about(check: @escaping () -> Void) {
        present(Page(title: "Aether Antigravity Multiplexer", symbol: "square.grid.2x2", message: "在一处管理独立实例、切换工作区并查看运行状态。", action: "检查更新", cancel: "关闭"), accept: check, cancel: {})
    }

    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        present(Page(title: "自动检查更新", symbol: "clock.arrow.circlepath", message: "允许定期检查新版本？可随时在设置中更改。", action: "允许", cancel: "暂不允许"),
                accept: { reply(.init(automaticUpdateChecks: true, sendSystemProfile: false)) },
                cancel: { reply(.init(automaticUpdateChecks: false, sendSystemProfile: false)) })
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        present(Page(title: "正在检查更新", symbol: "arrow.triangle.2.circlepath", message: "正在获取可用版本…", cancel: "取消", busy: true), cancel: cancellation)
    }

    func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        let details = item.isInformationOnlyUpdate ? item.infoURL : nil
        offer(version: item.displayVersionString, size: item.contentLength, notes: item.itemDescription ?? "",
              critical: item.isCriticalUpdate, downloaded: state.stage != .notDownloaded, details: details,
              activate: state.userInitiated, reply: reply)
    }

    func offer(version: String, size: UInt64, notes: String, critical: Bool, downloaded: Bool,
               details: URL?, activate: Bool, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        let action = details != nil ? "查看详情" : (downloaded ? "安装并重启" : "下载更新")
        let page = Page(title: critical ? "重要更新" : "发现新版本", symbol: "arrow.down.circle",
                        message: "更新内容", action: action, cancel: "稍后提醒", version: version, size: size)
        present(page, notes: notes, accept: {
            if let details {
                if details.scheme == "https" { NSWorkspace.shared.open(details) }
                reply(.dismiss)
            } else { reply(.install) }
        }, cancel: { reply(.dismiss) }, skip: critical ? nil : { reply(.skip) }, activate: activate)
    }

    func showUpdateReleaseNotes(with data: SPUDownloadData) {
        if page.version != nil { notes = String(decoding: data.data, as: UTF8.self) }
    }

    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {
        if notes.isEmpty { notes = "暂时无法加载更新说明。" }
    }

    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        present(Page(title: "暂无可用更新", symbol: "checkmark.circle", message: "当前没有适用于这台 Mac 的新版本。", action: "完成"), accept: acknowledgement, cancel: acknowledgement)
    }

    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        present(Page(title: "更新未完成", symbol: "exclamationmark.triangle", message: error.localizedDescription, action: "关闭", failure: true), accept: acknowledgement, cancel: acknowledgement)
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        expected = 0
        received = 0
        present(Page(title: "正在下载更新", symbol: "arrow.down.circle", message: "下载完成后将验证安装包。", cancel: "取消下载", busy: true), cancel: cancellation)
    }

    func showDownloadDidReceiveExpectedContentLength(_ length: UInt64) {
        expected = length
        received = 0
        progress = length > 0 ? 0 : nil
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        received += length
        if expected > 0 { progress = min(1, Double(received) / Double(expected)) }
    }

    func showDownloadDidStartExtractingUpdate() {
        present(Page(title: "正在准备安装", symbol: "shippingbox", message: "正在解压并验证更新…", busy: true))
    }

    func showExtractionReceivedProgress(_ value: Double) { progress = min(1, max(0, value)) }

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        present(Page(title: "更新已就绪", symbol: "checkmark.circle", message: "立即重启管理器，或在下次退出时安装。", action: "安装并重启", cancel: "退出时安装"),
                accept: { reply(.install) }, cancel: { reply(.dismiss) })
    }

    func showInstallingUpdate(withApplicationTerminated terminated: Bool, retryTerminatingApplication retry: @escaping () -> Void) {
        present(Page(title: "正在安装更新", symbol: "arrow.clockwise", message: terminated ? "正在替换应用…" : "正在等待管理器退出…", action: terminated ? nil : "重试退出", busy: true), accept: terminated ? nil : retry)
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        present(Page(title: "更新已完成", symbol: "checkmark.circle", message: "新版本已安装。", action: "完成"), accept: acknowledgement, cancel: acknowledgement)
    }
}
