import CmdrWorkspaces
import Darwin
import CmdrCore
import XCTest
import CmdrTerminal

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@MainActor
final class TabManagerSessionSnapshotTests: XCTestCase {
    override func setUp() {
        super.setUp()
    }

    /// Managers this test created. Their terminal shells are killed and their
    /// workspaces closed in tearDown, so native surface frees finish now
    /// instead of waiting out Ghostty's 12 s SIGHUP grace in a later suite.
    private var createdManagers: [TabManager] = []

    override func tearDown() {
        for manager in createdManagers {
            manager.closeWorkspacesForTesting()
        }
        createdManagers.removeAll()
        super.tearDown()
    }

    /// Creates a TabManager that tearDown closes.
    private func makeTabManager() -> TabManager {
        track(TabManager())
    }

    /// Registers a TabManager for tearDown to close.
    private func track(_ manager: TabManager) -> TabManager {
        createdManagers.append(manager)
        return manager
    }

    private func reserveRemoteRestoreSocket() -> String {
        TerminalController.shared.stop(cleanupDiscoveryState: true)
        let requestedPath = "/tmp/cmdr-restore-\(UUID().uuidString).sock"
        let reservedPath = TerminalController.shared.reserveStartupSocketPath(requestedPath)
        XCTAssertEqual(TerminalController.shared.currentSocketPathForRemoteRestore(), reservedPath)
        return reservedPath
    }

    private func cleanupRemoteRestoreSocket(_ path: String) {
        TerminalController.shared.stop(cleanupDiscoveryState: true)
        try? FileManager.default.removeItem(atPath: path)
        try? FileManager.default.removeItem(atPath: path + ".lock")
    }

    func testSessionSnapshotSerializesWorkspacesAndRestoreRebuildsSelection() {
        let manager = makeTabManager()
        guard let firstWorkspace = manager.selectedWorkspace else {
            XCTFail("Expected initial workspace")
            return
        }
        firstWorkspace.setCustomTitle("First")

        let secondWorkspace = manager.addWorkspace(select: true)
        secondWorkspace.setCustomTitle("Second")
        XCTAssertEqual(manager.tabs.count, 2)
        XCTAssertEqual(manager.selectedTabId, secondWorkspace.id)

        let snapshot = manager.sessionSnapshot(includeScrollback: false)
        XCTAssertEqual(snapshot.workspaces.count, 2)
        XCTAssertEqual(snapshot.selectedWorkspaceIndex, 1)

        let restored = makeTabManager()
        restored.restoreSessionSnapshot(snapshot)

        XCTAssertEqual(restored.tabs.count, 2)
        XCTAssertEqual(restored.selectedTabId, restored.tabs[1].id)
        XCTAssertEqual(restored.tabs[0].customTitle, "First")
        XCTAssertEqual(restored.tabs[1].customTitle, "Second")
    }

    func testRestoreSessionSnapshotPreservesPersistedWorkspaceIdsAndOrder() throws {
        let manager = makeTabManager()
        let firstWorkspace = try XCTUnwrap(manager.selectedWorkspace)
        firstWorkspace.setCustomTitle("Issue 8664 Alpha")
        firstWorkspace.currentDirectory = "/tmp/cmdr-issue-8664-alpha"

        let secondWorkspace = manager.addWorkspace(
            title: "Issue 8664 Beta",
            workingDirectory: "/tmp/cmdr-issue-8664-beta",
            select: true
        )
        let thirdWorkspace = manager.addWorkspace(
            title: "Issue 8664 Gamma",
            workingDirectory: "/tmp/cmdr-issue-8664-gamma",
            select: true
        )
        manager.selectWorkspace(secondWorkspace)

        let snapshot = manager.sessionSnapshot(includeScrollback: false)
        let persistedWorkspaceIds = try snapshot.workspaces.map { try XCTUnwrap($0.workspaceId) }
        let persistedTitles = snapshot.workspaces.map(\.customTitle)
        let persistedDirectories = snapshot.workspaces.map(\.currentDirectory)
        XCTAssertEqual(persistedWorkspaceIds, [firstWorkspace.id, secondWorkspace.id, thirdWorkspace.id])
        XCTAssertEqual(snapshot.selectedWorkspaceIndex, 1)

        for workspace in manager.tabs {
            workspace.teardownAllPanels()
        }

        let restored = makeTabManager()
        restored.restoreSessionSnapshot(snapshot)

        XCTAssertEqual(restored.tabs.map(\.id), persistedWorkspaceIds)
        XCTAssertEqual(restored.tabs.map(\.customTitle), persistedTitles)
        XCTAssertEqual(restored.tabs.map(\.currentDirectory), persistedDirectories)
        XCTAssertEqual(restored.selectedTabId, secondWorkspace.id)
    }

