import SwiftUI

struct InstanceListRow: View {
    let item: ManagedInstance
    @ObservedObject var store: InstanceStore
    @ObservedObject var appearance: AppearanceStore
    let palette: TahoePalette
    let isSelected, canUpgrade: Bool
    let onSelect: () -> Void
    let onOpen: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activity: InstanceActivity { store.activity(for: item) }
    private var account: InstanceAccountInfo { store.account(for: item) }
    private var metric: InstanceResourceMetric { store.metric(for: item) }
    private var dupCount: Int { store.duplicateCount(for: item) }
    private var isActiveTask: Bool { item.running && (activity.state == .runningTask || activity.state == .needsAttention) }

    var body: some View {
        HStack(spacing: 11) {
            SquircleInstanceIcon(
                item: item,
                statusColor: palette.statusColor(running: item.running, state: activity.state),
                cutoutBackground: palette.windowBackground,
                palette: palette,
                size: 36,
                isActiveTask: isActiveTask,
                animationStyle: appearance.animationStyle
            )
            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 6) {
                    Text(store.displayTitle(for: item)).font(.system(size: 13, weight: .semibold)).foregroundStyle(palette.primaryText).lineLimit(1)
                    Spacer(minLength: 4)
                    if canUpgrade {
                        Text("↑").font(.system(size: 9.5, weight: .bold)).foregroundStyle(palette.sysOrange)
                            .padding(.horizontal, 5).frame(height: 15)
                            .background(palette.sysOrange.opacity(0.14), in: RoundedRectangle(cornerRadius: AetherVisual.badgeRadius, style: .continuous))
                    }
                    Text(item.running ? metric.cpuLabel : "v\(item.version)")
                        .font(.system(size: 10.5, design: .monospaced)).monospacedDigit().foregroundStyle(palette.tertiaryText)
                }
                HStack(spacing: 5) {
                    Text(account.isLoggedIn ? account.displayEmail(masked: store.maskAccountEmails) : "未登录")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(account.isLoggedIn ? palette.secondaryText : palette.sysOrange)
                        .lineLimit(1).truncationMode(.middle)
                    if dupCount > 1 {
                        Text("同号").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(palette.sysOrange)
                            .padding(.horizontal, 4.5).frame(height: 15)
                            .background(palette.sysOrange.opacity(0.14), in: RoundedRectangle(cornerRadius: AetherVisual.badgeRadius, style: .continuous))
                    }
                }
                Text("\(activity.workspace.isEmpty ? item.profile : activity.workspace) · \(item.running ? (item.isHidden ? "\(activity.state.label) · 已收起" : activity.state.label) : "未启动")")
                    .font(.system(size: 11)).foregroundStyle(palette.tertiaryText).lineLimit(1)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: AetherVisual.cardRadius, style: .continuous)
                .fill(isSelected ? palette.instrumentChipSelected : (isHovered ? palette.interactiveRowHoverFill : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: AetherVisual.cardRadius, style: .continuous)
                .strokeBorder(isSelected ? palette.instrumentChipSelectedStroke : (isHovered ? palette.interactiveRowHoverStroke : Color.clear), lineWidth: 0.5)
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            onSelect()
            onOpen()
        }
        .simultaneousGesture(
            TapGesture(count: 1).onEnded {
                onSelect()
            }
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "调出窗口") {
            onSelect()
            onOpen()
        }
        .animation(reduceMotion ? nil : AetherVisual.pressFeedback, value: isHovered)
        .onHover { isHovered = $0 }
    }
}

struct InstanceDetailInspector: View {
    let item: ManagedInstance
    @ObservedObject var store: InstanceStore
    @ObservedObject var appearance: AppearanceStore
    let palette: TahoePalette
    let onUpgrade, onForceSync, onClearWorkspace, onDestroy: () -> Void

    @State private var isEditingAlias = false
    @State private var aliasDraft = ""
    @FocusState private var aliasFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activity: InstanceActivity { store.activity(for: item) }
    private var account: InstanceAccountInfo { store.account(for: item) }
    private var metric: InstanceResourceMetric { store.metric(for: item) }
    private var diskUsage: InstanceDiskUsage { store.diskUsage(for: item) }
    private var dupCount: Int { store.duplicateCount(for: item) }
    private var statusColor: Color { palette.statusColor(running: item.running, state: activity.state) }
    private var isActiveTask: Bool { item.running && (activity.state == .runningTask || activity.state == .needsAttention) }
    private var canUpgradeInstance: Bool {
        !item.isOriginal && store.canUpgrade && !store.sourceVersion.isEmpty && store.sourceVersion != "—" &&
        (item.version.compare(store.sourceVersion, options: .numeric) == .orderedAscending || item.needsPatchRefresh)
    }
    private var canSyncWithMain: Bool {
        !item.isOriginal && store.canUpgrade && !store.sourceVersion.isEmpty && store.sourceVersion != "—" &&
        item.version.compare(store.sourceVersion, options: .numeric) != .orderedDescending
    }

