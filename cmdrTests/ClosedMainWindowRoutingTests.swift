import AppKit
import Bonsplit
import Combine
import CmdrSettings
import CmdrTerminal
import CmdrWorkspaces
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

extension Workspace {
}

private final class NonDestructiveCloseWindow: NSWindow {
    private(set) var closeCallCount = 0

    override init(
        contentRect: NSRect,
        styleMask style: NSWindow.StyleMask,
        backing backingStoreType: NSWindow.BackingStoreType,
        defer flag: Bool
    ) {
        super.init(
            contentRect: contentRect,
            styleMask: style,
            backing: backingStoreType,
            defer: flag
        )
        isReleasedWhenClosed = false
    }

    override func close() { closeCallCount += 1; orderOut(nil) }

    override func performClose(_ sender: Any?) {
        guard styleMask.contains(.closable),
              delegate?.windowShouldClose?(self) != false else { return }
        close()
    }
}

private final class VetoingWindowCloseDelegate: NSObject, NSWindowDelegate {
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        _ = sender
        return false
    }
}

@MainActor
@Suite("Closed main window routing", .serialized)
struct ClosedMainWindowRoutingTests {
    private func makeMainWindow(id: UUID) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.identifier = NSUserInterfaceItemIdentifier("cmdr.main.\(id.uuidString)")
        return window
    }






}

@MainActor
@Suite("Recoverable windowless main window routing", .serialized)
struct RecoverableWindowlessMainWindowRoutingTests {



    @Test("Transient windowless routing preserves the recoverable workspace")
    func transientWindowlessRoutingPreservesRecoverableWorkspace() throws {
        _ = NSApplication.shared
        let previousAppDelegate = AppDelegate.shared
        let app = AppDelegate()
        defer {
            TerminalController.shared.setActiveTabManager(nil)
            AppDelegate.shared = previousAppDelegate
        }

        let manager = TabManager()
        let windowId = app.registerMainWindowContextForTesting(tabManager: manager)
        let workspace = try #require(manager.selectedWorkspace)
        let terminalPanel = try #require(workspace.focusedTerminalPanel)
        defer {
            app.unregisterMainWindowContextForTesting(windowId: windowId)
            workspace.teardownAllPanels()
            workspace.teardownRemoteConnection()
        }

        TerminalController.shared.setActiveTabManager(manager)

        #expect(!app.toggleSidebarInActiveMainWindow())
        #expect(app.tabManagerFor(windowId: windowId) == nil)
        #expect(app.recoverableMainWindowRoute(windowId: windowId)?.tabManager === manager)
        #expect(GhosttyApp.terminalSurfaceRegistry.surface(id: terminalPanel.id) === terminalPanel.surface)
    }

    @Test("Transient windowless route remains in session snapshots and autosave fingerprints")
    func transientWindowlessRouteRemainsSessionPersistedAndFingerprintStable() throws {
        _ = NSApplication.shared
        let previousAppDelegate = AppDelegate.shared
        let app = AppDelegate()
        defer {
            TerminalController.shared.setActiveTabManager(nil)
            AppDelegate.shared = previousAppDelegate
        }

        let manager = TabManager()
        let windowId = app.registerMainWindowContextForTesting(tabManager: manager)
        let workspace = try #require(manager.selectedWorkspace)
        defer {
            app.unregisterMainWindowContextForTesting(windowId: windowId)
            app.forgetRecoverableMainWindowRoute(windowId: windowId)
            if !manager.isFinalizedForWindowClose {
                manager.finalizeAllWorkspacesForWindowClose()
            }
            workspace.teardownAllPanels()
            workspace.teardownRemoteConnection()
        }

        let context = try #require(
            app.mainWindowContexts.values.first { $0.windowId == windowId }
        )
        let baselineFingerprint = app.sessionAutosaveFingerprint(
            includeScrollback: false,
            restorableAgentIndex: .empty,
            surfaceResumeBindingIndex: .empty
        )
        let baselineSnapshot = try #require(app.sessionSnapshotForTesting())
        #expect(baselineSnapshot.windows.map(\.windowId) == [windowId])

