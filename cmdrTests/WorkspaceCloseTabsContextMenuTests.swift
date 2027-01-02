import Foundation
import Testing
import Bonsplit
import CmdrSettings
import CmdrTerminal

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

/// A @MainActor Swift Testing body already runs inside a main queue block, so
/// the main queue cannot drain until the test returns and every
/// `drainMainQueue` call spins the run loop until its timeout. Spin briefly.
private let mainActorTestMainQueueSpin: TimeInterval = 0.1

@MainActor
@Suite(.serialized)
struct WorkspaceCloseTabsContextMenuTests {
    private let closeWorkspaceOnLastSurfaceKey = "closeWorkspaceOnLastSurfaceShortcut"

    private func drainMainQueueForCloseTest(timeout: TimeInterval) {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        } while Date() < deadline
    }












    private struct Fixture {
        let manager: TabManager
        let workspace: Workspace
        let paneId: PaneID
        let tabIds: [TabID]
    }

    private func makeWorkspaceWithFourConfirmingTabs() throws -> Fixture {
        let suiteName = "WorkspaceCloseTabsContextMenuTests.fixture.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        let catalog = SettingCatalog()
        defaults.set(true, forKey: catalog.app.warnBeforeClosingTab.userDefaultsKey)
        defaults.set(true, forKey: catalog.app.warnBeforeClosingTabXButton.userDefaultsKey)
        let manager = TabManager(
            autoWelcomeIfNeeded: false,
            settings: UserDefaultsSettingsClient(defaults: defaults),
            closeTabWarningDefaults: defaults
        )
        let workspace = try #require(manager.selectedWorkspace)
        let firstPanelId = try #require(workspace.focusedPanelId)
        let paneId = try #require(workspace.paneId(forPanelId: firstPanelId))

        _ = try #require(workspace.newTerminalSurface(inPane: paneId, focus: false))
        _ = try #require(workspace.newTerminalSurface(inPane: paneId, focus: false))
        _ = try #require(workspace.newTerminalSurface(inPane: paneId, focus: false))

        let tabIds = workspace.bonsplitController.tabs(inPane: paneId).map(\.id)
        #expect(tabIds.count == 4, "Precondition: fixture should start with four tabs in one pane")

        for (index, tabId) in tabIds.enumerated() {
            let panelId = try #require(workspace.panelIdFromSurfaceId(tabId))
            workspace.setPanelCustomTitle(panelId: panelId, title: "Tab \(index + 1)")
            let terminalPanel = try #require(workspace.terminalPanel(for: panelId))
            terminalPanel.surface.setNeedsConfirmCloseOverrideForTesting(true)
        }

        return Fixture(manager: manager, workspace: workspace, paneId: paneId, tabIds: tabIds)
    }

    private func withManager(
        closeWorkspaceOnLastSurface: Bool,
        run: (TabManager) throws -> Void
    ) throws {
        let suiteName = "WorkspaceCloseTabsContextMenuTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(closeWorkspaceOnLastSurface, forKey: closeWorkspaceOnLastSurfaceKey)
        try run(TabManager(settings: UserDefaultsSettingsClient(defaults: defaults)))
    }

    private func invoke(_ action: TabContextAction, anchorTabId: TabID, fixture: Fixture) throws {
        var promptCount = 0
        fixture.manager.confirmCloseHandler = { _, _, _ in
            promptCount += 1
            return true
        }

        let anchorTab = try #require(fixture.workspace.bonsplitController.tab(anchorTabId))
        fixture.workspace.splitTabBar(
            fixture.workspace.bonsplitController,
            didRequestTabContextAction: action,
            for: anchorTab,
            inPane: fixture.paneId
        )
        drainMainQueue()
        drainMainQueue()

        #expect(promptCount == 1, "Expected one confirmation prompt for \(action)")
    }

    private func assertRemainingTabs(_ expected: [TabID], in fixture: Fixture) {
        let remaining = fixture.workspace.bonsplitController.tabs(inPane: fixture.paneId).map(\.id)
        #expect(remaining == expected)
        for closedTabId in fixture.tabIds where !expected.contains(closedTabId) {
            #expect(
                fixture.workspace.panelIdFromSurfaceId(closedTabId) == nil,
                "Expected targeted tab \(closedTabId) to be removed"
            )
        }
    }

    private func drainMainQueue() {
        var drained = false
        DispatchQueue.main.async { drained = true }
        let deadline = Date().addingTimeInterval(mainActorTestMainQueueSpin)
        while !drained && Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
    }



    private func waitForMainQueueWork(
        timeout: TimeInterval = 4,
        until condition: () -> Bool
    ) {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if condition() { return }
            drainMainQueue()
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        } while Date() < deadline
    }

    private func waitForMainActorWork(
        timeout: TimeInterval,
        until condition: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if condition() { return }
            await Task.yield()
            try? await Task.sleep(nanoseconds: 10_000_000)
        } while Date() < deadline
    }
}
