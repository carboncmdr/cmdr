import Foundation

@_spi(CmdrHostTransport)
/// Host-side callbacks used by the sidebar XPC bridge.
public struct CmdrSidebarHostClient: Sendable {
    /// Returns the latest host snapshot that should be sent to an extension.
    public var snapshot: @Sendable () async throws -> CmdrSidebarSnapshot

    /// Dispatches a sidebar action from an extension into CMDR.
    public var dispatch: @Sendable (CmdrSidebarAction) async throws -> CmdrSidebarActionResult

    /// Creates a host client from snapshot and action-dispatch closures.
    public init(
        snapshot: @escaping @Sendable () async throws -> CmdrSidebarSnapshot,
        dispatch: @escaping @Sendable (CmdrSidebarAction) async throws -> CmdrSidebarActionResult
    ) {
        self.snapshot = snapshot
        self.dispatch = dispatch
    }
}
