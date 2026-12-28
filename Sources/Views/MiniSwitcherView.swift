import AppKit
import Combine
import SwiftUI

enum MiniDialGeometry: Equatable {
    case full360, edgeRight180, edgeLeft180, edgeTop180, edgeBottom180
    case cornerTL110, cornerTR110, cornerBL110, cornerBR110

    var arcSpec: (startDeg: Double, spanDeg: Double) {
        switch self {
        case .full360: return (-90, 360)
        case .edgeRight180: return (90, 180)
        case .edgeLeft180: return (-90, 180)
        case .edgeTop180: return (0, 180)
        case .edgeBottom180: return (180, 180)
        case .cornerBR110: return (170, 110)
        case .cornerTR110: return (80, 110)
        case .cornerTL110: return (-10, 110)
        case .cornerBL110: return (-100, 110)
        }
    }

    static func detect(center: CGPoint, in visible: NSRect) -> MiniDialGeometry {
        let m: CGFloat = 115
        let nearL = center.x < visible.minX + m, nearR = center.x > visible.maxX - m
        let nearT = center.y > visible.maxY - m, nearB = center.y < visible.minY + m
        if nearR && nearB { return .cornerBR110 }
        if nearR && nearT { return .cornerTR110 }
        if nearL && nearT { return .cornerTL110 }
        if nearL && nearB { return .cornerBL110 }
        if nearR { return .edgeRight180 }
        if nearL { return .edgeLeft180 }
        if nearT { return .edgeTop180 }
        if nearB { return .edgeBottom180 }
        return .full360
    }

    func sliceIndex(dx: CGFloat, dy: CGFloat, count: Int) -> Int? {
        guard count > 0 else { return nil }
        let (startDeg, spanDeg) = arcSpec
        var deg = atan2(Double(dy), Double(dx)) * 180.0 / .pi
        while deg < startDeg { deg += 360.0 }
        while deg >= startDeg + 360.0 { deg -= 360.0 }
        guard deg <= startDeg + spanDeg else { return nil }
        return min(count - 1, Int((deg - startDeg) / (spanDeg / Double(count))))
    }
}

@MainActor
final class MiniDialState: ObservableObject {
    @Published var isExpanded = false
    @Published var hoveredID: String?
    @Published var geometry: MiniDialGeometry = .full360
    @Published var pulseToken = 0
    var isDragging = false
    private var hoverInTask: Task<Void, Never>?
    private var hoverOutTask: Task<Void, Never>?

    func scheduleExpand() {
        hoverOutTask?.cancel(); hoverOutTask = nil
        guard !isExpanded, hoverInTask == nil else { return }
        hoverInTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 50_000_000)
            guard !Task.isCancelled, let self else { return }
            self.hoverInTask = nil
            let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            withAnimation(reduce ? nil : .spring(response: 0.28, dampingFraction: 0.72)) { self.isExpanded = true }
        }
    }

    func cancelExpand() { hoverInTask?.cancel(); hoverInTask = nil }
    func cancelCollapse() { hoverOutTask?.cancel(); hoverOutTask = nil }

    func scheduleCollapse(immediate: Bool = false) {
        hoverInTask?.cancel(); hoverInTask = nil
        guard isExpanded, !isDragging else { return }
        hoverOutTask?.cancel()
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if immediate {
            hoverOutTask = nil; hoveredID = nil
            withAnimation(reduce ? nil : .easeInOut(duration: 0.17)) { isExpanded = false }
            return
        }
        hoverOutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled, let self, !self.isDragging else { return }
            self.hoverOutTask = nil; self.hoveredID = nil
            withAnimation(reduce ? nil : .easeInOut(duration: 0.17)) { self.isExpanded = false }
        }
    }
}

private final class MiniDialPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

private final class MiniDialContainerView: NSView {
    weak var dialState: MiniDialState?
    weak var store: InstanceStore?
    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let dialState, let store else { return nil }
        let local = superview.map { convert(point, from: $0) } ?? point
        let dx = local.x - bounds.midX, dy = bounds.midY - local.y
        let dist = hypot(dx, dy)
        if !dialState.isExpanded { return dist <= 34 ? super.hitTest(point) : nil }
        if dist <= 48 { return super.hitTest(point) }
        if dist <= 144, dialState.geometry.sliceIndex(dx: dx, dy: dy, count: store.instances.count) != nil {
            return super.hitTest(point)
        }
        return nil
    }

    override func mouseMoved(with event: NSEvent) {
        guard let dialState, let store, !dialState.isDragging else { return }
        let local = convert(event.locationInWindow, from: nil)
        let dx = local.x - bounds.midX, dy = bounds.midY - local.y
        let dist = hypot(dx, dy)
        if !dialState.isExpanded {
            if dist <= 34 { dialState.scheduleExpand() } else { dialState.cancelExpand() }
            return
        }
        if dist <= 48 {
            dialState.cancelCollapse()
            if dialState.hoveredID != nil { dialState.hoveredID = nil }
        } else if dist <= 144, let idx = dialState.geometry.sliceIndex(dx: dx, dy: dy, count: store.instances.count) {
            dialState.cancelCollapse()
            let id = store.instances[idx].id
            if dialState.hoveredID != id { dialState.hoveredID = id }
        } else {
            dialState.hoveredID = nil
            dialState.scheduleCollapse()
        }
    }

    override func mouseExited(with event: NSEvent) {
        guard let dialState, !dialState.isDragging else { return }
        dialState.hoveredID = nil
        dialState.scheduleCollapse()
    }
}

