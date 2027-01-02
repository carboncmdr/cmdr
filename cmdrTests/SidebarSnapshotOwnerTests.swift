import AppKit
import Observation
import SwiftUI
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@MainActor
@Suite("Sidebar snapshot ownership", .serialized)
struct SidebarSnapshotOwnerTests {
    @Test func eventBatchesPublishOneRevisionAndProjectionDoesNotPublish() {
        let cache = SidebarRowSnapshotCache()
        let ids = Set((0..<100).map { _ in UUID() })
        let snapshot = SidebarWorkspaceRowSuspensionTests.makeModel().snapshot
        cache.replace(with: Dictionary(uniqueKeysWithValues: ids.map { ($0, snapshot) }))
        let initialRevision = cache.revision
        for id in ids { _ = cache.value(for: id) }
        #expect(cache.revision == initialRevision)
        let changed = SidebarWorkspaceRowSuspensionTests.makeModel(customDescription: "Changed").snapshot
        cache.refresh(workspaceIds: ids) { _ in changed }
        #expect(cache.revision == initialRevision + 1)
        cache.refresh(workspaceIds: ids) { _ in changed }
        #expect(cache.revision == initialRevision + 1)
        cache.prune(keeping: [])
        #expect(cache.revision == initialRevision + 1)
        #expect(cache.snapshotsById.isEmpty)
    }

    @Test func membershipReconciliationBuildsOnlyNewWorkspaceSnapshots() throws {
        let cache = SidebarRowSnapshotCache()
        let snapshot = SidebarWorkspaceRowSuspensionTests.makeModel().snapshot
        let ids = Set((0..<100).map { _ in UUID() })
        cache.reconcile(workspaceIds: ids, presentationKey: snapshot.presentationKey) { _ in snapshot }
        let retired = try #require(ids.first)
        let replacement = UUID()
        let nextIds = ids.subtracting([retired]).union([replacement])
        var requested: Set<UUID> = []
        cache.reconcile(workspaceIds: nextIds, presentationKey: snapshot.presentationKey) { id in
            requested.insert(id)
            return snapshot
        }
        #expect(requested == [replacement])
        #expect(cache.value(for: retired) == nil)
        #expect(Set(cache.snapshotsById.keys) == nextIds)
        let revision = cache.revision
        cache.reconcile(workspaceIds: nextIds, presentationKey: snapshot.presentationKey) { _ in
            Issue.record("Unchanged membership must reuse its presentation snapshots")
            return snapshot
        }
        #expect(cache.revision == revision)
    }


    private func converge(_ window: NSWindow, until condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        repeat {
            SidebarLazyLayoutScaleTests.turnMainRunLoopOnce(layingOut: window)
            await Task.yield()
            if condition() { return true }
        } while .now < deadline
        return false
    }
}
