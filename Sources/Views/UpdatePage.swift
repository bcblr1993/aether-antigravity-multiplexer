import SwiftUI

struct UpdatePage: View {
    @ObservedObject var driver: UpdateDriver
    @ObservedObject var appearance: AppearanceStore
    @Environment(\.colorScheme) private var scheme
    private var palette: TahoePalette { appearance.resolvePalette(systemScheme: scheme) }
    private var page: UpdateDriver.Page { driver.page }

    private var subtitle: String {
        var text = "当前版本 v\(driver.current)"
        if let version = page.version { text += "   →   v\(version)" }
        if page.size > 0 { text += "   ·   " + ByteCountFormatter.string(fromByteCount: Int64(clamping: page.size), countStyle: .file) }
        return text
    }

    var body: some View {
        SheetScaffold(palette: palette, title: page.title, subtitle: subtitle, width: 522) {
            SheetSymbol(name: page.symbol, color: page.failure ? palette.sysOrange : palette.symbolTint)
        } bodyContent: {
            GroupedInsetCard(palette: palette) {
                if page.version != nil {
                    ReleaseNotesView(text: driver.notes, palette: palette)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(page.message).font(.system(size: 13)).foregroundStyle(palette.primaryText)
                            .lineSpacing(3).lineLimit(6).textSelection(.enabled).help(page.message)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if page.busy {
                            HStack {
                                if let progress = driver.progress {
                                    AgentActivityBar(palette: palette, animationStyle: appearance.animationStyle, progress: progress, active: true, height: 5)
                                    Text(progress, format: .percent.precision(.fractionLength(0)))
                                        .font(.caption.monospacedDigit()).foregroundStyle(palette.secondaryText)
                                } else { AetherMiniSpinner(size: 15, tint: palette.accentPrimary) }
                            }
                        }
                    }.padding(16)
                }
            }
        } footerContent: {
            if page.cancel == nil && page.action == nil {
                Label("请等待安装完成", systemImage: "clock").font(.caption).foregroundStyle(palette.secondaryText)
            }
            if driver.canSkip {
                Button("跳过此版本", action: driver.skipVersion).buttonStyle(.plain)
                    .font(.system(size: 12)).foregroundStyle(palette.secondaryText)
                Spacer()
            }
            if let label = page.cancel {
                Button(label, action: driver.dismiss).buttonStyle(AppleButtonStyle(palette: palette, tone: .secondary))
                    .keyboardShortcut(.cancelAction)
            }
            if let label = page.action {
                Button(label, action: driver.confirm).buttonStyle(AppleButtonStyle(palette: palette, tone: .primary))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(appearance.appTheme.colorScheme)
    }
}

struct ReleaseNotesView: View {
    let text: String
    let palette: TahoePalette

    static func lines(_ text: String) -> [String] {
        var result: [String] = []
        var foundVersion = false
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## v"), line.dropFirst(4).first?.isNumber == true {
                if foundVersion || !result.isEmpty { break }
                foundVersion = true
            } else if !line.isEmpty { result.append(line) }
        }
        return result.isEmpty ? ["此版本暂未提供更新说明。"] : result
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(Self.lines(text).enumerated()), id: \.offset) { index, line in
                    if line.hasPrefix("#") {
                        Text(String(line.drop(while: { $0 == "#" || $0 == " " })))
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(palette.primaryText)
                            .padding(.top, index == 0 ? 0 : 6).accessibilityAddTraits(.isHeader)
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Image(systemName: "circle.fill").font(.system(size: 6)).baselineOffset(3)
                                .foregroundStyle(palette.symbolTint).accessibilityHidden(true)
                            let value = line.hasPrefix("- ") || line.hasPrefix("* ") ? String(line.dropFirst(2)) : line
                            Text((try? AttributedString(markdown: value, options: .init(interpretedSyntax: .inlineOnly))) ?? AttributedString(value))
                                .font(.system(size: 13)).foregroundStyle(palette.primaryText)
                                .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(18).textSelection(.enabled)
        }.frame(height: 264)
    }
}
