import SwiftUI

struct SheetSymbol: View {
    let name: String
    let color: Color
    var size: CGFloat = 44
    var body: some View {
        Image(systemName: name).font(.system(size: size * 0.44, weight: .semibold)).foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: size * 0.30, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct SheetScaffold<HeaderBadge: View, BodyContent: View, FooterContent: View>: View {
    let palette: TahoePalette
    let title, subtitle: String
    let width: CGFloat
    @ViewBuilder let badge: () -> HeaderBadge
    @ViewBuilder let bodyContent: () -> BodyContent
    @ViewBuilder let footerContent: () -> FooterContent

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                badge()
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).lineLimit(2).font(.system(size: 17, weight: .semibold)).foregroundStyle(palette.primaryText)
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(palette.secondaryText)
                }
                Spacer()
            }
            .padding(18)
            .background(LinearGradient(colors: [palette.accentPrimary.opacity(0.09), .clear], startPoint: .topLeading, endPoint: .trailing))
            AetherInstrumentHairline(color: palette.hairline)
            bodyContent().padding(18)
            AetherInstrumentHairline(color: palette.hairline)
            HStack(spacing: 10) { footerContent() }.frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 18).padding(.vertical, 12).background(palette.listBackground)
        }
        .frame(width: width).background(palette.windowBackground).tint(palette.accentPrimary)
    }
}

struct CreateInstanceSheet: View {
    @ObservedObject var store: InstanceStore
    let palette: TahoePalette
    @Environment(\.dismiss) private var dismiss
    @State private var initialAlias = ""
    @State private var destination = URL(fileURLWithPath: "/Applications")

    private var nextIndex: Int { store.nextAvailableIndex }
    private var ordinal: String { InstanceStore.ordinalName(nextIndex) }
    private var modeColor: Color {
        switch store.sourceCompatibilityMode {
        case .verified: return palette.sysGreen
        case .dynamicReady: return palette.accentPrimary
        case .checking, .missingOriginal: return palette.sysOrange
        case .incompatible: return palette.sysRed
        }
    }

    var body: some View {
        SheetScaffold(palette: palette, title: "创建 Antigravity \(ordinal)", subtitle: "从本机官方 Antigravity.app 克隆并隔离账号、凭据与回调协议。", width: 476) {
            SheetSymbol(name: "plus.square.on.square", color: palette.symbolTint)
        } bodyContent: {
            VStack(alignment: .leading, spacing: 13) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("实例别名（可选）").font(.system(size: 12, weight: .medium)).foregroundStyle(palette.secondaryText)
                    TextField("例如：主力账号 / 备用工作区", text: $initialAlias).textFieldStyle(.roundedBorder)
                }
                GroupedInsetCard(palette: palette) {
                    detailRow("实例名称", "Antigravity \(ordinal)")
                    AetherInstrumentHairline(color: palette.hairline, horizontalInset: 14)
                    detailRow("独立数据目录", "~/.gemini-\(max(nextIndex - 1, 1))", monospaced: true)
                    AetherInstrumentHairline(color: palette.hairline, horizontalInset: 14)
                    detailRow("专属回调协议", "antigravity-\(nextIndex)://", monospaced: true)
                    AetherInstrumentHairline(color: palette.hairline, horizontalInset: 14)
                    HStack {
                        Text("官方源版本").font(.system(size: 12.5)).foregroundStyle(palette.secondaryText)
                        Spacer()
                        Text(store.sourceCompatibilityMode.shortBadge)
                            .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(modeColor)
                            .padding(.horizontal, 6).frame(height: 18)
                            .background(modeColor.opacity(0.14), in: RoundedRectangle(cornerRadius: AetherVisual.badgeRadius, style: .continuous))
                        Text("v\(store.sourceVersion)").font(.system(size: 12.5, weight: .medium, design: .monospaced)).monospacedDigit().foregroundStyle(palette.primaryText)
                    }.padding(.horizontal, 14).padding(.vertical, 9)
                }
                HStack {
                    Text("安装位置").font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.secondaryText)
                    Spacer()
                    Picker("", selection: $destination) {
                        Text("系统应用程序 (/Applications)").tag(URL(fileURLWithPath: "/Applications"))
                        Text("个人应用程序 (~/Applications)").tag(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"))
                    }.labelsHidden().frame(width: 245)
                }
                if !store.canUpgrade {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text("本机官方版本状态为「\(store.compatibility)」，暂不可克隆新实例。").font(.system(size: 11.5))
                    }.foregroundStyle(palette.sysOrange)
                }
            }
        } footerContent: {
            Button("取消") { dismiss() }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary)).keyboardShortcut(.cancelAction)
            Button("创建并启动") { store.createInstance(initialAlias: initialAlias.trimmingCharacters(in: .whitespacesAndNewlines), destination: destination); dismiss() }
                .buttonStyle(AppleButtonStyle(palette: palette, tone: .primary)).keyboardShortcut(.return, modifiers: .command).disabled(store.busy || !store.canUpgrade)
        }
    }

    private func detailRow(_ label: String, _ value: String, monospaced: Bool = false) -> some View {
        HStack {
            Text(label).font(.system(size: 12.5)).foregroundStyle(palette.secondaryText); Spacer()
            Text(value).font(.system(size: 12.5, weight: .medium, design: monospaced ? .monospaced : .default)).monospacedDigit().foregroundStyle(palette.primaryText)
        }.padding(.horizontal, 14).padding(.vertical, 9)
    }
}

struct FastUpgradeSheet: View {
    @ObservedObject var store: InstanceStore
    @ObservedObject var appearance: AppearanceStore
    let instances: [ManagedInstance]
    let palette: TahoePalette
    var force: Bool = false
    let onDismiss: () -> Void

    @State private var startedUpgrade = false
    @State private var createBackup = false

