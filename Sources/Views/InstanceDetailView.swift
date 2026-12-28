import SwiftUI

struct InstanceListRow: View {
    let item: ManagedInstance
    @ObservedObject var store: InstanceStore
    @ObservedObject var appearance: AppearanceStore
    let palette: TahoePalette
    let isSelected, canUpgrade: Bool
    let onSelect: () -> Void
    let onOpen: () -> Void
    let onUpgrade: () -> Void
    let onInspectLogs: () -> Void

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
                cutoutBackground: isSelected ? palette.panelHoverFill : (isHovered ? palette.panelFill : palette.windowBackground),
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
                HStack(spacing: 6) {
                    Text(item.running ? (item.isHidden ? "\(activity.state.label) · 已收起" : activity.state.label) : "未启动")
                        .fontWeight(.medium).foregroundStyle(item.running ? palette.statusColor(running: true, state: activity.state) : palette.secondaryText)
                        .fixedSize()
                    Circle().fill(palette.tertiaryText).frame(width: 2, height: 2)
                    Text(activity.workspace.isEmpty ? item.profile : activity.workspace)
                        .foregroundStyle(palette.secondaryText).truncationMode(.middle)
                }.font(.system(size: 11)).lineLimit(1)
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
        .overlay(alignment: .leading) {
            if isSelected { Capsule().fill(palette.accentPrimary).frame(width: 3, height: 26) }
        }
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
        .contextMenu {
            InstanceQuickContextMenu(
                item: item, store: store, canUpgrade: canUpgrade,
                onOpen: onOpen, onUpgrade: onUpgrade, onInspectLogs: onInspectLogs
            )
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
    let onUpgrade, onForceSync, onInspectLogs, onClearWorkspace, onDestroy: () -> Void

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
    private var canUpgradeInstance: Bool { store.canUpgrade(item) }
    private var canSyncWithMain: Bool { store.canSyncWithMain(item) }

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
                    heroHeader.id("inspectorTop")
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
                VStack(spacing: 12) {
                    HStack(alignment: .center, spacing: 16) {
                        AetherOpticalMedallion(
                            label: item.isOriginal ? "01" : String(format: "%02d", item.index),
                            tint: statusColor,
                            palette: palette,
                            size: 48,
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
                                        .help("\(store.displayTitle(for: item))（双击重命名）")
                                        .onTapGesture(count: 2) { aliasDraft = store.alias(for: item); isEditingAlias = true; DispatchQueue.main.async { aliasFocused = true } }
                                    Text(item.running ? (item.isHidden ? "\(activity.state.label) · 已收起" : activity.state.label) : "未启动")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(statusColor)
                                        .padding(.horizontal, 7).frame(height: 19)
                                        .background(statusColor.opacity(0.12), in: RoundedRectangle(cornerRadius: AetherVisual.badgeRadius, style: .continuous))
                                    if store.globalHotkeysEnabled && item.index <= 9 {
                                        Text("⌥\(item.index)").font(.system(size: 10, weight: .semibold, design: .monospaced)).monospacedDigit()
                                            .foregroundStyle(palette.secondaryText).padding(.horizontal, 6).frame(height: 19)
                                            .background(palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.badgeRadius, style: .continuous))
                                    }
                                    Spacer(minLength: 0)
                                    Button("重命名") { aliasDraft = store.alias(for: item); isEditingAlias = true; DispatchQueue.main.async { aliasFocused = true } }
                                        .buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                                }
                            }
                            Text("\(item.name) · v\(item.version) · \(item.isOriginal ? "官方主实例" : "独立分身 \(item.badgeLabel)")")
                                .font(.system(size: 12)).monospacedDigit().foregroundStyle(palette.secondaryText)
                        }
                    }
                    AetherInstrumentHairline(color: palette.hairline, horizontalInset: 0)
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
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
                .padding(16)
            }
        }
    }

    private var instrumentTelemetryBar: some View {
        let samples = store.metricHistory[item.id] ?? []
        let hasSample = !samples.isEmpty
        let total = diskUsage.totalDataBytes
        let share = Int((Double(diskUsage.profileBytes) * 100 / Double(max(1, total))).rounded())
        let cpuPeak = samples.map(\.cpuPercent).max() ?? 0
        let rssPeak = samples.map(\.rssBytes).max() ?? 0
        let cpuDetail = !item.running ? (item.isOriginal ? "官方主实例" : "独立副本")
            : (!hasSample ? "等待采样" : (samples.count > 1 && cpuPeak >= 1.0 ? "\(metric.processCount) 进程 · 峰值 \(String(format: "%.1f%%", cpuPeak))" : "\(metric.processCount) 个进程"))
        let memDetail = !item.running ? "最近任务记录"
            : (samples.count > 1 && rssPeak > 0 ? "常驻 RSS · 峰值 \(InstanceDiskUsage.formatBytes(rssPeak))" : "常驻内存 RSS")
        return GroupedInsetCard(palette: palette, cornerRadius: AetherVisual.panelRadius) {
            HStack(spacing: 0) {
                telemetryColumn(item.running ? "cpu" : "shippingbox", item.running ? "CPU 占用" : "实例版本",
                    item.running ? (hasSample ? metric.cpuLabel : "—") : "v\(item.version)", cpuDetail,
                    samples: samples.map(\.cpuPercent))
                Rectangle().fill(palette.hairline).frame(width: 0.5).padding(.vertical, 14)
                telemetryColumn(item.running ? "memorychip" : "clock", item.running ? "内存占用" : "上次活跃",
                    item.running ? (hasSample ? metric.memoryLabel : "—") : (activity.lastUpdatedLabel.isEmpty ? "未运行" : activity.lastUpdatedLabel),
                    memDetail, samples: samples.map { Double($0.rssBytes) })
                Rectangle().fill(palette.hairline).frame(width: 0.5).padding(.vertical, 14)
                telemetryColumn("internaldrive", "数据占用", diskUsage.formattedTotalData,
                    total > 0 ? "资料 \(share)% · 缓存 \(100 - share)%" : "暂无数据")
                    .help("资料 \(diskUsage.formattedProfile) · 缓存 \(diskUsage.formattedUserData)")
                    .accessibilityHint("资料 \(diskUsage.formattedProfile) · 缓存 \(diskUsage.formattedUserData)")
            }.fixedSize(horizontal: false, vertical: true)
        }
    }

    private func telemetryColumn(_ icon: String, _ title: String, _ value: String, _ detail: String, samples: [Double]? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.system(size: 11.5, weight: .medium)).foregroundStyle(palette.secondaryText)
            Text(value).font(.system(size: 21, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(palette.instrumentInkPrimary).lineLimit(1).minimumScaleFactor(0.65)
            if let samples {
                if item.running {
                    trend(samples)
                } else {
                    Capsule().fill(palette.instrumentInkDim.opacity(0.65)).frame(height: 6)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    GeometryReader { geo in
                        let ratio = CGFloat(diskUsage.profileBytes) / CGFloat(max(1, diskUsage.totalDataBytes))
                        Capsule().fill(palette.instrumentInkDim)
                            .overlay(alignment: .leading) {
                                Rectangle().fill(palette.accentPrimary).frame(width: geo.size.width * ratio)
                            }.clipShape(Capsule())
                    }.frame(height: 6)
                    if item.running {
                        Text("\(diskUsage.formattedProfile) / \(diskUsage.formattedUserData)")
                            .font(.system(size: 10, design: .monospaced)).monospacedDigit()
                            .foregroundStyle(palette.tertiaryText).lineLimit(1)
                    }
                }.frame(height: item.running ? 22 : 6, alignment: .center)
            }
            Text(detail).font(.system(size: 11)).monospacedDigit().foregroundStyle(palette.secondaryText)
                .lineLimit(1).minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }

    private func trend(_ samples: [Double]) -> some View {
        Canvas { context, size in
            let peak = max(1, samples.max() ?? 0)
            let bottom = size.height - 3
            let end = size.width - 3
            var line = Path()
            line.move(to: CGPoint(x: 0, y: bottom))
            line.addLine(to: CGPoint(x: size.width, y: bottom))
            context.stroke(line, with: .color(palette.hairline), lineWidth: 0.5)
            let midY = 3 + (bottom - 3) * 0.5
            var midLine = Path()
            midLine.move(to: CGPoint(x: 0, y: midY)); midLine.addLine(to: CGPoint(x: size.width, y: midY))
            context.stroke(midLine, with: .color(palette.hairline.opacity(0.7)), style: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
            guard !samples.isEmpty else { return }
            line = Path()
            let step = (end - 3) / CGFloat(max(1, samples.count - 1))
            for (i, sample) in samples.enumerated() {
                let point = CGPoint(x: end - CGFloat(samples.count - 1 - i) * step, y: bottom - (bottom - 3) * sample / peak)
                if i == 0 { line.move(to: point) } else { line.addLine(to: point) }
            }
            guard let last = line.currentPoint else { return }
            let ink = palette.accentPrimary
            context.stroke(line, with: .color(ink), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
            context.fill(Path(ellipseIn: CGRect(x: last.x - 2.5, y: last.y - 2.5, width: 5, height: 5)), with: .color(ink))
            line.addLine(to: CGPoint(x: end, y: size.height))
            line.addLine(to: CGPoint(x: 3, y: size.height))
            line.closeSubpath()
            if samples.count > 1 {
                context.fill(line, with: .linearGradient(Gradient(colors: [ink.opacity(0.24), .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }
        }.frame(height: 22).help("最近 \(samples.count) 次采样 · 纵轴按峰值缩放")
    }

    private var runtimeGroup: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("运行与任务动态", icon: "waveform.path.ecg")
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
            sectionTitle("账号与隔离配置", icon: "person.crop.circle")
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
                AetherInstrumentHairline(color: palette.hairline, horizontalInset: 16)
                formRow("Bundle Identifier") {
                    HStack(spacing: 8) {
                        Text(item.bundleID).font(.system(size: 12, design: .monospaced)).foregroundStyle(palette.secondaryText).lineLimit(1).truncationMode(.middle)
                        AetherCopyButton(title: "复制", copiedTitle: "已复制", palette: palette) {
                            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(item.bundleID, forType: .string)
                        }
                    }
                }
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
            sectionTitle("偏好设置与维护", icon: "slider.horizontal.3")
            GroupedInsetCard(palette: palette) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("在程序坞 (Dock) 中显示").font(.system(size: 13, weight: .medium)).foregroundStyle(palette.primaryText)
                        Text("同步控制 macOS Dock 栏持久化图标显示").font(.system(size: 11.5)).foregroundStyle(palette.secondaryText)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(get: { store.isShownInDock(item) }, set: { store.setShowInDock(item, show: $0, syncSystemDock: true) }))
                        .labelsHidden().toggleStyle(.switch).tint(palette.accentPrimary)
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
                        Button("日志分析", action: onInspectLogs).buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                        Button("日志目录") { store.showLogs(item) }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                    }
                }
                if !item.isOriginal {
                    AetherInstrumentHairline(color: palette.hairline, horizontalInset: 16)
                    HStack {
                        Button(action: onClearWorkspace) {
                            Label("清空独立工作空间…", systemImage: "eraser").font(.system(size: 12, weight: .medium)).foregroundStyle(palette.sysOrange)
                                .padding(.horizontal, 9).frame(height: 26)
                                .background(palette.sysOrange.opacity(0.10), in: RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous))
                        }
                        .buttonStyle(AetherPressableButtonStyle()).disabled(item.running || store.busy).opacity((item.running || store.busy) ? 0.45 : 1)
                        Spacer()
                        Button(action: onDestroy) {
                            Label("销毁此实例…", systemImage: "trash").font(.system(size: 12, weight: .medium)).foregroundStyle(palette.sysRed)
                                .padding(.horizontal, 9).frame(height: 26)
                                .background(palette.sysRed.opacity(0.10), in: RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous))
                        }
                        .buttonStyle(AetherPressableButtonStyle()).disabled(item.running || store.busy).opacity((item.running || store.busy) ? 0.45 : 1)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                }
            }
        }
    }

    private func sectionTitle(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(palette.secondaryText).padding(.leading, 4)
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
    let onInspect, onOpen, onUpgrade, onInspectLogs: () -> Void
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activity: InstanceActivity { store.activity(for: item) }
    private var account: InstanceAccountInfo { store.account(for: item) }
    private var metric: InstanceResourceMetric { store.metric(for: item) }
    private var diskUsage: InstanceDiskUsage { store.diskUsage(for: item) }
    private var dupCount: Int { store.duplicateCount(for: item) }
    private var statusColor: Color { palette.statusColor(running: item.running, state: activity.state) }
    private var isActiveTask: Bool { item.running && (activity.state == .runningTask || activity.state == .needsAttention) }
    private var canUpgrade: Bool { store.canUpgrade(item) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: AetherVisual.compactPanelRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 11) {
                SquircleInstanceIcon(
                    item: item, statusColor: statusColor, cutoutBackground: isHovered ? palette.panelHoverFill : palette.panelFill,
                    palette: palette, size: 38, isActiveTask: isActiveTask, animationStyle: appearance.animationStyle
                )
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(store.displayTitle(for: item)).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(palette.primaryText).lineLimit(1)
                        Text(item.running ? (item.isHidden ? "已收起" : activity.state.label) : "未启动")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(statusColor)
                            .padding(.horizontal, 6).frame(height: 17)
                            .background(statusColor.opacity(0.12), in: RoundedRectangle(cornerRadius: AetherVisual.badgeRadius, style: .continuous))
                    }
                    Text(account.isLoggedIn ? "\(account.displayEmail(masked: store.maskAccountEmails))\(dupCount > 1 ? " · ×\(dupCount)" : "")" : "未登录")
                        .font(.system(size: 11, design: .monospaced)).monospacedDigit()
                        .foregroundStyle(account.isLoggedIn ? palette.secondaryText : palette.sysOrange).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 4)
                if canUpgrade {
                    Button(action: onUpgrade) { Label("升级实例", systemImage: "arrow.up.circle").labelStyle(.iconOnly) }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                }
            }
            Text(activity.currentAction).font(.system(size: 12)).foregroundStyle(palette.secondaryText).lineLimit(2).frame(maxWidth: .infinity, minHeight: 32, alignment: .topLeading)
            if item.running && activity.state == .runningTask {
                AgentActivityBar(palette: palette, animationStyle: appearance.animationStyle, active: true, height: 3)
            }
            AetherInstrumentHairline(color: palette.hairline)
            HStack {
                Text(item.running ? "\(metric.cpuLabel) · \(metric.memoryLabel)" : "v\(item.version) · \(diskUsage.formattedTotalData)")
                    .font(.system(size: 11, design: .monospaced)).monospacedDigit().foregroundStyle(palette.tertiaryText)
                Spacer()
                if item.running {
                    Button(item.isHidden ? "恢复" : "调出", action: onOpen).buttonStyle(AppleButtonStyle(palette: palette, tone: .primary, compact: true))
                } else {
                    Button("启动", action: onOpen).buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                }
            }
        }
        .padding(14)
        .background(isHovered ? palette.panelHoverFill : palette.panelFill, in: shape)
        .overlay(shape.strokeBorder(
            isHovered ? palette.instrumentChipSelectedStroke : ((item.running && (activity.state == .needsAttention || activity.state == .stalled || activity.state == .error)) ? statusColor.opacity(0.45) : palette.panelRimTop.opacity(0.65)),
            lineWidth: isHovered ? 0.85 : 0.65
        ))
        .contentShape(shape)
        .onTapGesture(count: 2, perform: onOpen)
        .simultaneousGesture(TapGesture(count: 1).onEnded(onInspect))
        .contextMenu {
            InstanceQuickContextMenu(
                item: item, store: store, canUpgrade: canUpgrade,
                onOpen: onOpen, onUpgrade: onUpgrade, onInspectLogs: onInspectLogs
            )
        }
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : AetherVisual.pressFeedback, value: isHovered)
    }
}

private struct InstanceQuickContextMenu: View {
    let item: ManagedInstance
    @ObservedObject var store: InstanceStore
    let canUpgrade: Bool
    let onOpen, onUpgrade, onInspectLogs: () -> Void

    var body: some View {
        Button(item.running ? (item.isHidden ? "恢复窗口" : "调出窗口") : "启动实例", action: onOpen)
        if item.running && !item.isHidden {
            Button("收起窗口") { store.hideInstance(item) }
        }
        if canUpgrade {
            Button("升级至 v\(store.sourceVersion)…", action: onUpgrade)
        }
        Divider()
        Button("运行日志分析…", action: onInspectLogs)
        if store.account(for: item).isLoggedIn {
            Button("复制账号邮箱") { store.copyAccountEmail(for: item) }
        }
        Button(store.isShownInDock(item) ? "从程序坞隐藏" : "在程序坞中显示") {
            store.toggleShowInDock(item)
        }
        Divider()
        Button("在访达中显示应用") { store.reveal(item) }
        Button("打开独立数据目录") { store.revealProfile(item) }
        Button("打开日志目录") { store.showLogs(item) }
        if item.running {
            Divider()
            Button("安全退出实例") { store.quit(item) }
        }
    }
}
