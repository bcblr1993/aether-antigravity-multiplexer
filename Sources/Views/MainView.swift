import AppKit
import Sparkle
import SwiftUI

final class MainWindowDelegate: NSObject, NSWindowDelegate {
    static let shared = MainWindowDelegate()
    func windowShouldClose(_ sender: NSWindow) -> Bool { sender.orderOut(nil); return false }
}

private struct MainWindowAccessor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.delegate = MainWindowDelegate.shared
            window.isReleasedWhenClosed = false
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            window.isMovableByWindowBackground = true
        }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct MainView: View {
    @ObservedObject var store: InstanceStore
    let updaterController: SPUStandardUpdaterController
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.openWindow) private var openWindow

    @State private var sidebarSelection: SidebarDestination = .all
    @State private var selectedInstanceID: String?
    @State private var searchText = ""
    @State private var showSettingsSheet = false
    @State private var showCreateSheet = false
    @State private var upgradeRequest: UpgradeRequest?
    @State private var pendingClear: ManagedInstance?
    @State private var pendingDestroy: ManagedInstance?
    @State private var consoleExpanded = true
    @State private var autoCheckUpdates = true

    private var appVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.0.0" }
    private var palette: TahoePalette { TahoePalette.resolve(theme: store.appTheme, systemScheme: systemScheme) }
    private var upgradableIDSet: Set<String> { Set(store.pendingUpgrades.map(\.id)) }

    private var filteredInstances: [ManagedInstance] {
        let bySidebar = store.instances.filter { item in
            switch sidebarSelection {
            case .all: return true
            case .running: return item.running
            case .activeTasks: return item.running && store.activity(for: item).state.isActiveTask
            case .unauthenticated: return !store.account(for: item).isLoggedIn
            case .upgradable: return upgradableIDSet.contains(item.id)
            case .account(let key):
                let acct = store.account(for: item)
                return acct.isLoggedIn && acct.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key
            case .unauthenticatedAccounts: return !store.account(for: item).isLoggedIn
            }
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return bySidebar }
        return bySidebar.filter { item in
            item.name.lowercased().contains(query) || store.alias(for: item).lowercased().contains(query) ||
            store.displayTitle(for: item).lowercased().contains(query) || store.account(for: item).email.lowercased().contains(query) ||
            store.activity(for: item).workspace.lowercased().contains(query) || item.profile.lowercased().contains(query) ||
            item.badgeLabel.lowercased().contains(query) || String(item.index) == query
        }
    }

    private var selectedInstance: ManagedInstance? {
        if let id = selectedInstanceID, let match = filteredInstances.first(where: { $0.id == id }) { return match }
        return filteredInstances.first
    }

    var body: some View {
        HStack(spacing: 0) {
            InstanceSidebarView(
                store: store, palette: palette, appVersion: appVersion, selection: $sidebarSelection,
                onUpgradeAll: { upgradeRequest = UpgradeRequest(instances: store.pendingUpgrades) },
                onOpenSettings: { autoCheckUpdates = updaterController.updater.automaticallyChecksForUpdates; showSettingsSheet = true }
            )
            VStack(spacing: 0) {
                unifiedToolbar
                HairlineDivider(color: palette.hairline)
                ZStack(alignment: .bottom) {
                    Group {
                        if store.viewMode == .split { splitWorkspace } else { galleryGridWorkspace }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    if store.busy || !store.output.isEmpty {
                        operationConsoleDrawer.transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
        }
        .background(palette.windowBackground.ignoresSafeArea()).frame(minWidth: 1040, minHeight: 660)
        .background(MainWindowAccessor()).preferredColorScheme(store.appTheme.colorScheme)
        .onAppear {
            store.openMainWindowHandler = { [openWindow] in openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }
            StatusBarController.shared.bind(store: store, updaterController: updaterController)
            autoCheckUpdates = updaterController.updater.automaticallyChecksForUpdates
            store.refresh()
            if selectedInstanceID == nil { selectedInstanceID = store.instances.first?.id }
        }
        .onChange(of: sidebarSelection) { _ in
            if let first = filteredInstances.first, selectedInstanceID == nil || !filteredInstances.contains(where: { $0.id == selectedInstanceID }) {
                selectedInstanceID = first.id
            }
        }
        .onChange(of: store.instances) { _ in
            if selectedInstanceID == nil || !store.instances.contains(where: { $0.id == selectedInstanceID }) {
                selectedInstanceID = filteredInstances.first?.id ?? store.instances.first?.id
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openMainWindowRequested)) { _ in openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }
        .onReceive(NotificationCenter.default.publisher(for: .openCreateInstanceRequested)) { _ in showCreateSheet = true }
        .onReceive(NotificationCenter.default.publisher(for: .openSettingsRequested)) { _ in autoCheckUpdates = updaterController.updater.automaticallyChecksForUpdates; showSettingsSheet = true }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { store.handleWorkspaceNotification($0) }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { store.handleWorkspaceNotification($0) }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)) { store.handleWorkspaceNotification($0) }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didHideApplicationNotification)) { store.handleWorkspaceNotification($0) }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnhideApplicationNotification)) { store.handleWorkspaceNotification($0) }
        .onReceive(Timer.publish(every: 2.5, on: .main, in: .common).autoconnect()) { _ in store.periodicTick() }
        .sheet(isPresented: $showCreateSheet) { CreateInstanceSheet(store: store, palette: palette) }
        .sheet(isPresented: $showSettingsSheet) {
            PreferencesSheet(store: store, palette: palette, autoCheckUpdates: Binding(get: { autoCheckUpdates }, set: { autoCheckUpdates = $0; updaterController.updater.automaticallyChecksForUpdates = $0 }), onCheckForUpdates: { updaterController.checkForUpdates(nil) })
        }
        .sheet(item: $upgradeRequest) { req in FastUpgradeSheet(store: store, instances: req.instances, palette: palette) { upgradeRequest = nil } }
        .sheet(item: $pendingClear) { item in DangerConfirmationSheet(mode: .clearWorkspace, item: item, busy: store.busy, palette: palette) { store.clearWorkspace(item) } }
        .sheet(item: $pendingDestroy) { item in DangerConfirmationSheet(mode: .destroyInstance, item: item, busy: store.busy, palette: palette) { store.destroy(item) } }
    }

    private var unifiedToolbar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Text(toolbarTitle).font(.system(size: 15, weight: .semibold)).foregroundStyle(palette.primaryText)
                    .lineLimit(1).truncationMode(.middle)
                Text("\(filteredInstances.count) 个").font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 8).frame(height: 20).background(Capsule(style: .continuous).fill(palette.pillBackground))
                    .fixedSize(horizontal: true, vertical: false)
            }
            .frame(maxWidth: 220, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 6)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11.5)).foregroundStyle(palette.tertiaryText)
                TextField("搜索实例、邮箱或工作区", text: $searchText).textFieldStyle(.plain).font(.system(size: 12))
                if !searchText.isEmpty {
                    Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 11.5)).foregroundStyle(palette.tertiaryText) }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10).frame(minWidth: 120, idealWidth: 170, maxWidth: 210, minHeight: 28, maxHeight: 28)
            .background(Capsule(style: .continuous).fill(palette.inputBackground))
            .overlay(Capsule(style: .continuous).strokeBorder(palette.hairline, lineWidth: 0.5))
            .layoutPriority(0)

            HStack(spacing: 2) {
                ForEach(InstanceViewMode.allCases) { mode in
                    let selected = store.viewMode == mode
                    Button { withAnimation(.easeOut(duration: 0.15)) { store.viewMode = mode } } label: {
                        HStack(spacing: 4) { Image(systemName: mode.symbol).font(.system(size: 11)); Text(mode.title).font(.system(size: 11.5, weight: .medium)) }
                            .foregroundStyle(selected ? palette.primaryText : palette.secondaryText).padding(.horizontal, 9).frame(height: 24)
                            .background(Capsule(style: .continuous).fill(selected ? palette.groupBackground : Color.clear))
                            .shadow(color: selected ? palette.cardShadow : .clear, radius: 1, y: 1)
                    }.buttonStyle(.plain)
                }
            }
            .padding(2).background(Capsule(style: .continuous).fill(palette.inputBackground)).overlay(Capsule(style: .continuous).strokeBorder(palette.hairline, lineWidth: 0.5))
            .fixedSize(horizontal: true, vertical: false)

            HStack(spacing: 6) {
                Button { store.maskAccountEmails.toggle() } label: { Image(systemName: store.maskAccountEmails ? "eye" : "eye.slash").font(.system(size: 12)) }
                    .buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true)).help(store.maskAccountEmails ? "显示完整邮箱" : "隐藏邮箱")
                    .fixedSize(horizontal: true, vertical: false)
                if store.visibleWindowCount > 0 {
                    Button("收起 (\(store.visibleWindowCount))") { store.collapseAllToMonitorWall() }
                        .buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                        .fixedSize(horizontal: true, vertical: false)
                }
                if store.runningCloneCount > 0 {
                    Button("退出分身") { store.quitAllClones() }
                        .buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                        .fixedSize(horizontal: true, vertical: false)
                }
                Button { showCreateSheet = true } label: {
                    HStack(spacing: 4) { Image(systemName: "plus").font(.system(size: 11.5, weight: .bold)); Text("新建实例") }
                }
                .buttonStyle(AppleButtonStyle(palette: palette, tone: .primary, compact: true))
                .fixedSize(horizontal: true, vertical: false)
            }
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
            .liquidGlassGroup(spacing: 6)
        }
        .padding(.horizontal, 16).frame(height: 54).background(palette.toolbarGlassTint)
    }

    private var toolbarTitle: String {
        switch sidebarSelection {
        case .all: return "全部实例"
        case .running: return "运行中实例"
        case .activeTasks: return "执行任务中"
        case .unauthenticated: return "未登录实例"
        case .upgradable: return "可升级实例"
        case .unauthenticatedAccounts: return "待登录授权"
        case .account(let key):
            let display = store.accountGroups.first(where: { $0.email.lowercased() == key })?.email ?? key
            return store.maskAccountEmails ? AccountDetector.maskEmail(display) : display
        }
    }

    private var splitWorkspace: some View {
        HStack(spacing: 0) {
            ScrollView {
                if filteredInstances.isEmpty { emptyStateView(compact: true) }
                else {
                    LazyVStack(spacing: 3) {
                        ForEach(filteredInstances) { item in
                            InstanceListRow(item: item, store: store, palette: palette, isSelected: selectedInstance?.id == item.id, canUpgrade: store.canUpgrade && upgradableIDSet.contains(item.id)) { selectedInstanceID = item.id }
                        }
                    }.padding(8).padding(.bottom, (store.busy || !store.output.isEmpty) ? 56 : 12)
                }
            }.frame(width: 295).background(palette.listBackground)
            Rectangle().fill(palette.hairline).frame(width: 0.5)
            Group {
                if let item = selectedInstance {
                    InstanceDetailInspector(item: item, store: store, palette: palette, onUpgrade: { upgradeRequest = UpgradeRequest(instances: [item]) }, onClearWorkspace: { pendingClear = item }, onDestroy: { pendingDestroy = item })
                        .padding(.bottom, (store.busy || !store.output.isEmpty) ? (consoleExpanded ? 176 : 48) : 0)
                } else { emptyStateView(compact: false) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(palette.inspectorBackground)
        }
    }

    private var galleryGridWorkspace: some View {
        ScrollView {
            if filteredInstances.isEmpty { emptyStateView(compact: false) }
            else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 270, maximum: 360), spacing: 14)], spacing: 14) {
                    ForEach(filteredInstances) { item in
                        InstanceGalleryCard(item: item, store: store, palette: palette, onInspect: { selectedInstanceID = item.id; withAnimation(.easeOut(duration: 0.16)) { store.viewMode = .split } }, onUpgrade: { upgradeRequest = UpgradeRequest(instances: [item]) })
                    }
                }.padding(20).padding(.bottom, (store.busy || !store.output.isEmpty) ? (consoleExpanded ? 185 : 54) : 16)
            }
        }.background(palette.inspectorBackground)
    }

    private func emptyStateView(compact: Bool) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "square.grid.2x2").font(.system(size: compact ? 22 : 28)).foregroundStyle(palette.tertiaryText)
            Text(store.instances.isEmpty ? "未检测到 Antigravity 实例" : "没有符合筛选条件的实例").font(.system(size: compact ? 13 : 14, weight: .semibold)).foregroundStyle(palette.primaryText)
            Text(store.instances.isEmpty ? "请确认官方原版已安装或新建分身。" : "尝试切换左侧分组或清空搜索内容。").font(.system(size: 12)).foregroundStyle(palette.secondaryText).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity, minHeight: compact ? 240 : 320).padding(20)
    }

    private var operationConsoleDrawer: some View {
        GroupedInsetCard(palette: palette, cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    if store.busy { ProgressView().controlSize(.small) } else { Circle().fill(store.error == nil ? palette.sysGreen : palette.sysRed).frame(width: 7, height: 7) }
                    Text("操作记录").font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.primaryText)
                    if !store.operationStage.isEmpty { Text(store.operationStage).font(.system(size: 11.5)).foregroundStyle(palette.secondaryText).lineLimit(1) }
                    Spacer()
                    if let progress = store.operationProgress {
                        ProgressView(value: progress).progressViewStyle(.linear).tint(palette.sysBlue).frame(width: 110)
                        Text("\(Int(progress * 100))%").font(.system(size: 11, weight: .semibold, design: .monospaced)).monospacedDigit().foregroundStyle(palette.sysBlue)
                    }
                    Button(consoleExpanded ? "收起" : "展开") { withAnimation(.easeOut(duration: 0.16)) { consoleExpanded.toggle() } }.buttonStyle(AppleButtonStyle(palette: palette, tone: .subtle, compact: true))
                    if !store.busy { Button("✕") { store.clearConsoleOutput() }.buttonStyle(AppleButtonStyle(palette: palette, tone: .subtle, compact: true)) }
                }.padding(.horizontal, 14).frame(height: 38)
                if consoleExpanded {
                    HairlineDivider(color: palette.hairline)
                    ScrollViewReader { proxy in
                        ScrollView {
                            Text(store.output.isEmpty ? "正在执行操作…" : store.output).font(.system(size: 11, design: .monospaced)).foregroundStyle(palette.secondaryText)
                                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(10).id("consoleEnd")
                        }.frame(height: 112).onChange(of: store.output) { _ in withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo("consoleEnd", anchor: .bottom) } }
                    }
                }
            }
        }.padding(.horizontal, 16).padding(.bottom, 12)
    }
}
