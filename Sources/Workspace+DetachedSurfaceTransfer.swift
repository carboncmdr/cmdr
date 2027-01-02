import CmdrFoundation
import Foundation
import CmdrCore
import CmdrWorkspaces
import Darwin
import CmdrSidebar

extension Workspace {
    struct DetachedAgentRuntimeState {
        let panelId: UUID
        var statusEntries: [String: SidebarStatusEntry]
        var agentPIDs: [String: pid_t]
        /// Start-time identities recorded for `agentPIDs`, so a consumer can
        /// distinguish "recorded process still runs" from "pid was reused by
        /// an unrelated process" (same contract as `isRecordedAgentPIDLive`).
        var agentPIDProcessIdentities: [String: AgentPIDProcessIdentity]
        var agentPIDKeys: Set<String>
    }

    struct DetachedSurfaceTransfer {
        let sourceWorkspaceId: UUID
        /// Workspace whose restore context must rebuild this panel after relaunch.
        /// Unlike `sourceWorkspaceId`, this survives moves between Dock containers.
        let sessionRestoreSourceWorkspaceId: UUID?
        let panelId: UUID
        let panel: any Panel
        let title: String
        let icon: String?
        let iconImageData: Data?
        let kind: String?
        let isLoading: Bool
        let isPinned: Bool
        let directory: String?
        let directoryIsTrustedRemoteReport: Bool
        let directoryDisplayLabel: String?
        var ttyName: String?
        var ttyNameWasReportedByCurrentRuntime: Bool = false
        var ttyReportRuntimeSurfaceGeneration: UInt64? = nil
        let cachedTitle: String?
        let customTitle: String?
        let customTitleSource: Workspace.CustomTitleSource?
        let manuallyUnread: Bool
        /// The panel's last submitted prompt, carried so the destination
        /// sidebar keeps it. Unlike ``Workspace/panelGitBranches``, nothing
        /// re-reports a prompt after the move, so dropping it here loses it.
        var promptState: SidebarPanelPromptState? = nil
        /// OSC 7501 records belong to the terminal, so they follow it across
        /// workspace and Dock moves instead of waiting for the next report.
        var programStatusStore: ProgramStatusRecordStore? = nil
        let restorableAgentResumeState: RestoredAgentResumeState?
        let shellActivityState: PanelShellActivityState?
        var restoredPanelTitleBoundary: RestoredPanelTitleBoundary? = nil
        let restoredResumeSessionWorkingDirectory: String?
        /// Typed restore selector still awaiting its shell, carried so the
        /// idle-prompt replay survives a Workspace/Dock move.
        var restoredStartupInput: String? = nil
        let resumeBinding: SurfaceResumeBindingSnapshot?
        /// Authoritative hook identity when `resumeBinding` is an effective
        /// process-detected binding.
        let managedAgentResumeBinding: SurfaceResumeBindingSnapshot?
        var agentRuntime: DetachedAgentRuntimeState?
        let isRemoteTerminal: Bool

        var sessionRestoreWorkspaceId: UUID {
            sessionRestoreSourceWorkspaceId ?? sourceWorkspaceId
        }

        var resolvedManagedAgentResumeBinding: SurfaceResumeBindingSnapshot? {
            managedAgentResumeBinding.flatMap {
                $0.hasCompleteManagedSessionIdentity ? $0 : nil
            } ?? resumeBinding.flatMap {
                $0.hasCompleteManagedSessionIdentity ? $0 : nil
            }
        }

    }
}
