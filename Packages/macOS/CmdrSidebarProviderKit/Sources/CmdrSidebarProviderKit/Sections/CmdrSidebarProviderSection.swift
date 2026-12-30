import Foundation

/// Rendered section with tree metadata and concrete rows.
public struct CmdrSidebarProviderSection: Identifiable, Codable, Equatable, Sendable {
    /// Stable section id.
    public var id: String
    /// Tree/list section metadata.
    public var treeSection: CmdrSidebarProviderTreeSection
    /// Rows rendered in this section.
    public var rows: [CmdrSidebarProviderRow]

    /// Creates a provider section.
    public init(
        id: String,
        treeSection: CmdrSidebarProviderTreeSection,
        rows: [CmdrSidebarProviderRow]
    ) {
        self.id = id
        self.treeSection = treeSection
        self.rows = rows
    }
}
