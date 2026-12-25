import AppKit
import SwiftUI

/// Diagonal 28-degree architectural sunbeam polygon ("Light in a Line").
private struct AetherColorStudySunbeamShape: Shape {
    let waveFrontRatio: Double

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()
        guard w > 4, h > 4 else { return path }
        let waveX = w * CGFloat(waveFrontRatio)
        let halfTopSpan = max(36, w * 0.22)
        let slant = max(44, h * 0.58)
        path.move(to: CGPoint(x: waveX - halfTopSpan * 0.65, y: 0))
        path.addLine(to: CGPoint(x: waveX + halfTopSpan, y: 0))
        path.addLine(to: CGPoint(x: waveX + halfTopSpan - slant, y: h))
        path.addLine(to: CGPoint(x: waveX - halfTopSpan * 0.65 - slant, y: h))
        path.closeSubpath()
        return path
    }
}

/// Single fluted S-curve refractive glass contour rib whose anchor and curvature evolve smoothly across `0%...100%`.
private struct AetherColorStudyFlutedRibShape: Shape {
    let ribIndex: Int
    let position: Double
    let waveFrontRatio: Double

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()
        guard w > 8, h > 8 else { return path }
        let p = min(max(position, 0.0), 1.0)
        let waveX = w * CGFloat(waveFrontRatio)
        let spacing = max(16.0, min(36.0, w * 0.058)) * CGFloat(0.84 + 0.32 * p)
        let offset = (CGFloat(ribIndex) - 2.6) * spacing
        let xTop = waveX + offset + h * 0.18
        let xBot = waveX + offset - h * 0.15
        let bend = CGFloat(22.0 * sin(p * .pi + Double(ribIndex) * 0.36))

        path.move(to: CGPoint(x: xTop, y: -6))
        path.addCurve(
            to: CGPoint(x: xBot, y: h + 6),
            control1: CGPoint(x: xTop - bend, y: h * 0.36),
            control2: CGPoint(x: xBot + bend, y: h * 0.66)
        )
        return path
    }
}

// MARK: - Window-Level Zero-CPU GPU CoreAnimation Optics Backdrop

struct AetherWindowBackdropView: View {
    let colorStudy: AetherColorStudySnapshot
    let transparency: Double
    let isDark: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let effectiveTransparency = reduceTransparency ? 0.0 : min(max(transparency, 0.0), 1.0)
        ZStack {
            if effectiveTransparency > 0.001 {
                VisualEffectBacking(material: .underWindowBackground, blendingMode: .behindWindow)
            }
            AetherBackdropOpticsRepresentable(
                colorStudy: colorStudy,
                transparency: effectiveTransparency,
                isDark: isDark,
                reduceTransparency: reduceTransparency,
                reduceMotion: reduceMotion
            )
            .allowsHitTesting(false)
        }
    }
}

private struct AetherBackdropOpticsRepresentable: NSViewRepresentable {
    let colorStudy: AetherColorStudySnapshot
    let transparency: Double
    let isDark: Bool
    let reduceTransparency: Bool
    let reduceMotion: Bool

    func makeNSView(context: Context) -> AetherBackdropOpticsNSView {
        let view = AetherBackdropOpticsNSView()
        view.update(colorStudy: colorStudy, transparency: transparency, isDark: isDark, reduceMotion: reduceMotion)
        return view
    }

    func updateNSView(_ nsView: AetherBackdropOpticsNSView, context: Context) {
        nsView.update(colorStudy: colorStudy, transparency: transparency, isDark: isDark, reduceMotion: reduceMotion)
    }
}

private final class AetherBackdropOpticsNSView: NSView {
    private var colorStudy: AetherColorStudySnapshot = .default
    private var transparency: Double = 0.35
    private var isDark: Bool = false
    private var reduceMotion: Bool = false
    private var motionActiveSignature: String = ""
    private let ambientSilkLayer = CAGradientLayer()
    private let beamLayer = CAGradientLayer()
    private var ribLayers: [CAShapeLayer] = []
    private var occlusionObserver: NSObjectProtocol?

