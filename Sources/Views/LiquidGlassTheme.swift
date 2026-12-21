import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255.0, green: Double((hex >> 8) & 0xFF) / 255.0, blue: Double(hex & 0xFF) / 255.0, opacity: alpha)
    }
}

/// AetherRoute v4.0 ("Quiet Luxury · Fanito Monochrome Instrument") spacing, radii, and motion tokens.
enum AetherVisual {
    static let portalLight = Color(red: 0.298, green: 0.659, blue: 1.0)
    static let portalMid = Color(red: 0.039, green: 0.431, blue: 0.980)
    static let portalDark = Color(red: 0.035, green: 0.259, blue: 0.659)

    // 4-point spacing grid
    static let sMicro: CGFloat = 2
    static let s1: CGFloat = 4
    static let sCompact: CGFloat = 6
    static let s2: CGFloat = 8
    static let sRow: CGFloat = 10
    static let s3: CGFloat = 12
    static let s4: CGFloat = 16
    static let s5: CGFloat = 20
    static let s6: CGFloat = 24

    // Concentric radii (Fanito 7pt frosted chip -> 18pt top-level panel)
    static let badgeRadius: CGFloat = 4
    static let controlRadius: CGFloat = 7
    static let sidebarSelectionRadius: CGFloat = 7
    static let heroPillRadius: CGFloat = 7
    static let cardRadius: CGFloat = 10
    static let compactPanelRadius: CGFloat = 14
    static let sidebarRadius: CGFloat = 16
    static let panelRadius: CGFloat = 18

    // Control height tiers
    static let controlHeightInline: CGFloat = 26
    static let controlHeightCompact: CGFloat = 32
    static let controlHeightRegular: CGFloat = 40

    // Lens slider dimensions
    static let sliderTrackHeight: CGFloat = 6
    static let sliderThumbRestWidth: CGFloat = 22
    static let sliderThumbRestHeight: CGFloat = 18
    static let sliderThumbLensWidth: CGFloat = 36
    static let sliderThumbLensHeight: CGFloat = 26

    // Shared motion vocabulary (macOS 13+ compatible, finite transitions only)
    static let pressFeedback = Animation.easeOut(duration: 0.12)
    static let quickFade = Animation.easeOut(duration: 0.18)
    static let pageFade = Animation.easeOut(duration: 0.16)
    static let disclosure = Animation.spring(response: 0.30, dampingFraction: 0.88)
    static let gentleSpring = Animation.spring(response: 0.32, dampingFraction: 0.86)
    static let panelSpring = Animation.spring(response: 0.42, dampingFraction: 0.88)
    static let liquidPressSpring = Animation.spring(response: 0.28, dampingFraction: 0.60)
    static let liquidHoverSpringX = Animation.spring(response: 0.37, dampingFraction: 0.42)
    static let liquidHoverSpringY = Animation.spring(response: 0.52, dampingFraction: 0.34)
    static let liquidPinchSpring = Animation.spring(response: 0.32, dampingFraction: 0.72)
    static let confirmPulseSpring = Animation.spring(response: 0.30, dampingFraction: 0.52)