    func testRestoreSessionSnapshotIgnoresDuplicatePanelIDs() throws {
        let panelID = UUID()
        var workspace = Self.localWorkspaceSnapshot(title: "Duplicate panels", panelId: panelID)
        workspace.panels.append(Self.terminalPanelSnapshot(id: panelID))
        workspace.layout = .pane(SessionPaneLayoutSnapshot(
            panelIds: [panelID, panelID],
            selectedPanelId: panelID
        ))

        let restored = makeTabManager()
        restored.restoreSessionSnapshot(SessionTabManagerSnapshot(
            selectedWorkspaceIndex: 0,
            workspaces: [workspace]
        ))

        let restoredWorkspace = try XCTUnwrap(restored.tabs.first)
        XCTAssertEqual(restoredWorkspace.panels.count, 1)
    }

    func testFocusHistoryBackFallsBackWhenRecordedPanelWasClosed() throws {
        let manager = makeTabManager()
        let firstWorkspace = try XCTUnwrap(manager.selectedWorkspace)
        let pane = try XCTUnwrap(firstWorkspace.bonsplitController.allPaneIds.first)
        let closedPanelId = try XCTUnwrap(firstWorkspace.focusedPanelId)
        let fallbackPanelId = try XCTUnwrap(firstWorkspace.newTerminalSurface(inPane: pane, focus: true)?.id)

        firstWorkspace.focusPanel(closedPanelId)
        let secondWorkspace = manager.addWorkspace(select: true)
        _ = firstWorkspace.closePanel(closedPanelId, force: true)

        XCTAssertEqual(manager.selectedTabId, secondWorkspace.id)
        XCTAssertTrue(manager.canNavigateBack)

        manager.navigateBack()

        XCTAssertEqual(manager.selectedTabId, firstWorkspace.id)
        XCTAssertEqual(firstWorkspace.focusedPanelId, fallbackPanelId)
        XCTAssertNil(firstWorkspace.panels[closedPanelId])
    }

    func testFocusHistoryFallbackKeepsForwardStackAfterQueuedSelectionFocus() throws {
        let manager = makeTabManager()
        let firstWorkspace = try XCTUnwrap(manager.selectedWorkspace)
        let pane = try XCTUnwrap(firstWorkspace.bonsplitController.allPaneIds.first)
        let closedPanelId = try XCTUnwrap(firstWorkspace.focusedPanelId)
        let fallbackPanelId = try XCTUnwrap(firstWorkspace.newTerminalSurface(inPane: pane, focus: true)?.id)

        firstWorkspace.focusPanel(closedPanelId)
        let secondWorkspace = manager.addWorkspace(select: true)
        _ = firstWorkspace.closePanel(closedPanelId, force: true)

        manager.navigateBack()
        drainMainQueue()

        XCTAssertEqual(manager.selectedTabId, firstWorkspace.id)
        XCTAssertEqual(firstWorkspace.focusedPanelId, fallbackPanelId)
        XCTAssertTrue(manager.canNavigateForward)

        manager.navigateForward()

        XCTAssertEqual(manager.selectedTabId, secondWorkspace.id)
    }

    func testFocusHistoryRevisionInvalidatesWhenClosedWorkspaceChangesAvailability() throws {
        let manager = makeTabManager()
        let firstWorkspace = try XCTUnwrap(manager.selectedWorkspace)
        let secondWorkspace = manager.addWorkspace(select: true)
        XCTAssertEqual(manager.selectedTabId, secondWorkspace.id)
        XCTAssertTrue(manager.canNavigateBack)

        var notificationCount = 0
        let observer = NotificationCenter.default.addObserver(
            forName: .tabManagerFocusHistoryRevisionDidChange,
            object: manager,
            queue: nil
        ) { _ in
            notificationCount += 1
        }
        defer {
            NotificationCenter.default.removeObserver(observer)
        }
        let revision = manager.focusHistoryRevision

        manager.closeWorkspace(firstWorkspace)

        XCTAssertGreaterThan(manager.focusHistoryRevision, revision)
        XCTAssertGreaterThan(notificationCount, 0)
        XCTAssertFalse(manager.canNavigateBack)
    }

    func testFocusHistoryWorkspaceInvalidationPreservesForwardStackAfterBackNavigation() throws {
        let manager = makeTabManager()
        let firstWorkspace = try XCTUnwrap(manager.selectedWorkspace)
        let secondWorkspace = manager.addWorkspace(select: true)
        secondWorkspace.setCustomTitle("Second")

        manager.navigateBack()
        XCTAssertEqual(manager.selectedTabId, firstWorkspace.id)
        XCTAssertTrue(manager.canNavigateForward)

        manager.invalidateFocusHistoryTarget(workspaceId: firstWorkspace.id, panelId: nil)

        XCTAssertFalse(manager.canNavigateBack)
        XCTAssertTrue(manager.canNavigateForward)
        XCTAssertEqual(
            manager.focusHistoryMenuSnapshot(direction: .forward).items.map(\.workspaceTitle),
            ["Second"]
        )

        manager.navigateForward()

        XCTAssertEqual(manager.selectedTabId, secondWorkspace.id)
    }

