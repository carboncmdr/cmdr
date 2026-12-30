import CmdrSettings
import CmdrTerminalCore
import Foundation

/// App-owned access to cmdr's managed adaptive terminal palette preference.
///
/// Ghostty's own `theme = light:X,dark:Y` setting remains independent and
/// appearance-adaptive. Since Issue #71 the managed default appearance is
/// GitHub Dark Default in both light and dark, so this preference no longer
/// changes any behavior; the setting (and its UI row) is kept for
/// compatibility and defaults to off.
struct TerminalAdaptiveDefaultThemeSettings {
    private static let key = SettingCatalog().terminal.adaptiveDefaultTheme

    static let didChangeNotification = Notification.Name(
        "cmdr.terminalAdaptiveDefaultThemeSettingsDidChange"
    )

    static var userDefaultsKey: String { key.userDefaultsKey }

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var isEnabled: Bool {
        defaults.object(forKey: Self.userDefaultsKey) as? Bool
            ?? Self.key.defaultValue
    }

    static func notifyDidChange(
        notificationCenter: NotificationCenter = .default
    ) {
        notificationCenter.post(name: didChangeNotification, object: nil)
    }
}

extension GhosttyConfig {
    /// Loads the resolved Ghostty config with cmdr's adaptive-default
    /// preference. App code uses this wrapper so every config consumer shares
    /// the same setting, while `CmdrTerminalCore` remains settings-independent.
    static func loadForCmdr(
        preferredColorScheme: ColorSchemePreference? = nil,
        useCache: Bool = true,
        globalFontMagnificationPercent: Int? = nil,
        defaults: UserDefaults = .standard
    ) -> GhosttyConfig {
        var loaded = load(
            preferredColorScheme: preferredColorScheme,
            useCache: useCache,
            globalFontMagnificationPercent: globalFontMagnificationPercent
        )
        if let value = defaults.object(forKey: CmdrJSONFontSettings.sidebarUserDefaultsKey) as? NSNumber {
            loaded.sidebarFontSize = Self.clampedSidebarFontSize(value.doubleValue)
        }
        if let value = defaults.object(forKey: CmdrJSONFontSettings.surfaceTabBarUserDefaultsKey) as? NSNumber {
            loaded.surfaceTabBarFontSize = Self.clampedSurfaceTabBarFontSize(value.doubleValue)
        }
        return loaded
    }
}

private extension GhosttyConfig {
    static func clampedSidebarFontSize(_ value: Double) -> CGFloat {
        min(max(CGFloat(value), minSidebarFontSize), maxSidebarFontSize)
    }

    static func clampedSurfaceTabBarFontSize(_ value: Double) -> CGFloat {
        min(max(CGFloat(value), minSurfaceTabBarFontSize), maxSurfaceTabBarFontSize)
    }
}
