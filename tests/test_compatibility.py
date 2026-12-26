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


def _make_synthetic_asar(paths_js=None, main_js=None, ls_js=None, updater_js=None):
    import hashlib
    files_map = {
        "dist/paths.js": paths_js if paths_js is not None else "path.join(os.homedir(), '.gemini', 'antigravity');\n",
        "dist/main.js": main_js if main_js is not None else "const gotTheLock = electron_1.app.requestSingleInstanceLock();\n",
        "dist/languageServer.js": ls_js if ls_js is not None else (
            "const args = [\n            ...(0, lsDefaults_1.baseLsArgs)({\n"
            "const env = { ...process.env, ...loginShellEnv };\n"
        ),
        "dist/updater.js": updater_js if updater_js is not None else "function initAutoUpdater(isHeadless, settingsService) {\n}\n",
    }
    header = {"files": {"dist": {"files": {}}}}
    parts = []
    offset = 0
    for rel, content in files_map.items():
        name = rel.split("/", 1)[1]
        raw = content.encode("utf-8")
        header["files"]["dist"]["files"][name] = {
            "offset": str(offset),
            "size": len(raw),
            "integrity": {"algorithm": "SHA256", "hash": hashlib.sha256(raw).hexdigest(), "blockSize": 4194304, "blocks": [hashlib.sha256(raw).hexdigest()]},
        }
        parts.append(raw)
        offset += len(raw)
    import struct
    header_json = json.dumps(header, separators=(",", ":")).encode("utf-8")
    payload = struct.pack("<I", len(header_json)) + header_json
    payload += b"\0" * (-len(payload) % 4)
    packed = struct.pack("<I", len(payload)) + payload
    return struct.pack("<II", 4, len(packed)) + packed + b"".join(parts)


def _make_synthetic_macho_go(
    pcln_magic=0xFFFFFFF1,
    target_symbol=b"google3/pkg/codeassistclient.shouldBypassKeyring",
    extra_symbols=(
        b"google3/pkg/codeassistclient.shouldBypassKeyring.func1",
        b"google3/pkg/codeassistclient.shouldBypassKeyring.deferwrap2",
    ),
    prologue=None,
    extra_tail=b"jetski-standalone-oauth-token:jetski-standalone-oauth-token-unified:https://antigravity.google/auth-success?app=%s",
    text_addr=0x100001000,
    text_start=0,
    sect_name=b"__lrodata_gopcln",
):
    import struct
    if prologue is None:
        # ldr x16, [x28, #16]; sub x17, sp, #0x90; cmp x17, x16; b.ls +0x10
        prologue = struct.pack("<4I", 0xF9400B90, 0xD10243F1, 0xEB10023F, 0x54000089)
    # Build text segment: 16 bytes dummy + target func (32 bytes) + extra funcs (32 bytes each)
    func0 = b"\x1f\x20\x03\xd5" * 4
    target_body = prologue + b"\x00" * 16
    extra_bodies = [b"\x1f\x20\x03\xd5" * 8 for _ in extra_symbols]
    text_bytes = func0 + target_body + b"".join(extra_bodies)
    target_entryoff = len(func0)

    # Build funcnames table
    symbols = [b"runtime.main"]
    if target_symbol is not None:
        symbols.append(target_symbol)
    symbols.extend(extra_symbols)
    funcnames = b""
    name_offsets = []
    for sym in symbols:
        name_offsets.append(len(funcnames))
        funcnames += sym + b"\x00"
    while len(funcnames) % 8 != 0:
        funcnames += b"\x00"

    nfunc = len(symbols)
    funcname_off = 72
    pcln_table_off = funcname_off + len(funcnames)

    # Build entry offsets
    entries = []
    cur_off = 0
    sizes = [len(func0)]
    if target_symbol is not None:
        sizes.append(len(target_body))
    sizes.extend([32] * len(extra_symbols))
    for sz in sizes:
        entries.append(cur_off)
        cur_off += sz

    # Build functab: (nfunc + 1) entries of <2I, followed by _func structs (<Ii)
    functab = bytearray()
    func_structs = bytearray()
    structs_base = (nfunc + 1) * 8
    for i in range(nfunc):
        funcoff = structs_base + len(func_structs)
        functab += struct.pack("<2I", entries[i], funcoff)
        func_structs += struct.pack("<Ii", entries[i], name_offsets[i])
    functab += struct.pack("<2I", cur_off, 0)  # sentinel entry
    pcln_table = bytes(functab + func_structs)

    pcln_header = struct.pack("<I4B", pcln_magic, 0, 0, 4, 8) + struct.pack(
        "<8Q", nfunc, 1, text_start, funcname_off, funcname_off, funcname_off, funcname_off, pcln_table_off
    )
    pcln_bytes = pcln_header + funcnames + pcln_table

    # Mach-O header + 1 LC_SEGMENT_64 (72 + 2*80 = 232 bytes)
    cmdsize = 72 + 2 * 80
    text_fileoff = 32 + cmdsize
    # pad text_fileoff to 16 bytes
    pad_len = (-text_fileoff) % 16
    text_fileoff += pad_len
    pcln_fileoff = text_fileoff + len(text_bytes)
    pad_tail = (- (pcln_fileoff + len(pcln_bytes))) % 16
    total_size = pcln_fileoff + len(pcln_bytes) + pad_tail + len(extra_tail)

    macho_header = struct.pack("<8I", 0xFEEDFACF, 0x0100000C, 0, 2, 1, cmdsize, 0, 0)
    seg_cmd = struct.pack(
        "<2I16sQQQQIIII", 0x19, cmdsize, b"__TEXT".ljust(16, b"\x00"),
        0x100000000, total_size, 0, total_size, 5, 5, 2, 0
    )
    text_sect = struct.pack(
        "<16s16sQQIIIIIIII", b"__text".ljust(16, b"\x00"), b"__TEXT".ljust(16, b"\x00"),
        text_addr, len(text_bytes), text_fileoff, 2, 0, 0, 0, 0, 0, 0
    )
    pcln_sect = struct.pack(
        "<16s16sQQIIIIIIII", sect_name.ljust(16, b"\x00"), b"__TEXT".ljust(16, b"\x00"),
        text_addr + len(text_bytes), len(pcln_bytes), pcln_fileoff, 2, 0, 0, 0, 0, 0, 0
    )
    blob = macho_header + seg_cmd + text_sect + pcln_sect + (b"\x00" * pad_len) + text_bytes + pcln_bytes + (b"\x00" * pad_tail) + extra_tail
    expected_offset = text_fileoff + target_entryoff
    return blob, expected_offset


