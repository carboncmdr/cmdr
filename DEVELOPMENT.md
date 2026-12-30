# 开发与构建说明（Cmdr）

本仓库是 [manaflow-ai/cmux](https://github.com/manaflow-ai/cmux) 的个人自建版（Cmdr）：基线固定在上游 release tag（当前 `v0.65.2.2`），只叠加少量自有补丁。补丁清单见 [PATCHES.md](PATCHES.md)，同步上游的方法见 [SYNC.md](SYNC.md)，Plugin 体系见 [docs/plugins.md](docs/plugins.md)。

## 一、仓库形态

| 项 | 现状 |
| --- | --- |
| 仓库 | `carboncmdr/cmdr`，独立仓库（不是 fork network 成员） |
| git 历史 | 1 个上游基线提交 + 我们的补丁提交（压平历史，减小体积） |
| 构建闭包 | 只保留 macOS app 所需：`Sources/`、`CLI/`、`Packages/`、`Resources/`、`cmdr.xcodeproj`、`scripts/`、`ghostty` 子模块、`vendor/bonsplit` |
| workflow | `build.yml`（Release 构建）、`unit-tests.yml`（手动 Debug 测试）、`pr-checks.yml`（PR 门禁）、`attach-release-asset.yml`（挂 Release 资产） |
| 许可 | GPL-3.0-or-later，第三方声明见 `THIRD_PARTY_LICENSES.md` |

2026-12 的三批瘦身已经删除 Cloud / Auth / Mobile / Devices、内置浏览器、Markdown 预览与编辑器、文件预览、Feed、Diff、通知、更新器等上游功能；仓库只保留终端内核、窗口 / 标签 / 会话骨架、设置与 Plugin 接口层。

## 二、构建

### 1. CI 构建（首选）

workflow：`.github/workflows/build.yml`。

- 触发：手动 `workflow_dispatch`，或推送形如 `v*-r[0-9]*` 的 tag。
- **架构默认只编 `arm64`**：`universal` 是整个 app 编两遍，实测一轮 3.5 小时以上；确需装 Intel 机器时手动选 `x86_64`。
- **版本号注入**：以仓库根 `VERSION` 为准。`CFBundleShortVersionString` 取去掉 `-rN` 的纯数字段；完整版本写进 `CMDRVersion`（About 面板显示）；`CFBundleVersion` 用「UTC 日期 + run 号」保持单调递增。构建末尾会比对写入值与 `VERSION`，不一致直接红。
- runner：`macos-26`；需要 `ghostty` 与 `vendor/bonsplit` 两个子模块。
- 流水线关键点：选 Xcode 26、装 Metal 工具链、装 Zig **0.16.0**、装固定版本 Rust 工具链 → `./scripts/setup.sh` → `./scripts/reloads.sh --derived-data /tmp/cmdr-build` → 跑 `scripts/check-bundle-home-paths.sh` 断言产物不含构建机 home 路径 → 打包 zip。
- 产物：`cmdr-<版本>-macos-<arch>.zip`，解压后是 `Cmdr.app`（包内可执行仍是 `cmdr`），bundle id `com.xhqing.cmdr`。
- `gh` 在本仓库有两个 remote，触发 / 查询时一律带 `-R carboncmdr/cmdr`。

### 2. 本机构建（退路）

CI 走不通时才本机装环境（约 20 GB 磁盘 + 两小时下载）：

```bash
# 前置：Xcode 26（含 Metal 工具链）、Zig 0.16.0、Rust
sudo xcode-select -s /Applications/Xcode.app
xcodebuild -downloadComponent MetalToolchain
# Zig 必须 0.16.0：brew 的 latest 已是 0.17.x，scripts/setup.sh 会报不兼容
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh

cd ~/Developer/cmdr
./scripts/setup.sh
CMDR_DEV_BACKEND_MODE=local ./scripts/reloads.sh --tag xhqing
```

`setup.sh` 会初始化子模块、安装固定版本 Rust 工具链、拉 checksum 固定的预编译 `GhosttyKit.xcframework`（失败才回退到用 Zig 源码构建，可用 `CMDR_GHOSTTYKIT_NO_PREBUILT=1` 强制源码构建）。

`socket 路径不在构建期写死`：产物 `Info.plist` 只带身份键，`CMDR_SOCKET_PATH` / `CMDRD_UNIX_PATH` 由启动环境传入；默认落到 `~/.local/state/cmdr/cmdr.sock`。构建期由 `scripts/check-bundle-home-paths.sh` 拦住任何 `/Users/...` 绝对路径。

## 三、安装与验证

### 1. 安装脚本（推荐）

```bash
# 安装最新版到 /Applications（覆盖旧版本前会先确认）
./scripts/install-release.sh

# 指定版本、装到临时目录、装完不启动
./scripts/install-release.sh --tag v0.65.2.2-r15 --dest /tmp/cmdr-install-test --yes --no-launch
```

不 clone 仓库也能用：脚本自己从 GitHub Release 取资产（下载 → sha256 校验 → `ditto` 原子替换 → 去隔离 → 启动）。默认装到 `/Applications/Cmdr.app`；旧名称 `/Applications/Cmdr.app`、`/Applications/LightCMDR.app` 不会自动删除，只会提示手动清理。如果目标 app 正在运行，脚本拒绝安装，绝不强行替换（没有强制开关）。

### 2. 手工安装（兜底）

```bash
unzip cmdr-<版本>-macos-arm64.zip -d /tmp/Cmdr-install
xattr -dr com.apple.quarantine "/tmp/Cmdr-install/Cmdr.app"
cp -R "/tmp/Cmdr-install/Cmdr.app" /Applications/
open "/Applications/Cmdr.app"
```

- 默认 ad-hoc 签名、没有公证，**必须先去掉隔离属性**，否则系统报「已损坏」或「无法验证开发者」。
- 浏览器下载的 zip 及其解压副本一定带 `com.apple.quarantine`；`curl` 不会带，所以上面的安装脚本不会踩这个坑。
- 本项目用独立 bundle id（`com.xhqing.cmdr`）与独立 Preferences 域，与官方版互不干扰。

### 3. 绝对不要做的事

用户日常就在用已安装的那份 app（`/Applications/Cmdr.app`，旧名 `/Applications/Cmdr.app`、`/Applications/LightCMDR.app`），里面跑着多个 pi 会话——**在它运行时绝不 quit / kill / 重启 / 替换它**，也不要设 `CMDR_ALLOW_REPLACING_RUNNING_CMDR`（只有用户本人可以决定）。验证新版一律用隔离 bundle id 并行安装；替换 `/Applications/Cmdr.app` 那一步必须用户单独点头。

### 4. 自建版验证清单

装好新版、在新窗口里操作一遍：

1. 开一个跑着进程的工作区，直接关闭 → **默认不弹确认**；
2. 同样跑着进程，按 Cmd+W 关标签页 / Cmd+Ctrl+W 关窗口 → 同样不弹；
3. 设置 → App 打开「Confirm Before Closing Running Processes」，重做第 1 步 → **应该弹**；
4. 勾选 "Don't ask again" 后再关 → **不再弹**；
5. pin 住工作区再关 → 仍应弹「Close pinned workspace?」。

## 四、代码签名身份与 TCC 授权（Issue #121）

**问题**：ad-hoc 签名的 designated requirement 是二进制 cdhash，每次重建都变，macOS 把新产物当成另一个 app，屏幕录制等 TCC 授权随之失效。用固定证书签名后 requirement 变成 `identifier + certificate leaf`，重建不再打断授权。

两个构建入口都通过 `scripts/resolve-sign-identity.sh` 解析身份，认同一个环境变量：

```bash
export CMDR_DEV_SIGN_IDENTITY="cmdr Local Code Signing"
./scripts/reload.sh                       # Debug
./scripts/reloads.sh --derived-data /tmp/cmdr-build   # Release
```

- 未设置 / 空 / 全空白 → 输出 `-`，退回 ad-hoc，并在 stderr 提示 TCC 会失效；
- 显式设为 `-` → 明确要求 ad-hoc，照办；
- 设为身份名或 SHA-1 前缀 → 必须在 `security find-identity -v -p codesigning` 里找得到，找不到直接构建失败（不静默回退）。

创建证书：`./scripts/create-dev-signing-cert.sh`（自签名、3650 天，备份到 `~/.dev/private/cmdr/signing/`，p12 密码单独存密码库；同名证书存在时拒绝覆盖）。之后必须在钥匙串里把该证书设为**始终信任**：

```bash
sudo security add-trusted-cert -d -r trustRoot \
  -k /Library/Keychains/System.keychain ~/.dev/private/cmdr/signing/cmdr-dev-signing.cert.pem
```

第一次切换签名身份时，旧 ad-hoc 记录会残留，需要清一次并重新授权：

```bash
tccutil reset ScreenCapture com.xhqing.cmdr
tccutil reset ScreenCapture com.cmdrterm.app.debug
```

CI 用三个 secret 给 Release 产物挂同一张证书：`CMDR_DEV_SIGNING_CERT_P12_BASE64`、`CMDR_DEV_SIGNING_CERT_PASSWORD`、`CMDR_DEV_SIGNING_IDENTITY`。导入失败或身份找不到时构建直接红，不静默回退 ad-hoc。证书轮换 = 换 TCC 身份，所有机器都要重新授权，非必要不要轮换。

自签名证书只解决开发机自用的 TCC；对外分发仍需 Apple Developer ID + 公证。

## 五、版本与发版

- 版本权威：仓库根 `VERSION`，格式「上游基线 + `-r<N>` 修订号」；换上游 tag 后 N 从 1 重新开始。具体值看文件本身，本文不写死。
- 发版流程：更新 `VERSION` → 在 `CHANGELOG.md` 顶部写条目 → 打 tag（`VERSION` 前加 `v`）→ 推 tag 触发 CI → CI 构建与测试全部通过后才创建 GitHub Release / 挂资产。
- 判断：只有自上一个 tag 以来有 `fix` / `feat` 类改动才发版；纯文档、杂事不发版。
- 发版失败不删 / 不改已发布的 tag 与 Release，bump 到下一个修订号重发。

## 六、上游同步与主题库

基本原则：**基线永远用上游 release tag，不用上游 main**（main 每天在动）；我们的补丁保持一两个小提交，跟着新 tag rebase 成本很低。详细步骤见 [SYNC.md](SYNC.md)。

`Resources/ghostty/themes` 的 463 个主题文件随上游 release tag 导入（当前 `v0.65.2.2`，来源记录在 `Resources/ghostty/README.md`），经工程里的 folder reference 整目录打包。换 tag 时按 SYNC.md 重新导入主题并更新来源记录；不要从上游 main 拉，也不要在 `themes/` 里放非主题文件。

## 七、代码改动流程与 PR 门禁

### 1. 一切改动走 PR

`main` 锁定：`feat/<功能>` / `fix/<缺陷>` / `chore/<事项>` 从最新 main 开出，一个分支只做一件事；PR 目标 `main`，只允许 squash 合并，CI 绿后 auto-merge。行为改动先有测试，测试文件必须 wire 进 `project.pbxproj`，否则 Xcode 静默忽略、测试永远不跑——这条已在门禁里硬拦。

先查上游：接到需求先在上游 Issues / PR / 分支 / 提交里搜有没有现成或类似方案（关键词用英文多试几种说法）；有就参考 / 移植并在 Issue / PR 与 `PATCHES.md` 写出处与差异，没有就在 Issue / PR 里写「已查，无现成方案」。

`main` 保护：必过状态检查 `checks` + `strict`、禁止直推（含管理员）、禁止 force push、禁止删除、线性历史。

### 2. 门禁 `checks` 做什么

`.github/workflows/pr-checks.yml`，job 名固定 `checks`（分支保护认这个名字），跑在 ubuntu-24.04。当前步骤：

1. `swiftc -parse` 只解析改动到的 Swift 文件（超过 `MAX_SWIFT_PARSE` 时等距抽样）；
2. 签名身份解析测试 `scripts/tests/test_resolve_sign_identity.py`；
3. 单元测试失败提取器自测 `scripts/tests/test_rerun_failed_unit_tests.py`；
4. 单元测试缓存 / 耗时基线守护（`test_unit_tests_workflow_cache.py`、`test_summarize_unit_tests.py`、`test_restore_file_mtimes.py`）；
5. 配置 schema 与生成的 Swift 常量一致（`scripts/generate-cmdr-config-schema.py --check`）；
6. 输入延迟守护 `scripts/check-latency-guardrails.py`；
7. 测试文件已注册进 `project.pbxproj`（`scripts/lint-pbxproj-test-wiring.sh`）；
8. 只扫本次改动文件的 gitleaks 密钥扫描。

PR 门禁只在 Ubuntu runner 上跑 `checks`（2026-12-30 起）：本仓库拿不到 GitHub 托管的 macOS runner，曾经的 `checks-macos` 只会排队 15 分钟被取消并把整组 checks 染红，已从 `pr-checks.yml` 移除。包层 SwiftPM 测试（`scripts/check-swift-packages.py`）与 `cmdrTests` 的完整编译仍由 `build.yml` / `unit-tests.yml` 在 tag 发版链上兜底。

### 3. 为什么 PR 门禁是轻量的

**没有把完整构建放进 PR 门禁，是刻意的取舍。** 本仓库两万多个文件，还带 `ghostty` 子模块（Zig 编译）与 Metal 工具链，完整 Release 构建实测 2~4 小时；把「几小时」当门禁的实际后果是流程废掉或被绕过。

所以门禁只守「几分钟内跑完、且真会因问题变红」的检查；**完整编译 / 类型检查 / 链接正确性交给 `build.yml`**。PR 门禁绿 ≠ 一定能编译过，发版前的 tag 构建才是那一层。改门禁时不要改 job 名 `checks`；新增 step 前先实测耗时，不要凭印象写超时。

### 4. 测试怎么接

- `cmdrTests`（scheme `cmdr-unit`）依赖整个 app target，跑一次等于再走一遍 Debug 构建；`cmdrCLITests` 只测 CLI target。
- tag 构建的 `build.yml` 同时负责构建与 `cmdrTests`；测试失败 = job 失败，Release 不会创建。
- `unit-tests.yml` 只保留为手动 dispatch 的 Debug 通道；`cmdrTests` 与 CLI 测试的跳过清单、重跑逻辑在 `build.yml` / `unit-tests.yml` 同源维护，改动任一处时对照另一处。
- 需要真实窗口服务器 / 键盘事件 / 登录账号等环境的用例不进 CI，放到本机 `./scripts/test-all-local.sh`；跳过清单直接从 workflow 的 `SKIP` 数组看，不要在文档里复制一份会漂移的列表。
