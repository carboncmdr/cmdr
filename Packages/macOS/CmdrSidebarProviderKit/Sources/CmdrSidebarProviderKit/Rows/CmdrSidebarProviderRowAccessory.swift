import Foundation

/// Accessory control displayed at the trailing edge of a provider row.
public struct CmdrSidebarProviderRowAccessory: Codable, Equatable, Sendable {
    /// Accessory behavior.
    public var kind: CmdrSidebarProviderRowAccessoryKind
    /// SF Symbols name for the accessory icon.
    public var systemImageName: String
    /// Default popover tab when the accessory opens workspace details.
    public var defaultTab: CmdrSidebarProviderWorkspacePopoverTab

    /// Creates a row accessory.
    public init(
        kind: CmdrSidebarProviderRowAccessoryKind,
        systemImageName: String,
        defaultTab: CmdrSidebarProviderWorkspacePopoverTab
    ) {
        self.kind = kind
        self.systemImageName = systemImageName
        self.defaultTab = defaultTab
    }

    /// Standard workspace inspector accessory.
    public static let inspector = CmdrSidebarProviderRowAccessory(
        kind: .workspaceInspector,
        systemImageName: "ellipsis.circle",
        defaultTab: .notes
    )
}
