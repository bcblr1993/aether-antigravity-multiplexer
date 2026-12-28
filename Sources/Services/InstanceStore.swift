import AppKit
import Foundation
import SwiftUI
import UserNotifications

final class AppNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = AppNotificationDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .badge])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        if let targetBundle = (info["bundleID"] as? String) ?? (info["instanceID"] as? String) {
            Task { @MainActor in InstanceStore.current?.openInstance(byBundleID: targetBundle) }
        }
        completionHandler()
    }
}

@MainActor
final class InstanceStore: ObservableObject {
    static weak var current: InstanceStore?

    @Published var instances: [ManagedInstance] = []
    @Published var activities: [String: InstanceActivity] = [:]
    @Published var accounts: [String: InstanceAccountInfo] = [:]
    @Published private(set) var metricHistory: [String: [InstanceResourceMetric]] = [:]
    @Published var resourceMetrics: [String: InstanceResourceMetric] = [:]
    @Published var diskUsages: [String: InstanceDiskUsage] = [:]

    @Published var aliases: [String: String] {
        didSet { UserDefaults.standard.set(aliases, forKey: "instanceAliases") }
    }
    @Published var viewMode: InstanceViewMode {
        didSet { UserDefaults.standard.set(viewMode.rawValue, forKey: "instanceViewMode") }
    }
    @Published var sortOrder: InstanceSortOrder {
        didSet { UserDefaults.standard.set(sortOrder.rawValue, forKey: "instanceSortOrder") }
    }
    @Published var maskAccountEmails: Bool {
        didSet { UserDefaults.standard.set(maskAccountEmails, forKey: "maskAccountEmails") }
    }
    @Published var globalHotkeysEnabled: Bool {
        didSet {
            UserDefaults.standard.set(globalHotkeysEnabled, forKey: "globalHotkeysEnabled")
            if globalHotkeysEnabled { GlobalHotKeyManager.shared.register() } else { GlobalHotKeyManager.shared.unregister() }
        }
    }
    @Published var notificationsEnabled: Bool {
        didSet { UserDefaults.standard.set(notificationsEnabled, forKey: "notificationsEnabled") }
    }
    @Published var dockVisibleInstanceIDs: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(dockVisibleInstanceIDs).sorted(), forKey: "dockVisibleInstanceIDs")
            syncAppStorageSettings(for: instances)
        }
    }

    @Published var sourceVersion: String = "—"
    @Published var compatibility: String = "检查中"
    @Published var sourceCompatibilityMode: SourceCompatibilityMode = .checking
    @Published var sourceCompatibilityDetail: String = ""
    @Published var lastProbeDiagnosticJSON: String = ""
    @Published var detectedBypassOffset: Int? = nil
    @Published var busy: Bool = false
    @Published var operationProgress: Double? = nil
    @Published var operationStage: String = ""
    @Published var output: String = ""
    @Published var error: String? = nil
    @Published var activeInstanceBundleID: String?

    var openMainWindowHandler: (() -> Void)?

    private let supportedVersions: Set<String> = {
        guard let url = Bundle.main.url(forResource: "compatibility", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let records = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        return Set(records.keys)
    }()
    private let ordinalWords = ["Second": 2, "Third": 3, "Fourth": 4, "Fifth": 5, "Sixth": 6, "Seventh": 7, "Eighth": 8, "Ninth": 9, "Tenth": 10, "Eleventh": 11, "Twelfth": 12]
    private var localNetworkVerifiedBundles = Set<String>()
    private var lastOpenTime: [String: Date] = [:]
    private var lastOpenWindowBundles = Set<String>()
    private var lastFrontmostAntigravityBundle: String?
    private var taskStartTimes: [String: Date] = [:]
    private var hasInitializedActivityBaseline = false
    private var lastNotifiedStates: [String: (state: TaskRunState, stepIndex: Int)] = [:]
    private var isScanningTelemetry = false
    private var lastTelemetryScanStartTime: Date?
    private var activeConversationURLs: [String: String] = [:]
    private var cachedCDPWorkspaces: [String: String] = [:]
    private var standbyTickCount = 0
    private var telemetryTickCount = 0
    private var lastRefreshTime: Date?
    private var isScanningDisk = false
    private var isProbingSource = false
    private var activeProbeFingerprint: String?
    private var sourceProbeCache: [String: [String: Any]] = [:]
    private var lastObservedSourcePlistMtime: TimeInterval?
    private var lastNotifiedMainVersion: String?
    private var mainCheckTickCounter = 0
    private var activeProcess: Process?
    private var dockRestartTask: Task<Void, Never>?
    private var workspaceDebounceTask: Task<Void, Never>?
    private static let sourceProbeCacheKey = "sourceProbeCacheV1"
    private static let maxConsoleOutputCharacters = 64_000
    private static let requiredPatchVersion = 2
    private static let iso8601Formatter = ISO8601DateFormatter()

    nonisolated private static let cdpSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil; cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpShouldSetCookies = false; cfg.httpCookieAcceptPolicy = .never
        cfg.timeoutIntervalForRequest = 1.0; cfg.timeoutIntervalForResource = 2.0
        return URLSession(configuration: cfg)
    }()

    init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "instanceAliases") == nil {
            var migrated: [String: String] = [:]
            if let data = defaults.data(forKey: "instance_user_metas"),
               let legacy = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] {
                for (bundleID, meta) in legacy {
                    if let nick = (meta["nickname"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !nick.isEmpty {
                        migrated[bundleID] = nick
                    }
                }
            }
            self.aliases = migrated
            defaults.set(migrated, forKey: "instanceAliases")
        } else {
            self.aliases = (defaults.dictionary(forKey: "instanceAliases") as? [String: String]) ?? [:]
        }

        self.viewMode = InstanceViewMode(rawValue: defaults.string(forKey: "instanceViewMode") ?? "") ?? .split
        self.sortOrder = InstanceSortOrder(rawValue: defaults.string(forKey: "instanceSortOrder") ?? "") ?? .index
        if let rawCache = defaults.dictionary(forKey: Self.sourceProbeCacheKey) as? [String: [String: Any]] {
            self.sourceProbeCache = rawCache
        }
        self.maskAccountEmails = defaults.object(forKey: "maskAccountEmails") as? Bool ?? false
        self.globalHotkeysEnabled = defaults.object(forKey: "globalHotkeysEnabled") as? Bool ?? true
        self.notificationsEnabled = defaults.object(forKey: "notificationsEnabled") as? Bool ?? true
        self.dockVisibleInstanceIDs = defaults.object(forKey: "dockVisibleInstanceIDs") != nil
            ? Set(defaults.stringArray(forKey: "dockVisibleInstanceIDs") ?? [])
            : Self.readSystemDockAntigravityBundleIDs()

        Self.current = self
        setupNotifications()
        GlobalHotKeyManager.shared.setup(
            onCollapseAll: { [weak self] in self?.collapseAllToMonitorWall() },
            onToggleInstance: { [weak self] in self?.toggleInstanceByHotkey($0) },
            shouldRegister: globalHotkeysEnabled
        )
        refresh()
    }

    // MARK: - Computed Metrics & Helpers

    var runningCount: Int { instances.filter(\.running).count }
    var runningCloneCount: Int { instances.filter { !$0.isOriginal && $0.running }.count }
    var visibleWindowCount: Int { instances.filter { $0.running && !$0.isHidden }.count }
    var activeTaskCount: Int { instances.filter { $0.running && (activities[$0.id]?.state.isActiveTask ?? false) }.count }
    var loggedInCount: Int { instances.filter { accounts[$0.id]?.isLoggedIn == true }.count }
    var totalRunningRssBytes: Int64 {
        instances.reduce(0) { sum, item in sum + (item.running ? (resourceMetrics[item.id]?.rssBytes ?? 0) : 0) }
    }
    var totalFleetDataBytes: Int64 {
        instances.reduce(0) { sum, item in sum + (diskUsages[item.id]?.totalDataBytes ?? 0) }
    }
    var totalRunningMemoryLabel: String { InstanceDiskUsage.formatBytes(totalRunningRssBytes) }
    var totalFleetDataLabel: String { InstanceDiskUsage.formatBytes(totalFleetDataBytes) }

    var duplicateAccountCounts: [String: Int] {
        var counts: [String: Int] = [:]
        for item in instances {
            guard let acct = accounts[item.id], acct.isLoggedIn else { continue }
            let key = acct.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !key.isEmpty && key != "已授权独立账号" { counts[key, default: 0] += 1 }
        }
        return counts
    }

    var uniqueAccountCount: Int {
        var seen = Set<String>(), placeholders = 0
        for item in instances {
            guard let acct = accounts[item.id], acct.isLoggedIn else { continue }
            let key = acct.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if key.isEmpty || key == "已授权独立账号" { placeholders += 1 } else { seen.insert(key) }
        }
        return seen.count + placeholders
    }

    var accountGroups: [(email: String, count: Int)] {
        var order: [String] = []
        var displayByKey: [String: String] = [:]
        var counts: [String: Int] = [:]
        for item in instances {
            guard let acct = accounts[item.id], acct.isLoggedIn else { continue }
            let trimmed = acct.email.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = trimmed.lowercased()
            guard !key.isEmpty, key != "已授权独立账号" else { continue }
            if displayByKey[key] == nil {
                order.append(key)
                displayByKey[key] = trimmed
            }
            counts[key, default: 0] += 1
        }
        return order.compactMap { key in
            guard let email = displayByKey[key], let count = counts[key] else { return nil }
            return (email: email, count: count)
        }
    }

    var pendingUpgrades: [ManagedInstance] {
        instances.filter { canUpgrade($0) }
    }

    func sortedInstances(_ list: [ManagedInstance]) -> [ManagedInstance] {
        guard sortOrder != .index else { return list }
        return list.sorted { a, b in
            let tieBreak = { a.isOriginal != b.isOriginal ? a.isOriginal : a.index < b.index }
            switch sortOrder {
            case .index: return tieBreak()
            case .activity:
                let pa = a.running ? activity(for: a).state.sortPriority : -1
                let pb = b.running ? activity(for: b).state.sortPriority : -1
                return pa != pb ? pa > pb : tieBreak()
            case .cpu:
                let ca = a.running ? metric(for: a).cpuPercent : -1
                let cb = b.running ? metric(for: b).cpuPercent : -1
                return abs(ca - cb) > 0.05 ? ca > cb : tieBreak()
            case .memory:
                let ma = a.running ? metric(for: a).rssBytes : -1
                let mb = b.running ? metric(for: b).rssBytes : -1
                return ma != mb ? ma > mb : tieBreak()
            case .disk:
                let da = diskUsage(for: a).totalDataBytes
                let db = diskUsage(for: b).totalDataBytes
                return da != db ? da > db : tieBreak()
            }
        }
    }

    var canUpgrade: Bool { sourceCompatibilityMode.canAdapt }

    func canUpgrade(_ item: ManagedInstance) -> Bool {
        guard !item.isOriginal, canUpgrade, sourceVersion.first?.isNumber == true, item.version.first?.isNumber == true else { return false }
        return item.version.compare(sourceVersion, options: .numeric) == .orderedAscending || item.needsPatchRefresh
    }

    func canSyncWithMain(_ item: ManagedInstance) -> Bool {
        guard !item.isOriginal, canUpgrade, sourceVersion.first?.isNumber == true, item.version.first?.isNumber == true else { return false }
        return item.version.compare(sourceVersion, options: .numeric) != .orderedDescending
    }

    private static func sourceFingerprint(for source: ManagedInstance) -> String {
        let fm = FileManager.default
        let asarURL = source.path.appendingPathComponent("Contents/Resources/app.asar")
        let lsURL = source.path.appendingPathComponent("Contents/Resources/bin/language_server")
        let asarMtime = (try? fm.attributesOfItem(atPath: asarURL.path)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let lsMtime = (try? fm.attributesOfItem(atPath: lsURL.path)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(source.path.path)|\(source.version)|\(Int(asarMtime))|\(Int(lsMtime))"
    }

    private func applyProbeResult(_ payload: [String: Any], fingerprint: String) {
        let isCompatible = (payload["compatible"] as? Bool) ?? false
        let modeStr = (payload["mode"] as? String) ?? ""
        let reason = (payload["reason"] as? String) ?? ""
        let symbol = (payload["symbol"] as? String) ?? ""
        let offset = (payload["keyring_bypass_offset"] as? NSNumber)?.intValue
        if isCompatible {
            if modeStr == "verified" {
                sourceCompatibilityMode = .verified
                let hexPart = offset.map { String(format: "0x%x", $0) } ?? ""
                sourceCompatibilityDetail = hexPart.isEmpty ? "官方哈希已匹配验证表" : "已验证哈希与偏移 \(hexPart)"
            } else {
                sourceCompatibilityMode = .dynamicReady(offset: offset)
                let hexPart = offset.map { String(format: "0x%x", $0) } ?? "—"
                sourceCompatibilityDetail = symbol.isEmpty ? "动态定位偏移 \(hexPart)" : "动态定位 \(symbol.split(separator: ".").last.map(String.init) ?? symbol) @ \(hexPart)"
            }
            detectedBypassOffset = offset
            compatibility = sourceCompatibilityMode.statusLabel
        } else {
            sourceCompatibilityMode = .incompatible(reason)
            sourceCompatibilityDetail = reason
            detectedBypassOffset = nil
            compatibility = "结构不兼容"
        }
        var diag = payload
        diag["checkedAt"] = Self.iso8601Formatter.string(from: Date())
        diag["sourceVersion"] = sourceVersion
        if let jsonData = try? JSONSerialization.data(withJSONObject: diag, options: [.prettyPrinted, .sortedKeys]),
           let jsonString = String(data: jsonData, encoding: .utf8) {
            lastProbeDiagnosticJSON = jsonString
        }
        if isCompatible {
            if let prevVersion = lastNotifiedMainVersion,
               sourceVersion.first?.isNumber == true,
               prevVersion.first?.isNumber == true,
               sourceVersion.compare(prevVersion, options: .numeric) == .orderedDescending,
               !pendingUpgrades.isEmpty,
               notificationsEnabled {
                sendNotification(
                    "main-updated-\(sourceVersion)",
                    "主实例已更新至 v\(sourceVersion)",
                    sourceCompatibilityMode.statusLabel,
                    "检测到 \(pendingUpgrades.count) 个分身落后主实例，打开管理器即可一键无损升级。",
                    ""
                )
            }
            if sourceVersion.first?.isNumber == true {
                lastNotifiedMainVersion = sourceVersion
            }
        }
        sourceProbeCache[fingerprint] = payload
        if sourceProbeCache.count > 12 {
            let sortedKeys = sourceProbeCache.keys.sorted()
            for key in sortedKeys.prefix(sourceProbeCache.count - 12) {
                sourceProbeCache.removeValue(forKey: key)
            }
        }
        UserDefaults.standard.set(sourceProbeCache, forKey: Self.sourceProbeCacheKey)
    }

    func probeSourceCompatibility(for source: ManagedInstance, force: Bool = false) {
        let fingerprint = Self.sourceFingerprint(for: source)
        if !force, let cached = sourceProbeCache[fingerprint] {
            applyProbeResult(cached, fingerprint: fingerprint)
            return
        }
        if isProbingSource && activeProbeFingerprint == fingerprint && !force { return }
        guard let script = Bundle.main.url(forResource: "create_instance", withExtension: "py") else {
            sourceCompatibilityMode = .incompatible("应用缺少适配检测组件")
            sourceCompatibilityDetail = "应用缺少适配检测组件"
            compatibility = "结构不兼容"
            return
        }
        isProbingSource = true
        activeProbeFingerprint = fingerprint
        if supportedVersions.contains(source.version) && !force {
            sourceCompatibilityMode = .verified
            compatibility = "已验证本机版本"
        } else {
            sourceCompatibilityMode = .checking
            compatibility = "正在检测主实例"
            sourceCompatibilityDetail = "正在动态解析主实例二进制与 ASAR 锚点…"
        }
        let sourcePath = source.path.path
        Task.detached(priority: .utility) {
            let proc = Process()
            let pipe = Pipe()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            proc.arguments = [script.path, "--inspect-source", sourcePath]
            proc.standardOutput = pipe
            proc.standardError = FileHandle.nullDevice
            var parsed: [String: Any]?
            do {
                try proc.run()
                try? pipe.fileHandleForWriting.close()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                try? pipe.fileHandleForReading.close()
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    parsed = json
                }
            } catch {
                parsed = ["compatible": false, "mode": "incompatible", "reason": "检测脚本启动失败：\(error.localizedDescription)"]
            }
            let finalPayload = parsed ?? ["compatible": false, "mode": "incompatible", "reason": "无法解析主实例检测结果"]
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isProbingSource = false
                if self.activeProbeFingerprint == fingerprint || force {
                    self.activeProbeFingerprint = nil
                    self.applyProbeResult(finalPayload, fingerprint: fingerprint)
                }
            }
        }
    }

    func recheckSourceCompatibility() {
        guard let source = instances.first(where: { $0.isOriginal }) else {
            refresh(force: true)
            return
        }
        let fingerprint = Self.sourceFingerprint(for: source)
        sourceProbeCache.removeValue(forKey: fingerprint)
        UserDefaults.standard.set(sourceProbeCache, forKey: Self.sourceProbeCacheKey)
        probeSourceCompatibility(for: source, force: true)
    }
    static func nextAvailableIndex(
        usedIndices: Set<Int>,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        appRoots: [URL] = [
            URL(fileURLWithPath: "/Applications"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        ]
    ) -> Int {
        let fm = FileManager.default
        for candidate in 2...9999 {
            if usedIndices.contains(candidate) { continue }
            if fm.fileExists(atPath: homeDirectory.appendingPathComponent(".gemini-\(candidate - 1)").path) { continue }
            let appName = "Antigravity \(ordinalName(candidate)).app"
            if appRoots.contains(where: { fm.fileExists(atPath: $0.appendingPathComponent(appName).path) }) { continue }
            return candidate
        }
        return (usedIndices.max() ?? 1) + 1
    }

    var nextAvailableIndex: Int {
        Self.nextAvailableIndex(usedIndices: Set(instances.map(\.index).filter { $0 >= 2 && $0 < 10_000 }))
    }

    func alias(for item: ManagedInstance) -> String { aliases[item.id]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
    func displayTitle(for item: ManagedInstance) -> String { let c = alias(for: item); return c.isEmpty ? item.name : c }

    func setAlias(_ newAlias: String, for item: ManagedInstance) {
        let trimmed = newAlias.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { aliases.removeValue(forKey: item.id) } else { aliases[item.id] = trimmed }
    }

    func activity(for item: ManagedInstance) -> InstanceActivity {
        activities[item.id] ?? (item.running ? InstanceActivity(state: .idle, currentAction: "已启动就绪") : .stopped)
    }
    func account(for item: ManagedInstance) -> InstanceAccountInfo { accounts[item.id] ?? .unauthenticated }

    func duplicateCount(for item: ManagedInstance) -> Int {
        let acct = account(for: item)
        guard acct.isLoggedIn else { return 0 }
        let key = acct.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty, key != "已授权独立账号" else { return 1 }
        return duplicateAccountCounts[key] ?? 1
    }

    func metric(for item: ManagedInstance) -> InstanceResourceMetric { resourceMetrics[item.id] ?? InstanceResourceMetric() }
    func diskUsage(for item: ManagedInstance) -> InstanceDiskUsage { diskUsages[item.id] ?? InstanceDiskUsage() }

    func runningDuration(for item: ManagedInstance) -> String? {
        guard item.running, let state = activities[item.id]?.state,
              state == .runningTask || state == .stalled, let start = taskStartTimes[item.id] else { return nil }
        let elapsed = Int(Date().timeIntervalSince(start))
        if elapsed < 60 { return "\(max(1, (elapsed / 5) * 5))s" }
        let m = elapsed / 60, s = (elapsed % 60) / 10 * 10
        return s > 0 ? "\(m)m \(s)s" : "\(m)m"
    }

    func copyAccountEmail(for item: ManagedInstance) {
        let info = account(for: item)
        guard info.isLoggedIn, !info.email.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(info.email, forType: .string)
    }

    // MARK: - Dock Residency & Local Network Isolation

    func isShownInDock(_ item: ManagedInstance) -> Bool { dockVisibleInstanceIDs.contains(item.id) }
    func toggleShowInDock(_ item: ManagedInstance) { setShowInDock(item, show: !isShownInDock(item), syncSystemDock: true) }

    func setShowInDock(_ item: ManagedInstance, show: Bool, syncSystemDock: Bool = true) {
        var updated = dockVisibleInstanceIDs
        if show { updated.insert(item.id) } else { updated.remove(item.id) }
        dockVisibleInstanceIDs = updated
        if item.isOriginal && !show && item.running && !activity(for: item).state.isActiveTask { quit(item) }
        if syncSystemDock { syncSystemDockPersistentApps() }
    }

    func setBatchShowInDock(_ ids: Set<String>, syncSystemDock: Bool = true) {
        let removedOrig = dockVisibleInstanceIDs.contains("com.google.antigravity") && !ids.contains("com.google.antigravity")
        dockVisibleInstanceIDs = ids
        if removedOrig, let orig = instances.first(where: { $0.isOriginal }), orig.running, !activity(for: orig).state.isActiveTask {
            quit(orig)
        }
        if syncSystemDock { syncSystemDockPersistentApps() }
    }

    static func readSystemDockAntigravityBundleIDs() -> Set<String> {
        let dockPlist = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences/com.apple.dock.plist")
        guard let data = try? Data(contentsOf: dockPlist),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let apps = plist["persistent-apps"] as? [[String: Any]] else { return ["com.google.antigravity"] }
        let found = Set(apps.compactMap { entry -> String? in
            guard let bid = (entry["tile-data"] as? [String: Any])?["bundle-identifier"] as? String,
                  bid == "com.google.antigravity" || bid.hasPrefix("local.antigravity.") else { return nil }
            return bid
        })
        return found.isEmpty ? ["com.google.antigravity"] : found
    }

    func syncSystemDockPersistentApps() {
        let selected = instances.filter { dockVisibleInstanceIDs.contains($0.id) }
            .sorted { $0.isOriginal != $1.isOriginal ? $0.isOriginal : $0.index < $1.index }
        let selectedIDs = Set(selected.map(\.bundleID))
        let dockPlist = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences/com.apple.dock.plist")
        guard let data = try? Data(contentsOf: dockPlist),
              var format = Optional(PropertyListSerialization.PropertyListFormat.binary),
              var plist = (try? PropertyListSerialization.propertyList(from: data, options: [.mutableContainersAndLeaves], format: &format)) as? [String: Any],
              var apps = plist["persistent-apps"] as? [[String: Any]] else { return }

        let isAntigravityTile: ([String: Any]) -> Bool = { entry in
            guard let bid = (entry["tile-data"] as? [String: Any])?["bundle-identifier"] as? String else { return false }
            return bid == "com.google.antigravity" || bid.hasPrefix("local.antigravity.")
        }
        var existingTiles: [String: [String: Any]] = [:]
        var firstIdx: Int?, muxIdx: Int?
        for (i, entry) in apps.enumerated() {
            guard let bid = (entry["tile-data"] as? [String: Any])?["bundle-identifier"] as? String else { continue }
            if bid == "com.google.antigravity" || bid.hasPrefix("local.antigravity.") {
                firstIdx = firstIdx ?? i; existingTiles[bid] = entry
            } else if bid == "dev.chenxu.antigravity-multiplexer" && muxIdx == nil {
                muxIdx = i
            }
        }
        let anchor = firstIdx ?? muxIdx ?? apps.count
        let targetSlot = apps.prefix(anchor).filter { !isAntigravityTile($0) }.count
        apps.removeAll(where: isAntigravityTile)

        let newEntries: [[String: Any]] = selected.map { item in
            let urlStr = item.path.absoluteString + (item.path.absoluteString.hasSuffix("/") ? "" : "/")
            if var cached = existingTiles[item.bundleID], var td = cached["tile-data"] as? [String: Any] {
                td["bundle-identifier"] = item.bundleID; td["file-label"] = item.name
                td["file-data"] = ["_CFURLString": urlStr, "_CFURLStringType": 15]
                cached["tile-data"] = td
                return cached
            }
            return ["tile-type": "file-tile", "tile-data": ["bundle-identifier": item.bundleID, "dock-extra": 0, "file-data": ["_CFURLString": urlStr, "_CFURLStringType": 15], "file-label": item.name, "file-type": 41]]
        }
        apps.insert(contentsOf: newEntries, at: min(max(0, targetSlot), apps.count))
        plist["persistent-apps"] = apps
        if var recent = plist["recent-apps"] as? [[String: Any]] {
            recent.removeAll { entry in
                guard let bid = (entry["tile-data"] as? [String: Any])?["bundle-identifier"] as? String else { return false }
                return (bid == "com.google.antigravity" || bid.hasPrefix("local.antigravity.")) && !selectedIDs.contains(bid)
            }
            plist["recent-apps"] = recent
        }
        if let out = try? PropertyListSerialization.data(fromPropertyList: plist, format: format, options: 0) {
            try? out.write(to: dockPlist, options: .atomic)
            CFPreferencesAppSynchronize("com.apple.dock" as CFString)
            dockRestartTask?.cancel()
            dockRestartTask = Task.detached(priority: .utility) {
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard !Task.isCancelled else { return }
                let proc = Process(); proc.executableURL = URL(fileURLWithPath: "/usr/bin/killall"); proc.arguments = ["Dock"]
                proc.standardOutput = FileHandle.nullDevice; proc.standardError = FileHandle.nullDevice
                try? proc.run(); proc.waitUntilExit()
            }
        }
    }

    func ensureCloneLocalNetworkIsolation(for items: [ManagedInstance]) {
        let unverified = items.filter { !$0.isOriginal && !localNetworkVerifiedBundles.contains($0.bundleID) }
        guard !unverified.isEmpty else { return }
        for item in unverified { localNetworkVerifiedBundles.insert(item.bundleID) }
        let script = Bundle.main.url(forResource: "create_instance", withExtension: "py")
        Task.detached(priority: .utility) {
            for item in unverified {
                guard let info = NSDictionary(contentsOf: item.path.appendingPathComponent("Contents/Info.plist")) else { continue }
                if info["NSLocalNetworkUsageDescription"] == nil, let script {
                    let proc = Process(); proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
                    proc.arguments = [script.path, "--repair-local-network", item.path.path]
                    proc.standardOutput = FileHandle.nullDevice; proc.standardError = FileHandle.nullDevice
                    try? proc.run(); proc.waitUntilExit()
                }
            }
        }
    }

    private func syncAppStorageSettings(for items: [ManagedInstance]) {
        let visibleIDs = dockVisibleInstanceIDs
        Task.detached(priority: .utility) {
            for item in items where !item.isOriginal {
                guard FileManager.default.fileExists(atPath: item.userDataURL.path) else { continue }
                let storageFile = item.userDataURL.appendingPathComponent("app_storage.json")
                var json = (try? Data(contentsOf: storageFile)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
                let policy = visibleIDs.contains(item.id) ? "always" : "hidden"
                guard (json["runInBackground"] as? String) != "true" || (json["dockPolicy"] as? String) != policy else { continue }
                json["runInBackground"] = "true"
                json["dockPolicy"] = policy
                if let encoded = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]) {
                    try? encoded.write(to: storageFile, options: .atomic)
                }
            }
        }
    }

    // MARK: - Discovery & Telemetry Polling

    func refresh(force: Bool = false) {
        if !force, let last = lastRefreshTime, Date().timeIntervalSince(last) < 0.8 { return }
        lastRefreshTime = Date()
        let fm = FileManager.default
        let roots = [URL(fileURLWithPath: "/Applications"), fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
        let onScreenPIDs = Self.getOnScreenWindowPIDs()
        let runningSnapshot = runningApplicationSnapshot()
        var found: [ManagedInstance] = [], seen = Set<String>()

        for root in roots {
            guard let entries = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { continue }
            for app in entries where app.pathExtension == "app" && app.lastPathComponent.hasPrefix("Antigravity") {
                guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
                      let bundle = info["CFBundleIdentifier"] as? String,
                      bundle == "com.google.antigravity" || bundle.hasPrefix("local.antigravity."),
                      seen.insert(bundle).inserted else { continue }
                let version = info["CFBundleShortVersionString"] as? String ?? "未知"
                let name = info["CFBundleDisplayName"] as? String ?? app.deletingPathExtension().lastPathComponent
                let index = instanceIndex(forName: app.deletingPathExtension().lastPathComponent, bundle: bundle)
                let runningApp = runningApplication(bundleID: bundle, path: app, snapshot: runningSnapshot)
                let patchVer = (info["AetherPatchVersion"] as? NSNumber)?.intValue ?? 0
                let needsPatchRefresh = (bundle != "com.google.antigravity") && patchVer < Self.requiredPatchVersion
                found.append(ManagedInstance(id: bundle, name: name, path: app, bundleID: bundle, version: version, index: index,
                                             running: runningApp != nil, isHidden: isInstanceCollapsed(runningApp, onScreenPIDs: onScreenPIDs),
                                             needsPatchRefresh: needsPatchRefresh))
            }
        }
        let sorted = found.sorted { $0.isOriginal != $1.isOriginal ? $0.isOriginal : $0.index < $1.index }
        let validIDs = Set(sorted.map(\.id))
        let validProfiles = Set(sorted.map(\.profileURL))
        lastOpenTime = lastOpenTime.filter { validIDs.contains($0.key) }
        lastNotifiedStates = lastNotifiedStates.filter { validIDs.contains($0.key) }
        taskStartTimes = taskStartTimes.filter { validIDs.contains($0.key) }
        localNetworkVerifiedBundles = localNetworkVerifiedBundles.intersection(validIDs)
        activeConversationURLs = activeConversationURLs.filter { validIDs.contains($0.key) }
        cachedCDPWorkspaces = cachedCDPWorkspaces.filter { validIDs.contains($0.key) }
        metricHistory = metricHistory.filter { validIDs.contains($0.key) }
        resourceMetrics = resourceMetrics.filter { validIDs.contains($0.key) }
        diskUsages = diskUsages.filter { validIDs.contains($0.key) }
        TelemetryScanner.pruneCaches(validIDs: validIDs, validProfiles: validProfiles)
        syncAppStorageSettings(for: sorted)
        ensureCloneLocalNetworkIsolation(for: sorted)
        lastOpenWindowBundles = Set(sorted.filter { $0.running && !$0.isHidden }.map(\.bundleID))
        TelemetryScanner.clearStoppedCache()

        withAnimation(.spring(response: 0.3, dampingFraction: 0.84)) {
            instances = sorted
            accounts = accounts.filter { validIDs.contains($0.key) }
            if let source = sorted.first(where: { $0.isOriginal }) {
                sourceVersion = source.version
                let plistURL = source.path.appendingPathComponent("Contents/Info.plist")
                lastObservedSourcePlistMtime = (try? fm.attributesOfItem(atPath: plistURL.path)[.modificationDate] as? Date)?.timeIntervalSince1970
                probeSourceCompatibility(for: source)
            } else {
                sourceVersion = "—"
                lastObservedSourcePlistMtime = nil
                sourceCompatibilityMode = .missingOriginal
                sourceCompatibilityDetail = ""
                detectedBypassOffset = nil
                compatibility = "需要官方原版"
            }
        }
        let accountSnapshot = sorted
        Task.detached(priority: .utility) {
            let detected = AccountDetector.detectAll(for: accountSnapshot)
            await MainActor.run { [weak self] in
                guard let self, self.accounts != detected else { return }
                self.accounts = detected
            }
        }
        refreshTelemetry(force: true)
        if !isScanningDisk {
            isScanningDisk = true
            let snapshot = sorted
            Task.detached(priority: .utility) {
                let usages = TelemetryScanner.scanDiskUsages(instances: snapshot)
                await MainActor.run { [weak self] in
                    self?.diskUsages = usages
                    self?.isScanningDisk = false
                }
            }
        }
    }

    func handleWorkspaceNotification(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        let bid = app?.bundleIdentifier ?? ""
        let isManaged = bid == "com.google.antigravity" || bid.hasPrefix("local.antigravity.")
        let switchedFromManaged = notification.name == NSWorkspace.didActivateApplicationNotification && lastFrontmostAntigravityBundle != nil
        guard isManaged || switchedFromManaged else { return }

        workspaceDebounceTask?.cancel()
        workspaceDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            self?.refreshRunningStates()
        }
    }

    func refreshRunningStates() {
        let onScreenPIDs = Self.getOnScreenWindowPIDs()
        let runningSnapshot = runningApplicationSnapshot()
        let updated = instances.map { item in
            let app = runningApplication(bundleID: item.bundleID, path: item.path, snapshot: runningSnapshot)
            return ManagedInstance(id: item.id, name: item.name, path: item.path, bundleID: item.bundleID, version: item.version,
                                   index: item.index, running: app != nil, isHidden: isInstanceCollapsed(app, onScreenPIDs: onScreenPIDs),
                                   needsPatchRefresh: item.needsPatchRefresh)
        }
        let openBundles = Set(updated.filter { $0.running && !$0.isHidden }.map(\.bundleID))
        if let lastFront = lastFrontmostAntigravityBundle, lastOpenWindowBundles.contains(lastFront),
           !openBundles.contains(lastFront), updated.first(where: { $0.bundleID == lastFront })?.running == true {
            let recentlyOpened = lastOpenTime[lastFront].map { Date().timeIntervalSince($0) < 3.0 } ?? false
            lastFrontmostAntigravityBundle = nil
            activeInstanceBundleID = nil
            if !recentlyOpened { bringMonitorWallToFront() }
        }
        lastOpenWindowBundles = openBundles
        if updated != instances { withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) { instances = updated } }
        if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
           front == "com.google.antigravity" || front.hasPrefix("local.antigravity.") {
            lastFrontmostAntigravityBundle = front
            if activeInstanceBundleID != front { activeInstanceBundleID = front }
        }
        refreshTelemetry()
    }

    func checkMainInstanceChangedIfNeeded() {
        guard !busy else { return }
        let mainPath = instances.first(where: { $0.isOriginal })?.path.path ?? "/Applications/Antigravity.app"
        let plistPath = (mainPath as NSString).appendingPathComponent("Contents/Info.plist")
        let fm = FileManager.default
        let currentMtime = (try? fm.attributesOfItem(atPath: plistPath)[.modificationDate] as? Date)?.timeIntervalSince1970
        if currentMtime != lastObservedSourcePlistMtime {
            lastObservedSourcePlistMtime = currentMtime
            refresh(force: true)
        }
    }

    func periodicTick() {
        mainCheckTickCounter += 1
        if mainCheckTickCounter % 8 == 0 {
            checkMainInstanceChangedIfNeeded()
        }
        if !isMainWindowVisible && activeTaskCount == 0 {
            standbyTickCount += 1; guard standbyTickCount % 5 == 0 else { return }
        } else if !isMainWindowVisible {
            standbyTickCount += 1; guard standbyTickCount % 2 == 0 else { return }
        } else {
            standbyTickCount = 0
        }
        refreshRunningStates()
    }

    private func refreshTelemetry(force: Bool = false) {
        if let start = lastTelemetryScanStartTime, Date().timeIntervalSince(start) > 6.0 { isScanningTelemetry = false }
        if !force, let start = lastTelemetryScanStartTime, Date().timeIntervalSince(start) < 1.2 { return }
        guard !isScanningTelemetry else { return }
        isScanningTelemetry = true; lastTelemetryScanStartTime = Date()

        let snapshot = instances
        var knownConvIDs: [String: String] = [:]
        for (id, urlStr) in activeConversationURLs {
            if let last = URL(string: urlStr)?.pathComponents.last, !last.isEmpty { knownConvIDs[id] = last }
        }
        let runningSnapshot = runningApplicationSnapshot()
        let runningPids = Dictionary(uniqueKeysWithValues: snapshot.compactMap { item -> (String, pid_t)? in
            guard item.running, let app = runningApplication(bundleID: item.bundleID, path: item.path, snapshot: runningSnapshot) else { return nil }
            return (item.id, app.processIdentifier)
        })
        let shouldScanMetrics = isMainWindowVisible || activeTaskCount > 0 || force
        let prevMetrics = resourceMetrics
        telemetryTickCount += 1
        let tick = telemetryTickCount, frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier

        Task.detached(priority: .utility) {
            let scanned = TelemetryScanner.scan(instances: snapshot, knownConvIDs: knownConvIDs)
            let metrics = shouldScanMetrics ? TelemetryScanner.scanResourceMetrics(instances: snapshot, runningAppPids: runningPids) : prevMetrics
            let detectedAccounts = AccountDetector.detectAll(for: snapshot)
            let cdpMeta = await Self.fetchCDPMetadata(for: snapshot, frontmostBundleID: frontmost, telemetryTick: tick)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isScanningTelemetry = false
                let runningIDs = Set(snapshot.filter(\.running).map(\.id))
                var nextURLs = self.activeConversationURLs.filter { runningIDs.contains($0.key) }
                var nextWorkspaces = self.cachedCDPWorkspaces.filter { runningIDs.contains($0.key) }
                for id in cdpMeta.polledIDs {
                    nextURLs[id] = cdpMeta.urls[id]
                    nextWorkspaces[id] = cdpMeta.workspaces[id]
                }
                self.activeConversationURLs = nextURLs
                self.cachedCDPWorkspaces = nextWorkspaces
                var merged = scanned
                for (id, ws) in nextWorkspaces where !ws.isEmpty { merged[id]?.workspace = ws }
                self.processActivityChanges(newActivities: merged)
                if self.activities != merged { withAnimation(.easeInOut(duration: 0.2)) { self.activities = merged } }
                if shouldScanMetrics {
                    var history: [String: [InstanceResourceMetric]] = [:]
                    for (id, sample) in metrics {
                        history[id] = Array((self.metricHistory[id] ?? []).suffix(23)) + [sample]
                    }
                    if history != self.metricHistory { self.metricHistory = history }
                }
                if self.resourceMetrics != metrics { self.resourceMetrics = metrics }
                if self.accounts != detectedAccounts { self.accounts = detectedAccounts }
            }
        }
    }

    nonisolated private static func fetchCDPMetadata(for items: [ManagedInstance], frontmostBundleID: String?, telemetryTick: Int) async -> (polledIDs: Set<String>, urls: [String: String], workspaces: [String: String]) {
        var polledIDs = Set<String>()
        var urls: [String: String] = [:], workspaces: [String: String] = [:]
        let collected = await withTaskGroup(of: (String, String?, String?)?.self) { group in
            for item in items where item.running {
                let shouldPollCDP = frontmostBundleID == item.bundleID
                    || (!item.isHidden && telemetryTick % 3 == 0)
                    || (item.isHidden && (telemetryTick == 1 || telemetryTick % 12 == 0))
                guard shouldPollCDP else { continue }
                polledIDs.insert(item.id)
                let portFile = item.userDataURL.appendingPathComponent("DevToolsActivePort")
                guard let content = try? String(contentsOf: portFile, encoding: .utf8),
                      let port = content.components(separatedBy: .newlines).first.flatMap({ Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }),
                      let listURL = URL(string: "http://127.0.0.1:\(port)/json/list") else { continue }
                group.addTask {
                    var req = URLRequest(url: listURL); req.timeoutInterval = 0.8; req.setValue("close", forHTTPHeaderField: "Connection")
                    guard let (data, _) = try? await cdpSession.data(for: req),
                          let targets = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                          let main = targets.first(where: { ($0["type"] as? String) == "page" && ((($0["url"] as? String)?.hasPrefix("http://127.0.0.1:") == true) || (($0["url"] as? String)?.hasPrefix("https://127.0.0.1:") == true)) }) else { return nil }
                    let u = main["url"] as? String
                    let parts = (main["title"] as? String)?.components(separatedBy: " - ").map { $0.trimmingCharacters(in: .whitespaces) } ?? []
                    let ws: String? = parts.count >= 3 ? parts[1] : (parts.count == 2 ? parts[0] : nil)
                    return (item.id, (u?.contains("/c/") == true) ? u : nil, ws)
                }
            }
            var out: [(String, String?, String?)] = []
            for await entry in group { if let entry { out.append(entry) } }
            return out
        }
        for (id, u, ws) in collected {
            if let u { urls[id] = u }
            if let ws, !ws.isEmpty { workspaces[id] = ws }
        }
        return (polledIDs, urls, workspaces)
    }

    // MARK: - Window Control (Strictly Non-Destructive)

    func openInstance(byBundleID bundleID: String) {
        if let item = instances.first(where: { $0.bundleID == bundleID }) { open(item) }
    }

    func open(_ item: ManagedInstance) {
        let now = Date()
        if let last = lastOpenTime[item.id], now.timeIntervalSince(last) < 0.45 { return }
        lastOpenTime[item.id] = now
        syncAppStorageSettings(for: [item])
        lastFrontmostAntigravityBundle = item.bundleID
        activeInstanceBundleID = item.bundleID

        if item.running && item.isHidden {
            lastOpenWindowBundles.insert(item.bundleID)
            projectHiddenState(for: [item.id], isHidden: false)
        }

        if let app = runningApplication(bundleID: item.bundleID, path: item.path) {
            _ = app.unhide()
            app.activate(options: [.activateIgnoringOtherApps])
            let pid = app.processIdentifier
            DispatchQueue.global(qos: .userInteractive).async { Self.unminimizeWindowsViaAccessibility(pid: pid) }
            if !item.isHidden {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in self?.refreshRunningStates() }
                return
            }
        }
        let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true; cfg.createsNewApplicationInstance = false
        NSWorkspace.shared.openApplication(at: item.path, configuration: cfg) { [weak self] app, _ in
            DispatchQueue.main.async {
                app?.activate(options: [.activateIgnoringOtherApps])
                self?.refreshRunningStates()
            }
            for delay in [0.65, 1.5] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self?.refreshRunningStates() }
            }
        }
    }

    private func projectHiddenState(for targetIDs: Set<String>, isHidden: Bool) {
        guard !targetIDs.isEmpty else { return }
        var changed = false
        let projected = instances.map { current -> ManagedInstance in
            guard targetIDs.contains(current.id), current.running, current.isHidden != isHidden else { return current }
            changed = true
            return ManagedInstance(
                id: current.id, name: current.name, path: current.path, bundleID: current.bundleID,
                version: current.version, index: current.index, running: current.running,
                isHidden: isHidden, needsPatchRefresh: current.needsPatchRefresh
            )
        }
        if changed {
            withAnimation(.easeOut(duration: 0.14)) { instances = projected }
        }
    }

    func toggleInstanceByHotkey(_ number: Int) {
        if number == 1 {
            if let primary = instances.first(where: { $0.isOriginal }) ?? instances.first { toggleInstance(primary) }
            return
        }
        let clones = instances.filter { !$0.isOriginal }.sorted { $0.index < $1.index }
        if let target = instances.first(where: { !$0.isOriginal && $0.index == number }) ?? (number - 2 >= 0 && number - 2 < clones.count ? clones[number - 2] : nil) {
            toggleInstance(target)
        }
    }

    private func toggleInstance(_ item: ManagedInstance) {
        if item.running && NSWorkspace.shared.frontmostApplication?.bundleIdentifier == item.bundleID && !item.isHidden {
            hideInstance(item)
        } else {
            open(item)
        }
    }

    func hideInstance(_ item: ManagedInstance) {
        guard let app = runningApplication(bundleID: item.bundleID, path: item.path) else { return }
        lastOpenWindowBundles.remove(item.bundleID)
        if activeInstanceBundleID == item.bundleID { activeInstanceBundleID = nil }
        projectHiddenState(for: [item.id], isHidden: true)
        syncAppStorageSettings(for: [item])
        collapseInstanceWindow(item, app: app)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.refreshRunningStates() }
    }

    func collapseAllToMonitorWall() {
        let runningItems = instances.filter(\.running)
        lastOpenWindowBundles.removeAll()
        projectHiddenState(for: Set(runningItems.map(\.id)), isHidden: true)
        var pids: [pid_t] = []
        for item in runningItems {
            if let app = runningApplication(bundleID: item.bundleID, path: item.path) {
                _ = app.hide()
                pids.append(app.processIdentifier)
            }
        }
        let capturedPids = pids
        Task.detached(priority: .utility) {
            for pid in capturedPids { Self.collapseWindowViaAccessibility(pid: pid) }
            await withTaskGroup(of: Void.self) { group in
                for item in runningItems { group.addTask { _ = await Self.collapseInstanceWindowCDP(item: item) } }
            }
            await MainActor.run { [weak self] in self?.refreshRunningStates() }
        }
        lastFrontmostAntigravityBundle = nil
        activeInstanceBundleID = nil
        bringMonitorWallToFront()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.refreshRunningStates() }
    }

    private func collapseInstanceWindow(_ item: ManagedInstance, app: NSRunningApplication?) {
        guard let app = app ?? runningApplication(bundleID: item.bundleID, path: item.path) else { return }
        _ = app.hide()
        let pid = app.processIdentifier
        Task.detached(priority: .utility) {
            Self.collapseWindowViaAccessibility(pid: pid)
            _ = await Self.collapseInstanceWindowCDP(item: item)
        }
    }

    nonisolated private static func collapseInstanceWindowCDP(item: ManagedInstance) async -> Bool {
        let portFile = item.userDataURL.appendingPathComponent("DevToolsActivePort")
        guard let content = try? String(contentsOf: portFile, encoding: .utf8),
              let port = content.components(separatedBy: .newlines).first.flatMap({ Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }),
              let listURL = URL(string: "http://127.0.0.1:\(port)/json/list") else { return false }
        var req = URLRequest(url: listURL); req.timeoutInterval = 0.8; req.setValue("close", forHTTPHeaderField: "Connection")
        guard let (data, _) = try? await cdpSession.data(for: req),
              let targets = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return false }

        var collapsedAny = false
        for target in targets where (target["type"] as? String) == "page" {
            guard let wsURL = (target["webSocketDebuggerUrl"] as? String).flatMap(URL.init(string:)) else { continue }
            let task = cdpSession.webSocketTask(with: wsURL)
            task.resume()
            defer { task.cancel(with: .goingAway, reason: nil) }
            let js = "(() => { try { if (window.electronNative && typeof window.electronNative.minimize === 'function') { window.electronNative.minimize(); return true; } } catch (e) {} return false; })()"
            let payload: [String: Any] = ["id": 9999, "method": "Runtime.evaluate", "params": ["expression": js, "returnByValue": true]]
            if let jsonData = try? JSONSerialization.data(withJSONObject: payload), let str = String(data: jsonData, encoding: .utf8) {
                try? await task.send(.string(str))
                _ = try? await withTimeout(seconds: 0.4) { try await task.receive() }
                collapsedAny = true
            }
        }
        return collapsedAny
    }

    nonisolated private static func collapseWindowViaAccessibility(pid: pid_t) {
        guard AXIsProcessTrusted() else { return }
        let appElem = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(appElem, 0.5)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement] else { return }
        for win in windows {
            _ = AXUIElementSetAttributeValue(win, "AXMinimized" as CFString, kCFBooleanTrue)
            var minBtnRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(win, "AXMinimizeButton" as CFString, &minBtnRef) == .success, let minBtnRef {
                _ = AXUIElementPerformAction(minBtnRef as! AXUIElement, kAXPressAction as CFString)
            }
        }
    }

    nonisolated private static func unminimizeWindowsViaAccessibility(pid: pid_t) {
        guard AXIsProcessTrusted() else { return }
        let appElem = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(appElem, 0.5)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement] else { return }
        var raisedPrimary = false
        for win in windows {
            var minRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(win, "AXMinimized" as CFString, &minRef) == .success,
               (minRef as? NSNumber)?.boolValue == true {
                _ = AXUIElementSetAttributeValue(win, "AXMinimized" as CFString, kCFBooleanFalse)
            }
            if !raisedPrimary {
                _ = AXUIElementPerformAction(win, kAXRaiseAction as CFString)
                raisedPrimary = true
            }
        }
    }

    func bringMonitorWallToFront() {
        NSApp.unhide(nil); NSApp.activate(ignoringOtherApps: true)
        for window in NSApp.windows where !(window is NSPanel) && !window.isSheet && window.canBecomeMain {
            if let sheet = window.attachedSheet { sheet.makeKeyAndOrderFront(nil) } else { window.makeKeyAndOrderFront(nil) }
            return
        }
        if let handler = openMainWindowHandler { handler() }
        else { NotificationCenter.default.post(name: .openMainWindowRequested, object: nil) }
    }

    // MARK: - Quit, Reveal & Script Operations

    func quit(_ item: ManagedInstance) {
        guard !busy else { return }
        let expected = item.path.resolvingSymlinksInPath().standardizedFileURL
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: item.bundleID).filter {
            !$0.isTerminated && $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL == expected
        }
        guard !apps.isEmpty else { refreshRunningStates(); return }
        if apps.map({ $0.terminate() }).contains(false) { error = "无法正常退出 \(item.name)，请在该实例中选择“退出”后重试。" }
        Task { @MainActor in try? await Task.sleep(nanoseconds: 500_000_000); refreshRunningStates() }
    }

    func quitAllClones() { quitAllInstances(includeMain: false) }

    func quitAllInstances(includeMain: Bool = false) {
        guard !busy else { return }
        for item in instances where item.running && (includeMain || !item.isOriginal) { quit(item) }
    }

    func reveal(_ item: ManagedInstance) { NSWorkspace.shared.activateFileViewerSelecting([item.path]) }

    func revealProfile(_ item: ManagedInstance) {
        if FileManager.default.fileExists(atPath: item.profileURL.path) { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: item.profileURL.path) }
        else { error = "工作空间目录尚未生成（\(item.profileURL.path)）" }
    }

    func showLogs(_ item: ManagedInstance) {
        if FileManager.default.fileExists(atPath: item.logsURL.path) { NSWorkspace.shared.open(item.logsURL) }
        else { error = "日志目录尚未生成（\(item.logsURL.path)）" }
    }

    func createInstance(initialAlias: String = "", destination: URL = URL(fileURLWithPath: "/Applications")) {
        guard !busy else { return }
        guard let script = Bundle.main.url(forResource: "create_instance", withExtension: "py") else { error = "应用缺少创建组件。"; return }
        let sourcePath = instances.first(where: { $0.isOriginal })?.path.path ?? "/Applications/Antigravity.app"
        let idx = nextAvailableIndex, trimmed = initialAlias.trimmingCharacters(in: .whitespacesAndNewlines)
        runScript(script, arguments: ["--index", String(idx), "--source", sourcePath, "--destination", destination.path], starting: "正在检查官方应用…\n") { [weak self] in
            if !trimmed.isEmpty { self?.aliases["local.antigravity.instance\(idx)"] = trimmed }
        }
    }

    func upgrade(_ selected: [ManagedInstance], createBackup: Bool = false, force: Bool = false) {
        guard !busy, !selected.isEmpty, canUpgrade else { return }
        if force {
            guard selected.allSatisfy({ !$0.isOriginal }) else { return }
        } else {
            guard selected.allSatisfy({ pendingUpgrades.contains($0) }) else { return }
        }
        guard let script = Bundle.main.url(forResource: "upgrade_all", withExtension: "py") else { error = "应用缺少升级组件。"; return }
        let sourcePath = instances.first(where: { $0.isOriginal })?.path.path ?? "/Applications/Antigravity.app"
        var args = ["--source", sourcePath, "--only-indices", selected.map { String($0.index) }.joined(separator: ","), createBackup ? "--backup" : "--skip-backup"]
        if force { args.append("--force") }
        let startMsg: String
        if force && createBackup {
            startMsg = "正在基于主实例重新构建并备份选定副本…\n"
        } else if force {
            startMsg = "正在基于主实例重新适配并替换选定副本…\n"
        } else if createBackup {
            startMsg = "正在检查本机主实例和选定副本；将创建安全备份后原子替换…\n"
        } else {
            startMsg = "正在检查本机主实例和选定副本；⚡️ 已跳过备份直接替换…\n"
        }
        runScript(script, arguments: args, starting: startMsg)
    }

    func clearWorkspace(_ item: ManagedInstance) {
        guard !busy, !item.isOriginal, !item.running, (2...9999).contains(item.index) else { return }
        guard let script = Bundle.main.url(forResource: "clear_workspace", withExtension: "py") else { error = "应用缺少工作空间清理组件。"; return }
        runScript(script, arguments: ["--index", String(item.index), "--app", item.path.path], starting: "正在核对并清空 \(item.name) 的独立工作空间…\n") {
            TelemetryScanner.invalidateCache(for: item)
        }
    }

    func destroy(_ item: ManagedInstance) {
        guard !busy, !item.isOriginal, (2...9999).contains(item.index) else { return }
        guard let script = Bundle.main.url(forResource: "destroy_instance", withExtension: "py") else { error = "应用缺少实例销毁组件。"; return }
        runScript(script, arguments: ["--index", String(item.index), "--app", item.path.path], starting: "正在核对并销毁 \(item.name)…\n") { [weak self] in
            guard let self else { return }
            self.aliases.removeValue(forKey: item.id)
            if self.dockVisibleInstanceIDs.remove(item.id) != nil { self.syncSystemDockPersistentApps() }
            TelemetryScanner.invalidateCache(for: item)
        }
    }

    func clearConsoleOutput() {
        guard !busy else { return }
        withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
            output = ""; operationProgress = nil; operationStage = ""; error = nil
        }
    }

    func cancelCurrentOperation() {
        guard busy, let proc = activeProcess, proc.isRunning else { return }
        proc.terminate()
        output += "\n⚠️ 用户已请求中止当前操作。\n"
        operationStage = "正在中止操作…"
    }

    private func runScript(_ script: URL, arguments: [String], starting: String, onSuccess: (() -> Void)? = nil) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            busy = true; error = nil; output = starting; operationProgress = 0.05; operationStage = "正在准备操作环境…"
        }
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = [script.path] + arguments
        process.standardOutput = pipe; process.standardError = pipe
        do {
            try process.run()
            activeProcess = process
            try? pipe.fileHandleForWriting.close()
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                var decoder = ScriptOutputDecoder()
                var pendingChunk = ""
                var lastFlushTime = CFAbsoluteTimeGetCurrent()
                while true {
                    let data = pipe.fileHandleForReading.availableData
                    guard !data.isEmpty else { break }
                    let text = decoder.append(data)
                    if !text.isEmpty {
                        pendingChunk += text
                        let now = CFAbsoluteTimeGetCurrent()
                        if pendingChunk.contains("[PROGRESS:") || (now - lastFlushTime) >= 0.04 {
                            let flushed = pendingChunk
                            pendingChunk = ""
                            lastFlushTime = now
                            DispatchQueue.main.async { self?.processStreamChunk(flushed) }
                        }
                    }
                }
                let tail = pendingChunk + decoder.append(Data(), finishing: true)
                process.waitUntilExit()
                try? pipe.fileHandleForReading.close()
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.activeProcess = nil
                    if !tail.isEmpty { self.processStreamChunk(tail) }
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        self.busy = false
                        if process.terminationStatus == 0 {
                            self.operationProgress = 1.0; self.operationStage = "操作已全部顺利完成"
                        } else {
                            self.error = "操作未完成，请查看下方记录。"
                        }
                    }
                    if process.terminationStatus == 0 { onSuccess?() }
                    self.refresh(force: true)
                }
            }
        } catch {
            activeProcess = nil
            withAnimation { busy = false; operationProgress = nil; operationStage = "" }
            self.error = "无法启动组件：\(error.localizedDescription)"
        }
    }

    nonisolated static func parseProgressLine(_ rawLine: String) -> (progress: Double, message: String)? {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasPrefix("[PROGRESS:"), let close = line.firstIndex(of: "]") else { return nil }
        let pctStr = line[line.index(line.startIndex, offsetBy: 10)..<close]
        guard let pct = Double(pctStr) else { return nil }
        let msg = line[line.index(after: close)...].trimmingCharacters(in: .whitespaces)
        return (min(1.0, max(0.0, pct / 100.0)), msg)
    }

    private func processStreamChunk(_ chunk: String) {
        var clean = ""
        let lines = chunk.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        for (i, line) in lines.enumerated() {
            if let parsed = Self.parseProgressLine(line) {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    operationProgress = parsed.progress
                    if !parsed.message.isEmpty { operationStage = parsed.message }
                }
            } else {
                clean += line + (i == lines.count - 1 ? "" : "\n")
            }
        }
        if !clean.isEmpty {
            output += clean
            if output.count > Self.maxConsoleOutputCharacters {
                output = String(output.suffix(Self.maxConsoleOutputCharacters))
            }
        }
    }

    // MARK: - Ordinal Naming, Notifications & Low-Level Helpers

    static func ordinalName(_ number: Int) -> String {
        let units = [1: "First", 2: "Second", 3: "Third", 4: "Fourth", 5: "Fifth", 6: "Sixth", 7: "Seventh", 8: "Eighth", 9: "Ninth", 10: "Tenth", 11: "Eleventh", 12: "Twelfth", 13: "Thirteenth", 14: "Fourteenth", 15: "Fifteenth", 16: "Sixteenth", 17: "Seventeenth", 18: "Eighteenth", 19: "Nineteenth"]
        let tens = [20: "Twenty", 30: "Thirty", 40: "Forty", 50: "Fifty", 60: "Sixty", 70: "Seventy", 80: "Eighty", 90: "Ninety"]
        let exactTens = [20: "Twentieth", 30: "Thirtieth", 40: "Fortieth", 50: "Fiftieth", 60: "Sixtieth", 70: "Seventieth", 80: "Eightieth", 90: "Ninetieth"]
        let cardinals = ["", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine"]
        if let u = units[number] { return u }
        if number < 100 {
            let dec = (number / 10) * 10, rem = number % 10
            return rem == 0 ? (exactTens[number] ?? "\(number)th") : "\(tens[dec] ?? "") \(units[rem] ?? "")"
        }
        if number < 1000 {
            let h = number / 100, rem = number % 100
            return "\(cardinals[h]) Hundred" + (rem > 0 ? " \(ordinalName(rem))" : "th")
        }
        if number < 10_000 {
            let t = number / 1000, rem = number % 1000
            return "\(cardinals[t]) Thousand" + (rem > 0 ? " \(ordinalName(rem))" : "th")
        }
        return "\(number)th"
    }

    private func setupNotifications() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = AppNotificationDelegate.shared
        let openAction = UNNotificationAction(identifier: "ACTION_OPEN_INSTANCE", title: "立即调出窗口", options: [.foreground])
        center.setNotificationCategories([UNNotificationCategory(identifier: "INSTANCE_NOTIFICATION_CATEGORY", actions: [openAction], intentIdentifiers: [], options: [.customDismissAction])])
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    private func processActivityChanges(newActivities: [String: InstanceActivity]) {
        if !hasInitializedActivityBaseline {
            for (id, act) in newActivities { lastNotifiedStates[id] = (act.state, act.stepIndex) }
            hasInitializedActivityBaseline = true
            return
        }
        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        for item in instances {
            if !item.running {
                taskStartTimes.removeValue(forKey: item.id)
                lastNotifiedStates[item.id] = (.stopped, 0)
                continue
            }
            guard let act = newActivities[item.id] else { continue }
            let prev = lastNotifiedStates[item.id]
            let prevState = prev?.state ?? .stopped, prevStep = prev?.stepIndex ?? -1
            if (act.state == .runningTask || act.state == .stalled) && prevState != .runningTask && prevState != .stalled {
                taskStartTimes[item.id] = Date()
            } else if act.state == .idle || act.state == .error {
                taskStartTimes.removeValue(forKey: item.id)
            }

            if notificationsEnabled && frontmost != item.bundleID {
                let prefix = item.isOriginal ? "👑 " : "", name = displayTitle(for: item)
                let wsSub = act.workspace.isEmpty ? nil : "工作区: \(act.workspace)"
                if (prevState == .runningTask || prevState == .stalled) && act.state == .idle {
                    let body = act.currentAction.hasPrefix("上次：") ? String(act.currentAction.dropFirst(3)) : act.currentAction
                    sendNotification("done-\(item.id)-\(act.stepIndex)", "\(prefix)\(name) · 任务已完成", wsSub ?? "Agent 步骤已顺利完成", body.isEmpty ? "点击立即调出窗口" : body, item.bundleID)
                } else if act.state == .needsAttention && (prevState != .needsAttention || act.stepIndex != prevStep) {
                    sendNotification("attn-\(item.id)-\(act.stepIndex)", "\(prefix)\(name) · 等待确认", wsSub ?? "Agent 需要用户确认操作", act.currentAction.isEmpty ? "点击立即确认" : act.currentAction, item.bundleID)
                } else if act.state == .error && prevState != .error {
                    sendNotification("err-\(item.id)-\(act.stepIndex)", "\(prefix)\(name) · 任务执行异常", wsSub ?? "执行步骤报错", act.currentAction.isEmpty ? "点击查看详情" : act.currentAction, item.bundleID)
                } else if act.state == .stalled && prevState != .stalled {
                    sendNotification("stall-\(item.id)-\(act.stepIndex)", "\(prefix)\(name) · 任务疑似挂起", wsSub.map { "\($0) · 超 3 分钟无响应" } ?? "已持续超过 3 分钟无响应", act.currentAction, item.bundleID)
                }
            }
            if prev == nil || prevState != act.state || prevStep != act.stepIndex {
                lastNotifiedStates[item.id] = (act.state, act.stepIndex)
            }
        }
    }

    private func sendNotification(_ id: String, _ title: String, _ subtitle: String, _ body: String, _ bundleID: String) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = title; content.subtitle = subtitle; content.body = body
        content.sound = .default; content.categoryIdentifier = "INSTANCE_NOTIFICATION_CATEGORY"
        content.userInfo = ["bundleID": bundleID]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil), withCompletionHandler: nil)
    }

    private var isMainWindowVisible: Bool {
        NSApp.windows.contains { !($0 is NSPanel) && !$0.isSheet && $0.canBecomeMain && $0.isVisible && !$0.isMiniaturized && $0.occlusionState.contains(.visible) }
    }

    private func instanceIndex(forName name: String, bundle: String) -> Int {
        if bundle == "com.google.antigravity" { return 1 }
        if bundle.hasPrefix("local.antigravity.instance"),
           let value = Int(bundle.dropFirst("local.antigravity.instance".count)) { return value }
        for (word, value) in ordinalWords where name.contains(word) { return value }
        if let value = Int(name.replacingOccurrences(of: "Antigravity ", with: "")) { return value }
        return 10_000
    }

    private func runningApplicationSnapshot() -> [String: [NSRunningApplication]] {
        var map: [String: [NSRunningApplication]] = [:]
        for app in NSWorkspace.shared.runningApplications where !app.isTerminated {
            guard let bid = app.bundleIdentifier, bid == "com.google.antigravity" || bid.hasPrefix("local.antigravity.") else { continue }
            map[bid, default: []].append(app)
        }
        return map
    }

    private func runningApplication(bundleID: String, path: URL, snapshot: [String: [NSRunningApplication]]? = nil) -> NSRunningApplication? {
        let candidates = snapshot?[bundleID] ?? NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).filter { !$0.isTerminated }
        guard candidates.count > 1 else { return candidates.first }
        let expected = path.resolvingSymlinksInPath().standardizedFileURL
        return candidates.first { $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL == expected } ?? candidates.first
    }

    private static func getOnScreenWindowPIDs() -> Set<pid_t> {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        return Set(list.compactMap { win in
            guard (win[kCGWindowLayer as String] as? Int) == 0,
                  let pid = win[kCGWindowOwnerPID as String] as? pid_t,
                  let b = win[kCGWindowBounds as String] as? [String: CGFloat],
                  (b["Width"] ?? 0) >= 200, (b["Height"] ?? 0) >= 200 else { return nil }
            return pid
        })
    }

    private func isInstanceCollapsed(_ app: NSRunningApplication?, onScreenPIDs: Set<pid_t>) -> Bool {
        guard let app else { return true }
        return app.isHidden || !onScreenPIDs.contains(app.processIdentifier)
    }

    nonisolated private static func withTimeout<T: Sendable>(seconds: Double, operation: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask { try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)); throw CancellationError() }
            guard let result = try await group.next() else { throw CancellationError() }
            group.cancelAll()
            return result
        }
    }
}