    private var relevantNotes: [SourceReleaseNotes] {
        SourceReleaseNotes.bundled.filter { note in
            note.version.compare(store.sourceVersion, options: .numeric) != .orderedDescending && instances.contains { $0.version.compare(note.version, options: .numeric) == .orderedAscending }
        }.sorted { $0.version.compare($1.version, options: .numeric) == .orderedDescending }
    }

    private var isDynamicMode: Bool {
        if case .dynamicReady = store.sourceCompatibilityMode { return true }
        return false
    }

    private var sheetTitle: String {
        if force {
            return instances.count == 1 ? "与主实例重新同步 (\(store.displayTitle(for: instances[0])))" : "批量与主实例重新同步 (\(instances.count) 个副本)"
        }
        return instances.count == 1 ? "升级实例至 v\(store.sourceVersion)" : "批量极速升级 (\(instances.count) 个副本)"
    }

    var body: some View {
        SheetScaffold(palette: palette, title: sheetTitle, subtitle: "直接以本机官方 v\(store.sourceVersion) 无损原子替换，保留独立账号与数据目录。", width: 556) {
            SheetSymbol(name: force ? "arrow.triangle.2.circlepath" : "arrow.up.circle", color: palette.symbolTint)
        } bodyContent: {
            if startedUpgrade || store.busy { progressSection } else { reviewSection }
        } footerContent: {
            if startedUpgrade || store.busy {
                Button(store.busy ? "升级进行中…" : "完成") { onDismiss() }.buttonStyle(AppleButtonStyle(palette: palette, tone: .primary)).disabled(store.busy)
            } else {
                Button("取消") { onDismiss() }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary)).keyboardShortcut(.cancelAction)
                Button(createBackup ? "备份并执行" : (force ? "立即重新同步" : "立即极速升级")) {
                    startedUpgrade = true
                    store.upgrade(instances, createBackup: createBackup, force: force)
                }
                .buttonStyle(AppleButtonStyle(palette: palette, tone: .primary)).disabled(store.busy || !store.canUpgrade)
            }
        }
    }

    private var reviewSection: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                GroupedInsetCard(palette: palette) {
                    ForEach(Array(instances.enumerated()), id: \.element.id) { idx, item in
                        if idx > 0 { AetherInstrumentHairline(color: palette.hairline, horizontalInset: 14) }
                        HStack {
                            Text(item.badgeLabel).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(palette.secondaryText).frame(width: 48, alignment: .leading)
                            Text(store.displayTitle(for: item)).font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.primaryText)
                            Spacer()
                            Text(force && item.version == store.sourceVersion ? "v\(item.version) · 重适配" : "v\(item.version) → v\(store.sourceVersion)")
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced)).monospacedDigit()
                                .foregroundStyle(force ? palette.accentPrimary : palette.sysOrange)
                        }.padding(.horizontal, 14).padding(.vertical, 9)
                    }
                }
                GroupedInsetCard(palette: palette) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: isDynamicMode ? "wand.and.stars" : "checkmark.seal.fill")
                            .font(.system(size: 13.5))
                            .foregroundStyle(isDynamicMode ? palette.accentPrimary : palette.sysGreen)
                            .padding(.top, 2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(isDynamicMode ? "动态引擎自动适配（无需更新管理器）" : "已验证官方版本")
                                .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(palette.primaryText)
                            Text(isDynamicMode
                                 ? "已自动解析主实例 Mach-O 符号与 ASAR 锚点，可直接完成本地无损升级。\(store.sourceCompatibilityDetail)"
                                 : "主实例哈希与偏移量均匹配已验证配置表，可安全快速替换。\(store.sourceCompatibilityDetail)")
                                .font(.system(size: 11.5)).foregroundStyle(palette.secondaryText)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
                }
                GroupedInsetCard(palette: palette) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("升级前创建安全备份").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(palette.primaryText)
                            Text(createBackup ? "将打包备份旧程序、~/.gemini-* 与窗口缓存并校验完整性" : "关闭后将跳过冗余备份，直接原子替换（推荐极速升级）")
                                .font(.system(size: 11.5)).foregroundStyle(palette.secondaryText)
                        }
                        Spacer()
                        Toggle("", isOn: $createBackup).labelsHidden().toggleStyle(.switch).tint(palette.accentPrimary)
                    }.padding(14)
                }
                if !force {
                    GroupedInsetCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack {
                                Text("版本更新亮点").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(palette.primaryText); Spacer()
                                Link("官方更新日志", destination: URL(string: "https://www.antigravity.google/docs/changelog?tab=hub")!).font(.system(size: 11.5))
                            }
                            if relevantNotes.isEmpty {
                                Text("当前版本区间暂无内置中文摘要，可点击右上角查看官方日志。").font(.system(size: 11.5)).foregroundStyle(palette.secondaryText)
                            } else {
                                ForEach(relevantNotes) { note in
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("v\(note.version)").font(.system(size: 11.5, weight: .semibold, design: .monospaced)).foregroundStyle(palette.primaryText)
                                        ForEach(note.highlights, id: \.self) { line in
                                            HStack(alignment: .top, spacing: 6) {
                                                Text("•").foregroundStyle(palette.secondaryText)
                                                Text(line).font(.system(size: 11.5)).foregroundStyle(palette.primaryText).fixedSize(horizontal: false, vertical: true)
                                            }
                                        }
                                    }
                                }
                            }
                        }.padding(14)
                    }
                }
            }
        }.frame(maxHeight: 330)
    }

    private var progressSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(store.busy ? (store.operationStage.isEmpty ? "正在执行升级…" : store.operationStage) : (store.error == nil ? "升级完成" : "升级失败"))
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(store.error == nil ? palette.primaryText : palette.sysRed)
                Spacer()
                if let progress = store.operationProgress {
                    Text("\(Int(progress * 100))%").font(.system(size: 12, weight: .medium, design: .monospaced)).monospacedDigit().foregroundStyle(palette.primaryText)
                }
            }
            AgentActivityBar(palette: palette, animationStyle: appearance.animationStyle, progress: store.operationProgress, active: store.busy, height: 5)
            GroupedInsetCard(palette: palette) {
                ScrollView {
                    Text(store.output.isEmpty ? "正在准备升级环境…" : store.output).font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(palette.secondaryText).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(10)
                }.frame(height: 155)
            }
            if let error = store.error { Text(error).font(.system(size: 11.5)).foregroundStyle(palette.sysRed) }
        }
    }
}

