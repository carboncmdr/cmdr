<h1 align="center">
  <img src="./Assets.xcassets/AppIconDark.imageset/AppIconDark.png" alt="Cmdr" width="120" />
  <br />
  Cmdr
</h1>

<p align="center">一个与 AI Agent 无关的终端产品。核心是 libghostty 终端，在其上通过 Plugin 提供可视化工具与文本编辑工具等给人类用的工具。</p>

<p align="center">
  <a href="https://github.com/carboncmdr/cmdr/releases/latest"><img src="https://img.shields.io/github/v/release/carboncmdr/cmdr?label=%E6%9C%80%E6%96%B0%E7%89%88" alt="最新版" /></a>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/%E8%AE%B8%E5%8F%AF-GPL--3.0--or--later-4c71f2" alt="许可证" /></a>
  <img src="https://img.shields.io/badge/%E5%B9%B3%E5%8F%B0-macOS%2014%2B-000000?logo=apple" alt="平台" />
  <a href="https://github.com/carboncmdr/cmdr/actions/workflows/build.yml"><img src="https://img.shields.io/github/actions/workflow/status/carboncmdr/cmdr/build.yml?label=%E6%9E%84%E5%BB%BA" alt="构建" /></a>
</p>

<p align="center">
  <a href="README.md">English</a> | 简体中文
</p>

---

## 这是什么

**Cmdr 是一个与 AI Agent 无关的终端产品**：AI Agent 可以在任意终端里运行，本产品只是众多终端产品之一。

它从上游 [manaflow-ai/cmux](https://github.com/manaflow-ai/cmux) 的发布基线 **v0.65.2.2** 起步，做了大量精简与改造（补丁清单见 [PATCHES.md](PATCHES.md)）。

## 为什么不再叫 cmdr：

cmdr 是 **coding-agent multiplexer** 的缩写；而本产品本身与 coding-agent 没有直接关系。虽然目的是方便用 TUI 指挥 agent 干活，但本质上与 agent 本身无关——它只是一个终端，AI Agent 可以在任意终端里运行。

## 核心与插件化

核心是 **libghostty 终端**。不直接用 Ghostty，是因为它没有集成可视化工具（如文本编辑器），用起来不方便。

内核只保留终端必需的部分：libghostty 终端渲染、输入、键位与主题；窗口 / 标签 / 会话骨架；设置与命令行入口；以及 **Plugin** 接口层。

其余可视化工具与文本编辑工具等**给人类用**的工具，一律通过 **Plugin** 提供。术语统一叫 **Plugin**（不再用 extension）。

口号：**Everything is Plugin / 一切皆插件**。

## 承诺

产品本身**不会在用户不知情的情况下对用户的 agent-workflow 或 project 做出任何改变**。

## 安装

推荐用安装脚本，一条命令完成「下载 → 校验 → 安装 → 去隔离 → 启动」（不需要 clone 本仓库）：

```bash
curl -fsSL https://raw.githubusercontent.com/carboncmdr/cmdr/main/scripts/install-release.sh -o /tmp/cmdr-install.sh
bash /tmp/cmdr-install.sh
```

脚本默认装最新版到 `/Applications/Cmdr.app`，覆盖旧版本前会先问你；常用参数：`--tag v0.65.2.2-r49` 指定版本、`--dest <目录>` 换安装目录、`--no-launch` 装完不启动、`--yes` 跳过确认（非交互环境必须加）、`--skip-checksum` 应急跳过校验。旧名称的 `/Applications/Cmdr.app`、`/Applications/LightCMDR.app` 不会自动删除，检测到时会提示你手动清理。

### 手工安装（兜底）

从 [最新 Release](https://github.com/carboncmdr/cmdr/releases/latest) 下载 zip：

```bash
unzip cmdr-<版本>-macos-arm64.zip -d /tmp/Cmdr-install
xattr -dr com.apple.quarantine "/tmp/Cmdr-install/Cmdr.app"
cp -R "/tmp/Cmdr-install/Cmdr.app" /Applications/
```

这份构建默认是 ad-hoc 签名、没有公证。把 `CMDR_DEV_SIGN_IDENTITY` 指向本机的代码签名证书，重建就不再打断屏幕录制等 TCC 授权，做法见 `DEVELOPMENT.md` 的「代码签名身份与 TCC 授权」一节。**用浏览器下载的 zip 及其解压副本会带 `com.apple.quarantine` 隔离属性**，双击时会被 Gatekeeper 拦下（弹窗「Apple could not verify "Cmdr" ...」），所以手工安装**必须**先 `xattr -dr com.apple.quarantine` 去掉它，否则系统会报「已损坏」或「无法验证开发者」。上面的脚本用 `curl` 下载（curl 不写这个属性），安装后还会再补一次 `xattr -dr`，所以不会有这个坑。

## 构建

优先走 CI：跑 `build-macos` workflow（`workflow_dispatch`，`arch` 默认 `arm64`），或推送形如 `v*-r[0-9]*` 的 tag。本机构建需要 Xcode 26 + Zig 0.16.0 + Rust，出口带宽小的时候光下载就要几小时，详见 [DEVELOPMENT.md](DEVELOPMENT.md)。

## 文档

| 文件 | 内容 |
| --- | --- |
| [DEVELOPMENT.md](DEVELOPMENT.md) | 构建、安装、版本、开发流程、PR 门禁 |
| [PATCHES.md](PATCHES.md) | 相对上游的每一个补丁，含根因分析 |
| [docs/plugins.md](docs/plugins.md) | Plugin 接口、面板注册表、生命周期与宿主能力 |
| [LATENCY.md](LATENCY.md) | 上游未解决的输入延迟问题在本仓库基线的逐条核实与处置（附源码证据） |
| [SYNC.md](SYNC.md) | 怎么跟上上游的新 release tag |
| [CHANGELOG.md](CHANGELOG.md) | 变更记录 |
| [TODO.md](TODO.md) | 待办 |

## 致谢与许可

cmdr 由 [Manaflow](https://github.com/manaflow-ai/cmux) 开发，终端内核是 [Ghostty](https://github.com/ghostty-org/ghostty) 的分叉。上游版权归其作者所有；本仓库只承载 [PATCHES.md](PATCHES.md) 里列出的补丁和一条压平的历史。许可条款见 [LICENSE](LICENSE) 与 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)（GPL-3.0-or-later，另含第三方声明）。
