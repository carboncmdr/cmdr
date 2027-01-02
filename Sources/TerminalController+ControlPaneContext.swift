import AppKit
import Bonsplit
import CmdrControlSocket
import CmdrPanes
import Foundation

/// Pane-domain witnesses keep app-coupled topology resolution in the app while
/// the main-actor coordinator owns command parsing and response shaping.
extension TerminalController: ControlPaneContext {
    func controlPaneRoutingResolvesTabManager(routing: ControlRoutingSelectors) -> Bool {
        resolveTabManager(routing: routing) != nil
    }

    func controlPaneResizeInvalidParametersMessage() -> String {
        String(localized: "socket.pane.resize.invalidParameters", defaultValue: "Invalid pane resize parameters")
    }

    func controlPaneSurfaceNotFoundMessage() -> String {
        String(localized: "socket.pane.error.surfaceNotFound", defaultValue: "Surface not found")
    }

    // MARK: - Routing helpers

    private func resolveWorkspace(
        routing: ControlRoutingSelectors,
        tabManager: TabManager
    ) -> Workspace? {
        if let wsId = routing.workspaceID {
            return tabManager.tabs.first(where: { $0.id == wsId })
        }
        if let surfaceId = routing.surfaceID {
            return tabManager.tabs.first(where: { $0.panels[surfaceId] != nil })
        }
        if let paneId = routing.paneID {
            if let located = v2LocatePane(paneId) {
                guard located.tabManager === tabManager else { return nil }
                return located.workspace
            }
            return nil
        }
        guard let wsId = tabManager.selectedTabId else { return nil }
        return tabManager.tabs.first(where: { $0.id == wsId })
    }

    // MARK: - list

    private func paneSummaries(workspace ws: Workspace, snapshot: LayoutSnapshot) -> [ControlPaneSummary] {
        let focusedPaneID = ws.bonsplitController.focusedPaneId?.id
        return ws.bonsplitController.allPaneIds.map { pane in
            let tabs = ws.bonsplitController.tabs(inPane: pane)
            let surfaceIDs: [UUID] = tabs.compactMap { tab in
                ws.panelIdFromSurfaceId(tab.id) ?? tab.id
            }
            let selectedSurfaceID = ws.bonsplitController.selectedTab(inPane: pane)
                .map { ws.panelIdFromSurfaceId($0.id) ?? $0.id }
            let frame = snapshot.panes.first { $0.paneId == pane.id.uuidString }?.frame
            let pixelFrame = frame.map {
                ControlPanePixelFrame(
                    x: Double($0.origin.x),
                    y: Double($0.origin.y),
                    width: Double($0.size.width),
                    height: Double($0.size.height)
                )
            }
            return ControlPaneSummary(
                paneID: pane.id,
                isFocused: pane.id == focusedPaneID,
                surfaceIDs: surfaceIDs,
                selectedSurfaceID: selectedSurfaceID,
                pixelFrame: pixelFrame,
                gridSize: nil
            )
        }
    }

    func controlPaneList(routing: ControlRoutingSelectors) -> ControlPaneListSnapshot? {
        guard let tabManager = resolveTabManager(routing: routing) else {
            return nil
        }
        guard let ws = resolveWorkspace(routing: routing, tabManager: tabManager) else { return nil }

        let snapshot = ws.bonsplitController.layoutSnapshot()
        return ControlPaneListSnapshot(
            workspaceID: ws.id,
            windowID: v2ResolveWindowId(tabManager: tabManager),
            panes: paneSummaries(workspace: ws, snapshot: snapshot),
            containerWidth: Double(snapshot.containerFrame.width),
            containerHeight: Double(snapshot.containerFrame.height)
        )
    }

    // MARK: - focus

    func controlPaneFocus(
        routing: ControlRoutingSelectors,
        paneID: UUID
    ) -> ControlPaneFocusResolution {
        guard let tabManager = resolveTabManager(routing: routing) else {
            return .tabManagerUnavailable
        }
        guard let ws = resolveWorkspace(routing: routing, tabManager: tabManager) else {
            return .workspaceNotFound
        }
        guard let pane = ws.bonsplitController.allPaneIds.first(where: { $0.id == paneID }) else {
            return .paneNotFound(paneID)
        }
        ws.bonsplitController.focusPane(pane)
        v2MaybeFocusWindow(for: tabManager)
        v2MaybeSelectWorkspace(tabManager, workspace: ws)
        return .focused(
            windowID: v2ResolveWindowId(tabManager: tabManager),
            workspaceID: ws.id,
            paneID: pane.id
        )
    }