    func testFocusHistoryNavigatesBetweenFreshWorkspaces() throws {
        let manager = makeTabManager()
        let firstWorkspace = try XCTUnwrap(manager.selectedWorkspace)
        let secondWorkspace = manager.addWorkspace(select: true)

        XCTAssertEqual(manager.selectedTabId, secondWorkspace.id)
        XCTAssertTrue(manager.canNavigateBack)

        manager.navigateBack()

        XCTAssertEqual(manager.selectedTabId, firstWorkspace.id)
        XCTAssertTrue(manager.canNavigateForward)
        NotificationCenter.default.post(
            name: .ghosttyDidFocusSurface,
            object: nil,
            userInfo: [
                GhosttyNotificationKey.tabId: firstWorkspace.id,
                GhosttyNotificationKey.surfaceId: try XCTUnwrap(firstWorkspace.focusedPanelId),
            ]
        )
        drainMainQueue()
        XCTAssertTrue(manager.canNavigateForward)

        manager.navigateForward()

        XCTAssertEqual(manager.selectedTabId, secondWorkspace.id)
    }

    func testFocusHistoryRevisionPostsMenuInvalidationNotification() {
        let manager = makeTabManager()
        var notificationCount = 0
        let observer = NotificationCenter.default.addObserver(
            forName: .tabManagerFocusHistoryRevisionDidChange,
            object: manager,
            queue: nil
        ) { _ in
            notificationCount += 1
        }
        defer {
            NotificationCenter.default.removeObserver(observer)
        }

        _ = manager.addWorkspace(select: true)

        XCTAssertGreaterThan(notificationCount, 0)
    }

    func testFocusHistoryNavigationNotificationSeesUpdatedDirectionState() throws {
        let manager = makeTabManager()
        let firstWorkspace = try XCTUnwrap(manager.selectedWorkspace)
        let secondWorkspace = manager.addWorkspace(select: true)
        XCTAssertEqual(manager.selectedTabId, secondWorkspace.id)
        XCTAssertTrue(manager.canNavigateBack)

        var observedCanNavigateForward = false
        let observer = NotificationCenter.default.addObserver(
            forName: .tabManagerFocusHistoryRevisionDidChange,
            object: manager,
            queue: nil
        ) { _ in
            observedCanNavigateForward = manager.canNavigateForward
        }
        defer {
            NotificationCenter.default.removeObserver(observer)
        }

        manager.navigateBack()

        XCTAssertEqual(manager.selectedTabId, firstWorkspace.id)
        XCTAssertTrue(observedCanNavigateForward)
    }

    func testFocusHistoryBackMenuSnapshotLimitsBackStack() throws {
        let manager = makeTabManager()
        let firstWorkspace = try XCTUnwrap(manager.selectedWorkspace)
        firstWorkspace.setCustomTitle("Workspace 0")

        for index in 1...14 {
            let workspace = manager.addWorkspace(select: true)
            workspace.setCustomTitle("Workspace \(index)")
        }

        let limitedSnapshot = manager.focusHistoryMenuSnapshot(direction: .back, maxItemCount: 5)

        XCTAssertTrue(limitedSnapshot.isLimited)
        XCTAssertEqual(limitedSnapshot.totalItemCount, 14)
        XCTAssertEqual(limitedSnapshot.items.count, 5)
        XCTAssertEqual(
            limitedSnapshot.items.map(\.workspaceTitle),
            ["Workspace 13", "Workspace 12", "Workspace 11", "Workspace 10", "Workspace 9"]
        )
        XCTAssertTrue(limitedSnapshot.items.allSatisfy { $0.position == .older })
        XCTAssertTrue(limitedSnapshot.items.allSatisfy(\.isNavigable))

        let fullSnapshot = manager.focusHistoryMenuSnapshot(direction: .back)
        XCTAssertFalse(fullSnapshot.isLimited)
        XCTAssertEqual(fullSnapshot.items.count, limitedSnapshot.totalItemCount)
    }

    func testFocusHistoryMenuSnapshotsSplitBackAndForwardStacks() throws {
        let manager = makeTabManager()
        let firstWorkspace = try XCTUnwrap(manager.selectedWorkspace)
        firstWorkspace.setCustomTitle("First")
        let secondWorkspace = manager.addWorkspace(select: true)
        secondWorkspace.setCustomTitle("Second")
        let thirdWorkspace = manager.addWorkspace(select: true)
        thirdWorkspace.setCustomTitle("Third")

        manager.navigateBack()

        XCTAssertEqual(manager.selectedTabId, secondWorkspace.id)

        let backSnapshot = manager.focusHistoryMenuSnapshot(direction: .back)
        XCTAssertEqual(backSnapshot.items.map(\.workspaceTitle), ["First"])
        XCTAssertEqual(backSnapshot.items.map(\.position), [.older])
        XCTAssertTrue(backSnapshot.items.allSatisfy(\.isNavigable))

        let forwardSnapshot = manager.focusHistoryMenuSnapshot(direction: .forward)
        XCTAssertEqual(forwardSnapshot.items.map(\.workspaceTitle), ["Third"])
        XCTAssertEqual(forwardSnapshot.items.map(\.position), [.newer])
        XCTAssertTrue(forwardSnapshot.items.allSatisfy(\.isNavigable))
    }

