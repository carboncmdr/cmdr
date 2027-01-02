import CmdrCore
import CmdrFoundation
import Foundation
import Testing
import CmdrSettings

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@MainActor
@Suite(.serialized)
struct TabManagerTitleUpdateTests {
    @Test
    func focusedPanelCustomTitleRefreshesWorkspaceTitleObservers() throws {
        let manager = TabManager(autoWelcomeIfNeeded: false)
        let workspace = try #require(manager.selectedWorkspace)
        let focusedPanelId = try #require(workspace.focusedPanelId)
        let fallbackTitle = try #require(workspace.panelTitle(panelId: focusedPanelId))
        #expect(workspace.customTitle == nil)

        var notifiedWorkspaceIds: [UUID] = []
        let observer = NotificationCenter.default.addObserver(
            forName: .workspaceTitleDidChange,
            object: manager,
            queue: nil
        ) { notification in
            if let workspaceId = notification.userInfo?[GhosttyNotificationKey.tabId] as? UUID {
                notifiedWorkspaceIds.append(workspaceId)
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        #expect(workspace.setPanelCustomTitle(panelId: focusedPanelId, title: "Friendly session"))
        #expect(workspace.title == "Friendly session")
        #expect(manager.resolvedWorkspaceDisplayTitle(for: workspace) == "Friendly session")
        #expect(notifiedWorkspaceIds == [workspace.id])

        #expect(workspace.setPanelCustomTitle(panelId: focusedPanelId, title: nil))
        #expect(workspace.title == fallbackTitle)
        #expect(manager.resolvedWorkspaceDisplayTitle(for: workspace) == fallbackTitle)
        #expect(notifiedWorkspaceIds == [workspace.id, workspace.id])
    }

    @Test
    func focusedPanelCustomTitleDoesNotNotifyWhenWorkspaceCustomTitleWins() throws {
        let manager = TabManager(autoWelcomeIfNeeded: false)
        let workspace = try #require(manager.selectedWorkspace)
        let focusedPanelId = try #require(workspace.focusedPanelId)
        #expect(manager.setCustomTitle(tabId: workspace.id, title: "Pinned workspace"))

        var notificationCount = 0
        let observer = NotificationCenter.default.addObserver(
            forName: .workspaceTitleDidChange,
            object: manager,
            queue: nil
        ) { _ in
            notificationCount += 1
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        #expect(workspace.setPanelCustomTitle(panelId: focusedPanelId, title: "Friendly session"))
        #expect(workspace.processTitle == "Friendly session")
        #expect(workspace.title == "Pinned workspace")
        #expect(manager.resolvedWorkspaceDisplayTitle(for: workspace) == "Pinned workspace")
        #expect(notificationCount == 0)
    }









    @Test
    func rawTitleRefreshGateIsClosedByDefaultAndCanBeExplicitlyDisabled() throws {
        let suiteName = "TabManagerTitleRawRefreshGate.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = UserDefaultsSettingsClient(defaults: defaults)
        let catalog = SettingCatalog()
        let manager = TabManager(settings: settings)
        let workspace = try #require(manager.selectedWorkspace)

        settings.set(1_000, for: catalog.terminal.titleUpdateCoalescingMilliseconds)
        #expect(!manager.shouldScheduleRawTitleRefresh(forWorkspaceId: workspace.id))
        #expect(!manager.shouldScheduleRawTitleRefresh(forWorkspaceId: UUID()))

        settings.set(false, for: catalog.terminal.titleUpdateCoalescingEnabled)
        #expect(manager.shouldScheduleRawTitleRefresh(forWorkspaceId: workspace.id))

        settings.set(true, for: catalog.terminal.titleUpdateCoalescingEnabled)
        #expect(!manager.shouldScheduleRawTitleRefresh(forWorkspaceId: workspace.id))
    }

    @Test
    func titleCoalescingDelayIsDefaultOnAndClampedWhenEnabled() throws {
        let suiteName = "TabManagerTitleCoalescingClamp.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = UserDefaultsSettingsClient(defaults: defaults)
        let catalog = SettingCatalog()

        #expect(
            abs(
                PanelTitleUpdateCoalescingSettings.delay(settings: settings) -
                    1.0
            ) < 0.000_1
        )

        settings.set(1, for: catalog.terminal.titleUpdateCoalescingMilliseconds)
        #expect(abs(PanelTitleUpdateCoalescingSettings.delay(settings: settings) - 0.033) < 0.000_1)

        settings.set(10_000, for: catalog.terminal.titleUpdateCoalescingMilliseconds)
        #expect(abs(PanelTitleUpdateCoalescingSettings.delay(settings: settings) - 5.0) < 0.000_1)
    }

    private func drainMainQueue() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async {
                continuation.resume()
            }
        }
    }

    private func titleNotificationObject(_ workspace: Workspace, _ panelId: UUID) -> Any? {
        workspace.terminalPanel(for: panelId)?.surface
    }

}

extension TabManagerTitleUpdateTests {


}
