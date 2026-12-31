# 瘦身后审计报告（2026-12-31，基线 `0c13b29f`）

> 只审计、先不删代码；判定依据 = 实际 import 引用方（`Sources/` / `CLI/` / `Packages/` / 测试 / 脚本）、文件数与行数、是否只剩骨架、是否还有失效依赖。
> 核心边界口径：**libghostty 终端 + 最小窗口 / 标签 / 会话骨架 + 设置 + 命令行 / socket 入口 + Plugin 宿主与接口层**（见 `docs/plugins.md`）。

## 一、Packages/macOS 17 个包

| 包 | 用途一句话 | 被谁依赖（import 文件数） | 判定 | 依据 |
| --- | --- | --- | --- | --- |
| `CmdrFoundation` | 基础类型、配置校验 schema、Plugin 宿主 / 合约（`CmdrPluginHost` 等） | app Sources 126、CLI 9、其余 11 个包 104 | **保留（核心必需）** | 194 源文件 / 39,440 行；Plugin 宿主公开 API 在此；无内部依赖 |
| `CmdrSettings` | 设置目录、值类型、`cmux.json` / 设置文件存储、socket 控制设置 | app Sources 74、CLI 4、`CmdrControlSocket` 19、`CmdrSettingsUI` 108、`CmdrWorkspaces` 8 | **保留（核心必需）** | 199 源文件 / 26,532 行；配置与设置读取的单一来源 |
| `CmdrTerminal` | 终端 surface 创建 / 渲染 / 输入 / 生命周期（Ghostty 桥） | app Sources 84、测试 77 | **保留（核心必需）** | 144 源文件 / 29,132 行；终端本体；⚠️ `Package.swift` 仍引用已删的 `CMUXDebugLog` / `CMUXAgentLaunch` / `CMUXMobileCore`，需在后续清理 |
| `CmdrTerminalCore` | 终端核心模型（配置、surface 状态、预测中心等） | app Sources 56、CLI 1、`CmdrTerminal` 50 | **保留（核心必需）** | 136 源文件 / 19,702 行；⚠️ 仍引用已删的 `CMUXDebugLog` |
| `CmdrWorkspaces` | 工作区（tab 容器）/ surface 恢复 / 会话模型 | app Sources 56、`CmdrAppKitSupportUI` 6 | **保留（核心必需）** | 102 源文件 / 17,179 行；⚠️ 仍引用已删的 `CMUXDebugLog` / `CMUXAgentLaunch` |
| `CmdrPanes` | pane / split 几何、布局树与等分计算 | app Sources 23 | **保留（核心必需）** | 21 源文件 / 2,537 行；pane/split 是内核职责 |
| `CmdrWindowing` | 窗口路由 / 单实例 / 显示器几何 / 窗口恢复辅助 | app Sources 6、CLI 0、测试 3 | **保留（核心必需）** | 15 源文件 / 1,705 行；多窗口与窗口骨架依赖 |
| `CmdrAppKitSupportUI` | AppKit 支撑 UI：窗口 chrome / 背景、popover、图标渲染、鼠标 / 滚动辅助 | app Sources 32、测试 13 | **保留（核心必需）** | 72 源文件 / 8,089 行；窗口外观与通用控件支撑；含少量 `AboutTitlebarDebug` 调试辅助（待定，非阻塞） |
| `CmdrSidebar` | 侧栏骨架、布局、拖拽、Git 状态模型、自定义侧栏数据快照、扩展宿主 | app Sources 36、测试 16 | **保留（核心必需，含历史遗留）** | 49 源文件 / 6,255 行；侧栏骨架仍被 app 引用；内含 ExtensionHost/Browser、Git PR、Agent 状态等已删功能遗留（后续精简）；⚠️ 仍引用已删的 `CmuxSwiftRender`（改名 `CmdrSwiftRender` 也不存在）——现状无法单独编译 |
| `CmdrExtensionKit` | Plugin 宿主接口：manifest / 校验 / 侧栏 ExtensionKit XPC 合约 / `CmdrBuiltinPlugins` 加载入口 | app Sources 2、Examples | **保留（插件宿主接口），精简待定** | 21 源文件 / 2,036 行；`CmdrPluginHost` 启动接缝在此；侧栏 ExtensionKit 部分与已删 sidebar 功能有重叠，是否保留 XPC 侧栏协议由用户定 |
| `CmdrSidebarProviderKit` | 进程内侧栏 provider 协议（descriptor / render / snapshot） | app Sources 4、Examples、测试 2 | **保留（插件接口），精简待定** | 28 源文件 / 709 行、0 测试；纯接口模型，体量小；如放弃进程内侧栏接口可整体删除 |
| `CmdrSettingsUI` | 设置窗口 SwiftUI 视图与模型 | app Sources 14、测试 5 | **保留（核心必需），含遗留待清** | 172 源文件 / 28,724 行；设置界面必需；内含 Account / CloudMachines / Iroh / Mobile / 通知等已删功能区段（待后续精简）；⚠️ `Package.swift` 引用已删的 `CMUXMobileCore` |
| `CmdrControlSocket` | 控制 socket 协议 / 服务器 / CLI 客户端 wire 类型 | app Sources 39、CLI 5、测试 8 | **保留（核心必需）** | 347 源文件 / 51,727 行；CLI 与 app 通信必需；含部分旧 cloud/control-plane 协议类型（待精简） |
| `CmdrCore` | 跨端模型（DeviceWorkspaceLayout、Remote/SSH 模型、BrowserProxy 凭证、WorkspaceGroup 等） | app Sources 16、`CmdrSettings` 1、`CmdrSurfaceCatalogModel` 1 | **待定（大部分为已删功能遗留）** | 37 源文件 / 5,598 行；`Package.swift` 引用已删的 `CmuxAgentDeliveryCore`（现不可编译）；文件内容几乎全是 Cloud/Remote/SSH/BrowserProxy/WorkspaceGroup 残余——若删需先拆出 app 仍引用的少量类型 |
| `CmdrSurfaceCatalogModel` | 跨端 surface 目录 / 云 VM 投影 / 设备可见性模型 | app Sources 9、CLI 1、测试 4 | **待定（疑似整体可删）** | 32 源文件 / 7,039 行；文件多为 `Cloud*` / `SurfaceDevice*` / `CmuxTuiSnapshotParser`；`Package.swift` 引用已删的 `CMUXDebugLog` + `CMUXMobileCore`；需逐符号确认 app 引用 |
| `CMDRProjectModel` | Xcode 工程文件（pbxproj / scheme / xcconfig）解析模型 + `CMDRProjectDump` | app Sources 6（`Panels/Project*` 6 个文件） | **待定（非核心；随 Project 面板一起定）** | 23 源文件 / 2,400 行；仅被「项目查看面板」使用；若 Project 面板（项目文件 / target / 构建配置 / scheme 浏览）不属内核终端功能，可与 `Sources/Panels/Project*.swift` 一并删除 |
| `CmdrTestSupport` | UI 测试截图捕获 sink | app Sources 8、`CmdrWorkspaces` 2 | **保留（核心必需）** | 2 源文件 / 241 行；被 app 内 8 个文件实际引用（测试捕获接缝），不能当纯测试工具删 |

