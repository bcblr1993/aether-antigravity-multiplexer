import AppKit
import Sparkle
import SwiftUI

final class MainWindowDelegate: NSObject, NSWindowDelegate {
    static let shared = MainWindowDelegate()
    func windowShouldClose(_ sender: NSWindow) -> Bool { sender.orderOut(nil); return false }
}

private struct MainWindowAccessor: NSViewRepresentable {
    let transparency: Double
    let colorStudy: AetherColorStudySnapshot
    let isDark: Bool
    let nsAppearance: NSAppearance?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { if let window = view.window { configure(window) } }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { if let window = nsView.window { configure(window) } }
    }

    private func configure(_ window: NSWindow) {
        window.delegate = MainWindowDelegate.shared
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.styleMask.insert(.fullSizeContentView)
        window.isMovableByWindowBackground = false
        window.minSize = NSSize(width: 1040, height: 660)
        if window.appearance != nsAppearance { window.appearance = nsAppearance }
        if transparency > 0.001 && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            window.isOpaque = false
            window.backgroundColor = .clear
        } else {
            let sample = AetherColorStudySpectrum.sample(style: colorStudy.style, position: colorStudy.position, isDark: isDark)
            window.isOpaque = true
            window.backgroundColor = sample.stageRGB.nsColor(alpha: 1.0)
        }
    }
}

struct MainView: View {
    @ObservedObject var store: InstanceStore
    @ObservedObject var appearance: AppearanceStore
    let updaterController: UpdateController
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Namespace private var toolbarNS
    @FocusState private var searchFocused: Bool
    @State private var sidebarSelection: SidebarDestination = .all
    @State private var selectedInstanceID: String?
    @State private var searchText = ""
    @State private var showSettingsSheet = false
    @State private var showCreateSheet = false
    @State private var upgradeRequest: UpgradeRequest?
    @State private var pendingClear: ManagedInstance?
    @State private var pendingDestroy: ManagedInstance?
    @State private var inspectingLogs: ManagedInstance?
    @State private var consoleExpanded = true
    @State private var autoCheckUpdates = true

