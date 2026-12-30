import CmdrSettings

struct SurfaceTabBarButtonConfiguration {
    let buttons: [CmdrSurfaceTabBarButton]
    let sourcePath: String?
    let globalConfigPath: String
    let settingPresets: [String: CmdrSettingValue]
    let terminalCommandSourcePaths: [String: String]
    let workspaceCommands: [String: CmdrResolvedCommand]
}
