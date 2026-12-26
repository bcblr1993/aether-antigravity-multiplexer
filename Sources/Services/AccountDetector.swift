import Foundation
import Security

/// Zero-permission, zero-network local Google account detector with mtime & TTL caching.
enum AccountDetector {
    private static let cacheLock = NSLock()
    private static var keychainCache: (checkedAt: Date, hasCredential: Bool)?
    private static var jsonEmailCache: [String: (modDate: Date, size: Int64, email: String)] = [:]
    private static let keychainCacheTTL: TimeInterval = 30.0
    private static let maxJsonCacheEntries = 64

    private static let legacyTokenMap: [Int: String] = [
        2: "second-standalone-oauth-token",
        3: "thirdx-standalone-oauth-token",
        4: "fourth-standalone-oauth-token",
        5: "fifthx-standalone-oauth-token",
        6: "sixthx-standalone-oauth-token",
        7: "sevent-standalone-oauth-token",
    ]

    static func invalidateCache() {
        cacheLock.lock()
        keychainCache = nil
        jsonEmailCache.removeAll()
        cacheLock.unlock()
    }

    static func maskEmail(_ email: String) -> String {
        guard let atIndex = email.firstIndex(of: "@") else { return email }
        let local = email[..<atIndex]
        let domain = email[email.index(after: atIndex)...]
        return "\(local.prefix(min(2, local.count)))***@\(domain)"
    }

    static func hasActiveCredential(for item: ManagedInstance, homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let geminiDir = homeDirectory.appendingPathComponent(".gemini")
        var candidates: [String] = []
        if item.isOriginal || item.index == 1 {
            candidates.append("jetski-standalone-oauth-token")
            candidates.append("jetski-standalone-oauth-token-unified")
        } else {
            if !item.bundleID.hasPrefix("local.antigravity.instance"), let legacy = legacyTokenMap[item.index] {
                candidates.append(legacy)
                candidates.append("\(legacy)-unified")
            }
            let managedKey = String(format: "ag%04d-standalone-oauth-token", item.index)
            candidates.append(managedKey)
            candidates.append("\(managedKey)-unified")
        }
        let fm = FileManager.default
        if candidates.contains(where: { file in
            let path = geminiDir.appendingPathComponent(file).path
            guard let attrs = try? fm.attributesOfItem(atPath: path),
                  let size = (attrs[.size] as? NSNumber)?.int64Value else { return false }
            return size > 0
        }) {
            return true
        }
        if item.isOriginal || item.index == 1 {
            let scopeURL = homeDirectory.appendingPathComponent("Library/Application Support/Antigravity/credential-user-scope")
            if let attrs = try? fm.attributesOfItem(atPath: scopeURL.path),
               let size = (attrs[.size] as? NSNumber)?.int64Value, size > 0,
               let raw = try? String(contentsOf: scopeURL, encoding: .utf8),
               !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return true
            }
            if homeDirectory.standardizedFileURL == fm.homeDirectoryForCurrentUser.standardizedFileURL,
               hasOriginalKeychainCredential() {
                return true
            }
        }
        return false
    }

    /// Queries macOS Keychain attributes only (never reads secret data) with a 30s TTL to avoid redundant securityd IPC.
    private static func hasOriginalKeychainCredential() -> Bool {
        let now = Date()
        cacheLock.lock()
        if let cached = keychainCache, now.timeIntervalSince(cached.checkedAt) < keychainCacheTTL {
            cacheLock.unlock()
            return cached.hasCredential
        }
        cacheLock.unlock()

        var matched = false
        for account in ["antigravity", "antigravity-unified"] {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "gemini",
                kSecAttrAccount as String: account,
                kSecReturnAttributes as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne,
            ]
            var result: CFTypeRef?
            if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess {
                matched = true
                break
            }
        }
        cacheLock.lock()
        keychainCache = (now, matched)
        cacheLock.unlock()
        return matched
    }

    private static func cachedEmail(from fileURL: URL, keys: [String]) -> String {
        let path = fileURL.standardizedFileURL.path
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let modDate = attrs[.modificationDate] as? Date,
              let size = (attrs[.size] as? NSNumber)?.int64Value, size > 0 else {
            return ""
        }
        cacheLock.lock()
        if let hit = jsonEmailCache[path], hit.modDate == modDate, hit.size == size {
            cacheLock.unlock()
            return hit.email
        }
        cacheLock.unlock()

        var extracted = ""
        if let data = try? Data(contentsOf: fileURL),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for key in keys {
                if let raw = (json[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
                    extracted = raw
                    break
                }
            }
        }
        cacheLock.lock()
        if jsonEmailCache.count >= maxJsonCacheEntries && jsonEmailCache[path] == nil {
            jsonEmailCache.removeAll(keepingCapacity: true)
        }
        jsonEmailCache[path] = (modDate, size, extracted)
        cacheLock.unlock()
        return extracted
    }

    static func detect(for item: ManagedInstance, homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> InstanceAccountInfo {
        guard hasActiveCredential(for: item, homeDirectory: homeDirectory) else { return .unauthenticated }

        var foundEmail = cachedEmail(
            from: item.userDataURL.appendingPathComponent("app_storage.json"),
            keys: ["agy.onboarding.lastLoginUsername", "jetski.onboarding.lastLoginUsername"]
        )
        if foundEmail.isEmpty && item.isOriginal {
            foundEmail = cachedEmail(
                from: homeDirectory.appendingPathComponent(".gemini/google_accounts.json"),
                keys: ["active"]
            )
        }
        return InstanceAccountInfo(email: foundEmail.isEmpty ? "已授权独立账号" : foundEmail, isLoggedIn: true)
    }

    static func detectAll(for instances: [ManagedInstance], homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> [String: InstanceAccountInfo] {
        Dictionary(uniqueKeysWithValues: instances.map { ($0.id, detect(for: $0, homeDirectory: homeDirectory)) })
    }
}
