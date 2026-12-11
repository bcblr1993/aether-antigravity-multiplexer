import SwiftUI

private struct SheetScaffold<HeaderBadge: View, BodyContent: View, FooterContent: View>: View {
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
                    Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(palette.primaryText)
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(palette.secondaryText)
                }
                Spacer()
            }
            .padding(18)
            HairlineDivider(color: palette.hairline)
            bodyContent().padding(18)
            HairlineDivider(color: palette.hairline)
            HStack(spacing: 10) { Spacer(); footerContent() }
                .padding(.horizontal, 18).padding(.vertical, 12).background(palette.listBackground)
        }
        .frame(width: width).background(palette.inspectorBackground)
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

    var body: some View {
        SheetScaffold(palette: palette, title: "创建 Antigravity \(ordinal)", subtitle: "从本机官方 Antigravity.app 克隆并隔离账号、凭据与回调协议。", width: 470) {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.sysBlueSoft).frame(width: 44, height: 44)
                .overlay(Text(String(format: "%02d", nextIndex)).font(.system(size: 16, weight: .bold, design: .monospaced)).monospacedDigit().foregroundStyle(palette.sysBlue))
        } bodyContent: {
            VStack(alignment: .leading, spacing: 13) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("实例别名（可选）").font(.system(size: 12, weight: .medium)).foregroundStyle(palette.secondaryText)
                    TextField("例如：主力账号 / 备用工作区", text: $initialAlias).textFieldStyle(.roundedBorder)
                }
                GroupedInsetCard(palette: palette) {
                    detailRow("实例名称", "Antigravity \(ordinal)")
                    HairlineDivider(color: palette.hairline, horizontalInset: 12)
                    detailRow("独立数据目录", "~/.gemini-\(max(nextIndex - 1, 1))", monospaced: true)
                    HairlineDivider(color: palette.hairline, horizontalInset: 12)
                    detailRow("专属回调协议", "antigravity-\(nextIndex)://", monospaced: true)
                    HairlineDivider(color: palette.hairline, horizontalInset: 12)
                    detailRow("官方源版本", "v\(store.sourceVersion)", monospaced: true)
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
                    HStack(spacing: 6) { Image(systemName: "exclamationmark.triangle.fill"); Text("本机官方版本状态为「\(store.compatibility)」，暂不可克隆新实例。").font(.system(size: 11.5)) }.foregroundStyle(palette.sysOrange)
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
        }.padding(.horizontal, 12).padding(.vertical, 8.5)
    }
}

struct FastUpgradeSheet: View {
    @ObservedObject var store: InstanceStore
    let instances: [ManagedInstance]
    let palette: TahoePalette
    let onDismiss: () -> Void
    @State private var startedUpgrade = false

    private var relevantNotes: [SourceReleaseNotes] {
        SourceReleaseNotes.bundled.filter { note in
            note.version.compare(store.sourceVersion, options: .numeric) != .orderedDescending && instances.contains { $0.version.compare(note.version, options: .numeric) == .orderedAscending }
        }.sorted { $0.version.compare($1.version, options: .numeric) == .orderedDescending }
    }