enum DangerConfirmationMode { case clearWorkspace, destroyInstance }

struct DangerConfirmationSheet: View {
    let mode: DangerConfirmationMode
    let item: ManagedInstance
    let busy: Bool
    let palette: TahoePalette
    let onConfirm: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirmation = ""
    private var isDestroy: Bool { mode == .destroyInstance }

    var body: some View {
        SheetScaffold(palette: palette, title: isDestroy ? "销毁 \(item.name)" : "清空 \(item.name) 的工作空间", subtitle: isDestroy ? "永久删除此副本的应用、数据目录与独立凭据文件。" : "保留应用与独立登录文件，仅清空工作空间目录内容。", width: 490) {
            SheetSymbol(name: isDestroy ? "trash" : "eraser", color: isDestroy ? palette.sysRed : palette.sysOrange)
        } bodyContent: {
            VStack(alignment: .leading, spacing: 12) {
                GroupedInsetCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 4) {
                        if isDestroy { Text(item.path.path); Text(item.profile); Text(item.userDataURL.path); Text(item.logsURL.path) } else { Text(item.profile) }
                    }.font(.system(size: 11, design: .monospaced)).foregroundStyle(palette.secondaryText).textSelection(.enabled).padding(14).frame(maxWidth: .infinity, alignment: .leading)
                }
                if item.running {
                    HStack(spacing: 6) { Image(systemName: "exclamationmark.triangle.fill"); Text("实例仍在运行中，请先安全退出实例后再执行此操作。") }.font(.system(size: 12, weight: .medium)).foregroundStyle(palette.sysOrange)
                }
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("请输入完整实例名称以确认：\(item.name)").font(.system(size: 12)).foregroundStyle(palette.secondaryText); Spacer()
                        Button("填入名称") { confirmation = item.name }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                    }
                    TextField("输入 \(item.name)", text: $confirmation).textFieldStyle(.roundedBorder)
                }
            }
        } footerContent: {
            Button("取消") { dismiss() }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary)).keyboardShortcut(.cancelAction)
            Button(isDestroy ? "永久销毁" : "永久清空") { onConfirm(); dismiss() }
                .buttonStyle(AppleButtonStyle(palette: palette, tone: .destructive)).disabled(busy || item.running || confirmation != item.name)
        }
    }
}

enum PreferencesTab: String, CaseIterable, Identifiable {
    case appearance, general, engine
    var id: Self { self }
    var title: String {
        switch self { case .appearance: return "外观与色彩"; case .general: return "通用与交互"; case .engine: return "引擎与存储" }
    }
    var symbol: String {
        switch self { case .appearance: return "paintpalette"; case .general: return "slider.horizontal.3"; case .engine: return "internaldrive" }
    }
}

/// Faithful AetherRoute v4.0 Appearance & Color Study Studio Preferences Sheet.
struct PreferencesSheet: View {
    @ObservedObject var store: InstanceStore
    @ObservedObject var appearance: AppearanceStore
    let palette: TahoePalette
    @Binding var autoCheckUpdates: Bool
    let onCheckForUpdates: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var tabNS
    @State private var selectedTab: PreferencesTab = .appearance
    @State private var showDiagnosticDetails = false
    @State private var hygieneItems: [StorageHygieneItem] = []
    @State private var selectedHygieneIDs = Set<String>()
    @State private var isScanningHygiene = false
    @State private var showHygieneConfirm = false
    @State private var lastHygieneNotice = ""

    private var activePercent: Int { Int((appearance.colorStudyPosition * 100.0).rounded()) }
    private var transparencyPercent: Int { Int((appearance.windowTransparency * 100.0).rounded()) }
    private var modeColor: Color {
        switch store.sourceCompatibilityMode {
        case .verified: return palette.sysGreen
        case .dynamicReady: return palette.accentPrimary
        case .checking, .missingOriginal: return palette.sysOrange
        case .incompatible: return palette.sysRed
        }
    }