    func testFocusHistoryMenuItemNavigatesToSelectedEntry() throws {
        let manager = makeTabManager()
        let firstWorkspace = try XCTUnwrap(manager.selectedWorkspace)
        firstWorkspace.setCustomTitle("First")
        let secondWorkspace = manager.addWorkspace(select: true)
        secondWorkspace.setCustomTitle("Second")
        let thirdWorkspace = manager.addWorkspace(select: true)
        thirdWorkspace.setCustomTitle("Third")

        let snapshot = manager.focusHistoryMenuSnapshot(direction: .back)
        let firstItem = try XCTUnwrap(snapshot.items.first { $0.workspaceTitle == "First" })

        XCTAssertTrue(manager.navigateToFocusHistoryMenuItem(firstItem))
        XCTAssertEqual(manager.selectedTabId, firstWorkspace.id)

        let backSnapshot = manager.focusHistoryMenuSnapshot(direction: .back)
        XCTAssertTrue(backSnapshot.items.isEmpty)

        let forwardSnapshot = manager.focusHistoryMenuSnapshot(direction: .forward)
        XCTAssertEqual(forwardSnapshot.items.map(\.workspaceTitle), ["Second", "Third"])
    }


    func testFocusHistoryMenuSnapshotCarriesFocusedTimestamp() throws {
        let initialWorkspaceFocusedAt = Date(timeIntervalSince1970: 1_000)
        var now = initialWorkspaceFocusedAt
        let manager = track(TabManager(focusHistoryNow: { now }))

        now = Date(timeIntervalSince1970: 2_000)
        _ = manager.addWorkspace(select: true)
        // Focus records are written from the `.ghosttyDidFocusSurface` broadcast, which
        // `FocusSurfaceBroadcaster` always delivers on a later main-queue turn. Let both the
        // initial and the added workspace's focus land before snapshotting.
        drainMainQueue()

        let snapshot = manager.focusHistoryMenuSnapshot(direction: .back)
        let item = try XCTUnwrap(snapshot.items.first)

        // A `.back` snapshot lists where focus would return to, so its first item carries the
        // timestamp recorded for the initial workspace rather than the later workspace.
        XCTAssertEqual(item.focusedAt, initialWorkspaceFocusedAt)
    }


    func testReopenClosedPanelRestoresUnreadIndicator() throws {
        let manager = makeTabManager()
        let workspace = try XCTUnwrap(manager.selectedWorkspace)
        let pane = try XCTUnwrap(workspace.bonsplitController.allPaneIds.first)
        let panelId = try XCTUnwrap(workspace.newTerminalSurface(inPane: pane, focus: true)?.id)
        workspace.setPanelCustomTitle(panelId: panelId, title: "Unread Tab")
        workspace.restorePanelUnreadIndicator(panelId)

        workspace.markCloseHistoryEligible(panelId: panelId)
        XCTAssertTrue(workspace.closePanel(panelId, force: true))
        drainMainQueue()
        XCTAssertNil(workspace.panels[panelId])

        XCTAssertTrue(manager.reopenMostRecentlyClosedItem())
        let restoredPanelId = try XCTUnwrap(
            workspace.panelCustomTitles.first(where: { $0.value == "Unread Tab" })?.key
        )

        XCTAssertTrue(workspace.hasRestoredUnreadIndicator(panelId: restoredPanelId))
    }

    func testReopenClosedPanelRestoresManualUnreadState() throws {
        let manager = makeTabManager()
        let workspace = try XCTUnwrap(manager.selectedWorkspace)
        let pane = try XCTUnwrap(workspace.bonsplitController.allPaneIds.first)
        let panelId = try XCTUnwrap(workspace.newTerminalSurface(inPane: pane, focus: true)?.id)
        workspace.setPanelCustomTitle(panelId: panelId, title: "Manual Unread Tab")
        workspace.markPanelUnread(panelId)

        workspace.markCloseHistoryEligible(panelId: panelId)
        XCTAssertTrue(workspace.closePanel(panelId, force: true))
        drainMainQueue()

        XCTAssertTrue(manager.reopenMostRecentlyClosedItem())
        let restoredPanelId = try XCTUnwrap(
            workspace.panelCustomTitles.first(where: { $0.value == "Manual Unread Tab" })?.key
        )

        XCTAssertTrue(workspace.manualUnreadPanelIds.contains(restoredPanelId))
    }

    func testReopenClosedPanelBackReturnsToPreviousWorkspaceFocus() throws {
        let manager = makeTabManager()
        let firstWorkspace = try XCTUnwrap(manager.selectedWorkspace)
        let secondWorkspace = manager.addWorkspace(select: false)
        let pane = try XCTUnwrap(secondWorkspace.bonsplitController.allPaneIds.first)
        let panelId = try XCTUnwrap(secondWorkspace.newTerminalSurface(inPane: pane, focus: true)?.id)

        secondWorkspace.markCloseHistoryEligible(panelId: panelId)
        XCTAssertTrue(secondWorkspace.closePanel(panelId, force: true))
        drainMainQueue()

        XCTAssertTrue(manager.reopenMostRecentlyClosedItem())
        XCTAssertEqual(manager.selectedTabId, secondWorkspace.id)
        XCTAssertTrue(manager.canNavigateBack)

        manager.navigateBack()

        XCTAssertEqual(manager.selectedTabId, firstWorkspace.id)
    }


