# Find the right CMDR skill

Choose by the task: operating the installed app and changing its implementation
use different instructions. Load the matching `SKILL.md`, then only the reference
needed for the current operation. Installed CLI `--help` owns available commands
and flags; repository instructions own build and test rules.

## Working on the repository

Run repository commands only from a [trusted checkout](../docs/contributor-verification.md#trust-boundary);
even `verify-local.py --help` and `--list` load repository code.

For a local iteration, start with `python3 scripts/verify-local.py --help`.
`--swift-changed` discovers current Swift edits; `--list` exposes focused checks.
See [cmdr-testing](cmdr-testing/SKILL.md) for the boundary between static checks,
parsing, test compilation, executed tests and runtime evidence.

| Task | Skill |
| --- | --- |
| Setup, tagged builds, project normalization | [cmdr-dev-workflow](cmdr-dev-workflow/SKILL.md) |
| Tests, verification scope, target wiring | [cmdr-testing](cmdr-testing/SKILL.md) |
| Which commit broke a test on main, stale test or regression | [cmdr-test-bisect](cmdr-test-bisect/SKILL.md) |
| Package boundaries, Swift APIs and concurrency | [cmdr-architecture](cmdr-architecture/SKILL.md) |
| Backend APIs, providers, database and migrations | [cmdr-backend](cmdr-backend/SKILL.md) |
| Billing implementation, Stripe and entitlements | [cmdr-billing](cmdr-billing/SKILL.md) |
| Instrumentation and app/runtime implementation bugs | [cmdr-debugging](cmdr-debugging/SKILL.md) |
| User-facing strings and localization | [cmdr-localization](cmdr-localization/SKILL.md) |
| CLI/socket implementation, threading and focus | [cmdr-socket-policy](cmdr-socket-policy/SKILL.md) |
| Shared actions across multiple entry points | [cmdr-shared-behavior](cmdr-shared-behavior/SKILL.md) |
| Ghostty submodule or GhosttyKit | [cmdr-ghostty](cmdr-ghostty/SKILL.md) |
| Versions, changelog and release artifacts | [cmdr-release](cmdr-release/SKILL.md) |
| Adversarial review of agent-written changes | [cmdr-review](cmdr-review/SKILL.md) |

## Using the installed app

| Task | Skill |
| --- | --- |
| Inspect or change windows, workspaces, panes and surfaces | [cmdr](cmdr/SKILL.md) |
| Work in the caller's existing workspace without disrupting it | [cmdr-workspace](cmdr-workspace/SKILL.md) |
| Browser automation | [cmdr-browser](cmdr-browser/SKILL.md) |
| Operate Cloud machines and their persistent workspaces | [cmdr-cloud-vm](cmdr-cloud-vm/SKILL.md) |
| Native computer use when requested | [cmdr-cua](cmdr-cua/SKILL.md) |
| Screenshot or record a cmdr window as evidence | [cmdr-capture](cmdr-capture/SKILL.md) |
| Settings values and validation | [cmdr-settings](cmdr-settings/SKILL.md) |
| Shortcuts, key bindings and templates | [cmdr-keyboard-shortcuts](cmdr-keyboard-shortcuts/SKILL.md) |
| Actions, commands and layouts | [cmdr-customization](cmdr-customization/SKILL.md) |
| Build a custom sidebar | [cmdr-custom-sidebar](cmdr-custom-sidebar/SKILL.md) |
| Diagnose installed hooks, settings, restore or socket access | [cmdr-diagnostics](cmdr-diagnostics/SKILL.md) |
| Display a Markdown file in a viewer | [cmdr-markdown](cmdr-markdown/SKILL.md) |

Start with diagnostics for a user's broken installation; use debugging when
investigating or changing the source implementation. Similarly, Cloud VM operations
belong to `cmdr-cloud-vm`, while its service implementation belongs to `cmdr-backend`.