    override var wantsUpdateLayer: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        autoresizingMask = [.width, .height]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
    }

    override func makeBackingLayer() -> CALayer {
        let root = CALayer()
        let noAnim: [String: CAAction] = [
            "backgroundColor": NSNull(), "bounds": NSNull(), "position": NSNull(),
            "hidden": NSNull(), "colors": NSNull(), "locations": NSNull(),
            "startPoint": NSNull(), "endPoint": NSNull(), "path": NSNull(),
            "strokeColor": NSNull(), "opacity": NSNull(), "transform": NSNull(),
        ]
        root.actions = noAnim
        ambientSilkLayer.actions = noAnim
        beamLayer.actions = noAnim
        root.addSublayer(ambientSilkLayer)
        root.addSublayer(beamLayer)

        var ribs: [CAShapeLayer] = []
        ribs.reserveCapacity(7)
        for idx in 0..<7 {
            let rib = CAShapeLayer()
            rib.fillColor = nil
            rib.lineWidth = idx == 3 ? 1.15 : 0.75
            rib.actions = noAnim
            root.addSublayer(rib)
            ribs.append(rib)
        }
        ribLayers = ribs
        return root
    }

    func update(colorStudy: AetherColorStudySnapshot, transparency: Double, isDark: Bool, reduceMotion: Bool) {
        self.colorStudy = colorStudy
        self.transparency = min(max(transparency, 0.0), 1.0)
        self.isDark = isDark
        self.reduceMotion = reduceMotion
        refreshOptics()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let occlusionObserver {
            NotificationCenter.default.removeObserver(occlusionObserver)
            self.occlusionObserver = nil
        }
        if let win = window {
            occlusionObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification,
                object: win,
                queue: .main
            ) { [weak self] _ in
                self?.refreshOptics()
            }
            refreshOptics()
        } else {
            clearLivingAnimations()
        }
    }

    override func layout() {
        super.layout()
        refreshOptics()
    }

    override func updateLayer() {
        refreshOptics()
    }

    private func clearLivingAnimations() {
        guard !motionActiveSignature.isEmpty else { return }
        motionActiveSignature = ""
        ambientSilkLayer.removeAllAnimations()
        beamLayer.removeAllAnimations()
        for rib in ribLayers { rib.removeAllAnimations() }
    }

    private func refreshOptics() {
        guard let layer else { return }
        let p = min(max(colorStudy.position, 0.0), 1.0)
        let sample = AetherColorStudySpectrum.sample(style: colorStudy.style, position: p, isDark: isDark)

        if transparency <= 0.001 {
            layer.backgroundColor = sample.stageRGB.nsColor(alpha: 1.0).cgColor
        } else {
            let targetAlpha = isDark ? (0.96 - 0.44 * transparency) : (0.96 - 0.48 * transparency)
            layer.backgroundColor = sample.backdropVeilRGB.nsColor(alpha: targetAlpha).cgColor
        }

        let w = bounds.width
        let h = bounds.height
        guard w > 24, h > 24, colorStudy.style.isSpectrumTheme, p > 0.005 else {
            clearLivingAnimations()
            ambientSilkLayer.isHidden = true
            beamLayer.isHidden = true
            for rib in ribLayers { rib.isHidden = true }
            return
        }

        let opticsScale = sample.opticsIntensity
        let waveRatio = CGFloat(sample.waveFrontRatio)

        // Layer 1: Secondary counter-drifting silk mist harmonic sheen
        ambientSilkLayer.isHidden = false
        ambientSilkLayer.frame = bounds
        let silkStart = CGPoint(x: max(0.0, 1.0 - waveRatio - 0.25), y: 0.0)
        let silkEnd = CGPoint(x: min(1.0, 1.0 - waveRatio + 0.30), y: 1.0)
        ambientSilkLayer.startPoint = silkStart
        ambientSilkLayer.endPoint = silkEnd
        let silkAlpha = (isDark ? 0.16 : 0.20) * opticsScale
        ambientSilkLayer.colors = [
            NSColor.clear.cgColor,
            sample.t2.mixed(with: sample.t3, by: isDark ? 0.45 : 0.22).nsColor(alpha: silkAlpha).cgColor,
            NSColor.clear.cgColor,
        ]
        ambientSilkLayer.locations = [0.0, 0.50, 1.0]

        // Layer 2: Primary 28-deg architectural sunbeam ("Light in a Line")
        beamLayer.isHidden = false
        beamLayer.frame = bounds
        let beamStart = CGPoint(x: max(0.0, waveRatio - 0.24), y: 1.0)
        let beamEnd = CGPoint(x: min(1.0, waveRatio + 0.22), y: 0.0)
        beamLayer.startPoint = beamStart
        beamLayer.endPoint = beamEnd
        let beamPeakAlpha = (isDark ? 0.23 : 0.28) * opticsScale
        let beamMidAlpha = (isDark ? 0.14 : 0.17) * opticsScale
        let beamColor = isDark ? sample.t2.mixed(with: sample.t3, by: 0.38) : sample.t2.mixed(with: sample.t1, by: 0.32)
        beamLayer.colors = [
            NSColor.clear.cgColor,
            beamColor.nsColor(alpha: beamPeakAlpha).cgColor,
            sample.t3.nsColor(alpha: beamMidAlpha).cgColor,
            NSColor.clear.cgColor,
        ]
        beamLayer.locations = [0.0, 0.44, 0.68, 1.0]

        // Layer 3: 7 Fluted S-curve refractive glass ribs
        let waveX = w * waveRatio
        let spacing = CGFloat(26.0 + 16.0 * p)
        for (idx, rib) in ribLayers.enumerated() {
            rib.isHidden = false
            rib.frame = bounds
            let offset = (CGFloat(idx) - 3.0) * spacing
            let xTop = waveX + offset + 38.0
            let xBot = waveX + offset - 32.0
            let bend = CGFloat(24.0 * sin(p * .pi + Double(idx) * 0.36))

            let path = CGMutablePath()
            let topY = isFlipped ? -8.0 : h + 8.0
            let botY = isFlipped ? h + 8.0 : -8.0
            let c1Y = isFlipped ? h * 0.35 : h * 0.65
            let c2Y = isFlipped ? h * 0.66 : h * 0.34
            path.move(to: CGPoint(x: xTop, y: topY))
            path.addCurve(
                to: CGPoint(x: xBot, y: botY),
                control1: CGPoint(x: xTop - bend, y: c1Y),
                control2: CGPoint(x: xBot + bend, y: c2Y)
            )
            rib.path = path
            let distPenalty = Double(abs(idx - 3)) * 0.03
            let baseAlpha = max(0.045, (isDark ? 0.20 : 0.23) - distPenalty) * opticsScale
            let ribTone = isDark ? sample.t1 : sample.t3.mixed(with: sample.t2, by: 0.35)
            rib.strokeColor = ribTone.nsColor(alpha: baseAlpha).cgColor
        }

        syncLivingMotion(beamStart: beamStart, beamEnd: beamEnd, silkStart: silkStart)
    }

    private func syncLivingMotion(beamStart: CGPoint, beamEnd: CGPoint, silkStart: CGPoint) {
        let winVisible: Bool = {
            guard let win = window else { return false }
            return win.isVisible && !win.isMiniaturized && win.occlusionState.contains(.visible)
        }()
        let shouldAnimate = colorStudy.style.isSpectrumTheme
            && colorStudy.isMotionEnabled
            && winVisible
            && !reduceMotion
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        guard shouldAnimate else {
            clearLivingAnimations()
            return
        }

        let sig = "\(Int((colorStudy.position * 100.0).rounded()))"
        guard sig != motionActiveSignature || beamLayer.animation(forKey: "livingBeamStart") == nil else { return }
        motionActiveSignature = sig

        let ease = CAMediaTimingFunction(name: .easeInEaseOut)

        let beamStartAnim = CABasicAnimation(keyPath: "startPoint")
        beamStartAnim.fromValue = CGPoint(x: max(0.0, beamStart.x - 0.08), y: beamStart.y)
        beamStartAnim.toValue = CGPoint(x: min(1.0, beamStart.x + 0.08), y: beamStart.y)
        beamStartAnim.duration = 11.5
        beamStartAnim.autoreverses = true
        beamStartAnim.repeatCount = .infinity
        beamStartAnim.isRemovedOnCompletion = false
        beamStartAnim.timingFunction = ease

        let beamEndAnim = CABasicAnimation(keyPath: "endPoint")
        beamEndAnim.fromValue = CGPoint(x: max(0.0, beamEnd.x - 0.08), y: beamEnd.y)
        beamEndAnim.toValue = CGPoint(x: min(1.0, beamEnd.x + 0.08), y: beamEnd.y)
        beamEndAnim.duration = 11.5
        beamEndAnim.autoreverses = true
        beamEndAnim.repeatCount = .infinity
        beamEndAnim.isRemovedOnCompletion = false
        beamEndAnim.timingFunction = ease

        let beamBreath = CABasicAnimation(keyPath: "opacity")
        beamBreath.fromValue = 0.76
        beamBreath.toValue = 1.0
        beamBreath.duration = 7.2
        beamBreath.autoreverses = true
        beamBreath.repeatCount = .infinity
        beamBreath.isRemovedOnCompletion = false
        beamBreath.timingFunction = ease

        beamLayer.add(beamStartAnim, forKey: "livingBeamStart")
        beamLayer.add(beamEndAnim, forKey: "livingBeamEnd")
        beamLayer.add(beamBreath, forKey: "livingBeamBreath")

        let silkDrift = CABasicAnimation(keyPath: "startPoint")
        silkDrift.fromValue = CGPoint(x: min(1.0, silkStart.x + 0.10), y: silkStart.y)
        silkDrift.toValue = CGPoint(x: max(0.0, silkStart.x - 0.10), y: silkStart.y)
        silkDrift.duration = 15.5
        silkDrift.autoreverses = true
        silkDrift.repeatCount = .infinity
        silkDrift.isRemovedOnCompletion = false
        silkDrift.timingFunction = ease
        ambientSilkLayer.add(silkDrift, forKey: "livingSilkDrift")

        for (idx, rib) in ribLayers.enumerated() {
            let driftAmp = CGFloat(14.0 + Double(idx % 3) * 4.5)
            let ribDrift = CABasicAnimation(keyPath: "transform.translation.x")
            ribDrift.fromValue = -driftAmp
            ribDrift.toValue = driftAmp
            ribDrift.duration = 8.6 + Double(idx) * 0.72
            ribDrift.timeOffset = Double(idx) * 1.1
            ribDrift.autoreverses = true
            ribDrift.repeatCount = .infinity
            ribDrift.isRemovedOnCompletion = false
            ribDrift.timingFunction = ease

            let ribShimmer = CABasicAnimation(keyPath: "opacity")
            ribShimmer.fromValue = 0.68
            ribShimmer.toValue = 1.0
            ribShimmer.duration = 5.8 + Double(idx) * 0.55
            ribShimmer.timeOffset = Double(idx) * 0.85
            ribShimmer.autoreverses = true
            ribShimmer.repeatCount = .infinity
            ribShimmer.isRemovedOnCompletion = false
            ribShimmer.timingFunction = ease

            rib.add(ribDrift, forKey: "livingRibDrift")
            rib.add(ribShimmer, forKey: "livingRibShimmer")
        }
    }
}

