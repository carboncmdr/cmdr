import AppKit
import Bonsplit
import CmdrTerminal
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

private final class StageManagerRightSidebarResponder: NSView, FeedKeyboardFocusResponder {
    override var acceptsFirstResponder: Bool { true }
}

@MainActor
@Suite("Window activation", .serialized)
struct GhosttyEnsureFocusWindowActivationTests {
    @Test
    func allowsActivationForActiveManager() {
        let activeManager = TabManager()
        let otherManager = TabManager()
        let targetWindow = NSWindow()
        let otherWindow = NSWindow()

        #expect(
            shouldAllowEnsureFocusWindowActivation(
                activeTabManager: activeManager,
                targetTabManager: activeManager,
                keyWindow: targetWindow,
                mainWindow: targetWindow,
                targetWindow: targetWindow,
                applicationIsActive: true
            )
        )
        #expect(!shouldAllowEnsureFocusWindowActivation(
            activeTabManager: activeManager,
            targetTabManager: otherManager,
            keyWindow: otherWindow,
            mainWindow: otherWindow,
            targetWindow: targetWindow,
            applicationIsActive: true
        ))
    }

    @Test
    func blocksDeferredActivationWhenApplicationIsInactive() {
        let manager = TabManager()
        let targetWindow = NSWindow()

        #expect(!shouldAllowEnsureFocusWindowActivation(
            activeTabManager: manager,
            targetTabManager: manager,
            keyWindow: targetWindow,
            mainWindow: targetWindow,
            targetWindow: targetWindow,
            applicationIsActive: false
        ))
    }

    @Test
    func allowsActivationWhenAppHasNoKeyAndNoMainWindow() {
        let targetManager = TabManager()
        let targetWindow = NSWindow()

        #expect(
            shouldAllowEnsureFocusWindowActivation(
                activeTabManager: nil,
                targetTabManager: targetManager,
                keyWindow: nil,
                mainWindow: nil,
                targetWindow: targetWindow,
                applicationIsActive: true
            )
        )
        #expect(!shouldAllowEnsureFocusWindowActivation(
            activeTabManager: nil,
            targetTabManager: targetManager,
            keyWindow: NSWindow(),
            mainWindow: nil,
            targetWindow: targetWindow,
            applicationIsActive: true
        ))
        #expect(!shouldAllowEnsureFocusWindowActivation(
            activeTabManager: nil,
            targetTabManager: targetManager,
            keyWindow: nil,
            mainWindow: NSWindow(),
            targetWindow: targetWindow,
            applicationIsActive: true
        ))
    }




    @Test
    func notificationFlashCoalescesWhileAnimationIsActive() throws {
        let tabManager = TabManager(autoWelcomeIfNeeded: false)
        let workspace = tabManager.addWorkspace(select: true)
        defer {
            if tabManager.tabs.contains(where: { $0.id == workspace.id }) {
                tabManager.closeWorkspace(workspace)
            }
        }

        let terminalPanel = try #require(workspace.focusedTerminalPanel)
        GhosttySurfaceScrollView.resetFlashCounts()

        terminalPanel.hostedView.triggerFlash(style: .notification)
        terminalPanel.hostedView.triggerFlash(style: .notification)
        #expect(GhosttySurfaceScrollView.flashCount(for: terminalPanel.id) == 1)

        terminalPanel.hostedView.triggerFlash(style: .navigation)
        #expect(GhosttySurfaceScrollView.flashCount(for: terminalPanel.id) == 2)
    }


    @Test
    func backgroundTerminalBellMarksPaneUnreadWithoutFocusingIt() async throws {
        try await AppContextSerialGate.withExclusiveAppContext {
            let previousAppDelegate = AppDelegate.shared
            let appDelegate = AppDelegate()
            defer {
                appDelegate.tabManager = nil
                AppDelegate.shared = previousAppDelegate
            }

            let tabManager = TabManager(autoWelcomeIfNeeded: false)
            appDelegate.tabManager = tabManager
            let targetWorkspace = tabManager.addWorkspace(select: true)
            let targetTerminal = try #require(targetWorkspace.focusedTerminalPanel)
            let targetPanelID = try #require(targetWorkspace.focusedPanelId)
            let selectedWorkspace = tabManager.addWorkspace(select: true)
            defer {
                if tabManager.tabs.contains(where: { $0.id == targetWorkspace.id }) {
                    tabManager.closeWorkspace(targetWorkspace)
                }
                if tabManager.tabs.contains(where: { $0.id == selectedWorkspace.id }) {
                    tabManager.closeWorkspace(selectedWorkspace)
                }
            }

            #expect(targetWorkspace.manualUnreadPanelIds.isEmpty)
            #expect(tabManager.selectedTabId == selectedWorkspace.id)

            let presentation = TerminalBellPresentation(
                systemSoundEnabled: false,
                customAudioPath: nil,
                customAudioVolume: 0.5,
                visualBellEnabled: true
            )
            GhosttyApp.shared.ringBell(
                surface: targetTerminal.surface,
                presentation: presentation
            )
            GhosttyApp.shared.ringBell(
                surface: targetTerminal.surface,
                presentation: presentation
            )

            #expect(targetWorkspace.manualUnreadPanelIds == Set([targetPanelID]))
            #expect(tabManager.selectedTabId == selectedWorkspace.id)
        }
    }




}
