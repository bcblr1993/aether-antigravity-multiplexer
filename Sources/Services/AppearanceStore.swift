import AppKit
import Foundation
import SwiftUI

/// Dedicated observable store for appearance, Color Study, transparency, and motion state.
/// Isolates high-frequency slider/scrubbing updates from `InstanceStore` and `StatusBarController`,
/// debounces continuous disk writes, and synchronizes `NSApplication.shared.appearance`.
@MainActor
final class AppearanceStore: ObservableObject {
    static let shared = AppearanceStore()

    @Published var appTheme: AppTheme {
        didSet {
            guard oldValue != appTheme else { return }
            UserDefaults.standard.set(appTheme.rawValue, forKey: "appTheme")
            applyApplicationAppearance()
        }
    }

    @Published var colorStudy: AppColorStudy {
        didSet {
            guard oldValue != colorStudy else { return }
            UserDefaults.standard.set(colorStudy.rawValue, forKey: "aetherColorStudy")
        }
    }

    @Published var colorStudyPosition: Double {
        didSet {
            let clamped = min(max(colorStudyPosition, 0.0), 1.0)
            if clamped != colorStudyPosition {
                colorStudyPosition = clamped
                return
            }
            guard abs(oldValue - clamped) > 0.0001 else { return }
            schedulePersistPosition(clamped)
        }
    }

    @Published var livingMotionEnabled: Bool {
        didSet {
            guard oldValue != livingMotionEnabled else { return }
            UserDefaults.standard.set(livingMotionEnabled, forKey: "aetherLivingMotionEnabled")
        }
    }

    @Published var windowTransparency: Double {
        didSet {
            let clamped = min(max(windowTransparency, 0.0), 1.0)
            if clamped != windowTransparency {
                windowTransparency = clamped
                return
            }
            guard abs(oldValue - clamped) > 0.0001 else { return }
            schedulePersistTransparency(clamped)
        }
    }

    @Published var animationStyle: AnimationStyle {
        didSet {
            guard oldValue != animationStyle else { return }
            UserDefaults.standard.set(animationStyle.rawValue, forKey: "animationStyle")
        }
    }

    @Published var isMiniMode: Bool {
        didSet {
            guard oldValue != isMiniMode else { return }
            UserDefaults.standard.set(isMiniMode, forKey: "aetherIsMiniMode")
        }
    }

    @Published var miniAlwaysOnTop: Bool {
        didSet {
            guard oldValue != miniAlwaysOnTop else { return }
            UserDefaults.standard.set(miniAlwaysOnTop, forKey: "aetherMiniAlwaysOnTop")
        }
    }

    private var positionPersistTask: Task<Void, Never>?
    private var transparencyPersistTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.appTheme = AppTheme(rawValue: defaults.string(forKey: "appTheme") ?? "") ?? .system
        self.colorStudy = AppColorStudy(rawValue: defaults.string(forKey: "aetherColorStudy") ?? "") ?? .classic
        if defaults.object(forKey: "aetherColorStudyPosition") != nil {
            self.colorStudyPosition = min(max(defaults.double(forKey: "aetherColorStudyPosition"), 0.0), 1.0)
        } else {
            self.colorStudyPosition = AetherColorStudySnapshot.defaultPosition
        }
        self.livingMotionEnabled = defaults.object(forKey: "aetherLivingMotionEnabled") as? Bool ?? true
        if defaults.object(forKey: "aetherWindowTransparency") != nil {
            self.windowTransparency = min(max(defaults.double(forKey: "aetherWindowTransparency"), 0.0), 1.0)
        } else {
            self.windowTransparency = 0.35
        }
        self.animationStyle = AnimationStyle(rawValue: defaults.string(forKey: "animationStyle") ?? "") ?? .vivid
        self.isMiniMode = defaults.object(forKey: "aetherIsMiniMode") as? Bool ?? false
        self.miniAlwaysOnTop = defaults.object(forKey: "aetherMiniAlwaysOnTop") as? Bool ?? true
        applyApplicationAppearance()
    }

    var colorStudySnapshot: AetherColorStudySnapshot {
        AetherColorStudySnapshot(style: colorStudy, position: colorStudyPosition, isMotionEnabled: livingMotionEnabled)
    }

    var isColorStudyDefault: Bool {
        colorStudy == .classic && abs(colorStudyPosition - AetherColorStudySnapshot.defaultPosition) < 0.005 && livingMotionEnabled
    }

    var resolvedNSAppearance: NSAppearance? {
        switch appTheme {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    func applyApplicationAppearance() {
        let resolved = resolvedNSAppearance
        NSApplication.shared.appearance = resolved
        for window in NSApplication.shared.windows {
            let className = String(describing: type(of: window))
            if className.contains("StatusBar") { continue }
            window.appearance = resolved
        }
    }

    func resetColorStudyToDefault() {
        colorStudy = .classic
        colorStudyPosition = AetherColorStudySnapshot.defaultPosition
        livingMotionEnabled = true
    }

    func resolvePalette(systemScheme: ColorScheme) -> TahoePalette {
        TahoePalette.resolve(
            theme: appTheme,
            colorStudy: colorStudySnapshot,
            windowTransparency: windowTransparency,
            systemScheme: systemScheme
        )
    }

    private func schedulePersistPosition(_ value: Double) {
        positionPersistTask?.cancel()
        positionPersistTask = Task {
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled else { return }
            UserDefaults.standard.set(value, forKey: "aetherColorStudyPosition")
        }
    }

    private func schedulePersistTransparency(_ value: Double) {
        transparencyPersistTask?.cancel()
        transparencyPersistTask = Task {
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled else { return }
            UserDefaults.standard.set(value, forKey: "aetherWindowTransparency")
        }
    }
}
