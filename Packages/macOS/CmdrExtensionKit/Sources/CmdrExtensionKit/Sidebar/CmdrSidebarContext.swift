import Foundation

/// Current sidebar state delivered by CMDR to a sidebar extension.
public struct CmdrSidebarContext: Sendable {
    /// Latest workspace snapshot filtered to the permissions granted by the user.
    public let snapshot: CmdrSidebarSnapshot

    /// Read scopes CMDR granted for this snapshot.
    public let grantedReadScopes: Set<CmdrExtensionScope>

    /// Host actions CMDR will currently accept from this extension.
    public let grantedActionScopes: Set<CmdrExtensionActionScope>

    /// Typed command channel back to CMDR.
    public let host: CmdrSidebarHost

    @MainActor
    public init(
        snapshot: CmdrSidebarSnapshot,
        grantedReadScopes: Set<CmdrExtensionScope>? = nil,
        grantedActionScopes: Set<CmdrExtensionActionScope>? = nil,
        host: CmdrSidebarHost
    ) {
        self.snapshot = snapshot
        self.grantedReadScopes = grantedReadScopes ?? snapshot.grantedReadScopes
        self.grantedActionScopes = grantedActionScopes ?? snapshot.grantedActionScopes
        self.host = host
    }
}
