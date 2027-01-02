import AppKit
import CmdrSettings
import CmdrSidebar
import CmdrWorkspaces
import Testing
@testable import cmdr_DEV

@Suite
@MainActor
struct SidebarWorkspaceRowSuspensionTests {
    private static func makeSnapshot(
        customDescription: String? = nil,
        manualTaskStatus: WorkspaceTaskStatus? = nil,
        checklistItems: [WorkspaceChecklistItem] = []
    ) -> SidebarWorkspaceSnapshotBuilder.Snapshot {
        SidebarWorkspaceSnapshotBuilder.Snapshot(
            presentationKey: SidebarWorkspaceSnapshotFactory.presentationKey(
                settings: SidebarTabItemSettingsSnapshot(defaults: UserDefaults(suiteName: UUID().uuidString)!),
                showsAgentActivity: false,
                customColorHex: nil
            ),
            title: "Workspace",
            customDescription: customDescription,
            isPinned: false,
            isMuted: false,
            customColorHex: nil,
            hasManualCustomColor: false,
            cloudWorkspaceLabel: nil,
            remoteWorkspaceSidebarText: nil,
            remoteConnectionStatusText: "",
            remoteStateHelpText: "",
            showsRemoteReconnectAffordance: false,
            copyableSidebarSSHError: nil,
            latestConversationMessage: nil,
            metadataEntries: [],
            metadataBlocks: [],
            latestLog: nil,
            progress: nil,
            activeCodingAgentCount: 0,
            compactGitBranchSummaryText: nil,
            compactDirectoryCandidates: [],
            compactBranchDirectoryCandidates: [],
            branchDirectoryLines: [],
            branchLinesContainBranch: false,
            pullRequestRows: [],
            listeningPorts: [],
            finderDirectoryPath: nil,
            taskStatus: manualTaskStatus,
            hasManualTaskStatus: manualTaskStatus != nil,
            checklistItems: checklistItems,
            checklistCompletedCount: checklistItems.filter { $0.state == .completed }.count,
            checklistTotalCount: checklistItems.count,
            checklistFirstUncheckedText: checklistItems.first { $0.state != .completed }?.text
        )
    }

    static func makeModel(
        customDescription: String? = nil,
        checklistAddFieldActivationToken: Int = 0,
        manualTaskStatus: WorkspaceTaskStatus? = nil,
        checklistItems: [WorkspaceChecklistItem] = [],
        isChecklistExpanded: Bool = false,
        editingChecklistItemId: UUID? = nil,
        isChecklistPopoverPresented: Bool = false,
        checklistStyle: WorkspaceTodoChecklistStyle? = nil,
        workspaceId: UUID = UUID()
    ) -> SidebarWorkspaceRowModel {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        if let checklistStyle {
            defaults.set(
                checklistStyle.rawValue,
                forKey: BetaFeaturesCatalogSection().workspaceTodosChecklistStyle.userDefaultsKey
            )
        }
        let settings = SidebarTabItemSettingsSnapshot(defaults: defaults)
        return SidebarWorkspaceRowModel(
            workspaceId: workspaceId,
            index: 0,
            snapshot: makeSnapshot(
                customDescription: customDescription,
                manualTaskStatus: manualTaskStatus,
                checklistItems: checklistItems
            ),
            settings: settings,
            isActive: false,
            isMultiSelected: false,
            hasUserCustomTitle: false,
            canCloseWorkspace: true,
            accessibilityWorkspaceCount: 1,
            unreadCount: 0,
            latestNotificationText: nil,
            showsAgentActivity: settings.details.showAgentActivity,
            rowSpacing: 8,
            isBeingDragged: false,
            topDropIndicatorVisible: false,
            bottomDropIndicatorVisible: false,
            isGrouped: false,
            isFirstRow: true,
            shortcutHintText: nil,
            showsShortcutHints: false,
            colorSchemeIsDark: true,
            globalFontMagnificationPercent: 100,
            isChecklistExpanded: isChecklistExpanded,
            checklistAddFieldActivationToken: checklistAddFieldActivationToken,
            isChecklistPopoverPresented: isChecklistPopoverPresented,
            editingChecklistItemId: editingChecklistItemId,
            todoControlsEnabled: checklistAddFieldActivationToken > 0
                || manualTaskStatus != nil
                || !checklistItems.isEmpty,
            isMetadataExpanded: false,
            isMarkdownExpanded: false
        )
    }