    static let brandGradient = LinearGradient(
        colors: [portalLight, portalMid, portalDark],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    static let medallionInnerRing = LinearGradient(
        stops: [
            .init(color: Color.white.opacity(0.56), location: 0.0),
            .init(color: Color.white.opacity(0.14), location: 0.45),
            .init(color: Color.white.opacity(0.04), location: 1.0),
        ],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    static let medallionOpticalSheen = RadialGradient(
        stops: [
            .init(color: Color.white.opacity(0.34), location: 0.0),
            .init(color: Color.white.opacity(0.09), location: 0.42),
            .init(color: Color.clear, location: 0.78),
        ],
        center: UnitPoint(x: 0.30, y: 0.22),
        startRadius: 1, endRadius: 34
    )

    static let medallionDepthShade = LinearGradient(
        stops: [
            .init(color: Color.clear, location: 0.35),
            .init(color: Color.black.opacity(0.20), location: 1.0),
        ],
        startPoint: .top, endPoint: .bottom
    )

    static func medallionHaloGradient(for color: Color, radius: CGFloat = 34) -> RadialGradient {
        RadialGradient(
            stops: [
                .init(color: color.opacity(0.24), location: 0.0),
                .init(color: color.opacity(0.07), location: 0.56),
                .init(color: Color.clear, location: 1.0),
            ],
            center: .center, startRadius: 2, endRadius: radius
        )
    }

    static func anim(_ animation: Animation, reduceMotion: Bool, style: AnimationStyle = .vivid) -> Animation? {
        guard !reduceMotion && style != .reduced else { return nil }
        return style == .vivid ? animation : quickFade
    }

    static func accordionExpand(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.985, anchor: .top)).combined(with: .move(edge: .top)),
            removal: .opacity.combined(with: .scale(scale: 0.99, anchor: .top))
        )
    }

    static func toastArrive(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)).combined(with: .move(edge: .bottom)),
            removal: .opacity.combined(with: .move(edge: .bottom))
        )
    }
}

struct TahoePalette {
    let isDark: Bool
    let windowBackground, sidebarGlassTint, toolbarGlassTint, listBackground, inspectorBackground: Color
    let groupBackground, groupHoverBackground, pillBackground, pillHoverBackground, inputBackground: Color
    let hairline, windowBorder, glassBorder, primaryText, secondaryText, tertiaryText: Color
    let sysBlue, sysBlueSoft, sysGreen, sysOrange, sysRed, squircleBackground, squircleBorder, cardShadow: Color
    // AetherRoute v4.0 Fanito Monochrome Instrument tokens
    let instrumentInkPrimary, instrumentInkMid, instrumentInkDim: Color
    let instrumentChipTrack, instrumentChipSelected, instrumentChipSelectedStroke: Color
    let interactiveRowHoverFill, interactiveRowHoverStroke, interactiveRowPressedFill: Color
    let actionConfirmFill, actionConfirmStroke, actionConfirmText: Color
    let panelFill, panelHoverFill, popoverFill: Color
    let panelRimTop, panelRimBottom: Color
    let accentPrimary, accentSecondary, glowColor: Color
    let usesSpectrumTheme: Bool