class CompatibilityTests(unittest.TestCase):
    def test_unknown_version_is_rejected_before_signature_or_copy(self):
        with tempfile.TemporaryDirectory() as directory:
            source = pathlib.Path(directory)
            (source / "Contents").mkdir()
            (source / "Contents/Info.plist").write_bytes(plistlib.dumps({
                "CFBundleIdentifier": "com.example.not-google",
                "CFBundleShortVersionString": "999.0.0",
            }))
            with patch("upgrade_all.run") as run:
                with self.assertRaisesRegex(RuntimeError, "官方原版"):
                    source_info(source)
                run.assert_not_called()

    def test_changed_source_hash_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            source = pathlib.Path(directory)
            resources = source / "Contents/Resources"
            (resources / "bin").mkdir(parents=True)
            (source / "Contents/Info.plist").write_bytes(plistlib.dumps({
                "CFBundleIdentifier": "com.google.antigravity",
                "CFBundleShortVersionString": "2.23.0",
            }))
            (resources / "app.asar").write_bytes(b"changed official source")
            (resources / "bin/language_server").write_bytes(b"not-a-macho")
            with patch("upgrade_all.run") as run:
                run.return_value.stderr = "TeamIdentifier=EQHXZ8M8AV arm64"
                with self.assertRaisesRegex(RuntimeError, "language_server"):
                    source_info(source)

    def test_dynamic_find_keyring_bypass_offset_go_120_and_118(self):
        from create_instance import find_keyring_bypass_offset
        for magic in (0xFFFFFFF1, 0xFFFFFFF0):
            with self.subTest(magic=hex(magic)):
                blob, expected = _make_synthetic_macho_go(pcln_magic=magic)
                offset, sym = find_keyring_bypass_offset(blob)
                self.assertEqual(offset, expected)
                self.assertEqual(sym, "google3/pkg/codeassistclient.shouldBypassKeyring")

    def test_inspect_source_dynamic_future_version_and_upgrade(self):
        import io
        import shutil
        import subprocess
        from create_instance import inspect_source
        import upgrade_all

        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            source = root / "Antigravity.app"
            (source / "Contents/Resources/bin").mkdir(parents=True)
            (source / "Contents/Info.plist").write_bytes(plistlib.dumps({
                "CFBundleIdentifier": "com.google.antigravity",
                "CFBundleShortVersionString": "99.1.0",
                "CFBundleURLTypes": [{"CFBundleURLSchemes": ["antigravity"]}],
                "ElectronAsarIntegrity": {"Resources/app.asar": {"hash": "orig"}},
            }))
            (source / "Contents/Resources/app.asar").write_bytes(_make_synthetic_asar())
            ls_bytes, expected_off = _make_synthetic_macho_go()
            (source / "Contents/Resources/bin/language_server").write_bytes(ls_bytes)

            def fake_run(*args, **kwargs):
                res = unittest.mock.MagicMock()
                res.stderr = "TeamIdentifier=EQHXZ8M8AV Format=app bundle with Mach-O thin (arm64)"
                if args and args[0] == "ditto":
                    shutil.copytree(args[1], args[2])
                return res

            result = inspect_source(source, verify_deep_signature=True, run_cmd=fake_run)
            self.assertEqual(result["version"], "99.1.0")
            self.assertEqual(result["mode"], "dynamic")
            self.assertEqual(result["keyring_bypass_offset"], expected_off)

            # End-to-end upgrade_all from unknown future version 99.1.0
            support = root / "Support"
            clone_app = root / "Antigravity Second.app"
            clone_app.mkdir()
            (clone_app / "old").write_text("old")
            item = {
                "app": clone_app, "name": "Antigravity Second",
                "bundle": "local.antigravity.instance2", "version": "2.42.0",
                "index": 2, "profile": root / ".gemini-1",
                "key": b"ag0002-standalone-oauth-token", "user_data": root / "window",
            }
            with patch("upgrade_all.APP_SUPPORT", support), \
                 patch("upgrade_all.run", side_effect=fake_run), \
                 patch("upgrade_all.discover", return_value=[item]), \
                 patch("upgrade_all.stop_apps"), \
                 patch("upgrade_all.get_running_instances", return_value=[]), \
                 patch("upgrade_all.sign_bundle"), \
                 patch("sys.stdout", new_callable=io.StringIO):
                upgrade_all.upgrade_all(source, skip_backup=True)
            manifest = json.loads((support / "instance-2.json").read_text())
            self.assertEqual(manifest["version"], "99.1.0")
            self.assertEqual(manifest["source_asar_sha256"], result["asar_sha256"])

    def test_inspect_source_rejects_bad_signature_symbol_prologue_and_asar(self):
        from create_instance import inspect_source
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            source = root / "Antigravity.app"
            (source / "Contents/Resources/bin").mkdir(parents=True)
            (source / "Contents/Info.plist").write_bytes(plistlib.dumps({
                "CFBundleIdentifier": "com.google.antigravity",
                "CFBundleShortVersionString": "99.2.0",
            }))
            (source / "Contents/Resources/app.asar").write_bytes(_make_synthetic_asar())
            good_ls, _ = _make_synthetic_macho_go()
            (source / "Contents/Resources/bin/language_server").write_bytes(good_ls)

            bad_sig = lambda *a, **kw: unittest.mock.MagicMock(stderr="TeamIdentifier=UNTRUSTED arm64")
            with self.assertRaisesRegex(RuntimeError, "签名或架构"):
                inspect_source(source, run_cmd=bad_sig)

            good_sig = lambda *a, **kw: unittest.mock.MagicMock(stderr="TeamIdentifier=EQHXZ8M8AV arm64")
            no_sym_ls, _ = _make_synthetic_macho_go(target_symbol=None)
            (source / "Contents/Resources/bin/language_server").write_bytes(no_sym_ls)
            with self.assertRaisesRegex(RuntimeError, "shouldBypassKeyring"):
                inspect_source(source, run_cmd=good_sig)

            bad_pro_ls, _ = _make_synthetic_macho_go(prologue=b"\x1f\x20\x03\xd5" * 4)
            (source / "Contents/Resources/bin/language_server").write_bytes(bad_pro_ls)
            with self.assertRaisesRegex(RuntimeError, "序言校验失败"):
                inspect_source(source, run_cmd=good_sig)

            (source / "Contents/Resources/bin/language_server").write_bytes(good_ls)
            (source / "Contents/Resources/app.asar").write_bytes(_make_synthetic_asar(main_js="// missing lock"))
            with self.assertRaisesRegex(RuntimeError, "单实例锁"):
                inspect_source(source, run_cmd=good_sig)

    def test_inspect_source_cli_outputs_json(self):
        import subprocess
        script = pathlib.Path(__file__).resolve().parents[1] / "Resources/create_instance.py"
        with tempfile.TemporaryDirectory() as directory:
            bad = pathlib.Path(directory) / "Fake.app"
            (bad / "Contents").mkdir(parents=True)
            (bad / "Contents/Info.plist").write_bytes(plistlib.dumps({
                "CFBundleIdentifier": "com.example.fake",
                "CFBundleShortVersionString": "1.0.0",
            }))
            proc = subprocess.run([sys.executable, str(script), "--inspect-source", str(bad)],
                                  capture_output=True, text=True, check=True)
            payload = json.loads(proc.stdout)
            self.assertFalse(payload["compatible"])
            self.assertEqual(payload["mode"], "incompatible")
            self.assertEqual(payload["version"], "1.0.0")

    def test_mmap_helpers_and_create_progress_markers(self):
        import re
        from create_instance import file_contains_bytes, find_bytes_matches

        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            empty = root / "empty.bin"
            empty.write_bytes(b"")
            key_pat = re.compile(rb"[a-z0-9-]{6}-standalone-oauth-token")
            self.assertEqual(find_bytes_matches(empty, key_pat), [])
            self.assertFalse(file_contains_bytes(empty, b"ag0002"))

            sample = root / "sample.bin"
            sample.write_bytes(b"xxx:ag0002-standalone-oauth-token:yyy")
            self.assertEqual(find_bytes_matches(sample, key_pat), [b"ag0002-standalone-oauth-token"])
            self.assertTrue(file_contains_bytes(sample, b"ag0002-standalone-oauth-token"))
            self.assertFalse(file_contains_bytes(sample, b"ag9999-standalone-oauth-token"))

        create_src = (pathlib.Path(__file__).resolve().parents[1] / "Resources/create_instance.py").read_text(encoding="utf-8")
        markers = [int(m) for m in re.findall(r"\[PROGRESS:(\d+)\]", create_src)]
        self.assertGreaterEqual(len(markers), 6)
        self.assertEqual(markers[0], 5)
        self.assertEqual(markers[-1], 100)
        self.assertEqual(markers, sorted(markers))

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
        self.assertIn("2.43.1", KNOWN)
        entry = KNOWN["2.43.1"]
        self.assertEqual(len(entry["asar"]), 64)
        self.assertEqual(len(entry["language_server"]), 64)
        self.assertEqual(entry["keyring_bypass_offset"], 32121472)
        notes = json.loads((pathlib.Path(__file__).resolve().parents[1] / "Resources/source_release_notes.json").read_text(encoding="utf-8"))
        self.assertTrue(any(item.get("version") == "2.40.0" and len(item.get("highlights", [])) >= 3 for item in notes))
        self.assertTrue(any(item.get("version") == "2.41.1" and len(item.get("highlights", [])) >= 3 for item in notes))
        self.assertTrue(any(item.get("version") == "2.41.3" and len(item.get("highlights", [])) >= 3 for item in notes))
        self.assertTrue(any(item.get("version") == "2.42.0" and len(item.get("highlights", [])) >= 3 for item in notes))
        self.assertTrue(any(item.get("version") == "2.43.1" and len(item.get("highlights", [])) >= 3 for item in notes))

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

    def test_mmap_dynamic_offset_and_credential_validation(self):
        import mmap
        from create_instance import find_keyring_bypass_offset, validate_credential_namespace

        blob, expected = _make_synthetic_macho_go()
        with tempfile.TemporaryDirectory() as directory:
            binary = pathlib.Path(directory) / "language_server"
            binary.write_bytes(blob)
            with open(binary, "rb") as stream, mmap.mmap(stream.fileno(), 0, access=mmap.ACCESS_READ) as mm:
                offset, sym = find_keyring_bypass_offset(mm)
                validate_credential_namespace(mm, "mmap cred")
                self.assertEqual(offset, expected)
                self.assertEqual(sym, "google3/pkg/codeassistclient.shouldBypassKeyring")


if __name__ == "__main__":
    unittest.main()