        // A registered context is authoritative while a recoverable entry
        // briefly overlaps it; persistence must neither duplicate the window
        // nor use the stale route's sidebar snapshot.
        app.rememberRecoverableMainWindowRoute(
            windowId: windowId,
            tabManager: manager,
            window: nil,
            sidebarSnapshot: SessionSidebarSnapshot(
                isVisible: false,
                selection: .notifications,
                width: 480
            )
        )
        let overlappingSnapshot = try #require(app.sessionSnapshotForTesting())
        #expect(overlappingSnapshot.windows.map(\.windowId) == [windowId])
        #expect(overlappingSnapshot.windows[0].sidebar.isVisible == context.sidebarState.isVisible)
        #expect(overlappingSnapshot.windows[0].sidebar.selection == .tabs)
        #expect(
            app.sessionAutosaveFingerprint(
                includeScrollback: false,
                restorableAgentIndex: .empty,
                surfaceResumeBindingIndex: .empty
            ) == baselineFingerprint
        )

        app.discardOrphanedMainWindowContext(context, allowWindowlessFallback: true)

        #expect(!app.mainWindowContexts.values.contains { $0.windowId == windowId })
        #expect(app.recoverableMainWindowRoute(windowId: windowId)?.tabManager === manager)
        #expect(app.recoverableMainWindowRoute(windowId: windowId)?.window == nil)
        let windowlessSnapshot = try #require(app.sessionSnapshotForTesting())
        #expect(windowlessSnapshot.windows.map(\.windowId) == [windowId])
        #expect(windowlessSnapshot.windows[0].tabManager.workspaces.map(\.workspaceId) == [workspace.id])
        let windowlessFingerprint = app.sessionAutosaveFingerprint(
            includeScrollback: false,
            restorableAgentIndex: .empty,
            surfaceResumeBindingIndex: .empty
        )
        #expect(windowlessFingerprint == baselineFingerprint)

        let addedWorkspace = manager.addWorkspace(initialSurface: .browser)
        let updatedSnapshot = try #require(app.sessionSnapshotForTesting())
        #expect(
            updatedSnapshot.windows[0].tabManager.workspaces.compactMap(\.workspaceId)
                == [workspace.id, addedWorkspace.id]
        )
        #expect(
            app.sessionAutosaveFingerprint(
                includeScrollback: false,
                restorableAgentIndex: .empty,
                surfaceResumeBindingIndex: .empty
            ) != windowlessFingerprint
        )
    }

    @Test("Browser-only dead route is pruned on ledger access")
    func browserOnlyDeadRouteIsPrunedOnLedgerAccess() async throws {
        _ = NSApplication.shared
        let previousAppDelegate = AppDelegate.shared
        let app = AppDelegate()
        defer {
            TerminalController.shared.setActiveTabManager(nil)
            AppDelegate.shared = previousAppDelegate
        }

        let windowId = UUID()
        weak var deadManager: TabManager?
        weak var retainedRoute: RecoverableMainWindowRoute?

        do {
            let manager = TabManager()
            deadManager = manager
            let workspace = try #require(manager.selectedWorkspace)
            let terminal = try #require(workspace.focusedTerminalPanel)
            let paneId = try #require(
                workspace.bonsplitController.focusedPaneId
                    ?? workspace.bonsplitController.allPaneIds.first
            )
            let browser = try #require(
                workspace.newBrowserSurface(
                    inPane: paneId,
                    url: URL(string: "https://example.com/dead-browser-route"),
                    focus: true,
                    creationPolicy: .restoration
                )
            )
            #expect(workspace.closePanel(terminal.id, force: true))
            #expect(workspace.panels[browser.id] === browser)
            #expect(!workspace.panels.values.contains { $0 is TerminalPanel })

            app.registerMainWindowContextForTesting(windowId: windowId, tabManager: manager)
            app.unregisterMainWindowContextForTesting(windowId: windowId)
            retainedRoute = try #require(app.recoverableMainWindowRoute(windowId: windowId))
            #expect(retainedRoute?.tabManager === manager)

            workspace.teardownAllPanels()
            workspace.teardownRemoteConnection()
        }

        #expect(deadManager == nil)
        #expect(retainedRoute != nil)

        // No terminal existed when the manager died, so no terminal-registry
        // topology event can retire this route. Ledger access owns the sweep.
        #expect(app.recoverableMainWindowRoute(windowId: windowId) == nil)
        // The manager's owner registration also enqueues exact-route cleanup
        // from deinit. Let that MainActor callback release its temporary owner.
        await Task { @MainActor in }.value
        #expect(retainedRoute == nil)
    }


    @Test("Stale duplicate cannot close a windowless recoverable owner")
    func staleDuplicateCannotCloseWindowlessRecoverableOwner() throws {
        _ = NSApplication.shared
        let previousAppDelegate = AppDelegate.shared
        let app = AppDelegate()
        defer {
            TerminalController.shared.setActiveTabManager(nil)
            AppDelegate.shared = previousAppDelegate
        }

        let manager = TabManager()
        let windowId = app.registerMainWindowContextForTesting(tabManager: manager)
        let workspace = try #require(manager.selectedWorkspace)
        let terminalPanel = try #require(workspace.focusedTerminalPanel)
        defer {
            app.unregisterMainWindowContextForTesting(windowId: windowId)
            workspace.teardownAllPanels()
            workspace.teardownRemoteConnection()
        }

        TerminalController.shared.setActiveTabManager(manager)
        #expect(!app.toggleSidebarInActiveMainWindow())
        #expect(app.recoverableMainWindowRoute(windowId: windowId)?.window == nil)

        let staleDuplicate = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        staleDuplicate.identifier = NSUserInterfaceItemIdentifier("cmdr.main.\(windowId.uuidString)")
        defer { staleDuplicate.orderOut(nil) }
        staleDuplicate.makeKeyAndOrderFront(nil)

        #expect(!app.commitMainWindowClose(staleDuplicate))
        #expect(!app.listMainWindowSummaries().contains { $0.windowId == windowId })
        #expect(!app.focusMainWindow(windowId: windowId))
        #expect(app.scriptableMainWindow(windowId: windowId) == nil)
        #expect(app.tabManagerFor(windowId: windowId) == nil)
        #expect(app.recoverableMainWindowRoute(windowId: windowId)?.tabManager === manager)
        #expect(app.recoverableMainWindowRoute(windowId: windowId)?.window == nil)
        #expect(GhosttyApp.terminalSurfaceRegistry.surface(id: terminalPanel.id) === terminalPanel.surface)
    }








}