    var panelRimGradient: LinearGradient {
        LinearGradient(colors: [panelRimTop, panelRimBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var accentGradient: LinearGradient {
        LinearGradient(colors: [accentPrimary, accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func resolve(
        theme: AppTheme,
        colorStudy: AetherColorStudySnapshot = .default,
        windowTransparency: Double = 0.35,
        systemScheme: ColorScheme
    ) -> TahoePalette {
        let isDark: Bool
        switch theme {
        case .light: isDark = false
        case .dark: isDark = true
        case .system: isDark = (systemScheme == .dark)
        }
        return build(sample: AetherColorStudySpectrum.sample(style: colorStudy.style, position: colorStudy.position, isDark: isDark),
                     transparency: windowTransparency)
    }

    static func build(sample: AetherColorStudySample, transparency: Double = 0.35) -> TahoePalette {
        let isDark = sample.isDark
        let t = min(max(transparency, 0.0), 1.0)
        let panelAlpha: Double = isDark ? (0.94 - 0.36 * t) : (0.96 - 0.22 * t)
        let panelHoverAlpha: Double = isDark ? min(1.0, panelAlpha + 0.12) : min(1.0, panelAlpha + 0.06)
        let accent = sample.prominentAccentRGB.color()
        let accentSoft = sample.prominentAccentRGB.color(opacity: isDark ? 0.22 : 0.13)
        let accentSec = (isDark ? sample.pulsePrimaryRGB : sample.t3).clampedMaxLuminance(0.28, toward: sample.t4).color()
        let usesSpectrum = sample.style.isSpectrumTheme

        let inkPrimary = isDark ? sample.primaryInkRGB.color(opacity: 0.96) : sample.primaryInkRGB.color(opacity: 0.94)
        let inkMid = isDark ? Color.white.opacity(0.56) : Color(hex: 0x16161A, alpha: 0.54)
        let inkDim = isDark ? Color.white.opacity(0.13) : Color(hex: 0x16161A, alpha: 0.11)
        let hairline = isDark ? Color.white.opacity(0.085) : Color.black.opacity(0.075)
        let chipTrack = isDark ? Color.white.opacity(0.055) : Color.black.opacity(0.052)
        let chipSelected = sample.chipSelectedRGB.color(opacity: sample.chipSelectedOpacity)
        let chipSelectedStroke = sample.chipStrokeRGB.color(opacity: sample.chipStrokeOpacity)
        let rimTop = usesSpectrum
            ? sample.t1.color(opacity: isDark ? 0.28 : 0.78)
            : (isDark ? Color.white.opacity(0.17) : Color.white.opacity(0.92))
        let rimBottom = usesSpectrum
            ? sample.t2.color(opacity: isDark ? 0.10 : 0.22)
            : (isDark ? Color.white.opacity(0.05) : Color.black.opacity(0.08))

        return TahoePalette(
            isDark: isDark,
            windowBackground: sample.stageRGB.color(),
            sidebarGlassTint: sample.stageRGB.color(opacity: isDark ? 0.52 : 0.62),
            toolbarGlassTint: Color.clear,
            listBackground: isDark ? Color.white.opacity(0.015) : Color.white.opacity(0.22),
            inspectorBackground: Color.clear,
            groupBackground: sample.panelSolidRGB.color(opacity: panelAlpha),
            groupHoverBackground: sample.panelHoverRGB.color(opacity: panelHoverAlpha),
            pillBackground: chipTrack,
            pillHoverBackground: isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.085),
            inputBackground: chipTrack,
            hairline: hairline,
            windowBorder: hairline,
            glassBorder: rimTop,
            primaryText: inkPrimary,
            secondaryText: isDark ? Color(hex: 0xA8A8B0) : Color(hex: 0x62626A),
            tertiaryText: isDark ? Color(hex: 0x74747C) : Color(hex: 0x8A8A92),
            sysBlue: accent,
            sysBlueSoft: accentSoft,
            sysGreen: isDark ? Color(hex: 0x30D158) : Color(hex: 0x34C759),
            sysOrange: isDark ? Color(hex: 0xFF9F0A) : Color(hex: 0xD97706),
            sysRed: isDark ? Color(hex: 0xFF453A) : Color(hex: 0xDC2626),
            squircleBackground: isDark ? sample.panelHoverRGB.color(opacity: 0.92) : Color.white.opacity(0.95),
            squircleBorder: isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.09),
            cardShadow: isDark ? Color.black.opacity(0.30) : Color.black.opacity(0.05),
            instrumentInkPrimary: inkPrimary,
            instrumentInkMid: inkMid,
            instrumentInkDim: inkDim,
            instrumentChipTrack: chipTrack,
            instrumentChipSelected: chipSelected,
            instrumentChipSelectedStroke: chipSelectedStroke,
            interactiveRowHoverFill: isDark ? Color.white.opacity(0.055) : Color.black.opacity(0.04),
            interactiveRowHoverStroke: isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.065),
            interactiveRowPressedFill: isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.07),
            actionConfirmFill: isDark ? Color(hex: 0x30D158, alpha: 0.15) : Color(hex: 0x34C759, alpha: 0.13),
            actionConfirmStroke: isDark ? Color(hex: 0x30D158, alpha: 0.48) : Color(hex: 0x24A848, alpha: 0.42),
            actionConfirmText: isDark ? Color(hex: 0x76F296) : Color(hex: 0x148034),
            panelFill: sample.panelSolidRGB.color(opacity: panelAlpha),
            panelHoverFill: sample.panelHoverRGB.color(opacity: panelHoverAlpha),
            popoverFill: sample.popoverCardRGB.color(opacity: 0.97),
            panelRimTop: rimTop,
            panelRimBottom: rimBottom,
            accentPrimary: accent,
            accentSecondary: accentSec,
            glowColor: sample.prominentAccentRGB.color(opacity: isDark ? 0.34 : 0.22),
            usesSpectrumTheme: usesSpectrum
        )
    }

    static let tahoeLight = build(sample: AetherColorStudySpectrum.sample(style: .classic, position: 0.78, isDark: false))
    static let tahoeDark = build(sample: AetherColorStudySpectrum.sample(style: .classic, position: 0.78, isDark: true))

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

struct AetherInstrumentHairline: View {
    let color: Color
    var leadingInset: CGFloat = 0
    var horizontalInset: CGFloat = 0
    var body: some View {
        Rectangle().fill(color).frame(height: 0.5)
            .padding(.leading, leadingInset)
            .padding(.horizontal, horizontalInset)
            .accessibilityHidden(true)
    }
}

struct HairlineDivider: View {
    let color: Color
    var horizontalInset: CGFloat = 0
    var body: some View { AetherInstrumentHairline(color: color, horizontalInset: horizontalInset) }
}

struct AetherSidebarSymbol: View {
    let symbol: String
    var isSelected: Bool = false
    let palette: TahoePalette
    var size: CGFloat = 16

    var body: some View {
        Image(systemName: symbol)
            .symbolRenderingMode(.monochrome)
            .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? palette.primaryText : palette.secondaryText)
            .frame(width: size, height: size, alignment: .center)
            .accessibilityHidden(true)
    }
}

struct AetherBrandTile: View {
    var size: CGFloat = 32
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: max(7, size * 0.25), style: .continuous)
        ZStack {
            shape.fill(AetherVisual.brandGradient)
                .overlay(shape.strokeBorder(AetherVisual.medallionInnerRing, lineWidth: 0.75))
            Image(systemName: "square.grid.2x2.fill")
                .font(.system(size: size * 0.44, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .shadow(color: AetherVisual.portalMid.opacity(0.28), radius: 5, y: 2)
    }
}

// MARK: - macOS 13+ Live Telemetry & Motion Components

struct AetherStatusBeacon: View {
    let color: Color
    var isConnected: Bool = false
    var isWorking: Bool = false
    var isFailed: Bool = false
    var size: CGFloat = 8
    var animationStyle: AnimationStyle = .vivid
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let animate = isWorking && !reduceMotion && animationStyle != .reduced
        ZStack {
            if isConnected && !isWorking {
                Circle().fill(color.opacity(0.22)).frame(width: size * 1.9, height: size * 1.9)
            } else if isWorking {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !animate)) { context in
                    let angle = animate ? context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.0) * 360.0 : -90.0
                    Circle()
                        .trim(from: 0, to: 0.30)
                        .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .frame(width: size * 1.9, height: size * 1.9)
                        .rotationEffect(.degrees(angle))
                }
            } else if isFailed {
                Circle().fill(color.opacity(0.20)).frame(width: size * 1.9, height: size * 1.9)
            }
            Circle().fill(color).frame(width: size, height: size)
        }
        .frame(width: size * 2.1, height: size * 2.1)
    }
}

