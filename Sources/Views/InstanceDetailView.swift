import SwiftUI

struct InstanceListRow: View {
    let item: ManagedInstance
    @ObservedObject var store: InstanceStore
    let palette: TahoePalette
    let isSelected, canUpgrade: Bool
    let onSelect: () -> Void

    private var activity: InstanceActivity { store.activity(for: item) }
    private var account: InstanceAccountInfo { store.account(for: item) }
    private var metric: InstanceResourceMetric { store.metric(for: item) }
    private var dupCount: Int { store.duplicateCount(for: item) }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 11) {
                SquircleInstanceIcon(item: item, statusColor: palette.statusColor(running: item.running, state: activity.state), cutoutBackground: palette.windowBackground, palette: palette, size: 36)
                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 6) {
                        Text(store.displayTitle(for: item)).font(.system(size: 13, weight: .semibold)).foregroundStyle(palette.primaryText).lineLimit(1)
                        Spacer(minLength: 4)
                        if canUpgrade { Circle().fill(palette.sysOrange).frame(width: 6, height: 6) }
                        Text(item.running ? metric.cpuLabel : "v\(item.version)").font(.system(size: 10.5, design: .monospaced)).monospacedDigit().foregroundStyle(palette.tertiaryText)
                    }
                    HStack(spacing: 5) {
                        Text(account.isLoggedIn ? account.displayEmail(masked: store.maskAccountEmails) : "未登录")
                            .font(.system(size: 11, design: .monospaced)).foregroundStyle(account.isLoggedIn ? palette.secondaryText : palette.sysOrange).lineLimit(1).truncationMode(.middle)
                        if dupCount > 1 {
                            Text("同号").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(palette.sysOrange)
                                .padding(.horizontal, 4.5).frame(height: 15).background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(palette.sysOrange.opacity(0.14)))
                        }
                    }
                    Text("\(activity.workspace.isEmpty ? item.profile : activity.workspace) · \(item.running ? (item.isHidden ? "\(activity.state.label) · 已收起" : activity.state.label) : "未启动")")
                        .font(.system(size: 11)).foregroundStyle(palette.tertiaryText).lineLimit(1)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(isSelected ? palette.sysBlueSoft : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(isSelected ? palette.sysBlue.opacity(0.30) : Color.clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct InstanceDetailInspector: View {
    let item: ManagedInstance
    @ObservedObject var store: InstanceStore
    let palette: TahoePalette
    let onUpgrade, onClearWorkspace, onDestroy: () -> Void

    @State private var isEditingAlias = false
    @State private var aliasDraft = ""
    @State private var copiedEmail = false
    @FocusState private var aliasFocused: Bool

    private var activity: InstanceActivity { store.activity(for: item) }
    private var account: InstanceAccountInfo { store.account(for: item) }
    private var metric: InstanceResourceMetric { store.metric(for: item) }
    private var diskUsage: InstanceDiskUsage { store.diskUsage(for: item) }
    private var dupCount: Int { store.duplicateCount(for: item) }
    private var statusColor: Color { palette.statusColor(running: item.running, state: activity.state) }
    private var canUpgradeInstance: Bool {
        !item.isOriginal && store.canUpgrade && !store.sourceVersion.isEmpty && store.sourceVersion != "—" &&
        (item.version.compare(store.sourceVersion, options: .numeric) == .orderedAscending || item.needsPatchRefresh)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Color.clear.frame(height: 0).id("inspectorTop")
                    heroHeader
                    HStack(spacing: 12) {
                        metricTile(item.running ? "CPU 占用" : "实例版本", item.running ? metric.cpuLabel : "v\(item.version)")
                        metricTile(item.running ? "内存占用" : "上次活跃", item.running ? metric.memoryLabel : (activity.lastUpdatedLabel.isEmpty ? "未运行" : activity.lastUpdatedLabel))
                        metricTile("数据总占用", diskUsage.formattedTotalData)
                    }
                    runtimeGroup
                    accountGroup
                    maintenanceGroup
                }
                .frame(maxWidth: 700, alignment: .leading).padding(.horizontal, 22).padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .onChange(of: item.id) { _ in isEditingAlias = false; copiedEmail = false; proxy.scrollTo("inspectorTop", anchor: .top) }
        }
    }

    private var heroHeader: some View {
        HStack(alignment: .center, spacing: 14) {
            SquircleInstanceIcon(item: item, statusColor: statusColor, cutoutBackground: palette.inspectorBackground, palette: palette, size: 54)
            VStack(alignment: .leading, spacing: 4) {
                if isEditingAlias {
                    HStack(spacing: 6) {
                        TextField("输入实例别名", text: $aliasDraft).textFieldStyle(.roundedBorder).font(.system(size: 14, weight: .semibold)).frame(maxWidth: 210)
                            .focused($aliasFocused).onSubmit { store.setAlias(aliasDraft, for: item); isEditingAlias = false }.onExitCommand { isEditingAlias = false }
                        Button("保存") { store.setAlias(aliasDraft, for: item); isEditingAlias = false }.buttonStyle(AppleButtonStyle(palette: palette, tone: .primary, compact: true))
                        Button("取消") { isEditingAlias = false }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                    }
                } else {
                    HStack(spacing: 8) {
                        Text(store.displayTitle(for: item)).font(.system(size: 20, weight: .semibold)).foregroundStyle(palette.primaryText).lineLimit(1)
                        Button("重命名") { aliasDraft = store.alias(for: item); isEditingAlias = true; DispatchQueue.main.async { aliasFocused = true } }
                            .buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                    }
                }
                Text("\(item.name) · v\(item.version) · \(item.isOriginal ? "官方主实例" : "独立分身 \(item.badgeLabel)")")
                    .font(.system(size: 12)).monospacedDigit().foregroundStyle(palette.secondaryText)
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                if canUpgradeInstance {
                    Button(item.needsPatchRefresh && item.version == store.sourceVersion ? "修复窗口补丁" : "升级至 v\(store.sourceVersion)", action: onUpgrade)
                        .buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary)).disabled(store.busy)
                }
                if item.running {
                    if !item.isHidden { Button("收起") { store.hideInstance(item) }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary)) }
                    Button("退出") { store.quit(item) }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary))
                    Button(item.isHidden ? "恢复窗口" : "调出窗口") { store.open(item) }.buttonStyle(AppleButtonStyle(palette: palette, tone: .primary))
                } else {
                    Button(account.isLoggedIn ? "启动实例" : "启动并登录") { store.open(item) }.buttonStyle(AppleButtonStyle(palette: palette, tone: .primary))
                }
            }
            .liquidGlassGroup(spacing: 8)
        }
    }

    private func metricTile(_ title: String, _ value: String) -> some View {
        GroupedInsetCard(palette: palette) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(palette.secondaryText)
                Text(value).font(.system(size: 18, weight: .semibold, design: .monospaced)).monospacedDigit().foregroundStyle(palette.primaryText).lineLimit(1)
            }
            .padding(.horizontal, 14).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var runtimeGroup: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("运行与任务动态")
            GroupedInsetCard(palette: palette) {
                formRow("当前状态") {
                    HStack(spacing: 6) {
                        Circle().fill(statusColor).frame(width: 7, height: 7)
                        Text(item.running ? (item.isHidden ? "\(activity.state.label) · 已收起" : activity.state.label) : "未启动").font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.primaryText)
                        if let dur = store.runningDuration(for: item) {
                            Text("(\(dur))").font(.system(size: 11.5, design: .monospaced)).monospacedDigit().foregroundStyle(palette.sysBlue)
                        } else if !activity.lastUpdatedLabel.isEmpty {
                            Text("· \(activity.lastUpdatedLabel)").font(.system(size: 11.5)).monospacedDigit().foregroundStyle(palette.tertiaryText)
                        }
                    }
                }
                if item.running && activity.state == .runningTask {
                    HairlineDivider(color: palette.hairline, horizontalInset: 14)
                    HStack(spacing: 12) {
                        Text("Agent 活跃状态").font(.system(size: 12.5)).foregroundStyle(palette.secondaryText)
                        ProgressView().progressViewStyle(.linear).tint(palette.sysBlue)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 9)
                }
                HairlineDivider(color: palette.hairline, horizontalInset: 14)
                formRow("活跃工作区") {
                    Text(activity.workspace.isEmpty ? "未打开工作区" : activity.workspace).font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(activity.workspace.isEmpty ? palette.tertiaryText : palette.primaryText).lineLimit(1).truncationMode(.middle)
                }
                HairlineDivider(color: palette.hairline, horizontalInset: 14)
                VStack(alignment: .leading, spacing: 3) {
                    Text("最新摘要").font(.system(size: 11.5)).foregroundStyle(palette.secondaryText)
                    Text(activity.currentAction).font(.system(size: 12.5)).foregroundStyle(palette.primaryText).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
            }
        }
    }

    private var accountGroup: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("账号与隔离配置")
            GroupedInsetCard(palette: palette) {
                formRow("Google 账号") {
                    if account.isLoggedIn {
                        HStack(spacing: 8) {
                            if dupCount > 1 {
                                Text("同号 ×\(dupCount)").font(.system(size: 10.5, weight: .semibold)).monospacedDigit().foregroundStyle(palette.sysOrange)
                                    .padding(.horizontal, 7).frame(height: 20).background(Capsule().fill(palette.sysOrange.opacity(0.14)))
                            }
                            Text(account.displayEmail(masked: store.maskAccountEmails)).font(.system(size: 12.5, design: .monospaced)).foregroundStyle(palette.primaryText).lineLimit(1).truncationMode(.middle)
                            Button(copiedEmail ? "已复制" : "复制") {
                                store.copyAccountEmail(for: item); copiedEmail = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copiedEmail = false }
                            }
                            .buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                        }
                    } else {
                        Text("未登录账号").font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.sysOrange)
                    }
                }
                HairlineDivider(color: palette.hairline, horizontalInset: 14)
                formRow("独立数据目录") {
                    HStack(spacing: 8) {
                        Text(item.profile).font(.system(size: 12.5, design: .monospaced)).foregroundStyle(palette.primaryText)
                        Button("访达") { store.revealProfile(item) }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                    }
                }
                HairlineDivider(color: palette.hairline, horizontalInset: 14)
                formRow("OAuth 回调协议") { Text("\(item.callbackScheme)://").font(.system(size: 12.5, design: .monospaced)).foregroundStyle(palette.secondaryText) }
                if store.globalHotkeysEnabled && item.index <= 9 {
                    HairlineDivider(color: palette.hairline, horizontalInset: 14)
                    formRow("全局切换快捷键") {
                        Text("⌥\(item.index)").font(.system(size: 11.5, weight: .semibold, design: .monospaced)).monospacedDigit()
                            .foregroundStyle(palette.primaryText).padding(.horizontal, 7).frame(height: 22).background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.pillBackground))
                    }
                }
            }
        }
    }

    private var maintenanceGroup: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("偏好设置与维护")
            GroupedInsetCard(palette: palette) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("在程序坞 (Dock) 中显示").font(.system(size: 13, weight: .medium)).foregroundStyle(palette.primaryText)
                        Text("同步控制 macOS Dock 栏持久化图标显示").font(.system(size: 11.5)).foregroundStyle(palette.secondaryText)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(get: { store.isShownInDock(item) }, set: { store.setShowInDock(item, show: $0, syncSystemDock: true) }))
                        .labelsHidden().toggleStyle(.switch).tint(palette.sysGreen)
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
                HairlineDivider(color: palette.hairline, horizontalInset: 14)
                formRow("快捷操作") {
                    HStack(spacing: 8) {
                        Button("在访达中显示应用") { store.reveal(item) }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                        Button("查看运行日志") { store.showLogs(item) }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                    }
                }
                if !item.isOriginal {
                    HairlineDivider(color: palette.hairline, horizontalInset: 14)
                    HStack {
                        Button(action: onClearWorkspace) { Text("清空独立工作空间…").font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.sysOrange) }
                            .buttonStyle(.plain).disabled(item.running || store.busy).opacity((item.running || store.busy) ? 0.45 : 1)
                        Spacer()
                        Button(action: onDestroy) { Text("销毁此实例…").font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.sysRed) }
                            .buttonStyle(.plain).disabled(item.running || store.busy).opacity((item.running || store.busy) ? 0.45 : 1)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                }
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(palette.secondaryText).padding(.leading, 4)
    }
    private func formRow<T: View>(_ label: String, @ViewBuilder trailing: () -> T) -> some View {
        HStack(spacing: 12) { Text(label).font(.system(size: 12.5)).foregroundStyle(palette.secondaryText); Spacer(minLength: 8); trailing() }
            .padding(.horizontal, 14).padding(.vertical, 9)
    }
}

