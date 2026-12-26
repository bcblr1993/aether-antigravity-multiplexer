import AppKit
import Darwin
import Foundation

/// Native kernel process tree metrics via Darwin libproc (`proc_listpids` / `proc_pidinfo`) with zero subprocesses.
enum NativeProcessMonitor {
    private static var previousSamples: [String: (timestamp: Date, totalCpuNanos: UInt64)] = [:]
    private static let lock = NSLock()
    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        if info.denom == 0 { info.numer = 1; info.denom = 1 }
        return info
    }()

    private static func ticksToNanos(_ ticks: UInt64) -> UInt64 {
        let numer = UInt64(timebase.numer), denom = UInt64(timebase.denom)
        return (ticks / denom) * numer + ((ticks % denom) * numer) / denom
    }

    static func getProcessTreePids(root: pid_t) -> [pid_t] {
        guard root > 0 else { return [] }
        var pids: [pid_t] = [root], visited = Set<pid_t>([root])
        pids.reserveCapacity(24)
        visited.reserveCapacity(24)
        var capacity = 256
        var buffer = [pid_t](repeating: 0, count: capacity)
        var head = 0
        while head < pids.count {
            let parent = pids[head]
            head += 1
            var bytes = proc_listpids(UInt32(PROC_PPID_ONLY), UInt32(parent), &buffer, Int32(capacity * MemoryLayout<pid_t>.stride))
            while bytes > 0 && Int(bytes) >= capacity * MemoryLayout<pid_t>.stride {
                capacity *= 2
                buffer = [pid_t](repeating: 0, count: capacity)
                bytes = proc_listpids(UInt32(PROC_PPID_ONLY), UInt32(parent), &buffer, Int32(capacity * MemoryLayout<pid_t>.stride))
            }
            guard bytes > 0 else { continue }
            for i in 0..<(Int(bytes) / MemoryLayout<pid_t>.stride) {
                let child = buffer[i]
                if child > 0 && visited.insert(child).inserted {
                    pids.append(child)
                }
            }
        }
        return pids
    }

    static func sampleTree(root: pid_t) -> (cpuNanos: UInt64, rssBytes: Int64, processCount: Int)? {
        guard root > 0 else { return nil }
        var totalTicks: UInt64 = 0, totalRss: Int64 = 0, valid = 0
        let size = Int32(MemoryLayout<proc_taskinfo>.stride)
        for pid in getProcessTreePids(root: root) {
            var info = proc_taskinfo()
            if proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size {
                totalTicks += info.pti_total_user + info.pti_total_system
                totalRss += Int64(info.pti_resident_size)
                valid += 1
            }
        }
        return valid > 0 ? (ticksToNanos(totalTicks), totalRss, valid) : nil
    }

    static func scanResourceMetrics(instances: [ManagedInstance], runningAppPids: [String: pid_t] = [:]) -> [String: InstanceResourceMetric] {
        var results: [String: InstanceResourceMetric] = [:]
        let now = Date()
        let runningItems = instances.filter(\.running)
        lock.lock()
        defer { lock.unlock() }
        guard !runningItems.isEmpty else {
            previousSamples.removeAll()
            return results
        }
        let runningIDs = Set(runningItems.map(\.id))
        previousSamples = previousSamples.filter { runningIDs.contains($0.key) }

        for item in runningItems {
            let rootPid: pid_t? = runningAppPids[item.id] ?? {
                let apps = NSRunningApplication.runningApplications(withBundleIdentifier: item.bundleID).filter { !$0.isTerminated }
                let expected = item.path.resolvingSymlinksInPath().standardizedFileURL
                return apps.first(where: { $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL == expected })?.processIdentifier
                    ?? apps.first?.processIdentifier
            }()
            guard let root = rootPid, root > 0, let sample = sampleTree(root: root) else { continue }
            var cpuPercent = 0.0
            if let prev = previousSamples[item.id] {
                let dt = now.timeIntervalSince(prev.timestamp)
                if dt >= 0.4 {
                    let delta = sample.cpuNanos >= prev.totalCpuNanos ? (sample.cpuNanos - prev.totalCpuNanos) : 0
                    cpuPercent = min(max((Double(delta) / (dt * 1_000_000_000.0)) * 100.0, 0.0), Double(sample.processCount) * 100.0)
                }
            }
            previousSamples[item.id] = (now, sample.cpuNanos)
            results[item.id] = InstanceResourceMetric(cpuPercent: cpuPercent, rssBytes: sample.rssBytes, processCount: sample.processCount)
        }
        return results
    }
}