    var body: some View {
        SheetScaffold(palette: palette, title: instances.count == 1 ? "升级实例至 v\(store.sourceVersion)" : "批量极速升级 (\(instances.count) 个副本)", subtitle: "直接以本机官方 v\(store.sourceVersion) 无损原子替换，保留独立账号与数据目录。", width: 550) {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.sysBlueSoft).frame(width: 44, height: 44)
                .overlay(Image(systemName: "arrow.up.circle.fill").font(.system(size: 20)).foregroundStyle(palette.sysBlue))
        } bodyContent: {
            if startedUpgrade || store.busy { progressSection } else { reviewSection }
        } footerContent: {
            if startedUpgrade || store.busy {
                Button(store.busy ? "升级进行中…" : "完成") { onDismiss() }.buttonStyle(AppleButtonStyle(palette: palette, tone: .primary)).disabled(store.busy)
            } else {
                Button("取消") { onDismiss() }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary)).keyboardShortcut(.cancelAction)
                Button("立即极速升级") { startedUpgrade = true; store.upgrade(instances) }.buttonStyle(AppleButtonStyle(palette: palette, tone: .primary)).disabled(store.busy || !store.canUpgrade)
            }
        }
    }

    private var reviewSection: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                GroupedInsetCard(palette: palette) {
                    ForEach(Array(instances.enumerated()), id: \.element.id) { idx, item in
                        if idx > 0 { HairlineDivider(color: palette.hairline, horizontalInset: 12) }
                        HStack {
                            Text(item.badgeLabel).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(palette.sysBlue).frame(width: 48, alignment: .leading)
                            Text(store.displayTitle(for: item)).font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.primaryText)
                            Spacer()
                            Text("v\(item.version) → v\(store.sourceVersion)").font(.system(size: 11.5, weight: .medium, design: .monospaced)).monospacedDigit().foregroundStyle(palette.sysOrange)
                        }.padding(.horizontal, 12).padding(.vertical, 8.5)
                    }
                }
                GroupedInsetCard(palette: palette) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "bolt.fill").font(.system(size: 13)).foregroundStyle(palette.sysOrange).padding(.top, 2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("极速免备份升级模式").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(palette.primaryText)
                            Text("跳过冗余备份直接原子替换应用主体并重新应用凭据隔离，保留全部 ~/.gemini-* 数据与 OAuth 登录文件。").font(.system(size: 11.5)).foregroundStyle(palette.secondaryText)
                        }
                    }.padding(12)
                }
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
                                    Text("v\(note.version)").font(.system(size: 11.5, weight: .semibold, design: .monospaced)).foregroundStyle(palette.sysBlue)
                                    ForEach(note.highlights, id: \.self) { line in
                                        HStack(alignment: .top, spacing: 6) {
                                            Text("•").foregroundStyle(palette.sysBlue)
                                            Text(line).font(.system(size: 11.5)).foregroundStyle(palette.primaryText).fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }
                            }
                        }
                    }.padding(12)
                }
            }
        }.frame(maxHeight: 310)
    }

    private var progressSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(store.busy ? (store.operationStage.isEmpty ? "正在执行极速升级…" : store.operationStage) : (store.error == nil ? "升级完成" : "升级失败"))
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(store.error == nil ? palette.primaryText : palette.sysRed)
                Spacer()
                if let progress = store.operationProgress {
                    Text("\(Int(progress * 100))%").font(.system(size: 12, weight: .semibold, design: .monospaced)).monospacedDigit().foregroundStyle(palette.sysBlue)
                }
            }
            if let progress = store.operationProgress { ProgressView(value: progress).progressViewStyle(.linear).tint(palette.sysBlue) }
            else if store.busy { ProgressView().progressViewStyle(.linear).tint(palette.sysBlue) }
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
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill((isDestroy ? palette.sysRed : palette.sysOrange).opacity(0.14)).frame(width: 44, height: 44)
                .overlay(Image(systemName: isDestroy ? "trash.fill" : "eraser.line.dashed.fill").font(.system(size: 18)).foregroundStyle(isDestroy ? palette.sysRed : palette.sysOrange))
        } bodyContent: {
            VStack(alignment: .leading, spacing: 12) {
                GroupedInsetCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 4) {
                        if isDestroy { Text(item.path.path); Text(item.profile); Text(item.userDataURL.path); Text(item.logsURL.path) } else { Text(item.profile) }
                    }.font(.system(size: 11, design: .monospaced)).foregroundStyle(palette.secondaryText).textSelection(.enabled).padding(12).frame(maxWidth: .infinity, alignment: .leading)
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

struct PreferencesSheet: View {
    @ObservedObject var store: InstanceStore
    let palette: TahoePalette
    @Binding var autoCheckUpdates: Bool
    let onCheckForUpdates: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("通用与外观设置").font(.system(size: 15, weight: .semibold)).foregroundStyle(palette.primaryText)
                Spacer()
                Button("完成") { dismiss() }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true)).keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 20).frame(height: 46)
            HairlineDivider(color: palette.hairline)
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("外观风格").font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.secondaryText)
                    HStack(spacing: 10) {
                        appearanceTile(.light, topColor: Color(hex: 0xF5F5F7), cardColor: .white)
                        appearanceTile(.dark, topColor: Color(hex: 0x141518), cardColor: Color(hex: 0x22242A))
                        appearanceTile(.system, split: true)
                    }
                }
                GroupedInsetCard(palette: palette) {
                    toggleRow("全局快捷键 (⌥1 ~ ⌥9)", subtitle: "快速唤起或折叠对应编号实例", isOn: $store.globalHotkeysEnabled)
                    HairlineDivider(color: palette.hairline, horizontalInset: 14)
                    toggleRow("后台任务完成通知", subtitle: "Agent 完成、挂起或等待确认时推送系统通知", isOn: $store.notificationsEnabled)
                    HairlineDivider(color: palette.hairline, horizontalInset: 14)
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Sparkle 自动检查更新").font(.system(size: 13, weight: .medium)).foregroundStyle(palette.primaryText)
                            Text("发现新版本适配时自动提醒").font(.system(size: 11.5)).foregroundStyle(palette.secondaryText)
                        }
                        Spacer()
                        Button("检查更新…") { dismiss(); onCheckForUpdates() }.buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))
                        Toggle("", isOn: $autoCheckUpdates).labelsHidden().toggleStyle(.switch).tint(palette.sysGreen)
                    }.padding(.horizontal, 14).padding(.vertical, 9)
                }
            }.padding(18)
        }.frame(width: 460).background(palette.inspectorBackground)
    }

    private func appearanceTile(_ theme: AppTheme, topColor: Color = .clear, cardColor: Color = .clear, split: Bool = false) -> some View {
        let selected = store.appTheme == theme
        return Button { withAnimation(.easeInOut(duration: 0.18)) { store.appTheme = theme } } label: {
            VStack(spacing: 6) {
                Group {
                    if split { HStack(spacing: 0) { Color(hex: 0xF5F5F7); Color(hex: 0x141518) } }
                    else { ZStack(alignment: .bottom) { topColor; RoundedRectangle(cornerRadius: 4, style: .continuous).fill(cardColor).frame(height: 16).padding(6) } }
                }
                .frame(height: 44).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(palette.hairline, lineWidth: 0.5))
                Text(theme.title).font(.system(size: 11.5, weight: selected ? .semibold : .medium)).foregroundStyle(palette.primaryText)
            }
            .padding(6).frame(maxWidth: .infinity).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.groupBackground))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(selected ? palette.sysBlue : palette.hairline, lineWidth: selected ? 1.8 : 0.5))
        }.buttonStyle(.plain)
    }

    private func toggleRow(_ title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(palette.primaryText)
                Text(subtitle).font(.system(size: 11.5)).foregroundStyle(palette.secondaryText)
            }
            Spacer()
            Toggle("", isOn: isOn).labelsHidden().toggleStyle(.switch).tint(palette.sysGreen)
        }.padding(.horizontal, 14).padding(.vertical, 9)
    }
}
