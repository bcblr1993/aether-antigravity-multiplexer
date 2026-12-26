import AppKit
import Foundation
import SwiftUI

enum AppTheme: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
    var subtitle: String {
        switch self {
        case .system: return "自动同步 macOS 外观"
        case .light: return "Gallery White 浅色画廊"
        case .dark: return "Smoked Obsidian 黑曜暗色"
        }
    }
    var symbol: String {
        switch self {
        case .system: return "desktopcomputer"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// Clamped sRGB color triplet (`0...1`) used by AetherRoute v4.0's Quiet Luxury
/// "Color Study · Living Light in a Line" continuous chromatic interpolation engine.
struct AetherSRGB: Equatable, Sendable {
    let r: Double
    let g: Double
    let b: Double

    init(r: Double, g: Double, b: Double) {
        self.r = min(max(r, 0.0), 1.0)
        self.g = min(max(g, 0.0), 1.0)
        self.b = min(max(b, 0.0), 1.0)
    }

    init(hex: UInt32) {
        self.init(
            r: Double((hex >> 16) & 0xFF) / 255.0,
            g: Double((hex >> 8) & 0xFF) / 255.0,
            b: Double(hex & 0xFF) / 255.0
        )
    }

    func mixed(with other: AetherSRGB, by amount: Double) -> AetherSRGB {
        let t = min(max(amount, 0.0), 1.0)
        return AetherSRGB(
            r: r + (other.r - r) * t,
            g: g + (other.g - g) * t,
            b: b + (other.b - b) * t
        )
    }

    var relativeLuminance: Double {
        func linear(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    func contrastRatio(against other: AetherSRGB) -> Double {
        let l1 = relativeLuminance
        let l2 = other.relativeLuminance
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    /// Clamps luminance smoothly toward `anchor` so white foreground labels on prominent
    /// CTA buttons and active switches always maintain >= 4.8:1 WCAG contrast.
    func clampedMaxLuminance(_ maxLum: Double, toward anchor: AetherSRGB) -> AetherSRGB {
        guard relativeLuminance > maxLum else { return self }
        var lo = 0.0
        var hi = 1.0
        var best = anchor
        for _ in 0..<12 {
            let mid = (lo + hi) * 0.5
            let candidate = self.mixed(with: anchor, by: mid)
            if candidate.relativeLuminance <= maxLum {
                best = candidate
                hi = mid
            } else {
                lo = mid
            }
        }
        return best
    }

    func color(opacity: Double = 1.0) -> Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }

    func nsColor(alpha: Double = 1.0) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}

enum AppColorStudyPhase: String, CaseIterable, Identifiable, Sendable {
    case obsidian
    case pigment
    case silk

    var id: Self { self }

    var presetPosition: Double {
        switch self {
        case .obsidian: return 0.15
        case .pigment: return 0.50
        case .silk: return 0.82
        }
    }

    var title: String {
        switch self {
        case .obsidian: return "黑曜深矿"
        case .pigment: return "核心本色"
        case .silk: return "丝绸光晕"
        }
    }

    var detail: String {
        switch self {
        case .obsidian: return "深邃矿物基底"
        case .pigment: return "饱满主色阶"
        case .silk: return "通透竖纹微光"
        }
    }

    static func phase(for position: Double) -> AppColorStudyPhase {
        let p = min(max(position, 0.0), 1.0)
        if p < 0.32 { return .obsidian }
        if p < 0.68 { return .pigment }
        return .silk
    }
}

enum AppColorStudy: String, CaseIterable, Identifiable, Sendable {
    case classic
    case cashmereSand
    case velvetBordeaux
    case nordicFjord
    case smokedIris
    case amberDusk
    case champagneSlate
    case venetianClay
    case silverNoir
    case obsidianPine
    case kyotoMatcha

    static let defaultStyle: AppColorStudy = .classic
    static let spectrumStudies: [AppColorStudy] = [
        .cashmereSand, .velvetBordeaux, .nordicFjord, .smokedIris, .amberDusk,
        .champagneSlate, .venetianClay, .silverNoir, .obsidianPine, .kyotoMatcha,
    ]

    var id: String { rawValue }
    var isSpectrumTheme: Bool { self != .classic }

    var studyNumber: String {
        switch self {
        case .classic: return "00"
        case .cashmereSand: return "01"
        case .velvetBordeaux: return "02"
        case .nordicFjord: return "03"
        case .smokedIris: return "04"
        case .amberDusk: return "05"
        case .champagneSlate: return "06"
        case .venetianClay: return "07"
        case .silverNoir: return "08"
        case .obsidianPine: return "09"
        case .kyotoMatcha: return "10"
        }
    }

    var englishLead: String {
        switch self {
        case .classic: return "Pure"
        case .cashmereSand: return "Cashmere"
        case .velvetBordeaux: return "Velvet"
        case .nordicFjord: return "Nordic"
        case .smokedIris: return "Smoked"
        case .amberDusk: return "Amber"
        case .champagneSlate: return "Champagne"
        case .venetianClay: return "Venetian"
        case .silverNoir: return "Silver"
        case .obsidianPine: return "Obsidian"
        case .kyotoMatcha: return "Kyoto"
        }
    }

    var englishAccent: String {
        switch self {
        case .classic: return "Monochrome"
        case .cashmereSand: return "Sand"
        case .velvetBordeaux: return "Bordeaux"
        case .nordicFjord: return "Fjord"
        case .smokedIris: return "Iris"
        case .amberDusk: return "Dusk"
        case .champagneSlate: return "Slate"
        case .venetianClay: return "Clay"
        case .silverNoir: return "Noir"
        case .obsidianPine: return "Pine"
        case .kyotoMatcha: return "Matcha"
        }
    }

    var title: String {
        switch self {
        case .classic: return "纯净默认"
        case .cashmereSand: return "羊绒暖砂"
        case .velvetBordeaux: return "丝绒波尔多"
        case .nordicFjord: return "北欧峡湾"
        case .smokedIris: return "烟熏鸢尾"
        case .amberDusk: return "琥珀暮色"
        case .champagneSlate: return "香槟石板"
        case .venetianClay: return "威尼斯陶土"
        case .silverNoir: return "银灰玄墨"
        case .obsidianPine: return "黑曜松针"
        case .kyotoMatcha: return "京都抹茶"
        }
    }

    var subtitle: String {
        switch self {
        case .classic: return "纯净画廊白与黑曜暗色，无额外环境色染"
        case .cashmereSand: return "未漂白羊绒与温润石灰华砂石"
        case .velvetBordeaux: return "陈酿波尔多丝绒与淡玫瑰薄雾"
        case .nordicFjord: return "冰川石板水域与清冽峡湾冷雾"
        case .smokedIris: return "暮色烟熏鸢尾丝绸与炭李暗影"
        case .amberDusk: return "温润树脂琥珀与黄昏羊皮纸"
        case .champagneSlate: return "拉丝香槟钛金与暖调石灰岩"
        case .venetianClay: return "日光焙烧陶土灰泥与亚麻薄雾"
        case .silverNoir: return "烟熏矿物石板与画廊银灰雾气"
        case .obsidianPine: return "暗夜高山松针与青瓷山雾"
        case .kyotoMatcha: return "石磨宇治抹茶与暖调和纸"
        }
    }

    var tiers: (t1: AetherSRGB, t2: AetherSRGB, t3: AetherSRGB, t4: AetherSRGB) {
        switch self {
        case .classic:
            return (AetherSRGB(hex: 0xFFFFFF), AetherSRGB(hex: 0xEFEFF4), AetherSRGB(hex: 0x2C2C32), AetherSRGB(hex: 0x101013))
        case .cashmereSand:
            return (AetherSRGB(hex: 0xF6F1E9), AetherSRGB(hex: 0xDFD1BF), AetherSRGB(hex: 0x9D8C7A), AetherSRGB(hex: 0x2F2721))
        case .velvetBordeaux:
            return (AetherSRGB(hex: 0xF6ECEE), AetherSRGB(hex: 0xD5A7B1), AetherSRGB(hex: 0x7E3546), AetherSRGB(hex: 0x2A0E16))
        case .nordicFjord:
            return (AetherSRGB(hex: 0xEDF3F7), AetherSRGB(hex: 0xA3BED0), AetherSRGB(hex: 0x3A617E), AetherSRGB(hex: 0x0F1F2E))
        case .smokedIris:
            return (AetherSRGB(hex: 0xF2EEF6), AetherSRGB(hex: 0xC8BCD6), AetherSRGB(hex: 0x6D5B7E), AetherSRGB(hex: 0x22192B))
        case .amberDusk:
            return (AetherSRGB(hex: 0xFAF2E2), AetherSRGB(hex: 0xE4BE82), AetherSRGB(hex: 0xA66332), AetherSRGB(hex: 0x2C170C))
        case .champagneSlate:
            return (AetherSRGB(hex: 0xF9F5EB), AetherSRGB(hex: 0xE2D4B7), AetherSRGB(hex: 0x8B8780), AetherSRGB(hex: 0x242321))
        case .venetianClay:
            return (AetherSRGB(hex: 0xF8ECE4), AetherSRGB(hex: 0xDFB39E), AetherSRGB(hex: 0xA85848), AetherSRGB(hex: 0x3B1E1B))
        case .silverNoir:
            return (AetherSRGB(hex: 0xF5F5F3), AetherSRGB(hex: 0xC4C5C1), AetherSRGB(hex: 0x5A5C60), AetherSRGB(hex: 0x131416))
        case .obsidianPine:
            return (AetherSRGB(hex: 0xE8EFEA), AetherSRGB(hex: 0x8FA89B), AetherSRGB(hex: 0x1E4D45), AetherSRGB(hex: 0x0B1F1C))
        case .kyotoMatcha:
            return (AetherSRGB(hex: 0xF5F3E8), AetherSRGB(hex: 0xC9CFAF), AetherSRGB(hex: 0x68734A), AetherSRGB(hex: 0x252A18))
        }
    }

    var tierList: [AetherSRGB] {
        let t = tiers
        return [t.t1, t.t2, t.t3, t.t4]
    }
}

struct AetherColorStudySnapshot: Equatable, Sendable {
    var style: AppColorStudy
    var position: Double
    var isMotionEnabled: Bool = true

    static let defaultPosition: Double = 0.78
    static let `default` = AetherColorStudySnapshot(
        style: .classic,
        position: defaultPosition,
        isMotionEnabled: true
    )
}

struct AetherColorStudySample: Equatable, Sendable {
    let style: AppColorStudy
    let position: Double
    let isDark: Bool
    let waveFrontRatio: Double
    let opticsIntensity: Double
    let t1: AetherSRGB
    let t2: AetherSRGB
    let t3: AetherSRGB
    let t4: AetherSRGB
    let stageRGB: AetherSRGB
    let panelSolidRGB: AetherSRGB
    let panelHoverRGB: AetherSRGB
    let popoverCardRGB: AetherSRGB
    let backdropVeilRGB: AetherSRGB
    let chipSelectedRGB: AetherSRGB
    let chipSelectedOpacity: Double
    let chipStrokeRGB: AetherSRGB
    let chipStrokeOpacity: Double
    let prominentAccentRGB: AetherSRGB
    let pulsePrimaryRGB: AetherSRGB
    let pulseSecondaryRGB: AetherSRGB
    let primaryInkRGB: AetherSRGB
}

enum AetherColorStudySpectrum {
    static func sample(
        style: AppColorStudy,
        position: Double,
        isDark: Bool
    ) -> AetherColorStudySample {
        let p = min(max(position.isFinite ? position : AetherColorStudySnapshot.defaultPosition, 0.0), 1.0)
        let (t1, t2, t3, t4) = style.tiers
        let waveFrontRatio = 0.14 + 0.72 * p

        if style == .classic {
            if isDark {
                let stage = AetherSRGB(r: 16.0 / 255.0, g: 16.0 / 255.0, b: 19.0 / 255.0)
                let panel = AetherSRGB(r: 23.0 / 255.0, g: 26.0 / 255.0, b: 33.0 / 255.0)
                let hover = AetherSRGB(r: 36.0 / 255.0, g: 40.0 / 255.0, b: 49.0 / 255.0)
                let popover = AetherSRGB(r: 20.0 / 255.0, g: 23.0 / 255.0, b: 30.0 / 255.0)
                let veil = AetherSRGB(r: 10.0 / 255.0, g: 12.0 / 255.0, b: 16.0 / 255.0)
                let white = AetherSRGB(r: 1.0, g: 1.0, b: 1.0)
                let blue = AetherSRGB(r: 10.0 / 255.0, g: 132.0 / 255.0, b: 1.0)
                return AetherColorStudySample(
                    style: .classic, position: p, isDark: true,
                    waveFrontRatio: waveFrontRatio, opticsIntensity: 0.0,
                    t1: t1, t2: t2, t3: t3, t4: t4,
                    stageRGB: stage, panelSolidRGB: panel, panelHoverRGB: hover,
                    popoverCardRGB: popover, backdropVeilRGB: veil,
                    chipSelectedRGB: white, chipSelectedOpacity: 0.19,
                    chipStrokeRGB: white, chipStrokeOpacity: 0.22,
                    prominentAccentRGB: blue,
                    pulsePrimaryRGB: white,
                    pulseSecondaryRGB: AetherSRGB(r: 0.56, g: 0.56, b: 0.58),
                    primaryInkRGB: AetherSRGB(r: 0.96, g: 0.96, b: 0.97)
                )
            } else {
                let stage = AetherSRGB(r: 243.0 / 255.0, g: 243.0 / 255.0, b: 246.0 / 255.0)
                let white = AetherSRGB(r: 1.0, g: 1.0, b: 1.0)
                let popover = AetherSRGB(r: 248.0 / 255.0, g: 248.0 / 255.0, b: 251.0 / 255.0)
                let veil = AetherSRGB(r: 246.0 / 255.0, g: 247.0 / 255.0, b: 250.0 / 255.0)
                let ink = AetherSRGB(r: 22.0 / 255.0, g: 22.0 / 255.0, b: 26.0 / 255.0)
                let blue = AetherSRGB(r: 50.0 / 255.0, g: 145.0 / 255.0, b: 1.0)
                return AetherColorStudySample(
                    style: .classic, position: p, isDark: false,
                    waveFrontRatio: waveFrontRatio, opticsIntensity: 0.0,
                    t1: t1, t2: t2, t3: t3, t4: t4,
                    stageRGB: stage, panelSolidRGB: white, panelHoverRGB: white,
                    popoverCardRGB: popover, backdropVeilRGB: veil,
                    chipSelectedRGB: white, chipSelectedOpacity: 1.0,
                    chipStrokeRGB: AetherSRGB(r: 0, g: 0, b: 0), chipStrokeOpacity: 0.075,
                    prominentAccentRGB: blue,
                    pulsePrimaryRGB: ink,
                    pulseSecondaryRGB: AetherSRGB(r: 0.45, g: 0.45, b: 0.48),
                    primaryInkRGB: ink
                )
            }
        }

        let rawProminentCandidate = p <= 0.5
            ? t4.mixed(with: t3, by: 0.55 + 0.45 * (p / 0.5))
            : t3.mixed(with: t2, by: 0.28 * ((p - 0.5) / 0.5))
        let prominentAccentRGB = rawProminentCandidate.clampedMaxLuminance(0.165, toward: t4)
        let opticsIntensity = p <= 0.005 ? 0.0 : (0.34 + 0.66 * p)

        if isDark {
            let baseCharcoal = AetherSRGB(r: 13.0 / 255.0, g: 13.0 / 255.0, b: 16.0 / 255.0)
            let basePanel = AetherSRGB(r: 23.0 / 255.0, g: 25.0 / 255.0, b: 30.0 / 255.0)
            let baseHover = AetherSRGB(r: 34.0 / 255.0, g: 37.0 / 255.0, b: 44.0 / 255.0)
            let basePopover = AetherSRGB(r: 21.0 / 255.0, g: 23.0 / 255.0, b: 28.0 / 255.0)

            let stageTintTarget: AetherSRGB
            let panelTintTarget: AetherSRGB
            let chipRGB: AetherSRGB
            let pulsePrimary: AetherSRGB
            let pulseSecondary: AetherSRGB

            if p <= 0.5 {
                let u = p / 0.5
                stageTintTarget = t4.mixed(with: t3, by: 0.16 * u)
                panelTintTarget = t4.mixed(with: t3, by: 0.36 * u)
                chipRGB = t4.mixed(with: t3, by: 0.30 + 0.40 * u)
                pulsePrimary = t4.mixed(with: t3, by: 0.65 + 0.35 * u)
                pulseSecondary = t4.mixed(with: t3, by: 0.45 + 0.34 * u)
            } else {
                let u = (p - 0.5) / 0.5
                stageTintTarget = t4.mixed(with: t3, by: 0.16 + 0.16 * u)
                panelTintTarget = t4.mixed(with: t3, by: 0.36).mixed(with: t4.mixed(with: t2, by: 0.32), by: u)
                chipRGB = t4.mixed(with: t3, by: 0.70).mixed(with: t3.mixed(with: t2, by: 0.50), by: u)
                pulsePrimary = t3.mixed(with: t2.mixed(with: t1, by: 0.44), by: u)
                pulseSecondary = t4.mixed(with: t3, by: 0.79).mixed(with: t3.mixed(with: t2, by: 0.48), by: u)
            }

            let rawStageRGB = baseCharcoal.mixed(
                with: stageTintTarget,
                by: style == .silverNoir ? (0.16 + 0.12 * p) : (0.46 + 0.34 * p)
            )
            let stageRGB = rawStageRGB.clampedMaxLuminance(0.032, toward: baseCharcoal)
            let rawPanelRGB = basePanel.mixed(with: panelTintTarget, by: 0.48 + 0.38 * p)
            let panelSolidRGB = rawPanelRGB.clampedMaxLuminance(0.058, toward: basePanel)
            let panelHoverRGB = baseHover.mixed(with: panelTintTarget.mixed(with: t2, by: 0.16), by: 0.42 + 0.36 * p)
                .clampedMaxLuminance(0.076, toward: baseHover)
            let popoverCardRGB = basePopover.mixed(with: panelTintTarget, by: 0.46 + 0.36 * p)
                .clampedMaxLuminance(0.056, toward: basePopover)
            let backdropVeilRGB = AetherSRGB(r: 10.0 / 255.0, g: 12.0 / 255.0, b: 16.0 / 255.0)
                .mixed(with: stageTintTarget, by: 0.58 + 0.32 * p)
                .clampedMaxLuminance(0.038, toward: baseCharcoal)
            let chipStrokeRGB = chipRGB.mixed(with: t1, by: 0.46 + 0.22 * p)
            let primaryInkRGB = AetherSRGB(r: 245.0 / 255.0, g: 246.0 / 255.0, b: 248.0 / 255.0)
                .mixed(with: t1, by: 0.48)

            return AetherColorStudySample(
                style: style, position: p, isDark: true,
                waveFrontRatio: waveFrontRatio, opticsIntensity: opticsIntensity,
                t1: t1, t2: t2, t3: t3, t4: t4,
                stageRGB: stageRGB, panelSolidRGB: panelSolidRGB, panelHoverRGB: panelHoverRGB,
                popoverCardRGB: popoverCardRGB, backdropVeilRGB: backdropVeilRGB,
                chipSelectedRGB: chipRGB, chipSelectedOpacity: style == .silverNoir ? (0.20 + 0.06 * p) : (0.34 + 0.12 * p),
                chipStrokeRGB: chipStrokeRGB, chipStrokeOpacity: style == .silverNoir ? (0.24 + 0.06 * p) : (0.34 + 0.12 * p),
                prominentAccentRGB: prominentAccentRGB,
                pulsePrimaryRGB: pulsePrimary, pulseSecondaryRGB: pulseSecondary, primaryInkRGB: primaryInkRGB
            )
        } else {
            let basePaper = AetherSRGB(r: 243.0 / 255.0, g: 243.0 / 255.0, b: 246.0 / 255.0)
            let pureWhite = AetherSRGB(r: 1.0, g: 1.0, b: 1.0)
            let basePopover = AetherSRGB(r: 248.0 / 255.0, g: 248.0 / 255.0, b: 251.0 / 255.0)

            let stageRGB: AetherSRGB
            let panelSolidRGB: AetherSRGB
            let chipRGB: AetherSRGB
            let pulsePrimary: AetherSRGB
            let pulseSecondary: AetherSRGB

            if p <= 0.5 {
                let u = p / 0.5
                let lightTint = t1.mixed(with: t2, by: 0.08 * u)
                stageRGB = basePaper.mixed(with: lightTint, by: style == .silverNoir ? (0.25 + 0.25 * u) : (0.42 + 0.46 * u))
                panelSolidRGB = pureWhite.mixed(with: t1, by: 0.18 + 0.28 * u)
                chipRGB = pureWhite.mixed(with: t1, by: 0.35).mixed(with: t1.mixed(with: t2, by: 0.52), by: u)
                pulsePrimary = t4.mixed(with: t3, by: 0.25 + 0.75 * u)
                pulseSecondary = t3.mixed(with: t2, by: 0.58 - 0.18 * u)
            } else {
                let u = (p - 0.5) / 0.5
                let lightTint = t1.mixed(with: t2, by: 0.08 + 0.12 * u)
                stageRGB = basePaper.mixed(with: lightTint, by: style == .silverNoir ? (0.50 - 0.06 * u) : 0.88)
                panelSolidRGB = pureWhite.mixed(with: t1, by: 0.46).mixed(with: pureWhite.mixed(with: t1.mixed(with: t2, by: 0.26), by: 0.54), by: u)
                chipRGB = t1.mixed(with: t2, by: 0.52).mixed(with: t2.mixed(with: t3, by: 0.22), by: u)
                pulsePrimary = t3.mixed(with: t3.mixed(with: t2, by: 0.38), by: u)
                pulseSecondary = t3.mixed(with: t2, by: 0.40 + 0.26 * u)
            }

            let panelHoverRGB = panelSolidRGB.mixed(with: pureWhite, by: 0.55)
            let popoverCardRGB = basePopover.mixed(with: panelSolidRGB, by: 0.68)
            let backdropVeilRGB = AetherSRGB(r: 246.0 / 255.0, g: 247.0 / 255.0, b: 250.0 / 255.0)
                .mixed(with: stageRGB, by: 0.74)
            let chipStrokeRGB = t3.mixed(with: t4, by: 0.28)
            let primaryInkRGB = AetherSRGB(r: 19.0 / 255.0, g: 20.0 / 255.0, b: 23.0 / 255.0)
                .mixed(with: t4, by: 0.42)

            return AetherColorStudySample(
                style: style, position: p, isDark: false,
                waveFrontRatio: waveFrontRatio, opticsIntensity: opticsIntensity,
                t1: t1, t2: t2, t3: t3, t4: t4,
                stageRGB: stageRGB, panelSolidRGB: panelSolidRGB, panelHoverRGB: panelHoverRGB,
                popoverCardRGB: popoverCardRGB, backdropVeilRGB: backdropVeilRGB,
                chipSelectedRGB: chipRGB, chipSelectedOpacity: style == .silverNoir ? 0.94 : 0.88,
                chipStrokeRGB: chipStrokeRGB, chipStrokeOpacity: style == .silverNoir ? 0.14 : (0.18 + 0.10 * p),
                prominentAccentRGB: prominentAccentRGB,
                pulsePrimaryRGB: pulsePrimary, pulseSecondaryRGB: pulseSecondary, primaryInkRGB: primaryInkRGB
            )
        }
    }
}

enum AnimationStyle: String, CaseIterable, Identifiable {
    case vivid, subtle, reduced
    var id: String { rawValue }
    var title: String {
        switch self {
        case .vivid: return "灵动"
        case .subtle: return "柔和"
        case .reduced: return "精简"
        }
    }
    var subtitle: String {
        switch self {
        case .vivid: return "流动光晕、呼吸环与弹性过渡"
        case .subtle: return "轻量过渡动画，保留低频呼吸提示"
        case .reduced: return "最小化动态效果，极致省电与流畅"
        }
    }
    var allowsHoverScale: Bool { self == .vivid }
    var allowsAmbientMotion: Bool { self == .vivid }
    var allowsLivePulse: Bool { self != .reduced }

    func spring(reduceMotion: Bool) -> Animation? {
        guard !reduceMotion && self != .reduced else { return nil }
        return self == .vivid
            ? .spring(response: 0.34, dampingFraction: 0.78)
            : .easeInOut(duration: 0.22)
    }

    func quickSpring(reduceMotion: Bool) -> Animation? {
        guard !reduceMotion && self != .reduced else { return nil }
        return self == .vivid
            ? .spring(response: 0.26, dampingFraction: 0.82)
            : .easeOut(duration: 0.16)
    }

    func smooth(reduceMotion: Bool) -> Animation? {
        guard !reduceMotion && self != .reduced else { return nil }
        return self == .vivid
            ? .easeInOut(duration: 0.32)
            : .easeInOut(duration: 0.18)
    }
}

enum SourceCompatibilityMode: Equatable, Sendable {
    case checking
    case missingOriginal
    case verified
    case dynamicReady(offset: Int?)
    case incompatible(String)

    var canAdapt: Bool {
        switch self {
        case .verified, .dynamicReady: return true
        default: return false
        }
    }

    var shortBadge: String {
        switch self {
        case .checking: return "检测中"
        case .missingOriginal: return "缺少原版"
        case .verified: return "已验证"
        case .dynamicReady: return "自动适配"
        case .incompatible: return "不兼容"
        }
    }

    var statusLabel: String {
        switch self {
        case .checking: return "正在检测主实例"
        case .missingOriginal: return "需要官方原版"
        case .verified: return "已验证本机版本"
        case .dynamicReady: return "动态适配就绪"
        case .incompatible: return "结构不兼容"
        }
    }
}

enum InstanceViewMode: String, CaseIterable, Identifiable {
    case split, grid
    var id: String { rawValue }
    var title: String { self == .split ? "详情" : "网格" }
    var symbol: String { self == .split ? "sidebar.left" : "square.grid.2x2" }
}

enum SidebarDestination: Hashable {
    case all, running, activeTasks, unauthenticated, upgradable
    case account(String)
    case unauthenticatedAccounts
}

enum InstanceFilter: String, CaseIterable, Identifiable {
    case all, running, unauthenticated, upgradable
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return "全部"
        case .running: return "运行中"
        case .unauthenticated: return "未登录"
        case .upgradable: return "可升级"
        }
    }
}

enum TaskRunState: Equatable, Sendable {
    case stopped, idle, runningTask, stalled, needsAttention, error
    var label: String {
        switch self {
        case .stopped: return "未启动"
        case .idle: return "空闲就绪"
        case .runningTask: return "任务执行中"
        case .stalled: return "疑似挂起"
        case .needsAttention: return "等待确认"
        case .error: return "任务异常"
        }
    }
    var symbol: String {
        switch self {
        case .stopped: return "poweroff"
        case .idle: return "checkmark.circle.fill"
        case .runningTask: return "bolt.horizontal.circle.fill"
        case .stalled: return "clock.badge.exclamationmark.fill"
        case .needsAttention: return "bell.badge.fill"
        case .error: return "exclamationmark.triangle.fill"
        }
    }
    var isActiveTask: Bool {
        self == .runningTask || self == .stalled || self == .needsAttention
    }
}

struct InstanceActivity: Equatable, Sendable {
    var state: TaskRunState = .stopped
    var currentAction: String = "点击缩略图启动实例"
    var workspace: String = ""
    var lastUpdatedLabel: String = ""
    var stepIndex: Int = 0
    var latestConversationID: String = ""
    static let stopped = InstanceActivity(state: .stopped, currentAction: "点击缩略图启动实例", workspace: "", lastUpdatedLabel: "")
}

struct InstanceAccountInfo: Equatable, Sendable {
    var email: String = ""
    var isLoggedIn: Bool = false
    static let unauthenticated = InstanceAccountInfo(email: "", isLoggedIn: false)
    func displayEmail(masked: Bool) -> String { masked ? AccountDetector.maskEmail(email) : email }
}

struct InstanceDiskUsage: Equatable, Sendable {
    var profileBytes: Int64 = 0
    var userDataBytes: Int64 = 0
    var appBundleBytes: Int64 = 0
    var totalDataBytes: Int64 { profileBytes + userDataBytes }
    var formattedProfile: String { Self.formatBytes(profileBytes) }
    var formattedUserData: String { Self.formatBytes(userDataBytes) }
    var formattedAppBundle: String { Self.formatBytes(appBundleBytes) }
    var formattedTotalData: String { Self.formatBytes(totalDataBytes) }

    static func formatBytes(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "0 B" }
        let kb = Double(bytes) / 1024.0
        let mb = kb / 1024.0
        let gb = mb / 1024.0
        if gb >= 1.0 { return String(format: "%.2f GB", gb) }
        if mb >= 1.0 { return String(format: "%.1f MB", mb) }
        if kb >= 1.0 { return "\(Int(kb)) KB" }
        return "\(bytes) B"
    }
}

struct InstanceResourceMetric: Equatable, Sendable {
    var cpuPercent: Double = 0.0
    var rssBytes: Int64 = 0
    var processCount: Int = 0

    var cpuLabel: String {
        cpuPercent < 0.8 ? "0.0%" : String(format: "%.1f%%", (cpuPercent * 2.0).rounded() / 2.0)
    }
    var memoryLabel: String {
        guard rssBytes > 0 else { return "0 MB" }
        let mb = Double(rssBytes) / (1024.0 * 1024.0)
        return mb >= 1024 ? String(format: "%.2f GB", mb / 1024.0) : "\(max(1, (Int(mb) / 4) * 4)) MB"
    }
    var compactLabel: String { "\(cpuLabel) · \(memoryLabel)" }

    static func == (lhs: InstanceResourceMetric, rhs: InstanceResourceMetric) -> Bool {
        (lhs.processCount == 0) == (rhs.processCount == 0) &&
        abs(lhs.processCount - rhs.processCount) <= 1 &&
        lhs.memoryLabel == rhs.memoryLabel &&
        lhs.cpuLabel == rhs.cpuLabel &&
        (lhs.cpuPercent > 15) == (rhs.cpuPercent > 15)
    }
}

struct ManagedInstance: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let path: URL
    let bundleID: String
    let version: String
    let index: Int
    let running: Bool
    let isHidden: Bool
    let needsPatchRefresh: Bool

    init(id: String, name: String, path: URL, bundleID: String, version: String, index: Int, running: Bool, isHidden: Bool, needsPatchRefresh: Bool = false) {
        self.id = id
        self.name = name
        self.path = path
        self.bundleID = bundleID
        self.version = version
        self.index = index
        self.running = running
        self.isHidden = isHidden
        self.needsPatchRefresh = needsPatchRefresh
    }

    var isOriginal: Bool { bundleID == "com.google.antigravity" }
    var badgeLabel: String { isOriginal ? "MAIN 01" : String(format: "#%02d", index) }
    var profile: String { isOriginal ? "~/.gemini" : "~/.gemini-\(max(index - 1, 1))" }
    var profileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(isOriginal ? ".gemini" : ".gemini-\(max(index - 1, 1))")
    }
    var userDataURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support").appendingPathComponent(isOriginal ? "Antigravity" : name)
    }
    var logsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs").appendingPathComponent(isOriginal ? "Antigravity" : name)
    }
    var callbackScheme: String {
        if isOriginal { return "antigravity" }
        if bundleID.hasPrefix("local.antigravity.instance") || index >= 8 { return "antigravity-\(index)" }
        let parts = name.split(separator: " ", maxSplits: 1)
        return parts.count > 1 ? "antigravity-\(parts[1].lowercased())" : "antigravity-\(index)"
    }
}

