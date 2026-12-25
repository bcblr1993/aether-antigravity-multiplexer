# Aether Antigravity Multiplexer 3.4.0

适用：Apple Silicon（M 系列）Mac，macOS 13 或更新版本（含 macOS 26 原生 Liquid Glass 与无障碍降级）。本工具是本机图形化多开管理器；安装包不包含 Google Antigravity 程序。

## 核心特性

- **软件更新**：从应用菜单、状态栏或设置检查更新。更新窗口跟随当前主题，按版本展示说明和安装进度。

- **AetherRoute v4.0 设计语言**：Quiet Luxury · Fanito 单色仪表架构，7pt 磨砂芯片选中态、`18pt` `.aetherPanel()` 顶层面板、CPU 和内存最近 24 次采样趋势、资料和缓存占比、`AetherOpticalMedallion` 光学徽章、`AetherStatusBeacon` 状态信标与 `AetherCopyButton` 绿色确认胶囊。
- **Color Study 色彩研究工作室 & GPU 流动光效**：
  - 独立外观模式（`跟随系统` / `浅色` / `深色`，全局同步 `NSApplication.shared.appearance`）与 `00 纯净默认` + `01..10` 十套静奢四阶光谱主题（`羊绒暖砂`、`丝绒波尔多`、`北欧峡湾`、`烟熏鸢尾`、`琥珀暮色`、`香槟石板`、`威尼斯陶土`、`银灰玄墨`、`黑曜松针`、`京都抹茶`）。
  - 支持 152pt 交互预览卡直接横向拖拽 `0%–100%` 色阶、`AetherLensSlider` 光学透镜滑块、窗口通透度调节（真 `NSWindow` 透明穿透）、WindowServer GPU CoreAnimation 28° 斜射光束与 7 条竖纹折射玻璃肋，以及 `灵动` / `柔和` / `精简` 三档动效风格。
- **免更新动态主实例适配引擎**：
  - 官方 Antigravity 更新未来版本后无需等待管理器发版，即可直接基于 `/Applications/Antigravity.app` 创建和升级分身：自动校验 Google Apple Silicon 签名（`TeamIdentifier=EQHXZ8M8AV`）、动态解析 64 位 Mach-O Go `pclntab` 定位 `.shouldBypassKeyring` 入口并校验 ARM64 函数序言、动态检查 `app.asar` 锚点与双槽位凭据，结果本地缓存。
  - 后台自动感知主实例 `Info.plist` 更新并主动推送系统通知；支持查看与复制结构化适配诊断 JSON。
- **高性能低内存多开管理**：
  - 独立 `AppearanceStore` 状态隔离与防抖落盘，拖拽滑块零卡顿；Dock 变更 400ms 合并防抖。
  - Python 引擎采用只读 `mmap` 零堆拷贝扫描 `language_server`，大幅降低多分身内存与 I/O 占用。
  - 创建实例与批量升级均输出单调递增 `[PROGRESS:0~100]` 流式进度，并支持运行中随时中止与输出上限保护。
  - 升级支持可选「升级前创建安全备份」开关与同版本「基于主实例重建」同步。
- **安全维护与效率工具**：
  - 全局快捷键 `⌥0`（一键收起全部窗口）与 `⌥1`–`⌥9`（快速切换对应编号实例）。
  - **扇形光盘悬浮迷你模式（`⌘⇧M` / 工具栏「迷你」）**：无边框透明悬浮 `NSPanel`，静止 `56pt` 光学状态分段环、悬停错峰弹簧旋开、点击穿透与首次点击秒切、自由拖拽与贴边自动折叠（`180°` 半环 / `110°` 扇角）。
  - **实例列表双击直达窗口**：分栏列表单击瞬时选中、双击直接调出 / 恢复 / 启动对应实例窗口。
  - 实时 **Google 账号** 登录态检测、同号复用标识与侧边栏自动分组。
  - 实例未运行时支持安全「清空独立工作空间」与「永久销毁实例」（需输入完整实例名二次确认，且校验无共享凭据与后台进程）。
  - 内置 Sparkle 2 在线更新（Developer ID + EdDSA 双重签名）。

## 安装与使用

从 [Releases](https://github.com/bcblr1993/aether-antigravity-multiplexer/releases) 下载 Apple Silicon 安装包，解压后将 `Aether Antigravity Multiplexer.app` 放入“应用程序”。电脑需同时安装官方 Apple Silicon 版 `Antigravity.app`。

- **新建实例**：点击右上角“新建实例”，按 `#02`（`Antigravity Second`）顺次分配独立 `.gemini-N`、窗口缓存、日志、凭据标识与回调协议。
- **升级 / 同步副本**：在侧边栏主实例状态卡点击“一键升级全部”，或在详情页“与主实例同步”区域单独升级/重建指定副本。
- **外观与色彩研究**：点击侧边栏左下角色板按钮快速切换，或打开“设置 (⌘,)”进入完整色彩研究工作室。
- **迷你悬浮快切**：点击工具栏「迷你」、菜单栏入口或按 `⌘⇧M` 切换至扇形光盘悬浮圆环；悬停展开、单击秒切、拖至屏幕边缘自动折叠，右键可展开主窗或重置位置。
- **适配诊断**：在设置页「主实例动态适配引擎」行点击“查看诊断”（或在不兼容时点击侧边栏“诊断”）可查看与复制结构化 JSON 诊断信息。

## 签名与边界

管理器为 ARM64 原生应用，正式安装包使用 Developer ID Application 签名并提交 Apple 公证。生成的 Antigravity 副本仅在本机使用 ad-hoc 签名，系统隐私权限可能要求每个实例单独授权。

Google 当前条款限制复制或修改其软件；此工具只打包自有管理器代码和本机适配逻辑，不附带也不分发 Google 程序。对外分发或商用前，请先确认 Google 授权与当前条款：https://policies.google.com/terms?hl=en 、https://antigravity.google/terms 。

## 开发、发布与磁盘维护

```sh
# 单元测试门禁
python3 -m unittest discover -s tests -v
swift test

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