    func testReopenClosedPanelPreservesForwardFocusHistoryBranch() throws {
        let manager = makeTabManager()
        let firstWorkspace = try XCTUnwrap(manager.selectedWorkspace)
        let secondWorkspace = manager.addWorkspace(select: true)

        manager.navigateBack()

        XCTAssertEqual(manager.selectedTabId, firstWorkspace.id)
        XCTAssertTrue(manager.canNavigateForward)

        let pane = try XCTUnwrap(firstWorkspace.bonsplitController.allPaneIds.first)
        let panelId = try XCTUnwrap(firstWorkspace.newTerminalSurface(inPane: pane, focus: false)?.id)

        firstWorkspace.markCloseHistoryEligible(panelId: panelId)
        XCTAssertTrue(firstWorkspace.closePanel(panelId, force: true))
        drainMainQueue()

        XCTAssertTrue(manager.reopenMostRecentlyClosedItem())
        XCTAssertTrue(manager.canNavigateForward)

        manager.navigateForward()

        XCTAssertEqual(manager.selectedTabId, secondWorkspace.id)
    }



    func testReopenClosedTerminalSplitFromClosedItemHistoryRestoresCollapsedPane() throws {
        let manager = makeTabManager()
        let workspace = try XCTUnwrap(manager.selectedWorkspace)
        let sourcePanelId = try XCTUnwrap(workspace.focusedPanelId)
        let splitTerminal = try XCTUnwrap(workspace.newTerminalSplit(
            from: sourcePanelId,
            orientation: .horizontal,
            focus: true
        ))
        workspace.setPanelCustomTitle(panelId: splitTerminal.id, title: "Restored Terminal Split")

        drainMainQueue()
        XCTAssertEqual(workspace.bonsplitController.allPaneIds.count, 2)

        workspace.markCloseHistoryEligible(panelId: splitTerminal.id)
        XCTAssertTrue(workspace.closePanel(splitTerminal.id, force: true))
        drainMainQueue()
        XCTAssertNil(workspace.panels[splitTerminal.id])
        XCTAssertEqual(workspace.bonsplitController.allPaneIds.count, 1)

        XCTAssertTrue(manager.reopenMostRecentlyClosedItem())
        drainMainQueue()

        XCTAssertEqual(workspace.bonsplitController.allPaneIds.count, 2)
        let restoredPanelId = try XCTUnwrap(
            workspace.panelCustomTitles.first(where: { $0.value == "Restored Terminal Split" })?.key
        )
        XCTAssertNotNil(workspace.paneId(forPanelId: restoredPanelId))
    }



    func testReopenClosedPanelsAfterWorkspaceRestoreRemapsStillClosedAnchors() throws {
        let manager = makeTabManager()
        let firstWorkspace = try XCTUnwrap(manager.selectedWorkspace)
        let secondWorkspace = manager.addWorkspace(select: true)
        secondWorkspace.setCustomTitle("Recovered Anchor Chain")
        let livePanelId = try XCTUnwrap(secondWorkspace.focusedPanelId)
        secondWorkspace.setPanelCustomTitle(panelId: livePanelId, title: "Live")
        let livePane = try XCTUnwrap(secondWorkspace.paneId(forPanelId: livePanelId))
        let wrongPanel = try XCTUnwrap(secondWorkspace.newTerminalSplit(
            from: livePanelId,
            orientation: .horizontal,
            focus: true
        ))
        secondWorkspace.setPanelCustomTitle(panelId: wrongPanel.id, title: "Wrong")
        let anchorPanelId = try XCTUnwrap(secondWorkspace.newTerminalSurface(
            inPane: livePane,
            focus: true
        )?.id)
        secondWorkspace.setPanelCustomTitle(panelId: anchorPanelId, title: "Anchor")
        let olderPanelId = try XCTUnwrap(secondWorkspace.newTerminalSurface(
            inPane: livePane,
            focus: true
        )?.id)
        secondWorkspace.setPanelCustomTitle(panelId: olderPanelId, title: "Older")

        secondWorkspace.markCloseHistoryEligible(panelId: olderPanelId)
        XCTAssertTrue(secondWorkspace.closePanel(olderPanelId, force: true))
        drainMainQueue()
        secondWorkspace.markCloseHistoryEligible(panelId: anchorPanelId)
        XCTAssertTrue(secondWorkspace.closePanel(anchorPanelId, force: true))
        drainMainQueue()
        XCTAssertEqual(secondWorkspace.bonsplitController.allPaneIds.count, 2)

        manager.closeWorkspace(secondWorkspace)
        XCTAssertEqual(manager.tabs.map(\.id), [firstWorkspace.id])

        XCTAssertTrue(manager.reopenMostRecentlyClosedItem())
        let restoredWorkspace = try XCTUnwrap(manager.selectedWorkspace)
        XCTAssertEqual(restoredWorkspace.customTitle, "Recovered Anchor Chain")
        let restoredLivePanelId = try XCTUnwrap(
            restoredWorkspace.panelCustomTitles.first(where: { $0.value == "Live" })?.key
        )
        let restoredWrongPanelId = try XCTUnwrap(
            restoredWorkspace.panelCustomTitles.first(where: { $0.value == "Wrong" })?.key
        )
        XCTAssertEqual(restoredWorkspace.bonsplitController.allPaneIds.count, 2)

        XCTAssertTrue(manager.reopenMostRecentlyClosedItem())
        drainMainQueue()
        let restoredAnchorPanelId = try XCTUnwrap(
            restoredWorkspace.panelCustomTitles.first(where: { $0.value == "Anchor" })?.key
        )
        let restoredAnchorPane = try XCTUnwrap(restoredWorkspace.paneId(forPanelId: restoredAnchorPanelId))
        let restoredLivePane = try XCTUnwrap(restoredWorkspace.paneId(forPanelId: restoredLivePanelId))
        let restoredWrongPane = try XCTUnwrap(restoredWorkspace.paneId(forPanelId: restoredWrongPanelId))
        XCTAssertEqual(restoredAnchorPane, restoredLivePane)
        XCTAssertNotEqual(restoredAnchorPane, restoredWrongPane)

        restoredWorkspace.focusPanel(restoredWrongPanelId)
        XCTAssertTrue(manager.reopenMostRecentlyClosedItem())
        drainMainQueue()
        let restoredOlderPanelId = try XCTUnwrap(
            restoredWorkspace.panelCustomTitles.first(where: { $0.value == "Older" })?.key
        )

        XCTAssertEqual(restoredWorkspace.paneId(forPanelId: restoredOlderPanelId), restoredAnchorPane)
        XCTAssertNotEqual(restoredWorkspace.paneId(forPanelId: restoredOlderPanelId), restoredWrongPane)
    }

