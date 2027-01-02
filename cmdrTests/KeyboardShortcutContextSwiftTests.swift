import AppKit
import CmdrSettings
import Foundation
import Testing
@testable import CmdrSettingsUI

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
private typealias SimulatorStoredShortcut = cmdr_DEV.StoredShortcut
#elseif canImport(cmdr)
@testable import cmdr
private typealias SimulatorStoredShortcut = cmdr.StoredShortcut
#endif

@Suite("Keyboard shortcut context")
struct KeyboardShortcutContextSwiftTests {
    @Test("Bulk notification shortcuts are shared, visible, and unbound by default")
    func bulkNotificationShortcutsAreSharedVisibleAndUnbound() throws {
        let actions: [KeyboardShortcutSettings.Action] = [
            .markAllNotificationsRead,
            .clearAllNotifications,
        ]

        for action in actions {
            #expect(action.defaultShortcut.isUnbound)
            #expect(action.shortcutContext == .application)
            #expect(KeyboardShortcutSettings.settingsVisibleActions.contains(action))

            let sharedAction = try #require(ShortcutAction(rawValue: action.rawValue))
            #expect(sharedAction.defaultShortcut == nil)
            #expect(sharedAction.defaultFocusWhenClause == .always)
            #expect(ShortcutAction.settingsVisibleActions.contains(sharedAction))
        }
    }