struct AetherMiniSpinner: View {
    var size: CGFloat = 12
    var lineWidth: CGFloat = 1.5
    var tint: Color = .secondary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { context in
            let angle = reduceMotion ? -90.0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9 * 360.0
            ZStack {
                Circle().inset(by: lineWidth / 2).stroke(tint.opacity(0.22), lineWidth: lineWidth)
                Circle().inset(by: lineWidth / 2).trim(from: 0, to: 0.72)
                    .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(angle))
            }
        }
        .frame(width: size, height: size)
    }
}

struct StatusPulseRing: View {
    let color: Color
    var size: CGFloat = 8
    var active: Bool = false
    var animationStyle: AnimationStyle = .vivid

    var body: some View {
        AetherStatusBeacon(color: color, isConnected: !active && color != .gray, isWorking: active, size: size, animationStyle: animationStyle)
    }
}

struct AetherOpticalMedallion: View {
    let label: String
    let tint: Color
    let palette: TahoePalette
    var size: CGFloat = 54
    var isActiveTask: Bool = false
    var animationStyle: AnimationStyle = .vivid

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: max(12, size * 0.28), style: .continuous)
        ZStack {
            Circle().fill(AetherVisual.medallionHaloGradient(for: tint, radius: size * 0.72))
                .frame(width: size * 1.44, height: size * 1.44)
                .allowsHitTesting(false)
            shape.fill(tint.opacity(palette.isDark ? 0.24 : 0.14))
                .frame(width: size, height: size)
                .overlay(shape.fill(AetherVisual.medallionOpticalSheen))
                .overlay(shape.fill(AetherVisual.medallionDepthShade))
                .overlay(shape.strokeBorder(AetherVisual.medallionInnerRing, lineWidth: 1))
                .overlay(
                    Text(label)
                        .font(.system(size: size >= 48 ? 19 : 13, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.primaryText)
                )
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            ZStack {
                Circle().fill(palette.panelFill).frame(width: 18, height: 18)
                AetherStatusBeacon(color: tint, isConnected: !isActiveTask, isWorking: isActiveTask, size: 7.5, animationStyle: animationStyle)
            }
            .offset(x: 4, y: 4)
        }
    }
}

