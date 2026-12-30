@MainActor
enum GhosttySurfaceConfigurationRefresh {
    nonisolated static let forceRefreshReason = "appDelegate.refreshAfterGhosttyConfigReload"
    nonisolated static let cmdrThemeReloadLegacySource = "distributed.cmdr.themes"
    nonisolated static let cmdrThemeReloadPreviewSource = "distributed.cmdr.themes.preview"
    nonisolated static let cmdrThemeReloadFinalSource = "distributed.cmdr.themes.final"
    nonisolated static let cmdrThemePreviewReloadDebounceMilliseconds = 180

    nonisolated static func cmdrThemeReloadSource(phase: String?) -> String {
        switch phase {
        case "final", "apply":
            return cmdrThemeReloadFinalSource
        case "preview":
            return cmdrThemeReloadPreviewSource
        default:
            return cmdrThemeReloadLegacySource
        }
    }

    nonisolated static func shouldDebounceCmdrThemeReload(source: String) -> Bool {
        switch source {
        case cmdrThemeReloadLegacySource, cmdrThemeReloadPreviewSource:
            return true
        default:
            return false
        }
    }

    nonisolated static func isCmdrThemeReloadSource(_ source: String) -> Bool {
        switch source {
        case cmdrThemeReloadLegacySource, cmdrThemeReloadPreviewSource, cmdrThemeReloadFinalSource:
            return true
        default:
            return false
        }
    }

    static func applyAfterAppConfigReload(
        to surface: ghostty_surface_t?,
        source: String,
        reloadSurfaceConfiguration: (ghostty_surface_t, Bool, String) -> Void,
        applySurfaceColorScheme: () -> Void,
        refreshHostBackground: () -> Void,
        forceRefresh: (String) -> Void
    ) {
        applyConfigurationReload(
            to: surface,
            soft: true,
            source: source,
            redrawReason: forceRefreshReason,
            reloadSurfaceConfiguration: reloadSurfaceConfiguration,
            applySurfaceColorScheme: applySurfaceColorScheme,
            refreshHostBackground: refreshHostBackground,
            forceRefresh: forceRefresh
        )
    }

    static func applyConfigurationReload(
        to surface: ghostty_surface_t?,
        soft: Bool,
        source: String,
        redrawReason: String,
        reloadSurfaceConfiguration: (ghostty_surface_t, Bool, String) -> Void,
        applySurfaceColorScheme: () -> Void,
        refreshHostBackground: () -> Void,
        forceRefresh: (String) -> Void
    ) {
        if let surface {
            reloadSurfaceConfiguration(surface, soft, source)
            // The scheme must resolve against the newly installed config. Applying
            // it to the stale config can emit an old background before the reload,
            // pairing that background with the new foreground (issues #8938, #9588).
            applySurfaceColorScheme()
        }
        refreshHostBackground()
        forceRefresh(redrawReason)
    }
}
