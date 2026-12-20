import json
import pathlib
import plistlib
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "Resources"))
from create_instance import KNOWN
from upgrade_all import source_info


class CompatibilityTests(unittest.TestCase):
    def test_unknown_version_is_rejected_before_signature_or_copy(self):
        with tempfile.TemporaryDirectory() as directory:
            source = pathlib.Path(directory)
            (source / "Contents").mkdir()
            (source / "Contents/Info.plist").write_bytes(plistlib.dumps({
                "CFBundleIdentifier": "com.google.antigravity",
                "CFBundleShortVersionString": "999.0.0",
            }))
            with patch("upgrade_all.run") as run:
                with self.assertRaisesRegex(RuntimeError, "尚未经过适配验证"):
                    source_info(source)
                run.assert_not_called()

    def test_changed_source_hash_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            source = pathlib.Path(directory)
            resources = source / "Contents/Resources"
            resources.mkdir(parents=True)
            (source / "Contents/Info.plist").write_bytes(plistlib.dumps({
                "CFBundleIdentifier": "com.google.antigravity",
                "CFBundleShortVersionString": "2.23.0",
            }))
            (resources / "app.asar").write_bytes(b"changed official source")
            with patch("upgrade_all.run") as run:
                run.return_value.stderr = "TeamIdentifier=EQHXZ8M8AV arm64"
                with self.assertRaisesRegex(RuntimeError, "ASAR 哈希不匹配"):
                    source_info(source)

    def test_compatibility_table_entries(self):
        self.assertIn("2.23.1", KNOWN)
        self.assertIn("2.24.0", KNOWN)
        self.assertIn("2.25.0", KNOWN)
        self.assertIn("2.26.0", KNOWN)
        self.assertIn("2.28.0", KNOWN)
        self.assertIn("2.28.1", KNOWN)
        self.assertIn("2.28.2", KNOWN)
        self.assertIn("2.29.0", KNOWN)
        self.assertIn("2.30.0", KNOWN)
        self.assertIn("2.31.0", KNOWN)
        self.assertIn("2.31.2", KNOWN)
        self.assertIn("2.32.0", KNOWN)
        self.assertIn("2.32.1", KNOWN)
        self.assertIn("2.32.2", KNOWN)
        self.assertIn("2.33.0", KNOWN)
        self.assertIn("2.34.0", KNOWN)
        self.assertIn("2.35.1", KNOWN)
        self.assertIn("2.35.2", KNOWN)
        self.assertIn("2.36.0", KNOWN)
        self.assertIn("2.37.0", KNOWN)
        self.assertIn("2.38.0", KNOWN)
        self.assertIn("2.39.0", KNOWN)
        self.assertIn("2.40.0", KNOWN)
        self.assertIn("2.41.1", KNOWN)
        self.assertIn("2.41.3", KNOWN)
        self.assertIn("2.42.0", KNOWN)
        entry = KNOWN["2.42.0"]
        self.assertEqual(len(entry["asar"]), 64)
        self.assertEqual(len(entry["language_server"]), 64)
        self.assertEqual(entry["keyring_bypass_offset"], 31862464)
        notes = json.loads((pathlib.Path(__file__).resolve().parents[1] / "Resources/source_release_notes.json").read_text(encoding="utf-8"))
        self.assertTrue(any(item.get("version") == "2.40.0" and len(item.get("highlights", [])) >= 3 for item in notes))
        self.assertTrue(any(item.get("version") == "2.41.1" and len(item.get("highlights", [])) >= 3 for item in notes))
        self.assertTrue(any(item.get("version") == "2.41.3" and len(item.get("highlights", [])) >= 3 for item in notes))
        self.assertTrue(any(item.get("version") == "2.42.0" and len(item.get("highlights", [])) >= 3 for item in notes))

    def test_patch_asar_enforces_single_window(self):
        import pathlib
        create_instance_py = (pathlib.Path(__file__).resolve().parents[1] / "Resources/create_instance.py").read_text(encoding="utf-8")
        self.assertIn("utils_1.createWindow = function(url, storageManager)", create_instance_py)
        self.assertIn("function _getHubWins()", create_instance_py)
        self.assertIn("electron_1.BaseWindow?.getAllWindows", create_instance_py)
        self.assertIn("isAuxWindow", create_instance_py)
        self.assertIn("function _attachHubWindowHooks(win)", create_instance_py)
        self.assertIn("AetherPatchVersion", create_instance_py)
        self.assertIn("win.hide()", create_instance_py)
        self.assertIn("electron_1.app.hide()", create_instance_py)
        self.assertIn("e.preventDefault()", create_instance_py)
        self.assertIn("w.isMinimized?.()", create_instance_py)
        self.assertIn("w.show?.()", create_instance_py)
        self.assertIn("w.focus?.()", create_instance_py)
        self.assertIn("electron_1.app.on('activate'", create_instance_py)

    def test_patch_asar_suppresses_clone_tray_icon(self):
        import pathlib
        create_instance_py = (pathlib.Path(__file__).resolve().parents[1] / "Resources/create_instance.py").read_text(encoding="utf-8")
        self.assertIn("tray_1.createTray = function()", create_instance_py)
        self.assertIn("tray_1.insertTrayMenuItem = function()", create_instance_py)
        self.assertIn("tray_1.updateTrayAgentCount = function()", create_instance_py)
        self.assertIn("electron_1.Tray = class DummyTray", create_instance_py)

    def test_patch_asar_dock_policy_and_auto_hiding(self):
        import pathlib
        create_instance_py = (pathlib.Path(__file__).resolve().parents[1] / "Resources/create_instance.py").read_text(encoding="utf-8")
        self.assertIn("function _readDockPolicy()", create_instance_py)
        self.assertIn("function _syncDockState(forceShow)", create_instance_py)
        self.assertIn("electron_1.app.dock.hide()", create_instance_py)
        self.assertIn("_origDockShow = electron_1.app.dock.show.bind(electron_1.app.dock)", create_instance_py)
        self.assertIn("if (_readDockPolicy() === 'hidden') return", create_instance_py)
        self.assertIn("require('fs').watchFile(_cfgFile", create_instance_py)
        self.assertIn("electron_1.app.on('hide', () => {", create_instance_py)
        self.assertIn("_syncDockState(false)", create_instance_py)
        self.assertIn("_syncDockState(true)", create_instance_py)

    def test_upgrade_all_skip_backup_argument_and_progress(self):
        import io
        import upgrade_all

        with tempfile.TemporaryDirectory() as support, \
             patch("upgrade_all.APP_SUPPORT", pathlib.Path(support)), \
             patch("upgrade_all.source_info", return_value="2.23.1"), \
             patch("upgrade_all.discover", return_value=[{
                 "app": pathlib.Path("/Applications/Antigravity Second.app"),
                 "name": "Antigravity Second",
                 "bundle": "local.antigravity.instance2",
                 "version": "2.23.0",
                 "index": 2,
                 "profile": pathlib.Path.home() / ".gemini-1",
                 "key": b"jetski-standalone-oauth-token",
                 "user_data": pathlib.Path.home() / "Library/Application Support/Antigravity Second"
             }]), \
             patch("upgrade_all.build", return_value="antigravity-second"), \
             patch("upgrade_all.stop_apps"), \
             patch("upgrade_all.backup") as mock_backup, \
             patch("upgrade_all.run"), \
             patch("pathlib.Path.rename"), \
             patch("pathlib.Path.write_text"), \
             patch("upgrade_all.os.replace"), \
             patch("sys.stdout", new_callable=io.StringIO) as mock_stdout:

            upgrade_all.upgrade_all(pathlib.Path("/Applications/Antigravity.app"), skip_backup=True)
            mock_backup.assert_not_called()
            output = mock_stdout.getvalue()
            self.assertIn("[PROGRESS:5]", output)
            self.assertIn("[PROGRESS:100]", output)
            self.assertIn("跳过备份", output)

    def test_upgrade_all_with_backup_calls_backup(self):
        import io
        import upgrade_all

        with tempfile.TemporaryDirectory() as support, \
             patch("upgrade_all.APP_SUPPORT", pathlib.Path(support)), \
             patch("upgrade_all.source_info", return_value="2.23.1"), \
             patch("upgrade_all.discover", return_value=[{
                 "app": pathlib.Path("/Applications/Antigravity Second.app"),
                 "name": "Antigravity Second",
                 "bundle": "local.antigravity.instance2",
                 "version": "2.23.0",
                 "index": 2,
                 "profile": pathlib.Path.home() / ".gemini-1",
                 "key": b"jetski-standalone-oauth-token",
                 "user_data": pathlib.Path.home() / "Library/Application Support/Antigravity Second"
             }]), \
             patch("upgrade_all.build", return_value="antigravity-second"), \
             patch("upgrade_all.stop_apps"), \
             patch("upgrade_all.backup") as mock_backup, \
             patch("upgrade_all.run"), \
             patch("pathlib.Path.rename"), \
             patch("pathlib.Path.write_text"), \
             patch("upgrade_all.os.replace"), \
             patch("sys.stdout", new_callable=io.StringIO) as mock_stdout:

            upgrade_all.upgrade_all(pathlib.Path("/Applications/Antigravity.app"), skip_backup=False)
            mock_backup.assert_called_once()
            output = mock_stdout.getvalue()
            self.assertIn("[PROGRESS:68]", output)
            self.assertIn("安全备份", output)

    def test_patch_macho_uuid_replaces_lc_uuid_deterministically(self):
        import struct
        import uuid
        from create_instance import patch_macho_uuid

        with tempfile.TemporaryDirectory() as directory:
            binary = pathlib.Path(directory) / "Antigravity"
            orig_uuid = uuid.UUID("4c4c448f-5555-3144-a1ab-f1a26eb65237").bytes
            header = struct.pack("<8I", 0xFEEDFACF, 0x0100000C, 0, 2, 1, 24, 0, 0)
            lc_uuid = struct.pack("<2I", 0x1B, 24) + orig_uuid
            binary.write_bytes(header + lc_uuid + b"payload")

            patch_macho_uuid(binary, "local.antigravity.fifth")
            patched = binary.read_bytes()
            expected_uuid = uuid.uuid5(uuid.NAMESPACE_DNS, "local.antigravity.fifth").bytes
            self.assertEqual(patched[40:56], expected_uuid)
            self.assertNotEqual(patched[40:56], orig_uuid)

    def test_sign_bundle_patches_uuid_and_adds_local_network_usage_description(self):
        import struct
        import uuid
        from create_instance import sign_bundle

        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            app = root / "Antigravity Fifth.app"
            work = root / "work"
            work.mkdir()
            (app / "Contents/MacOS").mkdir(parents=True)
            (app / "Contents/Resources/bin").mkdir(parents=True)
            helper = app / "Contents/Frameworks/Antigravity Helper.app"
            (helper / "Contents/MacOS").mkdir(parents=True)

            (app / "Contents/Info.plist").write_bytes(plistlib.dumps({
                "CFBundleIdentifier": "local.antigravity.fifth",
                "CFBundleExecutable": "Antigravity",
            }))
            (helper / "Contents/Info.plist").write_bytes(plistlib.dumps({
                "CFBundleIdentifier": "com.google.antigravity.helper",
                "CFBundleExecutable": "Antigravity Helper",
            }))

            orig_uuid = uuid.UUID("4c4c448f-5555-3144-a1ab-f1a26eb65237").bytes
            macho_bytes = struct.pack("<8I", 0xFEEDFACF, 0x0100000C, 0, 2, 1, 24, 0, 0) + struct.pack("<2I", 0x1B, 24) + orig_uuid
            (app / "Contents/MacOS/Antigravity").write_bytes(macho_bytes)
            (helper / "Contents/MacOS/Antigravity Helper").write_bytes(macho_bytes)
            (app / "Contents/Resources/bin/language_server").write_bytes(macho_bytes)

            with patch("create_instance.run"):
                sign_bundle(app, "Antigravity Fifth", "local.antigravity.fifth", work)

            main_info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
            self.assertIn("NSLocalNetworkUsageDescription", main_info)
            main_uuid = (app / "Contents/MacOS/Antigravity").read_bytes()[40:56]
            helper_uuid = (helper / "Contents/MacOS/Antigravity Helper").read_bytes()[40:56]
            ls_uuid = (app / "Contents/Resources/bin/language_server").read_bytes()[40:56]
            self.assertEqual(main_uuid, uuid.uuid5(uuid.NAMESPACE_DNS, "local.antigravity.fifth").bytes)
            self.assertEqual(helper_uuid, uuid.uuid5(uuid.NAMESPACE_DNS, "local.antigravity.fifth.helper").bytes)
            self.assertEqual(ls_uuid, uuid.uuid5(uuid.NAMESPACE_DNS, "local.antigravity.fifth.language_server").bytes)

    def test_patch_asar_unconditional_watchfile_for_dock_policy(self):
        create_instance_py = (pathlib.Path(__file__).resolve().parents[1] / "Resources/create_instance.py").read_text(encoding="utf-8")
        self.assertNotIn("if (require('fs').existsSync(_cfgFile))", create_instance_py)
        self.assertIn("require('fs').watchFile(_cfgFile, {{ interval: 1000 }}, () => _syncDockState(false));", create_instance_py)

    def test_upgrade_all_supports_eighth_and_higher_ordinal_names(self):
        import upgrade_all
        self.assertEqual(upgrade_all.WORDS.get("Eighth"), 8)
        self.assertEqual(upgrade_all.WORDS.get("Ninth"), 9)
        self.assertEqual(upgrade_all.WORDS.get("Tenth"), 10)
        self.assertEqual(upgrade_all.WORDS.get("Eleventh"), 11)
        self.assertEqual(upgrade_all.WORDS.get("Twelfth"), 12)

    def test_create_instance_allows_index_two_and_rejects_index_one(self):
        import create_instance
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            missing_src = root / "Missing.app"
            missing_dest = root / "MissingApps"
            with self.assertRaisesRegex(RuntimeError, "目前支持第 2 至 9999 个实例"):
                create_instance.create(1, missing_src, missing_dest)
            with self.assertRaisesRegex(RuntimeError, "来源应用或目标目录不存在"):
                create_instance.create(2, missing_src, missing_dest)

    def test_upgrade_all_build_scheme_matches_managed_and_legacy_bundles(self):
        import shutil
        import upgrade_all

        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            source = root / "Antigravity.app"
            (source / "Contents/Resources/bin").mkdir(parents=True)
            (source / "Contents/Info.plist").write_bytes(plistlib.dumps({
                "CFBundleURLTypes": [{"CFBundleURLSchemes": ["antigravity"]}],
                "ElectronAsarIntegrity": {"Resources/app.asar": {"hash": "orig"}},
            }))
            (source / "Contents/Resources/app.asar").write_bytes(b"asar")
            (source / "Contents/Resources/bin/language_server").write_bytes(
                bytes.fromhex("900b40f9f1c301d13f0210eb")
                + b"\x00\x00\x00\x00"
                + b"jetski-standalone-oauth-token"
                + b"https://antigravity.google/auth-success?app=%s"
            )

            def fake_run(*args, **kwargs):
                if args and args[0] == "ditto":
                    shutil.copytree(args[1], args[2])

            with patch.dict(upgrade_all.KNOWN, {"9.9.9": {"asar": "a" * 64, "language_server": "b" * 64, "keyring_bypass_offset": 0}}), \
                 patch("upgrade_all.run", side_effect=fake_run), \
                 patch("upgrade_all.patch_asar", return_value="patched-asar-hash"), \
                 patch("upgrade_all.sign_bundle"):
                managed_target = root / "Managed.app"
                managed_scheme = upgrade_all.build(
                    source,
                    managed_target,
                    {
                        "name": "Antigravity Second",
                        "index": 2,
                        "bundle": "local.antigravity.instance2",
                        "profile": root / ".gemini-1",
                        "key": b"ag0002-standalone-oauth-token",
                    },
                    "9.9.9",
                    root / "sign-managed",
                )
                legacy_target = root / "Legacy.app"
                legacy_scheme = upgrade_all.build(
                    source,
                    legacy_target,
                    {
                        "name": "Antigravity Second",
                        "index": 2,
                        "bundle": "local.antigravity.second",
                        "profile": root / ".gemini-1",
                        "key": b"second-standalone-oauth-token",
                    },
                    "9.9.9",
                    root / "sign-legacy",
                )

            self.assertEqual(managed_scheme, "antigravity-2")
            self.assertEqual(legacy_scheme, "antigravity-second")

    def test_replace_credential_namespace_supports_dual_slot_unified_tokens(self):
        from create_instance import replace_credential_namespace
        import upgrade_all

        legacy_blob = bytearray(b"prefix:jetski-standalone-oauth-token:suffix")
        patched_legacy = replace_credential_namespace(legacy_blob, b"ag0002-standalone-oauth-token", "cred")
        self.assertEqual(bytes(patched_legacy), b"prefix:ag0002-standalone-oauth-token:suffix")

        dual_blob = bytearray(b"a:jetski-standalone-oauth-token:b:jetski-standalone-oauth-token-unified:c")
        patched_dual = replace_credential_namespace(dual_blob, b"fifthx-standalone-oauth-token", "cred")
        self.assertEqual(
            bytes(patched_dual),
            b"a:fifthx-standalone-oauth-token:b:fifthx-standalone-oauth-token-unified:c",
        )
        discovered_keys = set(upgrade_all.KEY_PATTERN.findall(bytes(patched_dual))) - {b"jetski-standalone-oauth-token"}
        self.assertEqual(discovered_keys, {b"fifthx-standalone-oauth-token"})

        with self.assertRaisesRegex(RuntimeError, "源版本结构不匹配"):
            replace_credential_namespace(bytearray(b"no-token-here"), b"ag0002-standalone-oauth-token", "cred")
        with self.assertRaisesRegex(RuntimeError, "源版本结构不匹配"):
            replace_credential_namespace(
                bytearray(b"jetski-standalone-oauth-token|jetski-standalone-oauth-token"),
                b"ag0002-standalone-oauth-token",
                "cred",
            )


if __name__ == "__main__":
    unittest.main()
