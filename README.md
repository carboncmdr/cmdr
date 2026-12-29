<h1 align="center">
  <img src="./Assets.xcassets/AppIconDark.imageset/AppIconDark.png" alt="Cmux" width="120" />
  <br />
  Cmux
</h1>

<p align="center">Also known as <strong>LightCMUX</strong> (Light = the lightweight direction, CMUX = the upstream lineage).</p>

<p align="center">
  <a href="https://github.com/carboncmdr/cmux/releases/latest"><img src="https://img.shields.io/github/v/release/carboncmdr/cmux?label=release" alt="Latest release" /></a>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0--or--later-4c71f2" alt="License" /></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B-000000?logo=apple" alt="Platform" />
  <a href="https://github.com/carboncmdr/cmux/actions/workflows/build.yml"><img src="https://img.shields.io/github/actions/workflow/status/carboncmdr/cmux/build.yml?label=build" alt="Build" /></a>
</p>

<p align="center">
  English | <a href="README_cn.md">简体中文</a>
</p>

---

## What this is

Cmux is a modified fork of [manaflow-ai/cmux](https://github.com/manaflow-ai/cmux), based on the upstream release tag **v0.65.2.2** with a handful of patches on top (see [PATCHES.md](PATCHES.md)). It is **primarily for personal use and shared publicly**; it is not a commercial project. The logo is the upstream dark-theme icon.

## Why the extra LightCMUX alias:

There are exactly two differences from upstream:

- **Light (lightweight)**: most of the upstream feature surface is cut away, keeping only a small set of essentials.
- **Everything is Plugin**: the minimal core keeps only the libghostty-based terminal, plus the few simple features that do not fit a plugin — pane / split, tabs as workspace containers, session restore, the agent integration seams, settings and the command-line entry point, and the plugin host with its API. Everything else is implemented through interfaces as **Plugins**.

The slogan is **Everything is Plugin**. "Light" points at the lightweight direction and "CMUX" keeps the upstream lineage, so Cmux and LightCMUX refer to the same project.

## Repository layout

Only what the macOS app needs is kept:

| Path | What it is |
| --- | --- |
| `Sources/` | App sources (AppKit / SwiftUI targets) |
| `Packages/macOS/`, `Packages/Shared/` | Local Swift packages the app links against |
| `Packages/iOS/CmuxMobile*` | The six iPhone packages the Xcode project actually depends on |
| `Resources/` | Bundled resources (webviews, localizations, terminfo, …) |
| `CLI/` | `cmux` command-line target |
| `docs/` | Project documentation (including the plugin roadmap in [docs/plugins.md](docs/plugins.md)) |
| `TunnelExtension/`, `Native/`, `vendor/` | System extension, Rust FFI helpers, vendored libs |
| `cmuxTests/`, `cmuxCLITests/`, `cmuxUITests/`, `cmuxCLITestSupport/` | Test targets |
| `scripts/`, `config/`, `schemas/`, `skills/` | Build scripts, config scaffolding, bundled agent skills |
| `ghostty/` | Git submodule: the terminal engine |

Dropped on purpose: `web/` (marketing site), `ios/` (iOS app), `cmux-tui/`, `webviews/`,
`daemon/`, `coderouter/`, `agent-chat/`, `services/`, `workers/` (except one helper), the 24
translated READMEs and upstream's 145 inherited workflows. Everything left is
GPL-3.0-or-later — the BUSL-licensed server pieces are gone with `web/` and friends.

## Install

The recommended path is the install script, which does download → verify → install →
strip quarantine → launch in one command (no need to clone this repo):

```bash
curl -fsSL https://raw.githubusercontent.com/carboncmdr/cmux/main/scripts/install-release.sh -o /tmp/cmux-install.sh
bash /tmp/cmux-install.sh
```

By default it installs the latest release as `/Applications/Cmux.app` and asks before replacing
an existing copy. Useful flags: `--tag v0.65.2.2-r47` pins a version, `--dest <dir>` changes
the install location, `--no-launch` skips launching, `--yes` skips the confirmation
(required in non-interactive shells), and `--skip-checksum` bypasses the sha256 check in
an emergency. An old `/Applications/LightCMUX.app` is never deleted automatically; the script
prints a reminder so you can remove it by hand.

### Manual install (fallback)

Grab the zip from the [latest release](https://github.com/carboncmdr/cmux/releases/latest):

```bash
unzip cmux-<version>-macos-arm64.zip -d /tmp/Cmux-install
xattr -dr com.apple.quarantine "/tmp/Cmux-install/Cmux.app"
cp -R "/tmp/Cmux-install/Cmux.app" /Applications/
```

The build is ad-hoc signed by default (no notarization either way). Setting
`CMUX_DEV_SIGN_IDENTITY` to a local code-signing identity keeps Screen Recording and other
TCC grants alive across rebuilds — see DEVELOPMENT.md §10. **A zip downloaded through a
browser — and everything extracted from it — carries the `com.apple.quarantine` attribute**,
so Gatekeeper blocks the app on first launch ("Apple could not verify \"Cmux\" ...").
Manual installs therefore **must** run `xattr -dr com.apple.quarantine` first; otherwise
macOS reports the app as damaged or from an unidentified developer. The script above
downloads with `curl` (which does not set that attribute) and strips quarantine again
after installing, so it never hits this.

## Build

CI first: run the `build-macos` workflow (`workflow_dispatch`, `arch=arm64` by default), or
push a `v*-r[0-9]*` tag. Building locally needs Xcode 26 + Zig 0.16.0 + Rust, and takes a
couple of hours of downloads on a slow link — see [DEVELOPMENT.md](DEVELOPMENT.md).

## Documentation

| File | Contents |
| --- | --- |
| [DEVELOPMENT.md](DEVELOPMENT.md) | Build, install, versioning, workflow, PR gates |
| [PATCHES.md](PATCHES.md) | Every patch on top of upstream, with root-cause notes |
| [docs/plugins.md](docs/plugins.md) | Plugin roadmap: what stays in the kernel, what moves to plugins |
| [LATENCY.md](LATENCY.md) | How upstream's open typing-latency issues map to this baseline (with source evidence) |
| [SYNC.md](SYNC.md) | How to move to a new upstream release tag |
| [CHANGELOG.md](CHANGELOG.md) | Changelog |
| [TODO.md](TODO.md) | Open work |

## Credits and license

cmux is created by [Manaflow](https://github.com/manaflow-ai/cmux); the terminal engine is a
fork of [Ghostty](https://github.com/ghostty-org/ghostty). All upstream copyright stays with
its authors. This repository only carries the patches listed in [PATCHES.md](PATCHES.md) and a
flattened history; see [LICENSE](LICENSE) and [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)
for the terms (GPL-3.0-or-later, plus third-party notices).
