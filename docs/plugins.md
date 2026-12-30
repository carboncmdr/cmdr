# Plugin 体系（当前实现）

> Cmdr 的方向是**极简内核 + Plugin 生态（Everything is Plugin）**。内核只留终端、窗口 / 标签 / 会话骨架、设置与命令行入口，以及 Plugin 宿主与 API；其余能力一律走 Plugin。
> 术语统一用 **Plugin**；底层用 Apple ExtensionKit 实现的部分，包名 `CmuxExtensionKit` 等属内部标识，沿用不改。
> 本文件以仓库里的实际代码为准（2026-12-30 按瘦身后的现状重写）。

## 一、内核边界

内核只保留：

- 基于 libghostty 的终端渲染、输入、键位与主题；
- pane / split、tabs（= 工作区容器）、会话恢复；
- 设置、快捷键、命令行入口与 Unix socket；
- Plugin 宿主：接口定义、manifest 校验、权限授权、加载 / 启停 / 卸载。

侧栏、面板、命令、主题、自动化、状态采集等都不进内核。Plugin 只通过下述 API 读写内核状态，不直接持有内核对象。

## 二、两类侧栏 Plugin 接口

### 1. ExtensionKit 侧栏插件（进程外，XPC）

包：`Packages/macOS/CmuxExtensionKit`

- 协议：`CmuxSidebarExtension`（`Sources/CmuxExtensionKit/Sidebar/CMUXSidebarExtension.swift`）
  - `static var manifest: CmuxExtensionManifest`
  - `var body: Body`（SwiftUI，由宿主嵌进侧栏场景）
  - `func update(context: CmuxSidebarContext)`（宿主推送新快照）
  - `func connectionStatusDidChange(_:)`（连接状态）
- manifest：`CmuxExtensionManifest`（`Manifest/CMUXExtensionManifest.swift`）
  - `id`、`displayName`、`minimumAPIVersion`（当前 `sidebarV2` = 2.0）
  - `readScopes` / `actionScopes`：声明需要的读数据与可执行动作
- 读 scope：`CmuxExtensionScope`（`Manifest/CMUXExtensionScope.swift`）
  `workspaceList`、`workspaceMetadata`、`surfaceMetadata`、`workspacePaths`、`notifications`、`networkPorts`、`pullRequests`
- 动作 scope：`CmuxExtensionActionScope`
  `createWorkspace`、`selectWorkspace`、`closeWorkspace`、`createSurface`、`selectSurface`、`closeSurface`、`splitSurface`、`zoomSurface`、`navigateWorkspace`、`navigateSurface`、`openURL`、`createWorkspaceWithPath`
- 校验与传输：`Validation/CMUXExtensionValidator.swift`、`Sidebar/CMUXSidebarXPC.swift`、`Sidebar/CMUXSidebarExtensionConnection.swift`；API 版本不匹配、manifest 非法直接拒绝。
- ExtensionKit 扩展点：`Sidebar/CMUXSidebarExtensionPoint.swift`
  基础 id `com.cmuxterm.app.cmux.sidebar`；构建期可用 `CMUX_SIDEBAR_EXTENSION_POINT_ID`（`scripts/write-sidebar-extension-point.sh` 写入）按 tag 隔离，运行时读 `Info.plist` 的 `CMUXSidebarExtensionPointIdentifier`。

宿主实现：`Sources/CMUXInstalledExtensionSidebarHostView.swift`

- 通过 `AppExtensionIdentity` 发现已安装扩展，维护启用列表与当前选择；
- 授权按 bundle id 记在 `UserDefaults`（`cmuxExtensionSidebar.grants.v1`），默认读 / 动作 scope 都为空，必须先经用户批准；manifest id 或 API 版本变化会重新走授权；
- 快照缓存、未读合并、XPC 连接状态、禁用 / 未批准扩展计数都在这里；
- 动作派发走 `Sources/CmuxSidebarActionDispatch.swift`。

### 2. 进程内侧栏 provider

