# Aether Antigravity Multiplexer 4.6.0

适用：Apple Silicon（M 系列）Mac，macOS 13 或更新版本（含 macOS 26 原生 Liquid Glass 与无障碍降级）。本工具是本机图形化多开管理器；安装包不包含 Google Antigravity 程序。

## 核心特性

- **官方版本验证与免更新动态适配引擎**：
  - 内置官方 Apple Silicon `Antigravity 2.43.1`（及历代版本）签名、ASAR 与 `language_server` 偏移指纹，流式校验峰值内存 `< 8 MB`。
  - 官方未来升级新版本后无需等待管理器发版，即可直接基于 `/Applications/Antigravity.app` 创建与升级分身：自动校验 Google 签名（`TeamIdentifier=EQHXZ8M8AV`）、只读 `mmap` 动态解析 64 位 Mach-O Go `pclntab` 定位 `.shouldBypassKeyring` 入口并校验 ARM64 函数序言、动态检查 `app.asar` 锚点与双槽位凭据。
  - 后台自动感知主实例 `Info.plist` 更新并主动推送升级提醒；支持在侧边栏或设置页查看与复制结构化适配诊断 JSON。
- **运行日志智能分析与存储残留巡检**：
  - **运行日志分析器（`InstanceLogAnalyzer` + `LogInspectorSheet`）**：按尾部 `64 KB` 零阻塞读取每个实例的 `main.log` 与 `language_server.log`，自动剥离 Go `logging before google.Init:` 前缀噪音，智能归类登录凭据、网络/Mesh 通道与内置浏览器视图异常；支持「仅错误 / 异常与警告 / 全部尾部」三态过滤、来源/关键字筛选、点击展开完整堆栈与单行复制、运行中实例 3 秒 Live Tail 自动追踪及一键复制诊断摘要。
  - **三栏分页设置工作台与存储残留勾选清理（`PreferencesTab` + `StorageHygieneScanner`）**：设置窗口划分为「外观与色彩」「通用与交互」「引擎与存储」三个分段页；存储巡检卡片后台只读扫描历史升级备份、旧版废弃状态文件及已卸载分身遗留的孤儿日志目录，支持逐项勾选/全选、访达定位与二次确认安全清理。
- **低内存、低唤醒与瞬时窗口响应**：
  - **有界内存、单次进程快照与零重分配采样**：`TelemetryScanner` 采用 `64` 条有界尾部缓存与过期字典自动修剪；`InstanceStore` 采用单次 `NSWorkspace` 进程快照（`runningApplicationSnapshot()`）与跨周期增量保留的 CDP 会话/工作区缓存（`cachedCDPWorkspaces`）；`NativeProcessMonitor` 采用单缓冲区游标广度遍历调用 `proc_listpids` / `proc_pidinfo`（零子进程），侧边栏与菜单栏实时汇总全实例常驻内存与数据占用。
  - **`mtime` / TTL 缓存与分级轮询**：账号检测与磁盘占用均基于文件修改时间与 TTL 缓存；已知活跃会话执行 `O(1)` 单次 `stat()` 命中；已收起后台实例自动放宽本地 CDP 轮询间隔并启用 `tolerance: 0.6` XNU Timer Coalescing 节能合并。
  - **乐观聚焦与日志流节流**：调出、收起与折叠窗口均提供 `< 16ms` 乐观状态投射与 `.userInteractive` 无障碍置顶（`kAXRaiseAction`）；克隆与升级输出流采用 `40ms` 帧合并节流并实时刷新 `[PROGRESS:0~100]` 进度。
- **AetherRoute v4.0 设计语言、多维度排序 & Color Study 光谱工作室**：
  - Quiet Luxury · Fanito 单色仪表架构，7pt 磨砂芯片选中态、`18pt` 顶层面板、五维度实例排序（`默认编号` / `活跃状态` / `CPU 占用` / `内存占用` / `数据占用`）、详情页三列等高遥测条（24 次采样趋势 + `50%` 虚线参考线 + 峰值读数 + 资料/缓存实时拆分）、双击内联重命名、`Bundle Identifier` 一键复制、网格实时任务脉动条、`AetherOpticalMedallion` 光学徽章、`AetherStatusBeacon` 状态信标与 `AetherCopyButton` 确认胶囊。
  - 独立三态外观（`跟随系统` / `浅色` / `深色`，全局同步 AppKit 外观与更新窗口）及 `00 纯净默认` + `01..10` 十套静奢四阶光谱主题，支持 152pt 预览卡拖拽色阶、窗口通透度调节与 GPU 28° 竖纹折射光效。