    private var appVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "4.6.0" }
    private var isModalPresented: Bool {
        showSettingsSheet || showCreateSheet || upgradeRequest != nil || pendingClear != nil || pendingDestroy != nil || inspectingLogs != nil
    }
    private var palette: TahoePalette {
        appearance.resolvePalette(systemScheme: systemScheme)
    }

    private var filteredInstances: [ManagedInstance] {
        let bySidebar = store.instances.filter { item in
            switch sidebarSelection {
            case .all: return true
            case .running: return item.running
            case .activeTasks: return item.running && store.activity(for: item).state.isActiveTask
            case .unauthenticated: return !store.account(for: item).isLoggedIn
            case .upgradable: return store.canUpgrade(item)
            case .account(let key):
                let acct = store.account(for: item)
                return acct.isLoggedIn && acct.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key
            case .unauthenticatedAccounts: return !store.account(for: item).isLoggedIn
            }
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matched = query.isEmpty ? bySidebar : bySidebar.filter { item in
            item.name.lowercased().contains(query) || store.alias(for: item).lowercased().contains(query) ||
            store.displayTitle(for: item).lowercased().contains(query) || store.account(for: item).email.lowercased().contains(query) ||
            store.activity(for: item).workspace.lowercased().contains(query) || item.profile.lowercased().contains(query) ||
            item.badgeLabel.lowercased().contains(query) || String(item.index) == query
        }
        return store.sortedInstances(matched)
    }

    private func resolvedSelection(in items: [ManagedInstance]) -> ManagedInstance? {
        if let id = selectedInstanceID, let match = items.first(where: { $0.id == id }) { return match }
        return items.first
    }

    var body: some View {
        let visibleInstances = filteredInstances
        let activeSelection = resolvedSelection(in: visibleInstances)
        HStack(spacing: 0) {
            InstanceSidebarView(
                store: store, appearance: appearance, palette: palette, appVersion: appVersion, selection: $sidebarSelection,
                onUpgradeAll: { upgradeRequest = UpgradeRequest(instances: store.pendingUpgrades, force: false) },
                onOpenSettings: {
                    if appearance.isMiniMode { appearance.isMiniMode = false }
                    autoCheckUpdates = updaterController.updater.automaticallyChecksForUpdates
                    showSettingsSheet = true
                }
            )
            VStack(spacing: 0) {
                unifiedToolbar(count: visibleInstances.count)
                AetherInstrumentHairline(color: palette.hairline)
                ZStack(alignment: .bottom) {
                    Group {
                        if store.viewMode == .split { splitWorkspace(items: visibleInstances, selected: activeSelection).transition(.opacity) }
                        else { galleryGridWorkspace(items: visibleInstances).transition(.opacity) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(AetherVisual.anim(AetherVisual.pageFade, reduceMotion: reduceMotion, style: appearance.animationStyle), value: store.viewMode)

                    if store.busy || !store.output.isEmpty {
                        operationConsoleDrawer.transition(AetherVisual.toastArrive(reduceMotion: reduceMotion))
                    }
                }
            }
        }
        .background(
            AetherWindowBackdropView(colorStudy: appearance.colorStudySnapshot, transparency: appearance.windowTransparency, isDark: palette.isDark)
                .ignoresSafeArea()
        )
        .frame(minWidth: 1040, minHeight: 660)
        .background(
            MainWindowAccessor(
                transparency: appearance.windowTransparency, colorStudy: appearance.colorStudySnapshot,
                isDark: palette.isDark, nsAppearance: appearance.resolvedNSAppearance
            )
        )
        .preferredColorScheme(appearance.appTheme.colorScheme)
        .onAppear {
            store.openMainWindowHandler = { [openWindow] in openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }
            StatusBarController.shared.bind(store: store, updaterController: updaterController)
            MiniDialPanelController.shared.bind(store: store, appearance: appearance)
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
        .onReceive(NotificationCenter.default.publisher(for: .openCreateInstanceRequested)) { _ in
            if appearance.isMiniMode { StatusBarController.shared.openMainWindowAction() }
            showCreateSheet = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .openUpgradeAllRequested)) { _ in
            guard !store.pendingUpgrades.isEmpty, store.canUpgrade else { return }
            if appearance.isMiniMode { StatusBarController.shared.openMainWindowAction() }
            upgradeRequest = UpgradeRequest(instances: store.pendingUpgrades, force: false)
        }
        .onReceive(NotificationCenter.default.publisher(for: .openSettingsRequested)) { _ in
            if appearance.isMiniMode { StatusBarController.shared.openMainWindowAction() }
            autoCheckUpdates = updaterController.updater.automaticallyChecksForUpdates
            showSettingsSheet = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .focusSearchRequested)) { _ in
            guard !isModalPresented else { return }
            if appearance.isMiniMode { StatusBarController.shared.openMainWindowAction() }
            searchFocused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .refreshInstancesRequested)) { _ in
            store.refresh(force: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: .selectPreviousInstanceRequested)) { _ in
            guard !isModalPresented else { return }
            selectAdjacentInstance(offset: -1)
        }
        .onReceive(NotificationCenter.default.publisher(for: .selectNextInstanceRequested)) { _ in
            guard !isModalPresented else { return }
            selectAdjacentInstance(offset: 1)
        }
        .onReceive(NotificationCenter.default.publisher(for: .openSelectedInstanceRequested)) { _ in
            guard !isModalPresented, let target = resolvedSelection(in: filteredInstances) else { return }
            store.open(target)
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { store.handleWorkspaceNotification($0) }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { store.handleWorkspaceNotification($0) }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)) { store.handleWorkspaceNotification($0) }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didHideApplicationNotification)) { store.handleWorkspaceNotification($0) }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnhideApplicationNotification)) { store.handleWorkspaceNotification($0) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in store.checkMainInstanceChangedIfNeeded() }
        .onReceive(Timer.publish(every: 2.5, tolerance: 0.6, on: .main, in: .common).autoconnect()) { _ in store.periodicTick() }
        .sheet(isPresented: $showCreateSheet) {
            CreateInstanceSheet(store: store, palette: palette)
                .preferredColorScheme(appearance.appTheme.colorScheme)
        }
        .sheet(isPresented: $showSettingsSheet) {
            PreferencesSheet(store: store, appearance: appearance, palette: palette, autoCheckUpdates: Binding(get: { autoCheckUpdates }, set: { autoCheckUpdates = $0; updaterController.updater.automaticallyChecksForUpdates = $0 }), onCheckForUpdates: { updaterController.checkForUpdates() })
                .preferredColorScheme(appearance.appTheme.colorScheme)
        }
        .sheet(item: $upgradeRequest) { req in
            FastUpgradeSheet(store: store, appearance: appearance, instances: req.instances, palette: palette, force: req.force) { upgradeRequest = nil }
                .preferredColorScheme(appearance.appTheme.colorScheme)
        }
        .sheet(item: $pendingClear) { item in
            DangerConfirmationSheet(mode: .clearWorkspace, item: item, busy: store.busy, palette: palette) { store.clearWorkspace(item) }
                .preferredColorScheme(appearance.appTheme.colorScheme)
        }
        .sheet(item: $pendingDestroy) { item in
            DangerConfirmationSheet(mode: .destroyInstance, item: item, busy: store.busy, palette: palette) { store.destroy(item) }
                .preferredColorScheme(appearance.appTheme.colorScheme)
        }
        .sheet(item: $inspectingLogs) { item in
            LogInspectorSheet(item: item, store: store, palette: palette)
                .preferredColorScheme(appearance.appTheme.colorScheme)
        }
    }

    private func unifiedToolbar(count: Int) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Text(toolbarTitle).font(.system(size: 15, weight: .semibold)).foregroundStyle(palette.primaryText)
                    .lineLimit(1).truncationMode(.middle).help(toolbarTitle)
                Text("\(count)").font(.system(size: 11, weight: .medium, design: .monospaced)).monospacedDigit()
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 7).frame(height: 20)
                    .background(palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous))
                    .fixedSize(horizontal: true, vertical: false)
            }
            .frame(minWidth: 104, maxWidth: 210, alignment: .leading)

            Spacer(minLength: 6)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11))
                    .foregroundStyle(searchFocused ? palette.primaryText : palette.tertiaryText)
                TextField("搜索实例、邮箱或工作区", text: $searchText)
                    .textFieldStyle(.plain).font(.system(size: 12))
                    .focused($searchFocused)
                    .onExitCommand {
                        if !searchText.isEmpty { searchText = "" }
                        searchFocused = false
                    }
                    .help("搜索实例、邮箱或工作区 (⌘F)")
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 11.5)).foregroundStyle(palette.tertiaryText)
                    }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9).frame(minWidth: 124, idealWidth: 170, maxWidth: 210, minHeight: 26, maxHeight: 26)
            .background(palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous)
                    .strokeBorder(searchFocused ? palette.instrumentChipSelectedStroke : palette.hairline, lineWidth: searchFocused ? 1 : 0.5)
            )
            .layoutPriority(0)

            Menu {
                ForEach(InstanceSortOrder.allCases) { order in
                    Button {
                        withAnimation(AetherVisual.anim(AetherVisual.gentleSpring, reduceMotion: reduceMotion, style: appearance.animationStyle)) {
                            store.sortOrder = order
                        }
                    } label: {
                        Label(order.title, systemImage: store.sortOrder == order ? "checkmark" : order.symbol)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.arrow.down").font(.system(size: 10.5))
                    if store.sortOrder != .index {
                        Text(store.sortOrder.title).font(.system(size: 11, weight: .medium))
                    }
                }
                .foregroundStyle(store.sortOrder == .index ? palette.secondaryText : palette.primaryText)
                .padding(.horizontal, 8).frame(height: 26)
                .background(store.sortOrder == .index ? palette.instrumentChipTrack : palette.instrumentChipSelected,
                            in: RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous)
                    .strokeBorder(store.sortOrder == .index ? palette.hairline : palette.instrumentChipSelectedStroke, lineWidth: 0.5))
            }
            .menuStyle(.borderlessButton)
            .fixedSize(horizontal: true, vertical: false)
            .help("排序方式：\(store.sortOrder.title)")

            HStack(spacing: 2) {
                ForEach(InstanceViewMode.allCases) { mode in
                    let selected = store.viewMode == mode
                    Button {
                        withAnimation(AetherVisual.anim(AetherVisual.gentleSpring, reduceMotion: reduceMotion, style: appearance.animationStyle)) {
                            store.viewMode = mode
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: mode.symbol).font(.system(size: 10.5))
                            Text(mode.title).font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                        }
                        .foregroundStyle(selected ? palette.primaryText : palette.secondaryText)
                        .padding(.horizontal, 9).frame(height: 22)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                    .fill(palette.instrumentChipSelected)
                                    .overlay(RoundedRectangle(cornerRadius: 5.5, style: .continuous).strokeBorder(palette.instrumentChipSelectedStroke, lineWidth: 0.5))
                                    .matchedGeometryEffect(id: "viewModePill", in: toolbarNS)
                            }
                        }
                    }.buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous).strokeBorder(palette.hairline, lineWidth: 0.5))
            .fixedSize(horizontal: true, vertical: false)

            HStack(spacing: 6) {
                Button { store.refresh(force: true) } label: { Image(systemName: "arrow.clockwise").font(.system(size: 11)) }
                    .buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true)).help("刷新实例状态 (⌘R)")
                    .fixedSize(horizontal: true, vertical: false)
                Button { appearance.isMiniMode = true } label: {
                    HStack(spacing: 4) { Image(systemName: "pip.enter").font(.system(size: 11)); Text("迷你") }
                }
                .buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                .help("切换到迷你快速切换模式 (⌘⇧M)")
                .fixedSize(horizontal: true, vertical: false)
                Button { store.maskAccountEmails.toggle() } label: { Image(systemName: store.maskAccountEmails ? "eye" : "eye.slash").font(.system(size: 11.5)) }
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
                    HStack(spacing: 4) { Image(systemName: "plus").font(.system(size: 11, weight: .bold)); Text("新建实例") }
                }
                .buttonStyle(AppleButtonStyle(palette: palette, tone: .primary, compact: true))
                .help("新建分身实例 (⌘N)")
                .fixedSize(horizontal: true, vertical: false)
            }
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
            .liquidGlassGroup(spacing: 6)
        }
        .padding(.horizontal, 16).frame(height: 52).background(palette.toolbarGlassTint)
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

    private func splitWorkspace(items: [ManagedInstance], selected: ManagedInstance?) -> some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    if items.isEmpty { emptyStateView(compact: true) }
                    else {
                        LazyVStack(spacing: 4) {
                            ForEach(items) { item in
                                InstanceListRow(
                                    item: item, store: store, appearance: appearance, palette: palette,
                                    isSelected: selected?.id == item.id,
                                    canUpgrade: store.canUpgrade(item),
                                    onSelect: {
                                        withAnimation(AetherVisual.anim(AetherVisual.quickFade, reduceMotion: reduceMotion, style: appearance.animationStyle)) {
                                            selectedInstanceID = item.id
                                        }
                                    },
                                    onOpen: { store.open(item) },
                                    onUpgrade: { upgradeRequest = UpgradeRequest(instances: [item], force: false) },
                                    onInspectLogs: { inspectingLogs = item }
                                )
                                .id(item.id)
                            }
                        }.padding(8).padding(.bottom, (store.busy || !store.output.isEmpty) ? 56 : 12)
                    }
                }
                .onChange(of: selectedInstanceID) { targetID in
                    guard let targetID else { return }
                    withAnimation(AetherVisual.anim(AetherVisual.quickFade, reduceMotion: reduceMotion, style: appearance.animationStyle)) {
                        proxy.scrollTo(targetID, anchor: .center)
                    }
                }
            }.frame(width: 294).background(palette.listBackground)
            Rectangle().fill(palette.hairline).frame(width: 0.5)
            Group {
                if let item = selected {
                    InstanceDetailInspector(
                        item: item, store: store, appearance: appearance, palette: palette,
                        onUpgrade: { upgradeRequest = UpgradeRequest(instances: [item], force: false) },
                        onForceSync: { upgradeRequest = UpgradeRequest(instances: [item], force: true) },
                        onInspectLogs: { inspectingLogs = item },
                        onClearWorkspace: { pendingClear = item },
                        onDestroy: { pendingDestroy = item }
                    )
                    .padding(.bottom, (store.busy || !store.output.isEmpty) ? (consoleExpanded ? 176 : 48) : 0)
                } else { emptyStateView(compact: false) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(palette.inspectorBackground)
        }
    }

    private func galleryGridWorkspace(items: [ManagedInstance]) -> some View {
        ScrollView {
            if items.isEmpty { emptyStateView(compact: false) }
            else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 274, maximum: 360), spacing: 14)], spacing: 14) {
                    ForEach(items) { item in
                        InstanceGalleryCard(
                            item: item, store: store, appearance: appearance, palette: palette,
                            onInspect: {
                                selectedInstanceID = item.id
                                withAnimation(AetherVisual.anim(AetherVisual.pageFade, reduceMotion: reduceMotion, style: appearance.animationStyle)) { store.viewMode = .split }
                            },
                            onOpen: { store.open(item) },
                            onUpgrade: { upgradeRequest = UpgradeRequest(instances: [item], force: false) },
                            onInspectLogs: { inspectingLogs = item }
                        )
                    }
                }.padding(20).padding(.bottom, (store.busy || !store.output.isEmpty) ? (consoleExpanded ? 185 : 54) : 16)
            }
        }.background(palette.inspectorBackground)
    }

    private func selectAdjacentInstance(offset: Int) {
        let items = filteredInstances
        guard !items.isEmpty else { return }
        let currentIndex = resolvedSelection(in: items).flatMap { sel in items.firstIndex(where: { $0.id == sel.id }) } ?? 0
        let nextIndex = min(max(currentIndex + offset, 0), items.count - 1)
        withAnimation(AetherVisual.anim(AetherVisual.quickFade, reduceMotion: reduceMotion, style: appearance.animationStyle)) {
            selectedInstanceID = items[nextIndex].id
        }
    }

    private func emptyStateView(compact: Bool) -> some View {
        let isFiltered = !store.instances.isEmpty && (sidebarSelection != .all || !searchText.isEmpty)
        return VStack(spacing: 10) {
            SheetSymbol(name: store.instances.isEmpty ? "square.grid.2x2" : "magnifyingglass", color: palette.symbolTint, size: compact ? 40 : 50)
            Text(store.instances.isEmpty ? "未检测到 Antigravity 实例" : "没有符合筛选条件的实例").font(.system(size: compact ? 13 : 14, weight: .semibold)).foregroundStyle(palette.primaryText)
            Text(store.instances.isEmpty ? "请确认官方原版已安装或新建分身。" : "尝试切换左侧分组或清空搜索内容。").font(.system(size: 12)).foregroundStyle(palette.secondaryText).multilineTextAlignment(.center)
            if isFiltered {
                Button("清空筛选与搜索") {
                    withAnimation(AetherVisual.anim(AetherVisual.quickFade, reduceMotion: reduceMotion, style: appearance.animationStyle)) {
                        sidebarSelection = .all
                        searchText = ""
                    }
                }
                .buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                .padding(.top, 2)
            } else if store.instances.isEmpty {
                Button("重新检测实例") { store.refresh(force: true) }
                    .buttonStyle(AppleButtonStyle(palette: palette, tone: .primary, compact: true))
                    .padding(.top, 2)
            }
        }.frame(maxWidth: .infinity, minHeight: compact ? 240 : 320).padding(20)
    }

    private var operationConsoleDrawer: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                AetherStatusBeacon(
                    color: store.busy ? palette.accentPrimary : (store.error == nil ? palette.sysGreen : palette.sysRed),
                    isConnected: !store.busy && store.error == nil,
                    isWorking: store.busy,
                    isFailed: !store.busy && store.error != nil,
                    size: 7.5,
                    animationStyle: appearance.animationStyle
                )
                Text("操作记录").font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.primaryText)
                if !store.operationStage.isEmpty { Text(store.operationStage).font(.system(size: 11.5)).foregroundStyle(palette.secondaryText).lineLimit(1) }
                Spacer()
                if let progress = store.operationProgress {
                    AgentActivityBar(palette: palette, animationStyle: appearance.animationStyle, progress: progress, active: store.busy, height: 4)
                        .frame(width: 120)
                    Text("\(Int(progress * 100))%").font(.system(size: 11, weight: .medium, design: .monospaced)).monospacedDigit().foregroundStyle(palette.primaryText)
                } else if store.busy {
                    AgentActivityBar(palette: palette, animationStyle: appearance.animationStyle, progress: nil, active: true, height: 4)
                        .frame(width: 120)
                }
                if store.busy {
                    Button("中止") { store.cancelCurrentOperation() }
                        .buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                }
                Button(consoleExpanded ? "收起" : "展开") {
                    withAnimation(AetherVisual.anim(AetherVisual.disclosure, reduceMotion: reduceMotion, style: appearance.animationStyle)) { consoleExpanded.toggle() }
                }.buttonStyle(AppleButtonStyle(palette: palette, tone: .subtle, compact: true))
                if !store.busy { Button { store.clearConsoleOutput() } label: { Label("清空记录", systemImage: "xmark").labelStyle(.iconOnly) }.buttonStyle(AppleButtonStyle(palette: palette, tone: .subtle, compact: true)) }
            }.padding(.horizontal, 14).frame(height: 38)
            if consoleExpanded {
                AetherInstrumentHairline(color: palette.hairline)
                ScrollViewReader { proxy in
                    ScrollView {
                        Text(store.output.isEmpty ? "正在执行操作…" : store.output).font(.system(size: 11, design: .monospaced)).foregroundStyle(palette.secondaryText)
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(10).id("consoleEnd")
                    }.frame(height: 112).onChange(of: store.output) { _ in withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo("consoleEnd", anchor: .bottom) } }
                }
            }
        }
        .liquidGlassChrome(variant: .regular, cornerRadius: AetherVisual.compactPanelRadius, solidFallback: palette.panelFill, borderFallback: palette.hairline)
        .padding(.horizontal, 16).padding(.bottom, 12)
    }
}