    @Test("focus history and browser history partition their shared default shortcuts by focus")
    func focusAndBrowserHistoryContextsAreMutuallyExclusive() throws {
        let pairs: [(KeyboardShortcutSettings.Action, KeyboardShortcutSettings.Action)] = [
            (.focusHistoryBack, .browserBack),
            (.focusHistoryForward, .browserForward),
        ]
        let outsideBrowserWhen: ShortcutWhenClause = .not(.atom(.browserFocus))

        for (focusHistoryAction, browserAction) in pairs {
            let focusHistoryContext = focusHistoryAction.shortcutContext
            let browserContext = browserAction.shortcutContext
            let sharedDefault = focusHistoryAction.defaultShortcut
            let settingsAction = try #require(ShortcutAction(rawValue: focusHistoryAction.rawValue))

            #expect(sharedDefault == browserAction.defaultShortcut)
            #expect(focusHistoryContext.isAvailable(
                focusedBrowserPanel: false,
                focusedMarkdownPanel: false,
                rightSidebarFocused: false
            ))
            #expect(focusHistoryContext.isAvailable(
                focusedBrowserPanel: false,
                focusedMarkdownPanel: false,
                rightSidebarFocused: true
            ))
            #expect(!focusHistoryContext.isAvailable(
                focusedBrowserPanel: true,
                focusedMarkdownPanel: false,
                rightSidebarFocused: false
            ))
            #expect(browserContext.isAvailable(
                focusedBrowserPanel: true,
                focusedMarkdownPanel: false,
                rightSidebarFocused: false
            ))
            #expect(!focusHistoryContext.overlaps(browserContext))
            #expect(focusHistoryContext.defaultWhenClause == outsideBrowserWhen)
            #expect(settingsAction.defaultFocusWhenClause == outsideBrowserWhen)
            #expect(!focusHistoryAction.conflicts(
                with: browserAction.defaultShortcut,
                proposedAction: browserAction,
                configuredShortcut: sharedDefault
            ))
        }
    }

    @Test("Simulator shortcuts are configurable, scoped, and priority routed")
    func simulatorShortcutPolicy() throws {
        let actions = KeyboardShortcutSettings.Action.simulatorActions
        #expect(actions.map(\.rawValue) == [
            "simulatorHome",
            "simulatorRotateLeft",
            "simulatorRotateRight",
            "simulatorToggleAppearance",
            "simulatorToggleSoftwareKeyboard",
        ])
        #expect(actions.allSatisfy { $0.shortcutContext == .simulatorPanel })
        #expect(actions.allSatisfy { $0.hasPriorityShortcutRouting })

        let expected: [KeyboardShortcutSettings.Action: SimulatorStoredShortcut] = [
            .simulatorHome: SimulatorStoredShortcut(key: "h", command: true, shift: true, option: false, control: false),
            .simulatorRotateLeft: SimulatorStoredShortcut(key: "←", command: true, shift: false, option: false, control: false),
            .simulatorRotateRight: SimulatorStoredShortcut(key: "→", command: true, shift: false, option: false, control: false),
            .simulatorToggleAppearance: SimulatorStoredShortcut(key: "a", command: true, shift: true, option: false, control: false),
            .simulatorToggleSoftwareKeyboard: SimulatorStoredShortcut(key: "k", command: true, shift: false, option: false, control: false),
        ]
        for action in actions {
            #expect(action.defaultShortcut == expected[action])
            let shared = try #require(ShortcutAction(rawValue: action.rawValue))
            #expect(shared.defaultFocusWhenClause == action.shortcutContext.defaultWhenClause)
            #expect(shared.hasPriorityShortcutRouting == action.hasPriorityShortcutRouting)
            #expect(ShortcutAction.settingsVisibleActions.contains(shared))
        }
    }


    @Test("reopen last closed default yields to an explicit workspace binding")
    func reopenLastClosedDefaultYieldsToExplicitWorkspaceBinding() {
        let workspaceAction = KeyboardShortcutSettings.Action.reopenClosedWorkspace
        let reopenLastClosedAction = KeyboardShortcutSettings.Action.reopenClosedBrowserPanel
        let commandShiftT = reopenLastClosedAction.defaultShortcut

        let resolved = KeyboardShortcutSettings.defaultShortcutResolvingLegacyConflicts(
            for: reopenLastClosedAction,
            explicitlyConfiguredShortcut: { action in
                action == workspaceAction ? commandShiftT : nil
            }
        )

        #expect(resolved == nil)
        #expect(KeyboardShortcutSettings.defaultShortcutResolvingLegacyConflicts(
            for: reopenLastClosedAction,
            explicitlyConfiguredShortcut: { _ in nil }
        ) == commandShiftT)
        #expect(KeyboardShortcutSettings.defaultShortcutResolvingLegacyConflicts(
            for: reopenLastClosedAction,
            explicitlyConfiguredShortcut: { action in
                action == workspaceAction ? .unbound : nil
            }
        ) == nil)
    }


    @Test("browser or file preview text editor context availability and overlap")
    func browserOrFilePreviewTextEditorContextAvailabilityAndOverlap() {
        let context = KeyboardShortcutSettings.Action.browserZoomIn.shortcutContext

        #expect(context == .browserOrFilePreviewTextEditor)
        #expect(context.isAvailable(
            focusedBrowserPanel: true,
            focusedMarkdownPanel: false,
            focusedFilePreviewTextEditor: false,
            rightSidebarFocused: false
        ))
        #expect(context.isAvailable(
            focusedBrowserPanel: false,
            focusedMarkdownPanel: false,
            focusedFilePreviewTextEditor: true,
            rightSidebarFocused: false
        ))
        #expect(context.isAvailable(
            focusedBrowserPanel: true,
            focusedMarkdownPanel: false,
            focusedFilePreviewTextEditor: true,
            rightSidebarFocused: false
        ))
        #expect(!context.isAvailable(
            focusedBrowserPanel: false,
            focusedMarkdownPanel: false,
            focusedFilePreviewTextEditor: false,
            rightSidebarFocused: false
        ))

        #expect(context.overlaps(KeyboardShortcutSettings.Action.browserReload.shortcutContext))
        #expect(!context.overlaps(KeyboardShortcutSettings.Action.switchRightSidebarToFiles.shortcutContext))
        #expect(context.overlaps(KeyboardShortcutSettings.Action.renameTab.shortcutContext))
    }

    @Test("view zoom context still forwards menu equivalent shortcuts to focused terminal")
    func viewZoomContextStillForwardsMenuEquivalentShortcutsToFocusedTerminal() {
        #expect(KeyboardShortcutSettings.Action.browserReload.shortcutContext.forwardsMenuEquivalentToFocusedTerminal)
        #expect(KeyboardShortcutSettings.Action.browserZoomIn.shortcutContext.forwardsMenuEquivalentToFocusedTerminal)
        #expect(KeyboardShortcutSettings.Action.browserZoomOut.shortcutContext.forwardsMenuEquivalentToFocusedTerminal)
        #expect(KeyboardShortcutSettings.Action.browserZoomReset.shortcutContext.forwardsMenuEquivalentToFocusedTerminal)
        #expect(!KeyboardShortcutSettings.Action.markdownZoomIn.shortcutContext.forwardsMenuEquivalentToFocusedTerminal)
        #expect(!KeyboardShortcutSettings.Action.renameTab.shortcutContext.forwardsMenuEquivalentToFocusedTerminal)
    }

    @MainActor
    @Test("view zoom route prefers text preview before browser fallback")
    func viewZoomRoutePrefersTextPreviewBeforeBrowserFallback() {
        let manager = ZoomRouteRecordingTabManager(browserResult: true, textPreviewResult: true)

        #expect(manager.zoomInFocusedBrowserOrTextFilePreview())
        #expect(manager.calls == ["text"])
    }

    @MainActor
    @Test("view zoom route does not fall back when text preview reports no-op")
    func viewZoomRouteDoesNotFallBackWhenTextPreviewReportsNoOp() {
        let manager = ZoomRouteRecordingTabManager(browserResult: true, textPreviewResult: false)

        #expect(!manager.zoomInFocusedBrowserOrTextFilePreview())
        #expect(manager.calls == ["text"])
    }

    @MainActor
    @Test("view zoom route falls back to browser when no text preview target exists")
    func viewZoomRouteFallsBackToBrowserWhenNoTextPreviewTargetExists() {
        let manager = ZoomRouteRecordingTabManager(browserResult: true, textPreviewResult: nil)

        #expect(manager.zoomInFocusedBrowserOrTextFilePreview())
        #expect(manager.calls == ["browser"])
    }

    /// Regression coverage for https://github.com/manaflow-ai/cmux/issues/1456.
    @MainActor
    @Test("view zoom route changes the focused terminal's font size")
    func viewZoomRouteChangesTheFocusedTerminalFontSize() {
        let manager = ZoomRouteRecordingTabManager(browserResult: nil, textPreviewResult: nil, terminalResult: true)

        #expect(manager.zoomInFocusedBrowserOrTextFilePreview())
        #expect(manager.zoomOutFocusedBrowserOrTextFilePreview())
        #expect(manager.resetZoomFocusedBrowserOrTextFilePreview())
        #expect(manager.calls == [
            "terminal:increase_font_size:1",
            "terminal:decrease_font_size:1",
            "terminal:reset_font_size",
        ])
    }

    @MainActor
    @Test("view zoom route keeps a focused browser ahead of the terminal")
    func viewZoomRouteKeepsAFocusedBrowserAheadOfTheTerminal() {
        let manager = ZoomRouteRecordingTabManager(browserResult: false, textPreviewResult: nil, terminalResult: true)

        #expect(!manager.zoomInFocusedBrowserOrTextFilePreview())
        #expect(manager.calls == ["browser"])
    }

    @MainActor
    @Test("view zoom route propagates unhandled browser result when text preview target is absent")
    func viewZoomRoutePropagatesUnhandledBrowserResultWhenTextPreviewTargetIsAbsent() {
        let manager = ZoomRouteRecordingTabManager(browserResult: false, textPreviewResult: nil)

        #expect(!manager.zoomInFocusedBrowserOrTextFilePreview())
        #expect(!manager.zoomOutFocusedBrowserOrTextFilePreview())
        #expect(!manager.resetZoomFocusedBrowserOrTextFilePreview())
        #expect(manager.calls == [
            "browser",
            "browser",
            "browser",
        ])
    }

    @MainActor
    @Test("view zoom route uses text preview target for every zoom action")
    func viewZoomRouteUsesTextPreviewTargetForEveryZoomAction() {
        let manager = ZoomRouteRecordingTabManager(browserResult: true, textPreviewResult: false)

        #expect(!manager.zoomOutFocusedBrowserOrTextFilePreview())
        #expect(!manager.resetZoomFocusedBrowserOrTextFilePreview())
        #expect(manager.calls == ["text", "text"])
    }




    @MainActor
    private static func withIsolatedShortcutSettings(
        _ body: () throws -> Void
    ) rethrows {
        let actionsWithPersistedShortcut = Set(
            KeyboardShortcutSettings.Action.allCases.filter {
                UserDefaults.standard.object(forKey: $0.defaultsKey) != nil
            }
        )
        let savedShortcutsByAction = Dictionary(
            uniqueKeysWithValues: actionsWithPersistedShortcut.map { action in
                (action, KeyboardShortcutSettings.shortcut(for: action))
            }
        )
        let originalSettingsFileStore = KeyboardShortcutSettings.installIsolatedTestFileStore(
            prefix: "cmdr-bulk-notification-shortcuts"
        )
        KeyboardShortcutSettings.resetAll()
#if DEBUG
        AppDelegate.shared?.debugResetShortcutRoutingStateForTesting(
            clearFocusedWindowOverride: false
        )
#endif
        defer {
            KeyboardShortcutSettings.settingsFileStore = originalSettingsFileStore
            for action in KeyboardShortcutSettings.Action.allCases {
                if actionsWithPersistedShortcut.contains(action),
                   let savedShortcut = savedShortcutsByAction[action] {
                    KeyboardShortcutSettings.setShortcut(savedShortcut, for: action)
                } else {
                    KeyboardShortcutSettings.resetShortcut(for: action)
                }
            }
#if DEBUG
            AppDelegate.shared?.debugResetShortcutRoutingStateForTesting(
                clearFocusedWindowOverride: false
            )
#endif
        }
        try body()
    }

    @MainActor
    private static func mainWindow(for windowId: UUID) -> NSWindow? {
        AppDelegate.shared?.windowForMainWindowId(windowId)
    }

    @MainActor
    private static func closeWindow(withId windowId: UUID) {
        guard let window = mainWindow(for: windowId) else { return }
        window.animationBehavior = .none
        window.orderOut(nil)
        window.close()
    }
}

