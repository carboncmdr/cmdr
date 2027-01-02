import CmdrSettings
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
struct WorkspaceRecoveryTests {
    private func makeCustomizationStore() throws -> (
        store: WorkspaceCustomizationStore,
        defaults: UserDefaults,
        suiteName: String
    ) {
        let suiteName = "WorkspaceCustomizationStore.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return (
            WorkspaceCustomizationStore(
                defaults: defaults,
                storageKey: "test.customizations",
                legacyStorageKey: "test.legacy-customizations"
            ),
            defaults,
            suiteName
        )
    }






    @Test
    func freshWorkspaceCreationDoesNotCloneRenamedSiblingIdentity() throws {
        let directoryURL = FileManager.default.temporaryDirectory
            .appending(path: "cmdr-sticky-cmdn-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        let directory = directoryURL.path
        let fixture = try makeCustomizationStore()
        defer { fixture.defaults.removePersistentDomain(forName: fixture.suiteName) }
        let store = fixture.store
        // Read settings from the fixture suite, not UserDefaults.standard:
        // app-host test processes on one machine share the standard domain,
        // so another run's inheritance toggle would change the directory here.
        let manager = TabManager(
            initialWorkingDirectory: directory,
            autoWelcomeIfNeeded: false,
            settings: UserDefaultsSettingsClient(defaults: fixture.defaults),
            workspaceCustomizationStore: store
        )
        let sourceWorkspace = try #require(manager.selectedWorkspace)

        #expect(manager.setCustomTitle(
            tabId: sourceWorkspace.id,
            title: "MY WORKSPACE"
        ))
        manager.applyWorkspaceColor(
            "#AABBCC",
            toWorkspaceIds: [sourceWorkspace.id]
        )

        let generated = manager.addWorkspace(select: false)
        #expect(generated.title == "Terminal 2")
        #expect(generated.currentDirectory == directory)
        #expect(generated.customTitle == nil)
        #expect(generated.customColor == nil)

        let explicitlyNamed = manager.addWorkspace(
            title: "Explicit Fresh",
            workingDirectory: directory,
            inheritWorkingDirectory: false,
            select: false
        )
        #expect(explicitlyNamed.customTitle == "Explicit Fresh")
        #expect(explicitlyNamed.customColor == nil)
    }

    @Test
    func stableWorkspaceJournalRecoversStaleTitleColorAndClears() throws {
        let fixture = try makeCustomizationStore()
        defer { fixture.defaults.removePersistentDomain(forName: fixture.suiteName) }
        let store = fixture.store

        let sourceManager = TabManager(
            initialWorkingDirectory: "/tmp/stable-workspace-journal",
            autoWelcomeIfNeeded: false,
            workspaceCustomizationStore: store
        )
        let sourceWorkspace = try #require(sourceManager.selectedWorkspace)
        #expect(sourceManager.setCustomTitle(
            tabId: sourceWorkspace.id,
            title: "Renamed Label"
        ))
        sourceManager.setTabColor(tabId: sourceWorkspace.id, color: "#AABBCC")
        #expect(
            store.customization(for: sourceWorkspace.stableId) ==
                WorkspaceCustomization(
                    customTitle: .value("Renamed Label"),
                    customColor: .value("#AABBCC")
                )
        )
        var staleSnapshot = sourceWorkspace.sessionSnapshot(includeScrollback: false)
        staleSnapshot.customTitle = "Stale Snapshot Label"
        staleSnapshot.customColor = "#112233"

        let restoredManager = TabManager(
            autoWelcomeIfNeeded: false,
            workspaceCustomizationStore: store
        )
        restoredManager.restoreSessionSnapshot(SessionTabManagerSnapshot(
            selectedWorkspaceIndex: 0,
            workspaces: [staleSnapshot]
        ))
        let restoredWorkspace = try #require(restoredManager.selectedWorkspace)
        #expect(restoredWorkspace.customTitle == "Renamed Label")
        #expect(restoredWorkspace.customColor == "#AABBCC")

        restoredManager.clearCustomTitle(tabId: restoredWorkspace.id)
        restoredManager.setTabColor(tabId: restoredWorkspace.id, color: nil)
        var staleClearedSnapshot = restoredWorkspace.sessionSnapshot(includeScrollback: false)
        staleClearedSnapshot.customTitle = "Resurrected Label"
        staleClearedSnapshot.customColor = "#FFFFFF"

        let clearedManager = TabManager(autoWelcomeIfNeeded: false, workspaceCustomizationStore: store)
        clearedManager.restoreSessionSnapshot(SessionTabManagerSnapshot(
            selectedWorkspaceIndex: 0,
            workspaces: [staleClearedSnapshot]
        ))
        let clearedWorkspace = try #require(clearedManager.selectedWorkspace)
        #expect(clearedWorkspace.customTitle == nil)
        #expect(clearedWorkspace.customColor == nil)
    }

    @Test
    func titleAndColorRecoveryFieldsRemainIndependent() throws {
        let fixture = try makeCustomizationStore()
        defer { fixture.defaults.removePersistentDomain(forName: fixture.suiteName) }
        let store = fixture.store

        let manager = TabManager(
            initialWorkingDirectory: "/tmp/independent-fields",
            autoWelcomeIfNeeded: false,
            workspaceCustomizationStore: store
        )
        let workspace = try #require(manager.selectedWorkspace)
        workspace.setCustomColor("#123456")
        #expect(manager.setCustomTitle(tabId: workspace.id, title: "Only Title Recorded"))
        #expect(
            store.customization(for: workspace.stableId) ==
                WorkspaceCustomization(
                    customTitle: .value("Only Title Recorded"),
                    customColor: .absent
                )
        )

        let restoredManager = TabManager(autoWelcomeIfNeeded: false, workspaceCustomizationStore: store)
        restoredManager.restoreSessionSnapshot(SessionTabManagerSnapshot(
            selectedWorkspaceIndex: 0,
            workspaces: [workspace.sessionSnapshot(includeScrollback: false)]
        ))
        #expect(restoredManager.selectedWorkspace?.customTitle == "Only Title Recorded")
        #expect(restoredManager.selectedWorkspace?.customColor == "#123456")
    }

    @Test
    func batchColorChangesApplyToEveryTargetWorkspace() throws {
        let manager = TabManager(
            initialWorkingDirectory: "/tmp/batch-first",
            autoWelcomeIfNeeded: false
        )
        let first = try #require(manager.selectedWorkspace)
        let second = manager.addWorkspace(
            workingDirectory: "/tmp/batch-second",
            select: false
        )
        let untouched = manager.addWorkspace(
            workingDirectory: "/tmp/batch-third",
            select: false
        )

        manager.applyWorkspaceColor(
            "#123456",
            toWorkspaceIds: [first.id, second.id]
        )

        #expect(first.customColor == "#123456")
        #expect(second.customColor == "#123456")
        #expect(untouched.customColor == nil)
    }

    @Test
    func explicitCreationTitleBecomesCustomTitleWithoutInheritedColor() throws {
        let manager = TabManager(autoWelcomeIfNeeded: false)
        let explicitlyNamed = manager.addWorkspace(
            title: "CLI Label",
            workingDirectory: "/tmp/explicit-project",
            inheritWorkingDirectory: false,
            select: false
        )
        #expect(explicitlyNamed.customTitle == "CLI Label")
        #expect(explicitlyNamed.effectiveCustomTitleSource == .user)
        #expect(explicitlyNamed.customColor == nil)

        let laterManager = TabManager(autoWelcomeIfNeeded: false)
        laterManager.restoreSessionSnapshot(SessionTabManagerSnapshot(
            selectedWorkspaceIndex: 0,
            workspaces: [explicitlyNamed.sessionSnapshot(includeScrollback: false)]
        ))
        #expect(laterManager.selectedWorkspace?.customTitle == "CLI Label")
    }

}