@MainActor
@Suite("Ghost main window context lifecycle", .serialized)
struct GhostMainWindowContextLifecycleTests {
    private func expectRetiredWorkspaceRejectsPanelCreation(
        named operation: String,
        _ createPanel: (Workspace, PaneID) -> UUID?
    ) throws {
        let manager = TabManager()
        let workspace = try #require(manager.selectedWorkspace)
        let paneId = try #require(
            workspace.bonsplitController.focusedPaneId
                ?? workspace.bonsplitController.allPaneIds.first
        )
        defer {
            workspace.teardownAllPanels()
            workspace.teardownRemoteConnection()
        }

        manager.finalizeAllWorkspacesForWindowClose()
        #expect(workspace.isRetiredFromOwningTabManager)
        #expect(workspace.bonsplitController.allPaneIds.contains(paneId))
        let paneIdsAfterRetirement = workspace.bonsplitController.allPaneIds
        let tabIdsByPaneAfterRetirement = Dictionary(
            uniqueKeysWithValues: paneIdsAfterRetirement.map { paneId in
                (paneId.id, workspace.bonsplitController.tabs(inPane: paneId).map(\.id))
            }
        )

        let latePanelId = createPanel(workspace, paneId)
        let message = Comment(rawValue: "\(operation) repopulated a retired workspace")