- **全键盘导航、右键菜单、菜单栏舰队指令与悬浮迷你圆盘**：
  - 应用内快捷键：`⌘N` 新建分身、`⌘F` 搜索实例（`Esc` 清空失焦）、`⌘R` 强制刷新、`⌘↑` / `⌘↓` 上下切换实例并自动平滑跟随滚动、`⌘↩` 调出选中实例、`⌘⇧K` 收起全部窗口、`⌘⇧M` 切换迷你模式；全局热键 `⌥0` 收起全部、`⌥1`–`⌥9` 秒切对应编号实例。
  - 分栏列表与网格卡片均支持单击选中、双击直达窗口以及完整原生右键快捷菜单；菜单栏实时显示运行数、任务数与常驻内存总计，并直达新建分身与一键升级全部。
  - **扇形光盘悬浮迷你模式（Radial Dial）**：无边框非激活透明 `NSPanel`，点击穿透、首次点击秒切、贴边自动折叠（`180°` / `110°`）、活跃任务扇叶高亮描边与右键快捷管理，完整尊重系统「减弱动态效果」。
  - 内置 Sparkle 2 在线更新（Developer ID + EdDSA 双重签名），更新面板跟随当前主题与深浅色。

## 安装与使用

从 [Releases](https://github.com/bcblr1993/aether-antigravity-multiplexer/releases) 下载 Apple Silicon 安装包，解压后将 `Aether Antigravity Multiplexer.app` 放入“应用程序”。电脑需同时安装官方 Apple Silicon 版 `Antigravity.app`。

- **新建实例**：点击右上角“新建实例”（或按 `⌘N`），按 `#02`（`Antigravity Second`）顺次分配独立 `.gemini-N`、窗口缓存、日志、凭据标识与回调协议。
- **升级 / 同步副本**：在侧边栏主实例状态卡点击“一键升级全部”，或在详情页/右键菜单单独升级、基于主实例重建指定副本。
- **日志分析与存储巡检**：在实例详情页“快捷操作”或列表/网格右键菜单点击“运行日志分析”排查异常；打开“设置 (`⌘,`)”滑至底部可执行存储残留巡检与确认清理。
- **迷你悬浮快切**：点击工具栏「迷你」、菜单栏入口或按 `⌘⇧M` 切换至扇形光盘悬浮圆环。

## 签名与边界

管理器为 ARM64 原生应用，正式安装包使用 Developer ID Application 签名并提交 Apple 公证。生成的 Antigravity 副本仅在本机使用 ad-hoc 签名，系统隐私权限可能要求每个实例单独授权。

Google 当前条款限制复制或修改其软件；此工具只打包自有管理器代码和本机适配逻辑，不附带也不分发 Google 程序。对外分发或商用前，请先确认 Google 授权与当前条款：https://policies.google.com/terms?hl=en 、https://antigravity.google/terms 。

## 开发、发布与磁盘维护

```sh
# 单元测试门禁
python3 -m unittest discover -s tests -v

# 本地构建（需要 Xcode CLI Tools 与 SwiftPM）
./build.sh

# 签名公证打包（需设置 SIGN_IDENTITY 与 NOTARY_PROFILE）
./scripts/package-release.sh

# 一键发布、同步官网并自动执行发布后清理
./scripts/publish-release.sh

# 手动清理构建缓存与临时产物
./scripts/clean.sh --post-release   # 发布后清理
./scripts/clean.sh --deep           # 深度清理
```

完整发布规范请参阅 [docs/RELEASE_PROCESS.md](docs/RELEASE_PROCESS.md)。