    func testRemapClosedPanelHistoryAfterWindowRestoreUsesRestoredWorkspaceIds() throws {
        let originalAppDelegate = AppDelegate.shared
        AppDelegate.shared = nil
        defer {
            AppDelegate.shared = originalAppDelegate
        }

        let manager = makeTabManager()
        let workspace = try XCTUnwrap(manager.selectedWorkspace)
        workspace.setCustomTitle("Recovered Window Workspace")
        let pane = try XCTUnwrap(workspace.bonsplitController.allPaneIds.first)
        let closedPanelId = try XCTUnwrap(workspace.newTerminalSurface(inPane: pane, focus: true)?.id)
        workspace.setPanelCustomTitle(panelId: closedPanelId, title: "Closed Panel")

        workspace.markCloseHistoryEligible(panelId: closedPanelId)
        XCTAssertTrue(workspace.closePanel(closedPanelId, force: true))
        drainMainQueue()
        XCTAssertNil(workspace.panels[closedPanelId])

        let originalWorkspaceIds = manager.sessionSnapshotWorkspaceIds()
        let snapshot = manager.sessionSnapshot(includeScrollback: false)
        XCTAssertEqual(originalWorkspaceIds, [workspace.id])

        let restoredManager = makeTabManager()
        let restoredPanelIdsByWorkspaceIndex = restoredManager.restoreSessionSnapshot(snapshot)
        restoredManager.remapClosedPanelHistoryAfterWindowRestore(
            originalWorkspaceIds: originalWorkspaceIds,
            restoredPanelIdsByWorkspaceIndex: restoredPanelIdsByWorkspaceIndex
        )

        let restoredWorkspace = try XCTUnwrap(restoredManager.selectedWorkspace)
        XCTAssertEqual(restoredWorkspace.id, workspace.id)
        XCTAssertTrue(restoredManager.reopenMostRecentlyClosedItem())
        XCTAssertTrue(restoredWorkspace.panelCustomTitles.values.contains("Closed Panel"))
    }



    func testReopenClosedItemRestoresClosedWorkspaceSnapshot() throws {
        let manager = makeTabManager()
        let firstWorkspace = try XCTUnwrap(manager.selectedWorkspace)
        let secondWorkspace = manager.addWorkspace(select: true)
        secondWorkspace.setCustomTitle("Recovered")

        manager.closeWorkspace(secondWorkspace)

        XCTAssertEqual(manager.tabs.map(\.id), [firstWorkspace.id])
        XCTAssertTrue(manager.reopenMostRecentlyClosedItem())
        XCTAssertEqual(manager.tabs.count, 2)
        XCTAssertEqual(manager.selectedWorkspace?.customTitle, "Recovered")
    }

    func testReopenClosedWorkspaceBackReturnsToPreviousWorkspaceFocus() throws {
        let manager = makeTabManager()
        let firstWorkspace = try XCTUnwrap(manager.selectedWorkspace)
        let secondWorkspace = manager.addWorkspace(select: true)
        secondWorkspace.setCustomTitle("Recovered")

        manager.closeWorkspace(secondWorkspace)

        XCTAssertEqual(manager.selectedTabId, firstWorkspace.id)
        XCTAssertTrue(manager.reopenMostRecentlyClosedItem())
        XCTAssertEqual(manager.selectedWorkspace?.customTitle, "Recovered")
        XCTAssertTrue(manager.canNavigateBack)

        manager.navigateBack()

        XCTAssertEqual(manager.selectedTabId, firstWorkspace.id)
    }

























