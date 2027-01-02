import Bonsplit
import Foundation
import Testing
import CmdrTerminalCore

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@MainActor
@Suite(.serialized)
struct WorkspacePromptSubmitTests {
    @Test func testPromptSubmitRecordsMessageAndMovesWorkspaceToTopWhenIMessageModeEnabled() throws {
        let manager = TabManager()
        let first = manager.tabs[0]
        let second = manager.addWorkspace(select: false, placementOverride: .end)
        let third = manager.addWorkspace(select: false, placementOverride: .end)
        manager.selectWorkspace(second)

        let outcome = try #require(
            manager.handlePromptSubmit(
                workspaceId: third.id,
                message: "  implement this\n\nnow  ",
                iMessageModeEnabled: true
            )
        )

        #expect(outcome.messageRecorded)
        #expect(outcome.reordered)
        #expect(outcome.index == 0)
        #expect(manager.tabs.map(\.id) == [third.id, first.id, second.id])
        #expect(manager.selectedTabId == second.id)
        #expect(third.latestConversationMessage == "implement this now")
        #expect(third.latestSubmittedAt != nil)
    }

    @Test func testPromptSubmitReorderPublishesWorkspaceOrderEvent() throws {
        CmdrEventBus.shared.resetForTesting()
        defer { CmdrEventBus.shared.resetForTesting() }

        let manager = TabManager()
        let first = manager.tabs[0]
        let second = manager.addWorkspace(select: false, placementOverride: .end)
        let third = manager.addWorkspace(select: false, placementOverride: .end)
        CmdrEventBus.shared.resetForTesting()

        let outcome = try #require(
            manager.handlePromptSubmit(
                workspaceId: third.id,
                message: "ship it",
                iMessageModeEnabled: true
            )
        )

        #expect(outcome.reordered)
        let events = CmdrEventBus.shared.retainedSnapshot()
        #expect(events.compactMap { $0["name"] as? String } == ["workspace.prompt.submitted", "workspace.reordered"])
        let reorder = try #require(events.last)
        #expect(reorder["workspace_id"] as? String == third.id.uuidString)
        let payload = try #require(reorder["payload"] as? [String: Any])
        #expect(payload["workspace_ids"] as? [String] == [third.id.uuidString, first.id.uuidString, second.id.uuidString])
        #expect(payload["moved_workspace_ids"] as? [String] == [third.id.uuidString])
    }

    @Test func testPromptSubmitRecordsMessageWithoutReorderingWhenIMessageModeDisabled() throws {
        let manager = TabManager()
        let first = manager.tabs[0]
        let second = manager.addWorkspace(select: false, placementOverride: .end)
        let third = manager.addWorkspace(select: false, placementOverride: .end)

        let outcome = try #require(
            manager.handlePromptSubmit(
                workspaceId: third.id,
                message: "do not show",
                iMessageModeEnabled: false
            )
        )

        #expect(outcome.messageRecorded)
        #expect(!outcome.reordered)
        #expect(outcome.index == 2)
        #expect(manager.tabs.map(\.id) == [first.id, second.id, third.id])
        #expect(third.latestConversationMessage == "do not show")
        #expect(third.latestSubmittedAt != nil)
    }

    @Test func testAssistantFinalMessageRecordsMessageAndMovesWorkspaceToTopWhenIMessageModeEnabled() throws {
        let manager = TabManager()
        let pinned = manager.tabs[0]
        manager.setPinned(pinned, pinned: true)
        let second = manager.addWorkspace(select: false, placementOverride: .end)
        let third = manager.addWorkspace(select: false, placementOverride: .end)
        manager.selectWorkspace(second)

        let outcome = try #require(
            manager.handleAssistantFinalMessage(
                workspaceId: third.id,
                message: "  final\n\nresponse  ",
                iMessageModeEnabled: true
            )
        )

        #expect(outcome.messageRecorded)
        #expect(outcome.reordered)
        #expect(outcome.index == 1)
        #expect(manager.tabs.map(\.id) == [pinned.id, third.id, second.id])
        #expect(manager.selectedTabId == second.id)
        #expect(third.latestConversationMessage == "final response")
    }

    @Test func testAssistantFinalMessageMovesWorkspaceWhenPreviewMatchesExistingMessage() throws {
        let manager = TabManager()
        let pinned = manager.tabs[0]
        manager.setPinned(pinned, pinned: true)
        let second = manager.addWorkspace(select: false, placementOverride: .end)
        let third = manager.addWorkspace(select: false, placementOverride: .end)
        #expect(third.recordConversationMessage("Done."))

        let outcome = try #require(
            manager.handleAssistantFinalMessage(
                workspaceId: third.id,
                message: "Done.",
                iMessageModeEnabled: true
            )
        )

        #expect(!outcome.messageRecorded)
        #expect(outcome.reordered)
        #expect(outcome.index == 1)
        #expect(manager.tabs.map(\.id) == [pinned.id, third.id, second.id])
        #expect(third.latestConversationMessage == "Done.")
    }

    @Test func testBlankAssistantFinalMessageDoesNotMoveWorkspace() throws {
        let manager = TabManager()
        let first = manager.tabs[0]
        let second = manager.addWorkspace(select: false, placementOverride: .end)

        let outcome = try #require(
            manager.handleAssistantFinalMessage(
                workspaceId: second.id,
                message: " \n ",
                iMessageModeEnabled: true
            )
        )

        #expect(!outcome.messageRecorded)
        #expect(!outcome.reordered)
        #expect(outcome.index == 1)
        #expect(manager.tabs.map(\.id) == [first.id, second.id])
        #expect(second.latestConversationMessage == nil)
    }

    @Test func testBlankPromptSubmitDoesNotRecordTimestampOrPublishEvent() throws {
        let manager = TabManager()
        let second = manager.addWorkspace(select: false, placementOverride: .end)
        let sequenceBeforeSubmit = CmdrEventBus.shared.latestSequence

        let outcome = try #require(
            manager.handlePromptSubmit(
                workspaceId: second.id,
                message: " \n ",
                iMessageModeEnabled: false
            )
        )

        #expect(!outcome.messageRecorded)
        #expect(!outcome.reordered)
        #expect(second.latestConversationMessage == nil)
        #expect(second.latestSubmittedAt == nil)
        #expect(CmdrEventBus.shared.latestSequence == sequenceBeforeSubmit)
    }




    @Test func testPromptSubmitEventPublishesTheSubmittedLengthOverThePreviewLength() throws {
        CmdrEventBus.shared.resetForTesting()
        defer { CmdrEventBus.shared.resetForTesting() }

        let manager = TabManager()
        let workspace = manager.tabs[0]
        CmdrEventBus.shared.resetForTesting()

        let truncated = String(repeating: "x", count: 239) + "\u{2026}"
        _ = try #require(
            manager.handlePromptSubmit(
                workspaceId: workspace.id,
                message: truncated,
                submittedLength: 1000,
                iMessageModeEnabled: false
            )
        )

        let events = CmdrEventBus.shared.retainedSnapshot()
        let submitted = try #require(
            events.first { $0["name"] as? String == "workspace.prompt.submitted" }
        )
        let payload = try #require(submitted["payload"] as? [String: Any])
        #expect(payload["message_length"] as? Int == 1000)
        #expect((payload["message_preview"] as? String)?.count == 240)
        #expect(payload["message"] is NSNull)
    }

    @Test func testPromptSubmitWithoutASubmittedLengthStillCountsTheMessage() throws {
        CmdrEventBus.shared.resetForTesting()
        defer { CmdrEventBus.shared.resetForTesting() }

        let manager = TabManager()
        let workspace = manager.tabs[0]
        CmdrEventBus.shared.resetForTesting()

        _ = try #require(
            manager.handlePromptSubmit(
                workspaceId: workspace.id,
                message: "ship it",
                iMessageModeEnabled: false
            )
        )

        let events = CmdrEventBus.shared.retainedSnapshot()
        let submitted = try #require(
            events.first { $0["name"] as? String == "workspace.prompt.submitted" }
        )
        let payload = try #require(submitted["payload"] as? [String: Any])
        #expect(payload["message_length"] as? Int == 7)
    }






    @Test func testBlankSubmittedMessageDoesNotClearRecordedPreview() {
        let workspace = Workspace()

        #expect(workspace.recordSubmittedMessage("keep this preview"))
        #expect(!workspace.recordSubmittedMessage(" \n "))
        #expect(workspace.latestConversationMessage == "keep this preview")
        #expect(workspace.latestSubmittedAt != nil)
    }

    @Test func testIMessageModeUsesManagedSettingsKey() throws {
        let suiteName = "cmdr.iMessageMode.test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(IMessageModeSettings.key == "app.iMessageMode")
        #expect(!IMessageModeSettings.isEnabled(defaults: defaults))
        defaults.set(true, forKey: IMessageModeSettings.key)
        #expect(IMessageModeSettings.isEnabled(defaults: defaults))
    }








    @Test func testSubmittedMessageWithoutPanelIdLeavesPanelPromptsEmpty() {
        let workspace = Workspace()

        #expect(workspace.recordSubmittedMessage("workspace only"))
        #expect(workspace.latestSubmittedMessage == "workspace only")
        #expect(workspace.panelPrompts.isEmpty)
    }

    @Test func testSubmittedMessageWithPanelIdRecordsPerPanelPrompt() {
        let workspace = Workspace()
        let panelId = UUID()

        #expect(workspace.recordSubmittedMessage("run the migration", panelId: panelId))

        let recorded = workspace.panelPrompts[panelId]
        #expect(recorded?.message == "run the migration")
        #expect(recorded?.submittedAt == workspace.latestSubmittedAt)
        #expect(workspace.latestSubmittedMessage == "run the migration")
    }

    @Test func testPanelPromptsKeepOneEntryPerPanel() {
        let workspace = Workspace()
        let first = UUID()
        let second = UUID()

        #expect(workspace.recordSubmittedMessage("first agent", panelId: first))
        #expect(workspace.recordSubmittedMessage("second agent", panelId: second))

        #expect(workspace.panelPrompts[first]?.message == "first agent")
        #expect(workspace.panelPrompts[second]?.message == "second agent")
        #expect(workspace.panelPrompts.count == 2)
        // The workspace-level field still collapses to the newest prompt.
        #expect(workspace.latestSubmittedMessage == "second agent")
    }

    @Test func testBlankSubmittedMessageDoesNotRecordPanelPrompt() {
        let workspace = Workspace()
        let panelId = UUID()

        #expect(!workspace.recordSubmittedMessage(" \n ", panelId: panelId))
        #expect(workspace.panelPrompts.isEmpty)
    }

    @Test func testResetSidebarContextClearsPanelPrompts() {
        let workspace = Workspace()
        let panelId = UUID()

        #expect(workspace.recordSubmittedMessage("before reset", panelId: panelId))
        workspace.resetSidebarContext(reason: "test")

        #expect(workspace.panelPrompts.isEmpty)
        #expect(workspace.latestSubmittedMessage == nil)
    }

    // The hook payload's `CMDR_SURFACE_ID` is already a panel id in the
    // unsplit case, so the resolver's first branch has to accept it as-is.
    @Test func testPromptSubmitWithPanelIdSurfaceIdRecordsPanelPrompt() throws {
        let manager = TabManager()
        let workspace = manager.addWorkspace(select: false, placementOverride: .end)
        let panelId = try #require(workspace.focusedPanelId)

        let outcome = try #require(
            manager.handlePromptSubmit(
                workspaceId: workspace.id,
                message: "run the migration",
                iMessageModeEnabled: false,
                surfaceId: panelId.uuidString
            )
        )

        #expect(outcome.messageRecorded)
        #expect(workspace.panelPrompts[panelId]?.message == "run the migration")
        #expect(workspace.latestSubmittedMessage == "run the migration")
    }

    // In a split pane the surface id is a distinct bonsplit TabID, so the
    // resolver has to fall through to the surface-to-panel mapping.
    @Test func testPromptSubmitResolvesBonsplitSurfaceIdToItsPanel() throws {
        let manager = TabManager()
        let workspace = manager.addWorkspace(select: false, placementOverride: .end)
        // Read the panel id first: `bindSurface` is exclusive per panel, so
        // rebinding drops the panel's original surface mapping and
        // `focusedPanelId` stops resolving right after this line.
        let panelId = try #require(workspace.focusedPanelId)
        let surfaceId = UUID()
        workspace.bindSurface(TabID(uuid: surfaceId), toPanelId: panelId)
        #expect(!workspace.panels.keys.contains(surfaceId))

        let outcome = try #require(
            manager.handlePromptSubmit(
                workspaceId: workspace.id,
                message: "split pane prompt",
                iMessageModeEnabled: false,
                surfaceId: surfaceId.uuidString
            )
        )

        #expect(outcome.messageRecorded)
        #expect(workspace.panelPrompts[panelId]?.message == "split pane prompt")
        #expect(workspace.panelPrompts[surfaceId] == nil)
    }

    // The control-socket reports reconcile panels in bulk through
    // `pruneSurfaceMetadata` before each update, not through the single-panel
    // close path, so the prompt map has to be filtered there too or the sidebar
    // keeps showing a dead panel's prompt.
    @Test func testPruneSurfaceMetadataDropsPromptsForPanelsThatAreGone() throws {
        let manager = TabManager()
        let workspace = manager.addWorkspace(select: false, placementOverride: .end)
        let livePanelId = try #require(workspace.focusedPanelId)
        let departedPanelId = UUID()

        #expect(workspace.recordSubmittedMessage("still here", panelId: livePanelId))
        #expect(workspace.recordSubmittedMessage("already closed", panelId: departedPanelId))
        #expect(workspace.panelPrompts.count == 2)

        workspace.pruneSurfaceMetadata(validSurfaceIds: Set(workspace.panels.keys))

        #expect(workspace.panelPrompts[livePanelId]?.message == "still here")
        #expect(workspace.panelPrompts[departedPanelId] == nil)
    }

    // An id that matches neither a panel nor a surface must not invent a
    // panel entry; the workspace-level fields still have to be written.
    @Test func testPromptSubmitWithUnresolvableSurfaceIdKeepsWorkspaceLevelFallback() throws {
        let manager = TabManager()
        let workspace = manager.addWorkspace(select: false, placementOverride: .end)

        let outcome = try #require(
            manager.handlePromptSubmit(
                workspaceId: workspace.id,
                message: "no surface match",
                iMessageModeEnabled: false,
                surfaceId: UUID().uuidString
            )
        )

        #expect(outcome.messageRecorded)
        #expect(workspace.panelPrompts.isEmpty)
        #expect(workspace.latestSubmittedMessage == "no surface match")
        #expect(workspace.latestSubmittedAt != nil)
    }
}