struct AetherLensSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let palette: TahoePalette
    var step: Double? = nil
    var usesMonochromeTrack: Bool = true
    @State private var isDragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        value: Binding<Double>,
        in range: ClosedRange<Double> = 0...1,
        palette: TahoePalette,
        step: Double? = nil,
        usesMonochromeTrack: Bool = true
    ) {
        self._value = value
        self.range = range
        self.palette = palette
        self.step = step
        self.usesMonochromeTrack = usesMonochromeTrack
    }

    private var normalizedFraction: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return (min(max(value, range.lowerBound), range.upperBound) - range.lowerBound) / span
    }

    var body: some View {
        let activeLens = isDragging && !reduceMotion
        let thumbW = activeLens ? AetherVisual.sliderThumbLensWidth : AetherVisual.sliderThumbRestWidth
        let thumbH = activeLens ? AetherVisual.sliderThumbLensHeight : AetherVisual.sliderThumbRestHeight

        GeometryReader { proxy in
            let totalWidth = max(proxy.size.width, thumbW)
            let travelWidth = max(0, totalWidth - thumbW)
            let thumbOffset = CGFloat(normalizedFraction) * travelWidth
            let fillWidth = min(totalWidth, thumbOffset + thumbW * 0.5)

            ZStack(alignment: .leading) {
                Capsule().fill(palette.instrumentInkDim).frame(height: AetherVisual.sliderTrackHeight)
                Capsule()
                    .fill(
                        usesMonochromeTrack
                            ? AnyShapeStyle(LinearGradient(colors: [palette.instrumentInkMid, palette.instrumentInkPrimary], startPoint: .leading, endPoint: .trailing))
                            : AnyShapeStyle(palette.accentPrimary)
                    )
                    .frame(width: max(AetherVisual.sliderTrackHeight, fillWidth), height: AetherVisual.sliderTrackHeight)

                Capsule()
                    .fill(activeLens ? Color.white.opacity(0.46) : Color.white.opacity(0.92))
                    .overlay(
                        Capsule().strokeBorder(
                            activeLens ? palette.panelRimTop : Color.black.opacity(0.14),
                            lineWidth: activeLens ? 1.0 : 0.5
                        )
                    )
                    .shadow(color: Color.black.opacity(activeLens ? 0.16 : 0.10), radius: activeLens ? 6 : 2, y: 1)
                    .frame(width: thumbW, height: thumbH)
                    .offset(x: thumbOffset)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if !isDragging { isDragging = true }
                        let span = range.upperBound - range.lowerBound
                        let frac = min(max(Double((gesture.location.x - thumbW * 0.5) / max(1, totalWidth - thumbW)), 0.0), 1.0)
                        var raw = range.lowerBound + frac * span
                        if let step, step > 0 { raw = (raw / step).rounded() * step }
                        value = min(max(raw, range.lowerBound), range.upperBound)
                    }
                    .onEnded { _ in isDragging = false }
            )
        }
        .frame(height: AetherVisual.controlHeightCompact)
        .animation(reduceMotion ? nil : AetherVisual.liquidPinchSpring, value: isDragging)
    }
}

