import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255.0, green: Double((hex >> 8) & 0xFF) / 255.0, blue: Double(hex & 0xFF) / 255.0, opacity: alpha)
    }
}

struct TahoePalette {
    let isDark: Bool
    let windowBackground, sidebarGlassTint, toolbarGlassTint, listBackground, inspectorBackground: Color
    let groupBackground, groupHoverBackground, pillBackground, pillHoverBackground, inputBackground: Color
    let hairline, windowBorder, glassBorder, primaryText, secondaryText, tertiaryText: Color
    let sysBlue, sysBlueSoft, sysGreen, sysOrange, sysRed, squircleBackground, squircleBorder, cardShadow: Color

    static func resolve(theme: AppTheme, systemScheme: ColorScheme) -> TahoePalette {
        switch theme {
        case .dark: return .tahoeDark
        case .light: return .tahoeLight
        case .system: return systemScheme == .dark ? .tahoeDark : .tahoeLight
        }
    }

    static let tahoeLight = TahoePalette(
        isDark: false, windowBackground: Color(hex: 0xF5F5F7), sidebarGlassTint: Color.white.opacity(0.68),
        toolbarGlassTint: Color(hex: 0xF5F5F7, alpha: 0.78), listBackground: Color.white.opacity(0.54), inspectorBackground: Color(hex: 0xF5F5F7),
        groupBackground: Color(hex: 0xFFFFFF), groupHoverBackground: Color(hex: 0xFAFAFC), pillBackground: Color.black.opacity(0.05),
        pillHoverBackground: Color.black.opacity(0.09), inputBackground: Color.black.opacity(0.045), hairline: Color(hex: 0x3C3C43, alpha: 0.13),
        windowBorder: Color.black.opacity(0.11), glassBorder: Color.white.opacity(0.85), primaryText: Color(hex: 0x1D1D1F),
        secondaryText: Color(hex: 0x6E6E73), tertiaryText: Color(hex: 0x8E8E93), sysBlue: Color(hex: 0x007AFF),
        sysBlueSoft: Color(hex: 0x007AFF, alpha: 0.12), sysGreen: Color(hex: 0x34C759), sysOrange: Color(hex: 0xFF9500), sysRed: Color(hex: 0xFF3B30),
        squircleBackground: Color(hex: 0xFFFFFF), squircleBorder: Color.black.opacity(0.09), cardShadow: Color.black.opacity(0.04)
    )

    static let tahoeDark = TahoePalette(
        isDark: true, windowBackground: Color(hex: 0x141518), sidebarGlassTint: Color(hex: 0x22242A, alpha: 0.66),
        toolbarGlassTint: Color(hex: 0x1A1C20, alpha: 0.78), listBackground: Color.white.opacity(0.025), inspectorBackground: Color(hex: 0x141518),
        groupBackground: Color(hex: 0x1E2025), groupHoverBackground: Color(hex: 0x25272D), pillBackground: Color.white.opacity(0.08),
        pillHoverBackground: Color.white.opacity(0.13), inputBackground: Color.white.opacity(0.07), hairline: Color.white.opacity(0.09),
        windowBorder: Color.white.opacity(0.12), glassBorder: Color.white.opacity(0.15), primaryText: Color(hex: 0xF5F5F7),
        secondaryText: Color(hex: 0xA1A1A6), tertiaryText: Color(hex: 0x6E6E73), sysBlue: Color(hex: 0x0A84FF),
        sysBlueSoft: Color(hex: 0x0A84FF, alpha: 0.18), sysGreen: Color(hex: 0x30D158), sysOrange: Color(hex: 0xFF9F0A), sysRed: Color(hex: 0xFF453A),
        squircleBackground: Color(hex: 0x2A2D34), squircleBorder: Color.white.opacity(0.12), cardShadow: Color.black.opacity(0.28)
    )

    func statusColor(running: Bool, state: TaskRunState) -> Color {
        guard running else { return tertiaryText }
        switch state {
        case .stopped: return tertiaryText
        case .idle: return sysGreen
        case .runningTask: return sysBlue
        case .stalled, .needsAttention: return sysOrange
        case .error: return sysRed
        }
    }
}

struct VisualEffectBacking: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material; view.blendingMode = blendingMode; view.state = .active
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material; nsView.blendingMode = blendingMode; nsView.state = .active
    }
}

struct HairlineDivider: View {
    let color: Color
    var horizontalInset: CGFloat = 0
    var body: some View { Rectangle().fill(color).frame(height: 0.5).padding(.horizontal, horizontalInset) }
}

struct GroupedInsetCard<Content: View>: View {
    let palette: TahoePalette
    var cornerRadius: CGFloat = 12
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .background(palette.groupBackground)
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(palette.hairline, lineWidth: 0.5))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .shadow(color: palette.cardShadow, radius: 2, y: 1)
    }
}

struct SquircleInstanceIcon: View {
    let item: ManagedInstance
    let statusColor, cutoutBackground: Color
    let palette: TahoePalette
    var size: CGFloat = 36