        #expect(latePanelId == nil, message)
        #expect(workspace.panels.isEmpty, message)
        #expect(workspace.bonsplitController.allPaneIds == paneIdsAfterRetirement, message)
        #expect(
            Dictionary(
                uniqueKeysWithValues: workspace.bonsplitController.allPaneIds.map { paneId in
                    (paneId.id, workspace.bonsplitController.tabs(inPane: paneId).map(\.id))
                }
            ) == tabIdsByPaneAfterRetirement,
            message
        )
        #expect(manager.tabs.isEmpty, message)
    }

    private func makeMainWindow(id: UUID) -> NonDestructiveCloseWindow {
        let window = NonDestructiveCloseWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.identifier = NSUserInterfaceItemIdentifier("cmdr.main.\(id.uuidString)")
        return window
    }

    @Test("Finalized manager rejects startup workspace recovery")
    func finalizedManagerRejectsStartupWorkspaceRecovery() throws {
        let manager = TabManager()
        let workspace = try #require(manager.selectedWorkspace)
        let terminalPanel = try #require(workspace.focusedTerminalPanel)
        defer {
            workspace.teardownAllPanels()
            workspace.teardownRemoteConnection()
        }

        manager.finalizeAllWorkspacesForWindowClose()

        #expect(!manager.recoverEmptyWorkspaceAfterStartupIfNeeded())
        #expect(manager.tabs.isEmpty)
        #expect(GhosttyApp.terminalSurfaceRegistry.surface(id: terminalPanel.id) == nil)
    }


    @Test("Finalized manager rejects late workspace acquisition")
    func finalizedManagerRejectsLateWorkspaceAcquisition() throws {
        let manager = TabManager()
        let workspace = try #require(manager.selectedWorkspace)
        let terminalPanel = try #require(workspace.focusedTerminalPanel)
        defer {
            workspace.teardownAllPanels()
            workspace.teardownRemoteConnection()
        }

        manager.finalizeAllWorkspacesForWindowClose()
        let registryIdsAfterFinalization = Set(
            GhosttyApp.terminalSurfaceRegistry.allSurfaces().map(\.id)
        )
        var acquisitionExecuted = false

        let lateWorkspace = manager.acquireWorkspaceIfActive {
            acquisitionExecuted = true
            return manager.addWorkspace(initialTerminalCommand: "/usr/bin/true")
        }

        #expect(!acquisitionExecuted)
        #expect(lateWorkspace.map { _ in true } == nil)
        #expect(manager.tabs.isEmpty)
        #expect(GhosttyApp.terminalSurfaceRegistry.surface(id: terminalPanel.id) == nil)
        #expect(Set(GhosttyApp.terminalSurfaceRegistry.allSurfaces().map(\.id)) == registryIdsAfterFinalization)
    }

    @Test("Finalized manager rejects guarded direct workspace creation")
    func finalizedManagerRejectsGuardedDirectWorkspaceCreation() throws {
        let manager = TabManager()
        let workspace = try #require(manager.selectedWorkspace)
        defer {
            workspace.teardownAllPanels()
            workspace.teardownRemoteConnection()
        }

        manager.finalizeAllWorkspacesForWindowClose()
        let registryIdsAfterFinalization = Set(
            GhosttyApp.terminalSurfaceRegistry.allSurfaces().map(\.id)
        )

        let lateWorkspace = manager.addWorkspaceIfActive(
            initialTerminalCommand: "/usr/bin/true"
        )
        defer {
            lateWorkspace?.teardownAllPanels()
            lateWorkspace?.teardownRemoteConnection()
        }

        #expect(lateWorkspace == nil)
        #expect(manager.tabs.isEmpty)
        #expect(Set(GhosttyApp.terminalSurfaceRegistry.allSurfaces().map(\.id)) == registryIdsAfterFinalization)
    }

    @Test("Retired workspace rejects late terminal surface acquisition")
    func retiredWorkspaceRejectsLateTerminalSurfaceAcquisition() throws {
        let manager = TabManager()
        let workspace = try #require(manager.selectedWorkspace)
        let terminalPanel = try #require(workspace.focusedTerminalPanel)
        let paneId = try #require(
            workspace.bonsplitController.focusedPaneId ?? workspace.bonsplitController.allPaneIds.first
        )
        defer {
            workspace.teardownAllPanels()
            workspace.teardownRemoteConnection()
        }

        manager.finalizeAllWorkspacesForWindowClose()
        let registryIdsAfterFinalization = Set(
            GhosttyApp.terminalSurfaceRegistry.allSurfaces().map(\.id)
        )

        let latePanel = workspace.newTerminalSurface(
            inPane: paneId,
            initialCommand: "/usr/bin/true"
        )

        #expect(workspace.isRetiredFromOwningTabManager)
        #expect(latePanel == nil)
        #expect(workspace.panels.isEmpty)
        #expect(manager.tabs.isEmpty)
        #expect(GhosttyApp.terminalSurfaceRegistry.surface(id: terminalPanel.id) == nil)
        #expect(Set(GhosttyApp.terminalSurfaceRegistry.allSurfaces().map(\.id)) == registryIdsAfterFinalization)
    }

    @Test("Retired workspace rejects late non-terminal surface creation")
    func retiredWorkspaceRejectsLateNonTerminalSurfaceCreation() throws {
        try expectRetiredWorkspaceRejectsPanelCreation(named: "newBrowserSurface") { workspace, paneId in
            workspace.newBrowserSurface(
                inPane: paneId,
                url: URL(string: "https://example.com/retired-workspace"),
                focus: false,
                creationPolicy: .restoration
            )?.id
        }
        try expectRetiredWorkspaceRejectsPanelCreation(named: "newMarkdownSurface") { workspace, paneId in
            workspace.newMarkdownSurface(
                inPane: paneId,
                filePath: "/tmp/cmdr-retired-workspace.md",
                focus: false
            )?.id
        }
        try expectRetiredWorkspaceRejectsPanelCreation(named: "newProjectSurface") { workspace, paneId in
            workspace.newProjectSurface(
                inPane: paneId,
                projectPath: "/tmp/cmdr-retired-workspace.xcodeproj",
                focus: false
            )?.id
        }
        try expectRetiredWorkspaceRejectsPanelCreation(named: "newFilePreviewSurface") { workspace, paneId in
            workspace.newFilePreviewSurface(
                inPane: paneId,
                filePath: "/tmp/cmdr-retired-workspace.txt",
                focus: false
            )?.id
        }
        try expectRetiredWorkspaceRejectsPanelCreation(named: "newRightSidebarToolSurface") { workspace, paneId in
            workspace.newRightSidebarToolSurface(
                inPane: paneId,
                mode: .files,
                focus: false
            )?.id
        }
        try expectRetiredWorkspaceRejectsPanelCreation(named: "newAgentSessionSurface") { workspace, paneId in
            workspace.newAgentSessionSurface(
                inPane: paneId,
                rendererKind: .react,
                focus: false
            )?.id
        }
        try expectRetiredWorkspaceRejectsPanelCreation(named: "newSimulatorSurface") { workspace, paneId in
            workspace.newSimulatorSurface(
                inPane: paneId,
                focus: false,
                restoringSession: true
            )?.id
        }
        try expectRetiredWorkspaceRejectsPanelCreation(named: "openFileSurfaces") { workspace, paneId in
            workspace.openFileSurfaces(
                inPane: paneId,
                filePaths: [
                    "/tmp/cmdr-retired-workspace-open.md",
                    "/tmp/cmdr-retired-workspace-open.txt",
                    "/tmp/cmdr-retired-workspace-open.xcodeproj",
                ],
                focus: false
            ).first?.id
        }
        try expectRetiredWorkspaceRejectsPanelCreation(named: "splitPaneWithMarkdown") { workspace, paneId in
            workspace.splitPaneWithMarkdown(
                targetPane: paneId,
                orientation: .horizontal,
                insertFirst: false,
                filePath: "/tmp/cmdr-retired-workspace-split.md"
            )?.id
        }
        try expectRetiredWorkspaceRejectsPanelCreation(named: "splitPaneWithFilePreview") { workspace, paneId in
            workspace.splitPaneWithFilePreview(
                targetPane: paneId,
                orientation: .horizontal,
                insertFirst: false,
                filePath: "/tmp/cmdr-retired-workspace-split.txt"
            )?.id
        }
    }

    @Test("Retired workspace rejects direct split and mirror surface creation")
    func retiredWorkspaceRejectsDirectSplitAndMirrorSurfaceCreation() throws {
        try expectRetiredWorkspaceRejectsPanelCreation(named: "splitPaneWithNewTerminal") { workspace, paneId in
            workspace.splitPaneWithNewTerminal(
                targetPane: paneId,
                orientation: .horizontal,
                insertFirst: false,
                workingDirectory: nil,
                initialInput: nil
            )?.id
        }
        try expectRetiredWorkspaceRejectsPanelCreation(named: "addRemoteTmuxDisplayPane") { workspace, _ in
            workspace.addRemoteTmuxDisplayPane(
                remotePaneId: 42,
                focus: false,
                onInput: { _ in }
            )?.id
        }
        try expectRetiredWorkspaceRejectsPanelCreation(named: "bonsplitController.splitPane") { workspace, paneId in
            workspace.bonsplitController.splitPane(
                paneId,
                orientation: .horizontal,
                withTab: nil
            )?.id
        }
    }

    @Test("Retired workspace permanently rejects retained Dock surface creation")
    func retiredWorkspacePermanentlyRejectsRetainedDockSurfaceCreation() throws {
        let manager = TabManager()
        let workspace = try #require(manager.selectedWorkspace)
        let dock = workspace.requiredDockSplitForTesting
        let paneId = try #require(
            dock.bonsplitController.focusedPaneId ?? dock.bonsplitController.allPaneIds.first
        )
        defer {
            dock.closeAllPanels()
            workspace.teardownAllPanels()
            workspace.teardownRemoteConnection()
        }

        manager.finalizeAllWorkspacesForWindowClose()
        let registryIdsAfterFinalization = Set(
            GhosttyApp.terminalSurfaceRegistry.allSurfaces().map(\.id)
        )

        let latePanelId = dock.newSurface(
            kind: .terminal,
            inPane: paneId,
            command: "/usr/bin/true",
            focus: false
        )

        #expect(dock.isRetired)
        #expect(latePanelId == nil)
        #expect(dock.panels.isEmpty)
        #expect(Set(GhosttyApp.terminalSurfaceRegistry.allSurfaces().map(\.id)) == registryIdsAfterFinalization)
    }


    @Test("Retired workspace rejects detached remote tmux mirror panel factory")
    func retiredWorkspaceRejectsDetachedRemoteTmuxMirrorPanelFactory() throws {
        let manager = TabManager()
        let workspace = try #require(manager.selectedWorkspace)
        defer {
            workspace.teardownAllPanels()
            workspace.teardownRemoteConnection()
        }

        manager.finalizeAllWorkspacesForWindowClose()
        let registryIdsAfterFinalization = Set(
            GhosttyApp.terminalSurfaceRegistry.allSurfaces().map(\.id)
        )

        let latePanel: TerminalPanel? = workspace.makeRemoteTmuxPanePanel(onInput: { _ in })
        defer { latePanel?.close() }

        #expect(latePanel == nil)
        #expect(Set(GhosttyApp.terminalSurfaceRegistry.allSurfaces().map(\.id)) == registryIdsAfterFinalization)
    }






}