/// Transcript activity & zero-subprocess disk telemetry scanner.
enum TelemetryScanner {
    private static let cacheLock = NSLock()
    private static var stoppedActivityCache: [String: InstanceActivity] = [:]
    private static var lastKnownTranscripts: [URL: (url: URL, date: Date, convID: String)] = [:]
    private static var lastDirectoryScanTime: [URL: Date] = [:]
    private static var parsedTailCache: [URL: (modDate: Date, isRunning: Bool, cachedAt: Date, activity: InstanceActivity)] = [:]
    private static var appBundleSizeCache: [String: (modDate: Date, bytes: Int64)] = [:]
    private static var diskUsageCache: [String: (cachedAt: Date, profileMtime: Date, userDataMtime: Date, logsMtime: Date, usage: InstanceDiskUsage)] = [:]
    private static let maxTailCacheEntries = 64
    private static let htmlCommentRegex = try? NSRegularExpression(pattern: #"<!--[\s\S]*?-->"#)
    private static let markdownTokenRegex = try? NSRegularExpression(pattern: #"[#*`>-]+"#)

    static func clearStoppedCache() {
        cacheLock.lock(); stoppedActivityCache.removeAll(); cacheLock.unlock()
    }

    static func invalidateCache(for item: ManagedInstance) {
        let prefix = item.profileURL.standardizedFileURL.path + "/"
        cacheLock.lock()
        stoppedActivityCache.removeValue(forKey: item.id)
        lastKnownTranscripts.removeValue(forKey: item.profileURL)
        lastDirectoryScanTime.removeValue(forKey: item.profileURL)
        appBundleSizeCache.removeValue(forKey: item.id)
        diskUsageCache.removeValue(forKey: item.id)
        parsedTailCache = parsedTailCache.filter { !$0.key.standardizedFileURL.path.hasPrefix(prefix) }
        cacheLock.unlock()
    }

    static func pruneCaches(validIDs: Set<String>, validProfiles: Set<URL>) {
        let validPrefixes = validProfiles.map { $0.standardizedFileURL.path + "/" }
        cacheLock.lock()
        stoppedActivityCache = stoppedActivityCache.filter { validIDs.contains($0.key) }
        appBundleSizeCache = appBundleSizeCache.filter { validIDs.contains($0.key) }
        diskUsageCache = diskUsageCache.filter { validIDs.contains($0.key) }
        lastKnownTranscripts = lastKnownTranscripts.filter { validProfiles.contains($0.key) }
        lastDirectoryScanTime = lastDirectoryScanTime.filter { validProfiles.contains($0.key) }
        parsedTailCache = parsedTailCache.filter { entry in
            let p = entry.key.standardizedFileURL.path
            return validPrefixes.contains { p.hasPrefix($0) }
        }
        cacheLock.unlock()
    }

    static func scan(instances: [ManagedInstance], knownConvIDs: [String: String] = [:]) -> [String: InstanceActivity] {
        var results: [String: InstanceActivity] = [:]
        for item in instances {
            if !item.running {
                cacheLock.lock()
                let cached = stoppedActivityCache[item.id]
                cacheLock.unlock()
                if let cached { results[item.id] = cached; continue }

                var stopped = InstanceActivity.stopped
                if let latest = findTranscript(in: item.profileURL, knownConvID: knownConvIDs[item.id]) {
                    let parsed = parseTranscriptTail(at: latest.url, modDate: latest.date, isRunning: false, convID: latest.convID)
                    stopped.workspace = parsed.workspace
                    stopped.lastUpdatedLabel = parsed.lastUpdatedLabel
                    stopped.stepIndex = parsed.stepIndex
                    stopped.latestConversationID = parsed.latestConversationID
                    if !parsed.currentAction.isEmpty {
                        stopped.currentAction = withPreviousPrefix(parsed.currentAction)
                    }
                }
                cacheLock.lock(); stoppedActivityCache[item.id] = stopped; cacheLock.unlock()
                results[item.id] = stopped
            } else {
                cacheLock.lock(); stoppedActivityCache.removeValue(forKey: item.id); cacheLock.unlock()
                if let latest = findTranscript(in: item.profileURL, knownConvID: knownConvIDs[item.id]) {
                    results[item.id] = parseTranscriptTail(at: latest.url, modDate: latest.date, isRunning: true, convID: latest.convID)
                } else {
                    results[item.id] = InstanceActivity(state: .idle, currentAction: "等待新对话指令", workspace: item.profile, lastUpdatedLabel: "刚刚")
                }
            }
        }
        return results
    }

    static func findTranscript(in profileURL: URL, knownConvID: String?) -> (url: URL, date: Date, convID: String)? {
        let now = Date()
        cacheLock.lock()
        let cached = lastKnownTranscripts[profileURL]
        let lastScan = lastDirectoryScanTime[profileURL]
        cacheLock.unlock()

        if let knownConvID, !knownConvID.isEmpty {
            if let cached, cached.convID == knownConvID,
               let modDate = (try? cached.url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate {
                let updated = (cached.url, modDate, knownConvID)
                cacheLock.lock(); lastKnownTranscripts[profileURL] = updated; cacheLock.unlock()
                return updated
            }
            let fm = FileManager.default
            if let dirs = try? fm.contentsOfDirectory(at: profileURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                for dir in dirs {
                    let transcript = dir.appendingPathComponent("brain").appendingPathComponent(knownConvID).appendingPathComponent(".system_generated/logs/transcript.jsonl")
                    if let modDate = (try? transcript.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate {
                        let found = (transcript, modDate, knownConvID)
                        cacheLock.lock(); lastKnownTranscripts[profileURL] = found; cacheLock.unlock()
                        return found
                    }
                }
            }
        }
        if let cached, let modDate = (try? cached.url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate {
            let recent = lastScan.map { now.timeIntervalSince($0) < 15.0 } ?? false
            if abs(modDate.timeIntervalSinceNow) < 30 || recent {
                let updated = (cached.url, modDate, cached.convID)
                cacheLock.lock(); lastKnownTranscripts[profileURL] = updated; cacheLock.unlock()
                return updated
            }
        }
        cacheLock.lock(); lastDirectoryScanTime[profileURL] = now; cacheLock.unlock()
        if let latest = latestTranscript(in: profileURL) {
            cacheLock.lock(); lastKnownTranscripts[profileURL] = latest; cacheLock.unlock()
            return latest
        }
        return nil
    }

    static func scanResourceMetrics(instances: [ManagedInstance], runningAppPids: [String: pid_t] = [:]) -> [String: InstanceResourceMetric] {
        NativeProcessMonitor.scanResourceMetrics(instances: instances, runningAppPids: runningAppPids)
    }

    static func scanDiskUsage(for item: ManagedInstance) -> InstanceDiskUsage {
        let now = Date()
        let profileMtime = (try? item.profileURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        let userDataMtime = (try? item.userDataURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        let logsMtime = (try? item.logsURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        cacheLock.lock()
        let cachedUsage = diskUsageCache[item.id]
        cacheLock.unlock()
        if let cachedUsage {
            let age = now.timeIntervalSince(cachedUsage.cachedAt)
            if age < 15.0 || (age < 45.0 && cachedUsage.profileMtime == profileMtime && cachedUsage.userDataMtime == userDataMtime && cachedUsage.logsMtime == logsMtime) {
                return cachedUsage.usage
            }
        }

        let profileBytes = directoryAllocatedBytes(at: item.profileURL)
        let userDataBytes = directoryAllocatedBytes(at: item.userDataURL) + directoryAllocatedBytes(at: item.logsURL)
        let modDate = (try? item.path.appendingPathComponent("Contents/Info.plist").resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast

        cacheLock.lock(); let cached = appBundleSizeCache[item.id]; cacheLock.unlock()
        let appBundleBytes: Int64
        if let cached, cached.modDate == modDate, cached.bytes > 0 {
            appBundleBytes = cached.bytes
        } else {
            let computed = directoryAllocatedBytes(at: item.path)
            if computed > 0 { cacheLock.lock(); appBundleSizeCache[item.id] = (modDate, computed); cacheLock.unlock() }
            appBundleBytes = computed
        }
        let usage = InstanceDiskUsage(profileBytes: profileBytes, userDataBytes: userDataBytes, appBundleBytes: appBundleBytes)
        cacheLock.lock()
        diskUsageCache[item.id] = (now, profileMtime, userDataMtime, logsMtime, usage)
        cacheLock.unlock()
        return usage
    }

    static func scanDiskUsages(instances: [ManagedInstance]) -> [String: InstanceDiskUsage] {
        Dictionary(uniqueKeysWithValues: instances.map { ($0.id, scanDiskUsage(for: $0)) })
    }

    static func allocatedBytes(at url: URL) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        if !isDir.boolValue {
            let values = try? url.resourceValues(forKeys: keys)
            return Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
        }
        guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: []) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: keys), values.isRegularFile == true {
                total += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
            }
        }
        return total
    }

    private static func directoryAllocatedBytes(at url: URL) -> Int64 {
        allocatedBytes(at: url)
    }

    private static func latestTranscript(in profileURL: URL) -> (url: URL, date: Date, convID: String)? {
        let fm = FileManager.default
        guard let topDirs = try? fm.contentsOfDirectory(at: profileURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return nil }
        var newestURL: URL?, newestDate = Date.distantPast, newestConvID = ""
        for dir in topDirs {
            guard let convDirs = try? fm.contentsOfDirectory(at: dir.appendingPathComponent("brain"), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for conv in convDirs {
                let transcript = conv.appendingPathComponent(".system_generated/logs/transcript.jsonl")
                if let modDate = (try? transcript.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate, modDate > newestDate {
                    newestDate = modDate; newestURL = transcript; newestConvID = conv.lastPathComponent
                }
            }
        }
        return newestURL.map { ($0, newestDate, newestConvID) }
    }

    private static func parseTranscriptTail(at url: URL, modDate: Date, isRunning: Bool, convID: String) -> InstanceActivity {
        let now = Date()
        cacheLock.lock(); let cached = parsedTailCache[url]; cacheLock.unlock()
        if let cached, cached.modDate == modDate, cached.isRunning == isRunning, now.timeIntervalSince(cached.cachedAt) < 10.0 {
            return cached.activity
        }
        let activity = parseTranscriptTailUncached(at: url, modDate: modDate, isRunning: isRunning, convID: convID)
        cacheLock.lock()
        parsedTailCache[url] = (modDate, isRunning, now, activity)
        if parsedTailCache.count > maxTailCacheEntries {
            parsedTailCache = parsedTailCache.filter { now.timeIntervalSince($0.value.cachedAt) < 120.0 }
            if parsedTailCache.count > maxTailCacheEntries {
                let oldest = parsedTailCache.sorted { $0.value.cachedAt < $1.value.cachedAt }.prefix(parsedTailCache.count - maxTailCacheEntries)
                for (k, _) in oldest { parsedTailCache.removeValue(forKey: k) }
            }
        }
        cacheLock.unlock()
        return activity
    }

    private static func parseTranscriptTailUncached(at url: URL, modDate: Date, isRunning: Bool, convID: String) -> InstanceActivity {
        let age = max(0, Date().timeIntervalSince(modDate))
        let ageLabel = formatRelativeAge(age)
        func build(_ state: TaskRunState, _ action: String, workspace: String = "", stepIndex: Int = 0) -> InstanceActivity {
            InstanceActivity(
                state: isRunning ? state : .stopped,
                currentAction: isRunning ? action : withPreviousPrefix(action),
                workspace: workspace,
                lastUpdatedLabel: ageLabel,
                stepIndex: stepIndex,
                latestConversationID: convID
            )
        }

        guard let handle = try? FileHandle(forReadingFrom: url) else { return build(.idle, "已启动就绪") }
        defer { try? handle.close() }
        let fileSize = (try? handle.seekToEnd()) ?? 0
        let readBytes = min(fileSize, 32_768)
        try? handle.seek(toOffset: fileSize - readBytes)
        guard let text = String(data: handle.readDataToEndOfFile(), encoding: .utf8) else { return build(.idle, "已启动就绪") }

        var lines = text.split(separator: "\n", omittingEmptySubsequences: true)
        if fileSize > readBytes && lines.count > 1 { lines.removeFirst() }
        let parsedSteps = lines.suffix(8).compactMap {
            $0.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        }
        guard let last = parsedSteps.last else { return build(.idle, "等待新对话指令") }

        let workspace = extractWorkspace(from: parsedSteps)
        let stepIndex = last["step_index"] as? Int ?? 0
        let lastType = last["type"] as? String ?? ""
        let lastStatus = last["status"] as? String ?? ""
        let (recentTool, recentAction, recentTarget) = extractRecentToolInfo(from: parsedSteps)
        let recentPrompt = parsedSteps.reversed().compactMap { step -> String? in
            guard (step["type"] as? String) == "USER_INPUT", let c = step["content"] as? String else { return nil }
            let cleaned = cleanSnippet(c)
            return cleaned.isEmpty ? nil : cleaned
        }.first ?? ""

        if let tools = last["tool_calls"] as? [[String: Any]], let firstTool = tools.first {
            let toolName = firstTool["name"] as? String ?? "tool"
            let rawAction = ((firstTool["args"] as? [String: Any])?["toolAction"] as? String)
                ?? ((firstTool["args"] as? [String: Any])?["toolSummary"] as? String) ?? ""
            var actionText = rawAction.trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            if actionText.isEmpty { actionText = recentTarget.isEmpty ? "调用工具 \(toolName)" : "操作 \(recentTarget)" }
            if isRunning && toolName == "ask_question" && age < 1800 {
                return build(.needsAttention, "等待确认：\(actionText)", workspace: workspace, stepIndex: stepIndex)
            }
            if !isRunning { return build(.stopped, actionText, workspace: workspace, stepIndex: stepIndex) }
            if age >= 600 { return build(.idle, "就绪 · 上次：\(actionText)", workspace: workspace, stepIndex: stepIndex) }
            return build(age >= 180 ? .stalled : .runningTask, age >= 180 ? "⚠️ 疑似挂起（\(ageLabel)无响应）：\(actionText)" : actionText, workspace: workspace, stepIndex: stepIndex)
        }

        if lastType == "PLANNER_RESPONSE" && lastStatus == "DONE" {
            let summary = cleanSnippet(last["content"] as? String ?? "")
            let action = !summary.isEmpty ? summary
                : (!recentAction.isEmpty ? "已完成：\(recentAction)"
                : (!recentPrompt.isEmpty ? (isRunning ? "就绪 · 上次：\(recentPrompt)" : recentPrompt) : "任务已完成 · 等待新指令"))
            return build(.idle, action, workspace: workspace, stepIndex: stepIndex)
        }
        if (lastStatus == "ERROR" || lastType == "ERROR_MESSAGE") && isRunning && age < 600 {
            return build(.error, "步骤执行报错，请检查实例", workspace: workspace, stepIndex: stepIndex)
        }
        if lastType == "USER_INPUT" && isRunning {
            let prompt = cleanSnippet(last["content"] as? String ?? "")
            if age >= 600 { return build(.idle, prompt.isEmpty ? "等待新对话指令" : "就绪 · 上次：\(prompt)", workspace: workspace, stepIndex: stepIndex) }
            let stalled = age >= 120
            let action = stalled ? "⚠️ 疑似挂起（\(ageLabel)无响应）：\(prompt)" : (prompt.isEmpty ? "正在思考并规划任务…" : "正在处理：\(prompt)")
            return build(stalled ? .stalled : .runningTask, action, workspace: workspace, stepIndex: stepIndex)
        }
        if (lastType == "SYSTEM_MESSAGE" || lastType == "ERROR_MESSAGE") && isRunning {
            return build(.idle, recentAction.isEmpty ? "后台任务完成 · 等待新指令" : "已完成：\(recentAction)", workspace: workspace, stepIndex: stepIndex)
        }
        if lastType == "GENERIC" && isRunning {
            let doneDesc = !recentAction.isEmpty ? "已完成：\(recentAction)"
                : (!recentTarget.isEmpty ? "已完成：\(recentTarget)" : (!recentTool.isEmpty ? "完成 \(recentTool)" : "任务已完成 · 等待新指令"))
            if lastStatus == "RUNNING" {
                let desc = recentAction.isEmpty ? "正在后台执行任务…" : "正在执行：\(recentAction)"
                return build(age >= 180 ? .stalled : .runningTask, age >= 180 ? "⚠️ 疑似挂起（\(ageLabel)无响应）：\(desc)" : desc, workspace: workspace, stepIndex: stepIndex)
            }
            if age < 3 {
                return build(.runningTask, recentAction.isEmpty ? "操作已完成" : "完成操作：\(recentAction)", workspace: workspace, stepIndex: stepIndex)
            }
            return build(.idle, doneDesc, workspace: workspace, stepIndex: stepIndex)
        }
        if isRunning && lastStatus == "RUNNING" && age < 600 {
            let desc = recentAction.isEmpty ? "正在后台执行任务…" : "正在执行：\(recentAction)"
            return build(age >= 180 ? .stalled : .runningTask, age >= 180 ? "⚠️ 疑似挂起（\(ageLabel)无响应）：\(desc)" : desc, workspace: workspace, stepIndex: stepIndex)
        }

        let rawContent = last["content"] as? String ?? ""
        let isSystem = rawContent.hasPrefix("Created At:") || rawContent.hasPrefix("The following is a <SYSTEM_MESSAGE>")
            || rawContent.hasPrefix("[Message]") || ["GENERIC", "SYSTEM_MESSAGE", "ERROR_MESSAGE"].contains(lastType)
        let fallback = (!isSystem && !rawContent.isEmpty) ? cleanSnippet(rawContent)
            : (!recentAction.isEmpty ? "已完成：\(recentAction)"
            : (!recentPrompt.isEmpty ? (isRunning ? "就绪 · 上次：\(recentPrompt)" : recentPrompt) : "任务已完成 · 等待新指令"))
        return build(.idle, fallback, workspace: workspace, stepIndex: stepIndex)
    }

    private static func extractWorkspace(from steps: [[String: Any]]) -> String {
        for step in steps.reversed() {
            guard let tools = step["tool_calls"] as? [[String: Any]] else { continue }
            for tool in tools {
                guard let args = tool["args"] as? [String: Any] else { continue }
                for key in ["Cwd", "TargetFile", "AbsolutePath"] {
                    if let raw = args[key] as? String {
                        let cleaned = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                        guard cleaned.hasPrefix("/") else { continue }
                        let urlPath = URL(fileURLWithPath: cleaned)
                        let candidate = key == "Cwd" ? urlPath.lastPathComponent : urlPath.deletingLastPathComponent().lastPathComponent
                        if isValidWorkspaceCandidate(candidate, fullPath: cleaned) { return candidate }
                    }
                }
            }
        }
        return ""
    }

    private static func extractRecentToolInfo(from steps: [[String: Any]]) -> (name: String, action: String, target: String) {
        for step in steps.reversed() {
            guard let tools = step["tool_calls"] as? [[String: Any]], let first = tools.first else { continue }
            let name = first["name"] as? String ?? ""
            let args = first["args"] as? [String: Any]
            let action = (args?["toolAction"] as? String) ?? (args?["toolSummary"] as? String) ?? ""
            var target = ""
            if let path = (args?["TargetFile"] as? String) ?? (args?["AbsolutePath"] as? String) {
                target = URL(fileURLWithPath: path).lastPathComponent
            } else if let cmd = args?["CommandLine"] as? String, let firstPart = cmd.split(separator: " ").first {
                target = String(firstPart)
            }
            return (name, action, target)
        }
        return ("", "", "")
    }

    private static func withPreviousPrefix(_ text: String) -> String {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("就绪 · 上次：") {
            cleaned = String(cleaned.dropFirst("就绪 · ".count))
        }
        guard !cleaned.isEmpty else { return "" }
        while cleaned.hasPrefix("上次：") && cleaned.dropFirst(3).hasPrefix("上次：") {
            cleaned = String(cleaned.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !cleaned.hasPrefix("上次：") {
            return "上次：\(cleaned)"
        }
        return cleaned
    }

    private static func cleanSnippet(_ raw: String) -> String {
        var stripped = raw
            .replacingOccurrences(of: "<USER_REQUEST>", with: "")
            .replacingOccurrences(of: "</USER_REQUEST>", with: "")
        if let rx = htmlCommentRegex {
            stripped = rx.stringByReplacingMatches(in: stripped, range: NSRange(stripped.startIndex..., in: stripped), withTemplate: "")
        }
        if let rx = markdownTokenRegex {
            stripped = rx.stringByReplacingMatches(in: stripped, range: NSRange(stripped.startIndex..., in: stripped), withTemplate: " ")
        }
        let firstLine = stripped.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty && !$0.hasPrefix("Created At:") && !$0.hasPrefix("The current local time") } ?? ""
        return String(firstLine.prefix(48))
    }

    private static func isValidWorkspaceCandidate(_ name: String, fullPath: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "/" || trimmed.hasPrefix(".") || ["brain", "tmp", "scratch"].contains(trimmed) { return false }
        if UUID(uuidString: trimmed) != nil || (trimmed.count > 30 && trimmed.contains("-")) { return false }
        return !fullPath.contains("/.gemini") && !fullPath.contains("/brain/") && !fullPath.contains(".system_generated")
    }

    private static func formatRelativeAge(_ seconds: TimeInterval) -> String {
        if seconds < 15 { return "刚刚" }
        if seconds < 60 { return "\(Int(seconds))秒前" }
        if seconds < 3600 { return "\(Int(seconds / 60))分钟前" }
        if seconds < 86400 { return "\(Int(seconds / 3600))小时前" }
        return "\(Int(seconds / 86400))天前"
    }
}

enum InstanceLogLevel: String, CaseIterable, Sendable {
    case info, warning, error
    var label: String {
        switch self {
        case .info: return "信息"
        case .warning: return "警告"
        case .error: return "错误"
        }
    }
}

struct InstanceLogEntry: Identifiable, Equatable, Sendable {
    let id: Int
    let source: String
    let timestamp: String
    let level: InstanceLogLevel
    let message: String
}

struct InstanceLogAnomaly: Identifiable, Equatable, Sendable {
    var id: String { title }
    let title: String
    let detail: String
    let count: Int
    let isError: Bool
}

struct InstanceLogReport: Equatable, Sendable {
    var mainLogBytes: Int64 = 0
    var serverLogBytes: Int64 = 0
    var errorCount: Int = 0
    var warningCount: Int = 0
    var entries: [InstanceLogEntry] = []
    var anomalies: [InstanceLogAnomaly] = []
    var totalBytes: Int64 { mainLogBytes + serverLogBytes }
}

/// Tail-only (max 64 KB per log) diagnostic analyzer for Electron `main.log` and Go `language_server.log`.
enum InstanceLogAnalyzer {
    private static let glogPrefix = "ERROR: logging before google.Init: "
    private static let tailLimitBytes: UInt64 = 65_536

    static func analyze(logsURL: URL) -> InstanceLogReport {
        let mainURL = logsURL.appendingPathComponent("main.log")
        let lsURL = logsURL.appendingPathComponent("language_server.log")
        let (mainBytes, mainTail) = readTail(at: mainURL)
        let (lsBytes, lsTail) = readTail(at: lsURL)

        var entries: [InstanceLogEntry] = []
        var nextID = 1
        for raw in mainTail {
            let parsed = parseMainLine(raw, id: nextID)
            entries.append(parsed); nextID += 1
        }
        for raw in lsTail {
            let parsed = parseServerLine(raw, id: nextID)
            entries.append(parsed); nextID += 1
        }

        let errors = entries.filter { $0.level == .error }.count
        let warnings = entries.filter { $0.level == .warning }.count
        return InstanceLogReport(
            mainLogBytes: mainBytes,
            serverLogBytes: lsBytes,
            errorCount: errors,
            warningCount: warnings,
            entries: Array(entries.suffix(160)),
            anomalies: summarizeAnomalies(from: entries)
        )
    }

    private static func readTail(at url: URL) -> (Int64, [String]) {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return (0, []) }
        defer { try? handle.close() }
        let total = (try? handle.seekToEnd()) ?? 0
        guard total > 0 else { return (0, []) }
        let chunk = min(total, tailLimitBytes)
        try? handle.seek(toOffset: total - chunk)
        let text = String(decoding: handle.readDataToEndOfFile(), as: UTF8.self)
        var lines = text.split(whereSeparator: \.isNewline).map(String.init)
        if total > chunk, lines.count > 1 { lines.removeFirst() }
        return (Int64(total), lines)
    }

    static func parseMainLine(_ raw: String, id: Int) -> InstanceLogEntry {
        var rest = raw.trimmingCharacters(in: .whitespaces)
        var ts = ""
        if rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
            ts = String(rest[rest.index(after: rest.startIndex)..<close])
            rest = String(rest[rest.index(after: close)...]).trimmingCharacters(in: .whitespaces)
        }
        var level: InstanceLogLevel = .info
        if rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
            let tag = rest[rest.index(after: rest.startIndex)..<close].lowercased()
            if tag.contains("err") { level = .error }
            else if tag.contains("warn") { level = .warning }
            rest = String(rest[rest.index(after: close)...]).trimmingCharacters(in: .whitespaces)
        }
        return InstanceLogEntry(id: id, source: "main.log", timestamp: ts, level: level, message: rest)
    }

    static func parseServerLine(_ raw: String, id: Int) -> InstanceLogEntry {
        var line = raw.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix(glogPrefix) { line = String(line.dropFirst(glogPrefix.count)) }
        var level: InstanceLogLevel = .info
        var ts = ""
        if let first = line.first, "IWEF".contains(first), line.count > 20 {
            let digits = line.dropFirst().prefix(4)
            if digits.allSatisfy(\.isNumber) {
                level = (first == "E" || first == "F") ? .error : (first == "W" ? .warning : .info)
                if let bracket = line.firstIndex(of: "]") {
                    let header = line[line.index(after: line.startIndex)..<bracket]
                    ts = header.split(separator: " ").prefix(2).joined(separator: " ")
                    line = String(line[line.index(after: bracket)...]).trimmingCharacters(in: .whitespaces)
                }
            }
        }
        return InstanceLogEntry(id: id, source: "language_server.log", timestamp: ts, level: level, message: line)
    }

    private static func summarizeAnomalies(from entries: [InstanceLogEntry]) -> [InstanceLogAnomaly] {
        var auth = 0, net = 0, webview = 0
        for e in entries where e.level != .info {
            let m = e.message
            if m.contains("not logged into Antigravity") || m.contains("token source") || m.contains("keyring") { auth += 1 }
            else if m.contains("ERR_TIMED_OUT") || m.contains("ERR_CONNECTION_REFUSED") || m.contains("DataChannel error") || m.contains("Failed to proxy") { net += 1 }
            else if m.contains("webContents") || m.contains("ERR_BLOCKED_BY_RESPONSE") { webview += 1 }
        }
        var out: [InstanceLogAnomaly] = []
        if auth > 0 { out.append(InstanceLogAnomaly(title: "登录凭据未就绪", detail: "检测到 OAuth Token 未授权或已失效，启动实例完成 Google 登录即可恢复。", count: auth, isError: true)) }
        if net > 0 { out.append(InstanceLogAnomaly(title: "本地代理或远控连接波动", detail: "检测到临时端口连接拒绝、超时或 Mesh DataChannel 重置记录。", count: net, isError: false)) }
        if webview > 0 { out.append(InstanceLogAnomaly(title: "内置浏览器 Guest 视图回收提示", detail: "内置预览标签页关闭后残留清理回调，不影响主会话稳定性。", count: webview, isError: false)) }
        return out
    }
}

struct StorageHygieneItem: Identifiable, Equatable, Sendable {
    var id: String { url.standardizedFileURL.path }
    let title: String
    let category: String
    let url: URL
    let bytes: Int64
    var formattedSize: String { InstanceDiskUsage.formatBytes(bytes) }
    var displayPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        let raw = url.standardizedFileURL.path
        return raw.hasPrefix(home + "/") ? "~" + String(raw.dropFirst(home.count)) : raw
    }
}

/// Read-only inspector and confirmation-gated cleaner for historical upgrade backups, obsolete legacy state, and uninstalled clone orphan logs.
enum StorageHygieneScanner {
    static func scan(
        installedInstances: [ManagedInstance],
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [StorageHygieneItem] {
        let fm = FileManager.default
        let appSupportMux = homeDirectory.appendingPathComponent("Library/Application Support/Antigravity Multiplexer")
        let backupsDir = appSupportMux.appendingPathComponent("Backups")
        var items: [StorageHygieneItem] = []

        if let entries = try? fm.contentsOfDirectory(at: backupsDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let bytes = TelemetryScanner.allocatedBytes(at: entry)
                items.append(StorageHygieneItem(title: entry.lastPathComponent, category: "历史升级备份", url: entry, bytes: bytes))
            }
        }

        let legacyHistory = appSupportMux.appendingPathComponent("task_history.json")
        if fm.fileExists(atPath: legacyHistory.path) {
            items.append(StorageHygieneItem(title: "task_history.json", category: "旧版状态残留", url: legacyHistory, bytes: TelemetryScanner.allocatedBytes(at: legacyHistory)))
        }

        let rollbackDir = appSupportMux.appendingPathComponent("ManagerRollback")
        var isRollbackDir: ObjCBool = false
        if fm.fileExists(atPath: rollbackDir.path, isDirectory: &isRollbackDir), isRollbackDir.boolValue,
           let contents = try? fm.contentsOfDirectory(atPath: rollbackDir.path), contents.isEmpty {
            items.append(StorageHygieneItem(title: "ManagerRollback (空目录)", category: "旧版状态残留", url: rollbackDir, bytes: 0))
        }

        let installedNames = Set(installedInstances.map(\.name))
        let appRoots = [URL(fileURLWithPath: "/Applications"), homeDirectory.appendingPathComponent("Applications")]
        let logsRoot = homeDirectory.appendingPathComponent("Library/Logs")
        let appSupportRoot = homeDirectory.appendingPathComponent("Library/Application Support")
        if let logDirs = try? fm.contentsOfDirectory(at: logsRoot, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for dir in logDirs.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let name = dir.lastPathComponent
                guard name.hasPrefix("Antigravity "), name != "Antigravity Multiplexer", !installedNames.contains(name) else { continue }
                let appExists = appRoots.contains { fm.fileExists(atPath: $0.appendingPathComponent("\(name).app").path) }
                let userDataExists = fm.fileExists(atPath: appSupportRoot.appendingPathComponent(name).path)
                guard !appExists && !userDataExists else { continue }
                items.append(StorageHygieneItem(title: name, category: "已卸载分身孤儿日志", url: dir, bytes: TelemetryScanner.allocatedBytes(at: dir)))
            }
        }
        return items
    }

    static func removeConfirmedItems(
        _ items: [StorageHygieneItem],
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> (removedCount: Int, freedBytes: Int64) {
        let fm = FileManager.default
        let muxPrefix = homeDirectory.appendingPathComponent("Library/Application Support/Antigravity Multiplexer").standardizedFileURL.path + "/"
        let logsPrefix = homeDirectory.appendingPathComponent("Library/Logs/Antigravity ").standardizedFileURL.path
        var removed = 0
        var freed: Int64 = 0
        for item in items {
            let path = item.url.standardizedFileURL.path
            let allowed = path.hasPrefix(muxPrefix) || (path.hasPrefix(logsPrefix) && path != homeDirectory.appendingPathComponent("Library/Logs/Antigravity Multiplexer").standardizedFileURL.path)
            guard allowed, fm.fileExists(atPath: path) else { continue }
            if (try? fm.removeItem(atPath: path)) != nil {
                removed += 1
                freed += item.bytes
            }
        }
        return (removed, freed)
    }
}
