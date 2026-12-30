# 功能归属与 Plugin 迁移清单

> Cmdr 的方向：**极简内核 + Plugin 生态（Everything is Plugin / 一切皆插件）**。内核只留必须能力；**现有功能能下沉到 Plugin 层就下沉**，不留在内核，也不直接砍掉。
> 术语统一用 **Plugin**（指本项目插件体系时不再用 extension）；底层用 Apple ExtensionKit 实现的那部分，包名 `CmuxExtensionKit` 等属内部标识，沿用不改。
> 本文件是这份清单的单一权威（2026-12-27 起，原 `docs/extensions.md`）；状态列随迁移进展更新。

## 一、已有的插件接口（先盘清，再定新 API）

| 插件接口 | 位置 | 能做什么 | 备注 |
| --- | --- | --- | --- |
| Sidebar Plugin（Apple ExtensionKit + XPC） | `Packages/macOS/CmuxExtensionKit`（`Manifest` / `Sidebar` / `Validation`）、`CMUXInstalledExtensionSidebarHostView` | 用 SwiftUI 写自定义侧栏、读快照、发 action | 已有 manifest、版本、校验、XPC 隔离；目前只覆盖「侧栏」 |
| Custom Sidebar（in-process / remote worker） | `cmux.json` `customSidebars`、`sidebar.templates`、`cmux sidebar new/validate/reload/...` | 写 JSON / SwiftUI 自定义侧栏，in-process 或 worker 隔离 | 与上一行是两套并存，需要收敛 |
| Dock 面板 | `DockConfig*`、`DockPanelView`、`DockSplitStore` | 在工具栏里挂自定义面板 | 数据源走 dock 配置 |
| cmux.json `actions` | 自定义动作（新建 workspace / 跑命令等） | 组合已有能力成新命令 | 部分是「插件」雏形 |
| Hooks / Agent 事件 | `AgentHookDeliveryEvent`、`AgentInbox`、CLI `agent message/inbox` | 外围程序响应内核事件 | 可作为插件事件总线的基础 |
| CLI / Unix socket | `CLI/cmux.swift`、`cmux help <group>` | 外部控制窗口 / 面板 / 设置 | 插件与内核的稳定接口候选 |

## 二、功能归属表

| 功能 | 现在在哪 | 建议归属 | 迁移路径 / 成本 | 状态 |
| --- | --- | --- | --- | --- |
| Ghostty 终端渲染、surface、pane / split | `Sources/Panels`、ghostty 子模块 | **内核** | 不动 | 保留 |
| tabs / 工作区容器（一个窗口内多个 tab） | `Sources/Sidebar`、`TabManager` | **内核**（最小、不显示列表——见 #184） | 工作区列表 UI 可延后迁出 | 保留 |
| 会话恢复（布局 / cwd / agent resume） | `SessionPersistence`、`DockSplitStore+SessionRestore` | **内核** | 解锁权限接缝留给插件 | 保留 |
| 设置 / 快捷键 / 命令面板 / CLI | `Sources/Settings`、`CommandPalette`、`CLI` | **内核** | Plugin 可注册命令与设置项（新 API） | 保留 + 扩展 |
| 自动更新（Sparkle） | `Sources/Update`、appcast | **内核** | 不动 | 保留 |
| Agent 集成接缝（hooks / 自动恢复 / 通知） | `AgentHook*`、`AgentResume*`、`AgentInbox` | **内核接缝**；UI（Inbox / 状态卡片）→ **Plugin** | 接缝留在内核，展示挪插件 | 待迁移 |
| 工具栏：**Files**（文件树） | `FileExplorer*` | **Plugin**（候选） | 走 Plugin 侧栏 / 面板接口；成本中等 | 待裁决 |
| 工具栏：**Find**（搜索） | `Sources/Find` | **Plugin**（候选） | 同上 | 待裁决 |
| 工具栏：**Vault**（会话索引） | `SessionIndex*` | **Plugin 或砍** | 先评估是否还在用 | 待裁决 |
| 工具栏：**Feed** | `Sources/Feed`、`sidebar.beta.feed` | **砍 / Plugin** | 上游 beta 功能 | 待裁决 |
| 工具栏：**Dock** | `DockPanelView`、`DockConfig*` | **Plugin 宿主**（保留形态） | 把 Dock 面板变成插件面板的容器 | 保留 + 扩展 |
| 工具栏：**Cloud / Machines** | `Sources/Cloud`、`Cloud*` | **砍**（#167 已在做） | 整块移除 | 进行中 |
| 自定义侧栏（两套：ExtensionKit / customSidebars） | 见上表 | **Plugin（收敛成一套）** | 定一个官方 API，另一套迁过去 | 待设计 |
| 内置浏览器面板 | `Browser*`、`BrowserWindowPortal` | **砍或 Plugin** | 大件，依赖 portal | 待裁决 |
| 本地 / 远程 tmux 镜像 | `local-tmux`、`remoteTmux`、`RemoteTui` | **Plugin 或内核最小** | 现有 CLI/动作入口，可拆成插件 | 待裁决 |
| Markdown 预览 / 文件预览 / 编辑器 | `MarkdownViewer`、`FilePreview*` | **Plugin** | 走面板 Plugin 接口 | 待迁移 |
| 通知（系统通知 / 未读徽标 / 跳转） | `Notification*`、`terminal-notifications` | **内核最小事件 + Plugin 呈现** | 事件留内核 | 待迁移 |
| 主题 / 外观 / 字体 | `Theme*`、`Appearance*`、`Settings` | **内核**（基础外观） | 主题包可变为 Plugin | 保留 |
| Canvas / Window Hints / Debug / Diagnostics | `Sources/Canvas`、`WindowHints`、`Debug`、`Diagnostics` | **Plugin / 砍** | 使用频率低 | 待裁决 |
| Cloud VM / SSH 云机 / Teams / Auth / iOS 配对 | `Sources/Auth`、`Cloud`、`Mobile*` | **砍** | 上游商业化功能 | 建议砍 |

