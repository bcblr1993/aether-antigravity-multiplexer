#!/usr/bin/env python3
"""Create one local, version-pinned Antigravity instance from the installed original."""
import argparse
from contextlib import contextmanager
import fcntl
import hashlib
import json
import mmap
import os
import pathlib
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import uuid

KNOWN = json.loads(pathlib.Path(__file__).with_name("compatibility.json").read_text())

APP_SUPPORT = pathlib.Path.home() / "Library/Application Support/Antigravity Multiplexer"
PATCH_VERSION = 2


@contextmanager
def operation_lock(support=APP_SUPPORT):
    """Serialize clone creation and upgrades across manager windows/processes."""
    support.mkdir(parents=True, mode=0o700, exist_ok=True)
    with open(support / "operation.lock", "a+") as handle:
        try:
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise RuntimeError("已有实例创建或升级正在执行，请等待完成后重试") from error
        try:
            yield
        finally:
            fcntl.flock(handle, fcntl.LOCK_UN)


def digest(path):
    h = hashlib.sha256()
    with open(path, "rb") as stream:
        for block in iter(lambda: stream.read(4 * 1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def find_bytes_matches(path, pattern):
    """Find all regex matches in a file via read-only mmap without loading the whole file into heap."""
    with open(path, "rb") as stream:
        if os.fstat(stream.fileno()).st_size == 0:
            return []
        with mmap.mmap(stream.fileno(), 0, access=mmap.ACCESS_READ) as mm:
            return pattern.findall(mm)


def file_contains_bytes(path, needle):
    """Check whether needle exists in a file via read-only mmap without loading the whole file into heap."""
    with open(path, "rb") as stream:
        if os.fstat(stream.fileno()).st_size == 0:
            return False
        with mmap.mmap(stream.fileno(), 0, access=mmap.ACCESS_READ) as mm:
            return mm.find(needle) != -1


def run(*args):
    return subprocess.run(args, check=True, capture_output=True, text=True)


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def replace_once(data, old, new, label):
    require(data.count(old) == 1, f"源版本结构不匹配：{label}")
    return data.replace(old, new)


def _count_subbytes(buf, needle, max_hits=4):
    """Count occurrences of needle in bytes/bytearray/mmap without copying the whole buffer."""
    count = 0
    pos = 0
    step = max(1, len(needle))
    while count <= max_hits:
        idx = buf.find(needle, pos)
        if idx == -1:
            break
        count += 1
        pos = idx + step
    return count


def validate_credential_namespace(buf, label):
    base_token = b"jetski-standalone-oauth-token"
    unified_token = b"jetski-standalone-oauth-token-unified"
    unified_count = _count_subbytes(buf, unified_token)
    standalone_count = _count_subbytes(buf, base_token) - unified_count
    require(standalone_count == 1 and unified_count in (0, 1), f"源版本结构不匹配：{label}")


def replace_credential_namespace(data, key_name, label):
    validate_credential_namespace(data, label)
    return data.replace(b"jetski-standalone-oauth-token", key_name)


INIT_UPDATER_EXACT = "function initAutoUpdater(isHeadless, settingsService) {"
INIT_UPDATER_RE = re.compile(r"function\s+initAutoUpdater\s*\([^)]*\)\s*\{")
CALLBACK_URL_BYTES = b"https://antigravity.google/auth-success?app=%s"


def validate_keyring_prologue(server_bytes, offset):
    """Verify offset points to a plausible Go ARM64 function prologue."""
    if offset < 0 or offset % 4 != 0 or offset + 16 > len(server_bytes):
        return False
    w0, w1, w2 = struct.unpack_from("<3I", server_bytes, offset)
    # Standard Go ARM64 stack-check prologue: ldr x16, [x28, #16]
    if w0 == 0xF9400B90:
        # sub x17, sp, #imm; cmp x17, x16
        if (w1 & 0xFF0003FF) == 0xD10003F1 and w2 == 0xEB10023F:
            return True
        # cmp sp, x16
        if w1 == 0xEB3063FF:
            return True
    # Nosplit Go ARM64 frame prologue: str x30, [sp, #-imm]!
    if (w0 & 0xFFC003FF) == 0xF8000FFE:
        return True
    return False


def find_keyring_bypass_offset(server_bytes):
    """Dynamically locate shouldBypassKeyring in a 64-bit Mach-O Go binary via pclntab."""
    require(len(server_bytes) >= 32, "language_server 文件过小，无法解析 Mach-O")
    magic, _, _, _, ncmds, sizeofcmds, _, _ = struct.unpack_from("<8I", server_bytes, 0)
    require(magic == 0xFEEDFACF, "language_server 不是 64 位 Mach-O 可执行文件")
    require(32 + sizeofcmds <= len(server_bytes), "language_server Mach-O 头部损坏")

    sections = {}
    off = 32
    for _ in range(ncmds):
        require(off + 8 <= len(server_bytes), "language_server Load Command 越界")
        cmd, cmdsize = struct.unpack_from("<2I", server_bytes, off)
        require(cmdsize >= 8 and off + cmdsize <= len(server_bytes), "language_server Load Command 长度异常")
        if cmd == 0x19:  # LC_SEGMENT_64
            require(cmdsize >= 72, "LC_SEGMENT_64 结构不完整")
            _, _, _, _, _, _, _, nsects, _ = struct.unpack_from("<16sQQQQIIII", server_bytes, off + 8)
            sec_off = off + 72
            for _ in range(nsects):
                require(sec_off + 80 <= off + cmdsize, "Mach-O Section 描述越界")
                sectname, segname, addr, size, fileoff, _, _, _, _, _, _, _ = struct.unpack_from(
                    "<16s16sQQIIIIIIII", server_bytes, sec_off
                )
                seg = segname.rstrip(b"\x00").decode("ascii", "replace")
                sec = sectname.rstrip(b"\x00").decode("ascii", "replace")
                sections[(seg, sec)] = (addr, size, fileoff)
                sec_off += 80
        off += cmdsize

    require(("__TEXT", "__text") in sections, "language_server 缺少 __TEXT,__text 段")
    text_addr, text_size, text_off = sections[("__TEXT", "__text")]

    pcln_info = None
    for (_, sec), info in sections.items():
        if "gopcln" in sec.lower():
            pcln_info = info
            break
    if pcln_info is None:
        for info in sections.values():
            _, size, fileoff = info
            if size >= 72 and fileoff + 6 <= len(server_bytes):
                sig = server_bytes[fileoff:fileoff + 6]
                if sig in (b"\xf1\xff\xff\xff\x00\x00", b"\xf0\xff\xff\xff\x00\x00"):
                    pcln_info = info
                    break
    require(pcln_info is not None, "language_server 缺少 Go pclntab 符号表")

    _, pcln_size, pcln_off = pcln_info
    require(pcln_size >= 72 and pcln_off + pcln_size <= len(server_bytes), "Go pclntab 段越界")
    pcln_magic, pad1, pad2, _min_lc, ptr_size = struct.unpack_from("<I4B", server_bytes, pcln_off)
    require(pcln_magic in (0xFFFFFFF1, 0xFFFFFFF0) and pad1 == 0 and pad2 == 0 and ptr_size == 8,
            "不支持的 Go pclntab 格式")

    nfunc, _nfiles, text_start, funcname_off, _cu_off, _filetab_off, _pctab_off, pcln_table_off = struct.unpack_from(
        "<8Q", server_bytes, pcln_off + 8
    )
    require(funcname_off < pcln_table_off and pcln_table_off < pcln_size, "Go pclntab 偏移异常")
    require(pcln_table_off + (nfunc + 1) * 8 <= pcln_size, "Go functab 越界")

    funcnames = server_bytes[pcln_off + funcname_off:pcln_off + pcln_table_off]
    needle = b".shouldBypassKeyring\x00"
    target_names = {}
    pos = 0
    while True:
        idx = funcnames.find(needle, pos)
        if idx == -1:
            break
        start = funcnames.rfind(b"\x00", 0, idx) + 1
        full_name = funcnames[start:idx + len(needle) - 1].decode("utf-8", "replace")
        target_names[start] = full_name
        pos = idx + 1

    require(len(target_names) == 1, "无法唯一定位 language_server 中的 shouldBypassKeyring 符号")
    target_nameoff, target_symbol = next(iter(target_names.items()))

    ftab_base = pcln_off + pcln_table_off
    matches = []
    for i in range(nfunc):
        entryoff, funcoff = struct.unpack_from("<2I", server_bytes, ftab_base + i * 8)
        require(pcln_table_off + funcoff + 8 <= pcln_size, "Go _func 表项越界")
        _, nameoff = struct.unpack_from("<Ii", server_bytes, ftab_base + funcoff)
        if nameoff == target_nameoff:
            next_entryoff = struct.unpack_from("<I", server_bytes, ftab_base + (i + 1) * 8)[0]
            matches.append((entryoff, next_entryoff))

    require(len(matches) == 1, "无法唯一匹配 language_server 中的 shouldBypassKeyring 入口地址")
    entryoff, next_entryoff = matches[0]
    require(next_entryoff - entryoff >= 16, "shouldBypassKeyring 函数体过短，无法安全适配")

    if text_start == 0 or text_start == text_addr:
        file_offset = text_off + entryoff
    elif text_addr <= text_start < text_addr + text_size:
        file_offset = text_off + (text_start - text_addr) + entryoff
    else:
        raise RuntimeError("Go pclntab textStart 与 __TEXT,__text 不一致")

    require(text_off <= file_offset and file_offset + 16 <= text_off + text_size,
            "shouldBypassKeyring 偏移超出 __TEXT,__text 段范围")
    require(validate_keyring_prologue(server_bytes, file_offset),
            f"shouldBypassKeyring 函数序言校验失败（offset={hex(file_offset)}）")
    return file_offset, target_symbol


def _read_asar_header(asar_path):
    data = asar_path.read_bytes()
    require(len(data) >= 16, "app.asar 文件损坏")
    lengths = struct.unpack_from("<4I", data, 0)
    header = json.loads(data[16:16 + lengths[3]])
    base = 8 + lengths[1]
    return data, header, base


def _read_asar_entry(data, header, base, rel_path):
    node = header
    for part in rel_path.split("/"):
        node = node.get("files", {}).get(part)
        if node is None:
            return None
    if "offset" not in node or node.get("unpacked"):
        return None
    start = base + int(node["offset"])
    end = start + int(node["size"])
    require(end <= len(data), f"ASAR 文件损坏：{rel_path}")
    return data[start:end].decode("utf-8")


def inspect_asar_anchors(asar_path):
    """Read-only check verifying required JS patch anchors exist in app.asar."""
    data, header, base = _read_asar_header(asar_path)

    paths_js = _read_asar_entry(data, header, base, "dist/paths.js")
    require(paths_js is not None and paths_js.count("'.gemini'") >= 1, "源版本路径结构不匹配（dist/paths.js）")

    main_js = _read_asar_entry(data, header, base, "dist/main.js")
    require(
        main_js is not None and main_js.count("const gotTheLock = electron_1.app.requestSingleInstanceLock();") == 1,
        "源版本单实例锁结构不匹配（dist/main.js）",
    )

    ls_js = _read_asar_entry(data, header, base, "dist/languageServer.js")
    require(ls_js is not None, "缺少 dist/languageServer.js")
    has_standalone = ls_js.count("'--standalone',") == 1
    has_base_args = ls_js.count("const args = [\n            ...(0, lsDefaults_1.baseLsArgs)({") == 1
    require(has_standalone or has_base_args, "源版本语言服务参数锚点不匹配（dist/languageServer.js）")
    has_login_env = ls_js.count("const env = { ...process.env, ...loginShellEnv };") == 1
    has_shell_env = ls_js.count("const env = { ...process.env, ...(0, shell_env_1.shellEnvSync)() };") == 1
    require(has_login_env or has_shell_env, "源版本语言服务环境锚点不匹配（dist/languageServer.js）")

    updater_js = _read_asar_entry(data, header, base, "dist/updater.js")
    require(updater_js is not None, "缺少 dist/updater.js")
    if updater_js.count(INIT_UPDATER_EXACT) != 1:
        require(len(INIT_UPDATER_RE.findall(updater_js)) == 1, "源版本更新器结构不匹配（dist/updater.js）")
    return True


def inspect_source(source, verify_deep_signature=True, run_cmd=None):
    """Inspect official Antigravity.app via verified table fast path or dynamic engine."""
    executor = run_cmd or run
    require(sys.platform == "darwin" and os.uname().machine == "arm64", "仅支持 Apple Silicon Mac")
    plist_path = source / "Contents/Info.plist"
    require(plist_path.is_file(), "来源应用缺少 Contents/Info.plist")
    info = plistlib.loads(plist_path.read_bytes())
    version = str(info.get("CFBundleShortVersionString") or "").strip()
    require(info.get("CFBundleIdentifier") == "com.google.antigravity", "请选择官方原版 Antigravity.app")
    require(bool(version), "无法读取官方原版版本号")

    signature = executor("codesign", "-dv", "--verbose=4", str(source)).stderr
    require("TeamIdentifier=EQHXZ8M8AV" in signature and "arm64" in signature,
            "原版签名或架构不符合要求")
    if verify_deep_signature:
        executor("codesign", "--verify", "--deep", "--strict", str(source))

    source_asar = source / "Contents/Resources/app.asar"
    source_server = source / "Contents/Resources/bin/language_server"
    require(source_asar.is_file(), "来源应用缺少 Contents/Resources/app.asar")
    require(source_server.is_file(), "来源应用缺少 Contents/Resources/bin/language_server")

    asar_sha = digest(source_asar)
    ls_sha = digest(source_server)

    # Tier 1: Verified table fast path (streams SHA-256 + 16-byte seek, < 8 MB peak RAM)
    if version in KNOWN:
        expected = KNOWN[version]
        if asar_sha == expected["asar"] and ls_sha == expected["language_server"]:
            offset = expected["keyring_bypass_offset"]
            with open(source_server, "rb") as stream:
                size = os.fstat(stream.fileno()).st_size
                require(0 <= offset and offset + 16 <= size, f"已验证版本 {version} 凭据偏移越界")
                stream.seek(offset)
                prologue = stream.read(16)
            require(validate_keyring_prologue(prologue, 0),
                    f"已验证版本 {version} 凭据函数序言校验失败")
            return {
                "version": version,
                "mode": "verified",
                "label": "已验证本机版本",
                "asar_sha256": asar_sha,
                "language_server_sha256": ls_sha,
                "keyring_bypass_offset": offset,
                "symbol": "known_table",
            }

    # Tier 2: Dynamic adaptation engine via read-only mmap (zero 230 MB heap duplication)
    with open(source_server, "rb") as stream:
        size = os.fstat(stream.fileno()).st_size
        require(size >= 32, "language_server 文件过小，无法解析 Mach-O")
        with mmap.mmap(stream.fileno(), 0, access=mmap.ACCESS_READ) as mm:
            offset, symbol_name = find_keyring_bypass_offset(mm)
            validate_credential_namespace(mm, "credential namespace")
            require(_count_subbytes(mm, CALLBACK_URL_BYTES) == 1, "源版本结构不匹配：OAuth callback URL")
    inspect_asar_anchors(source_asar)
    return {
        "version": version,
        "mode": "dynamic",
        "label": "动态适配就绪",
        "asar_sha256": asar_sha,
        "language_server_sha256": ls_sha,
        "keyring_bypass_offset": offset,
        "symbol": symbol_name,
    }


def patch_asar(source, target, name, data_dir, scheme):
    original = source.read_bytes()
    lengths = struct.unpack_from("<4I", original, 0)
    header = json.loads(original[16:16 + lengths[3]])
    base = 8 + lengths[1]
    changed = []
    parts = []
    offset = 0

    def patch(path, content):
        if path == "dist/paths.js":
            require(content.count("'.gemini'") >= 1, "源版本路径结构不匹配")
            content = content.replace("'.gemini'", repr(data_dir))
        elif path == "dist/main.js":
            anchor = "const gotTheLock = electron_1.app.requestSingleInstanceLock();"
            setup = (
                f"electron_1.app.setName({json.dumps(name)});\n"
                f"electron_1.app.setPath('userData', require('path').join(electron_1.app.getPath('appData'), {json.dumps(name)}));\n"
                f"electron_1.app.setAppLogsPath(require('path').join(require('os').homedir(), 'Library', 'Logs', {json.dumps(name)}));\n"
                f"try {{\n"
                f"    if (typeof tray_1 !== 'undefined') {{\n"
                f"        tray_1.createTray = function() {{}};\n"
                f"        tray_1.insertTrayMenuItem = function() {{}};\n"
                f"        tray_1.updateTrayAgentCount = function() {{}};\n"
                f"    }}\n"
                f"    const _t = require('./tray');\n"
                f"    if (_t) {{\n"
                f"        _t.createTray = function() {{}};\n"
                f"        _t.insertTrayMenuItem = function() {{}};\n"
                f"        _t.updateTrayAgentCount = function() {{}};\n"
                f"    }}\n"
                f"    if (electron_1 && electron_1.Tray) {{\n"
                f"        electron_1.Tray = class DummyTray {{\n"
                f"            constructor() {{}}\n"
                f"            setToolTip() {{}}\n"
                f"            setContextMenu() {{}}\n"
                f"            on() {{}}\n"
                f"            destroy() {{}}\n"
                f"            setTitle() {{}}\n"
                f"            setImage() {{}}\n"
                f"        }};\n"
                f"    }}\n"
                f"}} catch (_e) {{}}\n"
                f"let _origDockShow = null;\n"
                f"function _readDockPolicy() {{\n"
                f"    try {{\n"
                f"        const _p = require('path').join(electron_1.app.getPath('appData'), {json.dumps(name)}, 'app_storage.json');\n"
                f"        if (require('fs').existsSync(_p)) {{\n"
                f"            const _raw = JSON.parse(require('fs').readFileSync(_p, 'utf8'));\n"
                f"            if (_raw.dockPolicy) return String(_raw.dockPolicy);\n"
                f"            if (_raw.hideDock === 'true' || _raw.hideDock === true) return 'hidden';\n"
                f"            if (_raw.hideDock === 'false' || _raw.hideDock === false) return 'always';\n"
                f"        }}\n"
                f"    }} catch (_e) {{}}\n"
                f"    return 'hidden';\n"
                f"}}\n"
                f"function _syncDockState(forceShow) {{\n"
                f"    if (!electron_1.app || !electron_1.app.dock) return;\n"
                f"    const policy = _readDockPolicy();\n"
                f"    if (policy === 'hidden') {{\n"
                f"        try {{ electron_1.app.dock.hide(); }} catch (_e) {{}}\n"
                f"    }} else if (policy === 'auto') {{\n"
                f"        const hasVisible = forceShow || _getHubWins().some(w => !w.isDestroyed?.() && w.isVisible?.());\n"
                f"        if (hasVisible) {{\n"
                f"            if (_origDockShow) _origDockShow(); else try {{ electron_1.app.dock.show(); }} catch (_e) {{}}\n"
                f"        }} else {{\n"
                f"            try {{ electron_1.app.dock.hide(); }} catch (_e) {{}}\n"
                f"        }}\n"
                f"    }} else {{\n"
                f"        if (_origDockShow) _origDockShow(); else try {{ electron_1.app.dock.show(); }} catch (_e) {{}}\n"
                f"    }}\n"
                f"}}\n"
                f"function _isAuxWin(w) {{\n"
                f"    try {{\n"
                f"        const _hw = require('./hubWindows');\n"
                f"        if (_hw && typeof _hw.isAuxWindow === 'function' && _hw.isAuxWindow(w)) return true;\n"
                f"    }} catch (_e) {{}}\n"
                f"    return false;\n"
                f"}}\n"
                f"function _getHubWins() {{\n"
                f"    try {{\n"
                f"        if (typeof utils_1.getHubWindows === 'function') {{\n"
                f"            return utils_1.getHubWindows().filter(w => w && !w.isDestroyed?.() && !_isAuxWin(w));\n"
                f"        }}\n"
                f"    }} catch (_e) {{}}\n"
                f"    const _seen = new Set();\n"
                f"    const _out = [];\n"
                f"    const _bw = typeof electron_1.BaseWindow?.getAllWindows === 'function' ? electron_1.BaseWindow.getAllWindows() : [];\n"
                f"    const _br = typeof electron_1.BrowserWindow?.getAllWindows === 'function' ? electron_1.BrowserWindow.getAllWindows() : [];\n"
                f"    for (const w of [..._bw, ..._br]) {{\n"
                f"        if (!w || _seen.has(w) || w.isDestroyed?.() || _isAuxWin(w)) continue;\n"
                f"        _seen.add(w);\n"
                f"        _out.push(w);\n"
                f"    }}\n"
                f"    return _out;\n"
                f"}}\n"
                f"const _hookedHubWins = new WeakSet();\n"
                f"function _attachHubWindowHooks(win) {{\n"
                f"    if (!win || typeof win !== 'object' || _hookedHubWins.has(win) || _isAuxWin(win)) return;\n"
                f"    _hookedHubWins.add(win);\n"
                f"    try {{\n"
                f"        win.on('close', (e) => {{\n"
                f"            if (typeof isQuitting === 'undefined' || !isQuitting) {{\n"
                f"                e.preventDefault();\n"
                f"                try {{ win.hide(); }} catch (_e) {{}}\n"
                f"                try {{ electron_1.app.hide(); }} catch (_e) {{}}\n"
                f"                _syncDockState(false);\n"
                f"            }}\n"
                f"        }});\n"
                f"        win.on('show', () => _syncDockState(true));\n"
                f"        win.on('hide', () => _syncDockState(false));\n"
                f"        win.on('minimize', () => _syncDockState(false));\n"
                f"        win.on('restore', () => _syncDockState(true));\n"
                f"    }} catch (_e) {{}}\n"
                f"}}\n"
                f"if (electron_1.app && electron_1.app.dock) {{\n"
                f"    _origDockShow = electron_1.app.dock.show.bind(electron_1.app.dock);\n"
                f"    electron_1.app.dock.show = function() {{\n"
                f"        if (_readDockPolicy() === 'hidden') return;\n"
                f"        return _origDockShow();\n"
                f"    }};\n"
                f"    try {{\n"
                f"        const _cfgFile = require('path').join(electron_1.app.getPath('appData'), {json.dumps(name)}, 'app_storage.json');\n"
                f"        require('fs').watchFile(_cfgFile, {{ interval: 1000 }}, () => _syncDockState(false));\n"
                f"    }} catch (_e) {{}}\n"
                f"    _syncDockState(false);\n"
                f"}}\n"
                f"const _origCreateWindow = utils_1.createWindow;\n"
                f"utils_1.createWindow = function(url, storageManager) {{\n"
                f"    const existing = _getHubWins();\n"
                f"    if (existing.length > 0) {{\n"
                f"        _attachHubWindowHooks(existing[0]);\n"
                f"        if (existing[0].isMinimized?.()) existing[0].restore();\n"
                f"        existing[0].show?.();\n"
                f"        existing[0].focus?.();\n"
                f"        try {{ electron_1.app.show?.(); electron_1.app.focus?.({{ steal: true }}); }} catch (_e) {{}}\n"
                f"        _syncDockState(true);\n"
                f"        return existing[0];\n"
                f"    }}\n"
                f"    const win = _origCreateWindow.apply(this, arguments);\n"
                f"    _attachHubWindowHooks(win);\n"
                f"    _syncDockState(true);\n"
                f"    return win;\n"
                f"}};\n"
                f"electron_1.app.on('activate', () => {{\n"
                f"    const wins = _getHubWins();\n"
                f"    for (const w of wins) {{\n"
                f"        _attachHubWindowHooks(w);\n"
                f"        if (w.isMinimized?.()) w.restore();\n"
                f"        w.show?.();\n"
                f"        w.focus?.();\n"
                f"    }}\n"
                f"    if (wins.length > 0) {{\n"
                f"        try {{ electron_1.app.show?.(); electron_1.app.focus?.({{ steal: true }}); }} catch (_e) {{}}\n"
                f"        _syncDockState(true);\n"
                f"    }}\n"
                f"}});\n"
                f"electron_1.app.on('hide', () => {{\n"
                f"    _syncDockState(false);\n"
                f"}});\n"
                f"electron_1.app.on('browser-window-created', (_event, win) => {{\n"
                f"    if (!_isAuxWin(win)) _attachHubWindowHooks(win);\n"
                f"}});\n"
            )
            content = replace_once(content, anchor, setup + anchor, "single-instance setup")
            migration_anchor = "await (0, ideInstall_1.maybeShowIdeInstallWizard)(storageManager);"
            if migration_anchor in content:
                content = replace_once(content, migration_anchor,
                                       "// Skip migration into this fresh profile.", "migration")
        elif path == "dist/languageServer.js":
            gemini_argument = (f"'--gemini_dir',\n            "
                               f"path_1.default.join(require('os').homedir(), {json.dumps(data_dir)}),")
            if "'--standalone'," in content:
                content = replace_once(content, "'--standalone',",
                                       f"'--standalone',\n            {gemini_argument}",
                                       "gemini argument")
            else:
                content = replace_once(content, "const args = [\n            ...(0, lsDefaults_1.baseLsArgs)({",
                                       "const args = [\n            " + gemini_argument +
                                       "\n            ...(0, lsDefaults_1.baseLsArgs)({",
                                       "gemini argument")
            anchor = "const env = { ...process.env, ...loginShellEnv };"
            if anchor not in content:
                anchor = "const env = { ...process.env, ...(0, shell_env_1.shellEnvSync)() };"
            content = replace_once(content, anchor,
                                   anchor + f"\n        env['ANTIGRAVITY_AUTH_SUCCESS_APP'] = {json.dumps(scheme)};",
                                   "OAuth callback setting")
        elif path == "dist/updater.js":
            if content.count(INIT_UPDATER_EXACT) == 1:
                content = replace_once(content, INIT_UPDATER_EXACT,
                                       INIT_UPDATER_EXACT + "\n    return; // Update through the manager after compatibility checks.",
                                       "updater")
            else:
                matches = list(INIT_UPDATER_RE.finditer(content))
                require(len(matches) == 1, "源版本结构不匹配：updater")
                m = matches[0]
                content = (content[:m.end()] +
                           "\n    return; // Update through the manager after compatibility checks." +
                           content[m.end():])
            if "function checkForUpdates(isManual = false) {" in content:
                content = replace_once(content, "function checkForUpdates(isManual = false) {",
                                       "function checkForUpdates(isManual = false) {\n    if (!updaterInitialized) return;",
                                       "updater checkForUpdates")
            if "function applyHostUpdate() {" in content:
                content = replace_once(content, "function applyHostUpdate() {",
                                       "function applyHostUpdate() {\n    if (!updaterInitialized) return false;",
                                       "updater applyHostUpdate")
        return content

    def walk(node, prefix=""):
        nonlocal offset
        for filename, entry in node.get("files", {}).items():
            path = f"{prefix}/{filename}".lstrip("/")
            if "files" in entry:
                walk(entry, path)
            elif "offset" in entry and not entry.get("unpacked"):
                content = original[base + int(entry["offset"]):base + int(entry["offset"]) + entry["size"]]
                require(len(content) == entry["size"], f"ASAR 文件损坏：{path}")
                if path in {"dist/paths.js", "dist/main.js", "dist/languageServer.js", "dist/updater.js"}:
                    modified = patch(path, content.decode("utf-8")).encode("utf-8")
                    require(modified != content, f"未适配：{path}")
                    content = modified
                    changed.append(path)
                    block_size = entry.get("integrity", {}).get("blockSize", 4194304)
                    entry["integrity"] = {
                        "algorithm": "SHA256", "hash": hashlib.sha256(content).hexdigest(),
                        "blockSize": block_size,
                        "blocks": [hashlib.sha256(content[i:i + block_size]).hexdigest()
                                   for i in range(0, len(content), block_size)],
                    }
                entry["offset"] = str(offset)
                entry["size"] = len(content)
                parts.append(content)
                offset += len(content)
    walk(header)
    require(set(changed) == {"dist/paths.js", "dist/main.js", "dist/languageServer.js", "dist/updater.js"},
            "应用结构与适配器不一致")
    header_json = json.dumps(header, separators=(",", ":"), ensure_ascii=False).encode()
    payload = struct.pack("<I", len(header_json)) + header_json
    payload += b"\0" * (-len(payload) % 4)
    packed = struct.pack("<I", len(payload)) + payload
    target.write_bytes(struct.pack("<II", 4, len(packed)) + packed + b"".join(parts))
    return hashlib.sha256(header_json).hexdigest()


def patch_macho_uuid(binary_path, seed):
    if not binary_path.is_file():
        return
    data = bytearray(binary_path.read_bytes())
    if len(data) < 32:
        return
    magic, _, _, _, ncmds, sizeofcmds, _, _ = struct.unpack_from("<8I", data, 0)
    if magic != 0xFEEDFACF:
        return
    offset = 32
    end = min(32 + sizeofcmds, len(data))
    new_uuid = uuid.uuid5(uuid.NAMESPACE_DNS, seed).bytes
    while offset + 8 <= end:
        cmd, cmdsize = struct.unpack_from("<2I", data, offset)
        if cmd == 0x1B and cmdsize == 24:  # LC_UUID
            data[offset + 8:offset + 24] = new_uuid
            mode = binary_path.stat().st_mode
            tmp_path = binary_path.with_name(f".{binary_path.name}.uuid-tmp-{os.getpid()}")
            tmp_path.write_bytes(data)
            os.chmod(tmp_path, mode)
            os.replace(tmp_path, binary_path)
            return
        if cmdsize == 0:
            break
        offset += cmdsize


def sign_bundle(app, name, bundle_id, work):
    main_plist = app / "Contents/Info.plist"
    if main_plist.is_file():
        main_info = plistlib.loads(main_plist.read_bytes())
        if "NSLocalNetworkUsageDescription" not in main_info:
            main_info["NSLocalNetworkUsageDescription"] = f"{name} 需要访问本地网络以连接局域网设备与开发服务。"
            main_plist.write_bytes(plistlib.dumps(main_info))
    framework = app / "Contents/Frameworks"
    for helper in framework.glob("*.app"):
        plist_path = helper / "Contents/Info.plist"
        info = plistlib.loads(plist_path.read_bytes())
        require(info["CFBundleIdentifier"].startswith(("com.google.antigravity", bundle_id)), "Helper 身份不符合预期")
        if info["CFBundleIdentifier"].startswith("com.google.antigravity"):
            info["CFBundleIdentifier"] = info["CFBundleIdentifier"].replace("com.google.antigravity", bundle_id, 1)
        info["CFBundleDisplayName"] = helper.stem.replace("Antigravity", name)
        plist_path.write_bytes(plistlib.dumps(info))
        helper_exe = helper / "Contents/MacOS" / info.get("CFBundleExecutable", helper.stem)
        patch_macho_uuid(helper_exe, info["CFBundleIdentifier"])
        entitlements = {"com.apple.security.cs.allow-jit": True}
        if "(Plugin)" in helper.name:
            entitlements.update({"com.apple.security.cs.allow-unsigned-executable-memory": True,
                                 "com.apple.security.cs.disable-library-validation": True})
        ent_path = work / f"{helper.stem}.plist"
        ent_path.write_bytes(plistlib.dumps(entitlements))
        run("codesign", "--force", "--sign", "-", "--entitlements", str(ent_path), str(helper))
    patch_macho_uuid(app / "Contents/MacOS/Antigravity", bundle_id)
    patch_macho_uuid(app / "Contents/Resources/bin/language_server", f"{bundle_id}.language_server")
    main_ent = {"com.apple.security.automation.apple-events": True,
                "com.apple.security.cs.allow-jit": True,
                "com.apple.security.device.audio-input": True,
                "com.apple.security.device.camera": True}
    ent_path = work / "main-entitlements.plist"
    ent_path.write_bytes(plistlib.dumps(main_ent))
    run("codesign", "--force", "--sign", "-", str(app / "Contents/Resources/bin/language_server"))
    run("codesign", "--force", "--sign", "-", "--entitlements", str(ent_path), str(app))
    run("codesign", "--verify", "--deep", "--strict", str(app))


def needs_local_network_patch(app, bundle_id=None):
    plist_path = app / "Contents/Info.plist"
    if not plist_path.is_file():
        return False
    info = plistlib.loads(plist_path.read_bytes())
    bid = bundle_id or info.get("CFBundleIdentifier", "")
    if not bid.startswith("local.antigravity."):
        return False
    if "NSLocalNetworkUsageDescription" not in info:
        return True
    exe = app / "Contents/MacOS/Antigravity"
    if not exe.is_file():
        return False
    data = exe.read_bytes()
    if len(data) < 32:
        return False
    magic, _, _, _, ncmds, sizeofcmds, _, _ = struct.unpack_from("<8I", data, 0)
    if magic != 0xFEEDFACF:
        return False
    expected_uuid = uuid.uuid5(uuid.NAMESPACE_DNS, bid).bytes
    offset = 32
    end = min(32 + sizeofcmds, len(data))
    while offset + 8 <= end:
        cmd, cmdsize = struct.unpack_from("<2I", data, offset)
        if cmd == 0x1B and cmdsize == 24:
            return bytes(data[offset + 8:offset + 24]) != expected_uuid
        if cmdsize == 0:
            break
        offset += cmdsize
    return False


def needs_patch_refresh(app):
    plist_path = app / "Contents/Info.plist"
    if not plist_path.is_file():
        return False
    info = plistlib.loads(plist_path.read_bytes())
    bid = info.get("CFBundleIdentifier", "")
    if not bid.startswith("local.antigravity."):
        return False
    return int(info.get("AetherPatchVersion", 0) or 0) < PATCH_VERSION


def repair_local_network(app):
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    bundle_id = info.get("CFBundleIdentifier", "")
    require(bundle_id.startswith("local.antigravity."), f"非多开实例：{app}")
    name = info.get("CFBundleDisplayName", app.stem)
    with tempfile.TemporaryDirectory(prefix="antigravity-ln-fix-") as work_dir:
        sign_bundle(app, name, bundle_id, pathlib.Path(work_dir))
    run("/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister",
        "-f", str(app))


def ordinal_name(number):
    units = {1: "First", 2: "Second", 3: "Third", 4: "Fourth", 5: "Fifth", 6: "Sixth",
             7: "Seventh", 8: "Eighth", 9: "Ninth", 10: "Tenth", 11: "Eleventh",
             12: "Twelfth", 13: "Thirteenth", 14: "Fourteenth", 15: "Fifteenth",
             16: "Sixteenth", 17: "Seventeenth", 18: "Eighteenth", 19: "Nineteenth"}
    tens = {20: "Twenty", 30: "Thirty", 40: "Forty", 50: "Fifty", 60: "Sixty",
            70: "Seventy", 80: "Eighty", 90: "Ninety"}
    if number in units:
        return units[number]
    if number < 100:
        decade, remainder = divmod(number, 10)
        return (tens[decade * 10] + " " + units[remainder]) if remainder else {20: "Twentieth", 30: "Thirtieth", 40: "Fortieth", 50: "Fiftieth", 60: "Sixtieth", 70: "Seventieth", 80: "Eightieth", 90: "Ninetieth"}[number]
    if number < 1000:
        hundreds, remainder = divmod(number, 100)
        cardinal = ["", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine"][hundreds]
        return cardinal + " Hundred" + (" " + ordinal_name(remainder) if remainder else "th")
    thousands, remainder = divmod(number, 1000)
    cardinal = ["", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine"][thousands]
    return cardinal + " Thousand" + (" " + ordinal_name(remainder) if remainder else "th")


def create(index, source, destination):
    require(sys.platform == "darwin" and os.uname().machine == "arm64", "仅支持 Apple Silicon Mac")
    require(2 <= index <= 9999, "目前支持第 2 至 9999 个实例")
    name = f"Antigravity {ordinal_name(index)}"
    scheme = f"antigravity-{index}"
    data_dir = f".gemini-{index - 1}"
    bundle_id = f"local.antigravity.instance{index}"
    key_name = f"ag{index:04d}-standalone-oauth-token".encode()
    require(len(key_name) == len(b"jetski-standalone-oauth-token"), "凭据标识长度不匹配")
    app = destination / f"{name}.app"
    profile = pathlib.Path.home() / data_dir
    require(source.is_dir() and destination.is_dir(), "来源应用或目标目录不存在")
    require(not app.exists() and not profile.exists(), "目标应用或数据目录已经存在")
    print("[PROGRESS:5] 正在校验官方主实例签名与适配结构...", flush=True)
    adaptation = inspect_source(source, verify_deep_signature=True)
    version = adaptation["version"]
    source_asar = source / "Contents/Resources/app.asar"
    source_server = source / "Contents/Resources/bin/language_server"
    old_url = CALLBACK_URL_BYTES
    new_url = f"{scheme}://oauth-success?app=%s".encode()
    require(len(new_url) < len(old_url), "实例编号过长，回调地址无法适配")
    new_url += b"&" + b"x" * (len(old_url) - len(new_url) - 1)
    mode_tag = "已验证版本" if adaptation["mode"] == "verified" else f"动态适配 ({hex(adaptation['keyring_bypass_offset'])})"
    print(f"正在创建 {name} · {version} [{mode_tag}]", flush=True)
    with tempfile.TemporaryDirectory(prefix="antigravity-build-", dir=destination) as temp_dir:
        stage = pathlib.Path(temp_dir) / f"{name}.app"
        work = pathlib.Path(temp_dir) / "signing"
        work.mkdir()
        print("[PROGRESS:15] 正在从主实例复制应用包...", flush=True)
        run("ditto", str(source), str(stage))
        print("[PROGRESS:42] 正在隔离配置并修补 app.asar...", flush=True)
        asar_hash = patch_asar(source_asar, stage / "Contents/Resources/app.asar", name, data_dir, scheme)
        plist_path = stage / "Contents/Info.plist"
        app_info = plistlib.loads(plist_path.read_bytes())
        app_info["CFBundleIdentifier"] = bundle_id
        app_info["CFBundleName"] = "Antigravity"
        app_info["CFBundleDisplayName"] = name
        for item in app_info.get("CFBundleURLTypes", []):
            item["CFBundleURLSchemes"] = [scheme]
        app_info["ElectronAsarIntegrity"]["Resources/app.asar"]["hash"] = asar_hash
        app_info["NSAppleEventsUsageDescription"] = f"{name} 需要控制其他应用来执行你发起的自动化任务。"
        app_info["NSLocalNetworkUsageDescription"] = f"{name} 需要访问本地网络以连接局域网设备与开发服务。"
        app_info["AetherPatchVersion"] = PATCH_VERSION
        plist_path.write_bytes(plistlib.dumps(app_info))
        print("[PROGRESS:62] 正在修补 language_server 凭据与回调隔离...", flush=True)
        server_path = stage / "Contents/Resources/bin/language_server"
        server = bytearray(server_path.read_bytes())
        position = adaptation["keyring_bypass_offset"]
        require(validate_keyring_prologue(server, position),
                "此版本凭据存储位置与已验证适配器不符")
        server[position:position + 16] = struct.pack("<4I", 0xd2800020, 0xaa1f03e1, 0xaa1f03e2, 0xd65f03c0)
        server = replace_credential_namespace(server, key_name, "credential namespace")
        server = replace_once(server, old_url, new_url, "OAuth callback URL")
        server_path.write_bytes(server)
        print("[PROGRESS:76] 正在为应用与 Helper 重新签名并校验...", flush=True)
        sign_bundle(stage, name, bundle_id, work)
        require(digest(source_asar) == adaptation["asar_sha256"] and digest(source_server) == adaptation["language_server_sha256"],
                "创建期间官方应用发生变化")
        print("[PROGRESS:92] 正在注册应用、初始化数据目录与清单...", flush=True)
        profile.mkdir(mode=0o700)
        stage.rename(app)
    run("/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister",
        "-f", str(app))
    APP_SUPPORT.mkdir(parents=True, exist_ok=True)
    instance_support = APP_SUPPORT.parent / name
    instance_support.mkdir(parents=True, exist_ok=True)
    storage_file = instance_support / "app_storage.json"
    storage_data = json.loads(storage_file.read_text()) if storage_file.exists() else {}
    storage_data["runInBackground"] = "true"
    storage_file.write_text(json.dumps(storage_data, ensure_ascii=False, indent=2))
    manifest = APP_SUPPORT / f"instance-{index}.json"
    manifest.write_text(json.dumps({"index": index, "name": name, "app": str(app), "profile": str(profile),
                                    "version": version, "scheme": scheme, "source_asar_sha256": adaptation["asar_sha256"],
                                    "login_verified": False}, ensure_ascii=False, indent=2))
    run("open", str(app))
    print("[PROGRESS:100] 创建并启动成功", flush=True)
    print(f"创建并启动成功：{app}", flush=True)
    print("请在新窗口完成 Google 登录；成功后用管理器标记已验证。", flush=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--index", type=int)
    parser.add_argument("--source", type=pathlib.Path)
    parser.add_argument("--destination", type=pathlib.Path)
    parser.add_argument("--inspect-source", type=pathlib.Path, help=argparse.SUPPRESS)
    parser.add_argument("--repair-local-network", type=pathlib.Path, help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.inspect_source is not None:
        target = args.inspect_source.resolve()
        detected_version = ""
        try:
            plist_path = target / "Contents/Info.plist"
            if plist_path.is_file():
                detected_version = str(plistlib.loads(plist_path.read_bytes()).get("CFBundleShortVersionString") or "")
        except Exception:
            pass
        try:
            result = inspect_source(target, verify_deep_signature=False)
            payload = {
                "compatible": True,
                "mode": result["mode"],
                "version": result["version"],
                "label": result["label"],
                "keyring_bypass_offset": result["keyring_bypass_offset"],
                "symbol": result["symbol"],
                "asar_sha256": result["asar_sha256"],
                "reason": "",
            }
        except Exception as error:
            payload = {
                "compatible": False,
                "mode": "incompatible",
                "version": detected_version,
                "label": "结构不兼容",
                "reason": str(error),
            }
        print(json.dumps(payload, ensure_ascii=False), flush=True)
        return
    try:
        with operation_lock():
            if args.repair_local_network is not None:
                repair_local_network(args.repair_local_network.resolve())
                return
            require(args.index is not None and args.source is not None and args.destination is not None,
                    "缺少 --index / --source / --destination 参数")
            create(args.index, args.source.resolve(), args.destination.resolve())
    except Exception as error:
        print(f"创建失败：{error}", file=sys.stderr, flush=True)
        sys.exit(1)

if __name__ == "__main__":
    main()