    private var heroWash: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: statusColor.opacity(item.running ? 0.065 : 0.025), location: 0.0),
                .init(color: statusColor.opacity(0.012), location: 0.34),
                .init(color: .clear, location: 0.68),
            ],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: AetherVisual.s4) {
                    Color.clear.frame(height: 0).id("inspectorTop")
                    heroHeader
                    instrumentTelemetryBar
                    runtimeGroup
                    accountGroup
                    maintenanceGroup
                }
                .id(item.id)
                .transition(.opacity)
                .frame(maxWidth: 740, alignment: .leading).padding(.horizontal, 22).padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .animation(AetherVisual.anim(AetherVisual.pageFade, reduceMotion: reduceMotion, style: appearance.animationStyle), value: item.id)
            .onChange(of: item.id) { _ in isEditingAlias = false; proxy.scrollTo("inspectorTop", anchor: .top) }
        }
    }

    private var heroHeader: some View {
        GroupedInsetCard(palette: palette, cornerRadius: AetherVisual.panelRadius) {
            ZStack {
                heroWash
                HStack(alignment: .center, spacing: 16) {
                    AetherOpticalMedallion(
                        label: item.isOriginal ? "01" : String(format: "%02d", item.index),
                        tint: statusColor,
                        palette: palette,
                        size: 54,
                        isActiveTask: isActiveTask,
                        animationStyle: appearance.animationStyle
                    )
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
                                Text(item.running ? (item.isHidden ? "\(activity.state.label) · 已收起" : activity.state.label) : "未启动")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(statusColor)
                                    .padding(.horizontal, 7).frame(height: 19)
                                    .background(statusColor.opacity(0.12), in: RoundedRectangle(cornerRadius: AetherVisual.badgeRadius, style: .continuous))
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
                .padding(18)
            }
        }
    }

    /// Unified single-panel monochrome instrument telemetry strip (zero nested boxes).
    private var instrumentTelemetryBar: some View {
        GroupedInsetCard(palette: palette, cornerRadius: AetherVisual.panelRadius) {
            HStack(spacing: 0) {
                telemetryColumn(
                    title: item.running ? "CPU 占用" : "实例版本",
                    value: item.running ? metric.cpuLabel : "v\(item.version)",
                    detail: item.running ? "\(metric.processCount) 个活跃进程" : (item.isOriginal ? "官方主实例" : "独立副本"),
                    barRatio: item.running ? min(1.0, max(0.02, metric.cpuPercent / 100.0)) : nil
                )
                Rectangle().fill(palette.hairline).frame(width: 0.5).padding(.vertical, 12)
                telemetryColumn(
                    title: item.running ? "内存占用" : "上次活跃",
                    value: item.running ? metric.memoryLabel : (activity.lastUpdatedLabel.isEmpty ? "未运行" : activity.lastUpdatedLabel),
                    detail: item.running ? "RSS 常驻物理内存" : "历史记录时间戳",
                    barRatio: item.running ? min(1.0, max(0.03, Double(metric.rssBytes) / (2.0 * 1024 * 1024 * 1024))) : nil
                )
                Rectangle().fill(palette.hairline).frame(width: 0.5).padding(.vertical, 12)
                telemetryColumn(
                    title: "数据总占用",
                    value: diskUsage.formattedTotalData,
                    detail: "资料 \(diskUsage.formattedProfile) · 缓存 \(diskUsage.formattedUserData)",
                    barRatio: nil
                )
            }
        }
    }

    private func telemetryColumn(title: String, value: String, detail: String, barRatio: Double?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(palette.secondaryText)
            Text(value).font(.system(size: 20, weight: .semibold, design: .monospaced)).monospacedDigit()
                .foregroundStyle(palette.instrumentInkPrimary).lineLimit(1)
            if let barRatio {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(palette.instrumentInkDim)
                        Capsule().fill(palette.instrumentInkPrimary)
                            .frame(width: max(4, geo.size.width * CGFloat(barRatio)))
                            .animation(AetherVisual.anim(AetherVisual.gentleSpring, reduceMotion: reduceMotion, style: appearance.animationStyle), value: barRatio)
                    }
                }
                .frame(height: 3)
                .padding(.top, 2)
            } else {
                Text(detail).font(.system(size: 10.5)).foregroundStyle(palette.tertiaryText).lineLimit(1)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var runtimeGroup: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("运行与任务动态")
            GroupedInsetCard(palette: palette) {
                formRow("当前状态") {
                    HStack(spacing: 6) {
                        AetherStatusBeacon(color: statusColor, isConnected: item.running && !isActiveTask, isWorking: isActiveTask, size: 7, animationStyle: appearance.animationStyle)
                        Text(item.running ? (item.isHidden ? "\(activity.state.label) · 已收起" : activity.state.label) : "未启动").font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.primaryText)
                        if let dur = store.runningDuration(for: item) {
                            Text("(\(dur))").font(.system(size: 11.5, design: .monospaced)).monospacedDigit().foregroundStyle(palette.secondaryText)
                        } else if !activity.lastUpdatedLabel.isEmpty {
                            Text("· \(activity.lastUpdatedLabel)").font(.system(size: 11.5)).monospacedDigit().foregroundStyle(palette.tertiaryText)
                        }
                    }
                }
                if item.running && activity.state == .runningTask {
                    AetherInstrumentHairline(color: palette.hairline, horizontalInset: 16)
                    HStack(spacing: 12) {
                        Text("Agent 活跃状态").font(.system(size: 12.5)).foregroundStyle(palette.secondaryText)
                        AgentActivityBar(palette: palette, animationStyle: appearance.animationStyle, active: true, height: 4)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                }
                AetherInstrumentHairline(color: palette.hairline, horizontalInset: 16)
                formRow("活跃工作区") {
                    Text(activity.workspace.isEmpty ? "未打开工作区" : activity.workspace).font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(activity.workspace.isEmpty ? palette.tertiaryText : palette.primaryText).lineLimit(1).truncationMode(.middle)
                }
                AetherInstrumentHairline(color: palette.hairline, horizontalInset: 16)
                VStack(alignment: .leading, spacing: 3) {
                    Text("最新摘要").font(.system(size: 11.5)).foregroundStyle(palette.secondaryText)
                    Text(activity.currentAction).font(.system(size: 12.5)).foregroundStyle(palette.primaryText).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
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
                                    .padding(.horizontal, 7).frame(height: 20).background(palette.sysOrange.opacity(0.14), in: RoundedRectangle(cornerRadius: AetherVisual.badgeRadius, style: .continuous))
                            }
                            Text(account.displayEmail(masked: store.maskAccountEmails)).font(.system(size: 12.5, design: .monospaced)).foregroundStyle(palette.primaryText).lineLimit(1).truncationMode(.middle)
                            AetherCopyButton(title: "复制", copiedTitle: "已复制", palette: palette) {
                                store.copyAccountEmail(for: item)
                            }
                        }
                    } else {
                        Text("未登录账号").font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.sysOrange)
                    }
                }
                AetherInstrumentHairline(color: palette.hairline, horizontalInset: 16)
                formRow("独立数据目录") {
                    HStack(spacing: 8) {
                        Text(item.profile).font(.system(size: 12.5, design: .monospaced)).foregroundStyle(palette.primaryText)
                        Button("访达") { store.revealProfile(item) }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                    }
                }
                AetherInstrumentHairline(color: palette.hairline, horizontalInset: 16)
                formRow("OAuth 回调协议") { Text("\(item.callbackScheme)://").font(.system(size: 12.5, design: .monospaced)).foregroundStyle(palette.secondaryText) }
                if store.globalHotkeysEnabled && item.index <= 9 {
                    AetherInstrumentHairline(color: palette.hairline, horizontalInset: 16)
                    formRow("全局切换快捷键") {
                        Text("⌥\(item.index)").font(.system(size: 11.5, weight: .semibold, design: .monospaced)).monospacedDigit()
                            .foregroundStyle(palette.primaryText).padding(.horizontal, 7).frame(height: 22)
                            .background(palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.badgeRadius, style: .continuous))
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
                .padding(.horizontal, 16).padding(.vertical, 10)
                if !item.isOriginal {
                    AetherInstrumentHairline(color: palette.hairline, horizontalInset: 16)
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("与主实例同步").font(.system(size: 13, weight: .medium)).foregroundStyle(palette.primaryText)
                            Text("直接以本机主实例 v\(store.sourceVersion) 适配重建（\(store.sourceCompatibilityMode.shortBadge)），保留账号与数据目录")
                                .font(.system(size: 11.5)).foregroundStyle(palette.secondaryText)
                        }
                        Spacer(minLength: 8)
                        Button(canUpgradeInstance ? "升级至 v\(store.sourceVersion)" : "基于主实例重建") {
                            if canUpgradeInstance { onUpgrade() } else { onForceSync() }
                        }
                        .buttonStyle(AppleButtonStyle(palette: palette, tone: canUpgradeInstance ? .primary : .secondary, compact: true))
                        .disabled(store.busy || !canSyncWithMain)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                }
                AetherInstrumentHairline(color: palette.hairline, horizontalInset: 16)
                formRow("快捷操作") {
                    HStack(spacing: 8) {
                        Button("在访达中显示应用") { store.reveal(item) }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                        Button("查看运行日志") { store.showLogs(item) }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                    }
                }
                if !item.isOriginal {
                    AetherInstrumentHairline(color: palette.hairline, horizontalInset: 16)
                    HStack {
                        Button(action: onClearWorkspace) { Text("清空独立工作空间…").font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.sysOrange) }
                            .buttonStyle(.plain).disabled(item.running || store.busy).opacity((item.running || store.busy) ? 0.45 : 1)
                        Spacer()
                        Button(action: onDestroy) { Text("销毁此实例…").font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.sysRed) }
                            .buttonStyle(.plain).disabled(item.running || store.busy).opacity((item.running || store.busy) ? 0.45 : 1)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 11)
                }
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(palette.secondaryText).padding(.leading, 4)
    }
    private func formRow<T: View>(_ label: String, @ViewBuilder trailing: () -> T) -> some View {
        HStack(spacing: 12) { Text(label).font(.system(size: 12.5)).foregroundStyle(palette.secondaryText); Spacer(minLength: 8); trailing() }
            .padding(.horizontal, 16).padding(.vertical, 10)
    }
}

