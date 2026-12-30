import Foundation

/// Stable metadata CMDR uses to identify and present an in-process sidebar provider.
public struct CmdrSidebarProviderDescriptor: Identifiable, Codable, Equatable, Sendable {
    /// Provider id for the built-in workspace sidebar.
    public static let defaultWorkspacesID = "cmdr.sidebar.default"

    /// Stable provider identifier persisted in user selection state.
    public var id: String
    /// Localized provider title shown in sidebar provider menus.
    public var title: CmdrSidebarProviderLocalizedText
    /// Optional localized detail text shown under the provider title.
    public var subtitle: CmdrSidebarProviderLocalizedText?
    /// SF Symbols name used for this provider in menus.
    public var systemImageName: String
    /// Whether the provider is supplied by CMDR rather than a package example.
    public var isHostProvided: Bool

    /// Creates sidebar provider metadata.
    public init(
        id: String,
        title: CmdrSidebarProviderLocalizedText,
        subtitle: CmdrSidebarProviderLocalizedText? = nil,
        systemImageName: String,
        isHostProvided: Bool
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.systemImageName = systemImageName
        self.isHostProvided = isHostProvided
    }

    /// Descriptor for CMDR's built-in workspace sidebar.
    public static let defaultWorkspaces = CmdrSidebarProviderDescriptor(
        id: defaultWorkspacesID,
        title: CmdrSidebarProviderLocalizedText(key: "sidebar.provider.default.title", defaultValue: "Default Workspaces"),
        subtitle: CmdrSidebarProviderLocalizedText(key: "sidebar.provider.default.subtitle", defaultValue: "cmdr"),
        systemImageName: "list.bullet",
        isHostProvided: true
    )
}
