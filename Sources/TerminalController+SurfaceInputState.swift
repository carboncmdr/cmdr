import CmdrTerminal
import Foundation

extension TerminalController {
    /// `surface.input_state`: whether typing into a terminal could disturb a
    /// human's input. The agent prompt heuristics were removed with the agent
    /// integrations, so the report is always `unknown` for a live terminal.
    /// `cmdr send` checks this before typing.
    ///
    /// Takes `surface_id`, or `workspace_id` for that workspace's focused
    /// surface. The draft text itself is never returned, only its length.
    nonisolated func v2SurfaceInputState(params: [String: Any]) -> V2CallResult {
        v2MainSync { self.v2RefreshKnownRefs() }
        let requestedSurface = v2UUID(params, "surface_id")
        let tabManager = requestedSurface == nil ? v2ResolveTabManager(params: params) : nil
        return v2MainSync { () -> V2CallResult in
            let workspace: Workspace
            let surfaceId: UUID
            if let requestedSurface {
                guard let located = AppDelegate.shared?.workspaceContainingPanel(
                    panelId: requestedSurface,
                    preferredWorkspaceId: self.v2UUID(params, "workspace_id")
                ) else {
                    return .err(code: "not_found", message: self.controlSurfaceNotFoundMessage(), data: nil)
                }
                workspace = located.workspace
                surfaceId = requestedSurface
            } else {
                guard let tabManager,
                      let resolved = self.v2ResolveWorkspace(params: params, tabManager: tabManager),
                      let focused = resolved.focusedPanelId else {
                    return .err(code: "not_found", message: self.controlSurfaceNotFoundMessage(), data: nil)
                }
                workspace = resolved
                surfaceId = focused
            }

            var payload: [String: Any] = [
                "surface_id": surfaceId.uuidString,
                "workspace_id": workspace.id.uuidString,
                "agent": false,
                "lifecycle": "unknown",
                "waiting_on_human": false,
            ]
            guard workspace.panels[surfaceId] is TerminalPanel else {
                payload["terminal"] = false
                payload["state"] = "unknown"
                return .ok(payload)
            }
            payload["terminal"] = true
            payload["state"] = "unknown"
            payload["blocks_typing"] = false
            return .ok(payload)
        }
    }
}