@MainActor
@Suite("Final close routing regressions", .serialized)
struct FinalCloseRoutingRegressionTests {
    private func makeMainWindow(id: UUID) -> NonDestructiveCloseWindow {
        let window = NonDestructiveCloseWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.identifier = NSUserInterfaceItemIdentifier("cmdr.main.\(id.uuidString)")
        return window
    }


    @Test("Tab close commits a windowless registered owner without closing a same-ID duplicate")
    func tabCloseCommitsWindowlessRegisteredOwnerWithoutClosingDuplicate() throws {
        _ = NSApplication.shared
        let previousAppDelegate = AppDelegate.shared
        let app = AppDelegate()
        AppDelegate.shared = app
        defer {
            TerminalController.shared.setActiveTabManager(nil)
            AppDelegate.shared = previousAppDelegate
        }

        let windowId = UUID()
        let duplicateWindow = makeMainWindow(id: windowId)
        let manager = TabManager()
        let workspace = try #require(manager.selectedWorkspace)
        let terminalPanel = try #require(workspace.focusedTerminalPanel)
        app.registerMainWindowContextForTesting(windowId: windowId, tabManager: manager)
        defer {
            app.unregisterMainWindowContextForTesting(windowId: windowId)
            if !manager.isFinalizedForWindowClose {
                manager.finalizeAllWorkspacesForWindowClose()
            }
            workspace.teardownAllPanels()
            workspace.teardownRemoteConnection()
            duplicateWindow.orderOut(nil)
        }
        duplicateWindow.makeKeyAndOrderFront(nil)

        app.closeMainWindowContainingTabId(workspace.id, recordHistory: false)

        #expect(duplicateWindow.closeCallCount == 0)
        #expect(manager.isFinalizedForWindowClose)
        #expect(manager.tabs.isEmpty)
        #expect(workspace.isRetiredFromOwningTabManager)
        #expect(app.mainWindowContexts.values.contains { $0.windowId == windowId } == false)
        #expect(GhosttyApp.terminalSurfaceRegistry.surface(id: terminalPanel.id) == nil)
#if DEBUG
        #expect(!app.isClosedWindowHistorySuppressedForTesting(windowId: windowId))
#endif
    }





}

