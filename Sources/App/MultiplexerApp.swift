import AppKit
import Combine
import Sparkle
import SwiftUI

final class MultiplexerUpdaterDelegate: NSObject, SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        let nsError = error as NSError
        NSLog("[Sparkle] Update aborted: domain=%@, code=%ld, description=%@", nsError.domain, nsError.code, nsError.localizedDescription)
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        if let error = error {
            let nsError = error as NSError
            NSLog("[Sparkle] Update cycle error: domain=%@, code=%ld, description=%@", nsError.domain, nsError.code, nsError.localizedDescription)
        }
    }
}

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    static let shared = StatusBarController()

    private(set) weak var store: InstanceStore?
    private weak var updaterController: UpdateController?
    private var statusItem: NSStatusItem?
    private var cancellable: AnyCancellable?
    private var lastSymbolName = ""

    func bind(store: InstanceStore, updaterController: UpdateController) {
        let alreadyBound = self.store === store && cancellable != nil
        self.store = store
        self.updaterController = updaterController
        if statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.button?.image = NSImage(systemSymbolName: "square.grid.2x2.fill", accessibilityDescription: "Aether Antigravity Multiplexer")
            item.button?.imagePosition = .imageLeading
            let menu = NSMenu()
            menu.delegate = self
            item.menu = menu
            statusItem = item
        }
        guard !alreadyBound else {
            refreshStatusButton()
            return
        }
        cancellable = store.objectWillChange
            .throttle(for: .milliseconds(250), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.refreshStatusButton() }
            }
        refreshStatusButton()
    }

    func refreshStatusButton() {
        guard let button = statusItem?.button, let store else { return }
        let attention = store.instances.filter { $0.running && store.activity(for: $0).state == .needsAttention }.count
        let stalled = store.instances.filter { $0.running && store.activity(for: $0).state == .stalled }.count
        let active = store.activeTaskCount

        let (symbolName, title): (String, String) = attention > 0
            ? ("bell.badge.fill", " \(attention)待确认")
            : stalled > 0 ? ("clock.badge.exclamationmark.fill", " \(stalled)挂起")
            : active > 0 ? ("bolt.fill", " \(active)")
            : ("square.grid.2x2.fill", "")

        if lastSymbolName != symbolName {
            button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Aether Antigravity Multiplexer")
            lastSymbolName = symbolName
        }
        if button.title != title { button.title = title }
    }

    static func instanceMenuTitle(for item: ManagedInstance, store: InstanceStore) -> String {
        let acct = store.account(for: item)
        let emailPart = acct.isLoggedIn ? " (\(acct.displayEmail(masked: store.maskAccountEmails)))" : ""
        return "\(String(format: "#%02d", item.index)) \(store.displayTitle(for: item))\(emailPart)"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let store else { return }

        let memPart = store.totalRunningRssBytes > 0 ? " · \(store.totalRunningMemoryLabel)" : ""
        let taskPart = store.activeTaskCount > 0 ? " · \(store.activeTaskCount) 任务" : ""
        let header = NSMenuItem(title: "实例列表 (\(store.runningCount)/\(store.instances.count) 运行\(taskPart)\(memPart))", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        for item in store.instances {
            let act = store.activity(for: item)

            let hint = (store.globalHotkeysEnabled && item.index <= 9) ? " [⌥\(item.index)]" : ""
            let title = "\(Self.instanceMenuTitle(for: item, store: store)) · \(act.state.label)\(hint)"
            let entry = makeItem(title: title, action: #selector(openInstanceAction(_:)), object: item.id)
            entry.image = Self.statusImage(item.running, act.state)
            menu.addItem(entry)
        }

        menu.addItem(.separator())
        menu.addItem(makeItem(title: "新建分身实例…", action: #selector(createInstanceAction)))
        if !store.pendingUpgrades.isEmpty && store.canUpgrade {
            menu.addItem(makeItem(title: "一键升级全部 (\(store.pendingUpgrades.count))…", action: #selector(upgradeAllAction)))
        }
        menu.addItem(makeItem(title: "收起全部窗口 (⌥0)", action: #selector(collapseAllAction)))
        if store.runningCloneCount > 0 {
            menu.addItem(makeItem(title: "安全退出所有分身 (\(store.runningCloneCount))", action: #selector(quitAllClonesAction)))
        }

        let dockParent = NSMenuItem(title: "指定 Dock 栏显示实例 (\(store.dockVisibleInstanceIDs.count))", action: nil, keyEquivalent: "")
        let dockSubmenu = NSMenu()
        for item in store.instances {
            let pinItem = makeItem(title: Self.instanceMenuTitle(for: item, store: store), action: #selector(toggleDockPinAction(_:)), object: item.id)
            pinItem.state = store.isShownInDock(item) ? .on : .off
            dockSubmenu.addItem(pinItem)
        }
        dockParent.submenu = dockSubmenu
        menu.addItem(dockParent)

        menu.addItem(.separator())
        menu.addItem(makeItem(title: "打开主窗口", action: #selector(openMainWindowAction)))
        menu.addItem(makeItem(title: AppearanceStore.shared.isMiniMode ? "展开完整窗口" : "切换到迷你模式", action: #selector(toggleMiniModeAction)))
        menu.addItem(makeItem(title: "检查软件更新…", action: #selector(checkForUpdatesAction)))
        menu.addItem(makeItem(title: "退出管理器", action: #selector(quitAppAction), keyEquivalent: "q"))
    }

    private func makeItem(title: String, action: Selector, object: Any? = nil, keyEquivalent: String = "") -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        menuItem.representedObject = object
        menuItem.target = self
        return menuItem
    }

    static func statusImage(_ running: Bool, _ state: TaskRunState) -> NSImage? {
        let symbol: String
        switch state {
        case .runningTask: symbol = "waveform.path.ecg"
        case .needsAttention: symbol = "bell"
        case .stalled, .error: symbol = "exclamationmark.triangle"
        case .idle, .stopped: symbol = "circle.fill"
        }
        return NSImage(systemSymbolName: running ? symbol : "circle", accessibilityDescription: nil)
    }

    @objc func openInstanceAction(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let item = store?.instances.first(where: { $0.id == id }) else { return }
        store?.open(item)
    }

    @objc func toggleDockPinAction(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let item = store?.instances.first(where: { $0.id == id }) else { return }
        store?.toggleShowInDock(item)
    }

    @objc func collapseAllAction() { store?.collapseAllToMonitorWall() }
    @objc func quitAllClonesAction() { store?.quitAllClones() }
    @objc func createInstanceAction() {
        openMainWindowAction()
        NotificationCenter.default.post(name: .openCreateInstanceRequested, object: nil)
    }
    @objc func upgradeAllAction() {
        openMainWindowAction()
        NotificationCenter.default.post(name: .openUpgradeAllRequested, object: nil)
    }

    @objc func openMainWindowAction() {
        if AppearanceStore.shared.isMiniMode { AppearanceStore.shared.isMiniMode = false }
        for window in NSApp.windows where !(window is NSPanel) && !window.isSheet && window.canBecomeMain {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        if let handler = store?.openMainWindowHandler {
            handler()
        } else {
            NotificationCenter.default.post(name: .openMainWindowRequested, object: nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @objc func toggleMiniModeAction() {
        AppearanceStore.shared.isMiniMode.toggle()
        if !AppearanceStore.shared.isMiniMode { openMainWindowAction() }
    }

    @objc func checkForUpdatesAction() {
        NSApp.activate(ignoringOtherApps: true)
        updaterController?.checkForUpdates()
    }

    @objc func quitAppAction() { NSApp.terminate(nil) }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @MainActor func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        guard let store = InstanceStore.current else { return nil }
        let menu = NSMenu()

        let pinHeader = NSMenuItem(title: "勾选要在 Dock 栏显示的实例 (可多选)", action: nil, keyEquivalent: "")
        pinHeader.isEnabled = false
        menu.addItem(pinHeader)

        for item in store.instances {
            let pinItem = NSMenuItem(
                title: StatusBarController.instanceMenuTitle(for: item, store: store),
                action: #selector(StatusBarController.toggleDockPinAction(_:)),
                keyEquivalent: ""
            )
            pinItem.state = store.isShownInDock(item) ? .on : .off
            pinItem.representedObject = item.id
            pinItem.target = StatusBarController.shared
            menu.addItem(pinItem)
        }

        menu.addItem(.separator())
        let openHeader = NSMenuItem(title: "快速打开 / 切换实例", action: nil, keyEquivalent: "")
        openHeader.isEnabled = false
        menu.addItem(openHeader)

        for item in store.instances {
            let act = store.activity(for: item)
            let openItem = NSMenuItem(
                title: "\(StatusBarController.instanceMenuTitle(for: item, store: store)) · \(act.state.label)",
                action: #selector(StatusBarController.openInstanceAction(_:)),
                keyEquivalent: ""
            )
            openItem.image = StatusBarController.statusImage(item.running, act.state)
            openItem.representedObject = item.id
            openItem.target = StatusBarController.shared
            menu.addItem(openItem)
        }
        return menu
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if AppearanceStore.shared.isMiniMode { AppearanceStore.shared.isMiniMode = false }
        for window in sender.windows where !(window is NSPanel) && !window.isSheet && window.canBecomeMain {
            if let sheet = window.attachedSheet { sheet.makeKeyAndOrderFront(nil) } else { window.makeKeyAndOrderFront(nil) }
            sender.activate(ignoringOtherApps: true)
            return true
        }
        NotificationCenter.default.post(name: .openMainWindowRequested, object: nil)
        sender.activate(ignoringOtherApps: true)
        return true
    }
}

@main
struct AntigravityMultiplexerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = InstanceStore()

    private let updaterController = UpdateController()

    var body: some Scene {
        Window("Aether Antigravity Multiplexer", id: "main") {
            MainView(store: store, appearance: AppearanceStore.shared, updaterController: updaterController)
        }
        .defaultSize(width: 1160, height: 780)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建分身实例…") {
                    NotificationCenter.default.post(name: .openCreateInstanceRequested, object: nil)
                }
                .keyboardShortcut("n", modifiers: .command)
                Divider()
                Button("显示主窗口") {
                    Task { @MainActor in StatusBarController.shared.openMainWindowAction() }
                }
                .keyboardShortcut("0")
                Button("切换迷你模式") {
                    Task { @MainActor in StatusBarController.shared.toggleMiniModeAction() }
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
            }
            CommandMenu("实例") {
                Button("调出当前选中实例") {
                    NotificationCenter.default.post(name: .openSelectedInstanceRequested, object: nil)
                }
                .keyboardShortcut(.return, modifiers: .command)
                Button("选择上一个实例") {
                    NotificationCenter.default.post(name: .selectPreviousInstanceRequested, object: nil)
                }
                .keyboardShortcut(.upArrow, modifiers: .command)
                Button("选择下一个实例") {
                    NotificationCenter.default.post(name: .selectNextInstanceRequested, object: nil)
                }
                .keyboardShortcut(.downArrow, modifiers: .command)
                Divider()
                Button("搜索实例…") {
                    NotificationCenter.default.post(name: .focusSearchRequested, object: nil)
                }
                .keyboardShortcut("f", modifiers: .command)
                Button("刷新实例状态") {
                    NotificationCenter.default.post(name: .refreshInstancesRequested, object: nil)
                }
                .keyboardShortcut("r", modifiers: .command)
                Divider()
                Button("收起全部窗口") {
                    Task { @MainActor in store.collapseAllToMonitorWall() }
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .appInfo) {
                Button("关于 Aether Antigravity Multiplexer") { updaterController.about() }
                Divider()
                Button("检查软件更新…") { updaterController.checkForUpdates() }
            }
            CommandGroup(replacing: .appSettings) {
                Button("设置…") {
                    NotificationCenter.default.post(name: .openSettingsRequested, object: nil)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}
