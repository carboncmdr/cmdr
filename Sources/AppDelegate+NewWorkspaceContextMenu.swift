import CmdrCloud
import AppKit
import Foundation

// MARK: - New-workspace plus-button context menu

@MainActor
final class NewWorkspaceContextMenuActionBox: NSObject {
    let windowId: UUID
    let action: CmdrResolvedConfigAction

    init(windowId: UUID, action: CmdrResolvedConfigAction) {
        self.windowId = windowId
        self.action = action
    }
}

extension AppDelegate {

    @discardableResult
    func showNewWorkspaceContextMenu(
        anchorView: NSView,
        event: NSEvent,
        debugSource: String = "titlebar.newWorkspace.contextMenu"
    ) -> Bool {
        let context = contextForMainWindow(anchorView.window)
            ?? mainWindowContext(forShortcutEvent: event, debugSource: debugSource)
            ?? preferredMainWindowContextForWorkspaceCreation(event: event, debugSource: debugSource)
        guard let context,
              let cmdrConfigStore = context.cmdrConfigStore else {
            return false
        }

        guard let menu = makeNewWorkspaceContextMenu(
            context: context,
            cmdrConfigStore: cmdrConfigStore
        ) else {
            return false
        }

        NSMenu.popUpContextMenu(menu, with: event, for: anchorView)
        return true
    }

    /// Pops the menu below `anchorView`, or at `location` (in `anchorView`
    /// coordinates) when the caller only knows where the click landed.
    @discardableResult
    func showNewWorkspaceContextMenu(
        anchorView: NSView,
        at location: NSPoint? = nil,
        debugSource: String = "titlebar.newWorkspace.contextMenu"
    ) -> Bool {
        let context = contextForMainWindow(anchorView.window)
            ?? preferredMainWindowContextForWorkspaceCreation(event: nil, debugSource: debugSource)
        guard let context,
              let cmdrConfigStore = context.cmdrConfigStore else {
            return false
        }

        guard let menu = makeNewWorkspaceContextMenu(
            context: context,
            cmdrConfigStore: cmdrConfigStore
        ) else {
            return false
        }

        menu.popUp(
            positioning: nil,
            at: location ?? NSPoint(x: 0, y: anchorView.bounds.maxY + 2),
            in: anchorView
        )
        return true
    }

    func makeNewWorkspaceContextMenu(
        context: MainWindowContext,
        cmdrConfigStore: CmdrConfigStore,
        isAuthenticated: Bool? = nil
    ) -> NSMenu? {
        let isAuthenticated = isAuthenticated ?? (AppDelegate.shared?.auth?.accountFlow.isAuthenticated == true)
        let model = NewWorkspaceMenuModel.build(
            newWorkspaceContextMenuItems: cmdrConfigStore.newWorkspaceContextMenuItems.filter { item in
                guard case .action(let menuAction) = item,
                      case .builtIn(let builtIn) = menuAction.action.action else { return true }
                return Self.isBuiltInActionAvailableInNewWorkspaceMenu(builtIn, isAuthenticated: isAuthenticated)
            },
            agentChatAction: resolvedBuiltInNewAgentChatAction(cmdrConfigStore: cmdrConfigStore),
            templateNames: savedLayoutNames(),
            loadedActions: cmdrConfigStore.loadedActions,
            newWorkspaceActionID: cmdrConfigStore.newWorkspaceActionID,
            deletable: { [weak self, weak cmdrConfigStore] action in
                guard let self, let cmdrConfigStore else { return false }
                return isDeletableGlobalAction(action, cmdrConfigStore: cmdrConfigStore)
            }
        )
        return renderNewWorkspaceContextMenu(
            model: model,
            context: context,
            cmdrConfigStore: cmdrConfigStore
        )
    }

    /// Feature gates for built-in plus-menu rows, evaluated when the menu
    /// opens (not at config load) so flag and setting flips apply at once.
    /// Mirrors the command palette's gates for the same actions.
    static func isBuiltInActionAvailableInNewWorkspaceMenu(
        _ action: CmdrSurfaceTabBarBuiltInAction,
        isAuthenticated: Bool? = nil
    ) -> Bool {
        switch action {
        case .newCloudWorkspace, .newCloudMachine, .cloudVM:
            return CloudMachinesFeature.isEnabled
                && (isAuthenticated ?? (AppDelegate.shared?.auth?.accountFlow.isAuthenticated == true))
        case .newBrowser, .newAgentChat:
            return BrowserAvailabilitySettings.isEnabled()
        case .newSimulator:
            return CmdrFeatureFlags.shared.isSimulatorEnabled
        case .mobileConnect:
            return false
        case .newWorkspace, .newTerminal, .splitRight, .splitDown,
             .copyWorkingDirectory, .copyProjectRoot, .copyScreen:
            return true
        }
    }

    private func savedLayoutNames() -> [String] {
        ((try? SavedLayoutStore().list()) ?? []).map(\.name)
    }

    private func resolvedBuiltInNewAgentChatAction(
        cmdrConfigStore: CmdrConfigStore
    ) -> CmdrResolvedConfigAction? {
        // Agent chat opens a browser surface; hide it when browser surfaces
        // are disabled, matching the command palette's browserDisabled gate.
        guard CmdrFeatureFlags.shared.isAgentChatUIEnabled else { return nil }
        guard BrowserAvailabilitySettings.isEnabled() else { return nil }
        let actionID = CmdrSurfaceTabBarBuiltInAction.newAgentChat.configID
        let action = cmdrConfigStore.resolvedAction(id: actionID)
            ?? .builtIn(.newAgentChat)
        guard shouldAppendBuiltInNewAgentChatMenuItem(
            action,
            actionID: actionID,
            cmdrConfigStore: cmdrConfigStore
        ) else {
            return nil
        }
        return action
    }

    private func shouldAppendBuiltInNewAgentChatMenuItem(
        _ action: CmdrResolvedConfigAction,
        actionID: String,
        cmdrConfigStore: CmdrConfigStore
    ) -> Bool {
        if action.newWorkspaceMenu == false { return false }
        let configuredActionIDs = Set(cmdrConfigStore.newWorkspaceContextMenuItems.compactMap { item -> String? in
            guard case .action(let menuAction) = item else { return nil }
            return menuAction.action.id
        })
        if configuredActionIDs.contains(actionID) { return false }
        return true
    }

    @objc func performNewWorkspaceContextMenuItem(_ sender: NSMenuItem) {
        guard let box = sender.representedObject as? NewWorkspaceContextMenuActionBox,
              let context = mainWindowContexts.values.first(where: { $0.windowId == box.windowId }),
              let window = resolvedWindow(for: context) else {
            NSSound.beep()
            return
        }
        let didExecute: Bool
        if case .builtIn(.newWorkspace) = box.action.action {
            didExecute = performNewWorkspaceAction(
                tabManager: context.tabManager,
                debugSource: "newWorkspace.contextMenu",
                skipConfiguredAction: true
            )
        } else {
            didExecute = executeConfiguredCmdrAction(box.action, context: context, preferredWindow: window)
        }
        guard didExecute else {
            NSSound.beep()
            return
        }
    }
}
