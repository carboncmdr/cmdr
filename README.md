<h1 align="center">
  <img src="./Assets.xcassets/AppIconDark.imageset/AppIconDark.png" alt="Cmdr" width="120" />
  <br />
  Cmdr
</h1>

<p align="center">A terminal product that has nothing to do with AI Agents. Its core is the libghostty terminal; visual tools and text-editing tools for humans are provided on top of it through Plugins.</p>

<p align="center">
  <a href="https://github.com/carboncmdr/cmdr/releases/latest"><img src="https://img.shields.io/github/v/release/carboncmdr/cmdr?label=release" alt="Latest release" /></a>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0--or--later-4c71f2" alt="License" /></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B-000000?logo=apple" alt="Platform" />
  <a href="https://github.com/carboncmdr/cmdr/actions/workflows/build.yml"><img src="https://img.shields.io/github/actions/workflow/status/carboncmdr/cmdr/build.yml?label=build" alt="Build" /></a>
</p>

<p align="center">
  English | <a href="README_cn.md">简体中文</a>
</p>

---

## What this is

**Cmdr is a terminal product that has nothing to do with AI Agents**: AI Agents can run in any terminal, and this is just one of many terminal products.

It started from the upstream [manaflow-ai/cmux](https://github.com/manaflow-ai/cmux) release baseline **v0.65.2.2** with heavy trimming and rework on top (see [PATCHES.md](PATCHES.md)).

## Why not cmux any more:

cmux stands for **coding-agent multiplexer**, while this product itself is not directly related to coding agents. Although the goal is to conveniently direct agents with a TUI, it is fundamentally unrelated to agents themselves — it is just a terminal, and AI Agents can run in any terminal.

## Core and plugins

The core is the **libghostty** terminal. We do not use Ghostty directly because it does not integrate visual tools such as a text editor, which makes it inconvenient to use.

The core keeps only what a terminal needs: libghostty terminal rendering, input, keybindings and themes; the window / tab / session skeleton; settings and the command-line entry point; and the **Plugin** interface layer.

Everything else — visual tools and text-editing tools for **humans** — is provided through **Plugins**. The terminology is unified as **Plugin** (no longer extension).

Slogan: **Everything is Plugin**.

## Promise

The product itself **will not change the user's agent-workflow or project without the user's knowledge**.

## Install

The recommended path is the install script, which does download → verify → install → strip quarantine → launch in one command (no need to clone this repo):

```bash
curl -fsSL https://raw.githubusercontent.com/carboncmdr/cmdr/main/scripts/install-release.sh -o /tmp/cmdr-install.sh
bash /tmp/cmdr-install.sh
```

By default it installs the latest release as `/Applications/Cmdr.app` and asks before replacing an existing copy. Useful flags: `--tag v0.65.2.2-r50` pins a version, `--dest <dir>` changes the install location, `--no-launch` skips launching, `--yes` skips the confirmation (required in non-interactive shells), and `--skip-checksum` bypasses the sha256 check in an emergency. Old `/Applications/Cmdr.app` and `/Applications/LightCMDR.app` copies are never deleted automatically; the script prints a reminder so you can remove them by hand.

### Manual install (fallback)

Grab the zip from the [latest release](https://github.com/carboncmdr/cmdr/releases/latest):

```bash
unzip cmdr-<version>-macos-arm64.zip -d /tmp/Cmdr-install
xattr -dr com.apple.quarantine "/tmp/Cmdr-install/Cmdr.app"
cp -R "/tmp/Cmdr-install/Cmdr.app" /Applications/
```

The build is ad-hoc signed by default (no notarization either way). Setting `CMDR_DEV_SIGN_IDENTITY` to a local code-signing identity keeps Screen Recording and other TCC grants alive across rebuilds — see the signing / TCC section of DEVELOPMENT.md. **A zip downloaded through a browser — and everything extracted from it — carries the `com.apple.quarantine` attribute**, so Gatekeeper blocks the app on first launch ("Apple could not verify \"Cmdr\" ..."). Manual installs therefore **must** run `xattr -dr com.apple.quarantine` first; otherwise macOS reports the app as damaged or from an unidentified developer. The script above downloads with `curl` (which does not set that attribute) and strips quarantine again after installing, so it never hits this.

## Build

CI first: run the `build-macos` workflow (`workflow_dispatch`, `arch=arm64` by default), or push a `v*-r[0-9]*` tag. Building locally needs Xcode 26 + Zig 0.16.0 + Rust, and takes a couple of hours of downloads on a slow link — see [DEVELOPMENT.md](DEVELOPMENT.md).

## Documentation

| File | Contents |
| --- | --- |
| [DEVELOPMENT.md](DEVELOPMENT.md) | Build, install, versioning, workflow, PR gates |
| [PATCHES.md](PATCHES.md) | Every patch on top of upstream, with root-cause notes |
| [docs/plugins.md](docs/plugins.md) | Plugin interfaces, panel registry, lifecycle, and host capabilities |
| [LATENCY.md](LATENCY.md) | How upstream's open typing-latency issues map to this baseline (with source evidence) |
| [SYNC.md](SYNC.md) | How to move to a new upstream release tag |
| [CHANGELOG.md](CHANGELOG.md) | Changelog |
| [TODO.md](TODO.md) | Open work |

## Credits and license

cmdr is created by [Manaflow](https://github.com/manaflow-ai/cmux); the terminal engine is a fork of [Ghostty](https://github.com/ghostty-org/ghostty). All upstream copyright stays with its authors. This repository only carries the patches listed in [PATCHES.md](PATCHES.md) and a flattened history; see [LICENSE](LICENSE) and [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) for the terms (GPL-3.0-or-later, plus third-party notices).
