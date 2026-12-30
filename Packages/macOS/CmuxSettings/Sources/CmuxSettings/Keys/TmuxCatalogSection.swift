import Foundation

/// Settings for the first-party tmux terminal plugin (`tmux.*` keys).
public struct TmuxCatalogSection: SettingCatalogSection {
    /// Master switch. Defaults off so existing terminal spawning is unchanged.
    public let enabled = DefaultsKey<Bool>(
        id: "tmux.enabled",
        defaultValue: false,
        userDefaultsKey: "tmux.enabled"
    )

    /// Session-name prefix substituted for `{prefix}` in the template.
    public let sessionPrefix = DefaultsKey<String>(
        id: "tmux.sessionPrefix",
        defaultValue: "cmdr",
        userDefaultsKey: "tmux.sessionPrefix"
    )

    /// Session-name template. Placeholders: `{prefix}`, `{workspace}`,
    /// `{surface}` (alias `{tab}`).
    public let sessionTemplate = DefaultsKey<String>(
        id: "tmux.sessionTemplate",
        defaultValue: "{prefix}-{workspace}-{surface}",
        userDefaultsKey: "tmux.sessionTemplate"
    )

    public init() {}
}
