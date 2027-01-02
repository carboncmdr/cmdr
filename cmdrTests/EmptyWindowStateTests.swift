import AppKit
import CmdrSettings
import Foundation
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

/// A @MainActor Swift Testing body already runs inside a main queue block, so
/// the main queue cannot drain until the test returns and every
/// `drainMainQueue` call spins the run loop until its timeout. Spin briefly.
private let emptyWindowMainQueueSpin: TimeInterval = 0.1

/// Contract for https://github.com/carboncmdr/cmdr/issues/2.
///
/// Closing the last workspace — through the tab-strip X, Cmd+W, middle click,
/// an explicit workspace close, or a child-process exit — must leave the
/// window open in an empty state (no workspaces, no tabs, `selectedTabId`
/// nil) instead of closing the window and quitting the app. Only a
/// window-level close (red button, Close Window, Cmd+Q) may quit.
///
/// Restoring an empty session snapshot must not fabricate a fallback
/// workspace, and the empty window must be able to create its first
/// workspace through the sidebar "+" / command-palette path
/// (`addWorkspaceIfActive`). "Keep Workspace Open"
/// (`closeWorkspaceOnLastSurfaceShortcut == false`) keeps its existing
/// behavior: the workspace survives and gets a replacement terminal.
@MainActor
@Suite("Empty window state after closing the last workspace", .serialized, .exclusiveAppContext)
struct EmptyWindowStateTests {
    private static let closeWorkspaceOnLastSurfaceKey = "closeWorkspaceOnLastSurfaceShortcut"

    private func drainMainQueueForCloseTest(timeout: TimeInterval = emptyWindowMainQueueSpin) {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        } while Date() < deadline
    }


    /// Installs a throwaway `AppDelegate` so the close paths' window-close
    /// requests land on a delegate this test owns instead of the host app.
    private func withThrowawayAppDelegate(_ run: (AppDelegate) throws -> Void) throws {
        _ = NSApplication.shared
        let previousAppDelegate = AppDelegate.shared
        let appDelegate = AppDelegate()
        AppDelegate.shared = appDelegate
        defer { AppDelegate.shared = previousAppDelegate }
        try run(appDelegate)
    }

    // MARK: - New contract









    @Test("A plain New Window starts as an empty window")
    func plainMainWindowStartsEmpty() throws {
        let appDelegate = try #require(AppDelegate.shared)
        let windowId = appDelegate.createMainWindow()
        defer { closeMainWindowForEmptyStateTest(appDelegate, windowId: windowId) }

        let manager = try #require(appDelegate.tabManagerFor(windowId: windowId))
        #expect(manager.tabs.isEmpty, "A plain New Window must not fabricate a workspace")
        #expect(manager.selectedTabId == nil)
        #expect(
            manager.hasEmptiedAllWorkspaces,
            "Startup recovery (#399) must not refill an intentionally empty window"
        )
    }

    @Test("An explicit working directory still creates its initial workspace")
    func explicitWorkingDirectoryCreatesTheInitialWorkspace() throws {
        let appDelegate = try #require(AppDelegate.shared)
        let windowId = appDelegate.createMainWindow(
            initialWorkingDirectory: NSTemporaryDirectory()
        )
        defer { closeMainWindowForEmptyStateTest(appDelegate, windowId: windowId) }

        let manager = try #require(appDelegate.tabManagerFor(windowId: windowId))
        #expect(
            manager.tabs.count == 1,
            "An explicitly requested working directory must keep its initial workspace"
        )
        #expect(manager.selectedTabId == manager.tabs.first?.id)
    }

    @Test("An explicit terminal input still creates its initial workspace")
    func explicitTerminalInputCreatesTheInitialWorkspace() throws {
        let appDelegate = try #require(AppDelegate.shared)
        let windowId = appDelegate.createMainWindow(initialTerminalInput: "echo hi")
        defer { closeMainWindowForEmptyStateTest(appDelegate, windowId: windowId) }

        let manager = try #require(appDelegate.tabManagerFor(windowId: windowId))
        #expect(
            manager.tabs.count == 1,
            "An explicitly requested terminal input must keep its initial workspace"
        )
        #expect(manager.selectedTabId == manager.tabs.first?.id)
    }

    /// Retires a main window created by ``createMainWindow`` and waits for its
    /// `MainWindowContext` to go away. A half-closed window would otherwise
    /// leak its manager and workspaces into the next test in this suite.
    private func closeMainWindowForEmptyStateTest(_ appDelegate: AppDelegate, windowId: UUID) {
        guard let window = appDelegate.windowForMainWindowId(windowId) else { return }
        let previousConfirmationHandler = appDelegate.debugCloseMainWindowConfirmationHandler
        appDelegate.debugCloseMainWindowConfirmationHandler = { _ in true }
        defer { appDelegate.debugCloseMainWindowConfirmationHandler = previousConfirmationHandler }
        window.animationBehavior = .none
        window.orderOut(nil)
        window.close()
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline,
              appDelegate.mainWindowContexts.values.contains(where: { $0.windowId == windowId }) {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
    }

    // MARK: - Regressions





}
