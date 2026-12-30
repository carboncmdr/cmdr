public import Foundation

/// Stable identity of one terminal surface spawn, supplied by the host.
///
/// Plugins must use the persisted workspace and surface UUIDs to derive
/// deterministic state (such as a tmux session name) so a later restore
/// resolves to the same identity.
public struct CmdrTerminalSpawnContext: Sendable, Equatable {
    /// Persisted workspace (container) identifier.
    public let workspaceId: UUID
    /// Persisted terminal surface (panel) identifier.
    public let surfaceId: UUID
    /// Whether this spawn restores a surface that previously existed
    /// (session restore or reopen) rather than creating a fresh terminal.
    public let isRestore: Bool
    /// Whether the host already has an explicit launch command (socket
    /// command, restored agent launch, layout command, etc.). Plugins should
    /// leave those untouched.
    public let hasExplicitCommand: Bool
    /// Whether the surface is backed by a remote PTY/transport rather than a
    /// local shell process.
    public let isRemoteTerminal: Bool

    /// Creates a spawn context.
    public init(
        workspaceId: UUID,
        surfaceId: UUID,
        isRestore: Bool,
        hasExplicitCommand: Bool,
        isRemoteTerminal: Bool
    ) {
        self.workspaceId = workspaceId
        self.surfaceId = surfaceId
        self.isRestore = isRestore
        self.hasExplicitCommand = hasExplicitCommand
        self.isRemoteTerminal = isRemoteTerminal
    }
}

/// Plugin hook that may wrap the launch command of a plain terminal shell.
///
/// The host resolves the normal shell (or inherited command) first, then asks
/// registered providers in registration order. Returning `nil` leaves the
/// command unchanged. Providers must be side-effect free and fast; the hook
/// runs synchronously on the main actor while creating a terminal surface.
public protocol CmdrTerminalCommandProvider: AnyObject, Sendable {
    /// Stable identifier used to unregister the provider.
    var providerID: String { get }

    /// Returns a replacement launch command, or `nil` to pass through.
    ///
    /// - Parameters:
    ///   - cwd: The working directory the host will start the process in, if any.
    ///   - command: The shell-word command line the host resolved.
    ///   - context: Stable identifiers and restore/command flags for this spawn.
    func wrapTerminalCommand(
        cwd: String?,
        command: String,
        context: CmdrTerminalSpawnContext
    ) -> String?
}