补充：`Packages/Shared/` 3 个包（`CmdrGhosttyKit` / `CmdrTerminalPrediction` / `CmdrTerminalSizing`）均被 `CmdrTerminal` 等核心包引用，保留。**当前 `Package.swift` 有 11 处指向已删包的 path 依赖**（`CMUXDebugLog`、`CMUXMobileCore`、`CMUXAgentLaunch`、`CmuxAgentDeliveryCore`、`CmuxSwiftRender`），涉及 `CmdrTerminal` / `CmdrTerminalCore` / `CmdrWorkspaces` / `CmdrCore` / `CmdrSurfaceCatalogModel` / `CmdrSettingsUI` / `CmdrSidebar`——这是比「删目录」更优先的编译阻塞项。

## 二、外围目录 / 文件逐项判定

| 路径 | 现状（文件数 / 内容） | 判定 | 理由 |
| --- | --- | --- | --- |
| `Examples/` | 33 文件：`CmdrExtensionSidebarExamples`（agent/侧栏示例）+ `SampleSidebarExtensionApp`（Xcode 示例 app） | **可删** | 已删 sidebar/extension 功能的示例工程；仅 pbxproj / xcworkspace / `docs/plugins.md` / 少数脚本提及 |
| `Native/CommandPaletteNucleoFFI/` | 4 文件 Rust 工程 | **可删** | 命令面板已不在核心；pbxproj 的构建 phase 指向的 `scripts/build-command-palette-nucleo-ffi.sh` 已不存在（悬空） |
| `Native/DiffSidecar/` | 14 文件 Rust diff 侧车 | **可删** | diff 功能已删；pbxproj phase 指向的 `scripts/build-diff-sidecar.sh` 已不存在（悬空） |
| `config/IrohRelayPolicyProduction.xcconfig` + `config/iroh/` | 2 文件（iroh 中继公钥 / 目录） | **可删** | iroh / cloud 网络残留；`scripts/reload.sh` 与 `detect_ci_change_areas.py` 各 1 处引用需同步清掉 |
| `schemas/control-plane/` | 19 文件（cloud 控制面协议 schema + fixtures） | **可删** | 仅 `scripts/check-control-plane-types.sh` / `gen-control-plane-types.sh` 引用；控制面功能已不在核心；`schemas/config/`（2 文件）保留（schema 生成器与门禁在用） |
| `schemas/terminal-sizing/` | 1 文件 fixtures | **保留** | 终端分栏尺寸测试用 |
| `skills/README.md` | 1 文件（引用的 `cmdr-testing` 等 SKILL.md 与 `docs/contributor-verification.md` 都不存在） | **可删** | 已失效的 skill 索引文档；`skills/` 下无其它文件 |
| `workers/cmdr-paste-text/main.m` | 1 文件（纯文本粘贴辅助进程） | **保留（核心必需）** | Xcode 构建 phase 编译成 `bin/cmdr-paste-text-worker`，被 `Sources/TerminalPastePreparationWorkerClient.swift` 及测试实际使用（核心粘贴功能） |
| `CLI/` | 54 Swift 文件 | **保留** | 命令行入口（socket / config / restore / paste / split-move / theme 等）；属于内核边界 |
| `cmdrCLITests/` | 13 文件 | **保留** | CLI 测试 |
| `cmdrCLITestSupport/` | 7 文件 | **保留** | CLI 测试支撑 |
| `cmdrTests/` | 390 文件 | **保留** | app 测试（含历史失败，T13 在跟踪） |
| `Sources/` | 835 Swift + 2 C 文件；子目录 `App`(58) / `Panels`(25) / `Settings`(3) / `Sidebar`(89) / `Windowing`(3) | **保留（含遗留待清）** | 终端 / 窗口 / 设置 / 命令主体；`Panels/Project*` 6 文件随 ProjectModel 待定；`Sidebar` 与扩展 sidebar 残留后续精简 |
| `glaeda.apple.json` | CI 编译准入配置 | **保留** | 指向 `scripts/ci/compile-app-host-test-product.sh` 与 `cmdr.xcodeproj`；CLI 引导会提及 |
| `TODO-archive.md` | 历史待办归档 | **保留** | 文档历史；非代码 |
| `config/`（除 iroh 外） | 无其它文件 | **保留** | 删 iroh 后目录可整体去掉 |
| `vendor/` | `bonsplit`（子模块/包，核心 pane 依赖）、`WireGuardKit`（32 文件）、`stack-auth-swift-sdk-prerelease`（45 文件） | **bonplit 保留；其余可删** | `vendor/bonsplit` 被 `CmdrPanes` / `CmdrTerminal` / `CmdrWorkspaces` 引用；`WireGuardKit` 仅被已删 cloud tunnel 脚本引用，`stack-auth-*` 仅被已删团队/认证脚本 `setup-team-dev.sh` 引用 → 两者可删（须同步清 `THIRD_PARTY_LICENSES` 中对应条目由用户定，本次删代码不动许可文本） |
| `scripts/` | ~130 脚本 | **保留（大量历史悬空）** | 构建 / 签名 / 发版 / 门禁脚本必需；另有指向已删功能/文件的脚本（lint-remote-tmux、blacksmith、iroh 相关、control-plane 类型检查等）待后续逐步清 |
| `docs/` | `plugins.md`（+ 本审计文档） | **保留** | Plugin 文档与审计记录 |
| `Resources/` | 500 文件：`ghostty`(465，上游 shell 集成/terminfo 等)、`bin`(15)、`shell-integration`(10)、`Localizable.xcstrings` 等 | **保留（bin 内 agent wrapper 待定）** | ghostty / shell-integration / localizable 核心必需；`Resources/bin` 中 `cmdr-amp/claude/codex/pi/hermes` wrapper 属第三方 agent 集成，是否保留由用户定（`cmdr-sudo`、`cmdr-tmux-agent.py` 等亦需逐项核对） |
| `Assets.xcassets` | AppIcon 各渠道 + AppIconLight/Dark + AgentIcons（20 个第三方 agent 图标） | **AppIcon 保留；AgentIcons 待定** | 应用图标核心必需；`AgentIcons/`（含各 agent 商标与 ATTRIBUTIONS）为已删 agent 集成遗留，倾向可删（商标许可先核对） |
| `AppIcon.icon/` | 新 LOGO 的 Icon Composer 资产 | **保留** | macOS 26 图标资源 |
| entitlements（6 个 `cmdr*.entitlements`） | 签名权限配置 | **保留** | 构建 / 签名必需（含 Sparkle、keychain、camera 等，逐项清理另议） |
| `cmdr.xcodeproj` / `cmdr.xcworkspace` | Xcode 工程 / 工作区 | **保留，但工作区有失效引用** | `cmdr.xcworkspace` 112 条 FileRef 中 86 条指向已删包 / iOS 工程（`CMUXMobile*`、`CmdrIrohTransport` 等），可清 |
| `Resources/Info.plist` / `cmdr.sdef` | 应用元数据 / AppleScript 字典 | **保留** | 运行必需 |
| `.github/workflows/` | PR Checks（仅 `checks`）等 | **保留** | 门禁；build / unit-tests / attach-release-asset 处于 `disabled_manually`（T14） |