    // MARK: - surfaces

    func controlPaneSurfaces(
        routing: ControlRoutingSelectors,
        paneID: UUID?
    ) -> ControlPaneSurfacesSnapshot? {
        guard let tabManager = resolveTabManager(routing: routing) else {
            return nil
        }
        guard let ws = resolveWorkspace(routing: routing, tabManager: tabManager) else { return nil }
        let targetPane: PaneID? = {
            if let paneID {
                return ws.bonsplitController.allPaneIds.first(where: { $0.id == paneID })
            }
            return ws.bonsplitController.focusedPaneId
        }()
        guard let targetPane else { return nil }
        let selectedTab = ws.bonsplitController.selectedTab(inPane: targetPane)
        let surfaces: [ControlPaneSurfaceSummary] = ws.bonsplitController.tabs(inPane: targetPane).map { tab in
            let panelId = ws.panelIdFromSurfaceId(tab.id) ?? tab.id
            return ControlPaneSurfaceSummary(
                surfaceID: ws.panelIdFromSurfaceId(tab.id) ?? tab.id,
                title: ws.panels[panelId]?.displayTitle ?? "",
                typeRawValue: ws.panels[panelId]?.panelType.rawValue,
                isSelected: tab.id == selectedTab?.id
            )
        }
        return ControlPaneSurfacesSnapshot(
            workspaceID: ws.id,
            paneID: targetPane.id,
            windowID: v2ResolveWindowId(tabManager: tabManager),
            surfaces: surfaces
        )
    }

    // MARK: - create

    func controlPaneCreate(
        routing: ControlRoutingSelectors,
        inputs: ControlPaneCreateInputs
    ) -> ControlPaneCreateResolution {
        guard let tabManager = resolveTabManager(routing: routing) else {
            return .tabManagerUnavailable
        }
        guard let directionRaw = inputs.directionRaw,
              let direction = parseSplitDirection(directionRaw) else {
            return .invalidDirection
        }
        let panelType: PanelType = inputs.typeRaw.flatMap { self.panelType(forRawToken: $0) } ?? .terminal
        if panelType == .agentSession {
            return .agentSessionRejected(typeRawValue: panelType.rawValue)
        }
        let placement = resolveControlPlacement(inputs.placementRaw)
        if case .invalid(let raw) = placement {
            return .invalidPlacement(rawValue: raw)
        }
        if case .dock = placement {
            return .dockUnavailable(message: "The right-sidebar dock is unavailable")
        }
        if panelType != .terminal {
            return .createFailed
        }

        let orientation = direction.orientation
        let insertFirst = direction.insertFirst

        var initialDividerPosition: Double?
        if inputs.hasInitialDividerPosition {
            guard let rawPosition = inputs.initialDividerPositionRaw, rawPosition.isFinite else {
                return .invalidDividerPosition
            }
            initialDividerPosition = min(max(rawPosition, 0.1), 0.9)
        }

        guard let ws = resolveWorkspace(routing: routing, tabManager: tabManager) else {
            return .workspaceNotFound
        }
        guard let sourcePanelId = inputs.requestedSourceSurfaceID ?? ws.focusedPanelId,
              ws.panels[sourcePanelId] != nil else {
            return .noSourceSurface
        }

        let newPanelId: UUID?
        let focus = v2FocusAllowed(requested: inputs.requestedFocus)
        switch ws.newTerminalSplitOutcome(
            from: sourcePanelId,
            orientation: orientation,
            insertFirst: insertFirst,
            focus: focus,
            workingDirectory: inputs.workingDirectory,
            initialCommand: inputs.initialCommand,
            initialInput: inputs.initialInput,
            tmuxStartCommand: inputs.tmuxStartCommand,
            startupEnvironment: inputs.startupEnvironment,
            initialDividerPosition: initialDividerPosition.map { CGFloat($0) },
            allowTextBoxFocusDefault: false,
            inheritStartupWork: false
        ) {
        case .created(let panel):
            newPanelId = panel.id
        case .routedToRemote:
            return .routedToRemote(
                windowID: v2ResolveWindowId(tabManager: tabManager),
                workspaceID: ws.id,
                typeRawValue: panelType.rawValue
            )
        case .noSpace:
            return .noSpace
        case .failed:
            newPanelId = nil
        }

        guard let newPanelId else {
            return .createFailed
        }
        if initialDividerPosition == nil {
            ws.equalizeSplitsAfterCreatingSplitIfEnabled(newPanelId: newPanelId)
        }
        let paneUUID = ws.paneId(forPanelId: newPanelId)?.id
        let windowId = v2ResolveWindowId(tabManager: tabManager)
        return .created(
            windowID: windowId,
            workspaceID: ws.id,
            paneID: paneUUID,
            surfaceID: newPanelId,
            typeRawValue: panelType.rawValue
        )
    }