struct SourceReleaseNotes: Decodable, Identifiable, Sendable {
    let version: String
    let highlights: [String]
    var id: String { version }

    static let bundled: [SourceReleaseNotes] = {
        guard let url = Bundle.main.url(forResource: "source_release_notes", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let notes = try? JSONDecoder().decode([SourceReleaseNotes].self, from: data) else { return [] }
        return notes
    }()
}

struct UpgradeRequest: Identifiable {
    let id = UUID()
    let instances: [ManagedInstance]
    let force: Bool

    init(instances: [ManagedInstance], force: Bool = false) {
        self.instances = instances
        self.force = force
    }
}

extension Notification.Name {
    static let openMainWindowRequested = Notification.Name("openMainWindowRequested")
    static let openCreateInstanceRequested = Notification.Name("openCreateInstanceRequested")
    static let openSettingsRequested = Notification.Name("openSettingsRequested")
    static let focusSearchRequested = Notification.Name("focusSearchRequested")
    static let refreshInstancesRequested = Notification.Name("refreshInstancesRequested")
    static let selectPreviousInstanceRequested = Notification.Name("selectPreviousInstanceRequested")
    static let selectNextInstanceRequested = Notification.Name("selectNextInstanceRequested")
    static let openSelectedInstanceRequested = Notification.Name("openSelectedInstanceRequested")
}