// MARK: - Preview Card Living Caustic Overlay

private struct AetherLivingCausticOverlayRepresentable: NSViewRepresentable, Equatable {
    let style: AppColorStudy
    let position: Double
    let isAnimating: Bool

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.style == rhs.style && abs(lhs.position - rhs.position) < 0.001 && lhs.isAnimating == rhs.isAnimating
    }

    func makeNSView(context: Context) -> AetherLivingCausticNSView {
        let view = AetherLivingCausticNSView()
        view.configure(style: style, position: position, isAnimating: isAnimating)
        return view
    }

    func updateNSView(_ nsView: AetherLivingCausticNSView, context: Context) {
        nsView.configure(style: style, position: position, isAnimating: isAnimating)
    }
}

private final class AetherLivingCausticNSView: NSView {
    private var style: AppColorStudy = .nordicFjord
    private var position: Double = AetherColorStudySnapshot.defaultPosition
    private var isAnimating: Bool = true
    private var animSignature: String = ""
    private let sheenLayer = CAGradientLayer()
    private var causticRibs: [CAShapeLayer] = []

    override var wantsUpdateLayer: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func makeBackingLayer() -> CALayer {
        let root = CALayer()
        let noAnim: [String: CAAction] = [
            "bounds": NSNull(), "position": NSNull(), "hidden": NSNull(),
            "colors": NSNull(), "locations": NSNull(), "startPoint": NSNull(),
            "endPoint": NSNull(), "path": NSNull(), "strokeColor": NSNull(),
            "opacity": NSNull(), "transform": NSNull(),
        ]
        root.actions = noAnim
        sheenLayer.actions = noAnim
        root.addSublayer(sheenLayer)

        var ribs: [CAShapeLayer] = []
        ribs.reserveCapacity(5)
        for idx in 0..<5 {
            let rib = CAShapeLayer()
            rib.fillColor = nil
            rib.lineWidth = idx == 2 ? 1.35 : 0.85
            rib.actions = noAnim
            root.addSublayer(rib)
            ribs.append(rib)
        }
        causticRibs = ribs
        return root
    }

