import SwiftUI

struct InstanceSidebarView: View {
    @ObservedObject var store: InstanceStore
    @ObservedObject var appearance: AppearanceStore
    let palette: TahoePalette
    let appVersion: String
    @Binding var selection: SidebarDestination
    let onUpgradeAll: () -> Void
    let onOpenSettings: () -> Void

    @Namespace private var sidebarNS
    @State private var showStudyPopover = false
    @State private var showDiagnosticPopover = false
    @State private var hoveredDestination: SidebarDestination?
    @State private var isBrandHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activeTaskCount: Int { store.instances.filter { $0.running && store.activity(for: $0).state.isActiveTask }.count }
    private var unauthenticatedCount: Int { store.instances.filter { !store.account(for: $0).isLoggedIn }.count }

    private var compatibilityColor: Color {
        switch store.sourceCompatibilityMode {
        case .verified: return palette.sysGreen
        case .dynamicReady: return palette.accentPrimary
        case .checking, .missingOriginal: return palette.sysOrange
        case .incompatible: return palette.sysRed
        }
    }

    private var statusSummary: String {
        if store.runningCount == 0 {
            return store.totalFleetDataBytes > 0 ? "全部待机 · \(store.totalFleetDataLabel)" : "全部待机"
        }
        let memSuffix = store.totalRunningRssBytes > 0 ? " · \(store.totalRunningMemoryLabel)" : ""
        if activeTaskCount > 0 { return "\(store.runningCount) 运行 · \(activeTaskCount) 任务\(memSuffix)" }
        return "\(store.runningCount) 运行中\(memSuffix)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brandHeader

            AetherInstrumentHairline(color: palette.hairline, horizontalInset: AetherVisual.s3)
                .padding(.bottom, AetherVisual.s1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: AetherVisual.sMicro) {
                        sectionHeader("实例概览")
                        sidebarItem(.all, label: "全部实例", symbol: "square.grid.2x2", dotColor: nil, count: store.instances.count)
                        sidebarItem(.running, label: "运行中", symbol: "play.circle", dotColor: nil, count: store.runningCount)
                        sidebarItem(.activeTasks, label: "执行任务", symbol: "waveform.path.ecg", dotColor: nil, count: activeTaskCount)
                        sidebarItem(.unauthenticated, label: "未登录", symbol: "person.crop.circle.badge.exclamationmark", dotColor: nil, count: unauthenticatedCount)
                        sidebarItem(.upgradable, label: "可升级", symbol: "arrow.up.circle", dotColor: nil, count: store.pendingUpgrades.count)
                    }
                    VStack(alignment: .leading, spacing: AetherVisual.sMicro) {
                        HStack {
                            sectionHeader("Google 账号")
                            Spacer()
                            Text("\(store.accountGroups.count) 个").font(.system(size: 10.5)).monospacedDigit()
                                .foregroundStyle(palette.tertiaryText).padding(.trailing, 8)
                        }
                        ForEach(store.accountGroups, id: \.email) { group in
                            let label = store.maskAccountEmails ? AccountDetector.maskEmail(group.email) : group.email
                            sidebarItem(.account(group.email.lowercased()), label: label, symbol: nil, dotColor: palette.sysGreen, count: group.count)
                        }
                        if unauthenticatedCount > 0 {
                            sidebarItem(.unauthenticatedAccounts, label: "待登录授权", symbol: nil, dotColor: palette.sysOrange, count: unauthenticatedCount)
                        }
                    }
                }
                .padding(.horizontal, AetherVisual.s2).padding(.vertical, AetherVisual.s1)
            }

            AetherInstrumentHairline(color: palette.hairline, horizontalInset: AetherVisual.s3)

            mainInstanceStrip
                .padding(.horizontal, AetherVisual.s2)
                .padding(.vertical, AetherVisual.s2)

            AetherInstrumentHairline(color: palette.hairline, horizontalInset: AetherVisual.s3)

            footerControls
                .padding(.horizontal, AetherVisual.s2)
                .padding(.vertical, AetherVisual.s2)
        }
        .frame(width: 236)
        .background(palette.sidebarGlassTint)
        .overlay(alignment: .trailing) {
            Rectangle().fill(palette.hairline).frame(width: 0.5)
        }
    }

    private var brandHeader: some View {
        Button {
            withAnimation(AetherVisual.anim(AetherVisual.quickFade, reduceMotion: reduceMotion, style: appearance.animationStyle)) {
                selection = .all
            }
        } label: {
            HStack(spacing: AetherVisual.sRow) {
                AetherBrandTile(size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Aether")
                        .font(.system(size: 14, weight: .bold))
                        .tracking(-0.3)
                        .foregroundStyle(palette.primaryText)
                    HStack(spacing: 4) {
                        AetherStatusBeacon(
                            color: activeTaskCount > 0 ? palette.accentPrimary : (store.runningCount > 0 ? palette.sysGreen : palette.tertiaryText),
                            isConnected: store.runningCount > 0 && activeTaskCount == 0,
                            isWorking: activeTaskCount > 0,
                            size: 6,
                            animationStyle: appearance.animationStyle
                        )
                        Text(statusSummary)
                            .font(.system(size: 11, weight: .medium)).monospacedDigit()
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1).minimumScaleFactor(0.85)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, AetherVisual.s3)
            .padding(.vertical, AetherVisual.s2)
            .background(
                isBrandHovered ? palette.interactiveRowHoverFill : Color.clear,
                in: RoundedRectangle(cornerRadius: AetherVisual.cardRadius, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(AetherPressableButtonStyle())
        .help("运行实例常驻内存总计 \(store.totalRunningMemoryLabel) · 全实例数据与缓存总计 \(store.totalFleetDataLabel)")
        .onHover { isBrandHovered = $0 }
        .padding(.horizontal, AetherVisual.s1)
        .padding(.top, AetherVisual.s2)
        .padding(.bottom, AetherVisual.s1)
    }

    private var mainInstanceStrip: some View {
        let isChecking = store.sourceCompatibilityMode == .checking
        let isIncompatible: Bool = { if case .incompatible = store.sourceCompatibilityMode { return true }; return false }()
        return VStack(alignment: .leading, spacing: AetherVisual.s2) {
            HStack(spacing: 6) {
                if isChecking {
                    AetherMiniSpinner(size: 11, tint: compatibilityColor)
                } else {
                    AetherStatusBeacon(
                        color: compatibilityColor,
                        isConnected: store.canUpgrade,
                        isWorking: false,
                        isFailed: isIncompatible,
                        size: 6.5,
                        animationStyle: appearance.animationStyle
                    )
                }
                Text("主实例 v\(store.sourceVersion)")
                    .font(.system(size: 11.5, weight: .medium)).monospacedDigit()
                    .foregroundStyle(palette.primaryText).lineLimit(1)
                Spacer(minLength: 2)
                Text(store.sourceCompatibilityMode.shortBadge)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(compatibilityColor)
                    .padding(.horizontal, 6).frame(height: 18)
                    .background(palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.badgeRadius, style: .continuous))
                if isIncompatible {
                    Button { showDiagnosticPopover = true } label: {
                        Text("诊断").font(.system(size: 10, weight: .semibold)).foregroundStyle(palette.sysRed)
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showDiagnosticPopover, arrowEdge: .top) {
                        diagnosticPopoverContent
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)

            if !store.pendingUpgrades.isEmpty && store.canUpgrade {
                Button(action: onUpgradeAll) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up.circle").font(.system(size: 11.5, weight: .semibold))
                        Text("一键升级全部 (\(store.pendingUpgrades.count))")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(AppleButtonStyle(palette: palette, tone: .primary, compact: true))
                .disabled(store.busy)
            }
        }
        .help(store.sourceCompatibilityDetail.isEmpty ? store.sourceCompatibilityMode.statusLabel : "\(store.sourceCompatibilityMode.statusLabel)：\(store.sourceCompatibilityDetail)")
    }

    private var diagnosticPopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SheetSymbol(name: "stethoscope", color: palette.symbolTint, size: 28)
                Text("主实例适配诊断").font(.system(size: 13, weight: .semibold)).foregroundStyle(palette.primaryText)
                Spacer()
                Button("重新检测") { store.recheckSourceCompatibility() }
                    .buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
            }
            Text(store.sourceCompatibilityDetail.isEmpty ? store.sourceCompatibilityMode.statusLabel : store.sourceCompatibilityDetail)
                .font(.system(size: 11.5)).foregroundStyle(palette.secondaryText)
            ScrollView {
                Text(store.lastProbeDiagnosticJSON.isEmpty ? "暂无诊断数据" : store.lastProbeDiagnosticJSON)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(palette.primaryText)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .frame(height: 150)
            .background(palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.cardRadius, style: .continuous))
            HStack {
                Spacer()
                AetherCopyButton(title: "复制诊断 JSON", copiedTitle: "已复制", palette: palette) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(store.lastProbeDiagnosticJSON, forType: .string)
                }
            }
        }
        .padding(14)
        .frame(width: 340)
        .background(palette.popoverFill).tint(palette.accentPrimary)
        .preferredColorScheme(appearance.appTheme.colorScheme)
    }

    private var footerControls: some View {
        VStack(spacing: AetherVisual.s1) {
            Button { showStudyPopover.toggle() } label: {
                HStack(spacing: 8) {
                    HStack(spacing: 0) {
                        ForEach(Array(appearance.colorStudy.tierList.enumerated()), id: \.offset) { _, rgb in
                            Rectangle().fill(rgb.color())
                        }
                    }
                    .frame(width: 28, height: 12)
                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Color.black.opacity(0.16), lineWidth: 0.5))

                    Text(appearance.colorStudy.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9.5)).foregroundStyle(palette.tertiaryText)
                }
                .padding(.horizontal, 8).frame(height: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(AetherInteractiveRowButtonStyle(palette: palette, isActive: showStudyPopover, cornerRadius: AetherVisual.controlRadius))
            .popover(isPresented: $showStudyPopover, arrowEdge: .top) {
                colorStudyPopover.preferredColorScheme(appearance.appTheme.colorScheme)
            }

            HStack {
                Button(action: onOpenSettings) {
                    HStack(spacing: 7) {
                        AetherSidebarSymbol(symbol: "gearshape", isSelected: false, palette: palette, size: 14)
                        Text("设置").font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.primaryText)
                    }
                    .padding(.horizontal, 8).frame(height: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(AetherInteractiveRowButtonStyle(palette: palette, cornerRadius: AetherVisual.controlRadius))
                .help("设置 (⌘,)")

                Spacer()

                Text("v\(appVersion)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced)).monospacedDigit()
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 7).frame(height: 22)
                    .background(palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous))
            }
        }
    }

    private var colorStudyPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SheetSymbol(name: "paintpalette", color: palette.symbolTint, size: 28)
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
            }

            AetherColorStudyPreviewCard(
                style: appearance.colorStudy,
                position: appearance.colorStudyPosition,
                isMotionEnabled: appearance.livingMotionEnabled,
                height: 92,
                onScrubPosition: { appearance.colorStudyPosition = $0 }
            )

            // Appearance 3-way selector
            HStack(spacing: 2) {
                ForEach(AppTheme.allCases) { mode in
                    let selected = appearance.appTheme == mode
                    Button {
                        withAnimation(AetherVisual.anim(AetherVisual.quickFade, reduceMotion: reduceMotion, style: appearance.animationStyle)) {
                            appearance.appTheme = mode
                        }
                    } label: {
                        Text(mode.title)
                            .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? palette.primaryText : palette.secondaryText)
                            .frame(maxWidth: .infinity).frame(height: 24)
                            .background(selected ? palette.instrumentChipSelected : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(selected ? palette.instrumentChipSelectedStroke : .clear, lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous))

            // Classic default row
            Button {
                withAnimation(AetherVisual.anim(AetherVisual.gentleSpring, reduceMotion: reduceMotion, style: appearance.animationStyle)) {
                    appearance.colorStudy = .classic
                }
            } label: {
                HStack(spacing: 8) {
                    HStack(spacing: 0) {
                        ForEach(Array(AppColorStudy.classic.tierList.enumerated()), id: \.offset) { _, rgb in
                            Rectangle().fill(rgb.color())
                        }
                    }
                    .frame(width: 34, height: 14).clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Color.black.opacity(0.14), lineWidth: 0.5))
                    Text(AppColorStudy.classic.title).font(.system(size: 12, weight: appearance.colorStudy == .classic ? .semibold : .medium)).foregroundStyle(palette.primaryText)
                    Spacer()
                    if appearance.colorStudy == .classic {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(palette.instrumentInkPrimary)
                    }
                }
                .padding(.horizontal, 8).frame(height: 28)
            }
            .buttonStyle(AetherInteractiveRowButtonStyle(palette: palette, isActive: appearance.colorStudy == .classic, cornerRadius: AetherVisual.controlRadius))

            // 5×2 Color Study swatch grid
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                ForEach(AppColorStudy.spectrumStudies) { study in
                    let selected = appearance.colorStudy == study
                    Button {
                        withAnimation(AetherVisual.anim(AetherVisual.gentleSpring, reduceMotion: reduceMotion, style: appearance.animationStyle)) {
                            appearance.colorStudy = study
                        }
                    } label: {
                        VStack(spacing: 4) {
                            HStack(spacing: 0) {
                                ForEach(Array(study.tierList.enumerated()), id: \.offset) { _, rgb in
                                    Rectangle().fill(rgb.color())
                                }
                            }
                            .frame(height: 16).clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 3.5, style: .continuous).strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5))
                            Text(study.studyNumber).font(.system(size: 9.5, weight: selected ? .bold : .medium, design: .monospaced)).monospacedDigit()
                                .foregroundStyle(selected ? palette.primaryText : palette.tertiaryText)
                        }
                        .padding(4)
                        .background(selected ? palette.instrumentChipSelected : palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(selected ? palette.instrumentInkPrimary : palette.hairline, lineWidth: selected ? 1.2 : 0.5))
                    }
                    .buttonStyle(.plain)
                    .help("\(study.title) — \(study.subtitle)")
                }
            }

            if appearance.colorStudy.isSpectrumTheme {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("色阶位置").font(.system(size: 11, weight: .medium)).foregroundStyle(palette.secondaryText)
                        Spacer()
                        Text("\(Int((appearance.colorStudyPosition * 100).rounded()))%").font(.system(size: 11, weight: .medium, design: .monospaced)).monospacedDigit().foregroundStyle(palette.primaryText)
                    }
                    AetherLensSlider(value: $appearance.colorStudyPosition, in: 0...1, palette: palette, step: 0.01)
                }
            }
        }
        .padding(14)
        .frame(width: 318)
        .background(palette.popoverFill).tint(palette.accentPrimary)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(palette.tertiaryText).padding(.horizontal, 8).padding(.bottom, 2)
    }

    private func sidebarItem(_ dest: SidebarDestination, label: String, symbol: String?, dotColor: Color?, count: Int) -> some View {
        let selected = selection == dest
        let hovered = hoveredDestination == dest && !selected
        let isAccountMail = symbol == nil && dest != .unauthenticatedAccounts
        return Button {
            withAnimation(AetherVisual.anim(AetherVisual.gentleSpring, reduceMotion: reduceMotion, style: appearance.animationStyle)) {
                selection = dest
            }
        } label: {
            HStack(spacing: AetherVisual.s2) {
                if let symbol {
                    AetherSidebarSymbol(symbol: symbol, isSelected: selected || hovered, palette: palette)
                } else if let dotColor {
                    Circle().fill(dotColor).frame(width: 6, height: 6).frame(width: 16)
                }
                Text(label)
                    .font(.system(size: symbol == nil ? 11.5 : 12.5, weight: selected ? .semibold : .medium, design: isAccountMail ? .monospaced : .default))
                    .foregroundStyle((selected || hovered) ? palette.primaryText : palette.secondaryText)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                Text("\(count)").font(.system(size: 11, weight: .medium)).monospacedDigit()
                    .foregroundStyle(selected ? palette.primaryText.opacity(0.82) : palette.tertiaryText)
            }
            .padding(.horizontal, AetherVisual.sRow).frame(height: symbol == nil ? 28 : 30)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: AetherVisual.sidebarSelectionRadius, style: .continuous)
                        .fill(palette.instrumentChipSelected)
                        .overlay(RoundedRectangle(cornerRadius: AetherVisual.sidebarSelectionRadius, style: .continuous).strokeBorder(palette.instrumentChipSelectedStroke, lineWidth: 0.5))
                        .matchedGeometryEffect(id: "sidebarSelection", in: sidebarNS)
                } else if hovered {
                    RoundedRectangle(cornerRadius: AetherVisual.sidebarSelectionRadius, style: .continuous)
                        .fill(palette.interactiveRowHoverFill)
                        .overlay(RoundedRectangle(cornerRadius: AetherVisual.sidebarSelectionRadius, style: .continuous).strokeBorder(palette.interactiveRowHoverStroke, lineWidth: 0.5))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(AetherPressableButtonStyle())
        .onHover { isOver in
            if isOver { hoveredDestination = dest } else if hoveredDestination == dest { hoveredDestination = nil }
        }
    }
}