extension CMDRCLIErrorOutputRegressionTests {
    @Test func testGeneralHelpListsSimulatorNamespace() throws {
        let cliPath = try bundledCLIPath()
        var environment = ProcessInfo.processInfo.environment
        environment["CMDR_CLI_SENTRY_DISABLED"] = "1"
        let result = runProcess(
            executablePath: cliPath,
            arguments: ["--help"],
            environment: environment,
            timeout: 5
        )

        XCTAssertFalse(result.timedOut, result.stdout)
        XCTAssertEqual(result.status, 0, result.stdout)
        XCTAssertTrue(result.stdout.contains("simulator <subcommand>"), result.stdout)
    }
}

@Suite("Stored shortcut physical-key matching")
struct StoredShortcutPhysicalKeyMatchingTests {
    @Test("recorded Option shortcut matches its physical key across layouts")
    func recordedOptionShortcutMatchesPhysicalKeyAcrossLayouts() {
        let shortcut = StoredShortcut(
            key: "1",
            command: false,
            shift: false,
            option: true,
            control: false,
            keyCode: 18
        )

        #expect(shortcut.matches(
            keyCode: 18,
            modifierFlags: [.option],
            eventCharacter: "&",
            layoutCharacterProvider: { _, _ in "&" }
        ))
        #expect(!shortcut.matches(
            keyCode: 19,
            modifierFlags: [.option],
            eventCharacter: "1",
            layoutCharacterProvider: { _, _ in "1" }
        ))
    }
}

private final class ZoomRouteRecordingTabManager: TabManager {
    private let browserResult: Bool?
    private let textPreviewResult: Bool?
    var calls: [String] = []

    private let terminalResult: Bool?

    init(browserResult: Bool?, textPreviewResult: Bool?, terminalResult: Bool? = nil) {
        self.browserResult = browserResult
        self.textPreviewResult = textPreviewResult
        self.terminalResult = terminalResult
        super.init(autoWelcomeIfNeeded: false)
    }

    override func performFocusedTerminalFontSizeAction(_ action: String) -> Bool? {
        guard let terminalResult else { return nil }
        calls.append("terminal:\(action)")
        return terminalResult
    }


}