struct InstanceGalleryCard: View {
    let item: ManagedInstance
    @ObservedObject var store: InstanceStore
    let palette: TahoePalette
    let onInspect, onUpgrade: () -> Void

    private var activity: InstanceActivity { store.activity(for: item) }
    private var account: InstanceAccountInfo { store.account(for: item) }
    private var metric: InstanceResourceMetric { store.metric(for: item) }
    private var diskUsage: InstanceDiskUsage { store.diskUsage(for: item) }
    private var dupCount: Int { store.duplicateCount(for: item) }

    var body: some View {
        GroupedInsetCard(palette: palette, cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 11) {
                    SquircleInstanceIcon(item: item, statusColor: palette.statusColor(running: item.running, state: activity.state), cutoutBackground: palette.groupBackground, palette: palette, size: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.displayTitle(for: item)).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(palette.primaryText).lineLimit(1)
                        Text(account.isLoggedIn ? "\(account.displayEmail(masked: store.maskAccountEmails))\(dupCount > 1 ? " · ×\(dupCount)" : "")" : "未登录")
                            .font(.system(size: 11, design: .monospaced)).foregroundStyle(account.isLoggedIn ? palette.secondaryText : palette.sysOrange).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 4)
                    if !item.isOriginal && store.canUpgrade && item.version.compare(store.sourceVersion, options: .numeric) == .orderedAscending {
                        Button("↑", action: onUpgrade).buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                    }
                }
                Text(activity.currentAction).font(.system(size: 12)).foregroundStyle(palette.secondaryText).lineLimit(2).frame(maxWidth: .infinity, minHeight: 32, alignment: .topLeading)
                HairlineDivider(color: palette.hairline)
                HStack {
                    Text(item.running ? "\(metric.cpuLabel) · \(metric.memoryLabel)" : "v\(item.version) · \(diskUsage.formattedTotalData)")
                        .font(.system(size: 11, design: .monospaced)).monospacedDigit().foregroundStyle(palette.tertiaryText)
                    Spacer()
                    if item.running {
                        Button(item.isHidden ? "恢复" : "调出") { store.open(item) }.buttonStyle(AppleButtonStyle(palette: palette, tone: .primary, compact: true))
                    } else {
                        Button("启动") { store.open(item) }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                    }
                }
            }
            .padding(14)
        }
        .contentShape(Rectangle()).onTapGesture(perform: onInspect)
    }
}