## 三、命名遗留（`cmux` / `Cmux`）

- 全仓 `git ls-files` 扫描（排除 `vendor/`、`LICENSE`、`THIRD_PARTY_LICENSES.md`、`ghostty/`）：**205 个文件**含旧名，其中 **204 个文件只含白名单**（上游 `manaflow-ai/cmux` 仓库名 / URL、issue 与 PR 链接、上游基础设施域名 `cmux.dev`）；**唯一非白名单文件**是 `Sources/CmdrConfig.swift` 里的 `LegacyIdentityMigration` 迁移常量（4 行，迁移旧路径必需，刻意保留）。
- 因此「227 个文件」是包含 `vendor/`（2 文件，第三方 `github.com/soheilhy/cmux` 等）、`LICENSE`（上游 GPL 文本）、`THIRD_PARTY_LICENSES.md` 的粗计；按白名单口径**改名残留为 0**（只剩迁移类型里的旧名字符串）。
- 建议保留不改（按用户口径）：见白名单；迁移常量随迁移窗口结束后可另议删除。

## 四、结论

### 删了不伤核心终端的候选（按收益 / 风险排序）

1. **`Native/DiffSidecar` + `Native/CommandPaletteNucleoFFI` + pbxproj 悬空构建 phase**（18 文件 + 2 个早已找不到脚本的 Rust 构建步骤）— 立即删，零核心影响
2. **`Examples/`**（33 文件）+ pbxproj / xcworkspace / docs 引用 — 删，示例工程
3. **`schemas/control-plane/` + `check/gen-control-plane-types` 脚本**（19 文件）— 删，cloud 控制面协议
4. **`config/iroh/` + `config/IrohRelayPolicyProduction.xcconfig`** + `reload.sh` / `detect_ci_change_areas.py` 引用 — 删，iroh 残留
5. **`skills/README.md`** — 删，失效索引
6. **`vendor/WireGuardKit`、`vendor/stack-auth-swift-sdk-prerelease`**（77 文件）— 可删，已删功能依赖（同步清脚本引用）
7. **`cmdr.xcworkspace` 86 条失效 FileRef** — 清
8. **`CmdrCore` / `CmdrSurfaceCatalogModel` / `CMDRProjectModel`**（含 `Panels/Project*`）— 待用户定后整包删（需先解引用）
9. **`CmdrSettingsUI` / `CmdrSidebar` / `CmdrExtensionKit` / `CmdrSidebarProviderKit` 内部已删功能遗留** — 逐块精简（非整包删）
10. **`Resources/bin` agent wrappers + `Assets.xcassets/AgentIcons`** — 待用户定（商标 / 非核心）

### 看起来多余但其实核心必需（警示清单）

- **`workers/cmdr-paste-text/main.m`**：看似孤立示例，实为 app 构建 phase 编译进 `bin/cmdr-paste-text-worker`、被终端粘贴客户端与测试调用 — **不能删**
- **`CmdrTestSupport`**：名字像测试工具，但被 app 8 个源文件 import（UI 测试捕获接缝）— **不能当测试文件删**
- **`CmdrExtensionKit` / `CmdrSidebarProviderKit`**：虽然「插件实现都迁去 `carboncmdr/cmdr-plugins`」，但宿主合约与加载入口仍被核心启动路径使用 — 删除需先把接口留在内核
- **`vendor/bonsplit`**：第三方子模块，但 pane / split / 工作区布局直接依赖 — 保留
- **`schemas/config/` + `generate-cmdr-config-schema.py`**：门禁校验生成 Swift 与 schema 一致 — 保留
- **`Resources/ghostty`（465 文件）+ `Resources/shell-integration`**：终端渲染 / shell 集成运行必需 — 保留
- **`CmdrControlSocket`**：体量最大（51k 行）且含旧协议，但 CLI / app 通信的主通道 — 保留（只可精简）