struct AetherCopyButton: View {
    let title: String
    var copiedTitle: String = "已复制"
    let palette: TahoePalette
    let action: () -> Void
    @State private var didCopy = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            action()
            didCopy = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { didCopy = false }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: didCopy ? "checkmark" : "doc.on.doc").font(.system(size: 10.5, weight: .semibold))
                Text(didCopy ? copiedTitle : title).font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(didCopy ? palette.actionConfirmText : palette.primaryText)
            .padding(.horizontal, 9).frame(height: AetherVisual.controlHeightInline)
            .background(
                RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous)
                    .fill(didCopy ? palette.actionConfirmFill : palette.instrumentChipTrack)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AetherVisual.controlRadius, style: .continuous)
                    .strokeBorder(didCopy ? palette.actionConfirmStroke : palette.hairline, lineWidth: 0.5)
            )
            .scaleEffect(didCopy && !reduceMotion ? 1.03 : 1.0)
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? nil : AetherVisual.confirmPulseSpring, value: didCopy)
    }
}

struct AgentActivityBar: View {
    let palette: TahoePalette
    let animationStyle: AnimationStyle
    var progress: Double? = nil
    var active: Bool = true
    var height: CGFloat = 4
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let animate = active && !reduceMotion && animationStyle != .reduced
            ZStack(alignment: .leading) {
                Capsule().fill(palette.instrumentInkDim)
                if let progress {
                    let clamped = min(1.0, max(0.0, progress))
                    Capsule()
                        .fill(LinearGradient(colors: [palette.instrumentInkMid, palette.instrumentInkPrimary], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(height * 2, width * CGFloat(clamped)))
                        .animation(AetherVisual.anim(AetherVisual.gentleSpring, reduceMotion: reduceMotion, style: animationStyle), value: clamped)
                } else if animate {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { timeline in
                        let phase = (timeline.date.timeIntervalSinceReferenceDate * 0.65).truncatingRemainder(dividingBy: 1.0)
                        let segWidth = max(48, width * 0.34)
                        let xOffset = CGFloat(phase) * (width + segWidth) - segWidth
                        Capsule()
                            .fill(LinearGradient(colors: [.clear, palette.instrumentInkPrimary, palette.instrumentInkMid, .clear], startPoint: .leading, endPoint: .trailing))
                            .frame(width: segWidth)
                            .offset(x: xOffset)
                    }
                } else {
                    Capsule().fill(palette.instrumentInkMid).frame(width: width * 0.45)
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: height)
    }
}

// MARK: - Top-Level Panel & Squircle Icon

struct GroupedInsetCard<Content: View>: View {
    let palette: TahoePalette
    var cornerRadius: CGFloat = AetherVisual.panelRadius
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) { content() }
            .background(palette.panelFill, in: shape)
            .overlay(shape.strokeBorder(palette.panelRimGradient, lineWidth: 0.75))
            .clipShape(shape)
    }
}

