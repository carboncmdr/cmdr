<h1 align="center">
  <img src="./Assets.xcassets/AppIconDark.imageset/AppIconDark.png" alt="Cmux" width="120" />
  <br />
  Cmux
</h1>

<p align="center">别名 <strong>LightCMUX</strong>（Light = 轻量化方向，CMUX = 上游血统）。</p>

<p align="center">
  <a href="https://github.com/carboncmdr/cmux/releases/latest"><img src="https://img.shields.io/github/v/release/carboncmdr/cmux?label=%E6%9C%80%E6%96%B0%E7%89%88" alt="最新版" /></a>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/%E8%AE%B8%E5%8F%AF-GPL--3.0--or--later-4c71f2" alt="许可证" /></a>
  <img src="https://img.shields.io/badge/%E5%B9%B3%E5%8F%B0-macOS%2014%2B-000000?logo=apple" alt="平台" />
  <a href="https://github.com/carboncmdr/cmux/actions/workflows/build.yml"><img src="https://img.shields.io/github/actions/workflow/status/carboncmdr/cmux/build.yml?label=%E6%9E%84%E5%BB%BA" alt="构建" /></a>
</p>

<p align="center">
  <a href="README.md">English</a> | 简体中文
</p>

---

## 这是什么

Cmux 是上游 [manaflow-ai/cmux](https://github.com/manaflow-ai/cmux) 的 fork 修改版：基线固定在上游 release tag **v0.65.2.2**，上面叠加少量自有补丁（清单见 [PATCHES.md](PATCHES.md)）。**主要自用，也公开分享**；不做商业化。Logo 沿用上游的暗色主题图标。

## 为什么额外取一个 LightCMUX 的别名：

与上游的差异就两点：

- **Light（轻量化）**：砍掉上游的大部分功能，只留少数必需能力。
- **Everything is Plugin（一切皆插件）**：极简核心只保留基于 libghostty 的终端，以及少数不适合做成插件的简单功能——pane / split、tabs（工作区容器）、会话恢复、agent 集成接缝、设置与命令行入口、插件宿主与其 API；其余功能全部通过接口以 **Plugin** 实现。

口号：**Everything is Plugin / 一切皆插件**。「Light」代表轻量化方向，「CMUX」保留上游血统，所以 Cmux 与 LightCMUX 指的是同一个项目。

## 仓库结构

只保留 macOS app 需要的东西：

| 路径 | 作用 |
| --- | --- |
| `Sources/` | app 源码（AppKit / SwiftUI 各 target） |
| `Packages/macOS/`、`Packages/Shared/` | app 链接的本地 Swift 包 |
| `Packages/iOS/CmuxMobile*` | Xcode 工程真正依赖的那 6 个 iPhone 包 |
| `Resources/` | 随包资源（webview、本地化、terminfo 等） |
| `CLI/` | `cmux` 命令行 target |
| `docs/` | 项目文档（含插件路线图 [docs/plugins.md](docs/plugins.md)） |
| `TunnelExtension/`、`Native/`、`vendor/` | 系统扩展、Rust FFI 辅助、第三方依赖 |
| `cmuxTests/`、`cmuxCLITests/`、`cmuxUITests/`、`cmuxCLITestSupport/` | 测试 target |
| `scripts/`、`config/`、`schemas/`、`skills/` | 构建脚本、配置骨架、随包 agent 技能 |
| `ghostty/` | git 子模块：终端内核 |

刻意删掉的：`web/`（官网）、`ios/`（iOS app）、`cmux-tui/`、`webviews/`、`daemon/`、`coderouter/`、`agent-chat/`、`services/`、`workers/`（只留一个辅助程序）、24 个语种的翻译 README，以及上游继承来的 145 个 workflow。剩下的部分全部是 GPL-3.0-or-later —— 采用 BUSL 许可的服务端代码已经随 `web/` 等目录一起删掉了。

## 安装

推荐用安装脚本，一条命令完成「下载 → 校验 → 安装 → 去隔离 → 启动」（不需要 clone 本仓库）：

```bash
curl -fsSL https://raw.githubusercontent.com/carboncmdr/cmux/main/scripts/install-release.sh -o /tmp/cmux-install.sh
bash /tmp/cmux-install.sh
```

脚本默认装最新版到 `/Applications/Cmux.app`，覆盖旧版本前会先问你；常用参数：`--tag v0.65.2.2-r44` 指定版本、`--dest <目录>` 换安装目录、`--no-launch` 装完不启动、`--yes` 跳过确认（非交互环境必须加）、`--skip-checksum` 应急跳过校验。旧名称的 `/Applications/LightCMUX.app` 不会自动删除，检测到时会提示你手动清理。

### 手工安装（兜底）

从 [最新 Release](https://github.com/carboncmdr/cmux/releases/latest) 下载 zip：

```bash
unzip cmux-<版本>-macos-arm64.zip -d /tmp/Cmux-install
xattr -dr com.apple.quarantine "/tmp/Cmux-install/Cmux.app"
cp -R "/tmp/Cmux-install/Cmux.app" /Applications/
```

这份构建默认是 ad-hoc 签名、没有公证（两种签名方式都没有公证）。把 `CMUX_DEV_SIGN_IDENTITY` 指向本机的代码签名证书，重建就不再打断屏幕录制等 TCC 授权，做法见 `DEVELOPMENT.md` 第十节。**用浏览器下载的 zip 及其解压副本会带 `com.apple.quarantine` 隔离属性**，双击时会被 Gatekeeper 拦下（弹窗「Apple could not verify "Cmux" ...」），所以手工安装**必须**先 `xattr -dr com.apple.quarantine` 去掉它，否则系统会报「已损坏」或「无法验证开发者」。上面的脚本用 `curl` 下载（curl 不写这个属性），安装后还会再补一次 `xattr -dr`，所以不会有这个坑。

## 构建

优先走 CI：跑 `build-macos` workflow（`workflow_dispatch`，`arch` 默认 `arm64`），或推送形如 `v*-r[0-9]*` 的 tag。本机构建需要 Xcode 26 + Zig 0.16.0 + Rust，出口带宽小的时候光下载就要几小时，详见 [DEVELOPMENT.md](DEVELOPMENT.md)。

## 文档

| 文件 | 内容 |
| --- | --- |
| [DEVELOPMENT.md](DEVELOPMENT.md) | 构建、安装、版本、开发流程、PR 门禁 |
| [PATCHES.md](PATCHES.md) | 相对上游的每一个补丁，含根因分析 |
| [docs/plugins.md](docs/plugins.md) | Plugin 路线图：什么留在内核、什么下沉成插件 |
| [LATENCY.md](LATENCY.md) | 上游未解决的输入延迟问题在本仓库基线的逐条核实与处置（附源码证据） |
| [SYNC.md](SYNC.md) | 怎么跟上上游的新 release tag |
| [CHANGELOG.md](CHANGELOG.md) | 变更记录 |
| [TODO.md](TODO.md) | 待办 |

## 致谢与许可

cmux 由 [Manaflow](https://github.com/manaflow-ai/cmux) 开发，终端内核是 [Ghostty](https://github.com/ghostty-org/ghostty) 的分叉。上游版权归其作者所有；本仓库只承载 [PATCHES.md](PATCHES.md) 里列出的补丁和一条压平的历史。许可条款见 [LICENSE](LICENSE) 与 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)（GPL-3.0-or-later，另含第三方声明）。