@MainActor
final class MiniDialPanelController {
    static let shared = MiniDialPanelController()
    private static let frameKey = "aetherMiniDialCenter"
    private let panelSize: CGFloat = 296
    private let dialState = MiniDialState()
    private var panel: MiniDialPanel?
    private weak var store: InstanceStore?
    private weak var appearance: AppearanceStore?
    private var cancellables = Set<AnyCancellable>()
    private var isBound = false

    func bind(store: InstanceStore, appearance: AppearanceStore) {
        self.store = store; self.appearance = appearance
        guard !isBound else { return }
        isBound = true
        appearance.$isMiniMode.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.syncVisibility() }.store(in: &cancellables)
        appearance.$miniAlwaysOnTop.receive(on: DispatchQueue.main).sink { [weak self] top in self?.panel?.level = top ? .floating : .normal }.store(in: &cancellables)
        appearance.$appTheme.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.panel?.appearance = self?.appearance?.resolvedNSAppearance }.store(in: &cancellables)
        DispatchQueue.main.async { [weak self] in self?.syncVisibility() }
    }

    func syncVisibility() {
        guard let store, let appearance else { return }
        if appearance.isMiniMode {
            ensurePanel(store: store, appearance: appearance).orderFrontRegardless()
            for w in NSApp.windows where !(w is NSPanel) && !w.isSheet && w.canBecomeMain { w.orderOut(nil) }
        } else {
            dialState.scheduleCollapse(immediate: true)
            panel?.orderOut(nil)
        }
    }

    private func ensurePanel(store: InstanceStore, appearance: AppearanceStore) -> MiniDialPanel {
        if let panel {
            panel.level = appearance.miniAlwaysOnTop ? .floating : .normal
            panel.appearance = appearance.resolvedNSAppearance
            return panel
        }
        let rect = NSRect(x: 0, y: 0, width: panelSize, height: panelSize)
        let p = MiniDialPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.isReleasedWhenClosed = false
        p.level = appearance.miniAlwaysOnTop ? .floating : .normal
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.acceptsMouseMovedEvents = true; p.appearance = appearance.resolvedNSAppearance

        let container = MiniDialContainerView(frame: rect)
        container.dialState = dialState; container.store = store
        let hosting = FirstMouseHostingView(rootView: MiniSwitcherView(store: store, appearance: appearance, dialState: dialState))
        hosting.frame = rect; hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting); p.contentView = container
        panel = p

        let vis = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let saved = UserDefaults.standard.string(forKey: Self.frameKey).map { NSPointFromString($0) }
        movePanel(center: saved ?? CGPoint(x: vis.maxX - 88, y: vis.midY), persist: false)
        return p
    }

    func movePanel(center: CGPoint, persist: Bool) {
        guard let panel else { return }
        let vis = (NSScreen.screens.first(where: { $0.visibleFrame.contains(center) }) ?? panel.screen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let safe = vis.insetBy(dx: 34, dy: 34)
        let c = CGPoint(x: min(max(center.x, safe.minX), safe.maxX), y: min(max(center.y, safe.minY), safe.maxY))
        panel.setFrameOrigin(NSPoint(x: c.x - panelSize * 0.5, y: c.y - panelSize * 0.5))
        let nextGeo = MiniDialGeometry.detect(center: c, in: vis)
        if dialState.geometry != nextGeo { dialState.geometry = nextGeo }
        if persist { UserDefaults.standard.set(NSStringFromPoint(c), forKey: Self.frameKey) }
    }

    func resetPosition() {
        UserDefaults.standard.removeObject(forKey: Self.frameKey)
        let vis = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        movePanel(center: CGPoint(x: vis.maxX - 88, y: vis.midY), persist: true)
    }
}

