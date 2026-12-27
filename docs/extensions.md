# 功能归属与 Extension 迁移清单

> LightCMUX 的方向：**极简内核 + Plugin / Extension 生态**。内核只留必须能力；**现有功能能下沉到 extension 层就下沉**，不留在内核，也不直接砍掉。
> 本文件是这份清单的单一权威（2026-12-27 起）；状态列随迁移进展更新。

## 一、已有的扩展点（先盘清，再定新 API）

| 扩展点 | 位置 | 能做什么 | 备注 |
| --- | --- | --- | --- |
| Sidebar Extension（ExtensionKit + XPC） | `Packages/macOS/CmuxExtensionKit`（`Manifest` / `Sidebar` / `Validation`）、`CMUXInstalledExtensionSidebarHostView` | 用 SwiftUI 写自定义侧栏、读快照、发 action | 已有 manifest、版本、校验、XPC 隔离；目前只覆盖「侧栏」 |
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
| 设置 / 快捷键 / 命令面板 / CLI | `Sources/Settings`、`CommandPalette`、`CLI` | **内核** | 插件可注册命令与设置项（新 API） | 保留 + 扩展 |
| 自动更新（Sparkle） | `Sources/Update`、appcast | **内核** | 不动 | 保留 |
| Agent 集成接缝（hooks / 自动恢复 / 通知） | `AgentHook*`、`AgentResume*`、`AgentInbox` | **内核接缝**；UI（Inbox / 状态卡片）→ **Extension** | 接缝留在内核，展示挪插件 | 待迁移 |
| 工具栏：**Files**（文件树） | `FileExplorer*` | **Extension**（候选） | 走 ExtensionKit 侧栏/面板；成本中等 | 待裁决 |
| 工具栏：**Find**（搜索） | `Sources/Find` | **Extension**（候选） | 同上 | 待裁决 |
| 工具栏：**Vault**（会话索引） | `SessionIndex*` | **Extension 或砍** | 先评估是否还在用 | 待裁决 |
| 工具栏：**Feed** | `Sources/Feed`、`sidebar.beta.feed` | **砍 / Extension** | 上游 beta 功能 | 待裁决 |
| 工具栏：**Dock** | `DockPanelView`、`DockConfig*` | **Extension 宿主**（保留形态） | 把 Dock 面板变成插件面板的容器 | 保留 + 扩展 |
| 工具栏：**Cloud / Machines** | `Sources/Cloud`、`Cloud*` | **砍**（#167 已在做） | 整块移除 | 进行中 |
| 自定义侧栏（两套：ExtensionKit / customSidebars） | 见上表 | **Extension（收敛成一套）** | 定一个官方 API，另一套迁过去 | 待设计 |
| 内置浏览器面板 | `Browser*`、`BrowserWindowPortal` | **砍或 Extension** | 大件，依赖 portal | 待裁决 |
| 本地 / 远程 tmux 镜像 | `local-tmux`、`remoteTmux`、`RemoteTui` | **Extension 或内核最小** | 现有 CLI/动作入口，可拆成插件 | 待裁决 |
| Markdown 预览 / 文件预览 / 编辑器 | `MarkdownViewer`、`FilePreview*` | **Extension** | 走面板扩展 | 待迁移 |
| 通知（系统通知 / 未读徽标 / 跳转） | `Notification*`、`terminal-notifications` | **内核最小事件 + Extension 呈现** | 事件留内核 | 待迁移 |
| 主题 / 外观 / 字体 | `Theme*`、`Appearance*`、`Settings` | **内核**（基础外观） | 主题包可变为 Extension | 保留 |
| Canvas / Window Hints / Debug / Diagnostics | `Sources/Canvas`、`WindowHints`、`Debug`、`Diagnostics` | **Extension / 砍** | 使用频率低 | 待裁决 |
| Cloud VM / SSH 云机 / Teams / Auth / iOS 配对 | `Sources/Auth`、`Cloud`、`Mobile*` | **砍** | 上游商业化功能 | 建议砍 |

## 三、待定的接口问题（设计阶段解决）

1. **一套扩展 API 还是两套并存**：ExtensionKit（XPC 隔离、manifest、校验）与 customSidebars（json / SwiftUI）收敛成一个；旧格式做兼容转换。
2. **扩展能拿到哪些内核能力**：命令注册、侧栏/面板槽位、事件订阅（agent hook / 会话事件）、设置项、剪贴板 / 通知 / 打开 URL 的权限边界。
3. **权限与沙箱**：in-process（可信、能碰 SwiftUI 状态）vs remote worker（隔离、可能崩）两级，manifest 声明所需权限。
4. **插件生命周期**：安装 / 启用禁用 / 版本校验 / 卸载；插件目录位置与热重载。
5. **插件能改什么、不能改什么**：内核保留终端渲染、pane/split、会话恢复、权限模型；插件不得直接写内核状态（只能过 API）。

## 四、迁移顺序（建议）

1. 先把上游商业化块砍完（Cloud / Auth / Teams / iOS）——减代码量，降低后面迁移面。
2. 定扩展 API v1（侧栏 + 面板 + 命令 + 事件四件事即可起步），同时把 customSidebars 与 ExtensionKit 收敛。
3. 按上面表格把「待迁移」逐块搬；每块一个 PR，搬完删旧代码、不留双份。
4. 最后收敛工具栏模式列表与设置页。
