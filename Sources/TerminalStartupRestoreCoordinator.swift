import CmdrTerminal
import CmdrWorkspaces
import Foundation

/// Commits structured terminal restores after their owning topology is authoritative.
@MainActor
final class TerminalStartupRestoreCoordinator {
    /// One terminal restore transaction waiting for its topology owner to commit.
    private struct PendingRestore {
        let panel: TerminalPanel
        /// Owner at staging time, before a cross-topology adoption can retarget the panel.
        let stagedWorkspaceID: UUID
        let manualResumeAvailable: Bool
        let willRunStartupInput: Bool
        /// Keeps a deferred restore gated after topology commit.
        let defersStartupRestoreAdmission: Bool
        let resumeWorkingDirectory: String?

        var willRunStartupWork: Bool {
            willRunStartupInput
        }
    }

    private let workspaceID: UUID
    private var pendingRestoresByPanelID: [UUID: PendingRestore] = [:]

    /// Creates one restore owner for a workspace or Dock terminal container.
    init(workspaceID: UUID) {
        self.workspaceID = workspaceID
    }

    /// Adds a topology commit gate without changing immediate-versus-paced startup timing.
    ///
    /// - Parameters:
    ///   - requestedPolicy: Timing policy selected by the terminal creation path.
    ///   - willRunStartupInput: Whether a restored startup selector will be queued.
    ///   - awaitsDeferredAgentResume: Whether the ownership scan must decide
    ///     the first runtime's admission after topology commit.
    /// - Returns: The requested policy with a restore gate when one is required.
    nonisolated func runtimeSpawnPolicy(
        requestedPolicy: TerminalSurfaceRuntimeSpawnPolicy,
        willRunStartupInput: Bool,
        awaitsDeferredAgentResume: Bool = false
    ) -> TerminalSurfaceRuntimeSpawnPolicy {
        if awaitsDeferredAgentResume {
            return requestedPolicy.requiringDeferredAgentResumeAdmission()
        }
        return willRunStartupInput
            ? requestedPolicy.requiringStartupRestoreAdmission()
            : requestedPolicy
    }

    /// Stages terminal restore state for a terminal that has joined its local panel tree.
    ///
    /// Staging never starts the terminal runtime. The topology owner must call
    /// ``commitPendingRestores(panelIDs:)`` after publishing the containing
    /// workspace or split layout.
    func stage(
        panel: TerminalPanel,
        manualResumeAvailable: Bool,
        willRunStartupInput: Bool,
        resumeWorkingDirectory: String?,
        defersStartupRestoreAdmission: Bool = false
    ) {
        pendingRestoresByPanelID[panel.id] = PendingRestore(
            panel: panel,
            stagedWorkspaceID: panel.workspaceId,
            manualResumeAvailable: manualResumeAvailable,
            willRunStartupInput: willRunStartupInput,
            defersStartupRestoreAdmission: defersStartupRestoreAdmission,
            resumeWorkingDirectory: resumeWorkingDirectory
        )
        StartupBreadcrumbLog.append(
            "session.restore.panel.staged",
            fields: [
                "workspace": workspaceID.uuidString,
                "panel": panel.id.uuidString,
                "startupInput": willRunStartupInput ? "1" : "0",
                "deferred": defersStartupRestoreAdmission ? "1" : "0"
            ]
        )
    }

    /// Moves one staged transaction to the topology owner adopting its terminal.
    ///
    /// - Parameters:
    ///   - panelID: Panel whose staged restore ownership is moving.
    ///   - destination: Coordinator for the adopting topology.
    /// - Returns: Whether a staged transaction moved or was already owned by the destination.
    @discardableResult
    func transferPendingRestore(
        panelID: UUID,
        to destination: TerminalStartupRestoreCoordinator
    ) -> Bool {
        if self === destination {
            return pendingRestoresByPanelID[panelID] != nil
        }
        guard let pending = pendingRestoresByPanelID.removeValue(forKey: panelID) else {
            return false
        }
        destination.pendingRestoresByPanelID[panelID] = pending
        return true
    }

    /// Cancels one staged transaction whose terminal cannot join its destination topology.
    ///
    /// - Parameter panelID: Panel whose staged restore can no longer commit.
    /// - Returns: Whether a staged transaction was cancelled.
    @discardableResult
    func cancelPendingRestore(panelID: UUID) -> Bool {
        guard let pending = pendingRestoresByPanelID.removeValue(forKey: panelID) else {
            return false
        }
        pending.panel.close()
        return true
    }

    /// Removes staged state while the topology owner performs the panel teardown.
    ///
    /// - Parameter panelID: Panel whose owning topology is already discarding it.
    /// - Returns: Whether a staged transaction was discarded.
    @discardableResult
    func discardPendingRestoreForPanelTeardown(panelID: UUID) -> Bool {
        pendingRestoresByPanelID.removeValue(forKey: panelID) != nil
    }

    /// Atomically commits staged restore state before releasing terminal runtimes.
    ///
    /// - Parameter panelIDs: Specific staged panels to commit, or `nil` for every pending panel.
    func commitPendingRestores(panelIDs: [UUID]? = nil) {
        let commitPanelIDs = panelIDs ?? Array(pendingRestoresByPanelID.keys)
        for panelID in commitPanelIDs {
            guard let pending = pendingRestoresByPanelID.removeValue(forKey: panelID) else {
                continue
            }
            if pending.willRunStartupWork, !pending.defersStartupRestoreAdmission {
                pending.panel.surface.admitStartupRestoreRuntime()
            }
            StartupBreadcrumbLog.append(
                "session.restore.panel.committed",
                fields: [
                    "workspace": workspaceID.uuidString,
                    "panel": panelID.uuidString,
                    "startupWork": pending.willRunStartupWork ? "1" : "0",
                    "deferred": pending.defersStartupRestoreAdmission ? "1" : "0"
                ]
            )
        }
    }

    /// Cancels staged transactions and clears all committed lifecycle metadata.
    func removeAllRestores() {
        for panelID in Array(pendingRestoresByPanelID.keys) {
            cancelPendingRestore(panelID: panelID)
        }
    }
}