    /// An empty session snapshot (no restorable workspaces) now restores an
    /// empty window instead of fabricating a fallback workspace; the window
    /// stays open and the user creates the first workspace on demand
    /// (cmdr Issue #2).
    func testRestoreSessionSnapshotWithNoWorkspacesLeavesWindowEmpty() {
        let manager = makeTabManager()
        let emptySnapshot = SessionTabManagerSnapshot(
            selectedWorkspaceIndex: nil,
            workspaces: []
        )

        manager.restoreSessionSnapshot(emptySnapshot)

        XCTAssertTrue(
            manager.tabs.isEmpty,
            "An empty snapshot must restore an empty window, not a fallback workspace"
        )
        XCTAssertNil(manager.selectedTabId)
    }



    func testSessionSnapshotSkipsTemporaryDiffViewerBrowserPanels() throws {
        let workspace = try XCTUnwrap(makeTabManager().selectedWorkspace)
        let paneId = try XCTUnwrap(workspace.bonsplitController.allPaneIds.first)
        let url = try XCTUnwrap(URL(string: "\(CmdrDiffViewerURLSchemeHandler.scheme)://token/index.html"))
        _ = try XCTUnwrap(
            workspace.newBrowserSurface(
                inPane: paneId,
                url: url,
                focus: false,
                chromeVisibility: .hidden
            )
        )

        let snapshot = workspace.sessionSnapshot(includeScrollback: false)

        XCTAssertFalse(snapshot.panels.contains { $0.type == .browser })
    }


    func testSessionSnapshotSkipsCloudVMLoadingWorkspaces() {
        let manager = makeTabManager()
        let localWorkspace = manager.tabs[0]
        localWorkspace.setCustomTitle("Local")
        _ = manager.addWorkspace(
            title: "Cloud VM",
            initialSurface: .cloudVMLoading,
            inheritWorkingDirectory: false,
            select: true,
            autoWelcomeIfNeeded: false
        )

        let snapshot = manager.sessionSnapshot(includeScrollback: false)

        XCTAssertEqual(snapshot.workspaces.count, 1)
        XCTAssertEqual(snapshot.workspaces.first?.customTitle, "Local")
        XCTAssertEqual(snapshot.workspaces.first?.workspaceId, localWorkspace.id)
        XCTAssertNil(snapshot.selectedWorkspaceIndex)
    }






    func testWorkspaceSnapshotWithoutSurfaceProjectionsDecodesAndRestoresLocalOnly() throws {
        let legacy = Self.localWorkspaceSnapshot(title: "Local", panelId: UUID())
        let data = try JSONEncoder().encode(legacy)
        XCTAssertFalse(try XCTUnwrap(String(data: data, encoding: .utf8)).contains("surfaceProjections"))
        XCTAssertNil(try JSONDecoder().decode(SessionWorkspaceSnapshot.self, from: data).surfaceProjections)
    }



    func testRestoreSessionSnapshotRemintsDuplicatePersistedWorkspaceIds() throws {
        let duplicateWorkspaceId = UUID()
        var firstWorkspace = Self.localWorkspaceSnapshot(title: "First", panelId: UUID())
        var secondWorkspace = Self.localWorkspaceSnapshot(title: "Second", panelId: UUID())
        firstWorkspace.workspaceId = duplicateWorkspaceId
        secondWorkspace.workspaceId = duplicateWorkspaceId

        let restored = makeTabManager()
        restored.restoreSessionSnapshot(SessionTabManagerSnapshot(
            selectedWorkspaceIndex: 1,
            workspaces: [firstWorkspace, secondWorkspace]
        ))

        XCTAssertEqual(restored.tabs.map(\.customTitle), ["First", "Second"])
        XCTAssertEqual(restored.tabs.first?.id, duplicateWorkspaceId)
        XCTAssertNotEqual(restored.tabs.last?.id, duplicateWorkspaceId)
        XCTAssertEqual(Set(restored.tabs.map(\.id)).count, 2)
        XCTAssertEqual(restored.selectedTabId, restored.tabs.last?.id)
    }






    func testRemoteRelayAmbiguousTabIDAliasesPreferWorkspaceOnCollision() throws {
        let staleID = UUID()
        let restoredWorkspaceID = UUID()
        let restoredPanelID = UUID()
        let request: [String: Any] = [
            "id": "relay-ambiguous-alias-request",
            "method": "surface.report_tty",
            "params": [
                "workspace_id": staleID.uuidString,
                "surface_id": staleID.uuidString,
                "tab_id": staleID.uuidString,
                "tab_ids": [staleID.uuidString],
            ],
        ]
        let requestData = try JSONSerialization.data(withJSONObject: request, options: [])

        let rewrittenData = Workspace.rewriteRemoteRelayCommandLine(
            requestData,
            workspaceAliases: [staleID: restoredWorkspaceID],
            surfaceAliases: [staleID: restoredPanelID]
        )
        let rewritten = try XCTUnwrap(JSONSerialization.jsonObject(with: rewrittenData) as? [String: Any])
        let params = try XCTUnwrap(rewritten["params"] as? [String: Any])

        XCTAssertEqual(params["workspace_id"] as? String, restoredWorkspaceID.uuidString)
        XCTAssertEqual(params["surface_id"] as? String, restoredPanelID.uuidString)
        XCTAssertEqual(params["tab_id"] as? String, restoredWorkspaceID.uuidString)
        XCTAssertEqual(params["tab_ids"] as? [String], [restoredWorkspaceID.uuidString])
    }