struct InstanceGalleryCard: View {
    let item: ManagedInstance
    @ObservedObject var store: InstanceStore
    @ObservedObject var appearance: AppearanceStore
    let palette: TahoePalette
    let onInspect, onUpgrade: () -> Void
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activity: InstanceActivity { store.activity(for: item) }
    private var account: InstanceAccountInfo { store.account(for: item) }
    private var metric: InstanceResourceMetric { store.metric(for: item) }
    private var diskUsage: InstanceDiskUsage { store.diskUsage(for: item) }
    private var dupCount: Int { store.duplicateCount(for: item) }
    private var statusColor: Color { palette.statusColor(running: item.running, state: activity.state) }
    private var isActiveTask: Bool { item.running && (activity.state == .runningTask || activity.state == .needsAttention) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: AetherVisual.compactPanelRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 11) {
                SquircleInstanceIcon(
                    item: item, statusColor: statusColor, cutoutBackground: palette.panelFill,
                    palette: palette, size: 38, isActiveTask: isActiveTask, animationStyle: appearance.animationStyle
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.displayTitle(for: item)).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(palette.primaryText).lineLimit(1)
                    Text(account.isLoggedIn ? "\(account.displayEmail(masked: store.maskAccountEmails))\(dupCount > 1 ? " · ×\(dupCount)" : "")" : "未登录")
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(account.isLoggedIn ? palette.secondaryText : palette.sysOrange).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 4)
                if !item.isOriginal && store.canUpgrade && (item.version.compare(store.sourceVersion, options: .numeric) == .orderedAscending || item.needsPatchRefresh) {
                    Button("↑", action: onUpgrade).buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                }
            }
            Text(activity.currentAction).font(.system(size: 12)).foregroundStyle(palette.secondaryText).lineLimit(2).frame(maxWidth: .infinity, minHeight: 32, alignment: .topLeading)
            AetherInstrumentHairline(color: palette.hairline)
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
        .background(isHovered ? palette.panelHoverFill : palette.panelFill, in: shape)
        .overlay(shape.strokeBorder(isHovered ? palette.instrumentChipSelectedStroke : palette.panelRimTop.opacity(0.65), lineWidth: isHovered ? 0.85 : 0.6))
        .contentShape(shape)
        .onTapGesture(perform: onInspect)
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : AetherVisual.pressFeedback, value: isHovered)
    }
}