    func configure(style: AppColorStudy, position: Double, isAnimating: Bool) {
        self.style = style
        self.position = min(max(position, 0.0), 1.0)
        self.isAnimating = isAnimating
        refreshLayers()
    }

    override func layout() { super.layout(); refreshLayers() }
    override func updateLayer() { refreshLayers() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stopAnimations() } else { refreshLayers() }
    }

    private func stopAnimations() {
        guard !animSignature.isEmpty else { return }
        animSignature = ""
        sheenLayer.removeAllAnimations()
        for rib in causticRibs { rib.removeAllAnimations() }
    }

    private func refreshLayers() {
        let w = bounds.width
        let h = bounds.height
        guard w > 16, h > 16, style.isSpectrumTheme else {
            stopAnimations()
            sheenLayer.isHidden = true
            for rib in causticRibs { rib.isHidden = true }
            return
        }
        let tiers = style.tiers
        let p = position
        let waveRatio = CGFloat(0.14 + 0.72 * p)

        sheenLayer.isHidden = false
        sheenLayer.frame = bounds
        let sPoint = CGPoint(x: max(0.0, waveRatio - 0.22), y: 1.0)
        let ePoint = CGPoint(x: min(1.0, waveRatio + 0.20), y: 0.0)
        sheenLayer.startPoint = sPoint
        sheenLayer.endPoint = ePoint
        sheenLayer.colors = [
            NSColor.clear.cgColor,
            tiers.t1.nsColor(alpha: 0.22).cgColor,
            tiers.t2.nsColor(alpha: 0.12).cgColor,
            NSColor.clear.cgColor,
        ]
        sheenLayer.locations = [0.0, 0.48, 0.72, 1.0]

        let waveX = w * waveRatio
        let spacing = max(16.0, min(36.0, w * 0.058)) * CGFloat(0.84 + 0.32 * p)
        for (idx, rib) in causticRibs.enumerated() {
            rib.isHidden = false
            rib.frame = bounds
            let offset = (CGFloat(idx) - 1.8) * spacing
            let xTop = waveX + offset + h * 0.18
            let xBot = waveX + offset - h * 0.15
            let bend = CGFloat(22.0 * sin(p * .pi + Double(idx + 1) * 0.38))

            let path = CGMutablePath()
            let topY = isFlipped ? -6.0 : h + 6.0
            let botY = isFlipped ? h + 6.0 : -6.0
            let c1Y = isFlipped ? h * 0.36 : h * 0.64
            let c2Y = isFlipped ? h * 0.66 : h * 0.34
            path.move(to: CGPoint(x: xTop, y: topY))
            path.addCurve(to: CGPoint(x: xBot, y: botY), control1: CGPoint(x: xTop - bend, y: c1Y), control2: CGPoint(x: xBot + bend, y: c2Y))
            rib.path = path
            rib.strokeColor = tiers.t1.nsColor(alpha: idx == 2 ? 0.42 : 0.26).cgColor
        }

        guard isAnimating && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            stopAnimations()
            return
        }
        let sig = "\(Int((p * 100.0).rounded()))"
        guard sig != animSignature || sheenLayer.animation(forKey: "previewSweepStart") == nil else { return }
        animSignature = sig

        let ease = CAMediaTimingFunction(name: .easeInEaseOut)
        let sweepStart = CABasicAnimation(keyPath: "startPoint")
        sweepStart.fromValue = CGPoint(x: max(0.0, sPoint.x - 0.11), y: sPoint.y)
        sweepStart.toValue = CGPoint(x: min(1.0, sPoint.x + 0.11), y: sPoint.y)
        sweepStart.duration = 6.4; sweepStart.autoreverses = true; sweepStart.repeatCount = .infinity
        sweepStart.isRemovedOnCompletion = false; sweepStart.timingFunction = ease

        let sweepEnd = CABasicAnimation(keyPath: "endPoint")
        sweepEnd.fromValue = CGPoint(x: max(0.0, ePoint.x - 0.11), y: ePoint.y)
        sweepEnd.toValue = CGPoint(x: min(1.0, ePoint.x + 0.11), y: ePoint.y)
        sweepEnd.duration = 6.4; sweepEnd.autoreverses = true; sweepEnd.repeatCount = .infinity
        sweepEnd.isRemovedOnCompletion = false; sweepEnd.timingFunction = ease

        sheenLayer.add(sweepStart, forKey: "previewSweepStart")
        sheenLayer.add(sweepEnd, forKey: "previewSweepEnd")

        for (idx, rib) in causticRibs.enumerated() {
            let amp = CGFloat(10.0 + Double(idx % 3) * 4.0)
            let drift = CABasicAnimation(keyPath: "transform.translation.x")
            drift.fromValue = -amp; drift.toValue = amp
            drift.duration = 5.2 + Double(idx) * 0.55; drift.timeOffset = Double(idx) * 0.75
            drift.autoreverses = true; drift.repeatCount = .infinity
            drift.isRemovedOnCompletion = false; drift.timingFunction = ease

            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 0.45; pulse.toValue = 1.0
            pulse.duration = 3.8 + Double(idx) * 0.45; pulse.timeOffset = Double(idx) * 0.6
            pulse.autoreverses = true; pulse.repeatCount = .infinity
            pulse.isRemovedOnCompletion = false; pulse.timingFunction = ease

            rib.add(drift, forKey: "previewRibDrift")
            rib.add(pulse, forKey: "previewRibPulse")
        }
    }
}