    static func makeActions(
        model: SidebarWorkspaceRowModel,
        workspace: Workspace? = nil,
        tabManager: TabManager? = nil,
        onCommitRename: @escaping (String) -> Void = { _ in },
        onConsumeChecklistAddFieldActivation: @escaping () -> Void = {},
        onChecklistAddItem: @escaping (String) -> Void = { _ in },
        onChecklistEditItem: @escaping (UUID, String) -> Void = { _, _ in },
        onEndChecklistItemEdit: @escaping (UUID) -> Void = { _ in },
        onChecklistPopoverPresentedChange: @escaping (Bool) -> Void = { _ in }
    ) -> SidebarAppKitRowActions {
        let workspace = workspace ?? Workspace()
        let commands = SidebarWorkspaceRowCommands(
            tab: workspace,
            tabManager: tabManager,
            notificationStore: nil,
            index: model.index,
            contextMenuWorkspaceIds: [model.workspaceId],
            remoteContextMenuWorkspaceIds: [],
            allRemoteContextMenuTargetsConnecting: false,
            allRemoteContextMenuTargetsDisconnected: false,
            contextMenuPinState: nil,
            colorScheme: model.colorSchemeIsDark ? .dark : .light,
            refreshSnapshot: {},
            readSelectedTabIds: { [] },
            writeSelectedTabIds: { _ in },
            readLastSelectionIndex: { nil },
            writeLastSelectionIndex: { _ in },
            setSelectionToTabs: {},
            snapshotProvider: { nil }
        )
        return SidebarAppKitRowActions(
            commands: commands,
            onOpenStatusURL: { _ in },
            onOpenWorkspaceDescriptionURL: { _ in },
            onOpenPullRequest: { _ in },
            onOpenPort: { _ in },
            onToggleChecklistExpansion: {},
            onToggleMetadataExpansion: {},
            onToggleMarkdownExpansion: {},
            onConsumeChecklistAddFieldActivation: onConsumeChecklistAddFieldActivation,
            checklistSetItemState: { _, _ in },
            checklistRemoveItem: { _ in },
            checklistAddItem: onChecklistAddItem,
            checklistEditItem: onChecklistEditItem,
            checklistMoveItem: { _, _ in },
            checklistOpenPane: {},
            checklistAddAttachments: { _ in },
            checklistRemoveAttachment: { _, _ in },
            checklistOpenAttachments: { _, _ in },
            onChecklistPopoverPresentedChange: onChecklistPopoverPresentedChange,
            onBeginChecklistItemEdit: { _ in },
            onEndChecklistItemEdit: onEndChecklistItemEdit,
            applyTodoStatus: { _ in },
            hideTodoStatus: {},
            commitRename: onCommitRename
        )
    }

    @Test
    func suspendedCellReleasesWorkspaceOwnedByItsActions() async {
        let model = Self.makeModel()
        let cell = SidebarWorkspaceRowTableCellView()
        var workspace: Workspace? = Workspace()
        weak var retainedWorkspace = workspace
        cell.configure(
            model: model,
            actions: Self.makeActions(model: model, workspace: workspace!),
            isPointerHovering: false,
            contextMenuDidOpen: {},
            contextMenuDidClose: {}
        )

        workspace = nil
        #expect(retainedWorkspace != nil)
        cell.suspendPresentation()
        await AppKitTestEventPump().drain()
        #expect(retainedWorkspace == nil)
    }

    @Test
    func suspensionCommitsInlineRenameBeforeReleasingActions() throws {
        let model = Self.makeModel()
        let cell = SidebarWorkspaceRowTableCellView()
        var committedTitle: String?
        cell.configure(
            model: model,
            actions: Self.makeActions(model: model, onCommitRename: { committedTitle = $0 }),
            isPointerHovering: false,
            contextMenuDidOpen: {},
            contextMenuDidClose: {}
        )
        cell.beginInlineRename()
        let field = try #require(
            Self.descendants(of: cell).compactMap { $0 as? SidebarInlineRenameTextField }.first
        )
        field.stringValue = "Renamed while closing"

        cell.suspendPresentation(commitEdits: true)

        #expect(committedTitle == "Renamed while closing")
        #expect(field.superview == nil)
        #expect(!cell.isEditing)
    }

    @Test
    func configureReappliesUnchangedModelAfterSuspension() {
        let model = Self.makeModel()
        let cell = SidebarWorkspaceRowTableCellView()
        cell.configure(
            model: model,
            actions: Self.makeActions(model: model),
            isPointerHovering: false,
            contextMenuDidOpen: {},
            contextMenuDidClose: {}
        )
        var applies = 0
        cell.applyModelProbeForTesting = { _ in applies += 1 }
        cell.suspendPresentation()
        cell.configure(
            model: model,
            actions: Self.makeActions(model: model),
            isPointerHovering: false,
            contextMenuDidOpen: {},
            contextMenuDidClose: {}
        )
        #expect(applies == 1)
    }


    @Test
    func transientWindowReparentingPreservesChecklistPopover() async throws {
        let application = NSApplication.shared
        let model = Self.makeModel(
            checklistAddFieldActivationToken: 1,
            checklistItems: [WorkspaceChecklistItem(text: "Draft item")],
            isChecklistPopoverPresented: true,
            checklistStyle: .popover
        )
        var presentationChanges: [Bool] = []
        var tokenConsumptions = 0
        let cell = SidebarWorkspaceRowTableCellView(
            frame: NSRect(x: 0, y: 0, width: 320, height: 100)
        )
        let window = NSWindow(
            contentRect: cell.bounds,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = cell
        window.orderFront(nil)
        defer { window.close() }
        let existingWindows = application.windows
        cell.configure(
            model: model,
            actions: Self.makeActions(
                model: model,
                onConsumeChecklistAddFieldActivation: { tokenConsumptions += 1 },
                onChecklistPopoverPresentedChange: { presentationChanges.append($0) }
            ),
            isPointerHovering: false,
            contextMenuDidOpen: {},
            contextMenuDidClose: {}
        )
        _ = cell.layoutContent(model: model, width: cell.bounds.width, apply: true)
        cell.layoutSubtreeIfNeeded()
        _ = try #require(
            application.windows.first { candidate in
                !existingWindows.contains { $0 === candidate } && candidate.isVisible
            }
        )

        let replacementRoot = NSView(frame: cell.frame)
        window.contentView = replacementRoot
        replacementRoot.addSubview(cell)

        let rePresented = await AppKitTestEventPump().waitUntil(timeout: .seconds(5)) {
            application.windows.contains { candidate in
                !existingWindows.contains { $0 === candidate } && candidate.isVisible
            }
        }
        #expect(rePresented, "Checklist popover should re-present after a transient anchor reparent")
        #expect(presentationChanges.isEmpty)
        #expect(tokenConsumptions == 0)
    }






    private static func descendants(of view: NSView) -> [NSView] {
        view.subviews + view.subviews.flatMap { descendants(of: $0) }
    }
}