@MainActor
@Suite("Main window key observation ownership", .serialized)
struct MainWindowKeyObservationOwnershipTests {
    private func makeMainWindow(id: UUID) -> NonDestructiveCloseWindow {
        let window = NonDestructiveCloseWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.identifier = NSUserInterfaceItemIdentifier("cmdr.main.\(id.uuidString)")
        return window
    }




}

@MainActor
@Suite("Workspace process-wide observer retirement", .serialized)
struct WorkspaceProcessWideObserverRetirementTests {

    @Test("Retirement rejects queued and future feature flag publications")
    func retirementRejectsQueuedAndFutureFeatureFlagPublications() async throws {
        try await AppContextSerialGate.withExclusiveAppContext {
            let manager = TabManager()
            let workspace = try #require(manager.selectedWorkspace)
            defer {
                if !manager.isFinalizedForWindowClose {
                    manager.finalizeAllWorkspacesForWindowClose()
                }
                workspace.teardownAllPanels()
                workspace.teardownRemoteConnection()
            }

            workspace.applySurfaceTabBarButtons(
                [.newTerminal],
                sourcePath: nil,
                globalConfigPath: "/tmp/cmdr-test-global-config.json",
                terminalCommandSourcePaths: [:],
                workspaceCommands: [:]
            )
            #expect(!workspace.bonsplitController.configuration.appearance.splitButtons.isEmpty)

            var configuration = workspace.bonsplitController.configuration
            configuration.appearance.splitButtons = []
            workspace.bonsplitController.configuration = configuration
            NotificationCenter.default.post(
                name: .cmdrFeatureFlagsDidChange,
                object: CmdrFeatureFlags.shared
            )
            await drainMainActorQueue()
            #expect(!workspace.bonsplitController.configuration.appearance.splitButtons.isEmpty)

            configuration = workspace.bonsplitController.configuration
            configuration.appearance.splitButtons = []
            workspace.bonsplitController.configuration = configuration

            // Queue one final refresh, then retire before its MainActor task can
            // mutate a workspace whose window has already closed.
            NotificationCenter.default.post(
                name: .cmdrFeatureFlagsDidChange,
                object: CmdrFeatureFlags.shared
            )
            workspace.retireFromOwningTabManager()
            await drainMainActorQueue()
            #expect(workspace.bonsplitController.configuration.appearance.splitButtons.isEmpty)

            for _ in 0..<3 {
                NotificationCenter.default.post(
                    name: .cmdrFeatureFlagsDidChange,
                    object: CmdrFeatureFlags.shared
                )
            }
            await drainMainActorQueue()
            #expect(workspace.bonsplitController.configuration.appearance.splitButtons.isEmpty)
        }
    }