    private func panelType(forRawToken raw: String) -> PanelType? { v2PanelType(rawToken: raw) }

    // MARK: - resize

    func controlPaneResize(
        routing: ControlRoutingSelectors,
        inputs: ControlPaneResizeInputs
    ) -> ControlPaneResizeResolution {
        guard let tabManager = resolveTabManager(routing: routing) else {
            return .tabManagerUnavailable
        }
        guard let ws = resolveWorkspace(routing: routing, tabManager: tabManager) else {
            return .workspaceNotFound
        }

        let paneUUID = inputs.paneID ?? ws.bonsplitController.focusedPaneId?.id
        guard let paneUUID else {
            return .noFocusedPane
        }
        guard ws.bonsplitController.allPaneIds.contains(where: { $0.id == paneUUID }) else {
            return .paneNotFound(paneUUID)
        }

        let tree = ws.bonsplitController.treeSnapshot()
        var candidates: [V2PaneResizeCandidate] = []
        let trace = v2PaneResizeCollectCandidates(
            node: tree,
            targetPaneId: paneUUID.uuidString,
            candidates: &candidates
        )
        guard trace.containsTarget else {
            return .paneNotFoundInTree(paneUUID)
        }

        let localFallbackUnavailable = ControlPaneResizeResolution.localResizeUnavailable(
            paneID: paneUUID,
            message: String(
                localized: "socket.pane.resize.localMetricsUnavailable",
                defaultValue: "Pane resize metrics are not ready; wait for the pane to finish loading and retry."
            )
        )

        if let absoluteAxis = inputs.absoluteAxis,
           let targetPixels = inputs.targetPixels,
           let absoluteResize = v2SetAbsolutePaneSize(
                workspace: ws,
                paneUUID: paneUUID,
                axis: absoluteAxis,
                targetPixels: CGFloat(targetPixels)
           ) {
            let windowId = v2ResolveWindowId(tabManager: tabManager)
            return .absoluteResized(
                windowID: windowId,
                workspaceID: ws.id,
                paneID: paneUUID,
                splitID: absoluteResize.splitId,
                absoluteAxis: absoluteAxis,
                targetPixels: targetPixels,
                oldDividerPosition: Double(absoluteResize.oldPosition),
                newDividerPosition: Double(absoluteResize.newPosition)
            )
        } else if inputs.absoluteAxis != nil, inputs.targetPixels == nil {
            return localFallbackUnavailable
        } else if inputs.absoluteAxis != nil || inputs.targetPixels != nil {
            return .noAbsoluteSplitAncestor(paneID: paneUUID, absoluteAxis: inputs.absoluteAxis)
        }

        guard let direction = inputs.direction.flatMap(V2PaneResizeDirection.init(rawValue:)) else {
            // Unreachable: the coordinator pre-validates the relative path.
            return .noAdjacentBorder(paneID: paneUUID, direction: inputs.direction ?? "")
        }

        let orientationMatches = candidates.filter { $0.orientation == direction.splitOrientation }
        guard !orientationMatches.isEmpty else {
            return .noOrientationSplitAncestor(
                paneID: paneUUID,
                orientation: direction.splitOrientation,
                direction: direction.rawValue
            )
        }

        guard let candidate = orientationMatches.first(where: {
            $0.paneInFirstChild == direction.requiresPaneInFirstChild
        }) else {
            return .noAdjacentBorder(paneID: paneUUID, direction: direction.rawValue)
        }

        guard let amount = inputs.amount else {
            return localFallbackUnavailable
        }
        let delta = CGFloat(amount) / candidate.axisPixels
        let requested = candidate.dividerPosition + (direction.dividerDeltaSign * delta)
        let clamped = min(max(requested, 0.1), 0.9)
        guard ws.bonsplitController.setDividerPosition(clamped, forSplit: candidate.splitId, fromExternal: true) else {
            return .setDividerFailed(splitID: candidate.splitId)
        }

        let windowId = v2ResolveWindowId(tabManager: tabManager)
        return .relativeResized(
            windowID: windowId,
            workspaceID: ws.id,
            paneID: paneUUID,
            splitID: candidate.splitId,
            direction: direction.rawValue,
            amount: amount,
            oldDividerPosition: Double(candidate.dividerPosition),
            newDividerPosition: Double(clamped)
        )
    }

