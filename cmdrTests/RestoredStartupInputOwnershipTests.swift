import CmdrWorkspaces
import Combine
import Foundation
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

/// A slow login shell can discard startup typeahead while it initializes
/// (https://github.com/manaflow-ai/cmux/issues/5473). The terminal now delivers
/// the selector once after its first prompt; the lifecycle coordinator retains
/// the input only as restore ownership that survives Workspace/Dock transfers.
@MainActor
@Suite("Restored startup input ownership")
struct RestoredStartupInputOwnershipTests {
    private let selector = " cmdr restore antigravity 6e8458c7-7970-41e0-8d3e-00beda48097b\n"





    @Test("A prompt retains restore ownership until command acknowledgement")
    func workspaceIdlePromptRetainsRestoreOwnership() async throws {
        let workspace = Workspace()
        defer { workspace.teardownAllPanels() }
        let panelId = try #require(workspace.focusedPanelId)
        workspace.restoredAgentLifecycle.seedSessionRestore(
            panelId: panelId,
            snapshot: nil,
            manualResumeAvailable: false,
            willRunStartupInput: true,
            resumeWorkingDirectory: nil
        )
        workspace.restoredAgentLifecycle.registerStartupInput(selector, panelId: panelId)

        workspace.updatePanelShellActivityState(panelId: panelId, state: .promptIdle)
        // Readiness alone cannot acknowledge execution. The binding remains
        // owned until a command-start or matching agent observation arrives.
        #expect(workspace.restoredAgentLifecycle.awaitsStartupInput(panelId: panelId))
        #expect(workspace.restoredAgentResumeStatesByPanelId[panelId] == .awaitingAutoResumeCommand)
    }

    @Test("A workspace whose shell ran the typed selector releases startup input ownership")
    func workspaceClearsInputOnceCommandRuns() throws {
        let workspace = Workspace()
        defer { workspace.teardownAllPanels() }
        let panelId = try #require(workspace.focusedPanelId)
        workspace.restoredAgentLifecycle.seedSessionRestore(
            panelId: panelId,
            snapshot: nil,
            manualResumeAvailable: false,
            willRunStartupInput: true,
            resumeWorkingDirectory: nil
        )
        workspace.restoredAgentLifecycle.registerStartupInput(selector, panelId: panelId)

        workspace.updatePanelShellActivityState(panelId: panelId, state: .commandRunning)
        #expect(workspace.restoredAgentResumeStatesByPanelId[panelId] == .autoResumeCommandRunning)
        #expect(!workspace.restoredAgentLifecycle.awaitsStartupInput(panelId: panelId))
        #expect(workspace.restoredAgentLifecycle.startupInput(panelId: panelId) == nil)
    }

    // MARK: - Workspace/Dock transfers

    /// A transfer for a launch whose typed selector is still outstanding. The
    /// default shell state models the case that matters: the shell settled at
    /// an idle prompt before the move, so the destination never sees that
    /// transition itself.
    private func awaitingTransfer(
        panel: any Panel,
        sourceWorkspaceId: UUID,
        shellActivityState: PanelShellActivityState? = .promptIdle
    ) -> Workspace.DetachedSurfaceTransfer {
        Workspace.DetachedSurfaceTransfer(
            sourceWorkspaceId: sourceWorkspaceId,
            sessionRestoreSourceWorkspaceId: nil,
            panelId: panel.id,
            panel: panel,
            title: panel.displayTitle,
            icon: panel.displayIcon,
            iconImageData: nil,
            kind: "terminal",
            isLoading: false,
            isPinned: false,
            directory: nil,
            directoryIsTrustedRemoteReport: false,
            directoryDisplayLabel: nil,
            ttyName: nil,
            cachedTitle: nil,
            customTitle: nil,
            customTitleSource: nil,
            manuallyUnread: false,
            restoredUnreadIndicator: nil,
            restorableAgent: nil,
            restorableAgentResumeState: .awaitingAutoResumeCommand,
            restoredAgentCompletedGeneration: nil,
            shellActivityState: shellActivityState,
            restoredResumeSessionWorkingDirectory: nil,
            restoredStartupInput: selector,
            resumeBinding: nil,
            managedAgentResumeBinding: nil,
            agentRuntime: nil,
            isRemoteTerminal: false,
            remoteRelayPort: nil,
            remotePTYSessionID: nil,
            remoteCleanupConfiguration: nil
        )
    }

    @Test("Re-stamping a transfer's remote cleanup configuration keeps the retained selector")
    func remoteCleanupCopyKeepsStartupInput() {
        let panel = RestoredStartupInputTransferTestPanel()
        let transfer = awaitingTransfer(panel: panel, sourceWorkspaceId: UUID())

        let copied = transfer.withRemoteCleanupConfiguration(nil)

        #expect(copied.restoredStartupInput == selector)
        #expect(copied.restorableAgentResumeState == .awaitingAutoResumeCommand)
        #expect(copied.shellActivityState == .promptIdle)
    }

    @Test("A workspace transfer retains unacknowledged restore ownership")
    func workspaceIdleTransferRetainsRestoreOwnership() async throws {
        let workspace = Workspace()
        defer { workspace.teardownAllPanels() }
        let panelId = try #require(workspace.focusedPanelId)
        let panel = try #require(workspace.panels[panelId])

        workspace.seedDetachedRestoredAgentState(
            from: awaitingTransfer(panel: panel, sourceWorkspaceId: UUID())
        )

        #expect(workspace.restoredAgentResumeStatesByPanelId[panelId] == .awaitingAutoResumeCommand)
        #expect(workspace.panelShellActivityStates[panelId] == .promptIdle)
        // A transfer retains the unacknowledged identity; no replay is scheduled.
        #expect(workspace.restoredAgentLifecycle.awaitsStartupInput(panelId: panelId))
        #expect(workspace.restoredAgentResumeStatesByPanelId[panelId] == .awaitingAutoResumeCommand)
    }


}

@MainActor
private final class RestoredStartupInputTransferTestPanel: Panel {
    let id = UUID()
    let stableSurfaceIdentity = PanelStableSurfaceIdentity()
    let panelType: PanelType = .terminal
    var displayTitle = "Restored"
    let displayIcon: String? = "terminal.fill"
    let isDirty = false

    func close() {}
    func focus() {}
    func unfocus() {}
    func triggerFlash(reason: WorkspaceAttentionFlashReason) {}
}
