import Foundation

/// Provider that can both render sidebar state and handle host mutations.
public protocol CmdrMutableSidebarProvider: CmdrContextualSidebarProvider {
    /// Handles a mutation against the latest sidebar snapshot.
    func handle(
        _ mutation: CmdrSidebarProviderMutation,
        snapshot: CmdrSidebarProviderSnapshot
    ) throws -> CmdrSidebarProviderCommandResult
}