    // MARK: - swap

    func controlPaneSwap(
        sourcePaneID: UUID,
        targetPaneID: UUID,
        requestedFocus: Bool
    ) -> ControlPaneSwapResolution {
        let focus = v2FocusAllowed(requested: requestedFocus)
        guard let located = v2LocatePane(sourcePaneID) else {
            return .sourcePaneNotFound(sourcePaneID)
        }
        let workspace = located.workspace
        guard let targetPane = workspace.bonsplitController.allPaneIds.first(where: {
            $0.id == targetPaneID
        }), let sourcePane = workspace.bonsplitController.allPaneIds.first(where: {
            $0.id == sourcePaneID
        }) else {
            return .targetPaneNotFound(targetPaneID)
        }

        guard let selectedSourceTab = workspace.bonsplitController.selectedTab(inPane: sourcePane),
              let selectedTargetTab = workspace.bonsplitController.selectedTab(inPane: targetPane),
              let sourceSurfaceId = workspace.panelIdFromSurfaceId(selectedSourceTab.id),
              let targetSurfaceId = workspace.panelIdFromSurfaceId(selectedTargetTab.id) else {
            return .bothPanesNeedSurface
        }

        var sourcePlaceholder: UUID?
        var targetPlaceholder: UUID?
        if workspace.bonsplitController.tabs(inPane: sourcePane).count <= 1 {
            sourcePlaceholder = workspace.newTerminalSurface(
                inPane: sourcePane,
                focus: false,
                allowTextBoxFocusDefault: false,
                inheritStartupWork: false
            )?.id
            if sourcePlaceholder == nil {
                return .sourcePlaceholderFailed
            }
        }
        if workspace.bonsplitController.tabs(inPane: targetPane).count <= 1 {
            targetPlaceholder = workspace.newTerminalSurface(
                inPane: targetPane,
                focus: false,
                allowTextBoxFocusDefault: false,
                inheritStartupWork: false
            )?.id
            if targetPlaceholder == nil {
                return .targetPlaceholderFailed
            }
        }

        guard workspace.moveSurface(panelId: sourceSurfaceId, toPane: targetPane, focus: false) else {
            return .moveSourceFailed
        }
        guard workspace.moveSurface(panelId: targetSurfaceId, toPane: sourcePane, focus: false) else {
            return .moveTargetFailed
        }

        if let sourcePlaceholder {
            _ = workspace.closePanel(sourcePlaceholder, force: true)
        }
        if let targetPlaceholder {
            _ = workspace.closePanel(targetPlaceholder, force: true)
        }
        if focus {
            workspace.bonsplitController.focusPane(targetPane)
        }
        return .swapped(
            windowID: v2ResolveWindowId(tabManager: located.tabManager) ?? UUID(),
            workspaceID: workspace.id,
            sourcePaneID: sourcePaneID,
            targetPaneID: targetPaneID,
            sourceSurfaceID: sourceSurfaceId,
            targetSurfaceID: targetSurfaceId
        )
    }

    // MARK: - break

    func controlPaneBreak(
        routing: ControlRoutingSelectors,
        paneID: UUID?,
        surfaceID: UUID?,
        requestedFocus: Bool
    ) -> ControlPaneBreakResolution {
        guard let tabManager = resolveTabManager(routing: routing) else {
            return .tabManagerUnavailable
        }
        let focus = v2FocusAllowed(requested: requestedFocus)
        guard let sourceWorkspace = resolveWorkspace(routing: routing, tabManager: tabManager) else {
            return .workspaceNotFound
        }

        let sourcePane: PaneID? = {
            if let paneID {
                return sourceWorkspace.bonsplitController.allPaneIds.first(where: { $0.id == paneID })
            }
            return sourceWorkspace.bonsplitController.focusedPaneId
        }()

        let resolvedSurfaceId: UUID? = {
            if let surfaceID { return surfaceID }
            if let sourcePane,
               let selected = sourceWorkspace.bonsplitController.selectedTab(inPane: sourcePane) {
                return sourceWorkspace.panelIdFromSurfaceId(selected.id)
            }
            return sourceWorkspace.focusedPanelId
        }()
        guard let surfaceId = resolvedSurfaceId else {
            return .noSourceSurface
        }
        guard sourceWorkspace.panels[surfaceId] != nil else {
            return .surfaceNotFound(surfaceId)
        }
        let sourceIndex = sourceWorkspace.indexInPane(forPanelId: surfaceId)
        let sourcePaneForRollback = sourceWorkspace.paneId(forPanelId: surfaceId)

        guard let detached = sourceWorkspace.detachSurface(panelId: surfaceId) else {
            return .detachFailed
        }

        guard let destinationWorkspace = tabManager.addWorkspace(
            fromDetachedSurface: detached,
            select: focus
        ) else {
            if let sourcePaneForRollback {
                _ = sourceWorkspace.attachDetachedSurface(
                    detached,
                    inPane: sourcePaneForRollback,
                    atIndex: sourceIndex,
                    focus: true
                )
            }
            return .createWorkspaceFailed
        }
        guard let destinationPaneId = destinationWorkspace.paneId(forPanelId: surfaceId)?.id else {
            return .destinationPaneUnresolved(workspaceID: destinationWorkspace.id, surfaceID: surfaceId)
        }
        let windowId = v2ResolveWindowId(tabManager: tabManager)
        return .broken(
            windowID: windowId,
            workspaceID: destinationWorkspace.id,
            paneID: destinationPaneId,
            surfaceID: surfaceId
        )
    }

