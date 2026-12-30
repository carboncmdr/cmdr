import CmdrTerminalCore
import Foundation

/// Parses the cmdr-owned font settings that historically lived in config.ghostty.
extension CmdrSettingsFileStore {
    func parseFontSections(
        _ root: [String: Any],
        sourcePath: String,
        snapshot: inout ResolvedSettingsSnapshot
    ) {
        if let sidebar = root["sidebar"] as? [String: Any] {
            if let value = jsonDouble(sidebar["fontSize"]), value.isFinite,
               (Double(GhosttyConfig.minSidebarFontSize)...Double(GhosttyConfig.maxSidebarFontSize)).contains(value) {
                snapshot.managedUserDefaults[CmdrJSONFontSettings.sidebarUserDefaultsKey] = .double(value)
            } else if sidebar.keys.contains("fontSize") {
                logInvalid(CmdrJSONFontSettings.sidebarPath, sourcePath: sourcePath)
                snapshot.invalidManagedUserDefaultKeys.insert(CmdrJSONFontSettings.sidebarUserDefaultsKey)
            }
        }
        if let tabBar = root["surfaceTabBar"] as? [String: Any] {
            if let value = jsonDouble(tabBar["fontSize"]), value.isFinite,
               (Double(GhosttyConfig.minSurfaceTabBarFontSize)...Double(GhosttyConfig.maxSurfaceTabBarFontSize)).contains(value) {
                snapshot.managedUserDefaults[CmdrJSONFontSettings.surfaceTabBarUserDefaultsKey] = .double(value)
            } else if tabBar.keys.contains("fontSize") {
                logInvalid(CmdrJSONFontSettings.surfaceTabBarPath, sourcePath: sourcePath)
                snapshot.invalidManagedUserDefaultKeys.insert(CmdrJSONFontSettings.surfaceTabBarUserDefaultsKey)
            }
        }
    }
}