    private func drainMainActorQueue() async {
        await Task.yield()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async {
                continuation.resume()
            }
        }
        await Task.yield()
    }
}

@MainActor
@Suite("Window zombie regressions", .serialized)
struct WindowZombieRegressionTests {
    @Test("SwiftUI window state does not own its native window")
    func swiftUIWindowStateDoesNotOwnItsNativeWindow() {
        weak var releasedWindow: NSWindow?
        var reference: WeakWindowReference?

        autoreleasepool {
            var window: NSWindow? = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 500, height: 320),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            releasedWindow = window
            reference = WeakWindowReference(window)
            window = nil
        }

        #expect(reference?.window == nil)
        #expect(releasedWindow == nil)
    }

    @Test("Closed Settings window is fully retired")
    func closedSettingsWindowIsFullyRetired() async {
        _ = NSApplication.shared
        closeSettingsWindows()
        defer { closeSettingsWindows() }

        var closingWindowNumber: Int?
        weak var releasedWindow: NSWindow?
        weak var releasedController: NSWindowController?
        weak var releasedContentView: NSView?
        autoreleasepool {
            let presenter = SettingsWindowPresenter()
            presenter.show()
            var closingWindow = settingsWindow()
            #expect(closingWindow != nil)
            guard closingWindow != nil else { return }
            closingWindowNumber = closingWindow?.windowNumber
            releasedWindow = closingWindow
            releasedController = closingWindow?.windowController
            releasedContentView = closingWindow?.contentView
            #expect(releasedController != nil)
            #expect(releasedContentView != nil)
            closingWindow?.close()
            closingWindow = nil
        }
        let didRetireWindow = await settleWindowLifecycle {
            let ownedGraphReleased = releasedController == nil
                && releasedContentView == nil
                && (closingWindowNumber.map { !isWindowServerWindowAlive($0) } ?? true)
            if Self.appKitAutoreleasesClosedWindowsIntoTestHostPool {
                return ownedGraphReleased
            }
            return ownedGraphReleased && releasedWindow == nil
        }

        #expect(didRetireWindow)
        #expect(releasedController == nil)
        #expect(releasedContentView == nil)
        #expect(releasedWindow?.contentViewController == nil)
        #expect(releasedWindow?.contentView == nil)
        #expect(releasedWindow?.delegate == nil)
        #expect(releasedWindow?.isVisible != true)
        #expect(settingsWindow() == nil)
        if !Self.appKitAutoreleasesClosedWindowsIntoTestHostPool {
            #expect(releasedWindow == nil)
        }
        #expect(closingWindowNumber != nil)
        if let closingWindowNumber {
            #expect(!isWindowServerWindowAlive(closingWindowNumber))
        }
    }

    @Test("Closed detached main window is fully retired")
    func closedDetachedMainWindowIsFullyRetired() async {
        _ = NSApplication.shared
        let previousAppDelegate = AppDelegate.shared
        let app = AppDelegate()
        AppDelegate.shared = app
        let previousConfirmationHandler = app.debugCloseMainWindowConfirmationHandler
        app.debugCloseMainWindowConfirmationHandler = { _ in true }
        var survivorWindowId: UUID?
        weak var releasedWindow: NSWindow?
        defer {
            if let leakedWindow = releasedWindow {
                leakedWindow.windowController?.window = nil
                leakedWindow.delegate = nil
                leakedWindow.contentViewController = nil
                leakedWindow.contentView = nil
                leakedWindow.orderOut(nil)
            }
            if let survivorWindowId,
               let survivor = app.windowForMainWindowId(survivorWindowId) {
                survivor.close()
            }
            app.debugCloseMainWindowConfirmationHandler = previousConfirmationHandler
            TerminalController.shared.setActiveTabManager(nil)
            AppDelegate.shared = previousAppDelegate
        }

        survivorWindowId = app.createMainWindow(shouldActivate: false)
        let closingWindowId = app.createMainWindow(shouldActivate: false)
        var closingWindow = app.windowForMainWindowId(closingWindowId)
        #expect(closingWindow != nil)
        guard closingWindow != nil else { return }
        let closingWindowNumber = closingWindow?.windowNumber
        releasedWindow = closingWindow
        weak var releasedController: NSWindowController?
        weak var releasedContentView: NSView?
        autoreleasepool {
            releasedController = closingWindow?.windowController
            releasedContentView = closingWindow?.contentView
        }
        #expect(releasedController != nil)
        #expect(releasedContentView != nil)

        autoreleasepool {
            closingWindow?.close()
            closingWindow = nil
        }
        let didRetireWindow = await settleWindowLifecycle {
            let ownedGraphReleased = releasedController == nil
                && releasedContentView == nil
                && (closingWindowNumber.map { !isWindowServerWindowAlive($0) } ?? true)
            if Self.appKitAutoreleasesClosedWindowsIntoTestHostPool {
                return ownedGraphReleased
            }
            return ownedGraphReleased && releasedWindow == nil
        }

        #expect(didRetireWindow)
        #expect(releasedController == nil)
        #expect(releasedContentView == nil)
        #expect(app.windowForMainWindowId(closingWindowId) == nil)
        #expect(releasedWindow?.windowController == nil)
        #expect(releasedWindow?.contentViewController == nil)
        #expect(releasedWindow?.contentView == nil)
        #expect(releasedWindow?.delegate == nil)
        #expect(releasedWindow?.isVisible != true)
        if !Self.appKitAutoreleasesClosedWindowsIntoTestHostPool {
            #expect(releasedWindow == nil)
        }
        #expect(closingWindowNumber != nil)
        if let closingWindowNumber {
            #expect(!isWindowServerWindowAlive(closingWindowNumber))
        }
    }

    @Test("Committed close preserves the controller release callback")
    func committedClosePreservesControllerReleaseCallback() async throws {
        _ = NSApplication.shared
        let previousAppDelegate = AppDelegate.shared
        let app = AppDelegate()
        AppDelegate.shared = app
        let previousConfirmationHandler = app.debugCloseMainWindowConfirmationHandler
        app.debugCloseMainWindowConfirmationHandler = { _ in true }
        var survivorWindowId: UUID?
        defer {
            if let survivorWindowId,
               let survivor = app.windowForMainWindowId(survivorWindowId) {
                survivor.close()
            }
            app.debugCloseMainWindowConfirmationHandler = previousConfirmationHandler
            TerminalController.shared.setActiveTabManager(nil)
            AppDelegate.shared = previousAppDelegate
        }

        survivorWindowId = app.createMainWindow(shouldActivate: false)
        let closingWindowId = app.createMainWindow(shouldActivate: false)
        let retainedWindow = try #require(app.windowForMainWindowId(closingWindowId))
        defer {
            retainedWindow.delegate = nil
            retainedWindow.contentViewController = nil
            retainedWindow.contentView = nil
            retainedWindow.orderOut(nil)
        }

        #expect(app.commitMainWindowClose(retainedWindow))
        #expect(retainedWindow.contentView != nil)
        retainedWindow.close()

        let didReleaseGraph = await settleWindowLifecycle {
            retainedWindow.windowController == nil
                && retainedWindow.contentViewController == nil
                && retainedWindow.contentView == nil
        }
        #expect(didReleaseGraph)
    }

    private func settingsWindow() -> NSWindow? {
        NSApp.windows.first {
            $0.identifier?.rawValue == "cmdr.settings" && $0.isVisible
        }
    }

    private func closeSettingsWindows() {
        for window in NSApp.windows where window.identifier?.rawValue == "cmdr.settings" {
            window.orderOut(nil)
            window.identifier = nil
            window.close()
        }
    }

    /// Whether AppKit can keep a closed window object alive in the test host
    /// after every owner has released it.
    ///
    /// macOS 27's AppKit reads its window list through weak references that
    /// retain and autorelease each live window: `-[NSApplication windows]`
    /// (`_copyWindows` over an `NSConcretePointerArray`), the window cache
    /// behind window-space notifications (`_findWindowUsingCache:`), and the
    /// gesture routing that `nextEventMatchingMask:` runs on every event fetch.
    /// In the app host, XCTest's `XCTWaiter` spins the run loop for the whole
    /// Swift Testing run without draining its autorelease pool, so a closed
    /// window that is still alive for even one run-loop turn collects pool
    /// entries there and outlives the test. Tracing every retain, release and
    /// autorelease of the closed main window on macOS 27.0.1 left no owner
    /// outside autorelease pools, and the same window is freed within a
    /// second on macOS 26. NSApplication drains its pool after every event,
    /// so the app itself frees the window.
    ///
    /// On these systems the tests assert that everything cmdr owns for the
    /// window is released instead. Older systems keep the strict check, which
    /// also catches a cmdr reference to the bare window.
    private static var appKitAutoreleasesClosedWindowsIntoTestHostPool: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0)
        )
    }

    private func settleWindowLifecycle(
        until condition: () async -> Bool
    ) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(2))
        while !(await condition()) {
            guard clock.now < deadline else { return false }
            await Task.yield()
            try? await clock.sleep(for: .milliseconds(50))
        }
        return true
    }

    private func isWindowServerWindowAlive(_ windowNumber: Int) -> Bool {
        guard let windows = CGWindowListCopyWindowInfo(
            .optionIncludingWindow,
            CGWindowID(windowNumber)
        ) as? [[CFString: Any]] else {
            return false
        }
        return !windows.isEmpty
    }
}