包：`Packages/macOS/CmuxSidebarProviderKit`

- `CmuxSidebarProvider`（`CmuxSidebarProvider.swift`）：`descriptor` + `render(snapshot:)`；
- `CmuxSidebarProviderDescriptor`：稳定 id、标题 / 副标题、SF Symbol、是否宿主提供；
- `CmuxSidebarProviderSnapshot`：选中工作区、工作区列表、窗口 id、单调序号；
- `CmuxContextualSidebarProvider`：需要 `render(snapshot:context:)` 的场景（时间等渲染上下文）。

默认工作区侧栏（`cmux.sidebar.default`）与 `Examples/CmuxExtensionSidebarExamples` 的示例 provider 都走这套协议。选择状态在 `Sources/CmuxExtensionSidebarSelection.swift`。

### 3. Custom Sidebar（用户 / agent 编写的侧栏）

- 文件放在 `~/.config/cmux/sidebars/<name>.json|swift|js`（同名优先 `js > swift > json`）；
- CLI：`cmux sidebar templates|try|new|validate|reload|select|open`（`CLI/cmux.swift` 的 `runSidebarCommand`）；
- 渲染方式由 `customSidebars.renderer` 决定：in-process 或 remote worker 隔离（`Sources/ContentView.swift`、`Sources/RightSidebarRemoteCommand.swift`）；
- 受 beta 开关与 MDM 策略 `DisableCustomSidebars` 控制；未启用时不枚举文件。

## 三、面板接口

实现：`Packages/macOS/CmuxSidebar/Sources/CmuxSidebar/Panels/ToolSidebarPanelRegistry.swift`

- `ToolSidebarPanelDescriptor` 是**纯数据**的面板描述：`id`、`titleKey` / `defaultTitle`、`symbolName`、`minimumWidth` / `maximumWidth`、`canOpenAsPane`、`origin`；
- `origin` 分 `builtIn` / `firstParty` / `external`，只记录来源，具体权限在宿主决定；
- `ToolSidebarPanelRegistry` 保序注册：空 id、重复 id 被拒并记入 `duplicateIDs`；`register` / `unregister` 通过引用盒实现，复制出的 registry 共享同一份面板列表；
- 这套 registry 让「内核自带 tab」与「扩展提供的 tab」用同一种描述，后续面板内容由 Plugin 宿主填入。

## 四、加载与生命周期

1. **发现**：ExtensionKit 侧栏由系统扩展机制发现（随 app 打包或用户安装）；custom sidebar 由 `~/.config/cmux/sidebars` 目录枚举；进程内 provider 由宿主注册。
2. **授权**：ExtensionKit manifest 声明的 scope 先与用户已授予的 scope 求交集；未批准的读 / 动作不生效，宿主显示授权提示；用户可在扩展详情里撤销敏感权限。
3. **选择**：当前侧栏 provider 记在 `UserDefaults`（`cmuxExtensionSidebarProviderId` 等键），切换不重启 app。
4. **更新**：宿主生成新快照后按 `sequence` 去重再推给插件；插件通过 `CmuxSidebarHost.refresh()` 主动要最新快照。
5. **失效**：manifest 非法、API 版本过高、连接错误会禁用该插件并显示原因；选择被删除的插件时回退默认侧栏。
6. **卸载 / 停用**：停用只从启用列表移除；卸载由系统扩展机制完成；custom sidebar 删除文件后 `cmux sidebar reload` 生效。

## 五、宿主最小能力

Plugin 需要的宿主能力分两层记录，避免把「设计目标」误当成「已经实现」：