struct SquircleInstanceIcon: View {
    let item: ManagedInstance
    let statusColor, cutoutBackground: Color
    let palette: TahoePalette
    var size: CGFloat = 36
    var isActiveTask: Bool = false
    var animationStyle: AnimationStyle = .vivid

    private var badge: String { item.isOriginal ? "01" : String(format: "%02d", item.index) }
    private var radius: CGFloat { max(8, size * 0.26) }
    private var dotSize: CGFloat { size >= 48 ? 11 : 7.5 }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack(alignment: .bottomTrailing) {
            shape.fill(item.isOriginal ? palette.instrumentChipSelected : palette.squircleBackground)
                .frame(width: size, height: size)
                .overlay(shape.strokeBorder(item.isOriginal ? palette.instrumentChipSelectedStroke : palette.squircleBorder, lineWidth: 0.5))
                .overlay(
                    Text(badge).font(.system(size: size >= 48 ? 18 : 12, weight: .bold, design: .monospaced)).monospacedDigit()
                        .foregroundStyle(palette.primaryText)
                )
            ZStack {
                Circle().fill(cutoutBackground).frame(width: dotSize + 5, height: dotSize + 5)
                AetherStatusBeacon(
                    color: statusColor,
                    isConnected: item.running && !isActiveTask,
                    isWorking: isActiveTask,
                    size: dotSize * 0.72,
                    animationStyle: animationStyle
                )
            }
            .offset(x: 4, y: 4)
        }
    }
}

// MARK: - Liquid Glass Chrome (macOS 26 Native + Fallbacks)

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
    func aetherPanel(palette: TahoePalette, cornerRadius: CGFloat = AetherVisual.panelRadius) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return background(palette.panelFill, in: shape)
            .overlay(shape.strokeBorder(palette.panelRimGradient, lineWidth: 0.75))
            .clipShape(shape)
    }

    func liquidGlassChrome(variant: LiquidGlassVariant = .regular, cornerRadius: CGFloat? = nil, tint: Color? = nil, solidFallback: Color, borderFallback: Color, interactive: Bool = false) -> some View {
        modifier(LiquidGlassChromeModifier(variant: variant, cornerRadius: cornerRadius, tint: tint, solidFallback: solidFallback, borderFallback: borderFallback, interactive: interactive))
    }

    func liquidGlassGroup(spacing: CGFloat = 8) -> some View { modifier(LiquidGlassGroupModifier(spacing: spacing)) }
}

// MARK: - Button Styles (AetherRoute v4.0 4-State & Liquid Chip Physics)

struct AetherPressableButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && isEnabled
        configuration.label
            .scaleEffect(pressed && !reduceMotion ? 0.985 : 1.0)
            .opacity(pressed ? 0.82 : 1.0)
            .animation(reduceMotion ? nil : AetherVisual.pressFeedback, value: pressed)
    }
}

struct AetherInteractiveRowButtonStyle: ButtonStyle {
    let palette: TahoePalette
    var isActive: Bool = false
    var cornerRadius: CGFloat = AetherVisual.controlRadius

    func makeBody(configuration: Configuration) -> some View {
        RowBody(configuration: configuration, palette: palette, isActive: isActive, cornerRadius: cornerRadius)
    }

    private struct RowBody: View {
        let configuration: ButtonStyle.Configuration
        let palette: TahoePalette
        let isActive: Bool
        let cornerRadius: CGFloat
        @State private var isHovered = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let pressed = configuration.isPressed && isEnabled
            let hovered = isHovered && isEnabled
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            let fill: Color = isActive ? palette.instrumentChipSelected : (pressed ? palette.interactiveRowPressedFill : (hovered ? palette.interactiveRowHoverFill : .clear))
            let stroke: Color = isActive ? palette.instrumentChipSelectedStroke : ((pressed || hovered) ? palette.interactiveRowHoverStroke : .clear)

