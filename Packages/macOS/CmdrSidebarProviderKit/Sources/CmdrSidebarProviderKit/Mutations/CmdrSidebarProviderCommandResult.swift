import Foundation

/// Result returned after CMDR handles a provider mutation.
public struct CmdrSidebarProviderCommandResult: Codable, Equatable, Sendable {
    /// Whether CMDR accepted and completed the command.
    public var ok: Bool

    /// Creates a command result.
    public init(ok: Bool) {
        self.ok = ok
    }
}
