import Foundation

/// Metadata and permission request declared by a CMDR extension.
public struct CmdrExtensionManifest: Codable, Equatable, Identifiable, Sendable {
    /// Stable reverse-DNS style identifier for the extension.
    public var id: String

    /// Human-readable extension name shown by CMDR permission and management UI.
    public var displayName: String

    /// Minimum CMDR extension API version required by this extension.
    @_spi(CmdrHostTransport) public var minimumAPIVersion: CmdrExtensionAPIVersion

    /// Sidebar data scopes the extension asks CMDR to include in snapshots.
    public var readScopes: [CmdrExtensionScope]

    /// Host action scopes the extension asks CMDR to allow.
    public var actionScopes: [CmdrExtensionActionScope]

    /// Creates a sidebar extension manifest.
    public init(
        id: String,
        displayName: String,
        readScopes: [CmdrExtensionScope] = [],
        actionScopes: [CmdrExtensionActionScope] = []
    ) {
        self.id = id
        self.displayName = displayName
        self.minimumAPIVersion = .sidebarV2
        self.readScopes = readScopes
        self.actionScopes = actionScopes
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case displayName
        case minimumAPIVersion
        case readScopes
        case actionScopes
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        displayName = try container.decode(String.self, forKey: .displayName)
        minimumAPIVersion = try container.decodeIfPresent(CmdrExtensionAPIVersion.self, forKey: .minimumAPIVersion) ?? .sidebarV2
        readScopes = try container.decode([CmdrExtensionScope].self, forKey: .readScopes)
        actionScopes = try container.decodeIfPresent(
            [CmdrExtensionActionScope].self,
            forKey: .actionScopes
        ) ?? []
    }
}