    private var selectedHygieneItems: [StorageHygieneItem] {
        hygieneItems.filter { selectedHygieneIDs.contains($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                SheetSymbol(name: "gearshape", color: palette.symbolTint, size: 32)
                Text("外观与系统设置").font(.system(size: 16, weight: .semibold)).foregroundStyle(palette.primaryText)
                Spacer()
                HStack(spacing: 2) {
                    ForEach(PreferencesTab.allCases) { tab in
                        let active = selectedTab == tab
                        Button {
                            withAnimation(AetherVisual.anim(AetherVisual.gentleSpring, reduceMotion: reduceMotion, style: appearance.animationStyle)) {
                                selectedTab = tab
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: tab.symbol).font(.system(size: 10.5))
                                Text(tab.title).font(.system(size: 11.5, weight: active ? .semibold : .medium))
                            }
                            .foregroundStyle(active ? palette.primaryText : palette.secondaryText)
                            .padding(.horizontal, 9).frame(height: 24)
                            .background {
                                if active {
                                    RoundedRectangle(cornerRadius: 5.5, style: .continuous).fill(palette.instrumentChipSelected)
                                        .overlay(RoundedRectangle(cornerRadius: 5.5, style: .continuous).strokeBorder(palette.instrumentChipSelectedStroke, lineWidth: 0.5))
                                        .matchedGeometryEffect(id: "prefTab", in: tabNS)
                                }
                            }
                        }.buttonStyle(.plain)
                    }
                }
                .padding(2).background(palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous))
                Button("完成") { dismiss() }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true)).keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 18).frame(height: 60).background(palette.accentPrimary.opacity(0.055))
            AetherInstrumentHairline(color: palette.hairline)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch selectedTab {
                    case .appearance:
                        appearanceTabContent
                    case .general:
                        generalTabContent
                    case .engine:
                        engineTabContent
                        storageHygieneCard
                    }
                }.padding(18)
            }.frame(height: 520)
        }
        .frame(width: 600).background(palette.windowBackground).tint(palette.accentPrimary)
        .onAppear { reloadStorageHygiene() }
        .alert("确认清理已勾选的历史备份与孤儿残留？", isPresented: $showHygieneConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认清理 (\(InstanceDiskUsage.formatBytes(selectedHygieneBytes)))", role: .destructive) {
                executeStorageHygieneCleanup()
            }
        } message: {
            let targets = selectedHygieneItems
            Text("将清理以下 \(targets.count) 项已勾选残留（未勾选项将保留，且绝不触碰任何现有实例代码、账号或工作区）：\n" + targets.prefix(6).map(\.displayPath).joined(separator: "\n"))
        }
    }

    @ViewBuilder
    private var appearanceTabContent: some View {
                    // 1. Appearance (System / Light / Dark)
                    GroupedInsetCard(palette: palette) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("外观模式").font(.system(size: 13, weight: .medium)).foregroundStyle(palette.primaryText)
                                Text(appearance.appTheme.subtitle).font(.system(size: 11.5)).foregroundStyle(palette.secondaryText)
                            }
                            Spacer()
                            HStack(spacing: 2) {
                                ForEach(AppTheme.allCases) { theme in
                                    let selected = appearance.appTheme == theme
                                    Button {
                                        withAnimation(AetherVisual.anim(AetherVisual.quickFade, reduceMotion: reduceMotion, style: appearance.animationStyle)) {
                                            appearance.appTheme = theme
                                        }
                                    } label: {
                                        Text(theme.title).font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                            .foregroundStyle(selected ? palette.primaryText : palette.secondaryText)
                                            .padding(.horizontal, 12).frame(height: 24)
                                            .background(selected ? palette.instrumentChipSelected : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(selected ? palette.instrumentChipSelectedStroke : .clear, lineWidth: 0.5))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(2).background(palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous))
                        }
                        .padding(16)
                    }

                    // 2. Color Study Studio
                    GroupedInsetCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 8) {
                                Text("色彩研究 · Color Study").font(.system(size: 13, weight: .semibold)).foregroundStyle(palette.primaryText)
                                Spacer()
                                if !appearance.isColorStudyDefault {
                                    Button("重置") {
                                        withAnimation(AetherVisual.anim(AetherVisual.gentleSpring, reduceMotion: reduceMotion, style: appearance.animationStyle)) {
                                            appearance.resetColorStudyToDefault()
                                        }
                                    }
                                    .buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                                }
                                Text(appearance.colorStudy == .classic ? appearance.colorStudy.title : "\(appearance.colorStudy.title) · \(activePercent)%")
                                    .font(.system(size: 11.5, weight: .medium, design: .monospaced)).monospacedDigit()
                                    .foregroundStyle(palette.secondaryText)
                            }

                            AetherColorStudyPreviewCard(
                                style: appearance.colorStudy,
                                position: appearance.colorStudyPosition,
                                isMotionEnabled: appearance.livingMotionEnabled,
                                height: 152,
                                onScrubPosition: { appearance.colorStudyPosition = $0 }
                            )

                            classicDefaultRow

                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                                ForEach(AppColorStudy.spectrumStudies) { study in
                                    colorStudyTile(study)
                                }
                            }

                            if appearance.colorStudy.isSpectrumTheme {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 10) {
                                        Button { appearance.colorStudyPosition = AppColorStudyPhase.obsidian.presetPosition } label: {
                                            Image(systemName: "circle.lefthalf.filled").font(.system(size: 13)).foregroundStyle(palette.secondaryText)
                                        }.buttonStyle(.plain)
                                        AetherLensSlider(value: $appearance.colorStudyPosition, in: 0...1, palette: palette, step: 0.01)
                                        Button { appearance.colorStudyPosition = AppColorStudyPhase.silk.presetPosition } label: {
                                            Image(systemName: "rays").font(.system(size: 13)).foregroundStyle(palette.secondaryText)
                                        }.buttonStyle(.plain)
                                    }
                                    HStack(spacing: 8) {
                                        ForEach(AppColorStudyPhase.allCases) { phase in
                                            let pct = Int((phase.presetPosition * 100.0).rounded())
                                            let selected = AppColorStudyPhase.phase(for: appearance.colorStudyPosition) == phase
                                            Button {
                                                withAnimation(AetherVisual.anim(AetherVisual.gentleSpring, reduceMotion: reduceMotion, style: appearance.animationStyle)) {
                                                    appearance.colorStudyPosition = phase.presetPosition
                                                }
                                            } label: {
                                                Text("\(pct)% \(phase.title)")
                                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium)).monospacedDigit()
                                                    .foregroundStyle(selected ? palette.primaryText : palette.secondaryText)
                                                    .frame(maxWidth: .infinity).frame(height: 26)
                                                    .background(selected ? palette.instrumentChipSelected : palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous))
                                                    .overlay(RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous).strokeBorder(selected ? palette.instrumentChipSelectedStroke : palette.hairline, lineWidth: 0.5))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    toggleRow("流动光谱光效", subtitle: "在窗口底层启用 GPU 合成的 28° 竖纹微光呼吸动画", isOn: $appearance.livingMotionEnabled)
                                        .padding(.top, 2)
                                }
                            }
                        }
                        .padding(16)
                    }

                    // 3. Window Transparency
                    GroupedInsetCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("窗口通透度").font(.system(size: 13, weight: .semibold)).foregroundStyle(palette.primaryText)
                                Spacer()
                                Text("\(transparencyPercent)%").font(.system(size: 11.5, weight: .medium, design: .monospaced)).monospacedDigit().foregroundStyle(palette.secondaryText)
                            }
                            AetherLensSlider(value: $appearance.windowTransparency, in: 0...1, palette: palette, step: 0.01)
                            HStack(spacing: 8) {
                                ForEach([(0.0, "0% 实色"), (0.35, "35% 轻透"), (0.70, "70% 通透")], id: \.0) { preset, label in
                                    let selected = abs(appearance.windowTransparency - preset) < 0.03
                                    Button {
                                        withAnimation(AetherVisual.anim(AetherVisual.gentleSpring, reduceMotion: reduceMotion, style: appearance.animationStyle)) {
                                            appearance.windowTransparency = preset
                                        }
                                    } label: {
                                        Text(label).font(.system(size: 11.5, weight: selected ? .semibold : .medium)).monospacedDigit()
                                            .foregroundStyle(selected ? palette.primaryText : palette.secondaryText)
                                            .frame(maxWidth: .infinity).frame(height: 26)
                                            .background(selected ? palette.instrumentChipSelected : palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous).strokeBorder(selected ? palette.instrumentChipSelectedStroke : palette.hairline, lineWidth: 0.5))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(16)
                    }

                    // 4. Motion & System
    }

    @ViewBuilder
    private var generalTabContent: some View {
                    GroupedInsetCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("动效风格").font(.system(size: 13, weight: .medium)).foregroundStyle(palette.primaryText)
                                    Text(appearance.animationStyle.subtitle).font(.system(size: 11.5)).foregroundStyle(palette.secondaryText)
                                }
                                Spacer()
                                HStack(spacing: 2) {
                                    ForEach(AnimationStyle.allCases) { style in
                                        let selected = appearance.animationStyle == style
                                        Button { appearance.animationStyle = style } label: {
                                            Text(style.title).font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                                .foregroundStyle(selected ? palette.primaryText : palette.secondaryText)
                                                .padding(.horizontal, 12).frame(height: 24)
                                                .background(selected ? palette.instrumentChipSelected : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(selected ? palette.instrumentChipSelectedStroke : .clear, lineWidth: 0.5))
                                        }.buttonStyle(.plain)
                                    }
                                }
                                .padding(2).background(palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous))
                            }
                            .padding(.horizontal, 16).padding(.vertical, 11)
                            AetherInstrumentHairline(color: palette.hairline, horizontalInset: 16)
                            toggleRow("全局快捷键 (⌥0 ~ ⌥9)", subtitle: "⌥0 收起全部窗口，⌥1~⌥9 秒切对应编号实例", isOn: $store.globalHotkeysEnabled)
                                .padding(.horizontal, 16).padding(.vertical, 10)
                            AetherInstrumentHairline(color: palette.hairline, horizontalInset: 16)
                            toggleRow("迷你悬浮圆盘置顶", subtitle: "迷你模式圆盘始终悬浮于其他应用窗口之上", isOn: $appearance.miniAlwaysOnTop)
                                .padding(.horizontal, 16).padding(.vertical, 10)
                            AetherInstrumentHairline(color: palette.hairline, horizontalInset: 16)
                            toggleRow("后台任务完成通知", subtitle: "Agent 完成、挂起或等待确认时推送系统通知", isOn: $store.notificationsEnabled)
                                .padding(.horizontal, 16).padding(.vertical, 10)
                            AetherInstrumentHairline(color: palette.hairline, horizontalInset: 16)
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Sparkle 自动检查更新").font(.system(size: 13, weight: .medium)).foregroundStyle(palette.primaryText)
                                    Text("发现新版本适配时自动提醒").font(.system(size: 11.5)).foregroundStyle(palette.secondaryText)
                                }
                                Spacer()
                                Button("检查更新…") { dismiss(); onCheckForUpdates() }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                                Toggle("", isOn: $autoCheckUpdates).labelsHidden().toggleStyle(.switch).tint(palette.accentPrimary)
                            }.padding(.horizontal, 16).padding(.vertical, 10)
                        }
                    }
    }

    @ViewBuilder
    private var engineTabContent: some View {
                    GroupedInsetCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text("主实例动态适配引擎").font(.system(size: 13, weight: .medium)).foregroundStyle(palette.primaryText)
                                        Text(store.sourceCompatibilityMode.shortBadge)
                                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(modeColor)
                                            .padding(.horizontal, 6).frame(height: 17)
                                            .background(modeColor.opacity(0.14), in: RoundedRectangle(cornerRadius: AetherVisual.badgeRadius, style: .continuous))
                                    }
                                    Text(store.sourceCompatibilityDetail.isEmpty ? "当前主实例 v\(store.sourceVersion) · \(store.sourceCompatibilityMode.statusLabel)" : "v\(store.sourceVersion) · \(store.sourceCompatibilityDetail)")
                                        .font(.system(size: 11)).foregroundStyle(palette.secondaryText).lineLimit(1).truncationMode(.middle)
                                }
                                Spacer()
                                Button(showDiagnosticDetails ? "收起诊断" : "查看诊断") {
                                    withAnimation(AetherVisual.anim(AetherVisual.disclosure, reduceMotion: reduceMotion, style: appearance.animationStyle)) {
                                        showDiagnosticDetails.toggle()
                                    }
                                }.buttonStyle(AppleButtonStyle(palette: palette, tone: .subtle, compact: true))
                                Button("重新检测") { store.recheckSourceCompatibility() }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                            }.padding(.horizontal, 16).padding(.vertical, 12)
                            if showDiagnosticDetails {
                                VStack(alignment: .leading, spacing: 8) {
                                    ScrollView {
                                        Text(store.lastProbeDiagnosticJSON.isEmpty ? "暂无诊断数据，请点击「重新检测」" : store.lastProbeDiagnosticJSON)
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(palette.secondaryText)
                                            .textSelection(.enabled)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(10)
                                    }
                                    .frame(height: 132)
                                    .background(palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.cardRadius, style: .continuous))
                                    HStack {
                                        Spacer()
                                        AetherCopyButton(title: "复制诊断 JSON", copiedTitle: "已复制", palette: palette) {
                                            NSPasteboard.general.clearContents()
                                            NSPasteboard.general.setString(store.lastProbeDiagnosticJSON, forType: .string)
                                        }
                                    }
                                }
                                .padding(.horizontal, 16).padding(.bottom, 12)
                                .transition(AetherVisual.accordionExpand(reduceMotion: reduceMotion))
                            }
                        }
                    }
    }

    private var selectedHygieneBytes: Int64 {
        selectedHygieneItems.reduce(0) { $0 + $1.bytes }
    }

    private var storageHygieneCard: some View {
        let allSelected = !hygieneItems.isEmpty && selectedHygieneIDs.count == hygieneItems.count
        return GroupedInsetCard(palette: palette) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("存储巡检与残留清理").font(.system(size: 13, weight: .semibold)).foregroundStyle(palette.primaryText)
                        Text("全实例数据占用 \(store.totalFleetDataLabel) · 已勾选 \(selectedHygieneItems.count)/\(hygieneItems.count) 项 (\(InstanceDiskUsage.formatBytes(selectedHygieneBytes)))")
                            .font(.system(size: 11.5)).monospacedDigit().foregroundStyle(palette.secondaryText)
                    }
                    Spacer()
                    if !hygieneItems.isEmpty {
                        Button(allSelected ? "取消全选" : "全选") {
                            selectedHygieneIDs = allSelected ? [] : Set(hygieneItems.map(\.id))
                        }.buttonStyle(AppleButtonStyle(palette: palette, tone: .subtle, compact: true))
                    }
                    Button(isScanningHygiene ? "扫描中…" : "重新扫描") { reloadStorageHygiene() }
                        .buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                        .disabled(isScanningHygiene)
                    if !hygieneItems.isEmpty {
                        Button("清理已选…") { showHygieneConfirm = true }
                            .buttonStyle(AppleButtonStyle(palette: palette, tone: .primary, compact: true))
                            .disabled(isScanningHygiene || store.busy || selectedHygieneItems.isEmpty)
                    }
                }
                if !lastHygieneNotice.isEmpty {
                    Text(lastHygieneNotice).font(.system(size: 11.5, weight: .medium)).monospacedDigit().foregroundStyle(palette.sysGreen)
                }
                if hygieneItems.isEmpty && !isScanningHygiene {
                    Text("未检测到历史升级备份、旧版状态残留或已卸载分身的孤儿日志目录。")
                        .font(.system(size: 11.5)).foregroundStyle(palette.tertiaryText)
                } else {
                    ForEach(hygieneItems) { entry in
                        let checked = selectedHygieneIDs.contains(entry.id)
                        AetherInstrumentHairline(color: palette.hairline)
                        HStack(spacing: 8) {
                            Button {
                                if checked { selectedHygieneIDs.remove(entry.id) } else { selectedHygieneIDs.insert(entry.id) }
                            } label: {
                                Image(systemName: checked ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(checked ? palette.accentPrimary : palette.tertiaryText)
                            }.buttonStyle(.plain)
                            VStack(alignment: .leading, spacing: 1.5) {
                                HStack(spacing: 6) {
                                    Text(entry.title).font(.system(size: 12, weight: .medium)).foregroundStyle(palette.primaryText).lineLimit(1)
                                    Text(entry.category).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(palette.secondaryText)
                                        .padding(.horizontal, 5).frame(height: 16)
                                        .background(palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.badgeRadius, style: .continuous))
                                }
                                Text(entry.displayPath).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(palette.tertiaryText)
                                    .lineLimit(1).truncationMode(.middle).help(entry.url.path)
                            }
                            Spacer(minLength: 6)
                            Text(entry.formattedSize).font(.system(size: 11, weight: .medium, design: .monospaced)).monospacedDigit()
                                .foregroundStyle(palette.secondaryText)
                            Button("访达") { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }
                                .buttonStyle(AppleButtonStyle(palette: palette, tone: .subtle, compact: true))
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private func reloadStorageHygiene() {
        guard !isScanningHygiene else { return }
        isScanningHygiene = true
        let snapshot = store.instances
        Task.detached(priority: .utility) {
            let scanned = StorageHygieneScanner.scan(installedInstances: snapshot)
            await MainActor.run {
                hygieneItems = scanned
                selectedHygieneIDs = Set(scanned.map(\.id))
                isScanningHygiene = false
            }
        }
    }

    private func executeStorageHygieneCleanup() {
        let targets = selectedHygieneItems
        guard !targets.isEmpty else { return }
        isScanningHygiene = true
        Task.detached(priority: .userInitiated) {
            let result = StorageHygieneScanner.removeConfirmedItems(targets)
            let refreshed = StorageHygieneScanner.scan(installedInstances: await MainActor.run { store.instances })
            await MainActor.run {
                hygieneItems = refreshed
                selectedHygieneIDs = Set(refreshed.map(\.id))
                isScanningHygiene = false
                lastHygieneNotice = "已清理 \(result.removedCount) 项残留，释放 \(InstanceDiskUsage.formatBytes(result.freedBytes))"
            }
        }
    }

    private var classicDefaultRow: some View {
        let selected = appearance.colorStudy == .classic
        let classic = AppColorStudy.classic
        return Button {
            withAnimation(AetherVisual.anim(AetherVisual.gentleSpring, reduceMotion: reduceMotion, style: appearance.animationStyle)) {
                appearance.colorStudy = .classic
            }
        } label: {
            HStack(spacing: 12) {
                HStack(spacing: 0) {
                    ForEach(Array(classic.tierList.enumerated()), id: \.offset) { _, rgb in
                        Rectangle().fill(rgb.color())
                    }
                }
                .frame(width: 48, height: 16).clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.black.opacity(0.14), lineWidth: 0.5))
                VStack(alignment: .leading, spacing: 1) {
                    Text(classic.title).font(.system(size: 12.5, weight: selected ? .semibold : .medium)).foregroundStyle(palette.primaryText)
                    Text(classic.subtitle).font(.system(size: 10.5)).foregroundStyle(palette.secondaryText).lineLimit(1)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 14)).foregroundStyle(palette.instrumentInkPrimary)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(selected ? palette.instrumentChipSelected : palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: AetherVisual.cardRadius, style: .continuous).strokeBorder(selected ? palette.instrumentInkPrimary : palette.hairline, lineWidth: selected ? 1.25 : 0.5))
        }
        .buttonStyle(AetherPressableButtonStyle())
    }

    private func colorStudyTile(_ study: AppColorStudy) -> some View {
        let selected = appearance.colorStudy == study
        return Button {
            withAnimation(AetherVisual.anim(AetherVisual.gentleSpring, reduceMotion: reduceMotion, style: appearance.animationStyle)) {
                appearance.colorStudy = study
            }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 0) {
                    ForEach(Array(study.tierList.enumerated()), id: \.offset) { _, rgb in
                        Rectangle().fill(rgb.color())
                    }
                }
                .frame(height: 16).clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5))
                HStack {
                    Text(study.studyNumber).font(.system(size: 9.5, design: .monospaced)).monospacedDigit().foregroundStyle(palette.tertiaryText)
                    Spacer()
                    if selected {
                        Circle().fill(palette.instrumentInkPrimary).frame(width: 6, height: 6)
                    }
                }
                Text(study.title).font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? palette.primaryText : palette.secondaryText).lineLimit(1).minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 6).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? palette.instrumentChipSelected : palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: AetherVisual.cardRadius, style: .continuous).strokeBorder(selected ? palette.instrumentInkPrimary : palette.hairline, lineWidth: selected ? 1.25 : 0.5))
        }
        .buttonStyle(AetherPressableButtonStyle())
        .help("\(study.title) — \(study.subtitle)")
    }

    private func toggleRow(_ title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(palette.primaryText)
                Text(subtitle).font(.system(size: 11.5)).foregroundStyle(palette.secondaryText)
            }
            Spacer()
            Toggle("", isOn: isOn).labelsHidden().toggleStyle(.switch).tint(palette.accentPrimary)
        }
    }
}

