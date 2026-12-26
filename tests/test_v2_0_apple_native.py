import pathlib
import plistlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCES = ROOT / "Sources"


def read_swift_files():
    """Return mapping of relative path -> source text for all Swift files under Sources/."""
    files = {}
    for path in sorted(SOURCES.rglob("*.swift")):
        files[path.relative_to(ROOT).as_posix()] = path.read_text(encoding="utf-8")
    return files


def extract_brace_block(source: str, pattern: str) -> str:
    """Extract a Swift type/declaration block from its header regex through its matching closing brace."""
    match = re.search(pattern, source)
    if not match:
        return ""
    brace_start = source.find("{", match.start())
    if brace_start == -1:
        return ""
    depth = 0
    for idx in range(brace_start, len(source)):
        ch = source[idx]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return source[match.start():idx + 1]
    return ""


class TestV200AppleNativeContract(unittest.TestCase):
    def test_1_modular_file_layout_and_line_budget(self):
        expected_files = [
            "Sources/Models/InstanceModels.swift",
            "Sources/Services/AccountDetector.swift",
            "Sources/Services/ActivityMonitor.swift",
            "Sources/Services/AppearanceStore.swift",
            "Sources/Services/HotKeyService.swift",
            "Sources/Services/InstanceStore.swift",
            "Sources/Views/AetherAtmosphere.swift",
            "Sources/Views/LiquidGlassTheme.swift",
            "Sources/Views/InstanceSidebarView.swift",
            "Sources/Views/InstanceDetailView.swift",
            "Sources/Views/MainView.swift",
            "Sources/Views/MiniSwitcherView.swift",
            "Sources/Views/ConfirmationSheets.swift",
            "Sources/App/MultiplexerApp.swift",
            "Sources/ScriptOutputDecoder.swift",
        ]
        for rel_path in expected_files:
            full_path = ROOT / rel_path
            self.assertTrue(full_path.is_file(), f"Missing required modular file: {rel_path}")
            self.assertGreater(len(full_path.read_text(encoding="utf-8").strip()), 0, f"Empty Swift file: {rel_path}")

        obsolete_files = [
            "Sources/AntigravityMultiplexer.swift",
            "Sources/FleetCommander.swift",
            "Sources/Views/StudioTheme.swift",
            "Sources/Views/BentoInstanceCard.swift",
        ]
        for rel_path in obsolete_files:
            self.assertFalse((ROOT / rel_path).exists(), f"Obsolete file must be deleted: {rel_path}")

        swift_files = read_swift_files()
        total_lines = sum(len(text.splitlines()) for text in swift_files.values())
        self.assertGreater(total_lines, 500, "Total Swift line count suspiciously low")
        update_lines = sum(len(swift_files[path].splitlines()) for path in (
            "Sources/Services/UpdateController.swift", "Sources/Views/UpdatePage.swift"))
        self.assertLess(total_lines - update_lines, 7800)
        self.assertLess(update_lines, 400)

    def test_2_version_info_plist_release_notes_and_build_script(self):
        plist_data = plistlib.loads((ROOT / "Info.plist").read_bytes())
        self.assertEqual(plist_data.get("CFBundleShortVersionString"), "4.0.0")
        self.assertEqual(plist_data.get("CFBundleVersion"), "400")

        release_notes = (ROOT / "RELEASE_NOTES.md").read_text(encoding="utf-8")
        self.assertTrue(
            release_notes.lstrip().startswith("## v4.0.0 (Build 400) — 2026-12-26"),
            "RELEASE_NOTES.md must start with v4.0.0 (Build 400) — 2026-12-26 heading",
        )
        for keyword in ("StorageHygieneScanner", "totalRunningRssBytes", "InstanceQuickContextMenu", "projectHiddenState", "diskUsageCache", "2.43.1", "InstanceLogAnalyzer", "4.0.0"):
            self.assertIn(keyword, release_notes, f"RELEASE_NOTES.md missing key v4.0.0 summary topic: {keyword}")

        main_view = (SOURCES / "Views/MainView.swift").read_text(encoding="utf-8")
        self.assertIn("CFBundleShortVersionString", main_view)
        self.assertIn('?? "4.0.0"', main_view)
        self.assertIn("tolerance: 0.6", main_view)
        self.assertIn("selectAdjacentInstance", main_view)
        for rel_path, content in read_swift_files().items():
            self.assertNotIn('?? "3.9.0"', content, f"Stale fallback version 3.9.0 in {rel_path}")

        build_sh = (ROOT / "build.sh").read_text(encoding="utf-8")
        self.assertNotIn("manage_backups.py", build_sh)
        self.assertFalse((ROOT / "Resources/manage_backups.py").exists())
        for kept_resource in (
            "create_instance.py",
            "upgrade_all.py",
            "clear_workspace.py",
            "destroy_instance.py",
            "compatibility.json",
            "source_release_notes.json",
        ):
            self.assertTrue((ROOT / "Resources" / kept_resource).is_file(), f"Missing required resource: {kept_resource}")
            self.assertIn(kept_resource, build_sh, f"build.sh must copy {kept_resource}")

    def test_3_removed_bloat_and_obsolete_tests(self):
        removed_symbols = [
            "AutoPilotConfigSheet",
            "FleetBroadcastSheet",
            "LiveTranscriptInspectorSheet",
            "ProfileSyncHubSheet",
            "BackupManagementView",
            "WindowTileManager",
            "FloatingMonitorHUDView",
            "QuickSwitcherPanel",
            "CGWindowListCreateImage",
            "StudioPalette",
            "StudioCapsuleButtonStyle",
            "AGENT EXECUTING TASK",
            "mainBadgeGradient",
            "repeatForever",
        ]
        for rel_path, content in read_swift_files().items():
            for symbol in removed_symbols:
                self.assertNotIn(symbol, content, f"Removed symbol {symbol} still referenced in {rel_path}")

        obsolete_tests = [
            "tests/test_autopilot_self_hosting.py",
            "tests/test_v0_9_0_fleet_commander.py",
            "tests/test_manage_backups.py",
            "tests/test_p1_p4_advanced_features.py",
            "tests/test_multiplexer_audit.py",
            "tests/test_metadata_and_storage.py",
            "tests/test_theme_and_i18n.py",
            "tests/test_ui_polish_and_performance.py",
            "tests/test_one_click_close_all.py",
            "tests/test_v1_0_studio_bento.py",
        ]
        for rel_path in obsolete_tests:
            self.assertFalse((ROOT / rel_path).exists(), f"Obsolete test file should be deleted: {rel_path}")

    def test_4_apple_tahoe_liquid_glass_contract(self):
        models_src = (SOURCES / "Models/InstanceModels.swift").read_text(encoding="utf-8")
        theme_body = extract_brace_block(models_src, r"enum\s+AppTheme\b")
        self.assertTrue(theme_body, "enum AppTheme definition not found in InstanceModels.swift")
        for token in ("CaseIterable", "跟随系统", "浅色", "深色", "var colorScheme: ColorScheme?"):
            self.assertIn(token, theme_body)
        study_body = extract_brace_block(models_src, r"enum\s+AppColorStudy\b")
        self.assertTrue(study_body, "enum AppColorStudy definition not found in InstanceModels.swift")
        for token in ("纯净默认", "羊绒暖砂", "北欧峡湾", "黑曜松针", "京都抹茶"):
            self.assertIn(token, study_body)
        for model_name in ("AetherColorStudySpectrum", "AnimationStyle", "SourceCompatibilityMode", "InstanceViewMode", "SidebarDestination", "ManagedInstance", "InstanceActivity", "InstanceAccountInfo", "TaskRunState"):
            self.assertIn(model_name, models_src, f"Missing model type {model_name} in InstanceModels.swift")

        atmosphere = (SOURCES / "Views/AetherAtmosphere.swift").read_text(encoding="utf-8")
        for token in ("struct AetherWindowBackdropView", "struct AetherColorStudyPreviewCard", "CAGradientLayer", "CAShapeLayer"):
            self.assertIn(token, atmosphere)

        glass_theme = (SOURCES / "Views/LiquidGlassTheme.swift").read_text(encoding="utf-8")
        for token in (
            "enum AetherVisual",
            "struct TahoePalette",
            "tahoeLight",
            "tahoeDark",
            "struct AetherLensSlider",
            "struct AetherStatusBeacon",
            "struct AetherOpticalMedallion",
            "struct AetherCopyButton",
            "#available(macOS 26.0, *)",
            ".glassEffect(",
            "GlassEffectContainer",
            "accessibilityReduceTransparency",
            "accessibilityReduceMotion",
            "struct HairlineDivider",
            "struct SquircleInstanceIcon",
        ):
            self.assertIn(token, glass_theme)

        sidebar = (SOURCES / "Views/InstanceSidebarView.swift").read_text(encoding="utf-8")
        self.assertIn("accountGroups", sidebar)
        self.assertIn("Google 账号", sidebar)
        self.assertIn("实例概览", sidebar)

        detail = (SOURCES / "Views/InstanceDetailView.swift").read_text(encoding="utf-8")
        for token in ("struct InstanceListRow", "struct InstanceDetailInspector", "struct InstanceGalleryCard", "struct InstanceQuickContextMenu", ".toggleStyle(.switch)", ".monospacedDigit()", ".onTapGesture(count: 2)"):
            self.assertIn(token, detail)

        main_view = (SOURCES / "Views/MainView.swift").read_text(encoding="utf-8")
        self.assertIn(".preferredColorScheme(appearance.appTheme.colorScheme)", main_view)
        self.assertIn("window.isOpaque", main_view)
        self.assertIn("MiniDialPanelController", main_view)
        self.assertIn("InstanceViewMode.allCases", main_view)
        self.assertIn("onOpen: {", main_view)
        self.assertIn("store.open(item)", main_view)

        mini_view = (SOURCES / "Views/MiniSwitcherView.swift").read_text(encoding="utf-8")
        for token in ("struct MiniSwitcherView", "struct RadialWedgeShape", "MiniDialPanelController", "miniAlwaysOnTop", ".floating", "NSTrackingArea"):
            self.assertIn(token, mini_view)

        appearance_store = (SOURCES / "Services/AppearanceStore.swift").read_text(encoding="utf-8")
        self.assertIn("NSApplication.shared.appearance", appearance_store)
        self.assertIn("isMiniMode", appearance_store)
        self.assertIn("miniAlwaysOnTop", appearance_store)

        instance_store = (SOURCES / "Services/InstanceStore.swift").read_text(encoding="utf-8")
        self.assertIn("func checkMainInstanceChangedIfNeeded()", instance_store)
        self.assertIn("func cancelCurrentOperation()", instance_store)

        app_entry = (SOURCES / "App/MultiplexerApp.swift").read_text(encoding="utf-8")
        self.assertIn(".windowStyle(.hiddenTitleBar)", app_entry)
        self.assertIn("toggleMiniModeAction", app_entry)
        self.assertIn('CommandMenu("实例")', app_entry)

    def test_5_realtime_google_account_detection_contract(self):
        detector = (SOURCES / "Services/AccountDetector.swift").read_text(encoding="utf-8")
        for token in ("AccountDetector", "agy.onboarding.lastLoginUsername", "jetski.onboarding.lastLoginUsername", "google_accounts.json", "-standalone-oauth-token", "jetski-standalone-oauth-token", "jetski-standalone-oauth-token-unified", "antigravity-unified", "func maskEmail("):
            self.assertIn(token, detector)

        store = (SOURCES / "Services/InstanceStore.swift").read_text(encoding="utf-8")
        for token in ("maskAccountEmails", "duplicateAccountCounts", "accountGroups", "func account(for", "func duplicateCount(for", "func copyAccountEmail(for"):
            self.assertIn(token, store)

        main_view = (SOURCES / "Views/MainView.swift").read_text(encoding="utf-8")
        self.assertIn("maskAccountEmails", main_view)

        detail = (SOURCES / "Views/InstanceDetailView.swift").read_text(encoding="utf-8")
        self.assertIn("maskAccountEmails", detail)
        self.assertIn("同号", detail)

    def test_6_bugfix_and_safety_invariants(self):
        swift_files = read_swift_files()
        all_services = "\n".join(text for rel, text in swift_files.items() if rel.startswith("Sources/Services/"))

        activity_monitor = (SOURCES / "Services/ActivityMonitor.swift").read_text(encoding="utf-8")
        self.assertIn("上次：", activity_monitor)
        self.assertNotIn("上次：上次：", activity_monitor)
        if 'stopped.currentAction = "上次：\\(parsed.currentAction)"' in activity_monitor:
            self.fail("ActivityMonitor must not unconditionally wrap parsed.currentAction with 上次：")

        for rel_path, content in swift_files.items():
            self.assertNotIn("window.close()", content, f"Destructive window.close() forbidden in {rel_path}")
            self.assertNotIn("kAXCloseButtonAttribute", content, f"Destructive kAXCloseButtonAttribute forbidden in {rel_path}")
            code_only = "\n".join(line for line in content.splitlines() if not line.lstrip().startswith("//"))
            self.assertNotIn("@Observable", code_only, f"macOS 14+ @Observable forbidden in {rel_path}")
            self.assertNotIn(".symbolEffect", code_only, f"macOS 14+ .symbolEffect forbidden in {rel_path}")
            self.assertNotIn("#Preview", code_only, f"macOS 14+ #Preview macro forbidden in {rel_path}")

        self.assertIn("window.electronNative.minimize()", all_services)
        self.assertIn('"AXMinimized"', all_services)
        self.assertIn('"AXMinimizeButton"', all_services)

        store = (SOURCES / "Services/InstanceStore.swift").read_text(encoding="utf-8")
        for token in ('"instance_user_metas"', '"instanceAliases"', "nickname", '"dockVisibleInstanceIDs"', "func syncSystemDockPersistentApps()", "static func readSystemDockAntigravityBundleIDs()", "ensureCloneLocalNetworkIsolation", "func hideInstance(", "func collapseAllToMonitorWall()"):
            self.assertIn(token, store)

        hotkeys = (SOURCES / "Services/HotKeyService.swift").read_text(encoding="utf-8")
        self.assertIn("kVK_ANSI_0", hotkeys)
        self.assertIn("optionKey", hotkeys)

        sheets = (SOURCES / "Views/ConfirmationSheets.swift").read_text(encoding="utf-8")
        for sheet_name in ("CreateInstanceSheet", "FastUpgradeSheet", "DangerConfirmationSheet", "PreferencesSheet", "LogInspectorSheet", "storageHygieneCard", "showHygieneConfirm"):
            self.assertIn(sheet_name, sheets)
        activity_src = (SOURCES / "Services/ActivityMonitor.swift").read_text(encoding="utf-8")
        self.assertIn("enum InstanceLogAnalyzer", activity_src)
        self.assertIn("enum StorageHygieneScanner", activity_src)
        self.assertIn("ERROR: logging before google.Init: ", activity_src)
        self.assertIn("maxTailCacheEntries", activity_src)
        self.assertIn("diskUsageCache", activity_src)
        self.assertIn("static func pruneCaches(", activity_src)
        self.assertIn("htmlCommentRegex", activity_src)

        app_entry = (SOURCES / "App/MultiplexerApp.swift").read_text(encoding="utf-8")
        self.assertIn("@main", app_entry)
        self.assertIn("UpdateController()", app_entry)
        driver = (SOURCES / "Services/UpdateController.swift").read_text(encoding="utf-8")
        self.assertIn("SPUUserDriver", driver)
        self.assertIn("userDriver: driver", driver)
        self.assertNotIn("SPUStandardUpdaterController", app_entry)
        self.assertIn("applicationDockMenu", app_entry)

    def test_7_v1_0_6_hang_login_and_window_fixes(self):
        detector = (SOURCES / "Services/AccountDetector.swift").read_text(encoding="utf-8")
        self.assertIn("SecItemCopyMatching", detector)
        self.assertIn("kSecReturnAttributes", detector)
        self.assertIn("credential-user-scope", detector)
        self.assertIn("keychainCache", detector)
        self.assertIn("jsonEmailCache", detector)
        self.assertNotIn("kSecReturnData", detector)

        store = (SOURCES / "Services/InstanceStore.swift").read_text(encoding="utf-8")
        self.assertNotIn("NSAppleScript", store)
        self.assertIn("AXIsProcessTrusted", store)
        self.assertIn("AXUIElementSetMessagingTimeout", store)
        self.assertIn("func handleWorkspaceNotification", store)

        app_entry = (SOURCES / "App/MultiplexerApp.swift").read_text(encoding="utf-8")
        self.assertIn(".throttle(", app_entry)

    def test_8_start_from_second_instance_fix(self):
        store = (SOURCES / "Services/InstanceStore.swift").read_text(encoding="utf-8")
        self.assertNotIn("max(8,", store)
        self.assertIn("static func nextAvailableIndex(", store)
        self.assertIn("for candidate in 2...9999", store)
        self.assertIn('bundle.hasPrefix("local.antigravity.instance")', store)

        models = (SOURCES / "Models/InstanceModels.swift").read_text(encoding="utf-8")
        self.assertIn('bundleID.hasPrefix("local.antigravity.instance")', models)

        detector = (SOURCES / "Services/AccountDetector.swift").read_text(encoding="utf-8")
        self.assertIn('!item.bundleID.hasPrefix("local.antigravity.instance")', detector)

        create_py = (ROOT / "Resources/create_instance.py").read_text(encoding="utf-8")
        self.assertIn("require(2 <= index <= 9999", create_py)
        self.assertNotIn("require(8 <= index <= 9999", create_py)


if __name__ == "__main__":
    unittest.main()
