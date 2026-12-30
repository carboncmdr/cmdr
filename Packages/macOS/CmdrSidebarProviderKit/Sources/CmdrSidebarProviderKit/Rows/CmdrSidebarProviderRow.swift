import Foundation

/// Row rendered inside a provider section.
public struct CmdrSidebarProviderRow: Identifiable, Codable, Equatable, Sendable {
    /// Stable row id.
    public var id: UUID
    /// Primary row title.
    public var title: String
    /// Workspace represented by the row.
    public var workspaceId: UUID
    /// Optional trailing accessory.
    public var accessory: CmdrSidebarProviderRowAccessory?
    /// Optional subtitle.
    public var subtitle: CmdrSidebarProviderText?
    /// Optional trailing text.
    public var trailingText: CmdrSidebarProviderText?
    /// Optional leading icon.
    public var leadingIcon: CmdrSidebarProviderIcon?

    /// Creates a provider row.
    public init(
        id: UUID,
        title: String,
        workspaceId: UUID,
        accessory: CmdrSidebarProviderRowAccessory?,
        subtitle: CmdrSidebarProviderText? = nil,
        trailingText: CmdrSidebarProviderText? = nil,
        leadingIcon: CmdrSidebarProviderIcon? = nil
    ) {
        self.id = id
        self.title = title
        self.workspaceId = workspaceId
        self.accessory = accessory
        self.subtitle = subtitle
        self.trailingText = trailingText
        self.leadingIcon = leadingIcon
    }
}
