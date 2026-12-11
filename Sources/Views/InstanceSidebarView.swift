import SwiftUI

struct InstanceSidebarView: View {
    @ObservedObject var store: InstanceStore
    let palette: TahoePalette
    let appVersion: String
    @Binding var selection: SidebarDestination
    let onUpgradeAll: () -> Void
    let onOpenSettings: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var activeTaskCount: Int { store.instances.filter { $0.running && store.activity(for: $0).state.isActiveTask }.count }
    private var unauthenticatedCount: Int { store.instances.filter { !store.account(for: $0).isLoggedIn }.count }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Text("v\(appVersion)")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced)).monospacedDigit().foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 7).frame(height: 20).background(Capsule(style: .continuous).fill(palette.pillBackground))
            }
            .padding(.horizontal, 12).frame(height: 38)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        sectionHeader("实例概览")
                        sidebarItem(.all, label: "全部实例", symbol: "square.grid.2x2", dotColor: nil, count: store.instances.count)
                        sidebarItem(.running, label: "运行中", symbol: "play.circle", dotColor: nil, count: store.runningCount)
                        sidebarItem(.activeTasks, label: "执行任务", symbol: "waveform.path.ecg", dotColor: nil, count: activeTaskCount)
                        sidebarItem(.unauthenticated, label: "未登录", symbol: "person.crop.circle.badge.exclamationmark", dotColor: nil, count: unauthenticatedCount)
                        sidebarItem(.upgradable, label: "可升级", symbol: "arrow.up.circle", dotColor: nil, count: store.pendingUpgrades.count)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            sectionHeader("Google 账号")
                            Spacer()
                            Text("\(store.accountGroups.count) 个").font(.system(size: 10.5)).monospacedDigit().foregroundStyle(palette.tertiaryText).padding(.trailing, 8)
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
                .padding(.horizontal, 8).padding(.vertical, 4)
            }

            HairlineDivider(color: palette.hairline)

            VStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        HStack(spacing: 6) {
                            Circle().fill(store.canUpgrade ? palette.sysGreen : palette.sysOrange).frame(width: 7, height: 7)
                            Text("官方 v\(store.sourceVersion)").font(.system(size: 11.5, weight: .semibold)).monospacedDigit().foregroundStyle(palette.primaryText)
                        }
                        Spacer()
                        Text(store.canUpgrade ? "已兼容" : store.compatibility).font(.system(size: 11)).foregroundStyle(palette.secondaryText)
                    }
                    if !store.pendingUpgrades.isEmpty && store.canUpgrade {
                        Button(action: onUpgradeAll) { Text("升级全部 (\(store.pendingUpgrades.count))").frame(maxWidth: .infinity) }
                            .buttonStyle(AppleButtonStyle(palette: palette, tone: .primary, compact: true)).disabled(store.busy)
                    }
                }
                .padding(10).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.pillBackground))

                HStack(spacing: 6) {
                    Button { withAnimation(.easeInOut(duration: 0.18)) { store.appTheme = palette.isDark ? .light : .dark } } label: {
                        HStack(spacing: 5) {
                            Image(systemName: palette.isDark ? "sun.max" : "moon.stars").font(.system(size: 11.5))
                            Text(palette.isDark ? "浅色" : "深色玻璃")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true))

                    Button(action: onOpenSettings) { Image(systemName: "gearshape").font(.system(size: 12)) }
                        .buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary, compact: true)).help("设置 (⌘,)")
                }
                .liquidGlassGroup(spacing: 6)
            }
            .padding(10)
        }
        .frame(width: 232)
        .background {
            if !reduceTransparency {
                VisualEffectBacking(material: .sidebar, blendingMode: .behindWindow).overlay(palette.sidebarGlassTint)
            } else {
                palette.groupBackground
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(palette.glassBorder, lineWidth: 0.75))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: palette.cardShadow.opacity(1.5), radius: 8, y: 2)
        .padding(.leading, 10).padding(.vertical, 10)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(palette.tertiaryText).padding(.horizontal, 8).padding(.bottom, 2)
    }

    private func sidebarItem(_ dest: SidebarDestination, label: String, symbol: String?, dotColor: Color?, count: Int) -> some View {
        let selected = selection == dest
        let isAccountMail = symbol == nil && dest != .unauthenticatedAccounts
        return Button { selection = dest } label: {
            HStack(spacing: 8) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 12.5, weight: .medium)).foregroundStyle(selected ? .white : palette.sysBlue).frame(width: 16)
                } else if let dotColor {
                    Circle().fill(selected ? .white : dotColor).frame(width: 6, height: 6)
                }
                Text(label).font(.system(size: symbol == nil ? 11.5 : 12.5, weight: selected ? .semibold : .medium, design: isAccountMail ? .monospaced : .default))
                    .foregroundStyle(selected ? .white : palette.primaryText).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                Text("\(count)").font(.system(size: 11, weight: .medium)).monospacedDigit()
                    .foregroundStyle(selected ? Color.white.opacity(0.92) : palette.tertiaryText)
            }
            .padding(.horizontal, 9).frame(height: symbol == nil ? 28 : 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? palette.sysBlue : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