struct RadialWedgeShape: Shape {
    var innerRadius: CGFloat; var outerRadius: CGFloat; var startDeg: Double; var endDeg: Double
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        p.addArc(center: c, radius: outerRadius, startAngle: .degrees(startDeg), endAngle: .degrees(endDeg), clockwise: false)
        p.addArc(center: c, radius: innerRadius, startAngle: .degrees(endDeg), endAngle: .degrees(startDeg), clockwise: true)
        p.closeSubpath()
        return p
    }
}

struct MiniSwitcherView: View {
    @ObservedObject var store: InstanceStore
    @ObservedObject var appearance: AppearanceStore
    @ObservedObject var dialState: MiniDialState
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulseScale: CGFloat = 0.5
    @State private var pulseOpacity: Double = 0

    private var palette: TahoePalette { appearance.resolvePalette(systemScheme: systemScheme) }
    private var activeItem: ManagedInstance? {
        store.instances.first(where: { $0.id == dialState.hoveredID })
            ?? store.instances.first(where: { $0.bundleID == store.activeInstanceBundleID })
            ?? store.instances.first
    }

    var body: some View {
        let items = store.instances
        let count = max(1, items.count)
        let (startDeg, spanDeg) = dialState.geometry.arcSpec
        let step = spanDeg / Double(count)
        ZStack {
            Circle().stroke(palette.accentPrimary, lineWidth: 2).frame(width: 72, height: 72)
                .scaleEffect(pulseScale).opacity(pulseOpacity).allowsHitTesting(false)

            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                let s = startDeg + Double(idx) * step + 1.2, e = s + step - 2.4, mid = (s + e) * 0.5
                let rad = mid * .pi / 180.0
                let isHov = dialState.hoveredID == item.id
                let isAct = store.activeInstanceBundleID == item.bundleID && item.running && !item.isHidden
                let actState = store.activity(for: item).state
                let statusCol = palette.statusColor(running: item.running, state: actState)
                ZStack {
                    RadialWedgeShape(innerRadius: 50, outerRadius: 132, startDeg: s, endDeg: e)
                        .fill(isHov ? palette.accentPrimary.opacity(0.42) : (isAct ? palette.accentPrimary.opacity(0.20) : palette.panelFill.opacity(0.92)))
                        .overlay(RadialWedgeShape(innerRadius: 50, outerRadius: 132, startDeg: s, endDeg: e)
                            .fill(LinearGradient(colors: [Color.white.opacity(isHov ? 0.22 : 0.10), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)))
                        .overlay(RadialWedgeShape(innerRadius: 50, outerRadius: 132, startDeg: s, endDeg: e)
                            .stroke(isHov ? palette.accentPrimary : ((isAct || (item.running && actState.isActiveTask)) ? statusCol : palette.hairline), lineWidth: (isHov || (item.running && actState.isActiveTask)) ? 1.5 : 0.8))
                    Text(String(format: "#%02d", item.index)).font(.system(size: 11.5, weight: (isHov || isAct) ? .bold : .medium, design: .monospaced)).monospacedDigit()
                        .foregroundStyle(palette.primaryText).offset(x: CGFloat(cos(rad)) * 91, y: CGFloat(sin(rad)) * 91)
                    Circle().fill(statusCol).frame(width: 6.5, height: 6.5).offset(x: CGFloat(cos(rad)) * 116, y: CGFloat(sin(rad)) * 116)
                }
                .contentShape(RadialWedgeShape(innerRadius: 50, outerRadius: 132, startDeg: s, endDeg: e))
                .offset(x: (isHov && !reduceMotion) ? CGFloat(cos(rad)) * 7 : 0, y: (isHov && !reduceMotion) ? CGFloat(sin(rad)) * 7 : 0)
                .scaleEffect(dialState.isExpanded ? ((isHov && !reduceMotion) ? 1.03 : 1.0) : (reduceMotion ? 0.92 : 0.32))
                .rotationEffect(.degrees((dialState.isExpanded || reduceMotion) ? 0 : -14))
                .opacity(dialState.isExpanded ? (item.running || isHov ? 1 : 0.78) : 0)
                .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.74).delay(dialState.isExpanded ? Double(idx) * 0.018 : Double(count - 1 - idx) * 0.012), value: dialState.isExpanded)
                .animation(reduceMotion ? nil : .spring(response: 0.16, dampingFraction: 0.78), value: isHov)
                .onTapGesture {
                    dialState.pulseToken += 1
                    store.open(item)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { dialState.scheduleCollapse(immediate: true) }
                }
            }

            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                let aStep = 360.0 / Double(count), gap = count == 1 ? 0.0 : 7.0
                let s = -90.0 + Double(idx) * aStep + gap * 0.5, e = s + aStep - gap
                let isAct = store.activeInstanceBundleID == item.bundleID && item.running && !item.isHidden
                Path { $0.addArc(center: CGPoint(x: 148, y: 148), radius: 31.5, startAngle: .degrees(s), endAngle: .degrees(e), clockwise: false) }
                    .stroke(palette.statusColor(running: item.running, state: store.activity(for: item).state), style: StrokeStyle(lineWidth: isAct ? 3.4 : 2.1, lineCap: .round))
                    .opacity(dialState.isExpanded ? 0 : (isAct ? 1 : 0.68)).allowsHitTesting(false)
            }

            centerHub(items: items)
        }
        .frame(width: 296, height: 296)
        .preferredColorScheme(appearance.appTheme.colorScheme)
        .onChange(of: dialState.pulseToken) { _ in
            guard !reduceMotion else { return }
            pulseScale = 0.5; pulseOpacity = 0.85
            withAnimation(.easeOut(duration: 0.28)) { pulseScale = 2.1; pulseOpacity = 0 }
        }
    }

    private func centerHub(items: [ManagedInstance]) -> some View {
        let act = activeItem
        let actColor = act.map { palette.statusColor(running: $0.running, state: store.activity(for: $0).state) } ?? palette.tertiaryText
        return ZStack {
            Circle().fill(palette.panelFill.opacity(0.95)).overlay(Circle().stroke(palette.hairline, lineWidth: 1))
                .shadow(color: .black.opacity(0.36), radius: 14, y: 6)
            VStack(spacing: 3) {
                Text(act.map { String(format: "%02d", $0.index) } ?? "—").font(.system(size: 16, weight: .bold, design: .monospaced)).monospacedDigit().foregroundStyle(palette.primaryText)
                HStack(spacing: 2.5) {
                    ForEach(Array(items.prefix(6))) { item in
                        Circle().fill(palette.statusColor(running: item.running, state: store.activity(for: item).state))
                            .frame(width: 4, height: 4).opacity(store.activeInstanceBundleID == item.bundleID ? 1 : 0.45)
                    }
                }
            }.scaleEffect(1.62).opacity(dialState.isExpanded ? 0 : 1)

            VStack(spacing: 2) {
                if let act {
                    let metricText = act.running ? store.metric(for: act).cpuLabel : "v\(act.version)"
                    Text(store.globalHotkeysEnabled && act.index <= 9 ? "⌥\(act.index) · \(metricText)" : metricText)
                        .font(.system(size: 9.5, design: .monospaced)).monospacedDigit().foregroundStyle(palette.secondaryText)
                    Text(store.displayTitle(for: act).replacingOccurrences(of: "Antigravity ", with: ""))
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(palette.primaryText).lineLimit(1)
                    Text(act.running ? (act.isHidden ? "已收起" : store.activity(for: act).state.label) : "未启动")
                        .font(.system(size: 9.5, weight: .medium)).foregroundStyle(actColor)
                }
                HStack(spacing: 4) {
                    Button("收起") { store.collapseAllToMonitorWall() }.buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: .medium)).padding(.horizontal, 5).padding(.vertical, 2)
                        .background(palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    Button("主窗") { appearance.isMiniMode = false; StatusBarController.shared.openMainWindowAction() }.buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: .medium)).padding(.horizontal, 5).padding(.vertical, 2)
                        .background(palette.instrumentChipTrack, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }.padding(.top, 2)
            }.padding(.horizontal, 6).opacity(dialState.isExpanded ? 1 : 0)
        }
        .frame(width: 92, height: 92)
        .scaleEffect(dialState.isExpanded ? 1.0 : 0.61)
        .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.74), value: dialState.isExpanded)
        .gesture(DragGesture(minimumDistance: 6).onChanged { _ in
            dialState.isDragging = true
            MiniDialPanelController.shared.movePanel(center: NSEvent.mouseLocation, persist: false)
        }.onEnded { _ in
            dialState.isDragging = false
            MiniDialPanelController.shared.movePanel(center: NSEvent.mouseLocation, persist: true)
        })
        .contextMenu {
            Button("展开完整窗口 (⌘⇧M)") { appearance.isMiniMode = false; StatusBarController.shared.openMainWindowAction() }
            Button("新建分身实例…") {
                appearance.isMiniMode = false; StatusBarController.shared.openMainWindowAction()
                NotificationCenter.default.post(name: .openCreateInstanceRequested, object: nil)
            }
            Button("收起全部窗口 (⌥0)") { store.collapseAllToMonitorWall() }
            if store.runningCloneCount > 0 {
                Button("安全退出所有分身 (\(store.runningCloneCount))") { store.quitAllClones() }
            }
            Divider()
            Button(appearance.miniAlwaysOnTop ? "取消置顶悬浮" : "置顶悬浮") { appearance.miniAlwaysOnTop.toggle() }
            Button("重置圆环位置") { MiniDialPanelController.shared.resetPosition() }
        }
    }
}