    // MARK: - join

    func controlPaneJoin(
        targetPaneID: UUID,
        surfaceID: UUID?,
        sourcePaneID: UUID?,
        hasFocusParam: Bool,
        focus: Bool
    ) -> ControlPaneJoinResolution {
        var resolvedSurfaceId = surfaceID
        if resolvedSurfaceId == nil, let sourcePaneID {
            guard let sourceLocated = v2LocatePane(sourcePaneID),
                  let selected = sourceLocated.workspace.bonsplitController.selectedTab(inPane: sourceLocated.paneId),
                  let selectedSurface = sourceLocated.workspace.panelIdFromSurfaceId(selected.id) else {
                return .sourceSurfaceUnresolved(sourcePaneID: sourcePaneID)
            }
            resolvedSurfaceId = selectedSurface
        }
        guard let surfaceId = resolvedSurfaceId else {
            return .missingSurface
        }

        var moveParams: [String: Any] = [
            "surface_id": surfaceId.uuidString,
            "pane_id": targetPaneID.uuidString,
        ]
        if hasFocusParam {
            moveParams["focus"] = focus
        }
        return .moved(v2SurfaceMoveControlResult(params: moveParams))
    }

    private func v2SurfaceMoveControlResult(params: [String: Any]) -> ControlCallResult {
        switch v2SurfaceMove(params: params) {
        case let .ok(payload):
            return .ok(JSONValue(foundationObject: payload) ?? .object([:]))
        case let .err(code, message, data):
            return .err(
                code: code,
                message: message,
                data: data.flatMap { JSONValue(foundationObject: $0) }
            )
        }
    }

    // MARK: - last

    func controlPaneLast(routing: ControlRoutingSelectors) -> ControlPaneLastResolution {
        guard let tabManager = resolveTabManager(routing: routing) else {
            return .tabManagerUnavailable
        }
        guard let ws = resolveWorkspace(routing: routing, tabManager: tabManager) else {
            return .workspaceNotFound
        }
        guard let focused = ws.bonsplitController.focusedPaneId else {
            return .noFocusedPane
        }
        guard let target = ws.bonsplitController.allPaneIds.first(where: { $0.id != focused.id }) else {
            return .noAlternatePane
        }

        ws.bonsplitController.focusPane(target)
        let selectedSurfaceId = ws.bonsplitController.selectedTab(inPane: target)
            .flatMap { ws.panelIdFromSurfaceId($0.id) }
        let windowId = v2ResolveWindowId(tabManager: tabManager)
        return .focused(
            windowID: windowId,
            workspaceID: ws.id,
            paneID: target.id,
            selectedSurfaceID: selectedSurfaceId
        )
    }
}

/// Where a `pane.create` / `surface.create` request should land: the main-area
/// workspace split, or the app-wide right-sidebar Dock.
enum ControlPlacementResolution: Equatable {
    case workspace
    case dock
    case invalid(String)
}

/// Resolves the raw `placement` param. Absent → `.workspace`; `dock` → `.dock`;
/// any other non-empty value → `.invalid`. Shared by the pane and surface
/// create paths.
func resolveControlPlacement(_ raw: String?) -> ControlPlacementResolution {
    guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
          !trimmed.isEmpty else {
        return .workspace
    }
    switch trimmed {
    case "workspace", "main", "content", "split":
        return .workspace
    case "dock", "rightsidebardock", "right-sidebar-dock", "sidebar":
        return .dock
    default:
        return .invalid(raw ?? trimmed)
    }
}
