import AppKit
import Bonsplit
import Combine
import Foundation
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@MainActor
private final class DurableDeepLinkDockTestPanel: Panel, ObservableObject {
    let id = UUID()
    let stableSurfaceIdentity = PanelStableSurfaceIdentity()
    let panelType: PanelType = .terminal
    let displayTitle = "Docked duplicate identity"
    let displayIcon: String? = "terminal.fill"

    func close() {}
    func focus() {}
    func unfocus() {}
    func triggerFlash(reason: WorkspaceAttentionFlashReason) {}
}

/// Regression coverage for https://github.com/manaflow-ai/cmux/issues/5486:
/// a copied `cmdr://` deep link must keep resolving to the same logical
/// workspace/tab after the session is persisted and restored across an app
/// restart.
@MainActor
@Suite("Durable deep link restore")
struct CmdrDurableDeepLinkRestoreTests {
    private let scheme = "cmdr"

    private func parsedRequest(_ link: String) throws -> CmdrNavigationURLRequest {
        let url = try #require(URL(string: link))
        switch CmdrNavigationURLRequest.parse(url, supportedSchemes: [scheme]) {
        case .success(let request):
            return try #require(request)
        case .failure(let error):
            throw error
        }
    }

    private func parsedTarget(_ link: String) throws -> CmdrNavigationURLRequest.Target {
        try parsedRequest(link).target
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

    @Test func workspaceLinkResolvesAfterRestore() throws {
        let manager = TabManager()
        let workspace = try #require(manager.selectedWorkspace)
        workspace.setCustomTitle("Linked workspace")
        let link = CmdrNavigationURLRequest.workspaceLink(
            workspaceId: workspace.stableId,
            scheme: scheme
        )

        let snapshot = manager.sessionSnapshot(includeScrollback: false)
        let restored = TabManager()
        restored.restoreSessionSnapshot(snapshot)

        let restoredWorkspace = try #require(
            restored.tabs.first(where: { $0.customTitle == "Linked workspace" })
        )
        // Runtime and stable workspace identities both survive ordinary session restore.
        #expect(restoredWorkspace.id == workspace.id)
        #expect(restoredWorkspace.stableId == workspace.stableId)

        let resolver = CmdrNavigationTargetResolver(
            workspaces: restored.tabs.map(\.cmdrNavigationDescriptor)
        )
        let resolution = try resolver.resolve(parsedTarget(link))
        #expect(resolution == .workspace(workspaceId: restoredWorkspace.id))
    }

    @Test func surfaceLinkResolvesToSameLogicalTabAfterRestore() throws {
        let manager = TabManager()
        let workspace = try #require(manager.selectedWorkspace)
        let pane = try #require(workspace.bonsplitController.allPaneIds.first)
        let linkedPanelId = try #require(workspace.newTerminalSurface(inPane: pane, focus: true)?.id)
        workspace.setPanelCustomTitle(panelId: linkedPanelId, title: "Linked tab")
        let linkedPanel = try #require(workspace.panels[linkedPanelId])

        // Legacy stable-path links from older builds still resolve after restore.
        let link = CmdrNavigationURLRequest.surfaceLink(
            workspaceId: workspace.stableId,
            surfaceId: linkedPanel.stableSurfaceId,
            scheme: scheme
        )

        let snapshot = manager.sessionSnapshot(includeScrollback: false)
        let restored = TabManager()
        restored.restoreSessionSnapshot(snapshot)

        let restoredWorkspace = try #require(restored.tabs.first)
        let restoredPanelId = try #require(
            restoredWorkspace.panelCustomTitles.first(where: { $0.value == "Linked tab" })?.key
        )
        // Runtime panel ids are re-minted on restore; the stable id survives.
        #expect(restoredPanelId != linkedPanelId)
        let restoredPanel = try #require(restoredWorkspace.panels[restoredPanelId])
        #expect(restoredPanel.stableSurfaceId == linkedPanel.stableSurfaceId)