// MARK: - Interactive Editorial Color Study Preview Card

struct AetherColorStudyPreviewCard: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let style: AppColorStudy
    let position: Double
    var isMotionEnabled: Bool = true
    var height: CGFloat = 152
    var onScrubPosition: ((Double) -> Void)? = nil

    private var clampedPosition: Double { min(max(position, 0.0), 1.0) }
    private var percentValue: Int { Int((clampedPosition * 100.0).rounded()) }
    private var phase: AppColorStudyPhase { AppColorStudyPhase.phase(for: clampedPosition) }

    var body: some View {
        let cardShape = RoundedRectangle(cornerRadius: AetherVisual.compactPanelRadius, style: .continuous)
        if style == .classic {
            classicMonochromePreview(in: cardShape)
        } else {
            spectrumPreview(in: cardShape)
        }
    }

    private func classicMonochromePreview(in cardShape: RoundedRectangle) -> some View {
        let galleryWhite = AetherSRGB(hex: 0xF5F5F7)
        let softSilver = AetherSRGB(hex: 0xE6E6EB)
        let smokedSlate = AetherSRGB(hex: 0x1D1E24)
        let obsidianBlack = AetherSRGB(hex: 0x101013)
        let darkInk = AetherSRGB(hex: 0x141518).color(opacity: 0.94)
        let mutedInk = AetherSRGB(hex: 0x3A3C42).color(opacity: 0.80)
        let lightInk = AetherSRGB(hex: 0xF5F5F7).color(opacity: 0.95)
        let compact = height < 110

        return ZStack {
            LinearGradient(
                stops: [
                    .init(color: galleryWhite.color(), location: 0.0),
                    .init(color: softSilver.color(), location: 0.50),
                    .init(color: smokedSlate.color(), location: 0.505),
                    .init(color: obsidianBlack.color(), location: 1.0),
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: compact ? 3 : 4) {
                    HStack(spacing: 6) {
                        Circle().fill(darkInk).frame(width: 6, height: 6)
                        Text("DEFAULT THEME · 00")
                            .font(.system(size: compact ? 9 : 10, weight: .semibold))
                            .tracking(1.3)
                            .foregroundStyle(mutedInk)
                            .lineLimit(1)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(style.englishLead)
                            .font(.system(size: compact ? 14 : 26, weight: .regular, design: .serif))
                        Text(style.englishAccent)
                            .font(.system(size: compact ? 14 : 26, weight: .regular, design: .serif)).italic()
                    }
                    .foregroundStyle(darkInk)
                    .lineLimit(1).minimumScaleFactor(0.72)
                    .frame(maxWidth: compact ? 120 : 210, alignment: .leading)

                    HStack(spacing: 6) {
                        Text(style.title).font(.system(size: 11, weight: .medium)).foregroundStyle(mutedInk)
                        HStack(spacing: 4) {
                            ForEach(Array(style.tierList.enumerated()), id: \.offset) { _, tierRGB in
                                Circle().fill(tierRGB.color()).frame(width: 8, height: 8)
                                    .overlay(Circle().strokeBorder(Color.black.opacity(0.18), lineWidth: 0.5))
                            }
                        }
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 3) {
                    Text("纯白与黑曜")
                        .font(.system(size: compact ? 13 : 19, weight: .medium, design: .serif))
                        .foregroundStyle(lightInk)
                    if !compact {
                        Text("纯净原生画布")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(softSilver.color(opacity: 0.82))
                    }
                }
            }
            .padding(.horizontal, compact ? 14 : 20)
            .padding(.vertical, compact ? 10 : 12)
        }
        .clipShape(cardShape)
        .overlay(cardShape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
        .frame(height: height)
    }

    private func spectrumPreview(in cardShape: RoundedRectangle) -> some View {
        let isDark = colorScheme == .dark
        let p = clampedPosition
        let sample = AetherColorStudySpectrum.sample(style: style, position: p, isDark: isDark)
        let stop1 = min(0.84, max(0.06, sample.waveFrontRatio - 0.16))
        let stop2 = min(0.95, max(stop1 + 0.06, sample.waveFrontRatio + 0.12))
        let obsidianRamp = min(1.0, max(0.0, (p - 0.16) / 0.26))
        let topLeadingColor = sample.t3.mixed(with: sample.t4, by: 0.46).mixed(with: sample.t1, by: obsidianRamp)
        let midLeadingColor = sample.t3.mixed(with: sample.t4, by: 0.56).mixed(with: sample.t2.mixed(with: sample.t1, by: 0.35 * p), by: obsidianRamp)
        let deepRight = AetherSRGB(r: 12.0 / 255.0, g: 12.0 / 255.0, b: 15.0 / 255.0).mixed(with: sample.t4, by: 0.84)

        let leadingBackdrop = topLeadingColor.mixed(with: midLeadingColor, by: 0.35)
        let darkInkCandidate = AetherSRGB(r: 15.0 / 255.0, g: 16.0 / 255.0, b: 19.0 / 255.0).mixed(with: sample.t4, by: 0.68)
        let lightInkCandidate = sample.t1
        let leftIsLuminous = darkInkCandidate.contrastRatio(against: leadingBackdrop) >= lightInkCandidate.contrastRatio(against: leadingBackdrop)
        let leadingInk = leftIsLuminous ? darkInkCandidate.color(opacity: 0.94) : lightInkCandidate.color(opacity: 0.96)
        let leadingSecondaryInk = leftIsLuminous
            ? AetherSRGB(r: 24.0 / 255.0, g: 25.0 / 255.0, b: 29.0 / 255.0).mixed(with: sample.t4, by: 0.62).color(opacity: 0.80)
            : sample.t1.mixed(with: sample.t2, by: 0.28).color(opacity: 0.90)
        let compact = height < 110

        return GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            ZStack {
                LinearGradient(
                    stops: [
                        .init(color: topLeadingColor.color(), location: 0.0),
                        .init(color: midLeadingColor.color(), location: stop1),
                        .init(color: sample.t3.mixed(with: sample.t2, by: 0.25 * p).color(), location: stop2),
                        .init(color: deepRight.color(), location: 1.0),
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )

                AetherColorStudySunbeamShape(waveFrontRatio: sample.waveFrontRatio)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: sample.t1.color(opacity: 0.0), location: 0.0),
                                .init(color: sample.t1.color(opacity: 0.20 + 0.14 * sin(p * .pi)), location: 0.46),
                                .init(color: sample.t2.color(opacity: 0.11), location: 0.70),
                                .init(color: sample.t4.color(opacity: 0.0), location: 1.0),
                            ],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )

                ForEach(0..<7, id: \.self) { ribIndex in
                    let ribShape = AetherColorStudyFlutedRibShape(ribIndex: ribIndex, position: p, waveFrontRatio: sample.waveFrontRatio)
                    let highlightOpacity = max(0.14, 0.56 - Double(abs(ribIndex - 3)) * 0.10)
                    ribShape.stroke(sample.t4.color(opacity: 0.12), lineWidth: 11)
                    ribShape.stroke(sample.t1.color(opacity: highlightOpacity), lineWidth: ribIndex == 3 ? 1.25 : 0.80)
                }

                if onScrubPosition != nil {
                    AetherLivingCausticOverlayRepresentable(style: style, position: p, isAnimating: isMotionEnabled && !reduceMotion)
                        .equatable()
                        .allowsHitTesting(false)
                }

                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: compact ? 3 : 4) {
                        HStack(spacing: 6) {
                            Circle().fill(leadingInk).frame(width: 6, height: 6)
                            Text("COLOR STUDY · \(style.studyNumber)")
                                .font(.system(size: compact ? 9 : 10, weight: .semibold))
                                .tracking(1.3)
                                .foregroundStyle(leadingSecondaryInk)
                                .lineLimit(1)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(style.englishLead)
                                .font(.system(size: compact ? 18 : 26, weight: .regular, design: .serif))
                            Text(style.englishAccent)
                                .font(.system(size: compact ? 18 : 26, weight: .regular, design: .serif)).italic()
                        }
                        .foregroundStyle(leadingInk)
                        .lineLimit(1).minimumScaleFactor(0.72)

                        HStack(spacing: 6) {
                            Text(style.title).font(.system(size: 11, weight: .medium)).foregroundStyle(leadingSecondaryInk)
                            HStack(spacing: 4) {
                                ForEach(Array(style.tierList.enumerated()), id: \.offset) { _, tierRGB in
                                    Circle().fill(tierRGB.color()).frame(width: 8, height: 8)
                                        .overlay(Circle().strokeBorder(Color.black.opacity(0.18), lineWidth: 0.5))
                                }
                            }
                        }
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 2) {
                        HStack(alignment: .top, spacing: 2) {
                            Text("\(percentValue)")
                                .font(.system(size: compact ? 24 : 34, weight: .regular, design: .serif))
                                .monospacedDigit()
                            Text("%")
                                .font(.system(size: compact ? 12 : 15, weight: .medium, design: .serif))
                        }
                        .foregroundStyle(sample.t1.color(opacity: 0.96))

                        Text(phase.title)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(sample.t2.color(opacity: 0.90))
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, compact ? 14 : 20)
                .padding(.vertical, compact ? 10 : 12)
            }
            .clipShape(cardShape)
            .overlay(
                cardShape.strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(0.62), location: 0.0),
                            .init(color: sample.t2.color(opacity: 0.42), location: 0.55),
                            .init(color: Color.white.opacity(0.16), location: 1.0),
                        ],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            )
            .contentShape(cardShape)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard let onScrubPosition else { return }
                        let ratio = min(max(Double(value.location.x / width), 0.0), 1.0)
                        onScrubPosition((ratio * 100.0).rounded() / 100.0)
                    }
            )
        }
        .frame(height: height)
    }
}