private enum LogSeverityFilter: String, CaseIterable {
    case errorsOnly = "仅错误", issues = "异常与警告", all = "全部尾部"
}

struct LogInspectorSheet: View {
    let item: ManagedInstance
    @ObservedObject var store: InstanceStore
    let palette: TahoePalette
    @Environment(\.dismiss) private var dismiss
    @State private var report = InstanceLogReport()
    @State private var severityFilter: LogSeverityFilter = .issues
    @State private var sourceFilter = "all"
    @State private var query = ""
    @State private var expandedIDs = Set<Int>()
    @State private var liveTail = false
    @State private var copiedEntryID: Int?

    private var filteredEntries: [InstanceLogEntry] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return report.entries.reversed().filter { entry in
            switch severityFilter {
            case .errorsOnly: if entry.level != .error { return false }
            case .issues: if entry.level == .info { return false }
            case .all: break
            }
            if sourceFilter != "all" && entry.source != sourceFilter { return false }
            if !q.isEmpty && !entry.message.lowercased().contains(q) && !entry.source.lowercased().contains(q) { return false }
            return true
        }
    }

    var body: some View {
        let visible = filteredEntries
        SheetScaffold(
            palette: palette,
            title: "\(store.displayTitle(for: item)) · 运行日志分析",
            subtitle: "按尾部 64 KB 零阻塞采样 main.log 与 language_server.log，点击条目可展开完整内容。",
            width: 660
        ) {
            SheetSymbol(name: "doc.text.magnifyingglass", color: report.errorCount > 0 ? palette.sysOrange : palette.symbolTint)
        } bodyContent: {
            VStack(alignment: .leading, spacing: 11) {
                GroupedInsetCard(palette: palette) {
                    HStack(spacing: 0) {
                        metricCell("日志总大小", InstanceDiskUsage.formatBytes(report.totalBytes),
                                   "main \(InstanceDiskUsage.formatBytes(report.mainLogBytes)) · LS \(InstanceDiskUsage.formatBytes(report.serverLogBytes))", palette.primaryText)
                        Rectangle().fill(palette.hairline).frame(width: 0.5).padding(.vertical, 10)
                        metricCell("尾部错误", "\(report.errorCount)", "真实 Error / Fatal 条目", report.errorCount > 0 ? palette.sysRed : palette.sysGreen)
                        Rectangle().fill(palette.hairline).frame(width: 0.5).padding(.vertical, 10)
                        metricCell("尾部警告", "\(report.warningCount)", "匹配 \(visible.count) / \(report.entries.count) 条", report.warningCount > 0 ? palette.sysOrange : palette.secondaryText)
                    }.fixedSize(horizontal: false, vertical: true)
                }

                if !report.anomalies.isEmpty {
                    GroupedInsetCard(palette: palette) {
                        ForEach(Array(report.anomalies.enumerated()), id: \.element.id) { idx, item in
                            if idx > 0 { AetherInstrumentHairline(color: palette.hairline, horizontalInset: 14) }
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: item.isError ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                                    .font(.system(size: 12.5)).foregroundStyle(item.isError ? palette.sysRed : palette.sysOrange).padding(.top, 2)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(item.title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(palette.primaryText)
                                        Text("×\(item.count)").font(.system(size: 10.5, weight: .semibold, design: .monospaced)).monospacedDigit()
                                            .foregroundStyle(item.isError ? palette.sysRed : palette.sysOrange)
                                            .padding(.horizontal, 6).frame(height: 17)
                                            .background((item.isError ? palette.sysRed : palette.sysOrange).opacity(0.14), in: RoundedRectangle(cornerRadius: AetherVisual.badgeRadius, style: .continuous))
                                    }
                                    Text(item.detail).font(.system(size: 11.5)).foregroundStyle(palette.secondaryText)
                                }
                                Spacer(minLength: 0)
                            }.padding(.horizontal, 14).padding(.vertical, 9)
                        }
                    }
                }

                HStack(spacing: 6) {
                    HStack(spacing: 2) {
                        ForEach(LogSeverityFilter.allCases, id: \.self) { level in
                            filterChip(level.rawValue, active: severityFilter == level) { severityFilter = level }
                        }
                    }
                    .padding(2).background(palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous))

                    HStack(spacing: 2) {
                        filterChip("全部源", active: sourceFilter == "all") { sourceFilter = "all" }
                        filterChip("Electron", active: sourceFilter == "main.log") { sourceFilter = "main.log" }
                        filterChip("LS", active: sourceFilter == "language_server.log") { sourceFilter = "language_server.log" }
                    }
                    .padding(2).background(palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous))

                    TextField("过滤关键字", text: $query).textFieldStyle(.roundedBorder).font(.system(size: 11.5))
                    if item.running {
                        Button { liveTail.toggle() } label: {
                            HStack(spacing: 4) {
                                Circle().fill(liveTail ? palette.sysGreen : palette.tertiaryText).frame(width: 6, height: 6)
                                Text("追踪")
                            }
                        }
                        .buttonStyle(AppleButtonStyle(palette: palette, tone: liveTail ? .primary : .secondary, compact: true))
                        .help("每 3 秒自动刷新尾部日志")
                    }
                    Button("刷新") { reload(autoFallback: false) }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                }

                GroupedInsetCard(palette: palette) {
                    ScrollView {
                        if visible.isEmpty {
                            Text(report.totalBytes == 0 ? "该实例尚未生成运行日志。" : "当前筛选条件下没有匹配记录。")
                                .font(.system(size: 12)).foregroundStyle(palette.secondaryText)
                                .frame(maxWidth: .infinity, minHeight: 160)
                        } else {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(visible) { entry in
                                    let isExpanded = expandedIDs.contains(entry.id)
                                    HStack(alignment: .top, spacing: 8) {
                                        Text(entry.level.label).font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(levelColor(entry.level)).frame(width: 34, height: 17)
                                            .background(levelColor(entry.level).opacity(0.14), in: RoundedRectangle(cornerRadius: AetherVisual.badgeRadius, style: .continuous))
                                        VStack(alignment: .leading, spacing: 1.5) {
                                            Text("\(entry.source)\(entry.timestamp.isEmpty ? "" : " · \(entry.timestamp)")")
                                                .font(.system(size: 10, design: .monospaced)).monospacedDigit().foregroundStyle(palette.tertiaryText)
                                            Text(entry.message).font(.system(size: 11, design: .monospaced)).foregroundStyle(palette.primaryText)
                                                .textSelection(.enabled).lineLimit(isExpanded ? nil : 2)
                                        }
                                        Spacer(minLength: 4)
                                        Button {
                                            NSPasteboard.general.clearContents()
                                            NSPasteboard.general.setString("[\(entry.level.label)][\(entry.source)] \(entry.timestamp) \(entry.message)", forType: .string)
                                            copiedEntryID = entry.id
                                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { if copiedEntryID == entry.id { copiedEntryID = nil } }
                                        } label: {
                                            Image(systemName: copiedEntryID == entry.id ? "checkmark" : "doc.on.doc")
                                                .font(.system(size: 10)).foregroundStyle(copiedEntryID == entry.id ? palette.sysGreen : palette.tertiaryText)
                                        }.buttonStyle(.plain).help("复制此条日志")
                                    }
                                    .contentShape(Rectangle())
                                    .onTapGesture { if isExpanded { expandedIDs.remove(entry.id) } else { expandedIDs.insert(entry.id) } }
                                    AetherInstrumentHairline(color: palette.hairline)
                                }
                            }.padding(12)
                        }
                    }.frame(height: 230)
                }
            }
        } footerContent: {
            Button("打开日志目录") { store.showLogs(item) }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary))
            AetherCopyButton(title: "复制诊断摘要", copiedTitle: "已复制", palette: palette) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(exportSummary(visible), forType: .string)
            }
            Spacer()
            Button("关闭") { dismiss() }.buttonStyle(AppleButtonStyle(palette: palette, tone: .primary)).keyboardShortcut(.cancelAction)
        }
        .onAppear { reload(autoFallback: true) }
        .onReceive(Timer.publish(every: 3.0, tolerance: 0.5, on: .main, in: .common).autoconnect()) { _ in
            if liveTail { reload(autoFallback: false) }
        }
    }

    private func reload(autoFallback: Bool) {
        let logsURL = item.logsURL
        Task.detached(priority: .userInitiated) {
            let analyzed = InstanceLogAnalyzer.analyze(logsURL: logsURL)
            await MainActor.run {
                report = analyzed
                if autoFallback && analyzed.errorCount == 0 && analyzed.warningCount == 0 { severityFilter = .all }
            }
        }
    }

    private func levelColor(_ level: InstanceLogLevel) -> Color {
        switch level { case .error: return palette.sysRed; case .warning: return palette.sysOrange; case .info: return palette.secondaryText }
    }

    private func metricCell(_ title: String, _ value: String, _ detail: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(palette.secondaryText)
            Text(value).font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(color)
            Text(detail).font(.system(size: 10.5)).monospacedDigit().foregroundStyle(palette.tertiaryText).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 10)
    }

    private func filterChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 11, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? palette.primaryText : palette.secondaryText)
                .padding(.horizontal, 8).frame(height: 22)
                .background(active ? palette.instrumentChipSelected : .clear, in: RoundedRectangle(cornerRadius: 5.5, style: .continuous))
        }.buttonStyle(.plain)
    }

    private func exportSummary(_ visible: [InstanceLogEntry]) -> String {
        let header = "[\(item.name) v\(item.version)] 日志总计 \(InstanceDiskUsage.formatBytes(report.totalBytes)) · 错误 \(report.errorCount) · 警告 \(report.warningCount)"
        let lines = visible.prefix(30).map { "[\($0.level.label)][\($0.source)] \($0.timestamp) \($0.message)" }
        return ([header] + lines).joined(separator: "\n")
    }
}