        let resolver = CmdrNavigationTargetResolver(
            workspaces: restored.tabs.map(\.cmdrNavigationDescriptor)
        )
        let resolution = try resolver.resolve(parsedTarget(link))
        #expect(resolution == .surface(workspaceId: restoredWorkspace.id, panelId: restoredPanelId))
    }

    @Test func terminalRespawnPreservesStableSurfaceIdForLinks() throws {
        let manager = TabManager()
        let workspace = try #require(manager.selectedWorkspace)
        let panelId = try #require(workspace.focusedPanelId)
        let stableSurfaceId = try #require(workspace.panels[panelId]).stableSurfaceId
        let link = CmdrNavigationURLRequest.surfaceLink(
            workspaceId: workspace.stableId,
            surfaceId: stableSurfaceId,
            scheme: scheme
        )

        // Respawn replaces the TerminalPanel object while keeping the logical tab.
        let respawned = try #require(
            workspace.respawnTerminalSurface(panelId: panelId, command: "true")
        )
        #expect(respawned.stableSurfaceId == stableSurfaceId)

        let resolver = CmdrNavigationTargetResolver(
            workspaces: manager.tabs.map(\.cmdrNavigationDescriptor)
        )
        let resolution = try resolver.resolve(parsedTarget(link))
        #expect(resolution == .surface(workspaceId: workspace.id, panelId: panelId))
    }

    @Test func terminalContextMenuSurfaceLinkUsesLivePanelId() throws {
        let manager = TabManager()
        let workspace = try #require(manager.selectedWorkspace)
        let pane = try #require(workspace.bonsplitController.allPaneIds.first)
        let panel = try #require(workspace.newTerminalSurface(inPane: pane, focus: true))
        let surfaceId = try #require(workspace.surfaceIdFromPanelId(panel.id)?.uuid)
        #expect(surfaceId != panel.id)

        let link = try #require(
            WorkspaceSurfaceIdentifierClipboardText.makeSurfaceLink(
                workspace: workspace,
                panelId: panel.id
            )
        )

        #expect(
            link == CmdrNavigationURLRequest.surfaceLink(
                workspaceId: workspace.id,
                surfaceId: panel.id,
                stableWorkspaceId: workspace.stableId,
                stableSurfaceId: panel.stableSurfaceId,
                scheme: scheme
            )
        )

        let resolver = CmdrNavigationTargetResolver(
            workspaces: manager.tabs.map(\.cmdrNavigationDescriptor)
        )
        let resolution = try resolver.resolve(parsedTarget(link))
        #expect(resolution == .surface(workspaceId: workspace.id, panelId: panel.id))
    }

    @Test func copiedSurfaceLinkMatchesCopyIdsLiveIdentity() throws {
        let manager = TabManager()
        let workspace = try #require(manager.selectedWorkspace)
        let pane = try #require(workspace.bonsplitController.allPaneIds.first)
        let panel = try #require(workspace.newTerminalSurface(inPane: pane, focus: true))
        let identifiers = WorkspaceSurfaceIdentifierClipboardText.makeWorkspacePaneSurfaceIdentifiers(
            workspaceId: workspace.id,
            paneId: workspace.paneId(forPanelId: panel.id)?.id,
            surfaceId: panel.id,
            includeRefs: false
        )

        let link = try #require(
            WorkspaceSurfaceIdentifierClipboardText.makeSurfaceLink(
                workspace: workspace,
                panelId: panel.id
            )
        )
        let request = try parsedRequest(link)

        #expect(identifiers.contains("workspace_id=\(workspace.id.uuidString)"))
        #expect(identifiers.contains("surface_id=\(panel.id.uuidString)"))
        #expect(
            link == CmdrNavigationURLRequest.surfaceLink(
                workspaceId: workspace.id,
                surfaceId: panel.id,
                stableWorkspaceId: workspace.stableId,
                stableSurfaceId: panel.stableSurfaceId,
                scheme: scheme
            )
        )
        #expect(request.target == .surface(workspaceId: workspace.id, surfaceId: panel.id))
        #expect(request.stableFallbackWorkspaceId == workspace.stableId)
        #expect(request.stableFallbackSurfaceId == panel.stableSurfaceId)
    }

    @Test func copiedLiveSurfaceLinkResolvesAfterRestoredPanelRemapsId() throws {
        let manager = TabManager()
        let workspace = try #require(manager.selectedWorkspace)
        let pane = try #require(workspace.bonsplitController.allPaneIds.first)
        let panel = try #require(workspace.newWorkspaceTodoSurface(inPane: pane, focus: true))
        workspace.setPanelCustomTitle(panelId: panel.id, title: "Linked todo")

        let link = try #require(
            WorkspaceSurfaceIdentifierClipboardText.makeSurfaceLink(
                workspace: workspace,
                panelId: panel.id
            )
        )
        #expect(
            link == CmdrNavigationURLRequest.surfaceLink(
                workspaceId: workspace.id,
                surfaceId: panel.id,
                stableWorkspaceId: workspace.stableId,
                stableSurfaceId: panel.stableSurfaceId,
                scheme: scheme
            )
        )
        let request = try parsedRequest(link)

        let snapshot = manager.sessionSnapshot(includeScrollback: false)
        let restored = TabManager()
        restored.restoreSessionSnapshot(snapshot)

        let restoredWorkspace = try #require(restored.tabs.first)
        let restoredPanelId = try #require(
            restoredWorkspace.panelCustomTitles.first(where: { $0.value == "Linked todo" })?.key
        )
        #expect(restoredWorkspace.id == workspace.id)
        #expect(restoredPanelId != panel.id)
        let resolver = CmdrNavigationTargetResolver(
            workspaces: restored.tabs.map(\.cmdrNavigationDescriptor)
        )
        #expect(resolver.resolve(request.target) == nil)
        let restoredResolution = resolver.resolve(request)
        #expect(
            restoredResolution ==
                .surface(workspaceId: restoredWorkspace.id, panelId: restoredPanelId)
        )

        let restoredSnapshot = restored.sessionSnapshot(includeScrollback: false)
        _ = try #require(
            restoredSnapshot.workspaces.first?.panels.first { $0.customTitle == "Linked todo" }
        )

        let restoredAgain = TabManager()
        restoredAgain.restoreSessionSnapshot(restoredSnapshot)
        let restoredAgainWorkspace = try #require(restoredAgain.tabs.first)
        let restoredAgainPanelId = try #require(
            restoredAgainWorkspace.panelCustomTitles.first(where: { $0.value == "Linked todo" })?.key
        )
        let restoredAgainResolver = CmdrNavigationTargetResolver(
            workspaces: restoredAgain.tabs.map(\.cmdrNavigationDescriptor)
        )
        #expect(restoredAgainResolver.resolve(request.target) == nil)
        let restoredAgainResolution = restoredAgainResolver.resolve(request)
        #expect(
            restoredAgainResolution ==
                .surface(workspaceId: restoredAgainWorkspace.id, panelId: restoredAgainPanelId)
        )
    }


    @Test func duplicateReopenWithLiveIdentitiesMintsFreshOnes() throws {
        let manager = TabManager()
        let workspace = try #require(manager.selectedWorkspace)
        let panelId = try #require(workspace.focusedPanelId)
        let liveSurfaceId = try #require(workspace.panels[panelId]).stableSurfaceId
        let snapshot = manager.sessionSnapshot(includeScrollback: false)

        // Manual "Reopen Previous Session" while the original is still open:
        // live identities are excluded so the duplicate copy mints fresh ones
        // and links keep targeting the original unambiguously.
        let duplicate = TabManager()
        duplicate.restoreSessionSnapshot(
            snapshot,
            excludingStableIdentities: [workspace.stableId, liveSurfaceId]
        )

        let duplicateWorkspace = try #require(duplicate.tabs.first)
        #expect(duplicateWorkspace.stableId != workspace.stableId)
        #expect(!duplicateWorkspace.panels.values.contains { $0.stableSurfaceId == liveSurfaceId })

        // The original and the duplicate together never share a stable id, so
        // a link to the original resolves to the original.
        let resolver = CmdrNavigationTargetResolver(
            workspaces: (manager.tabs + duplicate.tabs).map(\.cmdrNavigationDescriptor)
        )
        let link = CmdrNavigationURLRequest.surfaceLink(
            workspaceId: workspace.stableId,
            surfaceId: liveSurfaceId,
            scheme: scheme
        )
        let resolution = try resolver.resolve(parsedTarget(link))
        #expect(resolution == .surface(workspaceId: workspace.id, panelId: panelId))
    }






    @Test func legacySnapshotWithoutStableIdsRestoresWithFreshOnes() throws {
        let manager = TabManager()
        let workspace = try #require(manager.selectedWorkspace)
        var snapshot = manager.sessionSnapshot(includeScrollback: false)

        // Simulate a snapshot written before durable deep links existed.
        snapshot.workspaces = snapshot.workspaces.map { workspaceSnapshot in
            var legacy = workspaceSnapshot
            legacy.stableId = nil
            legacy.panels = legacy.panels.map { panelSnapshot in
                var legacyPanel = panelSnapshot
                legacyPanel.stableSurfaceId = nil
                return legacyPanel
            }
            return legacy
        }

        let restored = TabManager()
        restored.restoreSessionSnapshot(snapshot)

        let restoredWorkspace = try #require(restored.tabs.first)
        // Legacy snapshots cannot carry the old identity forward; the restored
        // workspace gets a fresh stable id rather than crashing or aliasing.
        #expect(restoredWorkspace.stableId != workspace.stableId)

        let resolver = CmdrNavigationTargetResolver(
            workspaces: restored.tabs.map(\.cmdrNavigationDescriptor)
        )
        #expect(resolver.resolve(.workspace(workspace.stableId)) == nil)
    }
}