    /// Regression for https://github.com/manaflow-ai/cmux/issues/5931 — a restored
    /// terminal pane header showed the default "Terminal" title instead of its real
    /// title until a command ran. `applySessionPanelMetadata` wrote the restored title
    /// into `panelTitles` but never pushed it to the bonsplit tab header.
    func testRestoredTerminalPaneHeaderTitleSyncsToBonsplitTab() throws {
        let manager = makeTabManager()
        let workspace = try XCTUnwrap(manager.selectedWorkspace)
        let pane = try XCTUnwrap(workspace.bonsplitController.allPaneIds.first)
        let panelId = try XCTUnwrap(workspace.newTerminalSurface(inPane: pane, focus: true)?.id)

        let restoredTitle = "~/projects/cmdr"
        workspace.updatePanelTitle(panelId: panelId, title: restoredTitle)

        let snapshot = manager.sessionSnapshot(includeScrollback: false)

        let restored = makeTabManager()
        restored.restoreSessionSnapshot(snapshot)
        drainMainQueue()

        let restoredWorkspace = try XCTUnwrap(restored.selectedWorkspace)
        let restoredPanelId = try XCTUnwrap(
            restoredWorkspace.panelTitles.first(where: { $0.value == restoredTitle })?.key
        )
        let restoredTabId = try XCTUnwrap(restoredWorkspace.surfaceIdFromPanelId(restoredPanelId))
        let restoredTab = try XCTUnwrap(restoredWorkspace.bonsplitController.tab(restoredTabId))

        XCTAssertEqual(restoredTab.title, restoredTitle)
        XCTAssertNotEqual(restoredTab.title, "Terminal")
    }

    /// Regression for ghost port badges after app relaunch: listening ports are
    /// ephemeral runtime state, but `applySessionPanelMetadata` restored them from
    /// the session snapshot verbatim for any non-hibernated panel. A restored panel
    /// running a fullscreen agent never returns to a shell prompt, so no
    /// `report_tty`/`ports_kick` ever re-registers it with `PortScanner` — the
    /// resurrected dead ports (e.g. Claude Code's rotated sandbox proxies) stayed on
    /// the workspace card forever. Live listeners re-badge within the first scan
    /// burst, so restoring nothing is strictly more accurate.
    func testRestoreDoesNotResurrectPersistedListeningPorts() throws {
        let manager = TabManager()
        let workspace = try XCTUnwrap(manager.selectedWorkspace)
        let pane = try XCTUnwrap(workspace.bonsplitController.allPaneIds.first)
        let panelId = try XCTUnwrap(workspace.newTerminalSurface(inPane: pane, focus: true)?.id)

        var snapshot = manager.sessionSnapshot(includeScrollback: false)
        let workspaceIndex = try XCTUnwrap(snapshot.workspaces.firstIndex { $0.workspaceId == workspace.id })
        let panelIndex = try XCTUnwrap(snapshot.workspaces[workspaceIndex].panels.firstIndex { $0.id == panelId })
        snapshot.workspaces[workspaceIndex].panels[panelIndex].listeningPorts = [62181, 62191]

        let restored = TabManager()
        restored.restoreSessionSnapshot(snapshot)
        drainMainQueue()

        let restoredWorkspace = try XCTUnwrap(restored.selectedWorkspace)
        XCTAssertTrue(
            restoredWorkspace.surfaceListeningPorts.values.flatMap(\.self).isEmpty,
            "Persisted listening ports must not be resurrected on restore"
        )
        XCTAssertTrue(restoredWorkspace.listeningPorts.isEmpty)
    }


    private static func localWorkspaceSnapshot(title: String, panelId: UUID) -> SessionWorkspaceSnapshot {
        SessionWorkspaceSnapshot(
            processTitle: title,
            customTitle: title,
            customDescription: nil,
            customColor: nil,
            isPinned: false,
            terminalScrollBarHidden: nil,
            currentDirectory: NSHomeDirectory(),
            focusedPanelId: panelId,
            layout: .pane(SessionPaneLayoutSnapshot(
                panelIds: [panelId],
                selectedPanelId: panelId
            )),
            panels: [terminalPanelSnapshot(id: panelId)],
            statusEntries: [],
            logEntries: [],
            progress: nil,
            gitBranch: nil,
            remote: nil
        )
    }




    private static func terminalPanelSnapshot(id: UUID) -> SessionPanelSnapshot {
        SessionPanelSnapshot(
            id: id,
            type: .terminal,
            title: "Terminal",
            customTitle: nil,
            directory: nil,
            isPinned: false,
            isManuallyUnread: false,
            listeningPorts: [],
            ttyName: nil,
            terminal: SessionTerminalPanelSnapshot(),
            browser: nil,
            markdown: nil,
            filePreview: nil,
            rightSidebarTool: nil
        )
    }
}
