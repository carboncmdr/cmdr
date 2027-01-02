import AppKit
import Combine
import CmdrWorkspaces
import Foundation
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@MainActor
@Suite(.serialized)
struct WorkspaceRecoveryReviewRegressionTests {

    @Test
    func sessionRestoreKeepsDistinctCustomizationForWorkspacesSharingADirectory() throws {
        let fixture = try makeCustomizationStore()
        defer { fixture.defaults.removePersistentDomain(forName: fixture.suiteName) }
        let directory = "/tmp/shared-workspace-customization"
        let snapshots = try distinctWorkspaceSnapshots(in: directory)
        fixture.legacyStore.setCustomTitle("Directory Label", for: directory)
        fixture.legacyStore.setCustomColor("#ABCDEF", for: directory)

        let restoredManager = TabManager(
            autoWelcomeIfNeeded: false,
            workspaceCustomizationStore: fixture.store
        )
        restoredManager.restoreSessionSnapshot(SessionTabManagerSnapshot(
            selectedWorkspaceIndex: 0,
            workspaces: snapshots
        ))

        let restoredByStableId = Dictionary(
            uniqueKeysWithValues: restoredManager.tabs.map { ($0.stableId, $0) }
        )
        let firstStableId = try #require(snapshots[0].stableId)
        let secondStableId = try #require(snapshots[1].stableId)
        let first = try #require(restoredByStableId[firstStableId])
        let second = try #require(restoredByStableId[secondStableId])
        #expect(first.customTitle == "First Workspace")
        #expect(first.customColor == "#112233")
        #expect(second.customTitle == "Second Workspace")
        #expect(second.customColor == "#445566")
    }



    private func makeCustomizationStore() throws -> (
        store: WorkspaceCustomizationStore,
        legacyStore: WorkspaceDirectoryCustomizationStore,
        defaults: UserDefaults,
        suiteName: String
    ) {
        let suiteName = "WorkspaceCustomizationStore.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        let legacyStorageKey = "test.legacy-customizations"
        return (
            WorkspaceCustomizationStore(
                defaults: defaults,
                storageKey: "test.customizations",
                legacyStorageKey: legacyStorageKey
            ),
            WorkspaceDirectoryCustomizationStore(
                defaults: defaults,
                storageKey: legacyStorageKey
            ),
            defaults,
            suiteName
        )
    }

    private func distinctWorkspaceSnapshots(
        in directory: String
    ) throws -> [SessionWorkspaceSnapshot] {
        let manager = TabManager(
            initialWorkingDirectory: directory,
            autoWelcomeIfNeeded: false
        )
        let first = try #require(manager.selectedWorkspace)
        let second = manager.addWorkspace(
            workingDirectory: directory,
            inheritWorkingDirectory: false,
            select: false,
            placementOverride: .end
        )
        #expect(manager.setCustomTitle(tabId: first.id, title: "First Workspace"))
        #expect(manager.setCustomTitle(tabId: second.id, title: "Second Workspace"))
        manager.setTabColor(tabId: first.id, color: "#112233")
        manager.setTabColor(tabId: second.id, color: "#445566")

        let snapshots = manager.sessionSnapshot(includeScrollback: false).workspaces
        #expect(snapshots.map(\.customTitle) == ["First Workspace", "Second Workspace"])
        #expect(snapshots.map(\.customColor) == ["#112233", "#445566"])
        return snapshots
    }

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
