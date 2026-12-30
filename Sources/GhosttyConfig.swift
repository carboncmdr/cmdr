import CmdrTerminalCore

/// App-target alias for ``CmdrTerminalCore/GhosttyConfig``, lifted into
/// CmdrTerminalCore in stack D tranche A. Keeps every `GhosttyConfig` call site
/// (and `GhosttyConfig.ColorSchemePreference` / `GhosttyConfig.UserAppearanceConfigSummary`
/// member lookups) byte-identical across the app target.
typealias GhosttyConfig = CmdrTerminalCore.GhosttyConfig