| 能力 | 现状 | 对应实现 |
| --- | --- | --- |
| 工作区列表 / 元数据 / surface 元数据 | ✅ 快照读 | `CMUXSidebarSnapshot`、`CmuxSidebarProviderSnapshot` |
| 当前 cwd / 工作区路径 | ✅ 只给路径（`workspacePaths`、`rootPath` / `projectRootPath` / `panelDirectories`） | `CmuxExtensionScope.workspacePaths`、`CmuxSidebarProviderWorkspace` |
| 工作区文件读写 | ❌ 尚无独立 API；插件只能自行访问文件系统（仍受沙箱 / 系统权限约束） | 待补 |
| 事件总线 | ❌ 尚无订阅 API；目前只有快照刷新与有限的 action 往返 | 待补 |
| 主题色 | ❌ 尚无主题色 API | 待补 |
| 动作（建 / 选 / 关工作区与 surface、split、zoom、openURL） | ✅ 受 manifest action scope + 用户授权约束 | `CmuxSidebarHost`、`CmuxExtensionActionScope` |

「工作区文件读写 / 当前 cwd / 事件总线 / 主题色」是宿主最小能力的目标边界：新增时只需扩这四项与既有 scope，不把内核视图对象暴露给插件。

## 六、开发与示例

- ExtensionKit 示例：`Examples/CmuxExtensionSidebarExamples`（`Package.swift` + 扩展 target）；
- 进程内 provider 示例：`Examples/StubAgentSidebarExtension`、`Examples/CustomSidebars/*.swift`；
- 构建期扩展点隔离：`scripts/write-sidebar-extension-point.sh`；
- 相关单测：`Packages/macOS/CmuxExtensionKit/Tests`、`Packages/macOS/CmuxSidebar/Tests/CmuxSidebarTests/ToolSidebarPanelRegistryTests.swift`。

## 七、瘦身后的边界

2026-12 的三批瘦身已经删除 Cloud / Auth / Mobile / Devices、内置浏览器、Markdown 预览与编辑器、文件预览、Feed、Diff、通知、更新器等上游功能；这些功能原本对应的内置面板与设置项不再属于内核，也不再作为 Plugin 随包提供。后续若要恢复类似能力，按本文件的 Plugin 接口新增，不改内核视图。

## 八、进程内 Plugin 宿主与终端 spawn hook

内核只保留宿主与 hook 接缝，**不随包提供具体 Plugin**：

- 宿主与合约：`Packages/macOS/CmuxFoundation/Sources/CmuxFoundation/Plugin/`
  - `CmuxPluginManifest`：`id`（反向域名，全局唯一）、`displayName`、`version`、`capabilities`（能力标识，用于诊断）；
  - `CmuxPlugin`：生命周期协议（`manifest` / `activate()` / `deactivate()`）；
  - `CmuxPluginHost`：进程内注册表与生命周期宿主（`register` / `unregister` / `registeredPluginIDs` / `wrapTerminalCommand`）；
  - `CmuxTerminalCommandProvider` + `CmuxTerminalSpawnContext`：终端 spawn hook 合约。上下文只给持久化标识与标志（`workspaceId`、`surfaceId`、`isRestore`、`hasExplicitCommand`、`isRemoteTerminal`），不暴露内核对象。
- 调用点：`Packages/macOS/CmuxTerminal/Sources/CmuxTerminal/Surface/TerminalSurface+RuntimeSurfaceCreation.swift` 解析完普通 shell 后询问 `CmuxPluginHost.shared.wrapTerminalCommand(...)`，返回值替换启动命令；显式启动命令（socket / agent resume / 布局命令）与远程终端由 `hasExplicitCommand` / `isRemoteTerminal` 交给插件自行跳过。内核本身不含任何具体插件逻辑。
- 加载入口：`Packages/macOS/CmuxExtensionKit/Sources/CmuxExtensionKit/Plugins/CmuxBuiltinPlugins.swift` 的 `register(into:)` 由 `Sources/cmuxApp.swift` 启动时调用一次（当前树内不打包任何插件，留作稳定接缝）。
- 第一方插件（如 tmux 会话）放在独立仓库 [`carboncmdr/cmdr-plugins`](https://github.com/carboncmdr/cmdr-plugins)，目录 `plugins/<name>/`（含 `manifest.json` 与 Swift 包），不再进本仓库。