## 三、待定的接口问题（设计阶段解决）

1. **一套 Plugin API 还是两套并存**：`CmuxExtensionKit`（XPC 隔离、manifest、校验）与 customSidebars（json / SwiftUI）收敛成一个；旧格式做兼容转换。
2. **Plugin 能拿到哪些内核能力**：命令注册、侧栏/面板槽位、事件订阅（agent hook / 会话事件）、设置项、剪贴板 / 通知 / 打开 URL 的权限边界。
3. **权限与沙箱**：in-process（可信、能碰 SwiftUI 状态）vs remote worker（隔离、可能崩）两级，manifest 声明所需权限。
4. **插件生命周期**：安装 / 启用禁用 / 版本校验 / 卸载；插件目录位置与热重载。
5. **Plugin 能改什么、不能改什么**：内核保留终端渲染、pane/split、会话恢复、权限模型；Plugin 不得直接写内核状态（只能过 API）。

## 四、迁移顺序（建议）

1. 先把上游商业化块砍完（Cloud / Auth / Teams / iOS）——减代码量，降低后面迁移面。
2. 定 Plugin API v1（侧栏 + 面板 + 命令 + 事件四件事即可起步），同时把 customSidebars 与 `CmuxExtensionKit` 收敛。
3. 按上面表格把「待迁移」逐块搬；每块一个 PR，搬完删旧代码、不留双份。
4. 最后收敛工具栏模式列表与设置页。

## 五、侧栏 / 面板能不能全下沉到 Plugin 层

**结论：左侧栏已经是这个形态；右侧工具栏要让「面板插件接口」追上「侧栏插件接口」才能下沉。**

### 现状对照

| | 侧栏（左） | 工具栏（右：Files/Find/Vault/Dock/Cloud） |
| --- | --- | --- |
| 插件接口 | ✅ `CmuxExtensionKit` 的 `CmuxSidebarExtension`（ExtensionKit + XPC，SwiftUI body、快照推送、action） | ❌ 内核硬编码 `RightSidebarPanelView` + `RightSidebarMode`，每个模式都是内核视图 |
| 可读数据 | `CmuxExtensionScope`：workspaceList、workspaceMetadata、surfaceMetadata、workspacePaths、notifications、networkPorts、pullRequests | 同上，但**没有文件系统、没有搜索索引、没有会话索引** |
| 可执行动作 | `CmuxExtensionActionScope`：建/选/关 workspace 与 surface、split、zoom、openURL | 没有「打开文件预览 / 作为 pane 打开 / 会话恢复 / dock 面板控制」这些 action |
| 槽位与布局 | 内核提供槽位、宽度、resizer | 内核提供槽位、宽度、resizer、backdrop（**这部分应继续留内核**） |

### 要补的东西（面板插件接口 v1）

1. **面板插件接口**：与侧栏插件接口同构的 `CmuxPanelExtension`（manifest + 快照 + action + 宿主容器），挂到工具栏槽位；内核只管槽位 / 宽度 / 分界 / 权限，不管面板内容。
2. **新增 read scope**（按需、声明式）：文件系统子树（files）、搜索查询（find）、会话索引（vault）。
3. **新增 action scope**：openFilePreview、openAsPane、resumeSession、dock 面板操作。
4. **第一方插件随包分发**：Files / Find 这类开箱必需的面板做成**随包的第一方 Plugin**（bundle 内自带、默认启用、可禁用/替换），避免「新装用户没有文件树」。
5. **两套自定义侧栏收敛**：`CmuxExtensionKit`（XPC）与 `customSidebars`（json/SwiftUI、in-process）的并存先收成一套官方 API，旧格式做兼容转换。

### 推荐下沉顺序

1. **Dock**：本来就是配置驱动的面板容器，最容易变成「宿主槽位 + 插件面板」；
2. **Vault / Feed**：纯展示型数据（会话索引 / feed），只读 scope 就能做；
3. **Files / Find**：需要新 read scope + 性能考量（文件监视、索引放插件或 worker），建议做成**第一方 in-process Plugin**（可信、能拿到 SwiftUI 性能优势）；
4. **Cloud**：直接砍（#167）。

### 留内核不动的

- 工具栏槽位本身：显示/隐藏、宽度夹紧、分界线拖动、`SidePanelWidthFit` 自适应收起、`WindowBackdropRole` 材质、标题栏避让；
- 插件宿主（manifest 校验、权限、XPC / in-process 两种运行级、安装 / 启停 / 卸载）；
- 权限模型与事件总线（agent hooks、通知、workspace 变更）。