            configuration.label
                .background(fill, in: shape)
                .overlay(shape.strokeBorder(stroke, lineWidth: 0.5))
                .scaleEffect(pressed && !reduceMotion ? 0.988 : 1.0)
                .opacity(isEnabled ? 1.0 : 0.45)
                .animation(reduceMotion ? nil : AetherVisual.pressFeedback, value: pressed)
                .animation(reduceMotion ? nil : AetherVisual.pressFeedback, value: hovered)
                .onHover { isHovered = $0 }
        }
    }
}

struct AetherLiquidChipButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ChipBody(configuration: configuration)
    }

    private struct ChipBody: View {
        let configuration: ButtonStyle.Configuration
        @State private var isHovered = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let pressed = configuration.isPressed && isEnabled
            let hovered = isHovered && isEnabled && !pressed
            let sx: CGFloat = reduceMotion ? 1.0 : (pressed ? 0.96 : (hovered ? 1.022 : 1.0))
            let sy: CGFloat = reduceMotion ? 1.0 : (pressed ? 0.96 : (hovered ? 1.016 : 1.0))
            configuration.label
                .scaleEffect(x: sx, y: 1.0)
                .animation(reduceMotion ? nil : (pressed ? AetherVisual.liquidPressSpring : AetherVisual.liquidHoverSpringX), value: sx)
                .scaleEffect(x: 1.0, y: sy)
                .animation(reduceMotion ? nil : (pressed ? AetherVisual.liquidPressSpring : AetherVisual.liquidHoverSpringY), value: sy)
                .opacity(isEnabled ? (pressed ? 0.86 : 1.0) : 0.48)
                .onHover { isHovered = $0 }
        }
    }
}

struct AppleButtonStyle: ButtonStyle {
    enum Tone { case primary, secondary, destructive, subtle }
    let palette: TahoePalette
    var tone: Tone = .secondary
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        AppleButtonBody(configuration: configuration, palette: palette, tone: tone, compact: compact)
    }

    private struct AppleButtonBody: View {
        let configuration: ButtonStyle.Configuration
        let palette: TahoePalette
        let tone: Tone
        let compact: Bool
        @State private var isHovered = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let radius: CGFloat = AetherVisual.controlRadius
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            let fg: Color = (tone == .primary || tone == .destructive) ? .white : palette.primaryText
            let bg: Color = {
                switch tone {
                case .primary: return palette.accentPrimary
                case .destructive: return palette.sysRed
                case .secondary: return isHovered ? palette.interactiveRowHoverFill : palette.instrumentChipTrack
                case .subtle: return isHovered ? palette.interactiveRowHoverFill : .clear
                }
            }()
            let stroke: Color = {
                switch tone {
                case .secondary: return isHovered ? palette.interactiveRowHoverStroke : palette.hairline
                case .primary: return Color.white.opacity(0.22)
                default: return .clear
                }
            }()

            configuration.label
                .font(.system(size: compact ? 11.5 : 12.5, weight: tone == .primary ? .semibold : .medium))
                .foregroundStyle(fg)
                .padding(.horizontal, compact ? 10 : 14)
                .frame(height: compact ? AetherVisual.controlHeightInline : AetherVisual.controlHeightCompact)
                .background(bg, in: shape)
                .overlay(shape.strokeBorder(stroke, lineWidth: 0.5))
                .shadow(color: (tone == .primary && isEnabled) ? palette.glowColor.opacity(isHovered ? 0.8 : 0.45) : .clear, radius: isHovered ? 6 : 3, y: 1)
                .scaleEffect(reduceMotion ? 1.0 : (configuration.isPressed ? 0.965 : (isHovered && isEnabled ? 1.012 : 1.0)))
                .opacity(isEnabled ? (configuration.isPressed ? 0.88 : 1.0) : 0.45)
                .animation(reduceMotion ? nil : AetherVisual.liquidPressSpring, value: configuration.isPressed)
                .animation(reduceMotion ? nil : AetherVisual.pressFeedback, value: isHovered)
                .onHover { isHovered = $0 }
        }
    }
}