    private var badge: String { item.isOriginal ? "01" : String(format: "%02d", item.index) }
    private var radius: CGFloat { max(8, size * 0.26) }
    private var dotSize: CGFloat { size >= 48 ? 13 : 9.5 }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(palette.squircleBackground).frame(width: size, height: size)
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(palette.squircleBorder, lineWidth: 0.5))
                .overlay(
                    Text(badge).font(.system(size: size >= 48 ? 19 : 12.5, weight: .bold, design: .monospaced)).monospacedDigit()
                        .foregroundStyle(item.isOriginal ? palette.sysBlue : palette.primaryText)
                )
                .shadow(color: palette.cardShadow, radius: 2, y: 1)
            Circle().fill(statusColor).frame(width: dotSize, height: dotSize)
                .overlay(Circle().strokeBorder(cutoutBackground, lineWidth: size >= 48 ? 2.5 : 2))
                .offset(x: size >= 48 ? 3 : 2, y: size >= 48 ? 3 : 2)
        }
    }
}

enum LiquidGlassVariant { case regular, clear }

private struct LiquidGlassChromeModifier: ViewModifier {
    let variant: LiquidGlassVariant
    let cornerRadius: CGFloat?
    let tint: Color?
    let solidFallback, borderFallback: Color
    let interactive: Bool

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let stroke = contrast == .increased ? borderFallback.opacity(1.6) : borderFallback
        if reduceTransparency {
            shapeView(content, fill: solidFallback, stroke: stroke)
        } else if #available(macOS 26.0, *) {
            nativeGlass(content, highContrastStroke: contrast == .increased ? borderFallback : nil)
        } else {
            materialFallback(content, stroke: stroke)
        }
    }

    @ViewBuilder private func shapeView(_ content: Content, fill: Color, stroke: Color) -> some View {
        if let cornerRadius {
            let s = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content.background(s.fill(fill)).overlay(s.strokeBorder(stroke, lineWidth: 0.5)).clipShape(s)
        } else {
            let s = Capsule(style: .continuous)
            content.background(s.fill(fill)).overlay(s.strokeBorder(stroke, lineWidth: 0.5)).clipShape(s)
        }
    }

    @available(macOS 26.0, *) @ViewBuilder
    private func nativeGlass(_ content: Content, highContrastStroke: Color?) -> some View {
        let g = { var base: Glass = variant == .clear ? .clear : .regular; if let tint { base = base.tint(tint) }; return interactive ? base.interactive(true) : base }()
        if let cornerRadius {
            let s = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content.glassEffect(g, in: s).overlay { if let highContrastStroke { s.strokeBorder(highContrastStroke, lineWidth: 0.5) } }
        } else {
            let s = Capsule(style: .continuous)
            content.glassEffect(g, in: s).overlay { if let highContrastStroke { s.strokeBorder(highContrastStroke, lineWidth: 0.5) } }
        }
    }

    @ViewBuilder private func materialFallback(_ content: Content, stroke: Color) -> some View {
        let m: Material = variant == .clear ? .ultraThinMaterial : .regularMaterial
        if let cornerRadius {
            let s = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content.background(m, in: s).overlay(s.strokeBorder(stroke, lineWidth: 0.5))
        } else {
            let s = Capsule(style: .continuous)
            content.background(m, in: s).overlay(s.strokeBorder(stroke, lineWidth: 0.5))
        }
    }
}

private struct LiquidGlassGroupModifier: ViewModifier {
    let spacing: CGFloat
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) { GlassEffectContainer(spacing: spacing) { content } } else { content }
    }
}

extension View {
    func liquidGlassChrome(variant: LiquidGlassVariant = .regular, cornerRadius: CGFloat? = nil, tint: Color? = nil, solidFallback: Color, borderFallback: Color, interactive: Bool = false) -> some View {
        modifier(LiquidGlassChromeModifier(variant: variant, cornerRadius: cornerRadius, tint: tint, solidFallback: solidFallback, borderFallback: borderFallback, interactive: interactive))
    }
    func liquidGlassGroup(spacing: CGFloat = 8) -> some View { modifier(LiquidGlassGroupModifier(spacing: spacing)) }
}

struct AppleButtonStyle: ButtonStyle {
    enum Tone { case primary, secondary, destructive, subtle }
    let palette: TahoePalette
    var tone: Tone = .secondary
    var compact: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let radius: CGFloat = compact ? 8 : 9
        let bg: Color = tone == .primary ? palette.sysBlue : (tone == .destructive ? palette.sysRed : (tone == .secondary ? palette.pillBackground : .clear))
        let fg: Color = (tone == .primary || tone == .destructive) ? .white : palette.primaryText
        configuration.label
            .font(.system(size: compact ? 11.5 : 12.5, weight: tone == .primary ? .semibold : .medium)).foregroundStyle(fg)
            .padding(.horizontal, compact ? 10 : 14).frame(height: compact ? 27 : 31)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(bg))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(tone == .secondary ? palette.hairline : .clear, lineWidth: 0.5))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .scaleEffect(reduceMotion ? 1.0 : (configuration.isPressed ? 0.98 : 1.0))
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
