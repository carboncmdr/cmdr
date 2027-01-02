import AppKit
import CmdrAppKitSupportUI
import CmdrPanes
import CmdrControlSocket
import CmdrWindowing
import CmdrTerminalCore
import CmdrTerminal
import CmdrSettings
import CmdrSettingsUI
import CmdrWorkspaces
import SwiftUI
import Bonsplit
import CoreServices
import CoreGraphics
import Combine
import ObjectiveC.runtime
import Darwin
import CmdrFoundation
import os

// Minimal shims for small support types whose packages were removed in the slim
// pass. They preserve the core app surface without the removed feature logic.
struct FocusLogStore {
    func append(_ message: String) {}
    func snapshot() -> String { "" }
    func logPath() -> String { NSTemporaryDirectory() + "cmdr-focus.log" }
}

struct UITestDiagnosticsWriter {
    struct RenderDiagnostics {}
    func write(stage: String) {}
}

struct UpdateStateModel {}

final class CommandPaletteWindowStore {
    func registerWindow(_ windowId: UUID) {}
    func removeWindow(_ windowId: UUID) {}
    func markOpenRequested(_ windowId: UUID, now: TimeInterval) {}
    func clearPendingOpen(_ windowId: UUID) {}
    func pruneExpiredPendingOpenStates(now: TimeInterval) -> [(kind: Int, windowId: UUID, age: TimeInterval)] { [] }
    func isPendingOpenRaw(_ windowId: UUID) -> Bool { false }
    func beginEscapeSuppression(_ windowId: UUID, now: TimeInterval) {}
    func endEscapeSuppression(_ windowId: UUID) {}
    func shouldConsumeSuppressedEscape(_ windowId: UUID, now: TimeInterval) -> Bool { false }
    func recentRequestAge(_ windowId: UUID, now: TimeInterval) -> TimeInterval? { nil }
    func clearAllEscapeSuppression() {}
    func setVisible(_ visible: Bool, for windowId: UUID) -> (wasVisible: Bool, retainedPending: Bool) { (false, false) }
    func isVisible(_ windowId: UUID) -> Bool { false }
    func setSelectionIndex(_ index: Int, for windowId: UUID) {}
    func selectionIndex(_ windowId: UUID) -> Int { 0 }
    func setSnapshot(_ snapshot: CommandPaletteDebugSnapshot, for windowId: UUID) {}
    func snapshot(_ windowId: UUID) -> CommandPaletteDebugSnapshot { CommandPaletteDebugSnapshot() }
}

struct CommandPaletteDebugSnapshot {}

struct CommandPaletteRenameTarget {
    var userInfo: [AnyHashable: Any] = [:]
}

private enum CommandPaletteRequestKind {
    case commands, switcher, agentInbox, renameTab, rename, renameWorkspace, editWorkspaceDescription
    var marksPending: Bool { false }
    var notificationName: String { "com.cmdrterm.commandPalette.request" }
}

// MARK: - Slim-pass shims for removed feature seams

func cmdrDebugLog(_ message: @autoclosure () -> String) {}
func dlog(_ message: @autoclosure () -> String) {}
func cmdrCloseFocusedTerminalFindForEscape(event: NSEvent, appDelegate: AppDelegate) -> Bool { false }
func cmdrRememberFindSelectionBeforePanelFocusMove(tabManager: TabManager, window: NSWindow?) {}

private enum StubPaneFocusDirection { case left, right, up, down }
private enum StubDockPaneKind { case terminal, browser }
private enum StubGotoSplitDirection { case left, right, up, down }
private enum StubGotoSplitRoute {
    case direction(StubGotoSplitDirection)
    case previous
    case next
}
private enum StubMoveDirection { case left, right, up, down }
private enum StubFocusedDockCommand {
    case triggerFlash
    case toggleTerminalCopyMode
    case focusTextBoxInput
    case attachTextBoxFile
    case sendCtrlFToTerminal
    case pasteLastScreenshot
    case clearScreenKeepScrollback
    case closeOtherTabsInPane
    case renameSurface(presentingWindow: NSWindow?)
    case selectSurface(number: Int)
    case focusPane(StubPaneFocusDirection)
    case cyclePaneFocus(forward: Bool)
    case togglePaneZoom
    case selectNextSurface
    case selectPreviousSurface
    case focusHistoryBack
    case focusHistoryForward
    case focusHistoryLast
    case findNext
    case findPrevious
    case hideFind
    case useSelectionForFind
    case startFind
}

private func performFocusedDockShortcut(
    _ command: StubFocusedDockCommand,
    action: KeyboardShortcutSettings.Action,
    event: NSEvent?
) -> Bool { false }

private func routeSplitToFocusedDock(
    kind: StubDockPaneKind,
    direction: SplitDirection,
    action: KeyboardShortcutSettings.Action,
    preferredWindow: NSWindow?
) -> Bool { false }

private func routeCreateToFocusedDock(
    _ kind: StubDockPaneKind,
    focusAddressBar: Bool,
    action: KeyboardShortcutSettings.Action,
    preferredWindow: NSWindow?
) -> Any? { nil }

private func closeFocusedDockPanelForCommand(preferredWindow: NSWindow?) -> Bool { false }

private func matchesGhosttyGotoSplitFallback(event: NSEvent, route: StubGotoSplitRoute) -> Bool { false }
private func matchesLegacyPreviousSurfaceShortcut(event: NSEvent) -> Bool { false }
private func matchesLegacyNextSurfaceShortcut(event: NSEvent) -> Bool { false }
private func cmdrDebugNoop() {}

extension AppDelegate {
    func startPaneMemoryGuardrailIfNeeded() {}
    func handleMarkWorkspaceDoneShortcut(preferredWindow: NSWindow?) -> Bool { false }
    func handleSavedLayoutShortcut(_ event: NSEvent) -> Bool { false }
    func performToggleSplitZoomShortcut(tabManager: TabManager?) {}
    func reopenMostRecentlyClosedWorkspace(preferredTabManager: TabManager?) -> Bool { false }
    func isMenuBackedShortcutAction(_ action: KeyboardShortcutSettings.Action) -> Bool { false }
    func restoreWindowDockSessionSnapshot(
        forWindowId windowId: UUID,
        from snapshot: SessionWindowSnapshot?,
        excludingStableIdentities: Set<UUID>?,
        deferBrowserPanels: Bool
    ) {}
    func recordGotoSplitMoveIfNeeded(direction: StubMoveDirection) {}
    func recordGotoSplitSplitIfNeeded(direction: SplitDirection) {}
    func recordGotoSplitZoomIfNeeded(tabManager: TabManager?) {}
    func recordJumpUnreadFocusIfExpected(tabId: UUID, surfaceId: UUID?) {}
    func writeJumpUnreadTestData(_ updates: [String: String]) {}
}

private nonisolated let sudoApprovalLogger = Logger(
    subsystem: "com.cmdrterm.app",
    category: "SudoApproval"
)

private enum CmdrThemeNotifications {
    static let reloadConfig = Notification.Name("com.cmdrterm.themes.reload-config")
}

struct WorkspaceGroupNewWorkspaceTarget {
    let groupId: UUID
    let referenceWorkspaceId: UUID
    let placement: WorkspaceGroupNewPlacement
}

/// Owns debug-window coordinators at the application composition root.
@MainActor
final class CmdrDebugWindowsCoordinator {
    private let aboutTitlebarCoordinator: DebugWindowsCoordinator
#if DEBUG
    private lazy var sidebarFooterIconBalanceController =
        SidebarFooterIconBalanceDebugWindowController(decorator: decorator)
#endif
    private weak var decorator: (any WindowDecorating)?

    init(decorator: (any WindowDecorating)?) {
        self.decorator = decorator
        self.aboutTitlebarCoordinator = DebugWindowsCoordinator(
            decorator: decorator,
            copyText: { text in
                _ = GhosttyApp.terminalPasteboard.writeString(
                    text,
                    to: .general
                )
            }
        )
    }

    var aboutTitlebarStore: AboutTitlebarDebugStore {
        aboutTitlebarCoordinator.aboutTitlebarStore
    }

    func showAboutTitlebarDebugWindow() {
        aboutTitlebarCoordinator.showAboutTitlebarDebugWindow()
    }

#if DEBUG
    func showSidebarFooterIconBalanceWindow() {
        sidebarFooterIconBalanceController.show()
    }
#endif
}

/// Short-lived helper that watches for the next workspace to appear in a
/// TabManager and joins it to a target group. Used by group `+` context-menu
/// actions whose underlying executor creates the workspace asynchronously
/// (cloudVM in particular launches `cmdr vm base open` and returns immediately).
/// Subscribes to `tabManager.tabsPublisher` (the legacy Combine bridge fed by
/// every `tabs` mutation, regardless of whether a NotificationCenter event
/// fired) so VM workspaces, dropped attaches, or any other slow async path
/// is caught. Self-clears on first match, group disappearance, or a process
/// completion signal that either names the created workspace or reports launch
/// failure.
@MainActor
final class ConfiguredGroupActionAsyncWorkspaceObserver {
    static var pending: [ObjectIdentifier: ConfiguredGroupActionAsyncWorkspaceObserver] = [:]
    private let id = UUID()
    private weak var tabManager: TabManager?
    private let storedKey: ObjectIdentifier
    private let groupId: UUID
    private let placement: WorkspaceGroupNewPlacement
    private let referenceWorkspaceId: UUID?
    private var knownIds: Set<UUID>
    private var subscription: AnyCancellable?

    @discardableResult
    static func install(
        tabManager: TabManager,
        groupId: UUID,
        knownIds: Set<UUID>,
        placement: WorkspaceGroupNewPlacement,
        referenceWorkspaceId: UUID?
    ) -> UUID {
        let key = ObjectIdentifier(tabManager)
        pending[key]?.dispose()
        let watcher = ConfiguredGroupActionAsyncWorkspaceObserver(
            tabManager: tabManager,
            groupId: groupId,
            placement: placement,
            referenceWorkspaceId: referenceWorkspaceId,
            knownIds: knownIds
        )
        pending[key] = watcher
        watcher.subscription = tabManager.tabsPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak watcher] tabs in
                watcher?.checkForNewWorkspace(in: tabs)
            }
        return watcher.id
    }

    static func disposePending(tabManager: TabManager, observerId: UUID) {
        let key = ObjectIdentifier(tabManager)
        guard pending[key]?.id == observerId else { return }
        pending[key]?.dispose()
    }

    static func finishPending(tabManager: TabManager, observerId: UUID, workspaceId: UUID?) {
        let key = ObjectIdentifier(tabManager)
        guard let watcher = pending[key], watcher.id == observerId else { return }
        watcher.finish(workspaceId: workspaceId)
    }

    private init(
        tabManager: TabManager,
        groupId: UUID,
        placement: WorkspaceGroupNewPlacement,
        referenceWorkspaceId: UUID?,
        knownIds: Set<UUID>
    ) {
        self.tabManager = tabManager
        self.storedKey = ObjectIdentifier(tabManager)
        self.groupId = groupId
        self.placement = placement
        self.referenceWorkspaceId = referenceWorkspaceId
        self.knownIds = knownIds
    }

    private func checkForNewWorkspace(in tabs: [Workspace]) {
        guard let tabManager else { dispose(); return }
        guard tabManager.workspaceGroups.contains(where: { $0.id == groupId }) else {
            dispose()
            return
        }
        for tab in tabs where !knownIds.contains(tab.id) {
            tabManager.addWorkspaceToGroup(
                workspaceId: tab.id,
                groupId: groupId,
                placement: placement,
                referenceWorkspaceId: referenceWorkspaceId
            )
            dispose()
            return
        }
    }

    private func finish(workspaceId: UUID?) {
        defer { dispose() }
        guard let workspaceId, let tabManager else { return }
        guard tabManager.workspaceGroups.contains(where: { $0.id == groupId }) else { return }
        guard tabManager.tabs.contains(where: { $0.id == workspaceId }) else { return }
        tabManager.addWorkspaceToGroup(
            workspaceId: workspaceId,
            groupId: groupId,
            placement: placement,
            referenceWorkspaceId: referenceWorkspaceId
        )
    }

    private func dispose() {
        subscription?.cancel()
        subscription = nil
        // Remove by the key recorded at install time. The weak `tabManager`
        // may already be nil here (window closed mid-watch), and walking it
        // would silently leak the entry in the static `pending` dictionary
        // for the rest of the app session.
        Self.pending.removeValue(forKey: storedKey)
    }
}

#if DEBUG
enum CmdrTypingTiming {
    static let isEnabled: Bool = {
        let environment = ProcessInfo.processInfo.environment
        if environment["CMDR_TYPING_TIMING_LOGS"] == "1" || environment["CMDR_KEY_LATENCY_PROBE"] == "1" {
            return true
        }
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: "cmdrTypingTimingLogs") || defaults.bool(forKey: "cmdrKeyLatencyProbe")
    }()
    static let isVerboseProbeEnabled: Bool = {
        let environment = ProcessInfo.processInfo.environment
        if environment["CMDR_KEY_LATENCY_PROBE"] == "1" {
            return true
        }
        return UserDefaults.standard.bool(forKey: "cmdrKeyLatencyProbe")
    }()
    private static let delayLogThresholdMs: Double = 6.0
    private static let durationLogThresholdMs: Double = 1.0

    @inline(__always)
    static func start() -> TimeInterval? {
        guard isEnabled else { return nil }
        return ProcessInfo.processInfo.systemUptime
    }

    @inline(__always)
    static func logEventDelay(path: String, event: NSEvent) {
        guard isEnabled else { return }
        guard event.timestamp > 0 else { return }
        let delayMs = max(0, (ProcessInfo.processInfo.systemUptime - event.timestamp) * 1000.0)
        guard shouldLog(delayMs: delayMs, elapsedMs: nil) else { return }
        cmdrDebugLog("typing.delay probe=\(path) delayMs=\(format(delayMs)) \(eventFields(event))")
    }

    @inline(__always)
    static func logDuration(path: String, startedAt: TimeInterval?, event: NSEvent? = nil, extra: String? = nil) {
        CmdrMainThreadTurnProfiler.endMeasure(path, startedAt: startedAt)
        guard let startedAt else { return }
        let elapsedMs = max(0, (ProcessInfo.processInfo.systemUptime - startedAt) * 1000.0)
        let delayMs: Double? = {
            guard let event, event.timestamp > 0 else { return nil }
            return max(0, (ProcessInfo.processInfo.systemUptime - event.timestamp) * 1000.0)
        }()
        guard shouldLog(delayMs: delayMs, elapsedMs: elapsedMs) else { return }
        var line = "typing.timing probe=\(path) elapsedMs=\(format(elapsedMs))"
        if let event {
            line += " \(eventFields(event))"
            if let delayMs {
                line += " delayMs=\(format(delayMs))"
            }
        }
        if let extra, !extra.isEmpty {
            line += " \(extra)"
        }
        cmdrDebugLog(line)
    }

    @inline(__always)
    static func logBreakdown(
        path: String,
        totalMs: Double,
        event: NSEvent? = nil,
        thresholdMs: Double = 2.0,
        parts: [(String, Double)],
        extra: String? = nil
    ) {
        guard isEnabled else { return }
        let delayMs: Double? = {
            guard let event, event.timestamp > 0 else { return nil }
            return max(0, (ProcessInfo.processInfo.systemUptime - event.timestamp) * 1000.0)
        }()
        let hasSlowPart = parts.contains { $0.1 >= thresholdMs }
        guard isVerboseProbeEnabled || totalMs >= thresholdMs || hasSlowPart || (delayMs ?? 0) >= delayLogThresholdMs else {
            return
        }
        var line = "typing.phase probe=\(path) totalMs=\(format(totalMs))"
        if let event {
            line += " \(eventFields(event))"
        }
        if let delayMs {
            line += " delayMs=\(format(delayMs))"
        }
        for (name, value) in parts where isVerboseProbeEnabled || value >= 0.05 {
            line += " \(name)=\(format(value))"
        }
        if let extra, !extra.isEmpty {
            line += " \(extra)"
        }
        cmdrDebugLog(line)
    }

    @inline(__always)
    private static func eventFields(_ event: NSEvent) -> String {
        "eventType=\(event.type.rawValue) keyCode=\(event.keyCode) mods=\(event.modifierFlags.rawValue) repeat=\(event.isARepeat ? 1 : 0)"
    }

    @inline(__always)
    private static func shouldLog(delayMs: Double?, elapsedMs: Double?) -> Bool {
        if isVerboseProbeEnabled {
            return true
        }
        if let delayMs, delayMs >= delayLogThresholdMs {
            return true
        }
        if let elapsedMs, elapsedMs >= durationLogThresholdMs {
            return true
        }
        return false
    }

    @inline(__always)
    private static func format(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}

final class CmdrMainRunLoopStallMonitor {
    static let shared = CmdrMainRunLoopStallMonitor()

    private let thresholdMs: Double = 8.0
    private var observer: CFRunLoopObserver?
    private var installed = false
    private var lastActivity: CFRunLoopActivity?
    private var lastTimestamp: TimeInterval?

    private init() {}

    func installIfNeeded() {
        guard CmdrTypingTiming.isEnabled else { return }
        guard !installed else { return }

        var context = CFRunLoopObserverContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        observer = CFRunLoopObserverCreate(
            kCFAllocatorDefault,
            CFRunLoopActivity.allActivities.rawValue,
            true,
            CFIndex.max,
            { _, activity, info in
                guard let info else { return }
                let monitor = Unmanaged<CmdrMainRunLoopStallMonitor>.fromOpaque(info).takeUnretainedValue()
                monitor.handle(activity: activity)
            },
            &context
        )

        guard let observer else { return }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        installed = true
    }

    private func handle(activity: CFRunLoopActivity) {
        let now = ProcessInfo.processInfo.systemUptime
        defer {
            lastActivity = activity
            lastTimestamp = now
        }

        guard let lastActivity, let lastTimestamp else { return }
        let elapsedMs = max(0, (now - lastTimestamp) * 1000.0)
        guard elapsedMs >= thresholdMs else { return }
        if lastActivity == .beforeWaiting && activity == .afterWaiting {
            return
        }

        let mode = CFRunLoopCopyCurrentMode(CFRunLoopGetMain()).map { String(describing: $0) } ?? "nil"
        let firstResponder = NSApp.keyWindow?.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
        let currentEvent = NSApp.currentEvent.map {
            "eventType=\($0.type.rawValue) keyCode=\($0.keyCode) mods=\($0.modifierFlags.rawValue)"
        } ?? "event=nil"
        cmdrDebugLog(
            "runloop.stall gapMs=\(String(format: "%.2f", elapsedMs)) prev=\(label(for: lastActivity)) " +
            "next=\(label(for: activity)) mode=\(mode) firstResponder=\(firstResponder) \(currentEvent)"
        )
    }

    private func label(for activity: CFRunLoopActivity) -> String {
        switch activity {
        case .entry:
            return "entry"
        case .beforeTimers:
            return "beforeTimers"
        case .beforeSources:
            return "beforeSources"
        case .beforeWaiting:
            return "beforeWaiting"
        case .afterWaiting:
            return "afterWaiting"
        case .exit:
            return "exit"
        default:
            return "unknown(\(activity.rawValue))"
        }
    }
}

final class CmdrMainThreadTurnProfiler {
    static let shared = CmdrMainThreadTurnProfiler()

    private struct BucketStats {
        var count: Int = 0
        var totalMs: Double = 0
        var maxMs: Double = 0
    }

    private let trackedThresholdMs: Double = 3.0
    private let countThreshold: Int = 16
    private var observer: CFRunLoopObserver?
    private var installed = false
    private var turnStart: TimeInterval?
    private var buckets: [String: BucketStats] = [:]

    private init() {}

    @inline(__always)
    static func endMeasure(_ bucket: String, startedAt: TimeInterval?) {
        guard let startedAt, CmdrTypingTiming.isEnabled, Thread.isMainThread else { return }
        let elapsedMs = max(0, (ProcessInfo.processInfo.systemUptime - startedAt) * 1000.0)
        shared.record(bucket: bucket, elapsedMs: elapsedMs, count: 1)
    }

    func installIfNeeded() {
        guard CmdrTypingTiming.isEnabled else { return }
        guard !installed else { return }

        var context = CFRunLoopObserverContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        observer = CFRunLoopObserverCreate(
            kCFAllocatorDefault,
            CFRunLoopActivity.allActivities.rawValue,
            true,
            CFIndex.max,
            { _, activity, info in
                guard let info else { return }
                let profiler = Unmanaged<CmdrMainThreadTurnProfiler>.fromOpaque(info).takeUnretainedValue()
                profiler.handle(activity: activity)
            },
            &context
        )

        guard let observer else { return }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        installed = true
    }

    private func handle(activity: CFRunLoopActivity) {
        let now = ProcessInfo.processInfo.systemUptime
        switch activity {
        case .entry, .afterWaiting:
            turnStart = now
            buckets.removeAll(keepingCapacity: true)
        case .beforeWaiting, .exit:
            flushTurn(at: now, nextActivity: activity)
        default:
            break
        }
    }

    private func record(bucket: String, elapsedMs: Double, count: Int) {
        if turnStart == nil {
            turnStart = ProcessInfo.processInfo.systemUptime
        }
        var stats = buckets[bucket, default: BucketStats()]
        stats.count += count
        stats.totalMs += elapsedMs
        stats.maxMs = max(stats.maxMs, elapsedMs)
        buckets[bucket] = stats
    }

    private func flushTurn(at now: TimeInterval, nextActivity: CFRunLoopActivity) {
        defer {
            turnStart = nil
            buckets.removeAll(keepingCapacity: true)
        }

        guard let turnStart else { return }
        guard !buckets.isEmpty else { return }

        let turnMs = max(0, (now - turnStart) * 1000.0)
        let trackedMs = buckets.values.reduce(0) { $0 + $1.totalMs }
        let totalCount = buckets.values.reduce(0) { $0 + $1.count }
        guard trackedMs >= trackedThresholdMs || totalCount >= countThreshold else { return }

        let mode = CFRunLoopCopyCurrentMode(CFRunLoopGetMain()).map { String(describing: $0) } ?? "nil"
        let firstResponder = NSApp.keyWindow?.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
        let eventSummary = NSApp.currentEvent.map {
            "eventType=\($0.type.rawValue) keyCode=\($0.keyCode) mods=\($0.modifierFlags.rawValue)"
        } ?? "event=nil"
        let bucketSummary = buckets
            .sorted {
                if abs($0.value.totalMs - $1.value.totalMs) > 0.01 {
                    return $0.value.totalMs > $1.value.totalMs
                }
                return $0.value.count > $1.value.count
            }
            .prefix(8)
            .map { key, value in
                if value.totalMs > 0.05 || value.maxMs > 0.05 {
                    return "\(key)=\(value.count)/\(String(format: "%.2f", value.totalMs))/\(String(format: "%.2f", value.maxMs))"
                }
                return "\(key)=\(value.count)"
            }
            .joined(separator: " ")

        cmdrDebugLog(
            "main.turn.work turnMs=\(String(format: "%.2f", turnMs)) trackedMs=\(String(format: "%.2f", trackedMs)) totalCount=\(totalCount) " +
            "next=\(label(for: nextActivity)) mode=\(mode) firstResponder=\(firstResponder) \(eventSummary) " +
            "\(bucketSummary)"
        )
    }

    private func label(for activity: CFRunLoopActivity) -> String {
        switch activity {
        case .entry:
            return "entry"
        case .beforeTimers:
            return "beforeTimers"
        case .beforeSources:
            return "beforeSources"
        case .beforeWaiting:
            return "beforeWaiting"
        case .afterWaiting:
            return "afterWaiting"
        case .exit:
            return "exit"
        default:
            return "unknown(\(activity.rawValue))"
        }
    }
}
#endif
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSMenuDelegate, CmdrConfigStoreReloadEnvironment {
    nonisolated(unsafe) static var shared: AppDelegate?
    /// Stateless control-socket syscall layer (CmdrControlSocket); composition-root owned.
    nonisolated let socketTransport = SocketTransport()
    /// Owns the About Titlebar Debug subsystem (CmdrAppKitSupportUI); composition-root
    /// owned and created lazily so the window-decoration seam can point back at `self`.
    lazy var debugWindowsCoordinator = CmdrDebugWindowsCoordinator(decorator: self)
    /// About Titlebar Debug options store, applied by the About/Acknowledgments windows.
    var aboutTitlebarDebugStore: AboutTitlebarDebugStore { debugWindowsCoordinator.aboutTitlebarStore }
    /// Owns every main-window registration, recovery, and close phase.
    let mainWindowLifecycleCoordinator = MainWindowLifecycleCoordinator()
    /// Composition-root lifetime owner shared by every window's font-size
    /// queue. Window coordinators receive this dependency explicitly; no
    /// coordinator reaches back through `AppDelegate.shared`.
    let workspaceTerminalFontSizeArbiter =
        WorkspaceTerminalFontSizeArbiter()
    /// Owns the one process-local Vault drag capability registry.
    let sessionDragRegistry = SessionDragRegistry()
    private let systemAppearanceObserver = SystemAppearanceObserver()
    /// Resolves `app.accentColor` once per change. Window roots, the sidebar
    /// snapshot and AppKit chrome read ``accentColor`` from here.
    let accentColorObserver = CmdrAccentColorObserver()
    /// The resolved cmdr accent for chrome drawing.
    var accentColor: CmdrAccentColor { accentColorObserver.current }
    private static let reloadConfigurationMenuItemIdentifier = NSUserInterfaceItemIdentifier("com.cmdr.reloadConfiguration")
    private static let cachedIsRunningUnderXCTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    private var isRunningUnderXCTestCached: Bool {
        Self.cachedIsRunningUnderXCTest
    }
    private let cmdrThemePreviewReloadScheduler = MainActorDeferredActionScheduler()

    @MainActor
    final class MainWindowContext {
        let windowId: UUID
        let tabManager: TabManager
        let sidebarState: SidebarState
        let sidebarSelectionState: SidebarSelectionState
        let keyboardFocusCoordinator: MainWindowFocusController
        var cmdrConfigStore: CmdrConfigStore?
        var closeObserver: WindowCloseObserver?
        weak var window: NSWindow?
        private let workspaceTerminalFontSizeArbiter:
            WorkspaceTerminalFontSizeArbiter
        /// Window-scoped font-size queue. Requests contain stable workspace ids;
        /// teardown cancels the queue before any surface owner is released.
        lazy var workspaceTerminalFontSizeCoordinator =
            WorkspaceTerminalFontSizeCoordinator(
                tabManager: tabManager,
                arbiter: workspaceTerminalFontSizeArbiter
            )
#if DEBUG
        var debugWorkspaceTerminalFontSizeEnqueueResultOverride: Bool?
#endif

        init(
            windowId: UUID,
            tabManager: TabManager,
            sidebarState: SidebarState,
            sidebarSelectionState: SidebarSelectionState,
            cmdrConfigStore: CmdrConfigStore?,
            window: NSWindow?,
            workspaceTerminalFontSizeArbiter:
                WorkspaceTerminalFontSizeArbiter
        ) {
            self.windowId = windowId
            self.tabManager = tabManager
            self.sidebarState = sidebarState
            self.sidebarSelectionState = sidebarSelectionState
            self.cmdrConfigStore = cmdrConfigStore
            self.window = window
            self.workspaceTerminalFontSizeArbiter =
                workspaceTerminalFontSizeArbiter
            self.keyboardFocusCoordinator = MainWindowFocusController(
                windowId: windowId,
                window: window,
                tabManager: tabManager
            )
        }
    }

    struct ScriptableMainWindowState {
        let windowId: UUID
        let tabManager: TabManager
        let window: NSWindow?
    }

    /// Lifted to ``CmdrWindowing/SessionDisplayGeometry``; aliased so existing
    /// `AppDelegate.SessionDisplayGeometry` references stay source-identical.
    typealias SessionDisplayGeometry = CmdrWindowing.SessionDisplayGeometry

    struct PersistedWindowGeometry: Codable, Sendable {
        let version: Int
        let frame: SessionRectSnapshot
        let display: SessionDisplaySnapshot?
    }

    nonisolated static let persistedWindowGeometrySchemaVersion = 2
    private nonisolated static let persistedWindowGeometryDefaultsKey = SessionSnapshotPersistenceWriter.persistedWindowGeometryDefaultsKey
#if DEBUG
    nonisolated static var debugPersistedWindowGeometryDefaultsKey: String { persistedWindowGeometryDefaultsKey }

    private nonisolated static func forgetPersistedWindowGeometryForTestProcess() {
        UserDefaults.standard.removeObject(forKey: persistedWindowGeometryDefaultsKey)
        removeLegacyPersistedWindowGeometry()
    }
#endif

    weak var tabManager: TabManager?
    weak var sidebarState: SidebarState?
    var settingsRuntime: SettingsRuntime?
    weak var sidebarSelectionState: SidebarSelectionState?
    var shortcutLayoutCharacterProvider: (UInt16, NSEvent.ModifierFlags) -> String? = KeyboardLayout.character(forKeyCode:modifierFlags:)
    private var shortcutMatcher: ConfiguredShortcutMatcher {
        ConfiguredShortcutMatcher(layoutCharacterProvider: shortcutLayoutCharacterProvider)
    }
    private var workspaceObserver: NSObjectProtocol?
    private var lifecycleSnapshotObservers: [NSObjectProtocol] = []
    private var windowKeyObservers: [NSObjectProtocol] = []
    private var shortcutMonitor: Any?
    private var shortcutDefaultsObserver: NSObjectProtocol?
    private weak var agentInboxReplyFieldWindow: NSWindow?
    private var menuBarVisibilityObserver: NSObjectProtocol?
    /// Applies MDM managed-policy transitions (browser/remote-control) while
    /// the app runs. Installed once from `installManagedPolicyEnforcement()`.
    var managedPolicyEnforcementObserver: ManagedPolicyEnforcementObserver?
    private var reloadConfigurationMenuItemRefreshScheduled = false
    /// Orchestrates per-window cmdr config-store reloads + window-title refresh.
    /// Holds `self` weakly through the environment seam to avoid a retain cycle.
    private lazy var configStoreReloadCoordinator: CmdrConfigStoreReloadCoordinator = {
        CmdrConfigStoreReloadCoordinator(environment: self) { source, storeCount in
#if DEBUG
            cmdrDebugLog("cmdrConfig.reload source=\(source) stores=\(storeCount)")
#endif
        }
    }()
    /// Reloads the Ghostty config when one of its files changes on disk.
    private lazy var ghosttyConfigLiveReloadCoordinator: GhosttyConfigLiveReloadCoordinator = {
        GhosttyConfigLiveReloadCoordinator(
            snapshotReader: DiscoveryGhosttyConfigLiveReloadSnapshotReader(
                configHomeDirectory: DiscoveryGhosttyConfigLiveReloadSnapshotReader.configHomeDirectory(
                    environment: ProcessInfo.processInfo.environment
                )
            ),
            changeSource: FileWatcherGhosttyConfigChangeSource()
        ) { [weak self] in
            _ = self?.reloadConfiguration(source: "ghosttyConfigFileWatcher")
        }
    }()
    /// Shows Ghostty config errors after a load, once per distinct set.
    private lazy var ghosttyConfigDiagnosticsNoticePresenter = GhosttyConfigDiagnosticsNoticePresenter(
        isMainWindow: { [weak self] window in
            self?.isMainTerminalWindow(window) ?? false
        }
    )
    private var cmdrConfigDiagnosticMessages: [String: [String]] = [:]
    private var splitButtonTooltipRefreshScheduled = false
    private var didScheduleGhosttyCrashBreadcrumbCheck = false
    private var ghosttyCrashBreadcrumbTask: Task<Void, Never>?
    /// Shared result for the one crash-artifact scan used by both the
    /// diagnostic notification and the rare missing-primary recovery probe.
    private var pendingCrashScanTask: Task<GhosttyCrashBreadcrumb.PendingCrash?, Never>?
    private var isWaitingForStartupCrashRecoveryProbe = false
    private var deferredInitialMainWindowBootstrapDebugSource: String?
    struct PendingConfiguredShortcutChord {
        let firstStroke: ShortcutStroke
        let windowNumber: Int?
    }
    var pendingConfiguredShortcutChord: PendingConfiguredShortcutChord?
    var activeConfiguredShortcutChordPrefixForCurrentEvent: ShortcutStroke?
    var shortcutEventFocusContextCache: ShortcutEventFocusContextCache?
    var shortcutEventAlternateScreenCache: ShortcutEventAlternateScreenCache?
    private var ghosttyConfigObserver: NSObjectProtocol?
    private var globalFontMagnificationObserver: NSObjectProtocol?
    var ghosttyGotoSplitLeftShortcut: StoredShortcut?
    var ghosttyGotoSplitRightShortcut: StoredShortcut?
    var ghosttyGotoSplitUpShortcut: StoredShortcut?
    var ghosttyGotoSplitDownShortcut: StoredShortcut?
    var ghosttyGotoSplitPreviousShortcut: StoredShortcut?
    var ghosttyGotoSplitNextShortcut: StoredShortcut?
    /// Process-wide identity of the workspace currently being sidebar-dragged in
    /// any window. Owned here (the composition root) and injected into every
    /// window's `SidebarDragState` so cross-window drops resolve a single drag.
    // TODO(de-singletonize): move SidebarWorkspaceDragRegistry off AppDelegate.shared when AppDelegate is decomposed.
    let focusLog = FocusLogStore()
    let sidebarWorkspaceDragRegistry = SidebarWorkspaceDragRegistry()
#if DEBUG
    var debugFocusedTerminalKeyRepairObserverForTesting: ((NSWindow, NSEvent, NSResponder?) -> Void)?
#endif
    private let windowDecorationsController = WindowDecorationsController()
    var updateViewModel: UpdateStateModel {
        UpdateStateModel()
    }
    internal lazy var mainWindowVisibilityController = MainWindowVisibilityController(
        dependencies: .init(
            isActivationSuppressed: {
                TerminalController.shouldSuppressSocketCommandActivation()
                    && !TerminalController.socketCommandAllowsInAppFocusMutations()
            },
            setActiveMainWindow: { [weak self] window in
                self?.setActiveMainWindow(window)
            }
        )
    )
    private static let serviceErrorNoPath = NSString(string: String(localized: "error.clipboardFolderPath", defaultValue: "Could not load any folder path from the clipboard."))
    private static let didInstallWindowKeyEquivalentSwizzle: Void = {
        let targetClass: AnyClass = NSWindow.self
        let originalSelector = #selector(NSWindow.performKeyEquivalent(with:))
        let swizzledSelector = #selector(NSWindow.cmdr_performKeyEquivalent(with:))
        guard let originalMethod = class_getInstanceMethod(targetClass, originalSelector),
              let swizzledMethod = class_getInstanceMethod(targetClass, swizzledSelector) else {
            return
        }
        method_exchangeImplementations(originalMethod, swizzledMethod)
    }()
    private static let didInstallWindowFirstResponderSwizzle: Void = {
        let targetClass: AnyClass = NSWindow.self
        let originalSelector = #selector(NSWindow.makeFirstResponder(_:))
        let swizzledSelector = #selector(NSWindow.cmdr_makeFirstResponder(_:))
        guard let originalMethod = class_getInstanceMethod(targetClass, originalSelector),
              let swizzledMethod = class_getInstanceMethod(targetClass, swizzledSelector) else {
            return
        }
        method_exchangeImplementations(originalMethod, swizzledMethod)
    }()
    private static let didInstallWindowSendEventSwizzle: Void = {
        let targetClass: AnyClass = NSWindow.self
        let originalSelector = #selector(NSWindow.sendEvent(_:))
        let swizzledSelector = #selector(NSWindow.cmdr_sendEvent(_:))
        guard let originalMethod = class_getInstanceMethod(targetClass, originalSelector),
              let swizzledMethod = class_getInstanceMethod(targetClass, swizzledSelector) else {
            return
        }
        method_exchangeImplementations(originalMethod, swizzledMethod)
    }()
    private static let didInstallApplicationSendEventSwizzle: Void = {
        let targetClass: AnyClass = NSApplication.self
        let originalSelector = #selector(NSApplication.sendEvent(_:))
        let swizzledSelector = #selector(NSApplication.cmdr_applicationSendEvent(_:))
        guard let originalMethod = class_getInstanceMethod(targetClass, originalSelector),
              let swizzledMethod = class_getInstanceMethod(targetClass, swizzledSelector) else {
            return
        }
        method_exchangeImplementations(originalMethod, swizzledMethod)
    }()
    private static let didInstallApplicationSendActionSwizzle: Void = {
        let targetClass: AnyClass = NSApplication.self
        let originalSelector = #selector(NSApplication.sendAction(_:to:from:))
        let swizzledSelector = #selector(NSApplication.cmdr_sendAction(_:to:from:))
        guard let originalMethod = class_getInstanceMethod(targetClass, originalSelector),
              let swizzledMethod = class_getInstanceMethod(targetClass, swizzledSelector) else {
            return
        }
        method_exchangeImplementations(originalMethod, swizzledMethod)
    }()
    private static let didInstallApplicationAccessibilitySwizzle: Void = {
        let targetClass: AnyClass = NSApplication.self
        let originalSelector = #selector(NSApplication.accessibilityAttributeValue(_:))
        let swizzledSelector = #selector(NSApplication.cmdr_accessibilityAttributeValue(_:))
        guard let originalMethod = class_getInstanceMethod(targetClass, originalSelector),
              let swizzledMethod = class_getInstanceMethod(targetClass, swizzledSelector) else {
            return
        }
        method_exchangeImplementations(originalMethod, swizzledMethod)
    }()

    /// Live `cmdr diff` viewer subprocesses, keyed by pid, retained until they exit.
    /// Declared outside `#if DEBUG` because process retention is production behavior.
    private var diffViewerProcesses: [Int32: Process] = [:]
    /// In-flight agent-aware diff launches, keyed so repeated shortcuts do not fan out large baseline parses.
    var openDiffViewerAgentContextTasks: [String: Task<Void, Never>] = [:]

#if DEBUG
    private var didSetupJumpUnreadUITest = false
    private var jumpUnreadFocusExpectation: (tabId: UUID, surfaceId: UUID)?
    private var jumpUnreadFocusObserver: NSObjectProtocol?
    private var didSetupTerminalCmdClickUITest = false
    private var didSetupGotoSplitUITest = false
    private var didSetupBonsplitTabDragUITest = false
    private var didSetupTerminalViewportUITest = false
    private var terminalCmdClickUITestPoller: DispatchSourceTimer?
    private var bonsplitTabDragUITestRecorder: DispatchSourceTimer?
    private var gotoSplitUITestRecorder: DispatchSourceTimer?
    private var gotoSplitUITestObservers: [NSObjectProtocol] = []
    private var didSetupMultiWindowNotificationsUITest = false
    private var didSetupDisplayResolutionUITestDiagnostics = false
    private var displayResolutionUITestObservers: [NSObjectProtocol] = []
    private var didSetupPortalStatsUITestDiagnostics = false
    private var portalStatsUITestObservers: [NSObjectProtocol] = []
    private let uiTestDiagnosticsWriter = UITestDiagnosticsWriter()

    private func uiTestSocketSanityDiagnostics(environment: [String: String]) -> [String: String] {
        [:]
    }

    private func recordUITestSocketSanityStage(_ stage: String) {}

    var debugCloseMainWindowConfirmationHandler: ((NSWindow) -> Bool)?
    /// Test seam: with `debugCloseMainWindowConfirmationHandler`, reports the
    /// "Don't ask again" warnings offered and returns whether it was ticked.
    var debugCloseMainWindowDontAskAgainHandler: ((CloseWarningKinds) -> Bool)?
    /// Test seam: when set, ``openDiffViewerForFocusedWorkspace(for:)`` invokes this
    /// instead of spawning the bundled `cmdr diff` CLI, so shortcut-dispatch tests can
    /// assert routing without launching a subprocess.
    var debugOpenDiffViewerHandler: (() -> Void)?
    // Keep debug-only windows alive when tests intentionally inject key mismatches.
    private var debugDetachedContextWindows: [NSWindow] = []

    private func childExitKeyboardProbePath() -> String? {
        let env = ProcessInfo.processInfo.environment
        guard env["CMDR_UI_TEST_CHILD_EXIT_KEYBOARD_SETUP"] == "1",
              let path = env["CMDR_UI_TEST_CHILD_EXIT_KEYBOARD_PATH"],
              !path.isEmpty else {
            return nil
        }
        return path
    }

    private func childExitKeyboardProbeHex(_ value: String?) -> String {
        guard let value else { return "" }
        return value.unicodeScalars
            .map { String(format: "%04X", $0.value) }
            .joined(separator: ",")
    }

    private func writeChildExitKeyboardProbe(_ updates: [String: String], increments: [String: Int] = [:]) {
        guard let path = childExitKeyboardProbePath() else { return }
        var payload: [String: String] = {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: String] else {
                return [:]
            }
            return object
        }()
        for (key, by) in increments {
            let current = Int(payload[key] ?? "") ?? 0
            payload[key] = String(current + by)
        }
        for (key, value) in updates {
            payload[key] = value
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return }
        try? data.write(to: URL(fileURLWithPath: path), options: .atomic)
    }
#endif
    var mainWindowContexts: [ObjectIdentifier: MainWindowContext] {
        get { mainWindowLifecycleCoordinator.registeredContextsByLookupKey }
        set { mainWindowLifecycleCoordinator.replaceRegisteredContextLookups(newValue) }
    }
    var saveWorkspaceActionTasks: [UUID: Task<Void, Never>] = [:]
    private var mainWindowControllers: [MainWindowController] = []

    /// Tracks the cascade point for new windows, matching Ghostty's upstream algorithm.
    /// Reset to `.zero` so the first window seeds the point from its own position.
    private var lastCascadePoint = NSPoint.zero
    private(set) var startupSessionSnapshot: AppSessionSnapshot?
    private var didPrepareStartupSessionSnapshot = false
    /// Classification of the process that preceded this launch. Captured before
    /// the current run arms its sentinel so a crash can recover a missing primary
    /// snapshot from the immutable `-previous` copy.
    private var previousSessionLaunchWasUnclean = false
    /// Read-only view for agent session recovery (`AgentSessionRecovery.swift`).
    var previousLaunchWasUncleanForRecovery: Bool { previousSessionLaunchWasUnclean }
    /// When the previous (possibly crashed) run launched; recovery only
    /// considers agent sessions active since then.
    var previousSessionLaunchStartedAt: Date?
    var didScheduleAgentSessionRecovery = false
    private var didCaptureSessionLaunchState = false
    private var didArmSessionLaunchSentinel = false
    var didAttemptStartupSessionRestore = false
    var isApplyingSessionRestore = false
    /// True only when it is safe to enumerate the window/tab tree for the v2
    /// control pre-mint pass (#2751): the initial session-restore decision has
    /// resolved (`didAttemptStartupSessionRestore`) AND no restore pass is
    /// currently populating a tab manager in place (`!isApplyingSessionRestore`).
    /// Deliberately FALSE during the pre-attempt window, the deferred
    /// signing-secret window (where `didAttemptStartupSessionRestore` stays
    /// false until the secret arrives), and while `restoreSessionSnapshot` runs
    /// — the exact windows in which iterating a half-built tree faults. Refs
    /// mint lazily meanwhile, so skipping the pre-mint is safe.
    var didCompleteInitialSessionRestore: Bool {
        didAttemptStartupSessionRestore && !isApplyingSessionRestore
    }
    /// Durable navigation links that arrived before startup restore registered
    /// their target workspaces.
    private let sessionPersistenceQueue = DispatchQueue(
        label: "com.cmdrterm.app.sessionPersistence",
        qos: .utility
    )
    /// Crash-safe scrollback checkpoints; see `SessionScrollbackCheckpoint.swift`.
    var sessionScrollbackCheckpointCoordinator: SessionScrollbackCheckpointCoordinator?
    let sessionScrollbackCheckpointQueue = DispatchQueue(
        label: "com.cmdrterm.app.sessionScrollbackCheckpoint",
        qos: .utility
    )
    /// Holds back primary snapshot writes from a launch that restored less
    /// than it started from; installed by startup snapshot preparation or the
    /// first save, whichever comes first.
    var sessionSnapshotOverwriteGuard: SessionSnapshotOverwriteGuard?
    /// Session snapshot persistence (CmdrSession); composition-root owned.
    /// `nonisolated` because the autosave write block runs on `sessionPersistenceQueue`.
    nonisolated let sessionSnapshotStore: any SessionSnapshotStoring<AppSessionSnapshot> = SessionSnapshotRepository(
        schemaVersion: SessionSnapshotSchema.currentVersion,
        bundleIdentifier: Bundle.main.bundleIdentifier,
        decoderUserInfo: [.cmdrTrustedPersistedSessionSnapshot: true]
    )
    private lazy var sessionSnapshotPersistenceWriter = SessionSnapshotPersistenceWriter(
        store: sessionSnapshotStore,
        queue: sessionPersistenceQueue
    )
    private lazy var sessionAutosaveCoordinator = SessionAutosaveCoordinator(
        isTerminatingApp: { [weak self] in self?.isTerminatingApp ?? true },
        isStartupSessionRestorePending: { [weak self] in
            guard let self else { return true }
            return !self.didAttemptStartupSessionRestore
        },
        currentTTYDeviceBindings: { [weak self] in
            self?.currentSurfaceTTYDeviceBindings() ?? [:]
        },
        fingerprint: { [weak self] _, _ in
            self?.sessionAutosaveFingerprint(includeScrollback: false)
        },
        save: { [weak self] _, _ in
            guard let self else { return false }
            return self.saveSessionSnapshot(includeScrollback: false)
        },
        saveCurrentSnapshot: { [weak self] in
            guard let self else { return false }
            return self.saveSessionSnapshotUsingCachedProcessDetectedIndexes(includeScrollback: false)
        },
        onTimerTick: { [weak self] in
            self?.sessionScrollbackCheckpointCoordinator?.tickIfDue()
        }
    )
    /// Accessibility window-hierarchy cache (CmdrWindowing); composition-root
    /// owned. The `NSApplication` AX swizzle forwards to it behind
    /// ``AccessibilityWindowCaching``.
    /// `nonisolated(unsafe)`: the existential is non-Sendable, but it is only
    /// touched from the main-actor AX swizzle path (callers hold it on main),
    /// matching the other non-Sendable composition-root members (`shared`).
    nonisolated(unsafe) let accessibilityWindowCache: any AccessibilityWindowCaching = AccessibilityWindowCache()
    private nonisolated static let launchServicesRegistrationQueue = DispatchQueue(
        label: "com.cmdrterm.app.launchServicesRegistration",
        qos: .utility
    )
    private nonisolated static func enqueueLaunchServicesRegistrationWork(_ work: @escaping @Sendable () -> Void) {
        launchServicesRegistrationQueue.async(execute: work)
    }
    private var lastPersistedSessionWindowIds: [UUID] = []
    var lastTypingActivityAt: TimeInterval { sessionAutosaveCoordinator.lastTypingActivityAt }
    var didHandleExplicitOpenIntentAtStartup = false
    private var didScheduleInitialMainWindowBootstrap = false
    var shouldDeferInitialMainWindowBootstrapForExternalConfirmation = false
    private var didBootstrapInitialMainWindow = false
    var isTerminatingApp = false
    private var closedWindowHistorySuppressedWindowIds: Set<UUID> = []
#if DEBUG
    var closeMainWindowContainingTabIdObserverForTesting: ((UUID, Bool) -> Void)?
    /// Test seam: reports each main-window should-close request and whether the
    /// user already confirmed that close through a cmdr dialog.
    var mainWindowShouldCloseObserverForTesting: ((NSWindow, Bool) -> Void)?
#endif
    /// Main windows whose close the user already accepted in a cmdr dialog
    /// ("Close window?", "Close workspace?", ...). While a window is in this set,
    /// the should-close path treats the close as confirmed, so closing the last
    /// window does not stack a second "Quit cmdr?" dialog on the first.
    private var preconfirmedMainWindowCloses: Set<ObjectIdentifier> = []
    // Avoid showing the quit warning twice after confirmation.
    private var isQuitWarningConfirmed = false
    /// Set when Sparkle is about to relaunch to finish an update, so the terminate it
    /// requests next skips the quit confirmation the user already gave by installing.
    private var isRelaunchingForUpdate = false
    // One-shot guard for deferred terminate replies.
    private var didReplyToTerminate = false
    // True while owned asynchronous cleanup controls the terminate reply.
    private var isAwaitingTerminateCleanup = false
    private var terminateOwnedCleanupTask: Task<Void, Never>?
    private var terminateCleanupWatchdogTask: Task<Void, Never>?
    /// Force-exits if AppKit's terminate gauntlet wedges (#6758).
    private let terminationWatchdog = TerminationWatchdog()
    private var activeQuitConfirmationAlertPresenter: QuitConfirmationAlertPresenter?
    private var activeQuitConfirmationOwnsTerminateRequest = false
    private var didInstallLifecycleSnapshotObservers = false
    static let screenChangeReconcileNotification = Notification.Name("com.cmdrterm.app.screenChangeReconcile")
    static let displayReconfigurationNotification = Notification.Name("com.cmdrterm.app.displayReconfiguration")
    static let screenChangeReconcileRetryLimit = 3
    var windowConfigFrames: [UUID: SessionConfigFrameRing] = [:]
    var lastAppliedConfigurationSignature: String?
    var lastVisibleFrameFitTopologySignature: [MainWindowVisibleFrameTopologySignatureEntry]?
    var didObserveUnknownVisibleFrameFitTopology = false
    var didObserveUnknownDisplayConfiguration = false
    var visibleFrameFitTopologyRetryBudget = 0
    var screenChangeReconcileRetryBudget = 0
    var isScreenChangeCaptureSuppressed = false
    var screenChangeCaptureSuppressionSignature: String?
    var screenChangeCaptureSuppressionSignatureGeneration: Int?
    var displayReconfigurationGeneration = 0
    var didRegisterDisplayReconfigurationCallback = false
    private var didDisableSuddenTermination = false
    /// Owns the per-window command-palette state.
    let commandPaletteWindowStore = CommandPaletteWindowStore()

#if DEBUG
    private func pointerString(_ object: AnyObject?) -> String {
        guard let object else { return "nil" }
        return String(describing: Unmanaged.passUnretained(object).toOpaque())
    }

    private func summarizeContextForWorkspaceRouting(_ context: MainWindowContext?) -> String {
        guard let context else { return "nil" }
        let window = context.window ?? windowForMainWindowId(context.windowId)
        let windowNumber = window?.windowNumber ?? -1
        let key = window?.isKeyWindow == true ? 1 : 0
        let main = window?.isMainWindow == true ? 1 : 0
        let visible = window?.isVisible == true ? 1 : 0
        let selected = context.tabManager.selectedTabId.map { String($0.uuidString.prefix(8)) } ?? "nil"
        return "wid=\(context.windowId.uuidString.prefix(8)) win=\(windowNumber) key=\(key) main=\(main) vis=\(visible) tabs=\(context.tabManager.tabs.count) sel=\(selected) tm=\(pointerString(context.tabManager))"
    }

    private func summarizeAllContextsForWorkspaceRouting() -> String {
        guard !mainWindowContexts.isEmpty else { return "<none>" }
        return mainWindowContexts.values
            .map { summarizeContextForWorkspaceRouting($0) }
            .joined(separator: " | ")
    }

    private func logWorkspaceCreationRouting(
        phase: String,
        source: String,
        reason: String,
        event: NSEvent?,
        chosenContext: MainWindowContext?,
        workspaceId: UUID? = nil,
        workingDirectory: String? = nil
    ) {
        let eventWindowNumber = event?.window?.windowNumber ?? -1
        let eventNumber = event?.windowNumber ?? -1
        let eventChars = safeShortcutCharactersIgnoringModifiers(for: event)
        let eventKeyCode = event.map { String($0.keyCode) } ?? "nil"
        let keyWindowNumber = NSApp.keyWindow?.windowNumber ?? -1
        let mainWindowNumber = NSApp.mainWindow?.windowNumber ?? -1
        let ws = workspaceId.map { String($0.uuidString.prefix(8)) } ?? "nil"
        let wd = workingDirectory.map { String($0.prefix(120)) } ?? "-"
        focusLog.append(
            "cmdn.route phase=\(phase) src=\(source) reason=\(reason) eventWin=\(eventWindowNumber) eventNum=\(eventNumber) keyCode=\(eventKeyCode) chars=\(eventChars) keyWin=\(keyWindowNumber) mainWin=\(mainWindowNumber) activeTM=\(pointerString(tabManager)) chosen={\(summarizeContextForWorkspaceRouting(chosenContext))} ws=\(ws) wd=\(wd) contexts=[\(summarizeAllContextsForWorkspaceRouting())]"
        )
    }

    private func safeShortcutCharactersIgnoringModifiers(for event: NSEvent?) -> String {
        guard let event, event.type == .keyDown || event.type == .keyUp else { return "" }
        return event.charactersIgnoringModifiers ?? ""
    }
#endif

    override init() {
        super.init()
        captureSessionLaunchStateIfNeeded()
        Self.shared = self
        GhosttyApp.terminalSurfaceRegistry.attachRouteRetirer(self)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let directories = externalOpenDirectories(from: urls.filter { externalOpenURLIsDirectory($0) })
        guard !directories.isEmpty else { return }
        prepareForExplicitOpenIntentAtStartup()
        for directory in directories {
            openWorkspaceForExternalDirectory(
                workingDirectory: directory,
                debugSource: "application.openURLs"
            )
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if hasVisibleMainTerminalWindow() {
            _ = synchronizeActiveMainWindowContext(preferredWindow: NSApp.keyWindow ?? NSApp.mainWindow)
            return true
        }
        if mainWindowVisibilityController.showApplicationWindows(
            windows: mainWindowsForVisibilityController(),
            reason: .applicationReopen,
            activation: .none
        ) == nil {
            _ = ensureInitialMainWindowIfNeeded()
        }
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let env = ProcessInfo.processInfo.environment
        let isRunningUnderXCTest = isRunningUnderXCTestCached
        StartupBreadcrumbLog.append(
            "appDelegate.didFinish.begin",
            fields: ["xctest": isRunningUnderXCTest ? "1" : "0"]
        )
        AppIconLaunchState.markDidFinishLaunching()
        AppearanceSettingsUserDefaultsObserver.shared.startObserving()
        systemAppearanceObserver.startObserving()
        accentColorObserver.startObserving()
        if isRunningUnderXCTest {
            NSApp.setActivationPolicy(.regular)
        } else {
            MenuBarOnlySettings.normalizeLegacyStoredPreference()
            syncActivationPolicy()
        }
        StartupBreadcrumbLog.append("appDelegate.didFinish.activationPolicy.synced")

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleThemesReloadNotification(_:)),
            name: CmdrThemeNotifications.reloadConfig,
            object: nil,
            suspensionBehavior: .deliverImmediately
        )

#if DEBUG
        if isRunningUnderXCTest {
            SystemWideHotkeySettings.reset()
            KeyboardShortcutSettings.resetAll()
            if TestProcessDefaults.isolatedDomainName == nil {
                Self.removeLegacyPersistedWindowGeometry()
                UserDefaults.standard.removeObjectIfPresent(
                    forKey: Self.persistedWindowGeometryDefaultsKey
                )
            }
        }
#endif

#if DEBUG
        uiTestDiagnosticsWriter.write(stage: "didFinishLaunching")
        CmdrMainRunLoopStallMonitor.shared.installIfNeeded()
        CmdrMainThreadTurnProfiler.shared.installIfNeeded()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.uiTestDiagnosticsWriter.write(stage: "after1s")
        }
#endif

        KeyLatencyProbe.installMainThreadTurnMonitorIfNeeded()

        if !isRunningUnderXCTest, !ManagedDevicePolicy().isEnforced(.disableTelemetry) {
            CmdrFeatureFlags.shared.start()
        }

        let forceDuplicateLaunchObserver = env["CMDR_UI_TEST_ENABLE_DUPLICATE_LAUNCH_OBSERVER"] == "1"
        if !isRunningUnderXCTest {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                StartupBreadcrumbLog.append("appDelegate.singleInstance.async.begin")
                self.scheduleLaunchServicesBundleRegistration()
                StartupBreadcrumbLog.append("appDelegate.singleInstance.launchServices.scheduled")
                self.enforceSingleInstance()
                self.observeDuplicateLaunches()
                StartupBreadcrumbLog.append("appDelegate.singleInstance.async.complete")
            }
        } else if forceDuplicateLaunchObserver {
            DispatchQueue.main.async { [weak self] in
                self?.observeDuplicateLaunches()
            }
        }
        NSWindow.allowsAutomaticWindowTabbing = false
        disableNativeTabbingShortcut()
        if !isRunningUnderXCTest {
            ensureApplicationIcon()
            installMenuBarVisibilityObserver()
            syncApplicationPresentationPreferences()
        }
        windowDecorationsController.start()
        installMainWindowKeyObserver()
        refreshGhosttyGotoSplitShortcuts()
        installGhosttyConfigObserver()
        if !isRunningUnderXCTest {
            startGhosttyConfigLiveReload()
        }
        installGlobalFontMagnificationObserver()
        installWindowResponderSwizzles()
        installShortcutMonitor()
        installShortcutDefaultsObserver()
        SystemWideHotkeyController.shared.start()
        RendererRealizationController.shared.start()
        NSApp.servicesProvider = self

        StartupBreadcrumbLog.append("appDelegate.didFinish.bootstrap.begin")
        captureSessionLaunchStateIfNeeded(environment: env)
        prepareStartupSessionSnapshotIfNeeded()
        scheduleInitialMainWindowBootstrap(debugSource: "didFinishLaunching")
        StartupBreadcrumbLog.append("appDelegate.didFinish.complete")
#if DEBUG
        if isRunningUnderXCTest {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self else { return }
                if self.mainWindowsForVisibilityController().isEmpty {
                    self.openNewMainWindow(nil)
                }
                self.moveUITestWindowToTargetDisplayIfNeeded()
                NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
                for window in self.mainWindowsForVisibilityController() {
                    window.orderFrontRegardless()
                }
                self.uiTestDiagnosticsWriter.write(stage: "afterForceWindow")
            }
        }
#endif
    }

#if DEBUG
    private func currentUITestRenderDiagnosticsForWriter() -> UITestDiagnosticsWriter.RenderDiagnostics? {
        nil
    }

    private func moveUITestWindowToTargetDisplayIfNeeded(attempt: Int = 0) {
        let env = ProcessInfo.processInfo.environment
        guard let rawDisplayID = env["CMDR_UI_TEST_TARGET_DISPLAY_ID"],
              let targetDisplayID = UInt32(rawDisplayID) else {
            return
        }

        guard let screen = NSScreen.screens.first(where: { $0.cmdrDisplayID == targetDisplayID }) else {
            if attempt < 20 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    self?.moveUITestWindowToTargetDisplayIfNeeded(attempt: attempt + 1)
                }
            }
            self.uiTestDiagnosticsWriter.write(stage: "targetDisplayMissing")
            return
        }

        guard let window = mainWindowsForVisibilityController().first else {
            if attempt < 20 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    self?.moveUITestWindowToTargetDisplayIfNeeded(attempt: attempt + 1)
                }
            }
            self.uiTestDiagnosticsWriter.write(stage: "targetDisplayNoWindow")
            return
        }

        let visibleFrame = screen.visibleFrame
        let width = min(window.frame.width, max(visibleFrame.width - 80, 480))
        let height = min(window.frame.height, max(visibleFrame.height - 80, 360))
        let frame = NSRect(
            x: visibleFrame.midX - (width / 2),
            y: visibleFrame.midY - (height / 2),
            width: width,
            height: height
        ).integral

        window.setFrame(frame, display: true, animate: false)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        if window.screen?.cmdrDisplayID != targetDisplayID, attempt < 20 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.moveUITestWindowToTargetDisplayIfNeeded(attempt: attempt + 1)
            }
            return
        }
        self.uiTestDiagnosticsWriter.write(stage: "afterMoveToTargetDisplay")
    }
#endif

    func applicationWillBecomeActive(_ notification: Notification) { if !hasVisibleMainTerminalWindow() { _ = mainWindowVisibilityController.orderFrontApplicationWindowsBeforeActivation(windows: mainWindowsForVisibilityController(), reason: .applicationWillBecomeActive) } }

    func applicationDidBecomeActive(_ notification: Notification) {
        let activationWindows = mainWindowsForVisibilityController()
        if mainWindowVisibilityController.finishPendingApplicationActivationRestore(windows: activationWindows, reason: .applicationDidBecomeActive) == nil, !hasVisibleMainTerminalWindow() {
            _ = mainWindowVisibilityController.restoreApplicationWindowsAfterActivation(windows: activationWindows, reason: .applicationDidBecomeActive)
        }
        MainWindowFrameReconciler().repair(
            displays: currentDisplayGeometries().available,
            windows: activationWindows,
            trigger: .applicationActivation
        )
    }

    /// Sole caller of `NSApp.reply(toApplicationShouldTerminate:)`.
    private func replyToTerminateOnce(_ shouldTerminate: Bool) {
        guard !didReplyToTerminate else { return }
        didReplyToTerminate = true
        NSApp.reply(toApplicationShouldTerminate: shouldTerminate)
        terminateCleanupWatchdogTask?.cancel()
        terminateCleanupWatchdogTask = nil
        terminateOwnedCleanupTask = nil
        // A cancelled quit ends this terminate request; the next quit must reply again.
        if !shouldTerminate {
            didReplyToTerminate = false
            isAwaitingTerminateCleanup = false
            // Sparkle's relaunch notice does not guarantee the quit; a later Cmd+Q
            // is a user quit again and must reach the confirmation.
            isRelaunchingForUpdate = false
        }
    }

    private func deferTerminateForOwnedCleanupAndFreshSnapshot(reason: String) -> Bool {
        false
    }

    private func cancelTerminationAfterSimulatorCleanupFailure() {
        guard isAwaitingTerminateCleanup else { return }
        isTerminatingApp = false
        isQuitWarningConfirmed = false
        replyToTerminateOnce(false)
    }

    private func clearMarkedRemoteTmuxKills() {}

    private func prepareForConfirmedAppTermination() {
        isTerminatingApp = true
    }

    private func presentQuitConfirmationAlert(
        ownsTerminateRequest: Bool,
        completion: @escaping QuitConfirmationAlertPresenter.Completion
    ) {
        guard activeQuitConfirmationAlertPresenter == nil else { return }
        let presenter = QuitConfirmationAlertPresenter { [weak self] response, suppressionState in
            guard let self else { return }
            self.activeQuitConfirmationAlertPresenter = nil
            self.activeQuitConfirmationOwnsTerminateRequest = false
            completion(response, suppressionState)
        }
        activeQuitConfirmationOwnsTerminateRequest = ownsTerminateRequest
        activeQuitConfirmationAlertPresenter = presenter
        presenter.present()
    }

    private func handleApplicationTerminateQuitConfirmationResponse(
        _ response: NSApplication.ModalResponse,
        suppressionState: NSControl.StateValue
    ) {
        if suppressionState == .on {
            QuitConfirmationStore(defaults: .standard).setEnabled(false)
        }

        let shouldQuit = response == .alertFirstButtonReturn
        if shouldQuit {
            prepareForConfirmedAppTermination()
            isQuitWarningConfirmed = true
            closeAllWebInspectorsBeforeAppTeardown()
            StartupBreadcrumbLog.append("appDelegate.shouldTerminate.reply", fields: ["shouldQuit": "1"])
            if deferTerminateForOwnedCleanupAndFreshSnapshot(reason: "confirmedDialog") {
                return
            }
        } else {
            // Reset so that the next quit attempt can show the dialog again.
            isTerminatingApp = false
            clearMarkedRemoteTmuxKills()
            StartupBreadcrumbLog.append("appDelegate.shouldTerminate.reply", fields: ["shouldQuit": "0"])
        }
        if shouldQuit {
            terminationWatchdog.arm()
        }
        replyToTerminateOnce(shouldQuit)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let reply = Self.pendingTerminateReply(
            isAwaitingTerminateCleanup: isAwaitingTerminateCleanup,
            hasActiveQuitConfirmation: activeQuitConfirmationAlertPresenter != nil,
            activeQuitConfirmationOwnsTerminateRequest: activeQuitConfirmationOwnsTerminateRequest
        ) {
            return reply
        }
        let buildFlavor = BuildFlavor.current
        let quitConfirmationStore = QuitConfirmationStore(defaults: .standard)
        let confirmQuitMode = quitConfirmationStore.confirmQuitMode
        let quitReason: QuitRequestReason = isRelaunchingForUpdate ? .updateRelaunch : Self.currentQuitRequestReason()
        let shouldEvaluateDirtyWorkspaces = Self.shouldEvaluateQuitConfirmationDirtyWorkspaces(
            isQuitWarningConfirmed: isQuitWarningConfirmed,
            buildFlavor: buildFlavor,
            confirmQuitMode: confirmQuitMode,
            quitReason: quitReason
        )
        let hasDirtyWorkspaces = shouldEvaluateDirtyWorkspaces
            ? hasQuitConfirmationDirtyWorkspaces()
            : false

        StartupBreadcrumbLog.append(
            "appDelegate.shouldTerminate.begin",
            fields: [
                "buildFlavor": buildFlavor.rawValue,
                "confirmQuitMode": confirmQuitMode.rawValue,
                "hasDirtyWorkspaces": hasDirtyWorkspaces ? "1" : "0",
                "dirtyWorkspaceScan": shouldEvaluateDirtyWorkspaces ? "performed" : "skipped",
                "quitReason": Self.breadcrumbName(for: quitReason),
                "quitWarningConfirmed": isQuitWarningConfirmed ? "1" : "0",
                "quitWarningEnabled": quitConfirmationStore.isEnabled ? "1" : "0"
            ]
        )

        // If the user already confirmed via the Cmd+Q shortcut warning dialog,
        // or policy skips the warning, avoid a second alert.
        if !quitConfirmationStore.shouldShowConfirmation(
            isQuitWarningConfirmed: isQuitWarningConfirmed,
            hasDirtyWorkspaces: hasDirtyWorkspaces,
            isDevBuild: buildFlavor == .dev,
            quitReason: quitReason
        ) {
            prepareForConfirmedAppTermination()
            closeAllWebInspectorsBeforeAppTeardown()
            let reason: String
            if quitReason != .user {
                reason = Self.breadcrumbName(for: quitReason)
            } else if isQuitWarningConfirmed {
                reason = "confirmed"
            } else if buildFlavor == .dev {
                reason = "devBuild"
            } else {
                reason = "policy"
            }
            // Finish Simulator rollback and any explicitly marked remote-session
            // kills before AppKit begins synchronous process teardown.
            if deferTerminateForOwnedCleanupAndFreshSnapshot(reason: reason) {
                return .terminateLater
            }
            terminationWatchdog.arm()
            StartupBreadcrumbLog.append("appDelegate.shouldTerminate.terminateNow", fields: ["reason": reason])
            return .terminateNow
        }

        // Show the same confirmation dialog used by the Cmd+Q shortcut path,
        // then reply asynchronously so we can return .terminateLater now.
        presentQuitConfirmationAlert(ownsTerminateRequest: true) { [weak self] response, suppressionState in
            self?.handleApplicationTerminateQuitConfirmationResponse(
                response,
                suppressionState: suppressionState
            )
        }
        StartupBreadcrumbLog.append("appDelegate.shouldTerminate.later")
        return .terminateLater
    }

    private static func breadcrumbName(for reason: QuitRequestReason) -> String {
        switch reason {
        case .user: return "user"
        case .sessionEnd: return "sessionEnd"
        case .updateRelaunch: return "updateRelaunch"
        }
    }

    /// Reads `kAEQuitReason` from the quit Apple Event AppKit is handling.
    /// Logout, restart, and shutdown set it; Cmd+Q and the menu do not.
    private static func currentQuitRequestReason() -> QuitRequestReason {
        guard let descriptor = NSAppleEventManager.shared().currentAppleEvent?
            .attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) else {
            return .user
        }
        // loginwindow sends the reason as typeType; accept typeEnumerated too.
        let code = descriptor.typeCodeValue != 0 ? descriptor.typeCodeValue : descriptor.enumCodeValue
        return QuitRequestReason(appleEventQuitReason: code)
    }

    @discardableResult
    private func closeAllWebInspectorsBeforeAppTeardown() -> Int {
        0
    }
    func applicationWillTerminate(_ notification: Notification) {
        StartupBreadcrumbLog.append("appDelegate.willTerminate.begin")
        let needsTerminationSnapshotBackstop = !isTerminatingApp
        isTerminatingApp = true
        mainWindowLifecycleCoordinator.cancelAllWindowlessRouteFreezeTasks()
        if needsTerminationSnapshotBackstop {
            _ = saveSessionSnapshotIncludingProcessDetectedIndexes(includeScrollback: true, removeWhenEmpty: false)
        }
        terminationWatchdog.arm()
        sessionAutosaveCoordinator.stop()
        TerminalController.shared.stopAutomationEngine()
        TerminalController.shared.stop(cleanupDiscoveryState: true)
        GhosttyApp.terminalPasteboard.cleanupAllOwnedTemporaryImageFiles()
        VSCodeServeWebController.shared.stop()
        ghosttyCrashBreadcrumbTask?.cancel()
        ghosttyCrashBreadcrumbTask = nil
        pendingCrashScanTask?.cancel()
        pendingCrashScanTask = nil
        GhosttyCrashBreadcrumb.markCleanExit()
        unregisterDisplayReconfigurationCallbackIfNeeded()
        StartupBreadcrumbLog.append("appDelegate.willTerminate.complete")
        enableSuddenTerminationIfNeeded()
        if didArmSessionLaunchSentinel {
            GhosttyCrashBreadcrumb.markSessionCleanExit()
        }
    }

    func applicationWillResignActive(_ notification: Notification) {
        guard !isTerminatingApp else { return }
        clearConfiguredShortcutChordState()
        if Self.shouldSaveSessionSnapshotOnApplicationResign(isTerminatingApp: isTerminatingApp) {
            saveSessionSnapshotAfterLoadingProcessDetectedIndexes(includeScrollback: false)
        }
    }

    func persistSessionForUpdateRelaunch() {
        isTerminatingApp = true
        mainWindowLifecycleCoordinator.cancelAllWindowlessRouteFreezeTasks()
        _ = saveSessionSnapshotUsingCachedProcessDetectedIndexes(
            includeScrollback: true,
            removeWhenEmpty: false
        )
    }

    func configure(
        tabManager: TabManager,
        sidebarState: SidebarState,
        settingsRuntime: SettingsRuntime
    ) {
        captureSessionLaunchStateIfNeeded()
        self.tabManager = tabManager
        self.settingsRuntime = settingsRuntime
        self.sidebarState = sidebarState
        installManagedPolicyEnforcement()
        startPaneMemoryGuardrailIfNeeded()
        disableSuddenTerminationIfNeeded()
        installLifecycleSnapshotObserversIfNeeded()
        lastAppliedConfigurationSignature = currentDisplayConfigurationSignature()
        lastVisibleFrameFitTopologySignature = MainWindowVisibleFrameFitCore()
            .trustedTopologySignature(of: currentDisplayGeometries().available)
        prepareStartupSessionSnapshotIfNeeded()
        sessionAutosaveCoordinator.startIfNeeded()
        if !isRunningUnderXCTest(ProcessInfo.processInfo.environment) {
            startSessionScrollbackCheckpointsIfNeeded(environment: ProcessInfo.processInfo.environment)
        }
    }

    private func pendingCrashScanTaskIfNeeded() -> Task<GhosttyCrashBreadcrumb.PendingCrash?, Never> {
        if let pendingCrashScanTask {
            return pendingCrashScanTask
        }
        let task = Task {
            await GhosttyCrashBreadcrumb.pendingCrashFromDefaultStorage()
        }
        pendingCrashScanTask = task
        return task
    }

    private func startSudoApprovalCoordinator() {}

    private func scheduleGhosttyCrashBreadcrumbIfNeeded() {
        guard !didScheduleGhosttyCrashBreadcrumbCheck else { return }
        didScheduleGhosttyCrashBreadcrumbCheck = true
    }


    private func captureSessionLaunchStateIfNeeded(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        guard !didCaptureSessionLaunchState else { return }
        didCaptureSessionLaunchState = true
        // Test processes must not leave a production lifecycle sentinel behind;
        // this also keeps isolated unit-test app delegates from affecting the
        // user's next launch.
        guard !isRunningUnderXCTest(environment), !isRunningUnderXCTestCached else { return }
        previousSessionLaunchStartedAt = GhosttyCrashBreadcrumb.priorSessionLaunchStartDate(environment: environment)
        previousSessionLaunchWasUnclean = GhosttyCrashBreadcrumb.captureSessionLaunchState(
            environment: environment
        )
        didArmSessionLaunchSentinel = true
#if DEBUG
        cmdrDebugLog(
            "session.launchState previousUnclean=\(previousSessionLaunchWasUnclean ? 1 : 0)"
        )
#endif
    }

    private func prepareStartupSessionSnapshotIfNeeded() {
        guard !didPrepareStartupSessionSnapshot else { return }
        didPrepareStartupSessionSnapshot = true
        Self.removeLegacyPersistedWindowGeometry()

        let environment = ProcessInfo.processInfo.environment
        if !isRunningUnderXCTest(environment), !isRunningUnderXCTestCached {
            Task.detached(priority: .utility) {
                SessionScrollbackReplayStore.sweepStaleReplayFiles(
                    olderThan: Date().addingTimeInterval(
                        -SessionScrollbackReplayStore.staleReplayLifetime
                    )
                )
            }
        }

        if shouldAwaitCrashRecoveryProbe() {
            isWaitingForStartupCrashRecoveryProbe = true
            let pendingCrashScanTask = pendingCrashScanTaskIfNeeded()
            Task { @MainActor [weak self] in
                let pendingCrash = await pendingCrashScanTask.value
                guard let self, !Task.isCancelled, !self.isTerminatingApp else { return }
                if pendingCrash != nil {
                    self.previousSessionLaunchWasUnclean = true
                }
#if DEBUG
                cmdrDebugLog(
                    "session.restore.crashProbe pending=\(pendingCrash != nil ? 1 : 0)"
                )
#endif
                self.isWaitingForStartupCrashRecoveryProbe = false
                self.finishPreparingStartupSessionSnapshot()
                self.resumeDeferredInitialMainWindowBootstrapIfNeeded()
            }
            return
        }
        finishPreparingStartupSessionSnapshot()
    }

    /// A missing primary with a backup is ambiguous until the asynchronous
    /// crash-artifact probe completes. Replay-file cleanup runs independently
    /// in a detached utility task and does not participate in this restore gate.
    private func shouldAwaitCrashRecoveryProbe() -> Bool {
        guard SessionRestorePolicy.shouldAttemptRestore(),
              !didHandleExplicitOpenIntentAtStartup,
              !isRunningUnderXCTest(ProcessInfo.processInfo.environment),
              !previousSessionLaunchWasUnclean,
              !Self.hasCrashOnlyPrimarySnapshotRemovalMarker(),
              let primaryURL = sessionSnapshotStore.defaultSnapshotFileURL(),
              let backupURL = sessionSnapshotStore.manualRestoreSnapshotFileURL() else {
            return false
        }
        return !FileManager.default.fileExists(atPath: primaryURL.path)
            && FileManager.default.fileExists(atPath: backupURL.path)
    }

    private func finishPreparingStartupSessionSnapshot() {
        // Decode the primary once: the archive, the `-previous` sync, and the
        // restore below all read it, and none of them rewrites it.
        let primaryOutcome = sessionSnapshotStore.defaultSnapshotFileURL().map {
            sessionSnapshotStore.loadOutcome(fileURL: $0)
        }
        installSessionSnapshotOverwriteGuardIfNeeded(primaryOutcome: primaryOutcome)
        syncManualRestoreSnapshotCachePruningCrashDiagnostics(
            preserveExistingBackup: previousSessionLaunchWasUnclean,
            primaryOutcome: primaryOutcome
        )
        let sanitizedStartupSnapshot = loadStartupSessionSnapshotPruningCrashDiagnostics(
            primaryOutcome: primaryOutcome
        )
        // Before the restore guard, so a skipped restore still drops stale checkpoints.
        prepareSessionScrollbackCheckpointsForLaunch(previousLaunchWasUnclean: previousSessionLaunchWasUnclean)
        guard SessionRestorePolicy.shouldAttemptRestore(),
              !didHandleExplicitOpenIntentAtStartup else { return }
        // After a crash the primary snapshot comes from the 8 s autosave, which
        // never carries scrollback; recover it from the latest checkpoints. A
        // clean exit already wrote scrollback and discarded them above.
        if previousSessionLaunchWasUnclean,
           let sanitizedStartupSnapshot,
           let checkpointStore = sessionScrollbackCheckpointStore() {
            startupSessionSnapshot = checkpointStore.merging(into: sanitizedStartupSnapshot)
        } else {
            startupSessionSnapshot = sanitizedStartupSnapshot
        }
    }

    /// Archives the on-disk snapshot and installs the overwrite guard once per
    /// process, before the first `-previous` sync or primary write. Skipped
    /// under XCTest so tests never archive into real Application Support.
    func installSessionSnapshotOverwriteGuardIfNeeded(
        primaryOutcome: SessionSnapshotLoadOutcome<AppSessionSnapshot>? = nil
    ) {
        guard sessionSnapshotOverwriteGuard == nil,
              !isRunningUnderXCTest(ProcessInfo.processInfo.environment),
              !isRunningUnderXCTestCached else { return }
        archiveSessionSnapshotAndInstallOverwriteGuard(
            primaryOutcome: primaryOutcome,
            recoversMissingPrimary: Self.shouldRecoverMissingPrimarySessionSnapshot(
                previousLaunchWasUnclean: previousSessionLaunchWasUnclean,
                crashOnlyPrimarySnapshotRemovalMarker: Self.hasCrashOnlyPrimarySnapshotRemovalMarker()
            )
        )
    }

    private func resumeDeferredInitialMainWindowBootstrapIfNeeded() {
        guard !didHandleExplicitOpenIntentAtStartup,
              let debugSource = deferredInitialMainWindowBootstrapDebugSource else {
            deferredInitialMainWindowBootstrapDebugSource = nil
            return
        }
        deferredInitialMainWindowBootstrapDebugSource = nil
        scheduleInitialMainWindowBootstrap(debugSource: debugSource)
    }

    private func loadStartupSessionSnapshotPruningCrashDiagnostics(
        primaryOutcome: SessionSnapshotLoadOutcome<AppSessionSnapshot>? = nil
    ) -> AppSessionSnapshot? {
        guard let primaryURL = sessionSnapshotStore.defaultSnapshotFileURL() else { return nil }
        switch primaryOutcome ?? sessionSnapshotStore.loadOutcome(fileURL: primaryURL) {
        case .loaded(let snapshot):
            if let prunedSnapshot = SessionPersistencePolicy
                .pruningCmdrCrashDiagnosticWindows(from: snapshot)
                .snapshot {
                return prunedSnapshot
            }
            return loadManualRestoreSessionSnapshotPruningCrashDiagnostics()
        case .missing:
            if Self.shouldRecoverMissingPrimarySessionSnapshot(
                previousLaunchWasUnclean: previousSessionLaunchWasUnclean,
                crashOnlyPrimarySnapshotRemovalMarker: Self.hasCrashOnlyPrimarySnapshotRemovalMarker()
            ) {
                return loadManualRestoreSessionSnapshotPruningCrashDiagnostics()
            }
            return nil
        case .unusable:
            // Session data exists but cannot be restored: never start empty
            // while the backup or an archived launch can still be restored.
            if let backup = loadManualRestoreSessionSnapshotPruningCrashDiagnostics() {
                return backup
            }
            guard let recovered = sessionSnapshotStore.newestRestorableHistorySnapshot({
                SessionPersistencePolicy.pruningCmdrCrashDiagnosticWindows(from: $0).snapshot
            }) else {
                return nil
            }
            // The launch baseline came from files that could not be read;
            // hold poorer saves back against the layout actually restored.
            if let overwriteGuard = sessionSnapshotOverwriteGuard,
               overwriteGuard.baseline < recovered.richness {
                sessionSnapshotOverwriteGuard = SessionSnapshotOverwriteGuard(
                    baseline: recovered.richness,
                    launchDate: overwriteGuard.launchDate
                )
            }
            return recovered
        }
    }

    private func loadManualRestoreSessionSnapshotPruningCrashDiagnostics() -> AppSessionSnapshot? {
        sessionSnapshotStore.loadReopenSessionSnapshot(fileURL: nil).flatMap {
            SessionPersistencePolicy.pruningCmdrCrashDiagnosticWindows(from: $0).snapshot
        }
    }

    private func persistedWindowGeometry(defaults: UserDefaults = .standard) -> PersistedWindowGeometry? {
        Self.removeLegacyPersistedWindowGeometry(defaults: defaults)
        guard let data = defaults.data(forKey: Self.persistedWindowGeometryDefaultsKey) else {
            return nil
        }
        guard let payload = Self.decodedPersistedWindowGeometryData(data) else {
            defaults.removeObject(forKey: Self.persistedWindowGeometryDefaultsKey)
            return nil
        }
        return payload
    }

    private func persistWindowGeometry(
        frame: SessionRectSnapshot?,
        display: SessionDisplaySnapshot?,
        defaults: UserDefaults = .standard
    ) {
        Self.removeLegacyPersistedWindowGeometry(defaults: defaults)
        guard let data = Self.encodedPersistedWindowGeometryData(frame: frame, display: display) else {
            return
        }
        defaults.setIfChanged(data, forKey: Self.persistedWindowGeometryDefaultsKey)
    }

    private nonisolated static func encodedPersistedWindowGeometryData(
        frame: SessionRectSnapshot?,
        display: SessionDisplaySnapshot?
    ) -> Data? {
        guard let frame else { return nil }
        let payload = PersistedWindowGeometry(
            version: persistedWindowGeometrySchemaVersion,
            frame: frame,
            display: display
        )
        // Sorted keys keep the bytes stable so autosave can skip unchanged writes.
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(payload)
    }

    nonisolated static func decodedPersistedWindowGeometryData(_ data: Data) -> PersistedWindowGeometry? {
        guard let payload = try? JSONDecoder().decode(PersistedWindowGeometry.self, from: data),
              payload.version == persistedWindowGeometrySchemaVersion else {
            return nil
        }
        return payload
    }

    private nonisolated static func removeLegacyPersistedWindowGeometry(
        defaults: UserDefaults = .standard
    ) {
        SessionSnapshotPersistenceWriter.removeLegacyPersistedWindowGeometry(defaults: defaults)
    }

    private func persistWindowGeometry(from window: NSWindow?) {
        guard let window else { return }
        persistWindowGeometry(
            frame: SessionRectSnapshot(window.frame),
            display: displaySnapshot(for: window)
        )
    }

    func currentDisplayGeometries() -> (available: [SessionDisplayGeometry], fallback: SessionDisplayGeometry?) {
        let available = NSScreen.screens.map { screen in
            SessionDisplayGeometry(
                displayID: screen.cmdrDisplayID,
                stableID: screen.cmdrStableDisplayKey,
                frame: screen.frame,
                visibleFrame: screen.visibleFrame
            )
        }
        let fallback = (NSScreen.main ?? NSScreen.screens.first).map { screen in
            SessionDisplayGeometry(
                displayID: screen.cmdrDisplayID,
                stableID: screen.cmdrStableDisplayKey,
                frame: screen.frame,
                visibleFrame: screen.visibleFrame
            )
        }
        return (available, fallback)
    }

    private func resolvedPersistedWindowGeometryFrame() -> NSRect? {
        let displays = currentDisplayGeometries()
        let fallbackGeometry = persistedWindowGeometry()
        return Self.resolvedWindowFrame(
            from: fallbackGeometry?.frame,
            display: fallbackGeometry?.display,
            availableDisplays: displays.available,
            fallbackDisplay: displays.fallback
        )
    }

    private func attemptStartupSessionRestoreAndSaveIfNeeded(primaryWindow: NSWindow) {
        let didApplyStartupSessionRestore = attemptStartupSessionRestoreIfNeeded(
            primaryWindow: primaryWindow
        )
        if !didApplyStartupSessionRestore, didAttemptStartupSessionRestore {
            // No snapshot restore ran (fresh start / restore disabled):
            // replay the agent journal now. When a restore DID run,
            // completeSessionRestoreOperation triggers replay after the
            // restored panel-identity aliases are recorded.
        }
        if Self.shouldSaveSessionSnapshotAfterMainWindowRegistration(
            isTerminatingApp: isTerminatingApp,
            didApplyStartupSessionRestore: didApplyStartupSessionRestore,
            isApplyingSessionRestore: isApplyingSessionRestore,
            isStartupSessionRestorePending: !didAttemptStartupSessionRestore
        ) {
            saveSessionSnapshotAfterLoadingProcessDetectedIndexes(includeScrollback: false)
        }
    }

    @discardableResult
    private func attemptStartupSessionRestoreIfNeeded(primaryWindow: NSWindow) -> Bool {
        guard !didAttemptStartupSessionRestore else { return false }
        guard SurfaceResumeApprovalStore.signingSecretIsReady else {
            SurfaceResumeApprovalStore.whenSigningSecretReady { [weak self, weak primaryWindow] in
                DispatchQueue.main.async {
                    guard let self, let primaryWindow else { return }
                    self.attemptStartupSessionRestoreAndSaveIfNeeded(primaryWindow: primaryWindow)
                }
            }
            return false
        }
        didAttemptStartupSessionRestore = true
        // Flush deferred navigation links unless additional restored windows remain pending.
        defer {
            if !isApplyingSessionRestore {
                flushPendingStartupNavigationURLRequests()
            }
        }
        guard !didHandleExplicitOpenIntentAtStartup else { return false }
        guard let primaryContext = contextForMainTerminalWindow(primaryWindow) else { return false }

        let startupSnapshot = startupSessionSnapshot
        primaryContext.tabManager.prepareLegacyWorkspaceCustomizationMigration(
            afterRestoring: startupSnapshot?.windows.flatMap(\.tabManager.workspaces) ?? []
        )
        let primaryWindowSnapshot = startupSnapshot?.windows.first
        if let primaryWindowSnapshot {
            if !isApplyingSessionRestore {
            }
            isApplyingSessionRestore = true
#if DEBUG
            cmdrDebugLog(
                "session.restore.start windows=\(startupSnapshot?.windows.count ?? 0) " +
                    "primaryFrame={\(sessionRectLogDescription(primaryWindowSnapshot.frame))} " +
                    "primaryDisplay={\(debugSessionDisplayDescription(primaryWindowSnapshot.display))}"
            )
#endif
            applySessionWindowSnapshot(
                primaryWindowSnapshot,
                to: primaryContext,
                window: primaryWindow
            )
        } else {
            let displays = currentDisplayGeometries()
            let fallbackGeometry = persistedWindowGeometry()
            if let restoredFrame = Self.resolvedStartupPrimaryWindowFrame(
                primarySnapshot: nil,
                fallbackFrame: fallbackGeometry?.frame,
                fallbackDisplaySnapshot: fallbackGeometry?.display,
                availableDisplays: displays.available,
                fallbackDisplay: displays.fallback
            ) {
                primaryWindow.setFrame(restoredFrame, display: true)
            }
        }

        guard let startupSnapshot else { return false }

        let additionalWindows = Array(startupSnapshot
            .windows
            .dropFirst()
            .prefix(max(0, SessionPersistencePolicy.maxWindowsPerSnapshot - 1)))
#if DEBUG
        for (index, windowSnapshot) in additionalWindows.enumerated() {
            cmdrDebugLog(
                "session.restore.enqueueAdditional idx=\(index + 1) " +
                    "frame={\(sessionRectLogDescription(windowSnapshot.frame))} " +
                    "display={\(debugSessionDisplayDescription(windowSnapshot.display))}"
            )
        }
#endif
        if !additionalWindows.isEmpty {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                var excludedStableIdentities = self.liveStableIdentitySet()
                var excludedWorkspaceIds = self.liveWorkspaceIdSet()
                for windowSnapshot in additionalWindows {
                    let windowId = self.createMainWindow(
                        sessionWindowSnapshot: windowSnapshot,
                        excludingStableIdentitiesFromSessionSnapshot: excludedStableIdentities,
                        excludingWorkspaceIdsFromSessionSnapshot: excludedWorkspaceIds
                    )
                    if let context = self.mainWindowContexts.values.first(where: { $0.windowId == windowId }) {
                        excludedStableIdentities.formUnion(context.tabManager.liveStableIdentitySet())
                        excludedWorkspaceIds.formUnion(context.tabManager.liveWorkspaceIdSet())
                    }
                }
                self.completeSessionRestoreOperation(isManualReopen: false)
            }
        } else {
            completeSessionRestoreOperation(isManualReopen: false)
        }
        return true
    }

    private func completeSessionRestoreOperation(isManualReopen: Bool) {
        // Every restored workspace has enqueued its identity aliases by now;
        // the journal consumer is FIFO, so the replay fold sees all of them.
        if !isManualReopen {
        }
        startupSessionSnapshot = nil
        let wasApplyingSessionRestore = isApplyingSessionRestore
        isApplyingSessionRestore = false
        if wasApplyingSessionRestore {
            NotificationCenter.default.post(name: .mainWindowContextsDidChange, object: self)
        }
        if isScreenChangeCaptureSuppressed {
            // A display change arrived mid-restore and its reconcile pass was
            // skipped. Queue it now that restore is done
            // so remembered frames for the new configuration are applied and
            // `lastAppliedConfigurationSignature` catches up.
            scheduleScreenChangeReconcileWhenIdle()
        }
        flushPendingStartupNavigationURLRequests()
        // After a crash restore, the recovered scrollback lives only in memory
        // under the restored panel ids; write it back as checkpoints so a second
        // crash keeps it. A clean launch or manual reopen restored from a
        // scrollback-bearing save, so the next checkpoint suffices there.
        if !isManualReopen, previousSessionLaunchWasUnclean {
            sessionScrollbackCheckpointCoordinator?.seed(sessionScrollbackCheckpointRestoredSeeds())
        }
        if Self.shouldSaveSessionSnapshotOnRestoreCompletion(isManualReopen: isManualReopen) {
            // Auto-resume input can be queued before tmux has spawned; preserve
            // restored process-detected bindings until a later live scan.
            _ = saveSessionSnapshot(includeScrollback: false)
        }
    }

    private func consumeWindowlessRecoverableRouteForSessionReopen(windowId: UUID) {
        guard let route = mainWindowLifecycleCoordinator.orphanedRoute(windowId: windowId),
              route.window == nil else {
            return
        }
        retireWindowlessRecoverableMainWindowRoute(route)
    }

    @discardableResult
    func reopenPreviousSession(shouldActivate: Bool = true) -> Bool {
        guard let snapshot = sessionSnapshotStore.loadReopenSessionSnapshot(fileURL: nil) else {
            return false
        }
        return restorePreviousSessionSnapshot(snapshot, shouldActivate: shouldActivate)
    }

    @discardableResult
    func restorePreviousSessionSnapshot(
        _ snapshot: AppSessionSnapshot,
        shouldActivate: Bool = true
    ) -> Bool {
        guard let snapshot = SessionPersistencePolicy.pruningCmdrCrashDiagnosticWindows(from: snapshot).snapshot else {
            return false
        }
        let snapshotWindows = Array(
            snapshot.windows.prefix(SessionPersistencePolicy.maxWindowsPerSnapshot)
        )
        guard !snapshotWindows.isEmpty else { return false }

        (tabManager ?? mainWindowContexts.values.first?.tabManager)?
            .prepareLegacyWorkspaceCustomizationMigration(
                afterRestoring: snapshotWindows.flatMap(\.tabManager.workspaces)
            )
        if !isApplyingSessionRestore {
        }
        isApplyingSessionRestore = true
        startupSessionSnapshot = nil
        didAttemptStartupSessionRestore = true
        for windowSnapshot in snapshotWindows {
            guard let windowId = windowSnapshot.windowId else { continue }
            consumeWindowlessRecoverableRouteForSessionReopen(windowId: windowId)
        }
        var createdWindowIds: [UUID] = []
        var excludedWorkspaceIds = liveWorkspaceIdSet()

        for windowSnapshot in snapshotWindows {
            let windowId = createMainWindow(
                sessionWindowSnapshot: windowSnapshot,
                shouldActivate: false,
                excludingStableIdentitiesFromSessionSnapshot: liveStableIdentitySet(),
                excludingWorkspaceIdsFromSessionSnapshot: excludedWorkspaceIds
            )
            createdWindowIds.append(windowId)
            if let context = mainWindowContexts.values.first(where: { $0.windowId == windowId }) {
                excludedWorkspaceIds.formUnion(context.tabManager.liveWorkspaceIdSet())
            }
        }

        completeSessionRestoreOperation(isManualReopen: true)

        if shouldActivate,
           let primaryWindowId = createdWindowIds.first,
           let primaryWindow = mainWindow(for: primaryWindowId) {
            primaryWindow.makeKeyAndOrderFront(nil)
            setActiveMainWindow(primaryWindow)
            NSRunningApplication.current.activate(
                options: [.activateAllWindows, .activateIgnoringOtherApps]
            )
        }

        return true
    }

    private func applySessionWindowSnapshot(
        _ snapshot: SessionWindowSnapshot,
        to context: MainWindowContext,
        window: NSWindow?
    ) {
#if DEBUG
        cmdrDebugLog(
            "session.restore.apply window=\(context.windowId.uuidString.prefix(8)) " +
                "liveWin=\(window?.windowNumber ?? -1) " +
                "snapshotFrame={\(sessionRectLogDescription(snapshot.frame))} " +
                "snapshotDisplay={\(debugSessionDisplayDescription(snapshot.display))}"
        )
#endif
        context.tabManager.restoreSessionSnapshot(
            snapshot.tabManager,
            deferBrowserPanels: true,
            workspaceCreateIdempotencyCache: TerminalController.shared.workspaceCreateIdempotencyCache
        )
        // Seed restored per-config frames for later configuration switches.
        if let configFrames = snapshot.configFrames {
            windowConfigFrames[context.windowId] = SessionConfigFrameRing(entries: configFrames)
        }
        if let originalWindowId = snapshot.windowId,
           originalWindowId != context.windowId {
        }
        context.sidebarState.setVisible(snapshot.sidebar.isVisible)
        context.sidebarState.persistedWidth = CGFloat(
            SessionPersistencePolicy.sanitizedSidebarWidth(snapshot.sidebar.width)
        )
        context.sidebarSelectionState.selection = snapshot.sidebar.selection.sidebarSelection

        if let restoredFrame = resolvedWindowFrame(from: snapshot), let window {
            window.setFrame(restoredFrame, display: true)
#if DEBUG
            cmdrDebugLog(
                "session.restore.frameApplied window=\(context.windowId.uuidString.prefix(8)) " +
                    "applied={\(nsRectLogDescription(window.frame))}"
            )
#endif
        }
    }

    private func resolvedWindowFrame(from snapshot: SessionWindowSnapshot?) -> NSRect? {
        let displays = currentDisplayGeometries()
        return Self.resolvedWindowFrame(
            from: snapshot,
            currentSignature: displays.available
                .displayConfigurationSignature(isMirrored: Self.displaysAreMirrored()),
            availableDisplays: displays.available,
            fallbackDisplay: displays.fallback
        )
    }

    nonisolated static func resolvedStartupPrimaryWindowFrame(
        primarySnapshot: SessionWindowSnapshot?,
        fallbackFrame: SessionRectSnapshot?,
        fallbackDisplaySnapshot: SessionDisplaySnapshot?,
        availableDisplays: [SessionDisplayGeometry],
        fallbackDisplay: SessionDisplayGeometry?,
        isMirrored: Bool = false
    ) -> CGRect? {
        if let primary = resolvedWindowFrame(
            from: primarySnapshot,
            currentSignature: availableDisplays.displayConfigurationSignature(isMirrored: isMirrored),
            availableDisplays: availableDisplays,
            fallbackDisplay: fallbackDisplay
        ) {
            return primary
        }

        return resolvedWindowFrame(
            from: fallbackFrame,
            display: fallbackDisplaySnapshot,
            availableDisplays: availableDisplays,
            fallbackDisplay: fallbackDisplay
        )
    }

    nonisolated static func resolvedWindowFrame(
        from frameSnapshot: SessionRectSnapshot?,
        display displaySnapshot: SessionDisplaySnapshot?,
        availableDisplays: [SessionDisplayGeometry],
        fallbackDisplay: SessionDisplayGeometry?
    ) -> CGRect? {
        guard let frameSnapshot else { return nil }
        let frame = frameSnapshot.cgRect
        guard frame.width.isFinite,
              frame.height.isFinite,
              frame.origin.x.isFinite,
              frame.origin.y.isFinite else {
            return nil
        }

        let minWidth = CGFloat(SessionPersistencePolicy.minimumWindowWidth)
        let minHeight = CGFloat(SessionPersistencePolicy.minimumWindowHeight)
        guard frame.width >= minWidth,
              frame.height >= minHeight else {
            return nil
        }

        guard !availableDisplays.isEmpty else { return frame }

        let resolvedFrame: CGRect
        if let targetDisplay = display(for: displaySnapshot, in: availableDisplays) {
            if canReuseSavedDisplayCoordinates(
                frame: frame,
                displaySnapshot: displaySnapshot,
                targetDisplay: targetDisplay
            ) {
                resolvedFrame = frame
            } else {
                resolvedFrame = resolvedWindowFrame(
                    frame: frame,
                    displaySnapshot: displaySnapshot,
                    targetDisplay: targetDisplay,
                    minWidth: minWidth,
                    minHeight: minHeight
                )
            }
        } else if availableDisplays.contains(where: { $0.visibleFrame.intersects(frame) }) {
            resolvedFrame = frame
        } else if let fallbackDisplay,
                  let sourceReference = displaySnapshot?.visibleFrame?.cgRect ?? displaySnapshot?.frame?.cgRect {
            resolvedFrame = remappedFrame(
                frame,
                from: sourceReference,
                to: fallbackDisplay.visibleFrame,
                minWidth: minWidth,
                minHeight: minHeight
            )
        } else if let fallbackDisplay,
                  !availableDisplays.contains(where: { $0.visibleFrame.intersects(frame) }) {
            resolvedFrame = centeredFrame(
                frame,
                in: fallbackDisplay.visibleFrame,
                minWidth: minWidth,
                minHeight: minHeight
            )
        } else {
            resolvedFrame = frame
        }

        // Display identity and overlap with current displays decide whether the
        // saved coordinates can be reused or must first be remapped. Visibility
        // is a separate invariant: every restored candidate passes through the
        // same fit core used after live display-topology changes.
        return MainWindowVisibleFrameFitCore().fittedFrame(
            for: resolvedFrame,
            displays: availableDisplays,
            minimumWidth: minWidth,
            minimumHeight: minHeight
        ) ?? resolvedFrame
    }

    private nonisolated static func resolvedWindowFrame(
        frame: CGRect,
        displaySnapshot: SessionDisplaySnapshot?,
        targetDisplay: SessionDisplayGeometry,
        minWidth: CGFloat,
        minHeight: CGFloat
    ) -> CGRect {
        if targetDisplay.visibleFrame.intersects(frame) {
            return frame
        }

        if let sourceReference = displaySnapshot?.visibleFrame?.cgRect ?? displaySnapshot?.frame?.cgRect {
            return remappedFrame(
                frame,
                from: sourceReference,
                to: targetDisplay.visibleFrame,
                minWidth: minWidth,
                minHeight: minHeight
            )
        }

        return centeredFrame(
            frame,
            in: targetDisplay.visibleFrame,
            minWidth: minWidth,
            minHeight: minHeight
        )
    }

    private nonisolated static func display(
        for snapshot: SessionDisplaySnapshot?,
        in displays: [SessionDisplayGeometry]
    ) -> SessionDisplayGeometry? {
        guard let snapshot else { return nil }
        if let stableID = snapshot.stableID, !stableID.isEmpty {
            let matches = displays.filter { $0.stableID == stableID }
            if matches.count == 1 { return matches[0] }
            if let geometryMatch = displayMatchingSnapshotGeometry(for: snapshot, in: matches) {
                return geometryMatch
            }
            let unidentifiedDisplays = displays.filter { ($0.stableID ?? "").isEmpty }
            return displayMatchingSnapshotGeometry(for: snapshot, in: unidentifiedDisplays)
        }
        if let displayID = snapshot.displayID,
           let exact = displays.first(where: { $0.displayID == displayID }) {
            return exact
        }
        return displayMatchingSnapshotGeometry(for: snapshot, in: displays)
    }

    private nonisolated static func remappedFrame(
        _ frame: CGRect,
        from sourceRect: CGRect,
        to targetRect: CGRect,
        minWidth: CGFloat,
        minHeight: CGFloat
    ) -> CGRect {
        let source = sourceRect.standardized
        let target = targetRect.standardized
        guard source.width.isFinite,
              source.height.isFinite,
              source.width > 1,
              source.height > 1,
              target.width.isFinite,
              target.height.isFinite,
              target.width > 0,
              target.height > 0 else {
            return centeredFrame(frame, in: targetRect, minWidth: minWidth, minHeight: minHeight)
        }

        let relativeX = (frame.minX - source.minX) / source.width
        let relativeY = (frame.minY - source.minY) / source.height
        let relativeWidth = frame.width / source.width
        let relativeHeight = frame.height / source.height

        let remapped = CGRect(
            x: target.minX + (relativeX * target.width),
            y: target.minY + (relativeY * target.height),
            width: target.width * relativeWidth,
            height: target.height * relativeHeight
        )
        return clampFrame(remapped, within: target, minWidth: minWidth, minHeight: minHeight)
    }

    private nonisolated static func centeredFrame(
        _ frame: CGRect,
        in visibleFrame: CGRect,
        minWidth: CGFloat,
        minHeight: CGFloat
    ) -> CGRect {
        let centered = CGRect(
            x: visibleFrame.midX - (frame.width / 2),
            y: visibleFrame.midY - (frame.height / 2),
            width: frame.width,
            height: frame.height
        )
        return clampFrame(centered, within: visibleFrame, minWidth: minWidth, minHeight: minHeight)
    }

    private nonisolated static func canReuseSavedDisplayCoordinates(
        frame: CGRect,
        displaySnapshot: SessionDisplaySnapshot?,
        targetDisplay: SessionDisplayGeometry
    ) -> Bool {
        guard let displaySnapshot else { return false }
        if let stableID = displaySnapshot.stableID, !stableID.isEmpty {
            guard targetDisplay.stableID == stableID else { return false }
        } else {
            guard let snapshotDisplayID = displaySnapshot.displayID,
                  let targetDisplayID = targetDisplay.displayID,
                  snapshotDisplayID == targetDisplayID else { return false }
        }

        let visibleMatches = displaySnapshot.visibleFrame.map {
            rectApproximatelyEqual($0.cgRect, targetDisplay.visibleFrame)
        } ?? false
        let frameMatches = displaySnapshot.frame.map {
            rectApproximatelyEqual($0.cgRect, targetDisplay.frame)
        } ?? false
        guard visibleMatches || frameMatches else { return false }

        return frame.width.isFinite
            && frame.height.isFinite
            && frame.origin.x.isFinite
            && frame.origin.y.isFinite
    }

    private nonisolated static func rectApproximatelyEqual(
        _ lhs: CGRect,
        _ rhs: CGRect,
        tolerance: CGFloat = 1
    ) -> Bool {
        let lhsStd = lhs.standardized
        let rhsStd = rhs.standardized
        return abs(lhsStd.origin.x - rhsStd.origin.x) <= tolerance
            && abs(lhsStd.origin.y - rhsStd.origin.y) <= tolerance
            && abs(lhsStd.size.width - rhsStd.size.width) <= tolerance
            && abs(lhsStd.size.height - rhsStd.size.height) <= tolerance
    }

    /// Schedule a session snapshot after todo edits settle, through the same
    /// autosave owner that gates timer and typing-debounced saves.
    func saveTodoState(in _: Workspace) {
        sessionAutosaveCoordinator.scheduleTodoStateSave(
            isApplyingSessionRestore: isApplyingSessionRestore
        )
    }

    private func installLifecycleSnapshotObserversIfNeeded() {
        guard !didInstallLifecycleSnapshotObservers else { return }
        didInstallLifecycleSnapshotObservers = true

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let powerOffObserver = workspaceCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isTerminatingApp = true
                _ = self.saveSessionSnapshot(
                    includeScrollback: true,
                    removeWhenEmpty: false
                )
            }
        }
        lifecycleSnapshotObservers.append(powerOffObserver)

        let sessionResignObserver = workspaceCenter.addObserver(
            forName: NSWorkspace.sessionDidResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isTerminatingApp {
                    _ = self.saveSessionSnapshotIncludingProcessDetectedIndexes(includeScrollback: true, removeWhenEmpty: false)
                } else {
                    self.saveSessionSnapshotAfterLoadingProcessDetectedIndexes(includeScrollback: false)
                }
            }
        }
        lifecycleSnapshotObservers.append(sessionResignObserver)

        registerDisplayReconfigurationCallbackIfNeeded()
        let displayReconfigurationObserver = NotificationCenter.default.addObserver(
            forName: Self.displayReconfigurationNotification,
            object: self,
            queue: .main
        ) { [weak self] note in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let isBeginning = note.userInfo?["isBeginning"] as? Bool ?? false
                self.handleDisplayReconfiguration(isBeginning: isBeginning)
            }
        }
        lifecycleSnapshotObservers.append(displayReconfigurationObserver)

        let screenReconcileObserver = NotificationCenter.default.addObserver(
            forName: Self.screenChangeReconcileNotification,
            object: self,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.reconcileMainWindowFramesAfterScreenChange()
            }
        }
        lifecycleSnapshotObservers.append(screenReconcileObserver)

        let screenParamsObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
#if DEBUG
                let names = NSScreen.screens.map(\.localizedName).joined(separator: ", ")
                cmdrDebugLog(
                    "monitorMemory.screenChange displays=\(NSScreen.screens.count) [\(names)]"
                )
#endif
                self.handleScreenParametersDidChange()
            }
        }
        lifecycleSnapshotObservers.append(screenParamsObserver)
    }

    private func disableSuddenTerminationIfNeeded() {
        guard !didDisableSuddenTermination else { return }
        ProcessInfo.processInfo.disableSuddenTermination()
        didDisableSuddenTermination = true
    }

    private func enableSuddenTerminationIfNeeded() {
        guard didDisableSuddenTermination else { return }
        ProcessInfo.processInfo.enableSuddenTermination()
        didDisableSuddenTermination = false
    }

    func sessionAutosaveFingerprint(
        includeScrollback: Bool
    ) -> Int? {
        guard !includeScrollback else { return nil }

        var hasher = Hasher()
        let routes = orderedSessionRouteSnapshots(freezeWindowlessRoutes: false)
        let maximumFingerprintWindows = SessionPersistencePolicy.maxWindowsPerSnapshot
        let currentWindowIds = Set(
            routes.prefix(maximumFingerprintWindows).map(\.windowId)
        )
        let previouslyPersistedWindowIds = Set(
            lastPersistedSessionWindowIds.prefix(maximumFingerprintWindows)
        )
        // Deep work is limited to the windows that can be persisted now plus the
        // bounded set persisted by the previous autosave. A route outside this
        // union cannot affect the next snapshot until topology/order changes.
        let fingerprintCandidateIds = currentWindowIds.union(previouslyPersistedWindowIds)
        let fingerprintCandidates = routes.filter {
            fingerprintCandidateIds.contains($0.windowId)
        }
        let routeProjection = MainWindowRouteAutosaveProjection(
            orderedWindowIds: fingerprintCandidates.map(\.windowId),
            previouslyPersistedWindowIds: lastPersistedSessionWindowIds,
            maximumFingerprintWindows: maximumFingerprintWindows
        )
        // A registered-to-live-orphan transition preserves this lightweight
        // projection, so the lifecycle revision must not force a write for
        // identical session data. Keep it for frozen routes, whose value
        // snapshot is immutable and otherwise has no live fields to fingerprint.
        if routes.contains(where: { route in
            if case .frozen = route { return true }
            return false
        }) {
            hasher.combine(mainWindowLifecycleCoordinator.persistenceTopologyRevision)
        }
        hasher.combine(routes.count)
        hasher.combine(routeProjection.orderedWindowIds.count)

        // Lifecycle topology is cached by the coordinator. Per-route work here
        // stays constant-time; deep workspace/panel fingerprints are reserved
        // for the bounded persisted-window projection below.
        for route in fingerprintCandidates {
            hasher.combine(route.windowId)
            hasher.combine(route.workspaceCount)
            hasher.combine(route.selectedWorkspaceId)
            hasher.combine(route.hasWindowDock)
        }

        let routesByWindowId = Dictionary(
            uniqueKeysWithValues: fingerprintCandidates.map { ($0.windowId, $0) }
        )
        hasher.combine(routeProjection.fingerprintWindowIds.count)
        for windowId in routeProjection.fingerprintWindowIds {
            guard let route = routesByWindowId[windowId] else { continue }
            switch route {
            case .live(let liveRoute):
                hasher.combine(liveRoute.tabManager.sessionAutosaveFingerprint())
                hasher.combine(liveRoute.sidebar.isVisible)
                hasher.combine(
                    Int(
                        SessionPersistencePolicy.sanitizedSidebarWidth(
                            Double(liveRoute.sidebar.persistedWidth)
                        ).rounded()
                    )
                )

                switch liveRoute.sidebarSelection.selection {
                case .tabs:
                    hasher.combine(0)
                case .notifications:
                    hasher.combine(1)
                }

                if let window = liveRoute.window {
                    Self.hashFrame(window.frame, into: &hasher)
                } else {
                    hasher.combine(-1)
                }
            case .frozen:
                // Frozen routes are immutable. Their transition increments the
                // coordinator revision, so repeated autosaves need no deep walk.
                hasher.combine("frozen")
            }
        }

        return hasher.finalize()
    }

    @discardableResult
    private func saveSessionSnapshot(
        includeScrollback: Bool,
        removeWhenEmpty: Bool = false,
        preserveManualRestoreBackupOnMissingPrimary: Bool = false
    ) -> Bool {
        if Self.shouldSkipSessionSaveDuringStartupTransition(
            isStartupSessionRestorePending: !didAttemptStartupSessionRestore,
            isApplyingSessionRestore: isApplyingSessionRestore,
            includeScrollback: includeScrollback
        ) {
#if DEBUG
            cmdrDebugLog(
                "session.save.skipped reason=startup_restore_transition " +
                    "includeScrollback=\(includeScrollback ? 1 : 0)"
            )
#endif
            return false
        }
        let writeSynchronously = Self.shouldWriteSessionSnapshotSynchronously(
            isTerminatingApp: isTerminatingApp,
            includeScrollback: includeScrollback
        )
        if writeSynchronously {
            TextBoxInputTextView.flushPendingSessionDraftAttachmentCopies()
        }
#if DEBUG
        let timingStart = CmdrTypingTiming.start()
        defer {
            CmdrTypingTiming.logDuration(
                path: "session.saveSnapshot",
                startedAt: timingStart,
                extra: "includeScrollback=\(includeScrollback ? 1 : 0) removeWhenEmpty=\(removeWhenEmpty ? 1 : 0) sync=\(writeSynchronously ? 1 : 0)"
            )
        }
#endif

        let snapshotBuildResult = buildSessionSnapshotResult(
            includeScrollback: includeScrollback
        )
        guard let snapshot = snapshotBuildResult.snapshot else {
            let preserveManualRestoreBackup =
                preserveManualRestoreBackupOnMissingPrimary ||
                snapshotBuildResult.didRemoveCrashDiagnosticData
            persistSessionSnapshot(
                nil,
                removeWhenEmpty: removeWhenEmpty || snapshotBuildResult.didRemoveCrashDiagnosticData,
                persistedGeometryData: nil,
                synchronously: writeSynchronously,
                preserveManualRestoreBackupOnMissingPrimary: preserveManualRestoreBackup
            )
            return false
        }
        if !includeScrollback {
            lastPersistedSessionWindowIds = snapshot.windows.compactMap(\.windowId)
        }

        let persistedGeometryData = snapshot.windows.first.flatMap { primaryWindow in
            Self.encodedPersistedWindowGeometryData(
                frame: primaryWindow.frame,
                display: primaryWindow.display
            )
        }

#if DEBUG
        debugLogSessionSaveSnapshot(snapshot, includeScrollback: includeScrollback)
#endif
        persistSessionSnapshot(
            snapshot,
            removeWhenEmpty: false,
            persistedGeometryData: persistedGeometryData,
            synchronously: writeSynchronously
        )
        return true
    }

#if DEBUG
    func debugBenchmarkSessionSnapshot(
        includeScrollback: Bool,
        persist: Bool
    ) -> [String: Any] {
        [:]
    }

    func debugBuildSessionSnapshotForTesting(
        includeScrollback: Bool
    ) -> AppSessionSnapshot? {
        buildSessionSnapshot(includeScrollback: includeScrollback)
    }

    func debugSeedSessionSnapshotScrollback(charactersPerTerminal: Int) -> [String: Any] {
        [:]
    }
#endif

    nonisolated static func shouldPersistSnapshotOnWindowUnregister(isTerminatingApp: Bool) -> Bool {
        !isTerminatingApp
    }

    nonisolated static func shouldSaveSessionSnapshotAfterMainWindowRegistration(
        isTerminatingApp: Bool,
        didApplyStartupSessionRestore: Bool,
        isApplyingSessionRestore: Bool,
        isStartupSessionRestorePending: Bool
    ) -> Bool {
        !isTerminatingApp
            && !didApplyStartupSessionRestore
            && !isApplyingSessionRestore
            && !isStartupSessionRestorePending
    }

    nonisolated static func shouldRunSessionAutosaveTick(
        isTerminatingApp: Bool,
        isStartupSessionRestorePending: Bool
    ) -> Bool {
        SessionAutosaveCoordinator.shouldRunSessionAutosaveTick(
            isTerminatingApp: isTerminatingApp,
            isStartupSessionRestorePending: isStartupSessionRestorePending
        )
    }

    nonisolated static func shouldSaveSessionSnapshotOnApplicationResign(isTerminatingApp _: Bool) -> Bool {
        // App switching must stay cheap. The autosave timer, window/session lifecycle,
        // power-off, update relaunch, and termination paths still persist session state.
        false
    }

    @discardableResult
    private func saveSessionSnapshotUsingCachedProcessDetectedIndexes(
        includeScrollback: Bool,
        removeWhenEmpty: Bool = false
    ) -> Bool {
        // A watchdog fallback or synchronous updater callback must not retry
        // process or filesystem work on the main actor.
        return saveSessionSnapshot(
            includeScrollback: includeScrollback,
            removeWhenEmpty: removeWhenEmpty
        )
    }

    /// Captures the live pane-to-PTY identity before the process scan leaves
    /// the main actor.  Plain `ssh` commonly drops the CMDR_* environment when
    /// it is exec'd by a user's shell, so process detection cannot safely use
    /// environment scope alone.  The terminal surface owns the controlling
    /// TTY and is the authoritative mapping for this save pass.
    @MainActor
    func currentSurfaceTTYDeviceBindings() -> [String: Int64] {
        var bindings: [String: Int64] = [:]
        for manager in liveWorkspaceIdentityTabManagers() {
            for workspace in manager.tabs {
                for (panelID, panel) in workspace.panels {
                    guard let terminal = panel as? TerminalPanel else { continue }
                    let device = workspace.surfaceTTYDevices[panelID]
                        ?? terminal.surface.controllingTTYDeviceIdentifier
                    guard let device, device > 0 else { continue }
                    let key = "\(workspace.id.uuidString):\(panelID.uuidString)"
                    if bindings[key] == nil {
                        bindings[key] = device
                    }
                }
            }
        }
        return bindings
    }

    @discardableResult
    private func saveSessionSnapshotIncludingProcessDetectedIndexes(
        includeScrollback: Bool,
        removeWhenEmpty: Bool = false
    ) -> Bool {
        // Synchronous lifecycle backstops cannot wait for the authoritative off-main load.
        // Revalidate only the already-cached process generations and argv (an empty agent
        // index when startup has not populated that cache yet). No surface scan runs, so the
        // surface binding index is unavailable and live bindings are not reconciled away.
        return saveSessionSnapshot(
            includeScrollback: includeScrollback,
            removeWhenEmpty: removeWhenEmpty
        )
    }

    private func saveSessionSnapshotAfterLoadingProcessDetectedIndexes(
        includeScrollback: Bool,
        removeWhenEmpty: Bool = false,
        preserveManualRestoreBackupOnMissingPrimary: Bool = false
    ) {
        _ = saveSessionSnapshot(
            includeScrollback: includeScrollback,
            removeWhenEmpty: removeWhenEmpty,
            preserveManualRestoreBackupOnMissingPrimary: preserveManualRestoreBackupOnMissingPrimary
        )
    }

    fileprivate func recordTypingActivity() {
        sessionAutosaveCoordinator.recordTypingActivity()
    }

    nonisolated static func shouldWriteSessionSnapshotSynchronously(
        isTerminatingApp: Bool,
        includeScrollback: Bool
    ) -> Bool {
        isTerminatingApp && includeScrollback
    }

    nonisolated static func shouldSkipSessionAutosaveForUnchangedFingerprint(
        isTerminatingApp: Bool,
        includeScrollback: Bool,
        previousFingerprint: Int?,
        currentFingerprint: Int?,
        lastPersistedAt: Date,
        now: Date,
        maximumAutosaveSkippableInterval: TimeInterval = 60
    ) -> Bool {
        SessionAutosaveCoordinator.shouldSkipSessionAutosaveForUnchangedFingerprint(
            isTerminatingApp: isTerminatingApp,
            includeScrollback: includeScrollback,
            previousFingerprint: previousFingerprint,
            currentFingerprint: currentFingerprint,
            lastPersistedAt: lastPersistedAt,
            now: now,
            maximumAutosaveSkippableInterval: maximumAutosaveSkippableInterval
        )
    }

    private nonisolated static func hashFrame(_ frame: NSRect, into hasher: inout Hasher) {
        let standardized = frame.standardized
        let quantized = [
            standardized.origin.x,
            standardized.origin.y,
            standardized.size.width,
            standardized.size.height,
        ].map { Int(($0 * 2).rounded()) }
        quantized.forEach { hasher.combine($0) }
    }

    private func persistSessionSnapshot(
        _ snapshot: AppSessionSnapshot?,
        removeWhenEmpty: Bool,
        persistedGeometryData: Data?,
        synchronously: Bool,
        preserveManualRestoreBackupOnMissingPrimary: Bool = false
    ) {
        guard snapshot != nil || removeWhenEmpty || persistedGeometryData != nil else { return }
        installSessionSnapshotOverwriteGuardIfNeeded()
        let snapshot = snapshotAllowedByOverwriteGuard(snapshot)
        sessionSnapshotPersistenceWriter.persist(
            snapshot,
            removeWhenEmpty: removeWhenEmpty,
            persistedGeometryData: persistedGeometryData,
            synchronously: synchronously,
            preserveManualRestoreBackupOnMissingPrimary: preserveManualRestoreBackupOnMissingPrimary
        )
    }

    func sortedMainWindowContextsForSessionSnapshot() -> [MainWindowContext] {
        mainWindowContexts.values.sorted { lhs, rhs in
            let lhsWindow = lhs.window ?? windowForMainWindowId(lhs.windowId)
            let rhsWindow = rhs.window ?? windowForMainWindowId(rhs.windowId)
            let lhsIsKey = lhsWindow?.isKeyWindow ?? false
            let rhsIsKey = rhsWindow?.isKeyWindow ?? false
            if lhsIsKey != rhsIsKey {
                return lhsIsKey && !rhsIsKey
            }
            return lhs.windowId.uuidString < rhs.windowId.uuidString
        }
    }

    private func buildSessionSnapshot(
        includeScrollback: Bool
    ) -> AppSessionSnapshot? {
        buildSessionSnapshotResult(includeScrollback: includeScrollback).snapshot
    }

    private func buildSessionSnapshotResult(
        includeScrollback: Bool
    ) -> (snapshot: AppSessionSnapshot?, didRemoveCrashDiagnosticData: Bool) {
        let preflightRoutes = orderedSessionRouteSnapshots(freezeWindowlessRoutes: includeScrollback)
        guard !preflightRoutes.isEmpty else { return (nil, false) }
        let routes = preflightRoutes
        var windows: [SessionWindowSnapshot] = []
        var didRemoveCrashDiagnosticData = false
        let createdAt = Date().timeIntervalSince1970
        for route in routes {
            let windowSnapshot: SessionWindowSnapshot
            switch route {
            case .live(let liveRoute):
                windowSnapshot = sessionWindowSnapshot(
                    for: liveRoute,
                    includeScrollback: includeScrollback
                )
            case .frozen(_, let frozenWindowSnapshot):
                windowSnapshot = frozenWindowSnapshot.respectingScrollbackInclusion(
                    includeScrollback
                )
            }

            let pruned = SessionPersistencePolicy.pruningCmdrCrashDiagnosticWindows(
                from: AppSessionSnapshot(
                    version: SessionSnapshotSchema.currentVersion,
                    createdAt: createdAt,
                    windows: [windowSnapshot]
                )
            )
            didRemoveCrashDiagnosticData = didRemoveCrashDiagnosticData || pruned.removedAny
            guard let prunedWindow = pruned.snapshot?.windows.first else {
                if case .frozen(let windowId, _) = route {
                    mainWindowLifecycleCoordinator.removeFrozenOrphanRoute(
                        windowId: windowId
                    )
                }
                continue
            }
            windows.append(prunedWindow)
            if windows.count >= SessionPersistencePolicy.maxWindowsPerSnapshot {
                break
            }
        }

        guard !windows.isEmpty else { return (nil, didRemoveCrashDiagnosticData) }
        let snapshot = AppSessionSnapshot(
            version: SessionSnapshotSchema.currentVersion,
            createdAt: createdAt,
            windows: windows,
            scrollbackCapturedAt: includeScrollback ? createdAt : nil
        )
        return (snapshot, didRemoveCrashDiagnosticData)
    }

    func sessionWindowSnapshot(
        for context: MainWindowContext,
        includeScrollback: Bool
    ) -> SessionWindowSnapshot {
        sessionWindowSnapshot(
            for: registeredMainWindowRouteSnapshot(for: context),
            includeScrollback: includeScrollback
        )
    }

    func sessionWindowSnapshot(
        for route: MainWindowRouteSnapshot,
        includeScrollback: Bool
    ) -> SessionWindowSnapshot {
        let tabManagerSnapshot = route.tabManager.sessionSnapshot(
            includeScrollback: includeScrollback
        )

        let window = route.window
        // Fold the live window's current frame into its per-config ring so the
        // saved snapshot always carries the freshest geometry for the current
        // configuration (subject to the capture firewall).
        if let window {
            captureWindowConfigFrame(window, reason: "sessionSnapshot")
        }
        return SessionWindowSnapshot(
            windowId: route.windowId,
            frame: window.map { SessionRectSnapshot($0.frame) },
            display: displaySnapshot(for: window),
            tabManager: tabManagerSnapshot,
            sidebar: SessionSidebarSnapshot(
                isVisible: route.sidebar.isVisible,
                selection: SessionSidebarSelection(selection: route.sidebarSelection.selection),
                width: SessionPersistencePolicy.sanitizedSidebarWidth(Double(route.sidebar.persistedWidth))
            ),
            configFrames: windowConfigFrames[route.windowId]?.entries,
            dock: nil
        )
    }

    func sessionSidebarSnapshot(for context: MainWindowContext) -> SessionSidebarSnapshot {
        SessionSidebarSnapshot(
            // A sidebar hidden only because the window was too narrow is still wanted.
            isVisible: context.sidebarState.isVisible || context.sidebarState.isAutoCollapsed,
            selection: SessionSidebarSelection(selection: context.sidebarSelectionState.selection),
            width: SessionPersistencePolicy.sanitizedSidebarWidth(
                Double(context.sidebarState.persistedWidth)
            )
        )
    }

    /// Builds a bounded value snapshot for a route that is not represented by a
    /// live `MainWindowContext` (for example, a windowless recoverable owner).
    private func sessionWindowSnapshot(
        windowId: UUID,
        tabManager: TabManager,
        window: NSWindow?,
        sidebarSnapshot: SessionSidebarSnapshot,
        includeScrollback: Bool
    ) -> SessionWindowSnapshot {
        let tabManagerSnapshot = tabManager.sessionSnapshot(
            includeScrollback: includeScrollback
        )
        if let window {
            captureWindowConfigFrame(window, reason: "sessionSnapshot")
        }
        return SessionWindowSnapshot(
            windowId: windowId,
            frame: window.map { SessionRectSnapshot($0.frame) },
            display: displaySnapshot(for: window),
            tabManager: tabManagerSnapshot,
            sidebar: sidebarSnapshot,
            configFrames: windowConfigFrames[windowId]?.entries,
            dock: nil
        )
    }

#if DEBUG
    private func debugLogSessionSaveSnapshot(
        _ snapshot: AppSessionSnapshot,
        includeScrollback: Bool
    ) {
        cmdrDebugLog(
            "session.save includeScrollback=\(includeScrollback ? 1 : 0) " +
                "windows=\(snapshot.windows.count)"
        )
        for (index, windowSnapshot) in snapshot.windows.enumerated() {
            let workspaceCount = windowSnapshot.tabManager.workspaces.count
            let selectedWorkspace = windowSnapshot.tabManager.selectedWorkspaceIndex.map(String.init) ?? "nil"
            cmdrDebugLog(
                "session.save.window idx=\(index) " +
                    "frame={\(sessionRectLogDescription(windowSnapshot.frame))} " +
                    "display={\(debugSessionDisplayDescription(windowSnapshot.display))} " +
                    "workspaces=\(workspaceCount) selected=\(selectedWorkspace)"
            )
        }
    }

    func sessionRectLogDescription(_ rect: SessionRectSnapshot?) -> String {
        guard let rect else { return "nil" }
        return "x=\(debugSessionNumber(rect.x)) y=\(debugSessionNumber(rect.y)) " +
            "w=\(debugSessionNumber(rect.width)) h=\(debugSessionNumber(rect.height))"
    }

    func nsRectLogDescription(_ rect: NSRect?) -> String {
        guard let rect else { return "nil" }
        return "x=\(debugSessionNumber(Double(rect.origin.x))) " +
            "y=\(debugSessionNumber(Double(rect.origin.y))) " +
            "w=\(debugSessionNumber(Double(rect.size.width))) " +
            "h=\(debugSessionNumber(Double(rect.size.height)))"
    }

    private func debugSessionDisplayDescription(_ display: SessionDisplaySnapshot?) -> String {
        guard let display else { return "nil" }
        let displayIdText = display.displayID.map(String.init) ?? "nil"
        return "id=\(displayIdText) " +
            "frame={\(sessionRectLogDescription(display.frame))} " +
            "visible={\(sessionRectLogDescription(display.visibleFrame))}"
    }

    private func debugSessionNumber(_ value: Double) -> String {
        String(format: "%.1f", value)
    }
#endif

    // Internal (not private): the test target's main-window testing seams
    // (cmdrTests/AppDelegateMainWindowTestingSupport.swift, via @testable
    // import) drive the same registration paths.
    func notifyMainWindowContextsDidChange() {
        NotificationCenter.default.post(name: .mainWindowContextsDidChange, object: self)
    }

    private func finalizeRejectedMainWindowRegistrationIfUnowned(_ tabManager: TabManager) {
        guard !ownsMainWindowTabManager(tabManager) else { return }
        tabManager.finalizeAllWorkspacesForWindowClose()
    }

    /// Register a terminal window with the AppDelegate so menu commands and socket control
    /// can target whichever window is currently active.
    func registerMainWindow(
        _ window: NSWindow,
        windowId: UUID,
        tabManager: TabManager,
        sidebarState: SidebarState,
        sidebarSelectionState: SidebarSelectionState,
        cmdrConfigStore: CmdrConfigStore? = nil
    ) {
        let key = ObjectIdentifier(window)
        let exactContextOwner = mainWindowContext(forExactWindowIdentity: window)
        let exactIdentityOwner = exactContextOwner.map { context in
            (windowId: context.windowId, tabManager: context.tabManager)
        } ?? recoverableMainWindowIdentity(forExactWindow: window)
        if let exactIdentityOwner,
           exactIdentityOwner.windowId != windowId || exactIdentityOwner.tabManager !== tabManager {
#if DEBUG
            cmdrDebugLog(
                "mainWindow.register.exactOwnerMismatch supplied=\(String(windowId.uuidString.prefix(8))) " +
                    "owner=\(String(exactIdentityOwner.windowId.uuidString.prefix(8)))"
            )
#endif
            finalizeRejectedMainWindowRegistrationIfUnowned(tabManager)
            return
        }
        if let windowIdOwner = mainWindowContexts.values.first(where: { $0.windowId == windowId }),
           windowIdOwner.tabManager !== tabManager {
#if DEBUG
            cmdrDebugLog(
                "mainWindow.register.windowIdOwnerMismatch windowId=\(String(windowId.uuidString.prefix(8)))"
            )
#endif
            finalizeRejectedMainWindowRegistrationIfUnowned(tabManager)
            window.orderOut(nil)
            window.close()
            return
        }
        guard !tabManager.isFinalizedForWindowClose else {
            mainWindowVisibilityController.commitClose(window)
            window.orderOut(nil)
            window.close()
            return
        }
        guard !mainWindowVisibilityController.hasCommittedClose(for: window) else {
            // SwiftUI can invoke the window accessor once more while dismantling
            // a retained NSWindow. A committed close is authoritative: never
            // recreate its context or give its terminal graph a respawn route.
            finalizeRejectedMainWindowRegistrationIfUnowned(tabManager)
            return
        }
        let recoverableRoute = recoverableMainWindowRoute(windowId: windowId)
        if let recoverableRoute,
           recoverableRoute.tabManager !== tabManager {
#if DEBUG
            cmdrDebugLog(
                "mainWindow.register.recoverableOwnerMismatch windowId=\(String(windowId.uuidString.prefix(8)))"
            )
#endif
            finalizeRejectedMainWindowRegistrationIfUnowned(tabManager)
            window.orderOut(nil)
            window.close()
            return
        }
        if let tabManagerOwnerWindowId = self.windowId(for: tabManager),
           tabManagerOwnerWindowId != windowId {
#if DEBUG
            cmdrDebugLog(
                "mainWindow.register.tabManagerOwnerMismatch supplied=\(String(windowId.uuidString.prefix(8))) " +
                    "owner=\(String(tabManagerOwnerWindowId.uuidString.prefix(8)))"
            )
#endif
            finalizeRejectedMainWindowRegistrationIfUnowned(tabManager)
            window.orderOut(nil)
            window.close()
            return
        }
#if DEBUG
        let priorManagerToken = debugManagerToken(self.tabManager)
        #endif
        if let existing = mainWindowContexts[key] {
            tabManager.window = window
            tabManager.windowId = existing.windowId
            existing.window = window
            existing.keyboardFocusCoordinator.update(
                window: window,
                tabManager: tabManager
            )
            if let cmdrConfigStore {
                existing.cmdrConfigStore = cmdrConfigStore
            }
            existing.closeObserver = WindowCloseObserver(window: window) { [weak self] in self?.unregisterMainWindow($0) }
        } else if let existing = mainWindowContexts.values.first(where: { $0.windowId == windowId }) {
            if let existingWindow = existing.window,
               existingWindow !== window,
               existingWindow.isVisible || existingWindow.isMiniaturized {
#if DEBUG
                cmdrDebugLog(
                    "mainWindow.register.duplicateIgnored windowId=\(String(windowId.uuidString.prefix(8))) " +
                        "existing={\(debugWindowToken(existingWindow))} duplicate={\(debugWindowToken(window))}"
                )
#endif
                existing.tabManager.window = existingWindow
                existing.tabManager.windowId = existing.windowId
                existing.keyboardFocusCoordinator.update(
                    window: existingWindow,
                    tabManager: existing.tabManager
                )
                finalizeRejectedMainWindowRegistrationIfUnowned(tabManager)
                window.orderOut(nil)
                window.close()
                return
            }
            tabManager.window = window
            tabManager.windowId = windowId
            existing.window = window
            existing.keyboardFocusCoordinator.update(
                window: window,
                tabManager: tabManager
            )
            if let cmdrConfigStore {
                existing.cmdrConfigStore = cmdrConfigStore
            }
            reindexMainWindowContextIfNeeded(existing, for: window)
            existing.closeObserver = WindowCloseObserver(window: window) { [weak self] in self?.unregisterMainWindow($0) }
        } else {
            let proposedContext = MainWindowContext(
                windowId: windowId,
                tabManager: tabManager,
                sidebarState: sidebarState,
                sidebarSelectionState: sidebarSelectionState,
                cmdrConfigStore: cmdrConfigStore,
                window: window,
                workspaceTerminalFontSizeArbiter:
                    workspaceTerminalFontSizeArbiter
            )
            guard let context = mainWindowLifecycleCoordinator.register(
                proposedContext,
                lookupKey: key
            ) else {
#if DEBUG
                cmdrDebugLog(
                    "mainWindow.register.lifecycleCollision windowId=\(String(windowId.uuidString.prefix(8))) " +
                        "window={\(debugWindowToken(window))}"
                )
#endif
                finalizeRejectedMainWindowRegistrationIfUnowned(tabManager)
                window.orderOut(nil)
                window.close()
                return
            }
            tabManager.window = window
            tabManager.windowId = context.windowId
            context.window = window
            context.keyboardFocusCoordinator.update(
                window: window,
                tabManager: tabManager
            )
            if let cmdrConfigStore {
                context.cmdrConfigStore = cmdrConfigStore
            }
            context.closeObserver = WindowCloseObserver(window: window) { [weak self] in self?.unregisterMainWindow($0) }
        }
        if recoverableRoute?.tabManager === tabManager {
            adoptRecoverableMainWindowRoute(windowId: windowId)
        }
        commandPaletteWindowStore.registerWindow(windowId)

#if DEBUG
        cmdrDebugLog(
            "mainWindow.register windowId=\(String(windowId.uuidString.prefix(8))) window={\(debugWindowToken(window))} manager=\(debugManagerToken(tabManager)) priorActiveMgr=\(priorManagerToken) \(debugShortcutRouteSnapshot())"
        )
#endif
        ensureSocketListenerIfEnabled(tabManager: tabManager, source: "mainWindow.register")
        notifyMainWindowContextsDidChange()
        if window.isKeyWindow {
            setActiveMainWindow(window)
        }

        attemptStartupSessionRestoreAndSaveIfNeeded(primaryWindow: window)
        presentCloudWelcomeIfNeeded(over: window)
    }

    /// In release builds, once per Mac after the first main window is up. Tests
    /// never see it; debug builds can open it from Help when needed.
    private func presentCloudWelcomeIfNeeded(over window: NSWindow) {}

#if DEBUG
    func sessionSnapshotForTesting(includeScrollback: Bool = false) -> AppSessionSnapshot? {
        buildSessionSnapshot(includeScrollback: includeScrollback)
    }
#endif

    /// Lifted to ``CmdrWindowing/MainWindowSummary``; aliased so existing
    /// `AppDelegate.MainWindowSummary` references stay source-identical.
    typealias MainWindowSummary = CmdrWindowing.MainWindowSummary

    struct WindowMoveTarget: Identifiable {
        let windowId: UUID
        let label: String
        let tabManager: TabManager
        let isCurrentWindow: Bool

        var id: UUID { windowId }
    }

    struct WorkspaceMoveTarget: Identifiable {
        let windowId: UUID
        let workspaceId: UUID
        let windowLabel: String
        let workspaceTitle: String
        let tabManager: TabManager
        let isCurrentWindow: Bool

        var id: String { "\(windowId.uuidString):\(workspaceId.uuidString)" }
        var label: String {
            isCurrentWindow ? workspaceTitle : "\(workspaceTitle) (\(windowLabel))"
        }
    }

    func windowMoveTargets(referenceWindowId: UUID?) -> [WindowMoveTarget] {
        let orderedSummaries = orderedMainWindowSummaries(referenceWindowId: referenceWindowId)
        let labels = windowLabelsById(orderedSummaries: orderedSummaries, referenceWindowId: referenceWindowId)
        return orderedSummaries.compactMap { summary in
            guard let manager = tabManagerFor(windowId: summary.windowId) else { return nil }
            let label = labels[summary.windowId] ?? "Window"
            return WindowMoveTarget(
                windowId: summary.windowId,
                label: label,
                tabManager: manager,
                isCurrentWindow: summary.windowId == referenceWindowId
            )
        }
    }

    func workspaceMoveTargets(excludingWorkspaceId: UUID? = nil, referenceWindowId: UUID?) -> [WorkspaceMoveTarget] {
        let orderedSummaries = orderedMainWindowSummaries(referenceWindowId: referenceWindowId)
        let labels = windowLabelsById(orderedSummaries: orderedSummaries, referenceWindowId: referenceWindowId)

        var targets: [WorkspaceMoveTarget] = []
        targets.reserveCapacity(orderedSummaries.reduce(0) { partial, summary in
            partial + summary.workspaceCount
        })

        for summary in orderedSummaries {
            guard let manager = tabManagerFor(windowId: summary.windowId) else { continue }
            let windowLabel = labels[summary.windowId] ?? "Window"
            let isCurrentWindow = summary.windowId == referenceWindowId
            for workspace in manager.tabs {
                if workspace.id == excludingWorkspaceId {
                    continue
                }
                targets.append(
                    WorkspaceMoveTarget(
                        windowId: summary.windowId,
                        workspaceId: workspace.id,
                        windowLabel: windowLabel,
                        workspaceTitle: workspaceDisplayName(workspace),
                        tabManager: manager,
                        isCurrentWindow: isCurrentWindow
                    )
                )
            }
        }

        return targets
    }

    @discardableResult
    func moveWorkspaceToWindow(workspaceId: UUID, windowId: UUID, atIndex: Int? = nil, focus: Bool = true) -> Bool {
        guard let sourceManager = tabManagerFor(tabId: workspaceId),
              let destinationManager = tabManagerFor(windowId: windowId) else {
            return false
        }

        if sourceManager === destinationManager {
            if focus {
                destinationManager.focusTab(workspaceId, suppressFlash: true)
                _ = focusMainWindow(windowId: windowId)
                TerminalController.shared.setActiveTabManager(destinationManager)
            }
            return true
        }

        guard let workspace = sourceManager.detachWorkspace(tabId: workspaceId) else { return false }
        destinationManager.attachWorkspace(workspace, at: atIndex, select: focus)

        if focus {
            _ = focusMainWindow(windowId: windowId)
            TerminalController.shared.setActiveTabManager(destinationManager)
        }
        return true
    }

    @discardableResult
    func moveWorkspaceToNewWindow(workspaceId: UUID, focus: Bool = true) -> UUID? {
        // Resolve the owner before creating the destination. The active/fallback
        // window may differ from the workspace's source, especially when moving
        // a workspace out of a native fullscreen window.
        let sourceWindow = mainWindowContainingWorkspace(workspaceId)
        let windowId = createMainWindow(sourceWindow: sourceWindow)
        guard let destinationManager = tabManagerFor(windowId: windowId) else { return nil }
        let bootstrapWorkspaceId = destinationManager.tabs.first?.id

        guard moveWorkspaceToWindow(workspaceId: workspaceId, windowId: windowId, focus: focus) else {
            _ = closeMainWindow(windowId: windowId, recordHistory: false)
            return nil
        }

        // Remove the bootstrap workspace from the new window once the moved workspace arrives.
        if let bootstrapWorkspaceId,
           bootstrapWorkspaceId != workspaceId,
           let bootstrapWorkspace = destinationManager.tabs.first(where: { $0.id == bootstrapWorkspaceId }),
           destinationManager.tabs.count > 1 {
            destinationManager.closeWorkspace(bootstrapWorkspace, recordHistory: false)
        }
        return windowId
    }

    func locateBonsplitSurface(tabId: UUID) -> (windowId: UUID, workspaceId: UUID, panelId: UUID, tabManager: TabManager)? {
        let bonsplitTabId = TabID(uuid: tabId)
        for context in mainWindowContexts.values {
            for workspace in context.tabManager.tabs {
                if let panelId = workspace.panelIdFromSurfaceId(bonsplitTabId) {
                    return (context.windowId, workspace.id, panelId, context.tabManager)
                }
            }
        }
        for route in recoverableMainWindowRoutes() {
            guard let manager = route.tabManager else { continue }
            for workspace in manager.tabs {
                if let panelId = workspace.panelIdFromSurfaceId(bonsplitTabId) {
                    return (route.windowId, workspace.id, panelId, manager)
                }
            }
        }
        return nil
    }

    @discardableResult
    func moveSurface(
        panelId: UUID,
        toWorkspace targetWorkspaceId: UUID,
        targetPane: PaneID? = nil,
        targetIndex: Int? = nil,
        splitTarget: (orientation: SplitOrientation, insertFirst: Bool)? = nil,
        focus: Bool = true,
        focusWindow: Bool = true
    ) -> Bool {
#if DEBUG
        let moveStart = ProcessInfo.processInfo.systemUptime
        let splitLabel = splitTarget.map { split in
            "\(split.orientation.rawValue):\(split.insertFirst ? 1 : 0)"
        } ?? "none"
        func elapsedMs(since start: TimeInterval) -> String {
            let ms = (ProcessInfo.processInfo.systemUptime - start) * 1000
            return String(format: "%.2f", ms)
        }
        cmdrDebugLog(
            "surface.move.begin panel=\(panelId.uuidString.prefix(5)) targetWs=\(targetWorkspaceId.uuidString.prefix(5)) " +
            "targetPane=\(targetPane?.id.uuidString.prefix(5) ?? "auto") targetIndex=\(targetIndex.map(String.init) ?? "nil") " +
            "split=\(splitLabel) focus=\(focus ? 1 : 0) focusWindow=\(focusWindow ? 1 : 0)"
        )
#endif
        guard let source = locateSurface(surfaceId: panelId) else {
#if DEBUG
            cmdrDebugLog("surface.move.fail panel=\(panelId.uuidString.prefix(5)) reason=sourcePanelNotFound elapsedMs=\(elapsedMs(since: moveStart))")
#endif
            return false
        }
        guard let sourceWorkspace = source.tabManager.tabs.first(where: { $0.id == source.workspaceId }) else {
#if DEBUG
            cmdrDebugLog("surface.move.fail panel=\(panelId.uuidString.prefix(5)) reason=sourceWorkspaceMissing elapsedMs=\(elapsedMs(since: moveStart))")
#endif
            return false
        }
        guard let destinationManager = tabManagerFor(tabId: targetWorkspaceId) else {
#if DEBUG
            cmdrDebugLog("surface.move.fail panel=\(panelId.uuidString.prefix(5)) reason=destinationManagerMissing elapsedMs=\(elapsedMs(since: moveStart))")
#endif
            return false
        }
        guard let destinationWorkspace = destinationManager.tabs.first(where: { $0.id == targetWorkspaceId }) else {
#if DEBUG
            cmdrDebugLog("surface.move.fail panel=\(panelId.uuidString.prefix(5)) reason=destinationWorkspaceMissing elapsedMs=\(elapsedMs(since: moveStart))")
#endif
            return false
        }
#if DEBUG
        cmdrDebugLog(
            "surface.move.route panel=\(panelId.uuidString.prefix(5)) sourceWs=\(sourceWorkspace.id.uuidString.prefix(5)) " +
            "sourceWin=\(source.windowId.uuidString.prefix(5)) destinationWs=\(destinationWorkspace.id.uuidString.prefix(5)) " +
            "sameWorkspace=\(destinationWorkspace.id == sourceWorkspace.id ? 1 : 0)"
        )
#endif

        guard destinationWorkspace.acceptsSurface(from: sourceWorkspace, panelID: panelId) else { return false }

        let resolvedTargetPane = targetPane.flatMap { pane in
            destinationWorkspace.bonsplitController.allPaneIds.first(where: { $0 == pane })
        } ?? destinationWorkspace.bonsplitController.focusedPaneId
            ?? destinationWorkspace.bonsplitController.allPaneIds.first

        guard let resolvedTargetPane else {
#if DEBUG
            cmdrDebugLog(
                "surface.move.fail panel=\(panelId.uuidString.prefix(5)) reason=targetPaneMissing " +
                "destinationWs=\(destinationWorkspace.id.uuidString.prefix(5)) elapsedMs=\(elapsedMs(since: moveStart))"
            )
#endif
            return false
        }

        if destinationWorkspace.id == sourceWorkspace.id {
            if let splitTarget {
                guard let sourceTabId = sourceWorkspace.surfaceIdFromPanelId(panelId),
                      sourceWorkspace.splitPaneMovingTab(
                        resolvedTargetPane,
                        orientation: splitTarget.orientation,
                        movingTab: sourceTabId,
                        insertFirst: splitTarget.insertFirst,
                        focusIntent: focus ? .activateMovedTab : .preserveCurrent
                      ) != nil else {
#if DEBUG
                    cmdrDebugLog(
                        "surface.move.fail panel=\(panelId.uuidString.prefix(5)) reason=sameWorkspaceSplitFailed " +
                        "targetPane=\(resolvedTargetPane.id.uuidString.prefix(5)) split=\(splitLabel) " +
                        "elapsedMs=\(elapsedMs(since: moveStart))"
                    )
#endif
                    return false
                }
                if focus {
                    source.tabManager.focusTab(sourceWorkspace.id, surfaceId: panelId, suppressFlash: true)
                }
#if DEBUG
                cmdrDebugLog(
                    "surface.move.end panel=\(panelId.uuidString.prefix(5)) path=sameWorkspaceSplit moved=1 " +
                    "targetPane=\(resolvedTargetPane.id.uuidString.prefix(5)) elapsedMs=\(elapsedMs(since: moveStart))"
                )
#endif
                return true
            }

            let moved = sourceWorkspace.moveSurface(
                panelId: panelId,
                toPane: resolvedTargetPane,
                atIndex: targetIndex,
                focus: focus
            )
#if DEBUG
            cmdrDebugLog(
                "surface.move.end panel=\(panelId.uuidString.prefix(5)) path=sameWorkspaceMove moved=\(moved ? 1 : 0) " +
                "targetPane=\(resolvedTargetPane.id.uuidString.prefix(5)) targetIndex=\(targetIndex.map(String.init) ?? "nil") " +
                "elapsedMs=\(elapsedMs(since: moveStart))"
            )
#endif
            return moved
        }

        let sourcePane = sourceWorkspace.paneId(forPanelId: panelId)
        let sourceIndex = sourceWorkspace.indexInPane(forPanelId: panelId)
#if DEBUG
        let detachStart = ProcessInfo.processInfo.systemUptime
#endif

        guard let detached = sourceWorkspace.detachSurface(panelId: panelId) else {
#if DEBUG
            cmdrDebugLog(
                "surface.move.fail panel=\(panelId.uuidString.prefix(5)) reason=detachFailed " +
                "elapsedMs=\(elapsedMs(since: moveStart))"
            )
#endif
            return false
        }
#if DEBUG
        let detachMs = elapsedMs(since: detachStart)
        let attachStart = ProcessInfo.processInfo.systemUptime
#endif
        guard destinationWorkspace.attachDetachedSurface(
            detached,
            inPane: resolvedTargetPane,
            atIndex: targetIndex,
            focus: focus
        ) != nil else {
            rollbackDetachedSurface(
                detached,
                to: sourceWorkspace,
                sourcePane: sourcePane,
                sourceIndex: sourceIndex,
                focus: focus
            )
#if DEBUG
            cmdrDebugLog(
                "surface.move.fail panel=\(panelId.uuidString.prefix(5)) reason=attachFailed " +
                "detachMs=\(detachMs) elapsedMs=\(elapsedMs(since: moveStart))"
            )
#endif
            return false
        }
#if DEBUG
        let attachMs = elapsedMs(since: attachStart)
        var splitMs = "0.00"
#endif

        if let splitTarget {
#if DEBUG
            let splitStart = ProcessInfo.processInfo.systemUptime
#endif
            guard let movedTabId = destinationWorkspace.surfaceIdFromPanelId(panelId),
                  destinationWorkspace.splitPaneMovingTab(
                    resolvedTargetPane,
                    orientation: splitTarget.orientation,
                    movingTab: movedTabId,
                    insertFirst: splitTarget.insertFirst,
                    focusIntent: focus ? .activateMovedTab : .preserveCurrent
                  ) != nil else {
                if let detachedFromDestination = destinationWorkspace.detachSurface(panelId: panelId) {
                    rollbackDetachedSurface(
                        detachedFromDestination,
                        to: sourceWorkspace,
                        sourcePane: sourcePane,
                        sourceIndex: sourceIndex,
                        focus: focus
                    )
                }
#if DEBUG
                cmdrDebugLog(
                    "surface.move.fail panel=\(panelId.uuidString.prefix(5)) reason=postAttachSplitFailed " +
                    "detachMs=\(detachMs) attachMs=\(attachMs) elapsedMs=\(elapsedMs(since: moveStart))"
                )
#endif
                return false
            }
#if DEBUG
            splitMs = elapsedMs(since: splitStart)
#endif
        }

#if DEBUG
        let cleanupStart = ProcessInfo.processInfo.systemUptime
#endif
        cleanupEmptySourceWorkspaceAfterSurfaceMove(
            sourceWorkspace: sourceWorkspace,
            sourceManager: source.tabManager,
            sourceWindowId: source.windowId
        )
#if DEBUG
        let cleanupMs = elapsedMs(since: cleanupStart)
        let focusStart = ProcessInfo.processInfo.systemUptime
#endif

        if focus {
            let destinationWindowId = focusWindow ? windowId(for: destinationManager) : nil
            if let destinationWindowId {
                _ = focusMainWindow(windowId: destinationWindowId)
            }
            destinationManager.focusTab(targetWorkspaceId, surfaceId: panelId, suppressFlash: true)
            if let destinationWindowId {
                reassertCrossWindowSurfaceMoveFocusIfNeeded(
                    destinationWindowId: destinationWindowId,
                    sourceWindowId: source.windowId,
                    destinationWorkspaceId: targetWorkspaceId,
                    destinationPanelId: panelId,
                    destinationManager: destinationManager
                )
            }
        }
#if DEBUG
        let focusMs = elapsedMs(since: focusStart)
        cmdrDebugLog(
            "surface.move.end panel=\(panelId.uuidString.prefix(5)) path=crossWorkspace moved=1 " +
            "sourceWs=\(sourceWorkspace.id.uuidString.prefix(5)) destinationWs=\(destinationWorkspace.id.uuidString.prefix(5)) " +
            "targetPane=\(resolvedTargetPane.id.uuidString.prefix(5)) targetIndex=\(targetIndex.map(String.init) ?? "nil") " +
            "split=\(splitLabel) detachMs=\(detachMs) attachMs=\(attachMs) splitMs=\(splitMs) " +
            "cleanupMs=\(cleanupMs) focusMs=\(focusMs) elapsedMs=\(elapsedMs(since: moveStart))"
        )
#endif

        return true
    }

    @discardableResult
    /// Every workspace whose panes are local surface resources, across all main windows.
    func surfaceCatalogWorkspaces() -> [Workspace] {
        var managers: [TabManager] = mainWindowContexts.values.map(\.tabManager)
        if let tabManager, !managers.contains(where: { $0 === tabManager }) {
            managers.append(tabManager)
        }
        return managers.flatMap(\.tabs)
    }

    @discardableResult
    func focusScriptableMainWindow(windowId: UUID, bringToFront shouldBringToFront: Bool) -> Bool {
        guard let state = scriptableMainWindow(windowId: windowId),
              let window = state.window else {
            return false
        }
        setActiveMainWindow(window)
        if shouldBringToFront {
            bringToFront(window)
        }
        return true
    }

    @discardableResult
    func addWorkspace(
        windowId: UUID,
        workingDirectory: String? = nil,
        bringToFront shouldBringToFront: Bool = false,
        select: Bool? = nil,
        placementOverride: WorkspacePlacement? = nil
    ) -> UUID? {
        guard let state = scriptableMainWindow(windowId: windowId) else { return nil }
        if shouldBringToFront, let window = state.window {
            setActiveMainWindow(window)
            bringToFront(window)
        }
        guard let workspace = state.tabManager.addWorkspaceIfActive(
            workingDirectory: workingDirectory,
            select: select ?? shouldBringToFront,
            placementOverride: placementOverride
        ) else { return nil }
        return workspace.id
    }

    /// Routes the sidebar's trailing workspace action through the window that
    /// owns that sidebar, without changing whichever main window is active.
    func createWorkspaceAtEndFromSidebar(
        windowId: UUID,
        tabManager: TabManager
    ) {
        // Remote targets and a configured `ui.newWorkspace.action` go through
        // the shared empty-area path; the plain local case keeps the
        // owning-window route below.
        if sidebarEmptyAreaUsesRemoteNewWorkspaceRouting(tabManager: tabManager)
            || sidebarEmptyAreaHasConfiguredNewWorkspaceAction(tabManager: tabManager) {
            performSidebarEmptyAreaNewWorkspaceAction(tabManager: tabManager)
        } else if addWorkspace(
            windowId: windowId,
            bringToFront: false,
            select: true,
            placementOverride: .end
        ) == nil {
            // Keep previews and transitional windows usable while the
            // per-window context is being registered.
            tabManager.addWorkspaceIfActive(placementOverride: .end)
        }
    }

    private func markCommandPaletteOpenRequested(for window: NSWindow?) {
        guard let window,
              let windowId = mainWindowId(for: window) else { return }
        commandPaletteWindowStore.markOpenRequested(windowId, now: ProcessInfo.processInfo.systemUptime)
    }

    private func postCommandPaletteRequest(
        kind: CommandPaletteRequestKind,
        preferredWindow: NSWindow?,
        source: String,
        userInfo: [AnyHashable: Any]? = nil
    ) {
        let targetWindow = preferredWindow ?? shortcutRoutingActiveWindow
        if let targetWindow,
           let context = contextForMainWindow(targetWindow) {
            _ = context.tabManager.setFocusedBrowserFocusModeActive(false, reason: "commandPaletteRequest.\(source)")
        }
        let markPending = kind.marksPending
        if markPending {
            markCommandPaletteOpenRequested(for: targetWindow)
        }
        NotificationCenter.default.post(
            name: Notification.Name(kind.notificationName),
            object: targetWindow,
            userInfo: userInfo
        )
#if DEBUG
        cmdrDebugLog(
            "shortcut.palette.request source=\(source) " +
            "target={\(debugWindowToken(targetWindow))} " +
            "pendingMarked=\(markPending ? 1 : 0)"
        )
#endif
    }

    func requestCommandPaletteCommands(preferredWindow: NSWindow? = nil, source: String = "api.commandPalette") {
        postCommandPaletteRequest(
            kind: .commands,
            preferredWindow: preferredWindow,
            source: source
        )
    }

    func requestCommandPaletteSwitcher(preferredWindow: NSWindow? = nil, source: String = "api.commandPaletteSwitcher") {
        postCommandPaletteRequest(
            kind: .switcher,
            preferredWindow: preferredWindow,
            source: source
        )
    }

    func requestAgentInbox(preferredWindow: NSWindow? = nil, source: String = "api.agentInbox") {
        guard CmdrFeatureFlags.shared.isAgentInboxQuickViewEnabled else { return }
        postCommandPaletteRequest(
            kind: .agentInbox,
            preferredWindow: preferredWindow,
            source: source
        )
    }

    func requestCommandPaletteRenameTab(preferredWindow: NSWindow? = nil, source: String = "api.commandPaletteRenameTab") {
        postCommandPaletteRequest(
            kind: .renameTab,
            preferredWindow: preferredWindow,
            source: source
        )
    }

    /// Opens the palette rename editor for one explicit object. Context menus
    /// use this when the object has no inline rename, so every rename edits in
    /// the same place instead of an app-modal alert.
    func requestCommandPaletteRename(
        _ target: CommandPaletteRenameTarget,
        preferredWindow: NSWindow? = nil,
        source: String = "api.commandPaletteRename"
    ) {
        postCommandPaletteRequest(
            kind: .rename,
            preferredWindow: preferredWindow,
            source: source,
            userInfo: target.userInfo
        )
    }

    func requestCommandPaletteRenameWorkspace(
        preferredWindow: NSWindow? = nil,
        source: String = "api.commandPaletteRenameWorkspace"
    ) {
        postCommandPaletteRequest(
            kind: .renameWorkspace,
            preferredWindow: preferredWindow,
            source: source
        )
    }

    func requestCommandPaletteEditWorkspaceDescription(
        preferredWindow: NSWindow? = nil,
        source: String = "api.commandPaletteEditWorkspaceDescription"
    ) {
        postCommandPaletteRequest(
            kind: .editWorkspaceDescription,
            preferredWindow: preferredWindow,
            source: source
        )
    }

    private func clearCommandPalettePendingOpen(for window: NSWindow?) {
        guard let window,
              let windowId = mainWindowId(for: window) else { return }
        commandPaletteWindowStore.clearPendingOpen(windowId)
    }

    private func pruneExpiredCommandPalettePendingOpenStates(
        now: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {}

    private func isCommandPalettePendingOpen(for window: NSWindow) -> Bool {
        guard let windowId = mainWindowId(for: window) else { return false }
        pruneExpiredCommandPalettePendingOpenStates()
        return commandPaletteWindowStore.isPendingOpenRaw(windowId)
    }

    private func beginCommandPaletteEscapeSuppression(for window: NSWindow?) {
        guard let window,
              let windowId = mainWindowId(for: window) else { return }
        commandPaletteWindowStore.beginEscapeSuppression(windowId, now: ProcessInfo.processInfo.systemUptime)
    }

    private func endCommandPaletteEscapeSuppression(for window: NSWindow?) {
        guard let window,
              let windowId = mainWindowId(for: window) else { return }
        commandPaletteWindowStore.endEscapeSuppression(windowId)
    }

    private func shouldConsumeSuppressedEscape(event: NSEvent, window: NSWindow?) -> Bool {
        guard let window,
              let windowId = mainWindowId(for: window) else {
            return false
        }
        return commandPaletteWindowStore.shouldConsumeSuppressedEscape(
            windowId,
            now: ProcessInfo.processInfo.systemUptime
        )
    }

    private func recentCommandPaletteRequestAge(for window: NSWindow?) -> TimeInterval? {
        guard let window,
              let windowId = mainWindowId(for: window) else {
            return nil
        }
        return commandPaletteWindowStore.recentRequestAge(
            windowId,
            now: ProcessInfo.processInfo.systemUptime
        )
    }

    private func escapeSuppressionWindow(for event: NSEvent) -> NSWindow? {
        commandPaletteWindowForShortcutEvent(event) ?? event.window ?? shortcutRoutingActiveWindow
    }

    @discardableResult
    private func clearEscapeSuppressionForKeyUp(event: NSEvent, consumeIfSuppressed: Bool = false) -> Bool {
        guard event.type == .keyUp, event.keyCode == 53 else { return false }
        let suppressionWindow = escapeSuppressionWindow(for: event)
        let didConsume = consumeIfSuppressed && shouldConsumeSuppressedEscape(event: event, window: suppressionWindow)
        if let window = suppressionWindow {
            endCommandPaletteEscapeSuppression(for: window)
#if DEBUG
            cmdrDebugLog(
                "shortcut.escape suppressionClear target={\(debugWindowToken(window))} " +
                "keyUpConsumed=\(didConsume ? 1 : 0)"
            )
#endif
            return didConsume
        }
        commandPaletteWindowStore.clearAllEscapeSuppression()
#if DEBUG
        cmdrDebugLog("shortcut.escape suppressionClear target={nil} clearedAll=1 keyUpConsumed=\(didConsume ? 1 : 0)")
#endif
        return didConsume
    }

    func setCommandPaletteVisible(_ visible: Bool, for window: NSWindow) {
        guard let windowId = mainWindowId(for: window) else { return }
        _ = commandPaletteWindowStore.setVisible(visible, for: windowId)
    }

    func isCommandPaletteVisible(windowId: UUID) -> Bool {
        commandPaletteWindowStore.isVisible(windowId)
    }

    func setCommandPaletteSelectionIndex(_ index: Int, for window: NSWindow) {
        guard let windowId = mainWindowId(for: window) else { return }
        commandPaletteWindowStore.setSelectionIndex(index, for: windowId)
    }

    func commandPaletteSelectionIndex(windowId: UUID) -> Int {
        commandPaletteWindowStore.selectionIndex(windowId)
    }

    func setCommandPaletteSnapshot(_ snapshot: CommandPaletteDebugSnapshot, for window: NSWindow) {
        guard let windowId = mainWindowId(for: window) else { return }
        commandPaletteWindowStore.setSnapshot(snapshot, for: windowId)
    }

    func commandPaletteSnapshot(windowId: UUID) -> CommandPaletteDebugSnapshot {
        commandPaletteWindowStore.snapshot(windowId)
    }

    func isCommandPaletteVisible(for window: NSWindow) -> Bool {
        guard let windowId = mainWindowId(for: window) else { return false }
        return commandPaletteWindowStore.isVisible(windowId)
    }

    func isCommandPaletteEffectivelyVisible(for window: NSWindow) -> Bool {
        isCommandPaletteEffectivelyVisible(in: window)
    }

    func shouldBlockFirstResponderChangeWhileCommandPaletteVisible(
        window: NSWindow,
        responder: NSResponder?
    ) -> Bool {
        guard isCommandPaletteVisible(for: window) else { return false }
        guard let responder else { return false }
        guard !isCommandPaletteResponder(responder) else { return false }
        return isFocusStealingResponderWhileCommandPaletteVisible(responder)
    }

    private func isCommandPaletteResponder(_ responder: NSResponder) -> Bool {
        if let textView = responder as? NSTextView, textView.isFieldEditor {
            if let delegateView = textView.delegate as? NSView {
                return isInsideCommandPaletteOverlay(delegateView)
            }
            // SwiftUI can attach a non-view delegate to TextField editors.
            // When command palette is visible, its search/rename editor is the
            // only expected field editor inside the main window.
            return true
        }
        if let view = responder as? NSView {
            return isInsideCommandPaletteOverlay(view)
        }
        return false
    }

    private func isFocusStealingResponderWhileCommandPaletteVisible(_ responder: NSResponder) -> Bool {
        false
    }

    private func isInsideCommandPaletteOverlay(_ view: NSView) -> Bool {
        var current: NSView? = view
        while let candidate = current {
            if candidate.identifier == commandPaletteOverlayContainerIdentifier {
                return true
            }
            current = candidate.superview
        }
        return false
    }

    private func keyRoutingOwnerView(for responder: NSResponder?) -> NSView? {
        guard let responder else { return nil }
        if let editor = responder as? NSTextView,
           editor.isFieldEditor {
            return cmdrFieldEditorOwnerView(editor) ?? editor
        }
        return responder as? NSView
    }

    private func responderHasViableKeyRoutingOwner(
        _ responder: NSResponder,
        in window: NSWindow
    ) -> Bool {
        if let ghosttyView = responder.cmdrStrictOwningGhosttyView() {
            if ghosttyView.window !== window {
                return false
            }
            if ghosttyView.isHiddenOrHasHiddenAncestor {
                return false
            }
            return ghosttyView === window.contentView || ghosttyView.superview != nil
        }

        guard let ownerView = keyRoutingOwnerView(for: responder) else {
            return false
        }

        if ownerView.window !== window {
            return false
        }

        if ownerView.isHiddenOrHasHiddenAncestor {
            return false
        }

        if ownerView !== window.contentView, ownerView.superview == nil {
            return false
        }

        return true
    }

    private func responderNeedsFocusedTerminalKeyRepair(
        _ responder: NSResponder?,
        in window: NSWindow,
        hostedView: GhosttySurfaceScrollView
    ) -> Bool {
        guard let responder else { return true }
        if isRightSidebarFocusResponder(responder, in: window) {
            return false
        }
        // Focus Sidebar hands the workspace list the keyboard on purpose.
        if let table = responder as? SidebarWorkspaceTableViewImpl, table.window === window {
            return false
        }
        return focusedTerminalKeyRepairNeeded(
            responderIsWindow: responder is NSWindow,
            responderHasViableKeyRoutingOwner: responderHasViableKeyRoutingOwner(responder, in: window),
            responderMatchesPreferredKeyboardFocus: hostedView.responderMatchesPreferredKeyboardFocus(responder)
        )
    }

    @discardableResult
    func repairFocusedTerminalKeyboardRoutingIfNeeded(
        window: NSWindow,
        event: NSEvent,
        firstResponderOverride: NSResponder?
    ) -> Bool {
        guard event.type == .keyDown else { return false }
        let normalizedFlags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard isMainTerminalWindow(window) else { return false }
        guard window.attachedSheet == nil else { return false }
        guard !isCommandPaletteEffectivelyVisible(in: window) else { return false }
        let firstResponder = firstResponderOverride ?? window.firstResponder
        // If the active first responder is owned by a non-terminal interaction surface,
        // never re-route the keystroke to the terminal. Symmetric with
        // applyFirstResponderIfNeeded's foreign focus guard.
        if let firstResponder,
           shouldRespectForeignFirstResponder(firstResponder, in: window, isRightSidebarOwner: {
               isRightSidebarFocusResponder($0, in: window)
           }) {
            return false
        }
        guard let context = contextForMainWindow(window) ?? contextForMainTerminalWindow(window),
              let workspace = context.tabManager.selectedWorkspace,
              let inputTarget = workspace.focusedTerminalInputTarget() else { return false }
        let (panelId, terminalPanel) = inputTarget
        if normalizedFlags.contains(.command) {
            let responderHasViableOwner = firstResponder.map { responderHasViableKeyRoutingOwner($0, in: window) } ?? false
            let responderMatchesInputTarget = firstResponder.map {
                terminalPanel.hostedView.responderMatchesPreferredKeyboardFocus($0)
            } ?? false
            let commandEquivalentNeedsRepair = shouldRepairFocusedTerminalCommandEquivalentInputs(
                flags: normalizedFlags,
                responderIsWindow: firstResponder is NSWindow,
                responderHasViableKeyRoutingOwner: responderHasViableOwner,
                responderMatchesPreferredKeyboardFocus: responderMatchesInputTarget
            )
            guard commandEquivalentNeedsRepair else { return false }
        } else {
            guard responderNeedsFocusedTerminalKeyRepair(
                firstResponder,
                in: window,
                hostedView: terminalPanel.hostedView
            ) else { return false }
        }

#if DEBUG
        let before = firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
        let target = terminalPanel.hostedView.preferredPanelFocusIntentForActivation()
        let targetLabel: String = {
            switch target {
            case .surface:
                return "surface"
            case .findField:
                return "searchField"
            case .textBoxInput:
                return "textBoxInput"
            }
        }()
        let mode = normalizedFlags.contains(.command) ? "command" : "plain"
        cmdrDebugLog(
            "focus.keyRepair attempt window=\(ObjectIdentifier(window)) " +
            "workspace=\(String(workspace.id.uuidString.prefix(5))) " +
            "panel=\(String(panelId.uuidString.prefix(5))) " +
            "mode=\(mode) " +
            "target=\(targetLabel) " +
            "fr=\(before) keyCode=\(event.keyCode) mods=\(event.modifierFlags.rawValue)"
        )
        debugFocusedTerminalKeyRepairObserverForTesting?(window, event, firstResponder)
#endif

        terminalPanel.hostedView.ensureFocus(for: workspace.id, surfaceId: panelId)

        // The selected Cloud pane owns input before SwiftUI mounts its portal.
        // AppKit cannot make that view first responder yet; dispatch to the
        // same view's normal key path (including its bounded cold-runtime
        // queue) instead of losing the key at the window responder. Keep
        // command equivalents and other text-entry owners on their usual path.
        if !normalizedFlags.contains(.command),
           terminalPanel.surface.ioMode == .manualMirror,
           terminalPanel.hostedView.surfaceView.window !== window,
           case .surface = terminalPanel.hostedView.preferredPanelFocusIntentForActivation() {
            captureCloudMountKeyRelease(window: window, event: event, view: terminalPanel.hostedView.surfaceView)
            terminalPanel.hostedView.surfaceView.keyDown(with: event)
            return true
        }

#if DEBUG
        let after = window.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
        cmdrDebugLog(
            "focus.keyRepair result window=\(ObjectIdentifier(window)) " +
            "panel=\(String(panelId.uuidString.prefix(5))) " +
            "isSurfaceResponder=\(terminalPanel.hostedView.isSurfaceViewFirstResponder() ? 1 : 0) " +
            "fr=\(after)"
        )
#endif
        return false
    }

    func locateSurface(surfaceId: UUID) -> (windowId: UUID, workspaceId: UUID, tabManager: TabManager)? {
        for ctx in mainWindowContexts.values {
            for ws in ctx.tabManager.tabs {
                if ws.surfaceOwnershipTarget(for: surfaceId) != nil {
                    return (ctx.windowId, ws.id, ctx.tabManager)
                }
            }
        }
        for route in recoverableMainWindowRoutes() {
            guard let manager = route.tabManager else { continue }
            for ws in manager.tabs {
                if ws.surfaceOwnershipTarget(for: surfaceId) != nil {
                    return (route.windowId, ws.id, manager)
                }
            }
        }
        return nil
    }

    /// Resolve the workspace that currently owns a panel/surface ID.
    /// Prefer the provided workspace when available, then fall back to global lookup.
    func workspaceContainingPanel(
        panelId: UUID,
        preferredWorkspaceId: UUID? = nil
    ) -> (workspace: Workspace, tabManager: TabManager)? {
        if let preferredWorkspaceId,
           let manager = tabManagerFor(tabId: preferredWorkspaceId),
           let workspace = manager.workspacesById[preferredWorkspaceId],
           workspace.surfaceOwnershipTarget(for: panelId) != nil {
            return (workspace, manager)
        }

        if let located = locateSurface(surfaceId: panelId),
           let workspace = located.tabManager.workspacesById[located.workspaceId],
           workspace.surfaceOwnershipTarget(for: panelId) != nil {
            return (workspace, located.tabManager)
        }

        if let preferredWorkspaceId,
           let manager = tabManagerFor(tabId: preferredWorkspaceId) ?? tabManager,
           let workspace = manager.workspacesById[preferredWorkspaceId],
           workspace.surfaceOwnershipTarget(for: panelId) != nil {
            return (workspace, manager)
        }

        if let manager = tabManager,
           let workspace = manager.tabs.first(where: {
               $0.surfaceOwnershipTarget(for: panelId) != nil
           }) {
            return (workspace, manager)
        }

        return nil
    }

    func locateGhosttySurface(_ surface: ghostty_surface_t?) -> (windowId: UUID, workspaceId: UUID, panelId: UUID, tabManager: TabManager)? {
        guard let surface else { return nil }
        for ctx in mainWindowContexts.values {
            for ws in ctx.tabManager.tabs {
                for (panelId, panel) in ws.panels {
                    guard let terminal = panel as? TerminalPanel else { continue }
                    if terminal.surface.surface == surface {
                        return (ctx.windowId, ws.id, panelId, ctx.tabManager)
                    }
                }
            }
        }
        for route in recoverableMainWindowRoutes() {
            guard let manager = route.tabManager else { continue }
            for ws in manager.tabs {
                for (panelId, panel) in ws.panels {
                    guard let terminal = panel as? TerminalPanel else { continue }
                    if terminal.surface.surface == surface {
                        return (route.windowId, ws.id, panelId, manager)
                    }
                }
            }
        }
        return nil
    }

    func focusMainWindow(windowId: UUID) -> Bool {
        guard let window = mainWindowRouteSnapshot(windowId: windowId)?.window else { return false }
        let didFocus = mainWindowVisibilityController.focus(window, reason: .focusMainWindow)
        if didFocus {
            publishCmdrWindowLifecycle(name: "window.focused", windowId: windowId, origin: "focus_request")
        }
        return didFocus
    }

    /// Resizes a main window, keeping its top-left corner fixed: a height change grows or
    /// shrinks downward, a width change rightward. The dimensions set and returned are
    /// the window FRAME size (title bar and chrome included), not the content
    /// rect. Passing nil for both dimensions reads the frame without changing it.
    ///
    /// A height change is the input to the terminal's no-reflow resize path, and
    /// nothing else in the debug surface can produce one: splits change the
    /// layout inside a fixed window, and driving the real window from a script
    /// needs Accessibility permission the automation host does not have. Tests
    /// for resize behavior have to be able to say "make this window shorter".
    func resizeMainWindow(windowId: UUID, width: CGFloat?, height: CGFloat?) -> CGSize? {
        guard let window = windowForMainWindowId(windowId) else { return nil }
        // Both dimensions nil is a read. setFrame is still a mutation even when the frame is
        // unchanged -- it posts the frame-change notifications observers act on -- so the
        // read path must not call it.
        guard width != nil || height != nil else { return window.frame.size }
        var frame = window.frame
        let top = frame.maxY
        // AppKit does not apply minSize to setFrame, only to interactive resizing, so a
        // caller asking for 1x1 would otherwise get it. Clamp to the same floor a person
        // dragging the frame would hit.
        if let width { frame.size.width = max(width, window.minSize.width) }
        if let height { frame.size.height = max(height, window.minSize.height) }
        frame.origin.y = top - frame.size.height
        window.setFrame(frame, display: true)
        return window.frame.size
    }

    func closeMainWindow(windowId: UUID, recordHistory: Bool = true) -> Bool {
        let didClose: Bool
        if let window = mainWindowForClose(windowId: windowId) {
            if !recordHistory {
                closedWindowHistorySuppressedWindowIds.insert(windowId)
            }
            didClose = closeMainWindowWithoutInteractiveVeto(window)
        } else {
            // A recoverable SwiftUI route may intentionally be windowless while
            // its manager remains the authoritative owner. The shared commit
            // transaction already supports `window == nil`; use it rather than
            // stranding a last workspace behind an NSWindow requirement.
            guard let route = recoverableMainWindowRoute(windowId: windowId),
                  route.window == nil,
                  let manager = route.tabManager,
                  // A stable AppKit identifier is only a lookup hint. When a
                  // windowless owner collides with an unrelated live window
                  // carrying the same identifier, closing by UUID must fail
                  // closed rather than finalizing the owner's manager.
                  !NSApp.windows.contains(where: {
                      mainWindowId(from: $0) == windowId
                  }) else {
                return false
            }
            if !recordHistory {
                closedWindowHistorySuppressedWindowIds.insert(windowId)
            }
            didClose = commitMainWindowClose(
                windowId: windowId,
                tabManager: manager,
                context: nil,
                window: nil
            )
        }
        if !didClose, !recordHistory {
            closedWindowHistorySuppressedWindowIds.remove(windowId)
        }
        return didClose
    }

    func discardMainWindowWithoutClosedHistory(windowId: UUID) {
        guard let window = mainWindowForClose(windowId: windowId) else { return }
        closedWindowHistorySuppressedWindowIds.insert(windowId)
        if !closeMainWindowWithoutInteractiveVeto(window) {
            closedWindowHistorySuppressedWindowIds.remove(windowId)
        }
    }

    private func confirmCloseMainWindow(
        _ window: NSWindow,
        warningDefaults: UserDefaults,
        dontAskAgain: CloseWarningKinds
    ) -> Bool {
#if DEBUG
        if let debugCloseMainWindowConfirmationHandler {
            let accepted = debugCloseMainWindowConfirmationHandler(window)
            if debugCloseMainWindowDontAskAgainHandler?(dontAskAgain) == true {
                CloseTabWarningStore(defaults: warningDefaults).disableWarnings(dontAskAgain)
            }
            return accepted
        }
#endif

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "dialog.closeWindow.title", defaultValue: "Close window?")
        alert.informativeText = String(
            localized: "dialog.closeWindow.message",
            defaultValue: "This will close the current window and all of its workspaces."
        )
        alert.addButton(withTitle: String(localized: "common.close", defaultValue: "Close"))
        alert.addButton(withTitle: String(localized: "common.cancel", defaultValue: "Cancel"))

        let alertWindow = alert.window
        if let closeButton = alert.buttons.first {
            alertWindow.defaultButtonCell = closeButton.cell as? NSButtonCell
            alertWindow.initialFirstResponder = closeButton
            DispatchQueue.main.async {
                _ = alertWindow.makeFirstResponder(closeButton)
            }
        }

        CloseDontAskAgainCheckbox.add(to: alert, offering: dontAskAgain)
        let accepted = alert.runModal() == .alertFirstButtonReturn
        CloseDontAskAgainCheckbox.apply(from: alert, offering: dontAskAgain, defaults: warningDefaults)
        return accepted
    }

    @discardableResult
    func closeWindowWithConfirmation(_ window: NSWindow) -> Bool {
        guard isMainTerminalWindow(window) else {
            window.performClose(nil)
            return true
        }
        // Ask only when something would be lost, counting the window Dock that
        // closes with the window. A close that skips the dialog is not
        // preconfirmed, so the last-window quit policy still applies. Without a
        // context there is no way to tell, so only the setting decides.
        let shouldConfirm: Bool
        var dontAskAgain: CloseWarningKinds = .window
        let warningDefaults: UserDefaults
        if let context = mainWindowContext(forExactWindowIdentity: window) {
            warningDefaults = context.tabManager.closeTabWarningDefaults
            let windowDockNeedsConfirmation = false
            shouldConfirm = context.tabManager.shouldConfirmWindowClose(
                windowDockNeedsConfirmation: windowDockNeedsConfirmation
            )
            if windowDockNeedsConfirmation
                || context.tabManager.tabs.contains(where: {
                    context.tabManager.workspaceNeedsConfirmClose($0)
                }) {
                dontAskAgain.insert(.safety)
            }
        } else {
            warningDefaults = .standard
            shouldConfirm = CloseTabWarningStore(defaults: warningDefaults).warnsBeforeClosingWindow
        }
        guard shouldConfirm else {
            window.performClose(nil)
            return true
        }
        guard confirmCloseMainWindow(
            window,
            warningDefaults: warningDefaults,
            dontAskAgain: dontAskAgain
        ) else { return true }
        performPreconfirmedMainWindowClose(window)
        return true
    }

    /// Closes a main window whose close the user already confirmed. The
    /// window-should-close path still applies its last-window policy, but it
    /// does not ask the user a second time.
    func performPreconfirmedMainWindowClose(_ window: NSWindow) {
        withPreconfirmedMainWindowClose(window) {
            window.performClose(nil)
        }
    }

    private func withPreconfirmedMainWindowClose(_ window: NSWindow?, _ body: () -> Void) {
        guard let window else {
            body()
            return
        }
        let key = ObjectIdentifier(window)
        let inserted = preconfirmedMainWindowCloses.insert(key).inserted
        defer {
            if inserted { preconfirmedMainWindowCloses.remove(key) }
        }
        body()
    }

    private func isMainWindowClosePreconfirmed(_ window: NSWindow) -> Bool {
        preconfirmedMainWindowCloses.contains(ObjectIdentifier(window))
    }

    private func orderedMainWindowSummaries(referenceWindowId: UUID?) -> [MainWindowSummary] {
        let summaries = listMainWindowSummaries()
        return summaries.sorted { lhs, rhs in
            let lhsIsReference = lhs.windowId == referenceWindowId
            let rhsIsReference = rhs.windowId == referenceWindowId
            if lhsIsReference != rhsIsReference { return lhsIsReference }
            if lhs.isKeyWindow != rhs.isKeyWindow { return lhs.isKeyWindow }
            if lhs.isVisible != rhs.isVisible { return lhs.isVisible }
            return lhs.windowId.uuidString < rhs.windowId.uuidString
        }
    }

    private func windowLabelsById(orderedSummaries: [MainWindowSummary], referenceWindowId: UUID?) -> [UUID: String] {
        var labels: [UUID: String] = [:]
        for (index, summary) in orderedSummaries.enumerated() {
            if summary.windowId == referenceWindowId {
                labels[summary.windowId] = String(localized: "menu.currentWindow", defaultValue: "Current Window")
            } else {
                let number = index + 1
                labels[summary.windowId] = String(localized: "menu.windowNumber", defaultValue: "Window \(number)")
            }
        }
        return labels
    }

    private func workspaceDisplayName(_ workspace: Workspace) -> String {
        let trimmed = workspace.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "workspace.displayName.fallback", defaultValue: "Workspace") : trimmed
    }

    func rollbackDetachedSurface(
        _ detached: Workspace.DetachedSurfaceTransfer,
        to workspace: Workspace,
        sourcePane: PaneID?,
        sourceIndex: Int?,
        focus: Bool
    ) {
        let rollbackPane = sourcePane.flatMap { pane in
            workspace.bonsplitController.allPaneIds.first(where: { $0 == pane })
        } ?? workspace.bonsplitController.focusedPaneId
            ?? workspace.bonsplitController.allPaneIds.first
        guard let rollbackPane else { return }
        _ = workspace.attachDetachedSurface(
            detached,
            inPane: rollbackPane,
            atIndex: sourceIndex,
            focus: focus
        )
    }

    func cleanupEmptySourceWorkspaceAfterSurfaceMove(
        sourceWorkspace: Workspace,
        sourceManager: TabManager,
        sourceWindowId: UUID
    ) {
        guard sourceWorkspace.panels.isEmpty else { return }
        guard sourceManager.tabs.contains(where: { $0.id == sourceWorkspace.id }) else { return }

        if sourceManager.tabs.count > 1 {
            sourceManager.closeWorkspace(sourceWorkspace, recordHistory: false)
        } else {
            _ = closeMainWindow(windowId: sourceWindowId, recordHistory: false)
        }
    }

    func reassertCrossWindowSurfaceMoveFocusIfNeeded(
        destinationWindowId: UUID,
        sourceWindowId: UUID,
        destinationWorkspaceId: UUID,
        destinationPanelId: UUID,
        destinationManager: TabManager
    ) {
        let reassert: () -> Void = { [weak self, weak destinationManager] in
            guard let self, let destinationManager else { return }
            guard let workspace = destinationManager.tabs.first(where: { $0.id == destinationWorkspaceId }),
                  workspace.panels[destinationPanelId] != nil else {
                return
            }
            guard let destinationWindow = self.mainWindow(for: destinationWindowId) else { return }
            guard let keyWindow = NSApp.keyWindow,
                  let keyWindowId = self.mainWindowId(for: keyWindow),
                  keyWindowId == sourceWindowId,
                  keyWindow !== destinationWindow else {
                return
            }

            self.bringToFront(destinationWindow)
            destinationManager.focusTab(
                destinationWorkspaceId,
                surfaceId: destinationPanelId,
                suppressFlash: true
            )
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: reassert)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: reassert)
    }

    func resolvedWindow(for context: MainWindowContext) -> NSWindow? {
        if let window = context.window {
            return window
        }
        guard let window = windowForMainWindowId(context.windowId) else {
            return nil
        }
        guard reindexMainWindowContextIfNeeded(context, for: window) else {
            return nil
        }
        return window
    }

    func mainWindowId(from window: NSWindow) -> UUID? {
        guard let raw = window.identifier?.rawValue else { return nil }
        let prefix = "cmdr.main."
        guard raw.hasPrefix(prefix) else { return nil }
        let suffix = String(raw.dropFirst(prefix.count))
        return UUID(uuidString: suffix)
    }

    @discardableResult
    private func reindexMainWindowContextIfNeeded(
        _ context: MainWindowContext,
        for window: NSWindow
    ) -> Bool {
        let desiredKey = ObjectIdentifier(window)
        if mainWindowLifecycleCoordinator.registeredContext(for: desiredKey) === context {
            context.window = window
            return true
        }

        if let conflicting = mainWindowLifecycleCoordinator.registeredContext(for: desiredKey),
           conflicting !== context {
            context.window = window
            return false
        }

        guard mainWindowLifecycleCoordinator.reindex(context, lookupKey: desiredKey) else {
            return false
        }
        context.window = window
        notifyMainWindowContextsDidChange()
        return true
    }

    private func repairMismatchedMainWindowContextIndex() {
        var seenContexts = Set<ObjectIdentifier>()
        let contexts = mainWindowContexts.values.filter { context in
            seenContexts.insert(ObjectIdentifier(context)).inserted
        }
        var repaired: [ObjectIdentifier: MainWindowContext] = [:]
        var indexedContextIds = Set<ObjectIdentifier>()

        // Exact live window identities get their canonical keys first.
        for context in contexts {
            guard let window = context.window else { continue }
            let key = ObjectIdentifier(window)
            guard repaired[key] == nil else { continue }
            repaired[key] = context
            indexedContextIds.insert(ObjectIdentifier(context))
        }

        // A windowless context still owns its manager and window ID. Keep it
        // indexed under its own live identity so an old NSWindow address can
        // never become authority if AppKit later reuses that address.
        for context in contexts
        where !indexedContextIds.contains(ObjectIdentifier(context)) {
            repaired[ObjectIdentifier(context)] = context
        }

        mainWindowLifecycleCoordinator.replaceRegisteredContextLookups(repaired)
        notifyMainWindowContextsDidChange()
    }

    private func mainWindowContext(forExactWindowIdentity window: NSWindow) -> MainWindowContext? {
        let key = ObjectIdentifier(window)
        if let indexedContext = mainWindowContexts[key] {
            if indexedContext.window === window {
                return indexedContext
            }
            repairMismatchedMainWindowContextIndex()
        }

        guard let exactContext = mainWindowContexts.values.first(where: { $0.window === window }),
              reindexMainWindowContextIfNeeded(exactContext, for: window) else {
            return nil
        }
        return exactContext
    }

    func contextForMainTerminalWindow(_ window: NSWindow, reindex: Bool = true) -> MainWindowContext? {
        guard isMainTerminalWindow(window) else { return nil }

        if let context = mainWindowContext(forExactWindowIdentity: window) {
            return context
        }

        if let windowId = mainWindowId(from: window),
           let context = mainWindowContexts.values.first(where: { $0.windowId == windowId }) {
            if reindex {
                guard reindexMainWindowContextIfNeeded(context, for: window) else {
                    return nil
                }
            } else {
                guard context.window === window else { return nil }
            }
            return context
        }

        let windowNumber = window.windowNumber
        if windowNumber >= 0,
           let context = mainWindowContexts.values.first(where: { candidate in
               let candidateWindow = candidate.window ?? windowForMainWindowId(candidate.windowId)
               return candidateWindow?.windowNumber == windowNumber
           }) {
            if reindex {
                guard reindexMainWindowContextIfNeeded(context, for: window) else {
                    return nil
                }
            } else {
                guard context.window === window else { return nil }
            }
            return context
        }

        return nil
    }
    private func unregisterMainWindowContext(for window: NSWindow) -> MainWindowContext? {
        guard let removed = contextForMainTerminalWindow(window, reindex: false) else { return nil }
        guard transitionMainWindowContextToClosing(removed, window: window) else { return nil }
        saveWorkspaceActionTasks.removeValue(forKey: removed.windowId)?.cancel()
        // A closing window cannot leave a switch transaction holding renderer
        // protection or frame-notification demand after its context is retired.
        removed.tabManager.workspaceSwitchCoordinator.cancel()
        notifyMainWindowContextsDidChange()
        return removed
    }

    // Internal (not private): see notifyMainWindowContextsDidChange.
    func discardOrphanedMainWindowContext(_ context: MainWindowContext, allowWindowlessFallback: Bool = false) {
        context.tabManager.workspaceSwitchCoordinator.cancel()
        guard transitionMainWindowContextToOrphaned(context) else { return }
        notifyMainWindowContextsDidChange()

        if tabManager === context.tabManager {
            activateMainWindowContext(Array(mainWindowContexts.values).first { resolvedWindow(for: $0) != nil } ?? (allowWindowlessFallback ? mainWindowContexts.values.first : nil))
        }
    }

    private func pruneWindowlessMainWindowContexts() {
        for context in Array(mainWindowContexts.values) where resolvedWindow(for: context) == nil {
            discardOrphanedMainWindowContext(context)
        }
    }

    @discardableResult
    private func pruneWindowlessActiveMainWindowContext() -> Bool {
        guard let activeManager = tabManager,
              let activeContext = mainWindowContext(for: activeManager),
              resolvedWindow(for: activeContext) == nil else { return false }
        discardOrphanedMainWindowContext(activeContext)
        return true
    }

    private func mainWindowId(for window: NSWindow) -> UUID? {
        if let context = mainWindowContexts[ObjectIdentifier(window)] {
            return context.windowId
        }
        guard let rawIdentifier = window.identifier?.rawValue,
              rawIdentifier.hasPrefix("cmdr.main.") else { return nil }
        let idPart = String(rawIdentifier.dropFirst("cmdr.main.".count))
        return UUID(uuidString: idPart)
    }

    private func commandPaletteOverlayContainer(in window: NSWindow) -> NSView? {
        guard let searchRoot = window.contentView?.superview ?? window.contentView else { return nil }
        var stack: [NSView] = [searchRoot]
        while let candidate = stack.popLast() {
            if candidate.identifier == commandPaletteOverlayContainerIdentifier {
                return candidate
            }
            stack.append(contentsOf: candidate.subviews)
        }
        return nil
    }

    private func isCommandPaletteOverlayPresented(in window: NSWindow) -> Bool {
        guard let container = commandPaletteOverlayContainer(in: window) else { return false }
        return !container.isHidden && container.alphaValue > 0.001
    }

    private func isCommandPaletteResponderActive(in window: NSWindow) -> Bool {
        guard let responder = window.firstResponder else { return false }
        if let textView = responder as? NSTextView,
           textView.isFieldEditor,
           !(textView.delegate is NSView) {
            // Field-editor delegates can be non-view responders. Confirm the overlay is
            // mounted and visible to avoid treating unrelated editors as palette input.
            return isCommandPaletteOverlayPresented(in: window)
        }
        return isCommandPaletteResponder(responder)
    }

    private func isCommandPaletteMultilineTextResponderActive(in window: NSWindow) -> Bool {
        guard let textView = window.firstResponder as? NSTextView,
              !textView.isFieldEditor else {
            return false
        }
        return isCommandPaletteResponder(textView)
    }

    private func commandPaletteMarkedTextInput(in window: NSWindow) -> NSTextView? {
        if let textView = window.firstResponder as? NSTextView,
           isCommandPaletteResponder(textView),
           textView.hasMarkedText() {
            return textView
        }

        if let textField = window.firstResponder as? NSTextField,
           let editor = textField.currentEditor() as? NSTextView,
           isCommandPaletteResponder(editor),
           editor.hasMarkedText() {
            return editor
        }

        return nil
    }

    private func isCommandPaletteEffectivelyVisible(in window: NSWindow) -> Bool {
        isCommandPaletteVisible(for: window)
            || isCommandPalettePendingOpen(for: window)
            || isCommandPaletteOverlayPresented(in: window)
            || isCommandPaletteResponderActive(in: window)
    }

    private func activeCommandPaletteWindow() -> NSWindow? {
        pruneExpiredCommandPalettePendingOpenStates()
        if let keyWindow = shortcutRoutingKeyWindow,
           isMainTerminalWindow(keyWindow),
           isCommandPaletteEffectivelyVisible(in: keyWindow) {
            return keyWindow
        }
        if let mainWindow = NSApp.mainWindow,
           isMainTerminalWindow(mainWindow),
           isCommandPaletteEffectivelyVisible(in: mainWindow) {
            return mainWindow
        }
        if let orderedWindow = NSApp.orderedWindows.first(where: { window in
            isMainTerminalWindow(window) && isCommandPaletteEffectivelyVisible(in: window)
        }) {
            return orderedWindow
        }
        if let visibleWindowId = commandPaletteWindowStore.firstVisibleWindowId() {
            return windowForMainWindowId(visibleWindowId)
        }
        if let pendingWindowId = commandPaletteWindowStore.firstPendingOpenWindowId() {
            return windowForMainWindowId(pendingWindowId)
        }
        return nil
    }

    func commandPaletteWindowForShortcutEvent(_ event: NSEvent) -> NSWindow? {
        if let scopedWindow = mainWindowForShortcutEvent(event) {
            return scopedWindow
        }
        return activeCommandPaletteWindow()
    }

    /// Opens the diff viewer for the focused workspace of `tabManager` by spawning the
    /// bundled `cmdr diff` CLI. This is the single shared diff-open path: both the
    /// command-palette entries and the Open Diff Viewer keyboard shortcut funnel through
    /// here so neither duplicates diff-open logic. Returns `false` (caller beeps) when
    /// there is no focused workspace or the bundled CLI is missing.
    @discardableResult
    func openDiffViewerForFocusedWorkspace(for tabManager: TabManager?) -> Bool {
        openDiffViewerForFocusedWorkspace(for: tabManager, preferAgentContext: true)
    }

    @discardableResult
    func openDirectoryDiffViewerForFocusedWorkspace(for tabManager: TabManager?) -> Bool {
        openDiffViewerForFocusedWorkspace(for: tabManager, preferAgentContext: false)
    }

    @discardableResult
    private func openDiffViewerForFocusedWorkspace(
        for tabManager: TabManager?,
        preferAgentContext: Bool
    ) -> Bool {
#if DEBUG
        if let debugOpenDiffViewerHandler {
            debugOpenDiffViewerHandler()
            return true
        }
#endif
        guard let workspace = tabManager?.selectedWorkspace,
              let cliURL = Bundle.main.resourceURL?.appendingPathComponent("bin/cmdr"),
              FileManager.default.isExecutableFile(atPath: cliURL.path) else {
            return false
        }
        let socketPath = TerminalController.shared.activeSocketPath(
            preferredPath: SocketControlSettings.socketPath()
        )
        let fallbackCwd = workspace.resolvedWorkingDirectory()
            ?? FileManager.default.homeDirectoryForCurrentUser.path
        return launchDiffViewerProcess(
            cliURL: cliURL,
            socketPath: socketPath,
            cwd: fallbackCwd,
            workspaceId: workspace.id,
            surfaceId: workspace.focusedPanelId,
            useLastTurnSource: false,
            sessionId: nil
        )
    }

    @discardableResult
    func launchDiffViewerProcess(
        cliURL: URL,
        socketPath: String,
        cwd: String,
        workspaceId: UUID,
        surfaceId: UUID?,
        useLastTurnSource: Bool,
        sessionId: String?,
        focus: Bool = true
    ) -> Bool {
        let process = Process()
        process.executableURL = cliURL
        var arguments = [
            "--socket", socketPath,
            "diff",
            useLastTurnSource ? "--last-turn" : "--unstaged",
            "--cwd", cwd,
            "--workspace", workspaceId.uuidString,
            "--focus", focus ? "true" : "false",
        ]
        if let surfaceId {
            arguments.append(contentsOf: ["--surface", surfaceId.uuidString])
        }
        if useLastTurnSource, let sessionId {
            arguments.append(contentsOf: ["--session", sessionId])
        }
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["CMDR_SOCKET_PATH"] = socketPath
        environment["CMDR_BUNDLED_CLI_PATH"] = cliURL.path
        environment["CMDR_WORKSPACE_ID"] = workspaceId.uuidString
        if let surfaceId {
            environment["CMDR_SURFACE_ID"] = surfaceId.uuidString
        }
        environment.removeValue(forKey: "CMDR_SOCKET")
        process.environment = environment
        process.standardInput = FileHandle.nullDevice

        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { terminatedProcess in
            let processIdentifier = terminatedProcess.processIdentifier
            let terminationStatus = terminatedProcess.terminationStatus
            Task { @MainActor in
                AppDelegate.shared?.diffViewerProcesses.removeValue(forKey: processIdentifier)
                guard terminationStatus != 0 else { return }
#if DEBUG
                // Log only non-sensitive metadata: the child's stdout/stderr can echo
                // repo paths and file contents, so report a byte count, not the text.
                cmdrDebugLog("openDiffViewer exited status=\(terminationStatus)")
#endif
                NSSound.beep()
            }
        }

        do {
            try process.run()
            let processIdentifier = process.processIdentifier
            diffViewerProcesses[processIdentifier] = process
            if !process.isRunning {
                diffViewerProcesses.removeValue(forKey: processIdentifier)
            }
#if DEBUG
            cmdrDebugLog("openDiffViewer pid=\(process.processIdentifier)")
#endif
            return true
        } catch {
#if DEBUG
            cmdrDebugLog("openDiffViewer failed errorType=\(type(of: error))")
#endif
            return false
        }
    }

    func allMainWindowTabManagersForDebug() -> [TabManager] {
        Array(mainWindowContexts.values).compactMap { context in
            resolvedWindow(for: context) == nil ? nil : context.tabManager
        }
    }
#if DEBUG
    private func debugManagerToken(_ manager: TabManager?) -> String {
        guard let manager else { return "nil" }
        return String(describing: Unmanaged.passUnretained(manager).toOpaque())
    }

    private func debugWindowToken(_ window: NSWindow?) -> String {
        guard let window else { return "nil" }
        let id = mainWindowId(for: window).map { String($0.uuidString.prefix(8)) } ?? "none"
        let ident = window.identifier?.rawValue ?? "nil"
        let shortIdent: String
        if ident.count > 120 {
            shortIdent = String(ident.prefix(120)) + "..."
        } else {
            shortIdent = ident
        }
        return "num=\(window.windowNumber) id=\(id) ident=\(shortIdent) key=\(window.isKeyWindow ? 1 : 0) main=\(window.isMainWindow ? 1 : 0)"
    }

    private func debugContextToken(_ context: MainWindowContext?) -> String {
        guard let context else { return "nil" }
        let selected = context.tabManager.selectedTabId.map { String($0.uuidString.prefix(5)) } ?? "nil"
        let hasWindow = (context.window != nil || windowForMainWindowId(context.windowId) != nil) ? 1 : 0
        return "id=\(String(context.windowId.uuidString.prefix(8))) mgr=\(debugManagerToken(context.tabManager)) tabs=\(context.tabManager.tabs.count) selected=\(selected) hasWindow=\(hasWindow)"
    }

    private func debugShortcutRouteSnapshot(event: NSEvent? = nil) -> String {
        let activeManager = tabManager
        let activeWindowId = activeManager.flatMap { windowId(for: $0) }.map { String($0.uuidString.prefix(8)) } ?? "nil"
        let selectedWorkspace = activeManager?.selectedTabId.map { String($0.uuidString.prefix(5)) } ?? "nil"

        let contexts = mainWindowContexts.values
            .map { context in
                let marker = (activeManager != nil && context.tabManager === activeManager) ? "*" : "-"
                let window = context.window ?? windowForMainWindowId(context.windowId)
                let selected = context.tabManager.selectedTabId.map { String($0.uuidString.prefix(5)) } ?? "nil"
                return "\(marker)\(String(context.windowId.uuidString.prefix(8))){mgr=\(debugManagerToken(context.tabManager)),win=\(window?.windowNumber ?? -1),key=\((window?.isKeyWindow ?? false) ? 1 : 0),main=\((window?.isMainWindow ?? false) ? 1 : 0),tabs=\(context.tabManager.tabs.count),selected=\(selected)}"
            }
            .sorted()
            .joined(separator: ",")

        let eventWindowNumber = event.map { String($0.windowNumber) } ?? "nil"
        let eventWindow = event?.window
        return "eventWinNum=\(eventWindowNumber) eventWin={\(debugWindowToken(eventWindow))} keyWin={\(debugWindowToken(shortcutRoutingKeyWindow))} mainWin={\(debugWindowToken(NSApp.mainWindow))} activeMgr=\(debugManagerToken(activeManager)) activeWinId=\(activeWindowId) activeSelected=\(selectedWorkspace) contexts=[\(contexts)]"
    }
#endif

    private func mainWindowForShortcutEvent(_ event: NSEvent) -> NSWindow? {
        if let context = mainWindowContext(forShortcutEvent: event, debugSource: "shortcut.window"),
           let window = resolvedWindow(for: context) {
            return window
        }
        if let window = resolvedShortcutEventWindow(event),
           isMainTerminalWindow(window) {
            return window
        }
        if let keyWindow = shortcutRoutingKeyWindow, isMainTerminalWindow(keyWindow) {
            return keyWindow
        }
        if let mainWindow = NSApp.mainWindow, isMainTerminalWindow(mainWindow) {
            return mainWindow
        }
        return nil
    }

    private func resolvedShortcutEventWindow(_ event: NSEvent) -> NSWindow? {
        if let window = event.window {
            return window
        }
        let eventWindowNumber = event.windowNumber
        guard eventWindowNumber > 0 else { return nil }
#if DEBUG
        if let window = debugShortcutRoutingFocusedWindowOverrideForTesting.window,
           window.windowNumber == eventWindowNumber {
            return window
        }
#endif
        return NSApp.window(withWindowNumber: eventWindowNumber)
    }

    private func mainWindowForFocusedCloseShortcut(event: NSEvent) -> NSWindow? {
        // Close shortcuts are focused-window commands. Some AppKit key-equivalent
        // paths can preserve stale event window metadata after a new window becomes
        // key, so prefer the actual focused window before falling back to event data.
        if let keyWindow = shortcutRoutingKeyWindow, isMainTerminalWindow(keyWindow) {
            return keyWindow
        }
        if let mainWindow = NSApp.mainWindow, isMainTerminalWindow(mainWindow) {
            return mainWindow
        }
        return mainWindowForShortcutEvent(event)
    }

    private func tabManagerForFocusedCloseShortcut(event: NSEvent) -> TabManager? {
        if let targetWindow = mainWindowForFocusedCloseShortcut(event: event) {
            return synchronizeActiveMainWindowContext(preferredWindow: targetWindow)
        }
        return preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
    }

    private func auxiliaryWindowForFocusedCloseShortcut(event: NSEvent) -> NSWindow? {
        [
            shortcutRoutingKeyWindow,
            NSApp.mainWindow,
            resolvedShortcutEventWindow(event),
        ]
        .compactMap { $0 }
        .first { cmdrWindowShouldOwnCloseShortcut($0) }
    }

    /// Re-sync app-level active window pointers from the currently focused main terminal window.
    /// This keeps menu/shortcut actions window-scoped even if the cached `tabManager` drifts.
    @discardableResult
    func synchronizeActiveMainWindowContext(preferredWindow: NSWindow? = nil) -> TabManager? {
        let (context, source): (MainWindowContext?, String) = {
            if let preferredWindow,
               let context = contextForMainWindow(preferredWindow) {
                return (context, "preferredWindow")
            }
            if let context = contextForMainWindow(shortcutRoutingKeyWindow) {
                return (context, "keyWindow")
            }
            if let context = contextForMainWindow(NSApp.mainWindow) {
                return (context, "mainWindow")
            }
            if let activeManager = tabManager,
               let activeContext = mainWindowContexts.values.first(where: { $0.tabManager === activeManager }) {
                return (activeContext, "activeManager")
            }
            return (mainWindowContexts.values.first, "firstContextFallback")
        }()

#if DEBUG
        let beforeManagerToken = debugManagerToken(tabManager)
        cmdrDebugLog(
            "shortcut.sync.pre source=\(source) preferred={\(debugWindowToken(preferredWindow))} chosen={\(debugContextToken(context))} \(debugShortcutRouteSnapshot())"
        )
#endif
        guard let context else { return tabManager }
        let alreadyActive =
            tabManager === context.tabManager
            && sidebarState === context.sidebarState
            && sidebarSelectionState === context.sidebarSelectionState
        if alreadyActive {
#if DEBUG
            cmdrDebugLog(
                "shortcut.sync.post source=\(source) beforeMgr=\(beforeManagerToken) afterMgr=\(debugManagerToken(tabManager)) chosen={\(debugContextToken(context))} nochange=1 \(debugShortcutRouteSnapshot())"
            )
#endif
            return context.tabManager
        }
        if let window = context.window ?? windowForMainWindowId(context.windowId) {
            setActiveMainWindow(window)
        } else {
            tabManager = context.tabManager
            sidebarState = context.sidebarState
            sidebarSelectionState = context.sidebarSelectionState
            TerminalController.shared.setActiveTabManager(context.tabManager)
        }
#if DEBUG
        cmdrDebugLog(
            "shortcut.sync.post source=\(source) beforeMgr=\(beforeManagerToken) afterMgr=\(debugManagerToken(tabManager)) chosen={\(debugContextToken(context))} \(debugShortcutRouteSnapshot())"
        )
#endif
        return context.tabManager
    }

    struct FocusedTerminalShortcutContext {
        let tabManager: TabManager
        let workspaceId: UUID
        let panelId: UUID
    }

    private func resolveShortcutTabManager(for tabId: UUID, preferredWindow: NSWindow? = nil) -> TabManager? {
        if let manager = tabManagerFor(tabId: tabId) {
            return manager
        }
        if let preferredWindow,
           let context = contextForMainWindow(preferredWindow),
           context.tabManager.tabs.contains(where: { $0.id == tabId }) {
            return context.tabManager
        }
        if let activeManager = tabManager,
           activeManager.tabs.contains(where: { $0.id == tabId }) {
            return activeManager
        }
        return nil
    }

    /// The focused workspace/surface for the focused-mark flow, resolved exactly
    /// as the legacy `focusedNotificationTarget(preferredWindow:)` did: the
    /// first-responder terminal, else the preferred/key/main window's selected
    /// tab, else the active tab manager. Returns `(tabId, surfaceId)` so the
    /// `FocusedNotificationResolving` seam adapter (a separate file) can build the
    /// package's value-typed target without reaching the private
    /// `FocusedTerminalShortcutContext`.
    func resolveFocusedNotificationTarget(preferredWindow: NSWindow?) -> (tabId: UUID, surfaceId: UUID?)? {
        if let terminalContext = focusedTerminalShortcutContext(preferredWindow: preferredWindow) {
            return (terminalContext.workspaceId, terminalContext.panelId)
        }

        let targetWindow = preferredWindow ?? shortcutRoutingActiveWindow
        if let context = contextForMainWindow(targetWindow),
           let selectedTabId = context.tabManager.selectedTabId ?? context.tabManager.tabs.first?.id {
            return (selectedTabId, context.tabManager.focusedSurfaceId(for: selectedTabId))
        }

        if let activeManager = tabManager,
           let selectedTabId = activeManager.selectedTabId ?? activeManager.tabs.first?.id {
            return (selectedTabId, activeManager.focusedSurfaceId(for: selectedTabId))
        }

        return nil
    }

    func focusedTerminalShortcutContext(preferredWindow: NSWindow? = nil) -> FocusedTerminalShortcutContext? {
        let targetWindow = preferredWindow ?? shortcutRoutingActiveWindow
        let responder = shortcutRoutingFirstResponder(preferredWindow: targetWindow)
        guard let ghosttyView = responder.cmdrStrictOwningGhosttyView(),
              let workspaceId = ghosttyView.tabId,
              let panelId = ghosttyView.terminalSurface?.id,
              let manager = resolveShortcutTabManager(for: workspaceId, preferredWindow: targetWindow) else {
            return nil
        }
        return FocusedTerminalShortcutContext(
            tabManager: manager,
            workspaceId: workspaceId,
            panelId: panelId
        )
    }

    private func preferredMainWindowContextForShortcuts(event: NSEvent) -> MainWindowContext? {
        if let context = contextForMainWindow(event.window) {
            return context
        }
        if let context = contextForMainWindow(shortcutRoutingKeyWindow) {
            return context
        }
        if let context = contextForMainWindow(NSApp.mainWindow) {
            return context
        }
        if let activeManager = tabManager,
           let activeContext = mainWindowContexts.values.first(where: { $0.tabManager === activeManager }) {
            return activeContext
        }
        return mainWindowContexts.values.first
    }

    /// Establishes the AppKit and cmdr focus owners for an action originating
    /// inside a particular main window. Custom titlebar controls consume their
    /// mouse-down before AppKit's normal dispatch, so they explicitly assume
    /// responsibility for the key-window transfer that dispatch would have
    /// performed.
    @discardableResult
    func prepareSenderRelativeMainWindowAction(in window: NSWindow) -> MainWindowContext? {
        guard let context = senderRelativeMainWindowContext(for: window) else {
            return nil
        }
        mainWindowVisibilityController.focusForInWindowCommand(
            window,
            reason: .senderRelativeAction
        )
        return context
    }

    func preferredRegisteredMainWindowContext(preferredWindow: NSWindow? = nil) -> MainWindowContext? {
        if let preferredWindow,
           let context = contextForMainWindow(preferredWindow) {
            return context
        }
        if let context = contextForMainWindow(shortcutRoutingKeyWindow) {
            return context
        }
        if let context = contextForMainWindow(NSApp.mainWindow) {
            return context
        }
        if let activeManager = tabManager,
           let activeContext = mainWindowContexts.values.first(where: { $0.tabManager === activeManager }) {
            return activeContext
        }
        return mainWindowContexts.values.first
    }

    private func activateMainWindowContextForShortcutEvent(_ event: NSEvent) {
        let preferredWindow = mainWindowForShortcutEvent(event)
#if DEBUG
        cmdrDebugLog(
            "shortcut.activate.pre event=\(NSWindow.keyDescription(event)) preferred={\(debugWindowToken(preferredWindow))} \(debugShortcutRouteSnapshot(event: event))"
        )
#endif
        _ = synchronizeActiveMainWindowContext(preferredWindow: preferredWindow)
#if DEBUG
        cmdrDebugLog(
            "shortcut.activate.post event=\(NSWindow.keyDescription(event)) preferred={\(debugWindowToken(preferredWindow))} \(debugShortcutRouteSnapshot(event: event))"
        )
#endif
    }

    /// Stored tool sidebar edge, mirroring `ContentView`'s
    /// `@AppStorage("sidebarRightPosition")`.
    private var currentRightSidebarPlacement: RightSidebarPlacement {
        let raw = UserDefaults.standard.string(forKey: "sidebarRightPosition") ?? ""
        return RightSidebarPlacement(position: RightSidebarPosition(rawValue: raw) ?? .right)
    }

    @discardableResult
    func toggleSidebarInActiveMainWindow(preferredWindow: NSWindow? = nil) -> Bool {
        // A leading tool sidebar replaces the workspaces sidebar, so the plain
        // sidebar toggle (titlebar button, menu, shortcut) drives that panel.
        if currentRightSidebarPlacement.sidebarToggleTarget == .toolSidebar {
            return toggleRightSidebarInActiveMainWindow(preferredWindow: preferredWindow)
        }
        func toggle(_ context: MainWindowContext) -> Bool {
            guard let window = resolvedWindow(for: context) else {
                discardOrphanedMainWindowContext(context)
                return false
            }
            setActiveMainWindow(window)
            context.sidebarState.toggle()
            return true
        }

        if let preferredWindow {
            guard let preferredContext = prepareSenderRelativeMainWindowAction(
                in: preferredWindow
            ) else {
                return false
            }
            preferredContext.sidebarState.toggle()
            return true
        }
        if let keyWindow = shortcutRoutingKeyWindow,
           let keyContext = contextForMainTerminalWindow(keyWindow),
           toggle(keyContext) {
            return true
        }
        if let mainWindow = NSApp.mainWindow,
           let mainContext = contextForMainTerminalWindow(mainWindow),
           toggle(mainContext) {
            return true
        }
        if let activeManager = tabManager,
           let activeContext = mainWindowContexts.values.first(where: { $0.tabManager === activeManager }),
           toggle(activeContext) {
            return true
        }
        for fallbackContext in Array(mainWindowContexts.values) where toggle(fallbackContext) {
            return true
        }
        return false
    }

    @discardableResult
    func closeRightSidebarInActiveMainWindow(preferredWindow: NSWindow? = nil) -> Bool {
        false
    }

    @discardableResult
    func restoreTerminalFocusAfterRightSidebarHidden(in window: NSWindow?) -> Bool {
        let context = preferredRegisteredMainWindowContext(preferredWindow: window)
        return context?.keyboardFocusCoordinator.restoreTerminalFocusAfterRightSidebarHiddenIfNeeded() ?? false
    }

    @discardableResult
    func restoreFocusedMainPanelFocusFromRightSidebar(preferredWindow: NSWindow? = nil) -> Bool {
        guard let context = preferredRegisteredMainWindowContext(preferredWindow: preferredWindow) else {
            return false
        }
        let window = context.window ?? windowForMainWindowId(context.windowId) ?? preferredWindow
        if let window {
            setActiveMainWindow(window)
        }
        return context.keyboardFocusCoordinator.restoreFocusedPanelFocusFromRightSidebarIfNeeded(
            currentResponder: window?.firstResponder
        )
    }

    @discardableResult
    private func restoreFocusedMainPanelFocusForShortcut(event: NSEvent) -> Bool {
        let preferredWindow = mainWindowForShortcutEvent(event) ?? event.window ?? shortcutRoutingActiveWindow
        return restoreFocusedMainPanelFocusFromRightSidebar(preferredWindow: preferredWindow)
    }

    func keyboardFocusCoordinator(for window: NSWindow?) -> MainWindowFocusController? {
        guard let window else { return nil }
        return contextForMainWindow(window)?.keyboardFocusCoordinator
            ?? contextForMainTerminalWindow(window)?.keyboardFocusCoordinator
    }

    func isRightSidebarFocusResponder(_ responder: NSResponder, in window: NSWindow?) -> Bool {
        // A responder reparented out of `window` (stranded) is not this window's right-sidebar focus
        // owner even when its type matches `ownsRightSidebarFocus`. Requiring window membership keeps a
        // stranded host from being treated as a legitimate focus owner that blocks focus recovery
        // (issue #5269).
        guard let window, (responder as? NSView)?.window === window else { return false }
        return keyboardFocusCoordinator(for: window)?.ownsRightSidebarFocus(responder) == true
    }

    func shouldRouteRightSidebarModeShortcut(in window: NSWindow?) -> Bool {
        guard let window else { return false }
        let sidebarIntentActive = keyboardFocusCoordinator(for: window)?.activeRightSidebarMode != nil
        guard let responder = window.firstResponder else { return sidebarIntentActive }
        if isRightSidebarFocusResponder(responder, in: window) { return true }
        if sidebarIntentActive, responder is NSWindow { return true }
        if terminalKeyboardFocusRequest(for: responder) != nil { return false }
        guard let ghosttyView = responder.cmdrStrictOwningGhosttyView(),
              let panelId = ghosttyView.terminalSurface?.id else { return false }
        return GhosttyApp.terminalSurfaceRegistry.isRightSidebarDockSurface(id: panelId)
    }

    func allowsTerminalKeyboardFocus(
        workspaceId: UUID,
        panelId: UUID,
        in window: NSWindow?
    ) -> Bool {
        keyboardFocusCoordinator(for: window)?.allowsTerminalFocus(workspaceId: workspaceId, panelId: panelId) ?? true
    }

    func ownsMainPanelKeyboardFocus(
        workspaceId: UUID,
        containerPanelId: UUID,
        surfaceId: UUID,
        in window: NSWindow?
    ) -> Bool {
        keyboardFocusCoordinator(for: window)?.ownsMainPanelInputFocus(
            workspaceId: workspaceId,
            containerPanelId: containerPanelId,
            surfaceId: surfaceId
        ) ?? false
    }

    func syncBonsplitTabShortcutHintEligibility(in window: NSWindow?) {
        if let coordinator = keyboardFocusCoordinator(for: window) {
            coordinator.syncBonsplitTabShortcutHintEligibility()
            return
        }
        for context in mainWindowContexts.values {
            context.keyboardFocusCoordinator.syncBonsplitTabShortcutHintEligibility()
        }
    }

    fileprivate struct TerminalKeyboardFocusRequest {
        let workspaceId: UUID
        let panelId: UUID
        let ghosttyView: GhosttyNSView
    }

    fileprivate func terminalKeyboardFocusRequest(for responder: NSResponder?) -> TerminalKeyboardFocusRequest? {
        guard let ghosttyView = responder.cmdrTerminalFocusOwningGhosttyView(),
              let workspaceId = ghosttyView.tabId,
              let panelId = ghosttyView.terminalSurface?.id else {
            return nil
        }
        if GhosttyApp.terminalSurfaceRegistry.isRightSidebarDockSurface(id: panelId) {
            return nil
        }
        return TerminalKeyboardFocusRequest(
            workspaceId: workspaceId,
            panelId: panelId,
            ghosttyView: ghosttyView
        )
    }

    func allowsTerminalKeyboardFocus(for responder: NSResponder?, in window: NSWindow?) -> Bool {
        guard let request = terminalKeyboardFocusRequest(for: responder) else {
            return true
        }
        return allowsTerminalKeyboardFocus(
            workspaceId: request.workspaceId,
            panelId: request.panelId,
            in: window
        )
    }

    func noteTerminalKeyboardFocusIntent(workspaceId: UUID, panelId: UUID, in window: NSWindow?) {
        keyboardFocusCoordinator(for: window)?.noteTerminalInteraction(workspaceId: workspaceId, panelId: panelId)
    }

    func noteMainPanelKeyboardFocusIntent(workspaceId: UUID, panelId: UUID, in window: NSWindow?) {
        keyboardFocusCoordinator(for: window)?.noteMainPanelInteraction(workspaceId: workspaceId, panelId: panelId)
    }

    func noteRightSidebarKeyboardFocusIntent(mode: RightSidebarMode, in window: NSWindow?) {
        keyboardFocusCoordinator(for: window)?.noteRightSidebarInteraction(mode: mode)
    }

    func syncKeyboardFocusAfterFirstResponderChange(in window: NSWindow?) {
        keyboardFocusCoordinator(for: window)?.syncAfterResponderChange()
    }

    /// Hands keyboard focus from the right sidebar to the workspace's focused
    /// panel, when the sidebar currently owns it. Used after a sidebar-origin
    /// action opens a panel in the main area (for example a file drag-drop):
    /// the drag never resigns the sidebar's first responder, so without this
    /// the find/shortcut router keeps targeting the sidebar. No-op when the
    /// sidebar does not own focus.
    @discardableResult
    func restoreMainPanelKeyboardFocusFromRightSidebar(in window: NSWindow?) -> Bool {
        keyboardFocusCoordinator(for: window)?
            .restoreFocusedPanelFocusFromRightSidebarIfNeeded() ?? false
    }

    @discardableResult
    func focusRightSidebarInActiveMainWindow(
        mode requestedMode: RightSidebarMode? = nil,
        focusFirstItem: Bool = true,
        preferredWindow: NSWindow? = nil
    ) -> Bool {
        false
    }

#if DEBUG
    func debugRevealRightSidebarInActiveMainWindow(
        mode: RightSidebarMode,
        focusFirstItem: Bool,
        preferredWindow: NSWindow? = nil
    ) -> (
        revealed: Bool,
        focusApplied: Bool,
        contextFound: Bool,
        stateFound: Bool,
        visible: Bool,
        activeMode: String?
    ) {
        (false, false, false, false, false, nil)
    }

#endif

    func commandPaletteCloudCapabilityAllows(
        commandId: String,
        tabManager preferredTabManager: TabManager? = nil,
        preferredWindow: NSWindow? = nil
    ) -> Bool {
        true
    }

    @discardableResult
    func focusFileSearchInActiveMainWindow(preferredWindow: NSWindow? = nil) -> Bool {
        guard commandPaletteCloudCapabilityAllows(
            commandId: "palette.findInDirectory",
            preferredWindow: preferredWindow
        ) else {
            NSSound.beep()
            return false
        }
        let context = preferredRegisteredMainWindowContext(preferredWindow: preferredWindow)

        guard let context else {
#if DEBUG
            dlog(
                "file.search.focus.app.abort reason=noContext preferred={\(debugWindowToken(preferredWindow))} " +
                "\(debugShortcutRouteSnapshot())"
            )
#endif
            return false
        }
        let window = context.window ?? windowForMainWindowId(context.windowId)
#if DEBUG
        let beforeResponder = window?.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
        dlog(
            "file.search.focus.app.begin preferred={\(debugWindowToken(preferredWindow))} " +
            "context={\(debugContextToken(context))} targetWin={\(debugWindowToken(window))} " +
            "fr=\(beforeResponder)"
        )
#endif
        if let window {
            mainWindowVisibilityController.focusForInWindowCommand(window, reason: .fileSearchFocus)
        }
        let result = context.keyboardFocusCoordinator.focusFileSearch()
#if DEBUG
        let afterResponder = window?.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
        dlog(
            "file.search.focus.app.end result=\(result ? 1 : 0) " +
            "targetWin={\(debugWindowToken(window))} fr=\(afterResponder)"
        )
#endif
        return result
    }

    @discardableResult
    func performFindShortcutInActiveMainWindow(preferredWindow: NSWindow? = nil) -> Bool {
        let context = preferredRegisteredMainWindowContext(preferredWindow: preferredWindow)

        guard let context else {
#if DEBUG
            dlog(
                "find.shortcut.app.abort reason=noContext preferred={\(debugWindowToken(preferredWindow))} " +
                "\(debugShortcutRouteSnapshot())"
            )
#endif
            return false
        }
        let window = context.window ?? windowForMainWindowId(context.windowId)
#if DEBUG
        let beforeResponder = window?.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
        dlog(
            "find.shortcut.app.begin preferred={\(debugWindowToken(preferredWindow))} " +
            "context={\(debugContextToken(context))} targetWin={\(debugWindowToken(window))} " +
            "fr=\(beforeResponder)"
        )
#endif
        let target = context.keyboardFocusCoordinator.findShortcutTarget(
            currentResponder: window?.firstResponder
        )
        guard target != .none else {
#if DEBUG
            dlog(
                "find.shortcut.app.end target=\(target) result=0 " +
                "targetWin={\(debugWindowToken(window))} fr=\(beforeResponder)"
            )
#endif
            return false
        }

        if let window {
            mainWindowVisibilityController.focusForInWindowCommand(window, reason: .findShortcut)
        }

        let result: Bool
        switch target {
        case .rightSidebarFileSearch:
            result = context.keyboardFocusCoordinator.focusFileSearch()
        case .mainPanelFind:
            result = context.tabManager.startSearch()
        case .none:
            return false
        }
#if DEBUG
        let afterResponder = window?.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
        dlog(
            "find.shortcut.app.end target=\(target) result=\(result ? 1 : 0) " +
            "targetWin={\(debugWindowToken(window))} fr=\(afterResponder)"
        )
#endif
        return result
    }

    @discardableResult
    func toggleRightSidebarKeyboardFocusInActiveMainWindow(preferredWindow: NSWindow? = nil) -> Bool {
        let context = preferredRegisteredMainWindowContext(preferredWindow: preferredWindow)

        guard let context else {
#if DEBUG
            dlog(
                "rs.focus.toggle.abort reason=noContext preferred={\(debugWindowToken(preferredWindow))} " +
                "\(debugShortcutRouteSnapshot())"
            )
#endif
            return false
        }
        let window = context.window ?? windowForMainWindowId(context.windowId)
#if DEBUG
        let beforeResponder = window?.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
        dlog(
            "rs.focus.toggle.begin preferred={\(debugWindowToken(preferredWindow))} " +
            "context={\(debugContextToken(context))} targetWin={\(debugWindowToken(window))} " +
            "fr=\(beforeResponder)"
        )
#endif
        if let window {
            mainWindowVisibilityController.focusForInWindowCommand(window, reason: .rightSidebarToggle)
        }
        let result = context.keyboardFocusCoordinator.toggleRightSidebarOrTerminalFocus()
#if DEBUG
        let afterResponder = window?.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
        dlog(
            "rs.focus.toggle.end result=\(result ? 1 : 0) " +
            "targetWin={\(debugWindowToken(window))} fr=\(afterResponder)"
        )
#endif
        return result
    }

    func sidebarVisibility(windowId: UUID) -> Bool? {
        mainWindowContexts.values.first(where: { $0.windowId == windowId })?.sidebarState.isVisible
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu(title: "")
        let newWindowItem = NSMenuItem(
            title: String(localized: "menu.file.newWindow", defaultValue: "New Window"),
            action: #selector(openNewMainWindow(_:)),
            keyEquivalent: ""
        )
        newWindowItem.target = self
        menu.addItem(newWindowItem)
        return menu
    }

    @objc func openNewMainWindow(_ sender: Any?) {
        _ = createMainWindow(sourceWindow: preferredSourceWindowForNewMainWindow(sender: sender))
    }

    func openNewMainWindow(preferredWindow: NSWindow?) {
        _ = createMainWindow(sourceWindow: preferredWindow)
    }

    private func preferredSourceWindowForNewMainWindow(sender: Any?) -> NSWindow? {
        if let window = sender as? NSWindow, isMainTerminalWindow(window) {
            return window
        }
        if let event = currentKeyboardShortcutEvent(),
           let window = mainWindowForShortcutEvent(event) {
            return window
        }
        if let keyWindow = shortcutRoutingKeyWindow, isMainTerminalWindow(keyWindow) {
            return keyWindow
        }
        if let mainWindow = NSApp.mainWindow, isMainTerminalWindow(mainWindow) {
            return mainWindow
        }
        if let context = preferredRegisteredMainWindowContext(),
           let window = resolvedWindow(for: context) {
            return window
        }
        return nil
    }

    private func currentKeyboardShortcutEvent() -> NSEvent? {
        guard let event = NSApp.currentEvent,
              event.type == .keyDown || event.type == .keyUp else {
            return nil
        }
        return event
    }

    func scheduleInitialMainWindowBootstrap(debugSource: String) {
        guard !didScheduleInitialMainWindowBootstrap else { return }
        didScheduleInitialMainWindowBootstrap = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.didHandleExplicitOpenIntentAtStartup {
                self.didScheduleInitialMainWindowBootstrap = false
                return
            }
            if self.isWaitingForStartupCrashRecoveryProbe {
                self.didScheduleInitialMainWindowBootstrap = false
                if self.deferredInitialMainWindowBootstrapDebugSource == nil {
                    self.deferredInitialMainWindowBootstrapDebugSource = debugSource
                }
                return
            }
            if self.shouldDeferInitialMainWindowBootstrapForExternalConfirmation { self.didScheduleInitialMainWindowBootstrap = false; return }
            self.bootstrapInitialMainWindowIfNeeded(debugSource: debugSource)
        }
    }

    /// Tracks the `TabManager` instance SwiftUI installs for the app's
    /// bootstrap scene so the first real main-window activation can retire it.
    func adoptInitialMainWindowBootstrapManager(_ bootstrapManager: TabManager) {
        guard !bootstrapManager.isFinalizedForWindowClose else { return }
        guard mainWindowContexts.isEmpty else {
            finalizeRejectedMainWindowRegistrationIfUnowned(bootstrapManager)
            return
        }

        let priorOwner = tabManager
        tabManager = bootstrapManager
        if let priorOwner, priorOwner !== bootstrapManager {
            finalizeRejectedMainWindowRegistrationIfUnowned(priorOwner)
        }
    }

    @discardableResult
    func bootstrapInitialMainWindowIfNeeded(
        debugSource: String,
        shouldActivate: Bool = true,
        suppressWelcome: Bool = false
    ) -> UUID {
        reserveInitialSocketPathIfNeeded()
        // Restored terminals can execute their short `cmdr restore` input as
        // soon as their PTY comes up. Bind the transport before constructing
        // those surfaces; main-actor command routing naturally waits until the
        // restore pass has registered their windows and bindings.
        reconcileSocketListenerConfiguration(source: "bootstrapInitialMainWindow.preRestore")
        let windowId = ensureInitialMainWindowIfNeeded(
            shouldActivate: shouldActivate,
            suppressWelcome: suppressWelcome
        )
        if let manager = tabManagerFor(windowId: windowId)
            ?? mainWindowContexts.values.first(where: { $0.windowId == windowId })?.tabManager
            ?? preferredRegisteredMainWindowContext()?.tabManager
            ?? mainWindowContexts.values.first?.tabManager {
            startSocketListenerIfEnabled(
                tabManager: manager,
                source: "bootstrapInitialMainWindow.\(debugSource)"
            )
        }
        guard !didBootstrapInitialMainWindow else { return windowId }

        didBootstrapInitialMainWindow = true
        if ProcessInfo.processInfo.environment["CMDR_UI_TEST_SHOW_SETTINGS"] == "1" {
            openPreferencesWindow(debugSource: "uiTestShowSettings.\(debugSource)")
        }
        return windowId
    }

    @discardableResult
    func ensureInitialMainWindowIfNeeded(
        shouldActivate: Bool = true,
        suppressWelcome: Bool = false
    ) -> UUID {
        for context in sortedMainWindowContextsForSessionSnapshot() {
            guard let window = resolvedWindow(for: context) else { continue }
            if shouldActivate {
                mainWindowVisibilityController.focus(
                    window,
                    reason: .ensureInitialWindow,
                    activation: .none,
                    respectActivationSuppression: false
                )
            }
            return context.windowId
        }

        return createMainWindow(
            initialTerminalInput: suppressWelcome ? "" : nil,
            preferredWindowId: startupPrimaryWindowIdForInitialMainWindow(),
            shouldActivate: shouldActivate
        )
    }

    private func hasVisibleMainTerminalWindow() -> Bool {
        mainWindowContexts.values.contains { context in
            guard let window = resolvedWindow(for: context) else { return false }
            return window.isVisible && !window.isMiniaturized && window.alphaValue > 0.001
        }
    }

    @discardableResult
    func performNewWorkspaceAction(
        tabManager preferredTabManager: TabManager? = nil,
        event: NSEvent? = nil,
        placementOverride: WorkspacePlacement? = nil,
        debugSource: String = "newWorkspace",
        skipConfiguredAction: Bool = false,
        localOnly: Bool = false
    ) -> Bool {
        // This is the context-following path used by the ordinary New Workspace
        // controls. On an active remote-tmux mirror it follows the routing toggle;
        // `performNewLocalWorkspaceAction` is the explicit local escape hatch.
        //
        // `localOnly` is Cmd+N and the controls that share it: they never start
        // a device or Cloud workspace from the selection, but a custom
        // `ui.newWorkspace.action` is still what they create. `skipConfiguredAction`
        // is the built-in action picked by name, which must not run the
        // configured one in its place.
        let staysLocal = skipConfiguredAction || localOnly
        let context = preferredTabManager.flatMap { mainWindowContext(for: $0) }
            ?? preferredMainWindowContextForWorkspaceCreation(event: event, debugSource: debugSource)
        let manager = context?.tabManager ?? preferredTabManager
        return performNewWorkspaceCreationAction(
            initialSurface: .terminal,
            preferredTabManager: preferredTabManager,
            event: event,
            placementOverride: placementOverride,
            debugSource: debugSource,
            skipConfiguredAction: staysLocal,
            runsCustomConfiguredAction: localOnly && !skipConfiguredAction,
            forceLocal: localOnly,
            inheritWorkingDirectoryOverride: staysLocal
                ? manager.map { shouldInheritWorkingDirectoryForLocalWorkspace(in: $0) }
                : nil
        )
    }

    /// Creates a local workspace on this Mac, independent of the selected
    /// Cloud or remote workspace context.
    @discardableResult
    func performNewLocalWorkspaceAction(
        tabManager preferredTabManager: TabManager? = nil,
        event: NSEvent? = nil,
        debugSource: String = "newLocalWorkspace"
    ) -> Bool {
        let manager = preferredTabManager
            ?? event.flatMap { mainWindowContext(forShortcutEvent: $0, debugSource: debugSource)?.tabManager }
            ?? preferredMainWindowContextForWorkspaceCreation(
                event: event,
                debugSource: debugSource
            )?.tabManager
        return performNewWorkspaceCreationAction(
            initialSurface: .terminal,
            preferredTabManager: manager,
            event: event,
            debugSource: debugSource,
            skipConfiguredAction: true,
            forceLocal: true,
            inheritWorkingDirectoryOverride: manager.map { shouldInheritWorkingDirectoryForLocalWorkspace(in: $0) }
        )
    }

    private func shouldInheritWorkingDirectoryForLocalWorkspace(in tabManager: TabManager) -> Bool {
        guard let workspace = tabManager.selectedWorkspace else { return true }
        guard isLocalWorkspaceForLocalCreation(workspace) else { return false }

        // Group creation inherits from the live anchor, which can differ from
        // the selected member after a group is reordered or its anchor is
        // promoted. Keep a local Cmd-N local when that anchor is Cloud or
        // remote, even if the selected member itself is local.
        guard let groupID = workspace.groupId,
              let group = tabManager.workspaceGroups.first(where: { $0.id == groupID }),
              let anchorID = group.liveAnchorWorkspaceId,
              let anchor = tabManager.tabs.first(where: { $0.id == anchorID }) else {
            return true
        }
        return isLocalWorkspaceForLocalCreation(anchor)
    }

    private func isLocalWorkspaceForLocalCreation(_ workspace: Workspace) -> Bool {
        workspace.cloudVMBinding == nil
            && workspace.remoteConfiguration == nil
    }

    /// Empty-area double-click in the sidebar. A configured
    /// `ui.newWorkspace.action` applies here exactly as it does for the `+`
    /// button and File > New Workspace; without one, a plain workspace lands
    /// after the last row, which is what clicking below every row asks for.
    @discardableResult
    func performSidebarEmptyAreaNewWorkspaceAction(tabManager: TabManager) -> Bool {
        // A remote-tmux mirror or remote Mac creates its workspace on the
        // remote side, which decides placement, so the end-of-list override
        // does not apply there. Gate on the SELECTED workspace, not
        // `tabs.contains`: a dedicated remote window can be polluted with a
        // dragged-in local workspace (move targets don't exclude dedicated
        // windows), and `contains` would then misroute a local empty-area
        // double-click into spawning an unwanted tmux session.
        if sidebarEmptyAreaUsesRemoteNewWorkspaceRouting(tabManager: tabManager) {
            return performNewWorkspaceAction(
                tabManager: tabManager,
                debugSource: "sidebar.emptyArea.remote"
            )
        }
        if sidebarEmptyAreaHasConfiguredNewWorkspaceAction(tabManager: tabManager) {
            return performNewWorkspaceAction(
                tabManager: tabManager,
                placementOverride: .end,
                debugSource: "sidebar.emptyArea"
            )
        }
        return tabManager.addWorkspaceIfActive(placementOverride: .end) != nil
    }

    /// Whether a sidebar empty-area creation targets a remote-tmux mirror or a
    /// remote Mac, whose new workspaces are placed by the remote side.
    private func sidebarEmptyAreaUsesRemoteNewWorkspaceRouting(tabManager: TabManager) -> Bool {
        false
    }

    /// Whether the window owning `tabManager` has a `ui.newWorkspace.action`.
    private func sidebarEmptyAreaHasConfiguredNewWorkspaceAction(tabManager: TabManager) -> Bool {
        mainWindowContext(for: tabManager)?.cmdrConfigStore?.resolvedNewWorkspaceAction() != nil
    }

    @discardableResult
    func performNewBrowserWorkspaceAction(
        tabManager preferredTabManager: TabManager? = nil,
        event: NSEvent? = nil,
        debugSource: String = "newBrowserWorkspace"
    ) -> Bool {
        NSSound.beep()
        return false
    }

    @discardableResult
    func performProUpgradeWorkspaceAction(
        title: String,
        url: URL,
        tabManager preferredTabManager: TabManager? = nil,
        event: NSEvent? = nil,
        debugSource: String = "proUpgradeWorkspace"
    ) -> Workspace? {
        nil
    }

    func proUpgradeWorkspaceExists(workspaceId: UUID) -> Bool {
        mainWindowContexts.values.contains { context in
            context.tabManager.tabs.contains { $0.id == workspaceId }
        } || (tabManager?.tabs.contains { $0.id == workspaceId } == true)
    }

    @discardableResult
    func focusProUpgradeWorkspace(workspaceId: UUID, url: URL) -> Bool {
        false
    }

    private func performNewWorkspaceCreationAction(
        initialSurface: NewWorkspaceInitialSurface,
        preferredTabManager: TabManager?,
        event: NSEvent?,
        placementOverride: WorkspacePlacement? = nil,
        debugSource: String,
        title: String? = nil,
        initialBrowserURL: URL? = nil,
        initialBrowserOmnibarVisible: Bool = true,
        initialBrowserTransparentBackground: Bool = false,
        applyCreationTitleAsCustomTitle: Bool = true,
        focusInitialBrowserAddressBarOnCreate: Bool = true,
        createdWorkspaceHandler: ((Workspace) -> Void)? = nil,
        skipConfiguredAction: Bool = false,
        runsCustomConfiguredAction: Bool = false,
        forceLocal: Bool = false,
        inheritWorkingDirectoryOverride: Bool? = nil
    ) -> Bool {
        // `runsCustomConfiguredAction` narrows `skipConfiguredAction`: the
        // caller keeps its own plain workspace when the configured action is
        // the built-in default, and yields only to a custom one.
        let runsConfiguredAction: (MainWindowContext?) -> Bool = { context in
            guard skipConfiguredAction else { return true }
            guard runsCustomConfiguredAction,
                  let action = context?.cmdrConfigStore?.resolvedNewWorkspaceAction() else { return false }
            if case .builtIn(.newWorkspace) = action.action { return false }
            return true
        }
        let preferredContext = preferredTabManager.flatMap { mainWindowContext(for: $0) }
        let livePreferredContext: MainWindowContext? = {
            guard let preferredContext else { return nil }
            guard resolvedWindow(for: preferredContext) != nil else {
                discardOrphanedMainWindowContext(preferredContext)
                return nil
            }
            return preferredContext
        }()

        if mainWindowContexts.isEmpty && livePreferredContext == nil {
#if DEBUG
            logWorkspaceCreationRouting(
                phase: "fallback_new_window",
                source: debugSource,
                reason: "no_main_windows",
                event: event,
                chosenContext: nil
            )
#endif
            let windowId = createMainWindow()
            if let context = mainWindowContexts.values.first(where: { $0.windowId == windowId }) {
                let initialWorkspace = context.tabManager.selectedWorkspace
                switch initialSurface {
                case .terminal:
                    if runsConfiguredAction(context) {
                        _ = executeConfiguredNewWorkspaceActionIfAvailable(
                            in: context,
                            debugSource: debugSource,
                            replacingInitialWorkspace: initialWorkspace
                        )
                    }
                case .browser:
                    // The fresh window boots with a terminal workspace; add the
                    // browser workspace and close that initial one so the
                    // action's result matches the no-window case for terminals.
                    guard let workspace = context.tabManager.addWorkspaceIfActive(
                        title: title,
                        initialSurface: .browser,
                        initialBrowserURL: initialBrowserURL,
                        initialBrowserOmnibarVisible: initialBrowserOmnibarVisible,
                        initialBrowserTransparentBackground: initialBrowserTransparentBackground,
                        applyCreationTitleAsCustomTitle: applyCreationTitleAsCustomTitle
                    ) else { return false }
                    closeInitialWorkspaceIfNeeded(
                        initialWorkspaceId: initialWorkspace?.id,
                        in: context
                    )
                    createdWorkspaceHandler?(workspace)
                    if focusInitialBrowserAddressBarOnCreate {
                        focusInitialBrowserAddressBar(in: workspace)
                    }
                case .cloudVMLoading:
                    guard let workspace = context.tabManager.addWorkspaceIfActive(initialSurface: .cloudVMLoading) else {
                        return false
                    }
                    closeInitialWorkspaceIfNeeded(
                        initialWorkspaceId: initialWorkspace?.id,
                        in: context
                    )
                    context.tabManager.setPinned(workspace, pinned: true)
                }
            }
            return true
        }

        let context = livePreferredContext
            ?? preferredMainWindowContextForWorkspaceCreation(event: event, debugSource: debugSource)

        // A configured action is an explicit override for New Workspace. Resolve
        // it before the remote fallback so a custom action (for example a named
        // workspace layout) keeps its existing meaning on a selected mirror.
        // The built-in `.newWorkspace` action is the default and deliberately
        // continues through the remote route below.
        let configuredNewWorkspaceAction = initialSurface == .terminal && runsConfiguredAction(context)
            ? context?.cmdrConfigStore?.resolvedNewWorkspaceAction()
            : nil
        let hasCustomConfiguredNewWorkspaceAction: Bool = {
            guard let action = configuredNewWorkspaceAction else { return false }
            if case .builtIn(.newWorkspace) = action.action { return false }
            return true
        }()

        // An explicit placement override is the caller's own decision about
        // where the workspace lands, so it outranks the selection-derived group
        // target: `createWorkspaceInGroup` takes a group placement instead and
        // would drop the override, filing a sidebar empty-area double-click
        // into the selected workspace's group rather than after the last row.
        let workspaceGroupTarget = placementOverride == nil
            ? context.flatMap { workspaceGroupNewWorkspaceTarget(in: $0) }
            : nil

        if hasCustomConfiguredNewWorkspaceAction,
           let context,
           executeConfiguredNewWorkspaceActionIfAvailable(
               in: context,
               debugSource: debugSource,
               workspaceGroupTarget: workspaceGroupTarget,
               appendsToEnd: placementOverride == .end
           ) {
            return true
        }

        // On a remote-tmux mirror workspace, a new terminal workspace means
        // "create a new tmux session on that workspace's host" — route it to the
        // remote and mirror it back instead of creating a local workspace. The
        // browser variant always stays local, and `forceLocal` (the "New Local
        // Workspace" command) is the explicit escape hatch for opening local work
        // alongside mirrors. `skipConfiguredAction` only preserves the primary
        // Cmd+N/File menu behavior on ordinary local windows.
        // The configured new-workspace action is the user's override for the
        // plain New Workspace behavior; the browser variant keeps its own
        // fixed semantics and skips it.
        if initialSurface == .terminal,
           !skipConfiguredAction,
           !hasCustomConfiguredNewWorkspaceAction,
           let context,
           executeConfiguredNewWorkspaceActionIfAvailable(
               in: context,
               debugSource: debugSource,
               workspaceGroupTarget: workspaceGroupTarget,
               appendsToEnd: placementOverride == .end
           ) {
            return true
        }

        if let context, let workspaceGroupTarget {
            guard let workspace = context.tabManager.createWorkspaceInGroup(
                groupId: workspaceGroupTarget.groupId,
                placement: workspaceGroupTarget.placement,
                referenceWorkspaceId: workspaceGroupTarget.referenceWorkspaceId,
                initialSurface: initialSurface,
                title: title,
                initialBrowserURL: initialBrowserURL,
                initialBrowserOmnibarVisible: initialBrowserOmnibarVisible,
                initialBrowserTransparentBackground: initialBrowserTransparentBackground,
                applyCreationTitleAsCustomTitle: applyCreationTitleAsCustomTitle,
                inheritWorkingDirectory: inheritWorkingDirectoryOverride
            ) else {
                return false
            }
            createdWorkspaceHandler?(workspace)
            if initialSurface == .browser, focusInitialBrowserAddressBarOnCreate {
                focusInitialBrowserAddressBar(in: workspace)
            }
            return true
        }

        if let preferredTabManager,
           preferredContext == nil || livePreferredContext != nil {
            guard let workspace = preferredTabManager.addWorkspaceIfActive(
                title: title,
                initialSurface: initialSurface,
                initialBrowserURL: initialBrowserURL,
                initialBrowserOmnibarVisible: initialBrowserOmnibarVisible,
                initialBrowserTransparentBackground: initialBrowserTransparentBackground,
                inheritWorkingDirectory: inheritWorkingDirectoryOverride ?? true,
                placementOverride: placementOverride,
                applyCreationTitleAsCustomTitle: applyCreationTitleAsCustomTitle
            ) else { return false }
            createdWorkspaceHandler?(workspace)
            if initialSurface == .browser, focusInitialBrowserAddressBarOnCreate {
                focusInitialBrowserAddressBar(in: workspace)
            }
            return true
        }

        if let workspace = addWorkspaceInPreferredMainWindow(
            title: title,
            initialSurface: initialSurface,
            initialBrowserURL: initialBrowserURL,
            initialBrowserOmnibarVisible: initialBrowserOmnibarVisible,
            initialBrowserTransparentBackground: initialBrowserTransparentBackground,
            placementOverride: placementOverride,
            applyCreationTitleAsCustomTitle: applyCreationTitleAsCustomTitle,
            inheritWorkingDirectory: inheritWorkingDirectoryOverride ?? true,
            event: event,
            debugSource: debugSource
        ) {
            createdWorkspaceHandler?(workspace)
            if initialSurface == .browser, focusInitialBrowserAddressBarOnCreate {
                focusInitialBrowserAddressBar(in: workspace)
            }
        } else {
#if DEBUG
            logWorkspaceCreationRouting(
                phase: "fallback_new_window",
                source: debugSource,
                reason: "workspace_creation_returned_nil",
                event: event,
                chosenContext: nil
            )
#endif
            openNewMainWindow(nil)
        }
        return true
    }

    private func focusInitialBrowserAddressBar(in workspace: Workspace) {}

    private func focusInitialBrowserWebView(in workspace: Workspace) {}

    @discardableResult
    func performCloudVMAction(
        tabManager preferredTabManager: TabManager? = nil,
        preferredWindow: NSWindow? = nil,
        debugSource: String = "cloudVM"
    ) -> Bool {
        false
    }

    /// The workspace that currently hosts a surface, across every window.
    func workspace(containingSurfaceID surfaceID: UUID) -> Workspace? {
        for manager in liveWorkspaceIdentityTabManagers(preferredTabManager: tabManager) {
            if let workspace = manager.tabs.first(where: { $0.panels[surfaceID] != nil }) {
                return workspace
            }
        }
        return nil
    }

    func mainWindowContext(for tabManager: TabManager) -> MainWindowContext? {
        mainWindowContexts.values.first(where: { $0.tabManager === tabManager })
    }

    private func executeConfiguredNewWorkspaceActionIfAvailable(
        in context: MainWindowContext,
        debugSource: String,
        replacingInitialWorkspace initialWorkspace: Workspace? = nil,
        workspaceGroupTarget: WorkspaceGroupNewWorkspaceTarget? = nil,
        appendsToEnd: Bool = false
    ) -> Bool {
        guard let cmdrConfigStore = context.cmdrConfigStore,
              let action = cmdrConfigStore.resolvedNewWorkspaceAction() else {
            return false
        }
        guard let window = resolvedWindow(for: context) else {
            discardOrphanedMainWindowContext(context)
            return false
        }
#if DEBUG
        cmdrDebugLog(
            "newWorkspace.configCommand source=\(debugSource) " +
            "action=\(action.id) windowId=\(String(context.windowId.uuidString.prefix(8)))"
        )
#endif
        let initialWorkspaceId = initialWorkspace?.id
        if let workspaceGroupTarget,
           case .builtIn(.newWorkspace) = action.action {
            return context.tabManager.createWorkspaceInGroup(
                groupId: workspaceGroupTarget.groupId,
                placement: workspaceGroupTarget.placement,
                referenceWorkspaceId: workspaceGroupTarget.referenceWorkspaceId
            ) != nil
        }

        // `appendsToEnd` is an explicit end-of-list placement (the sidebar
        // empty-area double-click). Configured actions create their workspace
        // at the default placement, so snapshot ids here and move the new one
        // to the end once the action has run.
        let beforeIds = (workspaceGroupTarget != nil || appendsToEnd)
            ? Set(context.tabManager.tabs.map(\.id))
            : nil
        // Named workspace commands and inline workspace actions both create a
        // workspace, so both must retire the throwaway initial workspace.
        let actionCreatesWorkspace = action.workspaceCommandName != nil || action.action.inlineWorkspace != nil
        let onExecuted: (() -> Void)? = (!actionCreatesWorkspace && workspaceGroupTarget == nil && !appendsToEnd) ? nil : { [weak self, weak context] in
            if appendsToEnd,
               let context,
               let beforeIds,
               let newlyCreatedId = context.tabManager.tabs.first(where: { !beforeIds.contains($0.id) })?.id {
                context.tabManager.reorderWorkspace(
                    tabId: newlyCreatedId,
                    toIndex: context.tabManager.tabs.count - 1
                )
            }
            if let context,
               let workspaceGroupTarget,
               let beforeIds {
                let afterIds = context.tabManager.tabs.map(\.id)
                var newlyCreatedId: UUID?
                for id in afterIds where !beforeIds.contains(id) {
                    context.tabManager.addWorkspaceToGroup(
                        workspaceId: id,
                        groupId: workspaceGroupTarget.groupId,
                        placement: workspaceGroupTarget.placement,
                        referenceWorkspaceId: workspaceGroupTarget.referenceWorkspaceId
                    )
                    newlyCreatedId = id
                    break
                }
            }
            if actionCreatesWorkspace {
                self?.closeInitialWorkspaceIfNeeded(
                    initialWorkspaceId: initialWorkspaceId,
                    in: context
                )
            }
        }
        return executeConfiguredCmdrAction(
            action,
            context: context,
            preferredWindow: window,
            onExecuted: onExecuted
        )
    }

    func workspaceGroupNewWorkspaceTarget(in context: MainWindowContext) -> WorkspaceGroupNewWorkspaceTarget? {
        let tabManager = context.tabManager
        guard let selectedWorkspaceId = tabManager.selectedTabId,
              let selectedWorkspace = tabManager.tabs.first(where: { $0.id == selectedWorkspaceId }),
              let groupId = selectedWorkspace.groupId,
              let group = tabManager.workspaceGroups.first(where: { $0.id == groupId }) else {
            return nil
        }
        let anchorCwd = group.liveAnchorWorkspaceId
            .flatMap { anchorId in
                tabManager.tabs.first(where: { $0.id == anchorId })?.currentDirectory
            }
        let configured = context.cmdrConfigStore?.resolveWorkspaceGroupConfig(forCwd: anchorCwd)?.newWorkspacePlacement
        return WorkspaceGroupNewWorkspaceTarget(
            groupId: groupId,
            referenceWorkspaceId: selectedWorkspaceId,
            placement: configured
                ?? UserDefaultsSettingsClient(defaults: .standard).value(for: SettingCatalog().workspaceGroups.newWorkspacePlacement)
        )
    }

    private func closeInitialWorkspaceIfNeeded(
        initialWorkspaceId: UUID?,
        in context: MainWindowContext?
    ) {
        guard let initialWorkspaceId,
              let context,
              context.tabManager.tabs.count > 1,
              let initialWorkspace = context.tabManager.tabs.first(where: { $0.id == initialWorkspaceId }),
              context.tabManager.selectedWorkspace?.id != initialWorkspaceId else {
            return
        }
        context.tabManager.closeWorkspace(initialWorkspace, recordHistory: false)
    }

    /// Shows the "Open Folder" panel and creates a workspace for the selected directory.
    /// Called from both the SwiftUI menu and `handleCustomShortcut`.
    func showOpenFolderPanel(
        preferredWindow: NSWindow? = nil,
        tabManager preferredTabManager: TabManager? = nil
    ) {
        guard commandPaletteCloudCapabilityAllows(
            commandId: "palette.openFolder",
            tabManager: preferredTabManager,
            preferredWindow: preferredWindow
        ) else {
            NSSound.beep()
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        // Surface the system "New Folder" button so the user can create a
        // directory and immediately open it as a workspace.
        panel.canCreateDirectories = true
        panel.title = String(localized: "menu.file.openFolder.panelTitle", defaultValue: "Open Folder")
        panel.prompt = String(localized: "menu.file.openFolder.panelPrompt", defaultValue: "Open")
        // Seed the panel with the active workspace's directory. Use the shared
        // main-window resolver so this works even when an auxiliary window is key.
        // app.defaultWorkspacePath, when set to an existing folder, wins.
        let context = preferredTabManager.flatMap { mainWindowContext(for: $0) }
            ?? preferredWindow.flatMap { contextForMainWindow($0) }
            ?? preferredMainWindowContextForWorkspaceCreation(debugSource: "openFolderPanel.seed")
        if let startDirectory = OpenFolderPanelStartDirectory().resolve(
            configuredPath: AppCatalogSection().defaultWorkspacePath.value(in: .standard),
            workspaceDirectory: context?.tabManager.selectedWorkspace?.currentDirectory
        ) {
            panel.directoryURL = startDirectory
        }
        if panel.runModal() == .OK, let url = panel.url {
            openWorkspaceForExternalDirectory(
                workingDirectory: url.path,
                debugSource: "shortcut.openFolder"
            )
        }
    }

    @discardableResult
    func openDirectoryInInlineVSCode(
        _ directoryURL: URL,
        tabManager preferredTabManager: TabManager? = nil
    ) -> Bool {
        guard commandPaletteCloudCapabilityAllows(
            commandId: "palette.openFolderInVSCodeInline",
            tabManager: preferredTabManager
        ) else {
            NSSound.beep()
            return false
        }
        guard let vscodeApplicationURL = TerminalDirectoryOpenTarget.vscodeInline.applicationURL() else {
            return false
        }

        let targetTabManager = preferredTabManager
            ?? preferredMainWindowContextForWorkspaceCreation(debugSource: "inlineVSCode.open.target")?.tabManager
        guard let targetTabManager else {
            return false
        }

        guard let targetWorkspaceId = targetTabManager.selectedWorkspace?.id
            ?? targetTabManager.tabs.first?.id
            ?? targetTabManager.addWorkspaceIfActive(select: true)?.id else {
            return false
        }
        let normalizedDirectoryURL = directoryURL.standardizedFileURL

        VSCodeServeWebController.shared.ensureServeWebURL(vscodeApplicationURL: vscodeApplicationURL) { serveWebURL in
            guard let serveWebURL,
                  let openFolderURL = VSCodeServeWebURLBuilder.openFolderURL(
                      baseWebUIURL: serveWebURL,
                      directoryPath: normalizedDirectoryURL.path
                  ) else {
                NSSound.beep()
                return
            }

            guard targetTabManager.openBrowser(
                inWorkspace: targetWorkspaceId,
                url: openFolderURL,
                preferSplitRight: true
            ) != nil else {
                NSSound.beep()
                return
            }
        }

        return true
    }

    func showOpenFolderInInlineVSCodePanel(tabManager preferredTabManager: TabManager? = nil) {
        guard commandPaletteCloudCapabilityAllows(
            commandId: "palette.openFolderInVSCodeInline",
            tabManager: preferredTabManager
        ) else {
            NSSound.beep()
            return
        }
        guard TerminalDirectoryOpenTarget.vscodeInline.isAvailable() else {
            NSSound.beep()
            return
        }

        let targetTabManager = preferredTabManager
            ?? preferredMainWindowContextForWorkspaceCreation(debugSource: "inlineVSCode.panel.target")?.tabManager
        guard let targetTabManager else {
            NSSound.beep()
            return
        }

        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        // Surface the system "New Folder" button so a fresh directory can be
        // created and opened in VS Code in one step.
        panel.canCreateDirectories = true
        panel.title = String(
            localized: "menu.file.openFolderInVSCodeInline.panelTitle",
            defaultValue: "Open Folder in VS Code (Inline)"
        )
        panel.prompt = String(
            localized: "menu.file.openFolderInVSCodeInline.panelPrompt",
            defaultValue: "Open in VS Code"
        )
        if let cwd = targetTabManager.selectedWorkspace?.currentDirectory,
           !cwd.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: cwd)
        }

        if panel.runModal() == .OK,
           let url = panel.url,
           !openDirectoryInInlineVSCode(url, tabManager: targetTabManager) {
            NSSound.beep()
        }
    }

    @objc func openWindow(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        openFromServicePasteboard(pasteboard, target: .window, error: error)
    }

    @objc func openTab(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        openFromServicePasteboard(pasteboard, target: .workspace, error: error)
    }

    private enum ServiceOpenTarget {
        case window
        case workspace
    }

    private func openFromServicePasteboard(
        _ pasteboard: NSPasteboard,
        target: ServiceOpenTarget,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        let pathURLs = servicePathURLs(from: pasteboard)
        guard !pathURLs.isEmpty else {
            error.pointee = Self.serviceErrorNoPath
            return
        }

        let directories = externalOpenDirectories(from: pathURLs)
        guard !directories.isEmpty else {
            error.pointee = Self.serviceErrorNoPath
            return
        }

        prepareForExplicitOpenIntentAtStartup()
        for directory in directories {
            switch target {
            case .window:
                _ = createMainWindow(initialWorkingDirectory: directory)
            case .workspace:
                openWorkspaceFromService(workingDirectory: directory)
            }
        }
    }

    private func servicePathURLs(from pasteboard: NSPasteboard) -> [URL] {
        let pathURLs = PasteboardFileURLReader.fileURLs(from: pasteboard)
        if !pathURLs.isEmpty {
            return pathURLs
        }

        if let raw = pasteboard.string(forType: .string), !raw.isEmpty {
            return raw
                .split(whereSeparator: \.isNewline)
                .map { line in
                    let text = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
                    if let fileURL = URL(string: text), fileURL.isFileURL {
                        return fileURL
                    }
                    return URL(fileURLWithPath: text)
                }
        }

        return []
    }

    private func openWorkspaceFromService(workingDirectory: String) {
        openWorkspaceForExternalDirectory(
            workingDirectory: workingDirectory,
            debugSource: "service.openTab"
        )
    }

    func prepareForExplicitOpenIntentAtStartup() {
        didHandleExplicitOpenIntentAtStartup = true
        if !didAttemptStartupSessionRestore {
            startupSessionSnapshot = nil
            didAttemptStartupSessionRestore = true
            // Explicit open intent cancels restore; deferred links cannot gain targets.
            flushPendingStartupNavigationURLRequests()
        }
    }

    private func externalOpenDirectories(from urls: [URL]) -> [String] {
        // LaunchServices can surface the running app bundle on relaunch; ignore self paths so
        // they do not get treated as explicit folder opens and suppress session restore.
        FinderServicePathResolver.orderedUniqueDirectories(
            from: urls.filter { $0.isFileURL },
            excludingDescendantsOf: [Bundle.main.bundleURL]
        ).filter {
            !SessionPersistencePolicy.isCmdrCrashStoragePath($0)
        }
    }

    private func externalOpenFileURLs(from urls: [URL]) -> [URL] {
        var seen: Set<String> = []
        var fileURLs: [URL] = []
        for url in urls where url.isFileURL && !externalOpenURLIsDirectory(url) {
            let standardized = url.standardizedFileURL.resolvingSymlinksInPath()
            guard !externalOpenURLIsDescendantOfCurrentBundle(standardized) else { continue }
            guard !SessionPersistencePolicy.isCmdrCrashStorageURL(standardized) else { continue }
            let path = standardized.path(percentEncoded: false)
            guard seen.insert(path).inserted else { continue }
            fileURLs.append(url.standardizedFileURL)
        }
        return fileURLs
    }

    private func externalOpenURLIsDirectory(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        if url.hasDirectoryPath {
            return true
        }
        return (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    private func externalOpenURLIsDescendantOfCurrentBundle(_ url: URL) -> Bool {
        let pathComponents = url.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        let bundleComponents = Bundle.main.bundleURL.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        guard pathComponents.count >= bundleComponents.count else { return false }
        return Array(pathComponents.prefix(bundleComponents.count)) == bundleComponents
    }

    private func openWorkspaceForExternalDirectory(
        workingDirectory: String,
        debugSource: String
    ) {
        if addWorkspaceInPreferredMainWindow(
            workingDirectory: workingDirectory,
            shouldBringToFront: true,
            debugSource: debugSource
        ) != nil {
            return
        }
        _ = createMainWindow(initialWorkingDirectory: workingDirectory)
    }

    @discardableResult
    func pasteTextInPreferredMainWindowFromExternalLink(
        _ text: String,
        preferredWindow: NSWindow? = nil,
        shouldBringToFront: Bool = true,
        debugSource: String = "externalLink",
        onSendFailure: (() -> Void)? = nil
    ) -> Bool {
        let context: MainWindowContext? = {
            if let existing = preferredRegisteredMainWindowContext(preferredWindow: preferredWindow) {
                return existing
            }
            let windowId = createMainWindow(initialTerminalInput: "", shouldActivate: shouldBringToFront)
            return mainWindowContexts.values.first { $0.windowId == windowId }
        }()
        guard let context else { return false }

        let window = context.window ?? windowForMainWindowId(context.windowId)
        if shouldBringToFront, let window {
            bringToFront(window)
            setActiveMainWindow(window)
        }

        guard let workspace = context.tabManager.selectedWorkspace
            ?? context.tabManager.addWorkspaceIfActive(select: shouldBringToFront, autoWelcomeIfNeeded: false) else {
            return false
        }
        // In a remote tmux mirror workspace, paste targets the existing focused
        // pane. Do NOT fall back to creating a new surface there: that would
        // route to a remote `new-window` (a surprising side effect) yet still
        // have no local pane to deliver the text to.
        let terminalPanel = workspace.focusedTerminalInputTarget()?.panel
            ?? (workspace.isRemoteTmuxMirror ? nil : workspace.newTerminalSurfaceInFocusedPane(focus: shouldBringToFront))
        guard let terminalPanel else { return false }

#if DEBUG
        cmdrDebugLog("textURL.paste source=\(debugSource) workspace=\(workspace.id.uuidString.prefix(8)) surface=\(terminalPanel.id.uuidString.prefix(8)) chars=\(text.count)")
#endif
        if shouldBringToFront {
            workspace.focusPanel(terminalPanel.id)
        }
        sendTextWhenReady(
            text,
            to: workspace,
            preferredPanelId: terminalPanel.id,
            onFailure: onSendFailure
        )
        return true
    }

    @discardableResult
    func openFilePreviewInPreferredMainWindow(
        filePath: String,
        preferredWindow: NSWindow? = nil,
        debugSource: String = "unspecified"
    ) -> Bool {
        let parentDirectory = URL(fileURLWithPath: filePath).deletingLastPathComponent().path
        let context: MainWindowContext? = {
            if let existing = preferredRegisteredMainWindowContext(preferredWindow: preferredWindow) {
                return existing
            }
            let windowId = createMainWindow(initialWorkingDirectory: parentDirectory)
            return mainWindowContexts.values.first { $0.windowId == windowId }
        }()
        guard let context else { return false }

        let window = context.window ?? windowForMainWindowId(context.windowId)
        if let window {
            bringToFront(window)
            setActiveMainWindow(window)
        }

        guard let workspace = context.tabManager.selectedWorkspace
            ?? context.tabManager.addWorkspaceIfActive(workingDirectory: parentDirectory, select: true) else {
            return false
        }
        guard let paneId = workspace.bonsplitController.focusedPaneId
            ?? workspace.bonsplitController.allPaneIds.first else {
            return false
        }

#if DEBUG
        cmdrDebugLog("file.externalOpen source=\(debugSource) path=\(filePath)")
#endif
        return !workspace.openFileSurfaces(
            inPane: paneId,
            filePaths: [filePath],
            focus: true,
            reuseExisting: true
        ).isEmpty
    }

    @discardableResult
    func addWorkspaceInPreferredMainWindow(
        title: String? = nil, titleSource: Workspace.CustomTitleSource = .user,
        workingDirectory: String? = nil,
        initialTerminalInput: String? = nil,
        initialSurface: NewWorkspaceInitialSurface = .terminal,
        initialBrowserURL: URL? = nil,
        initialBrowserOmnibarVisible: Bool = true,
        initialBrowserTransparentBackground: Bool = false,
        placementOverride: WorkspacePlacement? = nil,
        applyCreationTitleAsCustomTitle: Bool = true,
        inheritWorkingDirectory: Bool = true,
        select: Bool = true,
        shouldBringToFront: Bool = false,
        event: NSEvent? = nil,
        debugSource: String = "unspecified"
    ) -> Workspace? {
        #if DEBUG
        logWorkspaceCreationRouting(
            phase: "request",
            source: debugSource,
            reason: "add_workspace",
            event: event,
            chosenContext: nil,
            workingDirectory: workingDirectory
        )
        #endif
        guard let context = preferredMainWindowContextForWorkspaceCreation(event: event, debugSource: debugSource) else {
            #if DEBUG
            logWorkspaceCreationRouting(
                phase: "no_context",
                source: debugSource,
                reason: "context_selection_failed",
                event: event,
                chosenContext: nil,
                workingDirectory: workingDirectory
            )
            #endif
            return nil
        }
        guard let window = resolvedWindow(for: context) else {
            #if DEBUG
            logWorkspaceCreationRouting(
                phase: "no_context",
                source: debugSource,
                reason: "context_window_missing",
                event: event,
                chosenContext: context,
                workingDirectory: workingDirectory
            )
            #endif
            discardOrphanedMainWindowContext(context)
            return nil
        }
        // `select: false` (a socket open without focus) creates the workspace behind
        // the current selection: no window switch, no workspace switch.
        if select {
            setActiveMainWindow(window)
        }
        if shouldBringToFront {
            bringToFront(window)
        }

        let workspace: Workspace?
        if initialSurface == .browser {
            workspace = context.tabManager.addWorkspaceIfActive(
                title: title, titleSource: titleSource,
                initialSurface: .browser,
                initialBrowserURL: initialBrowserURL,
                initialBrowserOmnibarVisible: initialBrowserOmnibarVisible,
                initialBrowserTransparentBackground: initialBrowserTransparentBackground,
                inheritWorkingDirectory: inheritWorkingDirectory,
                select: select,
                placementOverride: placementOverride,
                applyCreationTitleAsCustomTitle: applyCreationTitleAsCustomTitle
            )
        } else if workingDirectory != nil || initialTerminalInput != nil {
            workspace = context.tabManager.addWorkspaceIfActive(
                title: title, titleSource: titleSource,
                workingDirectory: workingDirectory,
                initialTerminalInput: initialTerminalInput,
                inheritWorkingDirectory: inheritWorkingDirectory,
                select: select,
                placementOverride: placementOverride,
                autoWelcomeIfNeeded: initialTerminalInput == nil,
                applyCreationTitleAsCustomTitle: applyCreationTitleAsCustomTitle
            )
        } else if title != nil {
            workspace = context.tabManager.addWorkspaceIfActive(
                title: title, titleSource: titleSource,
                inheritWorkingDirectory: inheritWorkingDirectory,
                select: select,
                placementOverride: placementOverride,
                applyCreationTitleAsCustomTitle: applyCreationTitleAsCustomTitle
            )
        } else {
            workspace = context.tabManager.addWorkspaceIfActive(
                inheritWorkingDirectory: inheritWorkingDirectory,
                select: select,
                placementOverride: placementOverride
            )
        }
        guard let workspace else { return nil }
        #if DEBUG
        logWorkspaceCreationRouting(
            phase: "created",
            source: debugSource,
            reason: "workspace_created",
            event: event,
            chosenContext: context,
            workspaceId: workspace.id,
            workingDirectory: workingDirectory
        )
        #endif
        return workspace
    }

    func preferredMainWindowContextForWorkspaceCreation(
        event: NSEvent? = nil,
        debugSource: String = "unspecified"
    ) -> MainWindowContext? {
        let eventContext = event.flatMap {
            mainWindowContext(forShortcutEvent: $0, debugSource: "workspace.creation.prune")
        }
        // An addressable duplicate window can fail closed during reindexing;
        // retain the validated active owner until routing resolves rather than
        // pruning it merely because its cached AppKit identity is transiently
        // absent. That race only exists when the event names a window, so gate
        // the deferral on the event's addressability: an event that carries no
        // window at all (windowNumber 0 responder-chain shortcuts) has no
        // reindexing candidate to protect, and must still prune as before.
        let eventDefersActiveContextPrune = event.map { event in
            eventContext == nil && shortcutEventHasAddressableWindow(event)
        } ?? false
        if !eventDefersActiveContextPrune && pruneWindowlessActiveMainWindowContext() {
#if DEBUG
            logWorkspaceCreationRouting(
                phase: "choose",
                source: debugSource,
                reason: "active_context_window_missing",
                event: event,
                chosenContext: nil
            )
#endif
        }

        if let context = mainWindowContext(forShortcutEvent: event, debugSource: debugSource) {
            return context
        }

        // If a keyboard event identifies a specific window but that context
        // can't be resolved, do not fall back to another window.
        if shortcutEventHasAddressableWindow(event) {
#if DEBUG
            logWorkspaceCreationRouting(
                phase: "choose",
                source: debugSource,
                reason: "event_context_required_no_fallback",
                event: event,
                chosenContext: nil
            )
#endif
            return nil
        }

        if let keyWindow = shortcutRoutingKeyWindow,
           let context = contextForMainTerminalWindow(keyWindow) {
#if DEBUG
            logWorkspaceCreationRouting(
                phase: "choose",
                source: debugSource,
                reason: "key_window",
                event: event,
                chosenContext: context
            )
            #endif
            return context
        }

        if let mainWindow = NSApp.mainWindow,
           let context = contextForMainTerminalWindow(mainWindow) {
            #if DEBUG
            logWorkspaceCreationRouting(
                phase: "choose",
                source: debugSource,
                reason: "main_window",
                event: event,
                chosenContext: context
            )
            #endif
            return context
        }

        for window in NSApp.orderedWindows where isMainTerminalWindow(window) {
            if let context = contextForMainTerminalWindow(window) {
                #if DEBUG
                logWorkspaceCreationRouting(
                    phase: "choose",
                    source: debugSource,
                    reason: "ordered_windows",
                    event: event,
                    chosenContext: context
                )
                #endif
                return context
            }
        }

        pruneWindowlessMainWindowContexts()
        let fallback = mainWindowContexts.values.first(where: { resolvedWindow(for: $0) != nil })
        #if DEBUG
        logWorkspaceCreationRouting(
            phase: "choose",
            source: debugSource,
            reason: "fallback_first_context",
            event: event,
            chosenContext: fallback
        )
#endif
        return fallback
    }

    private func shortcutEventHasAddressableWindow(_ event: NSEvent?) -> Bool {
        guard let event else { return false }
        // NSEvent.windowNumber can be 0 for responder-chain events that are not
        // actually bound to an NSWindow (notably some WebKit key paths).
        return event.window != nil || event.windowNumber > 0
    }

    func mainWindowContext(
        forShortcutEvent event: NSEvent?,
        debugSource: String = "unspecified"
    ) -> MainWindowContext? {
        guard let event else { return nil }

        if let eventWindow = event.window,
           let context = contextForMainTerminalWindow(eventWindow) {
            #if DEBUG
            logWorkspaceCreationRouting(
                phase: "choose",
                source: debugSource,
                reason: "event_window",
                event: event,
                chosenContext: context
            )
            #endif
            return context
        }

#if DEBUG
        if event.windowNumber > 0,
           let window = debugShortcutRoutingFocusedWindowOverrideForTesting.window,
           window.windowNumber == event.windowNumber,
           let context = contextForMainTerminalWindow(window) {
            logWorkspaceCreationRouting(
                phase: "choose",
                source: debugSource,
                reason: "debug_focused_window_number",
                event: event,
                chosenContext: context
            )
            return context
        }
#endif

        if event.windowNumber > 0,
           let numberedWindow = NSApp.window(withWindowNumber: event.windowNumber),
           let context = contextForMainTerminalWindow(numberedWindow) {
            #if DEBUG
            logWorkspaceCreationRouting(
                phase: "choose",
                source: debugSource,
                reason: "event_window_number",
                event: event,
                chosenContext: context
            )
            #endif
            return context
        }

        if event.windowNumber > 0,
           let context = mainWindowContexts.values.first(where: { candidate in
               let window = candidate.window ?? windowForMainWindowId(candidate.windowId)
               return window?.windowNumber == event.windowNumber
           }) {
            #if DEBUG
            logWorkspaceCreationRouting(
                phase: "choose",
                source: debugSource,
                reason: "event_window_number_scan",
                event: event,
                chosenContext: context
            )
            #endif
            return context
        }

        #if DEBUG
        logWorkspaceCreationRouting(
            phase: "choose",
            source: debugSource,
            reason: "event_context_not_found",
            event: event,
            chosenContext: nil
        )
        #endif
        return nil
    }

    func preferredMainWindowContextForShortcutRouting(event: NSEvent) -> MainWindowContext? {
        if let context = mainWindowContext(forShortcutEvent: event, debugSource: "shortcut.routing") {
            return context
        }

        if shortcutEventHasAddressableWindow(event) {
            if let eventWindow = resolvedShortcutEventWindow(event),
               cmdrWindowShouldOwnCloseShortcut(eventWindow) {
                // Auxiliary cmdr windows do not own a terminal tab manager. Let them fall back
                // to the active main terminal window so app shortcuts like Close Tab still route.
            } else {
#if DEBUG
                logWorkspaceCreationRouting(
                    phase: "choose",
                    source: "shortcut.routing",
                    reason: "event_context_required_no_fallback",
                    event: event,
                    chosenContext: nil
                )
#endif
                return nil
            }
        }

        if let keyWindow = shortcutRoutingKeyWindow,
           let context = contextForMainTerminalWindow(keyWindow) {
            return context
        }

        if let mainWindow = NSApp.mainWindow,
           let context = contextForMainTerminalWindow(mainWindow) {
            return context
        }

        if let activeManager = tabManager,
           let context = mainWindowContexts.values.first(where: { $0.tabManager === activeManager }) {
            return context
        }

        return mainWindowContexts.values.first
    }

    @discardableResult
    private func synchronizeShortcutRoutingContext(event: NSEvent) -> Bool {
        guard let context = preferredMainWindowContextForShortcutRouting(event: event) else {
#if DEBUG
            focusLog.append(
                "shortcut.route reason=no_context_no_fallback eventWin=\(event.windowNumber) keyCode=\(event.keyCode)"
            )
#endif
            return false
        }

        let alreadyActive =
            tabManager === context.tabManager
            && sidebarState === context.sidebarState
            && sidebarSelectionState === context.sidebarSelectionState
        if alreadyActive { return true }

        // Retire a stale active route before replacing it with a different
        // context, or workspace creation can no longer find it for cleanup.
        // A same-manager key event can arrive while its owner window is being
        // reindexed (including same-ID duplicate-window notifications); keep
        // that validated active owner until the event routing decision is
        // complete instead of pruning it as an unrelated orphan.
        if context.tabManager !== tabManager {
            pruneWindowlessActiveMainWindowContext()
        }
        if let window = context.window ?? windowForMainWindowId(context.windowId) {
            setActiveMainWindow(window)
        } else {
            tabManager = context.tabManager
            sidebarState = context.sidebarState
            sidebarSelectionState = context.sidebarSelectionState
            TerminalController.shared.setActiveTabManager(context.tabManager)
        }

#if DEBUG
        focusLog.append(
            "shortcut.route reason=sync activeTM=\(pointerString(tabManager)) chosen={\(summarizeContextForWorkspaceRouting(context))}"
        )
#endif
        return true
    }

    private func resolvedMainWindowSource(_ window: NSWindow?) -> NSWindow? {
        guard let window else { return nil }
        if isMainTerminalWindow(window) {
            return window
        }
        if let context = contextForMainWindow(window) ?? contextForMainTerminalWindow(window) {
            return resolvedWindow(for: context)
        }
        return nil
    }

    private func positionNewMainWindow(_ window: NSWindow, relativeTo sourceWindow: NSWindow) {
        let sourceFrame = sourceWindow.frame
        let sourceScreen = sourceWindow.screen
            ?? NSScreen.screens.first(where: { $0.frame.intersects(sourceFrame) })
        guard let visibleFrame = sourceScreen?.visibleFrame else {
            window.center()
            return
        }

        let cascadeOffset: CGFloat = 24
        let minimumWindowSize = NSSize(width: 460, height: CmdrMainWindow.minimumContentSize.height)
        var frame = window.frame
        frame.origin = NSPoint(
            x: sourceFrame.minX + cascadeOffset,
            y: sourceFrame.maxY - cascadeOffset - frame.height
        )
        window.setFrame(
            Self.clampFrame(
                frame,
                within: visibleFrame,
                minWidth: minimumWindowSize.width,
                minHeight: minimumWindowSize.height
            ),
            display: false
        )
    }

    @discardableResult
    func createMainWindow(
        initialWorkspaceTitle: String? = nil,
        initialWorkingDirectory: String? = nil,
        initialTerminalInput: String? = nil,
        sessionWindowSnapshot: SessionWindowSnapshot? = nil,
        preferredWindowId: UUID? = nil,
        shouldActivate: Bool = true,
        sourceWindow preferredSourceWindow: NSWindow? = nil,
        remapClosedPanelHistoryFromSessionSnapshot: Bool = true,
        excludingStableIdentitiesFromSessionSnapshot: Set<UUID> = [],
        excludingWorkspaceIdsFromSessionSnapshot: Set<UUID> = [],
        restoredSessionSnapshotHandler: (([[UUID: UUID]], TabManager) -> Void)? = nil
    ) -> UUID {
        let isRestoringSessionWindowSnapshot = sessionWindowSnapshot != nil
        if isRestoringSessionWindowSnapshot {
        }
        defer {
            if isRestoringSessionWindowSnapshot {
            }
        }

        reserveInitialSocketPathIfNeeded()
        let requestedWindowId = preferredWindowId ?? sessionWindowSnapshot?.windowId
        let windowId = availableWindowIdForNewMainWindow(preferredWindowId: requestedWindowId) ?? UUID()
        let tabManager = TabManager(
            initialWorkspaceTitle: initialWorkspaceTitle,
            initialWorkingDirectory: initialWorkingDirectory,
            initialTerminalInput: initialTerminalInput,
            autoWelcomeIfNeeded: initialTerminalInput == nil,
            // A plain launch or New Window starts as an empty window (Issue #2);
            // an initial workspace is only created when the caller explicitly
            // asked for one (working directory / terminal input / title), or when
            // a session snapshot is restored into the window.
            createInitialWorkspace: sessionWindowSnapshot == nil
                && (initialWorkingDirectory != nil
                    || initialTerminalInput != nil
                    || initialWorkspaceTitle != nil),
            workspaceCustomizationStore: self.tabManager?.workspaceCustomizationStore
                ?? WorkspaceCustomizationStore(defaults: .standard),
            nativeSSHConnectionBroker: TerminalController.shared.nativeSSHConnectionBroker,
            fileContentChangeCoordinator: self.tabManager?.fileContentChangeCoordinator
        )
        tabManager.windowId = windowId
        if let sessionWindowSnapshot {
            let restoredPanelIdsByWorkspaceIndex = tabManager.restoreSessionSnapshot(
                sessionWindowSnapshot.tabManager,
                remapClosedPanelHistory: remapClosedPanelHistoryFromSessionSnapshot,
                excludingStableIdentities: excludingStableIdentitiesFromSessionSnapshot,
                excludingWorkspaceIds: excludingWorkspaceIdsFromSessionSnapshot,
                deferBrowserPanels: true,
                workspaceCreateIdempotencyCache: TerminalController.shared.workspaceCreateIdempotencyCache
            )
            if let configFrames = sessionWindowSnapshot.configFrames {
                windowConfigFrames[windowId] = SessionConfigFrameRing(entries: configFrames)
            }
            if let originalWindowId = sessionWindowSnapshot.windowId,
               originalWindowId != windowId {
            }
            restoredSessionSnapshotHandler?(restoredPanelIdsByWorkspaceIndex, tabManager)
        }

        let sidebarWidth = SessionPersistencePolicy.sanitizedSidebarWidth(
            sessionWindowSnapshot?.sidebar.width
        )
#if DEBUG
        let shouldStartWithHiddenSidebarForTerminalViewportUITest =
            ProcessInfo.processInfo.environment["CMDR_UI_TEST_TERMINAL_VIEWPORT_HIDE_SIDEBAR"] == "1"
#else
        let shouldStartWithHiddenSidebarForTerminalViewportUITest = false
#endif
        let sidebarState = SidebarState(
            isVisible: shouldStartWithHiddenSidebarForTerminalViewportUITest
                ? false
                : (sessionWindowSnapshot?.sidebar.isVisible ?? true),
            persistedWidth: CGFloat(sidebarWidth)
        )
        let sidebarSelectionState = SidebarSelectionState(
            selection: sessionWindowSnapshot?.sidebar.selection.sidebarSelection ?? .tabs
        )

        // Seed the per-window Bonsplit tab-bar leading inset before ContentView first
        // renders. The initial workspace is created inside TabManager.init, at which
        // point there is no source workspace or prior window inset to inherit from, so
        // applyCreationChromeInheritance returns early and leaves the Bonsplit inset
        // at 0 — which is wrong in minimal mode with the sidebar collapsed, where the
        // native traffic lights need an 80pt reserved strip on the tab bar. Without
        // this seed, the first-frame layout can mispaint in the new window until
        // ContentView.onAppear eventually runs syncTrafficLightInset (#2737).
        let initialWorkspacesSidebarVisible = currentRightSidebarPlacement
            .effectiveWorkspacesSidebarVisible(requested: sidebarState.isVisible)
        let initialTabBarLeadingInset: CGFloat =
            (WorkspacePresentationModeSettings.isMinimal() && !initialWorkspacesSidebarVisible)
                ? MinimalModeTitlebarDebugSettings.trafficLightTabBarLeadingInset()
                : 0
        tabManager.syncWorkspaceTabBarLeadingInset(initialTabBarLeadingInset)
        let cmdrConfigStore = CmdrConfigStore()
        cmdrConfigStore.wireDirectoryTracking(tabManager: tabManager)
        cmdrConfigStore.loadAll()

        let root = ContentView(
            updateViewModel: updateViewModel,
            windowId: windowId
        )
            .environmentObject(tabManager)
            .environmentObject(sidebarState)
            .environmentObject(sidebarSelectionState)
            .environmentObject(cmdrConfigStore)
            .environment(\.sessionDragRegistry, sessionDragRegistry)
            // AppKit hosts this ContentView in its own NSHostingView, which does
            // not inherit the App scene's SwiftUI environment. Inject the
            // settings runtime so `@LiveSetting` can resolve the stores it
            // observes throughout the main window (e.g. the sidebar). The key is
            // optional, so a nil runtime just leaves reads at their seeded
            // catalog default.
            .environment(\.settingsRuntime, settingsRuntime)
            .cmdrFontMagnificationEnvironment()

        // Use the current key window's size for new windows so Cmd+Shift+N
        // creates a window matching the previous one's dimensions.
        let styleMask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        let sourceContext = preferredMainWindowContextForWorkspaceCreation(
            debugSource: "createMainWindow.initialGeometry"
        )
        let sourceWindow = resolvedMainWindowSource(preferredSourceWindow)
            ?? sourceContext.flatMap { resolvedWindow(for: $0) }
        let existingFrame = sourceWindow?.frame
        let shouldTemporarilyDisallowFullScreenTiling =
            MainWindowController.shouldTemporarilyDisallowFullscreenTiling(
                sourceWindow: sourceWindow,
                restoringSessionWindow: sessionWindowSnapshot != nil
            )
        let restoredFrame = resolvedWindowFrame(from: sessionWindowSnapshot)
        let persistedGeometryFrame = (restoredFrame == nil && sourceWindow == nil)
            ? resolvedPersistedWindowGeometryFrame()
            : nil
        let initialRect: NSRect
        if restoredFrame == nil, let existingFrame {
            // Convert frame rect to content rect so the new window matches the
            // source window's actual size (frame includes titlebar insets).
            initialRect = NSWindow.contentRect(forFrameRect: existingFrame, styleMask: styleMask)
        } else if let explicitInitialFrame = restoredFrame ?? persistedGeometryFrame {
            initialRect = NSWindow.contentRect(forFrameRect: explicitInitialFrame, styleMask: styleMask)
        } else {
            initialRect = CmdrMainWindow.defaultContentRect(styleMask: styleMask)
        }

        let window = CmdrMainWindow(
            contentRect: initialRect,
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        let minimumWindowSize = CmdrMainWindow.minimumContentSize
        window.minSize = minimumWindowSize
        window.contentMinSize = minimumWindowSize
        window.animationBehavior = .none
        window.title = ""
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // cmdr persists and restores main windows itself. Disable AppKit window
        // restoration so the OS cannot resurrect stale duplicate main windows.
        window.isRestorable = false
        configureCmdrMainWindowDragBehavior(window)
        let explicitInitialFrame = restoredFrame ?? persistedGeometryFrame
        if let explicitInitialFrame {
            window.setFrame(explicitInitialFrame, display: false)
        } else if let sourceWindow {
            positionNewMainWindow(window, relativeTo: sourceWindow)
        } else {
            window.center()
            // Cascade using the same algorithm as upstream Ghostty: seed from
            // the window's own top-left on the first call, then advance the
            // cascade point for each subsequent window.
            if mainWindowContexts.count >= 1 {
                lastCascadePoint = window.cascadeTopLeft(from: lastCascadePoint)
            } else {
                lastCascadePoint = window.cascadeTopLeft(from: NSPoint(x: window.frame.minX, y: window.frame.maxY))
            }
        }
        // cmdr owns pane focus/selection; AppKit's automatic key-view walk is
        // recursively traversed while a restored Bonsplit topology is mounted.
        // Suppress that walk only for the restore transaction; ordinary windows
        // retain AppKit's default key-view behavior.
        if isRestoringSessionWindowSnapshot {
            window.autorecalculatesKeyViewLoop = false
        }
        window.contentView = MainWindowHostingView(rootView: root)

        // Apply shared window styling.
        attachUpdateAccessory(to: window)
        applyWindowDecorations(to: window)

        // Keep a strong reference so the window isn't deallocated.
        let controller = MainWindowController(window: window)
        controller.onFrameRestorationCheckpoint = { [weak self] restoredWindow in self?.fitRestoredMainWindowFramesIfNeeded(windows: [restoredWindow]) }
        controller.onGeometryChanged = { [weak self] changedWindow in self?.handleMainWindowGeometryChange(changedWindow) }
        controller.shouldRetireZoomIntentForProgrammaticResize = { [weak self] _ in
            guard let self else { return false }
            // Capture suppression remains armed until a later persistence write.
            // Once both signatures have reconciled, ordinary active-app placement
            // owns the frame again even while that persistence firewall is armed.
            let displayReconcilePending =
                self.isScreenChangeCaptureSuppressed
                && (
                    self.screenChangeCaptureSuppressionSignature == nil
                    || self.didObserveUnknownVisibleFrameFitTopology
                )
            return NSApp.isActive
                && !self.isTerminatingApp
                && !self.isApplyingSessionRestore
                && !displayReconcilePending
        }
        if shouldTemporarilyDisallowFullScreenTiling {
            controller.disallowFullscreenTilingUntilPresentation()
        }
        controller.onClose = { [weak self, weak controller] closingWindow in
            guard let self, let controller else { return }
            guard let exactOwner = self.mainWindowOwnerIdentity(forExactWindow: closingWindow),
                  exactOwner.windowId == windowId else {
                // A rejected duplicate can share the stable identifier with the
                // surviving owner. It has no exact route, so it must not clean up
                // the surviving manager's remote sessions.
                self.mainWindowControllers.removeAll(where: { $0 === controller })
                return
            }
            let manager = exactOwner.tabManager
            self.mainWindowControllers.removeAll(where: { $0 === controller })
        }
        controller.shouldClose = { [weak self] candidateWindow in
            self?.handleMainTerminalWindowCloseRequest(
                candidateWindow,
                windowId: windowId,
                onCancel: nil
            ) ?? true
        }
        window.delegate = controller
        mainWindowControllers.append(controller)

        registerMainWindow(
            window,
            windowId: windowId,
            tabManager: tabManager,
            sidebarState: sidebarState,
            sidebarSelectionState: sidebarSelectionState,
            cmdrConfigStore: cmdrConfigStore
        )
        refreshCmdrConfigDiagnostics()
        restoreWindowDockSessionSnapshot(
            forWindowId: windowId,
            from: sessionWindowSnapshot,
            excludingStableIdentities: excludingStableIdentitiesFromSessionSnapshot,
            deferBrowserPanels: isRestoringSessionWindowSnapshot
        )
        if isRestoringSessionWindowSnapshot {
            window.autorecalculatesKeyViewLoop = true
            window.recalculateKeyViewLoop()
        }
        // The initial workspace predates its NSWindow attachment. Set the
        // native title before discovery so window-manager rules see its name.
        tabManager.refreshWindowTitle()
        publishCmdrWindowLifecycle(name: "window.created", windowId: windowId, origin: "create")
        installFileDropOverlay(on: window, tabManager: tabManager)
        if !shouldActivate || TerminalController.shouldSuppressSocketCommandActivation() {
            window.orderFront(nil)
            if shouldActivate, TerminalController.socketCommandAllowsInAppFocusMutations() {
                setActiveMainWindow(window)
            }
        } else {
            mainWindowVisibilityController.focus(
                window,
                reason: .createMainWindow,
                activation: .runningApplication([.activateAllWindows]),
                respectActivationSuppression: false
            )
        }
        if let explicitInitialFrame {
            window.setFrame(explicitInitialFrame, display: true)
#if DEBUG
            cmdrDebugLog(
                "mainWindow.initialFrameApplied source=\(restoredFrame == nil ? "persistedGeometry" : "sessionSnapshot") window=\(windowId.uuidString.prefix(8)) " +
                    "applied={\(nsRectLogDescription(window.frame))}"
            )
#endif
        }
#if DEBUG
        // Honor the shared dev-only default display (set via `cmdr window
        // default-display` or the Debug menu) so every dev build, any tag and
        // any launch path, opens on the chosen monitor. Focus-safe and a no-op
        // when unset. See DevWindowDisplayDefault.
        DevWindowDisplayDefault.applyToNewWindow(window)
#endif
        return windowId
    }

    @objc func checkForUpdates(_ sender: Any?) {}

    func checkForUpdatesInCustomUI() {}

    @objc func attemptUpdate(_ sender: Any?) {}


    func isCmdrCLIInstalledInPATH() -> Bool {
        CmdrCLIPathInstaller().isInstalled()
    }

    @objc func installCmdrCLIInPath(_ sender: Any?) {
        let installer = CmdrCLIPathInstaller()
        do {
            let outcome = try installer.install()
            var informativeText = String(localized: "cli.install.symlinkCreated", defaultValue: "Created symlink:\n\n\(outcome.destinationURL.path) -> \(outcome.sourceURL.path)")
            if outcome.usedAdministratorPrivileges {
                informativeText += "\n\n" + String(localized: "cli.install.adminRequired", defaultValue: "Administrator privileges were required to write to /usr/local/bin.")
            }
            presentCLIPathAlert(
                title: String(localized: "cli.installed", defaultValue: "cmdr CLI Installed"),
                informativeText: informativeText,
                style: .informational
            )
        } catch {
            presentCLIPathAlert(
                title: String(localized: "cli.installFailed", defaultValue: "Couldn't Install cmdr CLI"),
                informativeText: error.localizedDescription,
                style: .warning
            )
        }
    }

    @objc func uninstallCmdrCLIInPath(_ sender: Any?) {
        let installer = CmdrCLIPathInstaller()
        do {
            let outcome = try installer.uninstall()
            let prefix = outcome.removedExistingEntry
                ? String(localized: "cli.uninstall.removed", defaultValue: "Removed \(outcome.destinationURL.path).")
                : String(localized: "cli.uninstall.notFound", defaultValue: "No cmdr CLI symlink was found at \(outcome.destinationURL.path).")
            var informativeText = prefix
            if outcome.usedAdministratorPrivileges {
                informativeText += "\n\n" + String(localized: "cli.uninstall.adminRequired", defaultValue: "Administrator privileges were required to modify /usr/local/bin.")
            }
            presentCLIPathAlert(
                title: String(localized: "cli.uninstalled", defaultValue: "cmdr CLI Uninstalled"),
                informativeText: informativeText,
                style: .informational
            )
        } catch {
            presentCLIPathAlert(
                title: String(localized: "cli.uninstallFailed", defaultValue: "Couldn't Uninstall cmdr CLI"),
                informativeText: error.localizedDescription,
                style: .warning
            )
        }
    }

    private func presentCLIPathAlert(
        title: String,
        informativeText: String,
        style: NSAlert.Style
    ) {
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = title
        alert.informativeText = informativeText
        alert.addButton(withTitle: String(localized: "common.ok", defaultValue: "OK"))

        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            alert.beginSheetModal(for: window, completionHandler: nil)
        } else {
            _ = alert.runModal()
        }
    }

    @objc func restartSocketListener(_ sender: Any?) {
        guard tabManager != nil else {
            NSSound.beep()
            return
        }

        guard socketListenerConfigurationIfEnabled() != nil else {
            TerminalController.shared.stop(cleanupDiscoveryState: true)
            NSSound.beep()
            return
        }
        restartSocketListenerIfEnabled(source: "menu.command")
    }

    /// All open workspaces across every window, for the Sleepy Mode pet census
    /// (counts the coding agents the user currently has running).
    func openWorkspacesForPetCensus() -> [Workspace] {
        mainWindowContexts.values.flatMap { $0.tabManager.tabs }
    }

    private func setupMenuBarExtra() {}

    func toggleGlobalSearchPalette() {
        NSSound.beep()
    }

    private func installMenuBarVisibilityObserver() {
        guard menuBarVisibilityObserver == nil else { return }
        menuBarVisibilityObserver = NotificationCenter.default.addUserDefaultsObserver(object: nil) { [weak self] in
            Task { @MainActor [weak self] in
                self?.syncApplicationPresentationPreferences()
            }
        }
    }

    private func syncApplicationPresentationPreferences(defaults: UserDefaults = .standard) {
        MenuBarOnlySettings.normalizeLegacyStoredPreference(defaults: defaults)
        syncActivationPolicy(defaults: defaults)
        syncMenuBarExtraVisibility(defaults: defaults)
    }

    private func syncActivationPolicy(defaults: UserDefaults = .standard) {
        MenuBarOnlySettings.applyActivationPolicy(defaults: defaults)
    }

    private func syncMenuBarExtraVisibility(defaults: UserDefaults = .standard) {}

    // presentPreferencesWindow / openPreferencesWindow live in
    // Sources/App/AppDelegateSettingsPresentation.swift.

    func refreshMenuBarExtraForDebug() {}

    func openTaskManagerWindow() {
    }

    func captureMainWindowVisibilityRestoreTargetsForApplicationHide() {
        var windows = mainWindowsForVisibilityController()
        // A window can be in the recoverable ledger while its context is being
        // replaced. Keep that exact window in the application-hide capture so
        // an orderOut transition still participates in restore topology.
        for route in mainWindowLifecycleCoordinator.orphanedRoutes() {
            guard let window = route.window,
                  !windows.contains(where: { $0 === window }) else { continue }
            windows.append(window)
        }
        mainWindowVisibilityController.captureHiddenWindowRestoreTargets(windows: windows)
    }

    func mainWindowParticipatesInRestoreTopology(_ window: NSWindow) -> Bool {
        mainWindowVisibilityController.participatesInRestoreTopology(window)
    }

    func dismissMainWindowFromWindowChrome(_ window: NSWindow) {
        mainWindowVisibilityController.dismissWindows(windows: [window], reason: .titlebarDismiss)
    }

    func toggleApplicationVisibilityFromGlobalHotkey() {
        mainWindowVisibilityController.toggleApplicationVisibility(
            windows: mainWindowsForVisibilityController(),
            reason: .globalHotkey
        )
    }

    @discardableResult
    func activateMainWindowFromSocket() -> Bool {
        let window = preferredMainWindowForVisibilityActivation() ?? {
            let windowId = ensureInitialMainWindowIfNeeded(shouldActivate: false)
            return windowForMainWindowId(windowId)
        }()
        guard let window else { return false }
        return mainWindowVisibilityController.focus(
            window,
            reason: .socketActivate,
            activation: .runningApplication([.activateAllWindows]),
            respectActivationSuppression: false
        )
    }

    @discardableResult
    func focusWindowForAppActivation(
        _ window: NSWindow,
        reason: MainWindowVisibilityController.Reason
    ) -> Bool {
        mainWindowVisibilityController.focus(
            window,
            reason: reason,
            activation: .runningApplication([.activateAllWindows]),
            respectActivationSuppression: false
        )
    }

    private func preferredMainWindowForVisibilityActivation() -> NSWindow? {
        if let keyWindow = NSApp.keyWindow,
           isMainTerminalWindow(keyWindow) {
            return keyWindow
        }
        if let mainWindow = NSApp.mainWindow,
           isMainTerminalWindow(mainWindow) {
            return mainWindow
        }
        if let visibleContext = sortedMainWindowContextsForSessionSnapshot().first(where: { context in
            guard let window = resolvedWindow(for: context) else { return false }
            return window.isVisible && !window.isMiniaturized
        }) {
            return resolvedWindow(for: visibleContext)
        }
        return sortedMainWindowContextsForSessionSnapshot()
            .compactMap { resolvedWindow(for: $0) }
            .first
    }

    @MainActor
    func preferredMainWindowForSettingsPresentation() -> NSWindow? {
        preferredMainWindowForVisibilityActivation()
    }

    @discardableResult func showMainWindowFromMenuBar() -> NSWindow? {
        if let window = mainWindowVisibilityController.showApplicationWindows(
            windows: mainWindowsForVisibilityController(),
            reason: .menuBar
        ) {
            return window
        }

        let windowId = ensureInitialMainWindowIfNeeded(shouldActivate: false)
        guard let window = windowForMainWindowId(windowId) else {
            NSSound.beep()
            return nil
        }
        _ = mainWindowVisibilityController.focus(
            window,
            reason: .menuBar,
            respectActivationSuppression: false
        )
        return window
    }

    func mainWindowsForVisibilityController() -> [NSWindow] {
        var windows: [NSWindow] = []
        for context in sortedMainWindowContextsForSessionSnapshot() {
            guard let window = resolvedWindow(for: context) else { continue }
            if !windows.contains(where: { $0 === window }) {
                windows.append(window)
            }
        }
        // AppKit's SwiftUI WindowGroup briefly exposes an unregistered
        // bootstrap window with the bare `cmdr.main` identifier. It is
        // intentionally absent from this context-owned list so UI-test
        // recovery can create the real terminal window.
        return windows
    }

    func showNotificationsPopoverFromMenuBar() {}

    func toggleNotificationsPopover(animated: Bool = true, anchorView: NSView? = nil) {}

    @discardableResult
    func dismissNotificationsPopoverIfShown() -> Bool { false }

    func isNotificationsPopoverShown() -> Bool { false }

    @discardableResult
    func jumpToLatestUnread(
        excludingNotificationId excludedNotificationId: UUID? = nil,
        excludingWorkspaceId excludedWorkspaceId: UUID? = nil
    ) -> Bool { false }

    @discardableResult
    func toggleFocusedNotificationUnread(preferredWindow: NSWindow? = nil) -> Bool { false }

    @discardableResult
    func markFocusedNotificationAsOldestUnreadAndJumpToNextLatestUnread(preferredWindow: NSWindow? = nil) -> Bool { false }

    func attachUpdateAccessory(to window: NSWindow) {}

    @discardableResult
    func toggleRightSidebarInActiveMainWindow(preferredWindow: NSWindow? = nil) -> Bool { false }

    private func handleCycleWorkspaceStatusShortcut(preferredWindow: NSWindow?) -> Bool { false }

    private func sentryBreadcrumb(_ message: String, category: String, data: [String: Any] = [:]) {}

    private func handleCustomShortcut(event: NSEvent) -> Bool {
        guard event.type == .keyDown else {
            clearConfiguredShortcutChordState()
            return false
        }
        guard !KeyboardShortcutRecorderActivity.isAnyRecorderActive,
              !RecorderHostButton.isActivelyRecording else {
            clearConfiguredShortcutChordState()
            return false
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let chars = KeyboardLayout.normalizedCharacters(for: event)
        let normalizedFlags = flags.subtracting([.numericPad, .function, .capsLock])
        let hasControl = flags.contains(.control)
        let hasCommand = flags.contains(.command)
        let hasOption = flags.contains(.option)
        let isControlOnly = hasControl && !hasCommand && !hasOption
        let controlDChar = chars == "d" || event.characters == "\u{04}"
        let commandPaletteTargetWindow = commandPaletteWindowForShortcutEvent(event)
        let hasFocusedAddressBarInShortcutContext = false
        let globalSearchShortcut = KeyboardShortcutSettings.shortcut(for: .globalSearch)
        let matchesGlobalSearchShortcut = matchConfiguredShortcut(event: event, shortcut: globalSearchShortcut)

        // Fast path for normal typing and terminal navigation keys (for example Up-arrow
        // history): after command-palette/notification handling and browser omnibar
        // arrow navigation above, most plain key events have no app-level shortcut behavior.
        if shouldBypassPlainKeyShortcutRouting(event: event, normalizedFlags: normalizedFlags) {
            return false
        }

        if activeConfiguredShortcutChordPrefixForCurrentEvent == nil {
            let availableChordActions = currentConfiguredShortcutChordActions().filter { action in
                // Arm by the effective `when` clause (its shortcuts.when override or
                // the built-in context default), matching the keyDown gate, so a
                // `when`-broadened chord arms in its allowed context and a narrowed
                // one does not swallow its first stroke elsewhere (issue #5189).
                shortcutWhenClauseAllows(action: action, event: event)
            }
            if armConfiguredShortcutChordIfNeeded(event: event, actions: availableChordActions) {
                return true
            }
        }

        let configuredCmdrShortcutContext = preferredMainWindowContextForShortcutRouting(event: event)
        let configuredCmdrShortcutActions = configuredCmdrShortcutActions(for: configuredCmdrShortcutContext)

        if activeConfiguredShortcutChordPrefixForCurrentEvent == nil,
           armConfiguredShortcutChordIfNeeded(
               event: event,
               actions: [],
               shortcuts: configuredCmdrShortcutActions.compactMap(\.shortcut)
           ) {
            return true
        }

        // Focused browser web content owns document-editing command equivalents
        // (copy/cut/select-all/italic). Yield them so e.g. Cmd+I italicizes in web
        // writing apps (Notion, Google Docs, …) instead of opening Show
        // Notifications. This special-cases only the editing collision: the action
        // stays generally available, so non-colliding custom bindings (e.g.
        // Cmd+Shift+I) still open notifications from a browser pane. Gated to the
        // actual web view owning first responder — not just the browser being the
        // selected pane — so Cmd+I keeps working when the sidebar, address bar, or
        // other chrome holds focus, and to the no-active-chord case so a configured
        // chord whose second stroke is Cmd+I/C/X/A still completes (issue #6776).
        if activeConfiguredShortcutChordPrefixForCurrentEvent == nil,
           globalSearchShortcut.hasChord,
           globalSearchShortcutWhenClauseAllows(event: event),
           armConfiguredShortcutChordIfNeeded(event: event, actions: [], shortcuts: [globalSearchShortcut]) {
            return true
        }
        if matchesGlobalSearchShortcut {
            toggleGlobalSearchPalette()
            return true
        }
        if matchConfiguredShortcut(event: event, action: .commandPalette) {
            let targetWindow = commandPaletteTargetWindow ?? event.window ?? shortcutRoutingActiveWindow
            requestCommandPaletteCommands(preferredWindow: targetWindow, source: "shortcut.commandPalette")
            return true
        }
        if handleSavedLayoutShortcut(event) { return true }

        if !hasFocusedAddressBarInShortcutContext,
           matchConfiguredShortcut(event: event, action: .goToWorkspace) {
            let targetWindow = commandPaletteTargetWindow ?? event.window ?? shortcutRoutingActiveWindow
            requestCommandPaletteSwitcher(preferredWindow: targetWindow, source: "shortcut.goToWorkspace")
            return true
        }

        if matchConfiguredShortcut(event: event, action: .quit) {
            return handleQuitShortcutWarning()
        }
        if matchConfiguredShortcut(event: event, action: .openSettings) {
            openPreferencesWindow(debugSource: "shortcut.openSettings")
            return true
        }
        if matchConfiguredShortcut(event: event, action: .reloadConfiguration) {
            reloadConfiguration(source: "shortcut.reloadConfiguration")
            return true
        }

        if matchConfiguredShortcut(event: event, action: .toggleFullScreen) {
            guard let targetWindow = mainWindowForShortcutEvent(event) else {
                return false
            }
            targetWindow.toggleFullScreen(nil)
            return true
        }

        // Lock Screen is an app-level action, not a terminal command: it locks
        // through Apple's loginwindow (the same `SleepyPowerControls.lockMacNow()`
        // path Sleepy Mode uses) so a configured binding works whatever the
        // focused surface, including a TUI that would swallow the keystroke.
        // `type: "command"` actions cannot do this — they type into the terminal.
        if matchConfiguredShortcut(event: event, action: .lockScreen) {
            lockScreenNow()
            return true
        }

        if handleConfiguredCmdrShortcut(
            event: event,
            actions: configuredCmdrShortcutActions,
            context: configuredCmdrShortcutContext
        ) {
            return true
        }

        // Primary UI shortcuts
        if matchConfiguredShortcut(event: event, action: .toggleSidebar) {
            _ = toggleSidebarInActiveMainWindow(preferredWindow: mainWindowForShortcutEvent(event))
            return true
        }

        if matchConfiguredShortcut(event: event, action: .focusSidebar) {
            _ = focusSidebarForKeyboard(preferredWindow: mainWindowForShortcutEvent(event))
            return true
        }

        if matchConfiguredShortcut(event: event, action: .newTab) {
#if DEBUG
            cmdrDebugLog("shortcut.action name=newWorkspace \(debugShortcutRouteSnapshot(event: event))")
#endif
            performNewWorkspaceAction(
                event: event,
                debugSource: "shortcut.cmdN",
                localOnly: true
            )
            return true
        }

        if matchConfiguredShortcut(event: event, action: .newBrowserWorkspace) {
#if DEBUG
            cmdrDebugLog("shortcut.action name=newBrowserWorkspace \(debugShortcutRouteSnapshot(event: event))")
#endif
            performNewBrowserWorkspaceAction(event: event, debugSource: "shortcut.optCmdN")
            return true
        }

        if matchConfiguredShortcut(event: event, action: .newLocalWorkspace) {
#if DEBUG
            cmdrDebugLog("shortcut.action name=newLocalWorkspace \(debugShortcutRouteSnapshot(event: event))")
#endif
            performNewLocalWorkspaceAction(event: event, debugSource: "shortcut.ctrlOptCmdN")
            return true
        }

        if matchConfiguredShortcut(event: event, action: .newCloudWorkspace) {
#if DEBUG
            cmdrDebugLog("shortcut.action name=newCloudWorkspace \(debugShortcutRouteSnapshot(event: event))")
#endif
            return false
        }

        if matchConfiguredShortcut(event: event, action: .newCloudMachine) {
#if DEBUG
            cmdrDebugLog("shortcut.action name=newCloudMachine \(debugShortcutRouteSnapshot(event: event))")
#endif
            return false
        }

        // New Window: Cmd+Shift+N
        // Handled here instead of relying on SwiftUI's CommandGroup menu item because
        // after a browser panel has been shown, SwiftUI's menu dispatch can silently
        // consume the key equivalent without firing the action closure.
        if matchConfiguredShortcut(event: event, action: .newWindow) {
            openNewMainWindow(preferredWindow: mainWindowForShortcutEvent(event))
            return true
        }

        // Open Folder: Cmd+O
        // Handled here to prevent AppKit's default NSDocumentController from opening
        // the Documents folder when SwiftUI menu dispatch fails due to focus bugs.
        if matchConfiguredShortcut(event: event, action: .openFolder) {
            showOpenFolderPanel(preferredWindow: event.window)
            return true
        }

        // Check Show Notifications shortcut
        if matchConfiguredShortcut(event: event, action: .showNotifications) {
            toggleNotificationsPopover(animated: false, anchorView: nil)
            return true
        }

        if matchConfiguredShortcut(event: event, action: .openDiffViewer) {
            // Shares the command palette's diff-open path; targets the event window's
            // focused workspace and beeps if it can't be opened (matching the palette).
            let manager = activeTabManagerForCommands(preferredWindow: mainWindowForShortcutEvent(event))
            if !openDiffViewerForFocusedWorkspace(for: manager) {
                NSSound.beep()
            }
            return true
        }

        if matchConfiguredShortcut(event: event, action: .toggleRightSidebar) {
            // Escape AppKit's performKeyEquivalent animation context. Without
            // deferring the toggle, NSAnimationContext implicitly animates the
            // layout change.
            let preferredWindow = mainWindowForShortcutEvent(event) ?? event.window ?? shortcutRoutingActiveWindow
            DispatchQueue.main.async { [weak self, weak preferredWindow] in
                _ = self?.toggleRightSidebarInActiveMainWindow(preferredWindow: preferredWindow)
            }
            return true
        }

        if matchConfiguredShortcut(event: event, action: .focusRightSidebar) {
            let preferredWindow = mainWindowForShortcutEvent(event)
#if DEBUG
            let beforeResponder = shortcutRoutingFirstResponder(preferredWindow: preferredWindow)
            dlog(
                "rs.focus.toggle.shortcut.begin event=\(NSWindow.keyDescription(event)) " +
                "preferred={\(debugWindowToken(preferredWindow))} fr=\(beforeResponder.map { String(describing: type(of: $0)) } ?? "nil") " +
                "\(debugShortcutRouteSnapshot(event: event))"
            )
#endif
            let result = toggleRightSidebarKeyboardFocusInActiveMainWindow(preferredWindow: preferredWindow)
#if DEBUG
            let afterResponder = shortcutRoutingFirstResponder(preferredWindow: preferredWindow)
            dlog(
                "rs.focus.toggle.shortcut.end result=\(result ? 1 : 0) " +
                "preferred={\(debugWindowToken(preferredWindow))} fr=\(afterResponder.map { String(describing: type(of: $0)) } ?? "nil") " +
                "\(debugShortcutRouteSnapshot(event: event))"
            )
#endif
            return true
        }

        if matchConfiguredShortcut(event: event, action: .sendFeedback) {
            guard let targetContext = preferredMainWindowContextForShortcuts(event: event),
                  let targetWindow = targetContext.window ?? windowForMainWindowId(targetContext.windowId) else {
                return false
            }
            setActiveMainWindow(targetWindow)
            bringToFront(targetWindow)
            NotificationCenter.default.post(name: .feedbackComposerRequested, object: targetWindow)
            return true
        }

        // Check Jump to Unread shortcut
        if matchConfiguredShortcut(event: event, action: .jumpToUnread) {
#if DEBUG
            if ProcessInfo.processInfo.environment["CMDR_UI_TEST_JUMP_UNREAD_SETUP"] == "1" {
                writeJumpUnreadTestData(["jumpUnreadShortcutHandled": "1"])
            }
#endif
            jumpToLatestUnread()
            return true
        }

        if matchConfiguredShortcut(event: event, action: .jumpToLastPrompt) {
            jumpToLastPromptFromUserCommand()
            return true
        }

        if matchConfiguredShortcut(event: event, action: .toggleUnread) {
            toggleFocusedNotificationUnread(
                preferredWindow: mainWindowForShortcutEvent(event)
            )
            return true
        }

        if matchConfiguredShortcut(event: event, action: .markOldestUnreadAndJumpNext) {
            markFocusedNotificationAsOldestUnreadAndJumpToNextLatestUnread(
                preferredWindow: mainWindowForShortcutEvent(event)
            )
            return true
        }

        // Flash the currently focused panel so the user can visually confirm focus.
        if matchConfiguredShortcut(event: event, action: .triggerFlash) {
            if performFocusedDockShortcut(
                .triggerFlash,
                action: .triggerFlash,
                event: event
            ) {
                return true
            }
            let targetManager = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
            targetManager?.triggerFocusFlash()
            return true
        }

        if handleAdjacentNavigationShortcut(event: event) { return true }

        if matchConfiguredShortcut(event: event, action: .toggleTerminalCopyMode) {
            if performFocusedDockShortcut(
                .toggleTerminalCopyMode,
                action: .toggleTerminalCopyMode,
                event: event
            ) {
                return true
            }
            let handled = tabManager?.toggleFocusedTerminalCopyMode() ?? false
#if DEBUG
            cmdrDebugLog(
                "shortcut.action name=toggleTerminalCopyMode handled=\(handled ? 1 : 0) " +
                "\(debugShortcutRouteSnapshot(event: event))"
            )
#endif
            // Only consume when a focused terminal actually handled the toggle.
            // Otherwise allow the event to continue through the responder chain.
            return handled
        }

        if matchConfiguredShortcut(event: event, action: .focusTextBoxInput) {
            if performFocusedDockShortcut(
                .focusTextBoxInput,
                action: .focusTextBoxInput,
                event: event
            ) {
                return true
            }
            let routedManager = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
            let handled = routedManager?.focusFocusedTerminalTextBoxInputOrTerminal() ?? false
            return handled
        }

        if matchConfiguredShortcut(event: event, action: .attachTextBoxFile) {
            if performFocusedDockShortcut(
                .attachTextBoxFile,
                action: .attachTextBoxFile,
                event: event
            ) {
                return true
            }
            let routedManager = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
            let handled = routedManager?.attachFileToFocusedTerminalTextBoxInput() ?? false
            return handled
        }

        if matchConfiguredShortcut(event: event, action: .sendCtrlFToTerminal) {
            if performFocusedDockShortcut(
                .sendCtrlFToTerminal,
                action: .sendCtrlFToTerminal,
                event: event
            ) {
                return true
            }
            let routedManager = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
            let handled = routedManager?.sendCtrlFToFocusedTerminal() ?? false
#if DEBUG
            cmdrDebugLog(
                "shortcut.action name=sendCtrlFToTerminal handled=\(handled ? 1 : 0) " +
                "\(debugShortcutRouteSnapshot(event: event))"
            )
#endif
            // Only consume when a focused terminal actually received the chord.
            return handled
        }

        if matchConfiguredShortcut(event: event, action: .sizeTerminalToMyWindow) {
            let routedManager = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
            if routedManager?.sizeFocusedTerminalToMyWindow() != true {
                NSSound.beep()
            }
            return true
        }

        if matchConfiguredShortcut(event: event, action: .pasteLastScreenshot) {
            if performFocusedDockShortcut(
                .pasteLastScreenshot,
                action: .pasteLastScreenshot,
                event: event
            ) {
                return true
            }
            let routedManager = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
            if routedManager?.pasteLastScreenshotIntoFocusedTerminal() != true {
                NSSound.beep()
            }
            return true
        }

        if matchConfiguredShortcut(event: event, action: .clearScreenKeepScrollback) {
            if performFocusedDockShortcut(
                .clearScreenKeepScrollback,
                action: .clearScreenKeepScrollback,
                event: event
            ) {
                return true
            }
            let routedManager = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
            let handled = routedManager?.clearFocusedTerminalKeepingScrollback() ?? false
#if DEBUG
            cmdrDebugLog(
                "shortcut.action name=clearScreenKeepScrollback handled=\(handled ? 1 : 0) " +
                "\(debugShortcutRouteSnapshot(event: event))"
            )
#endif
            // Only consume when a focused terminal actually performed the clear.
            return handled
        }

        // Workspace navigation: Cmd+Ctrl+] / Cmd+Ctrl+[
        if matchConfiguredShortcut(event: event, action: .nextSidebarTab) {
            let routedManager = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
#if DEBUG
            let selected = routedManager?.selectedTabId.map { String($0.uuidString.prefix(5)) } ?? "nil"
            cmdrDebugLog(
                "ws.shortcut dir=next repeat=\(event.isARepeat ? 1 : 0) keyCode=\(event.keyCode) selected=\(selected)"
            )
#endif
            routedManager?.selectNextTab()
            return true
        }

        if matchConfiguredShortcut(event: event, action: .prevSidebarTab) {
            let routedManager = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
#if DEBUG
            let selected = routedManager?.selectedTabId.map { String($0.uuidString.prefix(5)) } ?? "nil"
            cmdrDebugLog(
                "ws.shortcut dir=prev repeat=\(event.isARepeat ? 1 : 0) keyCode=\(event.keyCode) selected=\(selected)"
            )
#endif
            routedManager?.selectPreviousTab()
            return true
        }

        if matchConfiguredShortcut(event: event, action: .nextSidebarTabInGroup) {
            let routedManager = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
#if DEBUG
            let selected = routedManager?.selectedTabId.map { String($0.uuidString.prefix(5)) } ?? "nil"
            cmdrDebugLog(
                "ws.shortcut dir=next scope=group repeat=\(event.isARepeat ? 1 : 0) keyCode=\(event.keyCode) selected=\(selected)"
            )
#endif
            routedManager?.selectNextTab(scope: .focusedGroupMembers)
            return true
        }

        if matchConfiguredShortcut(event: event, action: .prevSidebarTabInGroup) {
            let routedManager = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
#if DEBUG
            let selected = routedManager?.selectedTabId.map { String($0.uuidString.prefix(5)) } ?? "nil"
            cmdrDebugLog(
                "ws.shortcut dir=prev scope=group repeat=\(event.isARepeat ? 1 : 0) keyCode=\(event.keyCode) selected=\(selected)"
            )
#endif
            routedManager?.selectPreviousTab(scope: .focusedGroupMembers)
            return true
        }

        if matchConfiguredShortcut(event: event, action: .renameWorkspace) {
            return requestRenameWorkspaceViaCommandPalette(
                preferredWindow: commandPaletteTargetWindow ?? event.window ?? shortcutRoutingActiveWindow
            )
        }

        if matchConfiguredShortcut(event: event, action: .groupSelectedWorkspaces) {
            // Only consume the event when grouping actually happened; otherwise
            // fall through so the dispatcher reaches the later
            // `.toggleReactGrab` check (default ⌘⇧G collides with React Grab
            // and grouping returns false when no multi-selection exists).
            if handleGroupSelectedWorkspacesShortcut(
                preferredWindow: commandPaletteTargetWindow ?? event.window ?? shortcutRoutingActiveWindow
            ) {
                return true
            }
        }

        if matchConfiguredShortcut(event: event, action: .newWorkspaceGroup) {
            return createEmptyWorkspaceGroup(
                preferredWindow: commandPaletteTargetWindow ?? event.window ?? shortcutRoutingActiveWindow
            )
        }

        if matchConfiguredShortcut(event: event, action: .toggleFocusedWorkspaceGroupCollapsed) {
            // Only consume the event when the toggle actually fired (focused
            // workspace was in a group). Otherwise fall through so a rebinding
            // that shares this chord with another action still works.
            if handleToggleFocusedWorkspaceGroupCollapsedShortcut(
                preferredWindow: commandPaletteTargetWindow ?? event.window ?? shortcutRoutingActiveWindow
            ) {
                return true
            }
        }

        if matchConfiguredShortcut(event: event, action: .editWorkspaceDescription) {
#if DEBUG
            cmdrDebugLog(
                "shortcut.editWorkspaceDescription matched target={\(debugWindowToken(commandPaletteTargetWindow ?? event.window ?? shortcutRoutingActiveWindow))} " +
                "\(debugShortcutRouteSnapshot(event: event))"
            )
#endif
            return requestEditWorkspaceDescriptionViaCommandPalette(
                preferredWindow: commandPaletteTargetWindow ?? event.window ?? shortcutRoutingActiveWindow
            )
        }

        if matchConfiguredShortcut(event: event, action: .markWorkspaceDone) {
            return handleMarkWorkspaceDoneShortcut(preferredWindow: commandPaletteTargetWindow ?? event.window ?? shortcutRoutingActiveWindow)
        }

        if matchConfiguredShortcut(event: event, action: .cycleWorkspaceStatus) {
            return handleCycleWorkspaceStatusShortcut(preferredWindow: commandPaletteTargetWindow ?? event.window ?? shortcutRoutingActiveWindow)
        }

        if matchConfiguredShortcut(event: event, action: .closeOtherTabsInPane) {
            if let targetWindow = event.window ?? shortcutRoutingActiveWindow,
               targetWindow.identifier?.rawValue == "cmdr.settings" {
                targetWindow.performClose(nil)
            } else if performFocusedDockShortcut(
                .closeOtherTabsInPane,
                action: .closeOtherTabsInPane,
                event: event
            ) {
                return true
            } else {
                let targetWindow = event.window ?? shortcutRoutingActiveWindow
                if let terminalContext = focusedTerminalShortcutContext(preferredWindow: targetWindow) {
                    terminalContext.tabManager.closeOtherTabsInFocusedPaneWithConfirmation()
                } else {
                    tabManager?.closeOtherTabsInFocusedPaneWithConfirmation()
                }
            }
            return true
        }

        if matchConfiguredShortcut(event: event, action: .closeTab) {
            let routedManager = tabManagerForFocusedCloseShortcut(event: event)
            // Browser popup windows primarily intercept the configured Close Tab shortcut
            // in BrowserPopupPanel. This AppDelegate path is a fallback for cases where
            // AppKit routes the event through the global shortcut handler first.
            if let targetWindow = auxiliaryWindowForFocusedCloseShortcut(event: event) {
#if DEBUG
                let route = targetWindow.identifier?.rawValue == "cmdr.browser-popup" ? "browserPopup" : "auxWindow"
                cmdrDebugLog("shortcut.closeTab route=\(route)")
#endif
                targetWindow.performClose(nil)
                return true
            } else {
                if closeFocusedDockPanelForCommand(preferredWindow: mainWindowForFocusedCloseShortcut(event: event)) { return true }
                if let routedManager {
#if DEBUG
                    let selectedWorkspace = routedManager.selectedWorkspace
                    cmdrDebugLog(
                        "shortcut.closeTab route=workspaceModel workspace=\(selectedWorkspace?.id.uuidString.prefix(5) ?? "nil") " +
                        "panel=\(selectedWorkspace?.focusedPanelId?.uuidString.prefix(5) ?? "nil") " +
                        "selected=\(routedManager.selectedTabId?.uuidString.prefix(5) ?? "nil")"
                    )
#endif
                    routedManager.closeCurrentPanelWithConfirmation()
                } else {
#if DEBUG
                    cmdrDebugLog("shortcut.closeTab route=noManager")
#endif
                    return false
                }
            }
            return true
        }

        if matchConfiguredShortcut(event: event, action: .closeWorkspace) {
            tabManagerForFocusedCloseShortcut(event: event)?.closeCurrentWorkspaceWithConfirmation()
            return true
        }

        if matchConfiguredShortcut(event: event, action: .closeWindow) {
            guard let targetWindow = mainWindowForFocusedCloseShortcut(event: event) else {
                NSSound.beep()
                return true
            }
            _ = synchronizeActiveMainWindowContext(preferredWindow: targetWindow)
            closeWindowWithConfirmation(targetWindow)
            return true
        }

        if matchConfiguredShortcut(event: event, action: .renameTab) {
            if performFocusedDockShortcut(
                .renameSurface(
                    presentingWindow:
                        event.window ?? shortcutRoutingActiveWindow
                ),
                action: .renameTab,
                event: event
            ) {
                return true
            }
            let targetWindow = commandPaletteTargetWindow ?? event.window ?? shortcutRoutingActiveWindow
            requestCommandPaletteRenameTab(preferredWindow: targetWindow, source: "shortcut.renameTab")
            return true
        }

        // Numeric shortcuts for visible workspace rows (9 = last visible row).
        // Always consume the event when the digit matches to prevent Ghostty's
        // goto_tab fallback from creating a new window when the index is out of bounds.
        if let digit = routableNumberedConfiguredShortcutDigit(event: event, action: .selectWorkspaceByNumber) {
            if let manager = tabManagerForNumberedShortcut(event: event),
               let targetIndex = manager.selectWorkspaceByNumber(digit) {
#if DEBUG
                cmdrDebugLog(
                    "shortcut.action name=workspaceDigit digit=\(digit) targetIndex=\(targetIndex) manager=\(debugManagerToken(manager)) \(debugShortcutRouteSnapshot(event: event))"
                )
#endif
            }
            return true
        }

        // Numeric shortcuts for surfaces: focused pane in split layout,
        // workspace Canvas order in Canvas layout (9 = last).
        if let digit = routableNumberedConfiguredShortcutDigit(event: event, action: .selectSurfaceByNumber) {
            if performFocusedDockShortcut(
                .selectSurface(number: digit),
                action: .selectSurfaceByNumber,
                event: event
            ) {
                return true
            }
            let manager = tabManagerForNumberedShortcut(event: event)
            if digit == 9 {
                manager?.selectLastSurface()
            } else {
                manager?.selectSurface(at: digit - 1)
            }
            return true
        }

        if handlePaneNumberShortcut(event) { return true }
        // Pane focus navigation (defaults to Cmd+Option+Arrow, but can be customized to letter/number keys).
        if matchConfiguredDirectionalShortcut(
            event: event,
            action: .focusLeft,
            arrowGlyph: "←",
            arrowKeyCode: 123
        ) || matchesGhosttyGotoSplitFallback(event: event, route: .direction(.left)) {
            if performFocusedDockShortcut(
                .focusPane(.left),
                action: .focusLeft,
                event: event
            ) {
                return true
            }
            let routedTabs = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
            AppDelegate.moveMainAreaPaneFocus(.direction(.left), tabManager: routedTabs, window: shortcutRoutingKeyWindow)
#if DEBUG
            recordGotoSplitMoveIfNeeded(direction: .left)
#endif
            return true
        }
        if matchConfiguredDirectionalShortcut(
            event: event,
            action: .focusRight,
            arrowGlyph: "→",
            arrowKeyCode: 124
        ) || matchesGhosttyGotoSplitFallback(event: event, route: .direction(.right)) {
            if performFocusedDockShortcut(
                .focusPane(.right),
                action: .focusRight,
                event: event
            ) {
                return true
            }
            let routedTabs = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
            AppDelegate.moveMainAreaPaneFocus(.direction(.right), tabManager: routedTabs, window: shortcutRoutingKeyWindow)
#if DEBUG
            recordGotoSplitMoveIfNeeded(direction: .right)
#endif
            return true
        }
        if matchConfiguredDirectionalShortcut(
            event: event,
            action: .focusUp,
            arrowGlyph: "↑",
            arrowKeyCode: 126
        ) || matchesGhosttyGotoSplitFallback(event: event, route: .direction(.up)) {
            if performFocusedDockShortcut(
                .focusPane(.up),
                action: .focusUp,
                event: event
            ) {
                return true
            }
            let routedTabs = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
            AppDelegate.moveMainAreaPaneFocus(.direction(.up), tabManager: routedTabs, window: shortcutRoutingKeyWindow)
#if DEBUG
            recordGotoSplitMoveIfNeeded(direction: .up)
#endif
            return true
        }
        if matchConfiguredDirectionalShortcut(
            event: event,
            action: .focusDown,
            arrowGlyph: "↓",
            arrowKeyCode: 125
        ) || matchesGhosttyGotoSplitFallback(event: event, route: .direction(.down)) {
            if performFocusedDockShortcut(
                .focusPane(.down),
                action: .focusDown,
                event: event
            ) {
                return true
            }
            let routedTabs = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
            AppDelegate.moveMainAreaPaneFocus(.direction(.down), tabManager: routedTabs, window: shortcutRoutingKeyWindow)
#if DEBUG
            recordGotoSplitMoveIfNeeded(direction: .down)
#endif
            return true
        }

        // Pane focus cycling. `focusPreviousPane` / `focusNextPane` are the
        // cmdr-owned rebindable entries (default unbound). Ghostty's imported
        // goto_split:previous/next triggers (⌘[ / ⌘] in Ghostty's macOS
        // defaults) remain compatibility fallbacks that yield to any live
        // configured shortcut (matchesGhosttyGotoSplitFallback), so a bound
        // Focus Back/Forward keeps ⌘[ / ⌘] on global focus history.
        if matchConfiguredShortcut(event: event, action: .focusPreviousPane) ||
            matchesGhosttyGotoSplitFallback(event: event, route: .previous) {
            if performFocusedDockShortcut(
                .cyclePaneFocus(forward: false),
                action: .focusPreviousPane,
                event: event
            ) {
                return true
            }
            let routedTabs = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
            let moved = AppDelegate.moveMainAreaPaneFocus(.previous, tabManager: routedTabs, window: shortcutRoutingKeyWindow)
            return true
        }

        if matchConfiguredShortcut(event: event, action: .focusNextPane) ||
            matchesGhosttyGotoSplitFallback(event: event, route: .next) {
            if performFocusedDockShortcut(
                .cyclePaneFocus(forward: true),
                action: .focusNextPane,
                event: event
            ) {
                return true
            }
            let routedTabs = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
            let moved = AppDelegate.moveMainAreaPaneFocus(.next, tabManager: routedTabs, window: shortcutRoutingKeyWindow)
            return true
        }

        if matchConfiguredShortcut(event: event, action: .toggleSplitZoom) {
            if performFocusedDockShortcut(
                .togglePaneZoom,
                action: .toggleSplitZoom,
                event: event
            ) {
                return true
            }
            let routedManager = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
            performToggleSplitZoomShortcut(tabManager: routedManager)
#if DEBUG
            if routedManager?.selectedWorkspace?.layoutMode != .canvas {
                recordGotoSplitZoomIfNeeded(tabManager: routedManager)
            }
#endif
            return true
        }
        let workspaceTerminalFontSizeActions: [KeyboardShortcutSettings.Action] = [
            .increaseWorkspaceTerminalFontSize,
            .decreaseWorkspaceTerminalFontSize,
            .resetWorkspaceTerminalFontSize,
        ]
        let workspaceTerminalFontSizeAction = preferredMatchingShortcutAction(
            event: event,
            actions: workspaceTerminalFontSizeActions
        )
        let equalizeSplitsMatches = matchConfiguredShortcut(event: event, action: .equalizeSplits)
        // These defaults are new. If their stroke was already assigned to any
        // explicit action that has not consumed the event earlier, keep routing
        // so that action's existing handler below retains upgrade precedence.
        let matchingExplicitActionShouldPreemptFontSizeDefault =
            workspaceTerminalFontSizeAction.map {
                explicitShortcutOverrideShouldPreemptImplicitDefault(
                    event: event,
                    matchedAction: $0,
                    actionFamily: workspaceTerminalFontSizeActions
                )
            } ?? false
        // Equalize moved to a previously free default. Preserve an older
        // explicit binding on that stroke until the user explicitly assigns
        // equalize there too.
        let matchingExplicitActionShouldPreemptEqualizeDefault =
            equalizeSplitsMatches
            && explicitShortcutOverrideShouldPreemptImplicitDefault(
                event: event,
                matchedAction: .equalizeSplits,
                actionFamily: [.equalizeSplits]
            )
        if let workspaceTerminalFontSizeAction,
           !matchingExplicitActionShouldPreemptFontSizeDefault {
            let routedContext = preferredMainWindowContextForShortcutRouting(event: event)
            let routedTabs = routedContext?.tabManager ?? tabManager
            if let selectedWorkspace = routedTabs?.selectedWorkspace {
                let originatingSurface = resolvedShortcutEventWindow(event)?
                    .firstResponder
                    .cmdrStrictOwningGhosttyView()?
                    .terminalSurface
                let enqueueOutcome =
                    enqueueWorkspaceTerminalFontSizeChange(
                        workspaceTerminalFontSizeAction,
                        workspace: selectedWorkspace,
                        tabManager: routedTabs,
                        deferFlush: event.isARepeat
                    )
                switch enqueueOutcome {
                case .rejected:
                    NSSound.beep()
                case .acceptedMutation:
                    // The font mutation fans out across the workspace. Attribute
                    // the handled input only to the responder that originated it.
                    originatingSurface?.didReceiveExplicitInput()
                    originatingSurface?.didAcceptExplicitInput()
                case .consumedWithoutMutation:
                    break
                }
            }
            return true
        }
        if handlePaneSizingShortcut(event: event, equalize: equalizeSplitsMatches && !matchingExplicitActionShouldPreemptEqualizeDefault) {
            return true
        }
        // Configured split actions.
        if matchConfiguredShortcut(event: event, action: .splitRight) {
#if DEBUG
            cmdrDebugLog("shortcut.action name=splitRight \(debugShortcutRouteSnapshot(event: event))")
#endif
            // When the Dock owns keyboard focus, split the focused Dock pane
            // instead of the main area (checked before the transient-focus
            // suppression, which only guards main-terminal states).
            if routeSplitToFocusedDock(
                kind: .terminal,
                direction: .right,
                action: .splitRight,
                preferredWindow: event.window
            ) {
                return true
            }
            if shouldSuppressSplitShortcutForTransientTerminalFocusState(direction: .right) {
                return true
            }
            _ = performSplitShortcut(
                direction: .right,
                preferredWindow: event.window ?? shortcutRoutingActiveWindow
            )
            return true
        }

        if matchConfiguredShortcut(event: event, action: .splitDown) {
#if DEBUG
            cmdrDebugLog("shortcut.action name=splitDown \(debugShortcutRouteSnapshot(event: event))")
#endif
            if routeSplitToFocusedDock(
                kind: .terminal,
                direction: .down,
                action: .splitDown,
                preferredWindow: event.window
            ) {
                return true
            }
            if shouldSuppressSplitShortcutForTransientTerminalFocusState(direction: .down) {
                return true
            }
            _ = performSplitShortcut(
                direction: .down,
                preferredWindow: event.window ?? shortcutRoutingActiveWindow
            )
            return true
        }

        if matchConfiguredShortcut(event: event, action: .splitBrowserRight) {
#if DEBUG
            cmdrDebugLog("shortcut.action name=splitBrowserRight \(debugShortcutRouteSnapshot(event: event))")
#endif
            if routeSplitToFocusedDock(
                kind: .browser,
                direction: .right,
                action: .splitBrowserRight,
                preferredWindow: event.window
            ) {
                return true
            }
            return true
        }

        if matchConfiguredShortcut(event: event, action: .splitBrowserDown) {
#if DEBUG
            cmdrDebugLog("shortcut.action name=splitBrowserDown \(debugShortcutRouteSnapshot(event: event))")
#endif
            if routeSplitToFocusedDock(
                kind: .browser,
                direction: .down,
                action: .splitBrowserDown,
                preferredWindow: event.window
            ) {
                return true
            }
            return true
        }

        // Legacy Ctrl+Tab has no configurable action of its own. It
        // intentionally reuses nextSurface/prevSurface for Dock ownership so
        // both strokes follow the same routing classification.
        if matchesLegacyNextSurfaceShortcut(event: event) {
            if performFocusedDockShortcut(
                .selectNextSurface,
                action: .nextSurface,
                event: event
            ) {
                return true
            }
            (preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager)?.selectNextSurface()
            return true
        }
        if matchesLegacyPreviousSurfaceShortcut(event: event) {
            if performFocusedDockShortcut(
                .selectPreviousSurface,
                action: .prevSurface,
                event: event
            ) {
                return true
            }
            (preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager)?.selectPreviousSurface()
            return true
        }

        // New surface: Cmd+T
        if matchConfiguredShortcut(event: event, action: .newSurface) {
            if routeCreateToFocusedDock(
                .terminal,
                focusAddressBar: false,
                action: .newSurface,
                preferredWindow: event.window
            ) != nil {
                return true
            }
            tabManager?.newSurface()
            return true
        }

        // Open browser: Cmd+Shift+L
        if matchConfiguredShortcut(event: event, action: .openBrowser) {
            if routeCreateToFocusedDock(
                .browser,
                focusAddressBar: true,
                action: .openBrowser,
                preferredWindow: event.window
            ) != nil {
                return true
            }
            _ = openBrowserAndFocusAddressBar(insertAtEnd: true)
            return true
        }

        if matchConfiguredShortcut(event: event, action: .focusHistoryBack) {
            if performFocusedDockShortcut(
                .focusHistoryBack,
                action: .focusHistoryBack,
                event: event
            ) {
                return true
            }
            let routedManager = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
            if routedManager?.navigateBack() != true {
                NSSound.beep()
            }
            return true
        }

        if matchConfiguredShortcut(event: event, action: .focusHistoryForward) {
            if performFocusedDockShortcut(
                .focusHistoryForward,
                action: .focusHistoryForward,
                event: event
            ) {
                return true
            }
            let routedManager = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
            if routedManager?.navigateForward() != true {
                NSSound.beep()
            }
            return true
        }

        if matchConfiguredShortcut(event: event, action: .focusHistoryLast) {
            if performFocusedDockShortcut(
                .focusHistoryLast,
                action: .focusHistoryLast,
                event: event
            ) {
                return true
            }
            let routedManager = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
            if routedManager?.navigateToLastFocused() != true {
                NSSound.beep()
            }
            return true
        }


        if matchConfiguredShortcut(event: event, action: .findInDirectory) {
            return focusFileSearchInActiveMainWindow(preferredWindow: resolvedShortcutEventWindow(event))
        }

        if matchConfiguredShortcut(event: event, action: .findNext) {
            if performFocusedDockShortcut(
                .findNext,
                action: .findNext,
                event: event
            ) {
                return true
            }
            restoreFocusedMainPanelFocusForShortcut(event: event)
            tabManager?.findNext()
            return true
        }

        if matchConfiguredShortcut(event: event, action: .findPrevious) {
            if performFocusedDockShortcut(
                .findPrevious,
                action: .findPrevious,
                event: event
            ) {
                return true
            }
            restoreFocusedMainPanelFocusForShortcut(event: event)
            tabManager?.findPrevious()
            return true
        }

        if matchConfiguredShortcut(event: event, action: .hideFind) {
            if performFocusedDockShortcut(
                .hideFind,
                action: .hideFind,
                event: event
            ) {
                return true
            }
            restoreFocusedMainPanelFocusForShortcut(event: event)
            tabManager?.hideFind()
            return true
        }

        if matchConfiguredShortcut(event: event, action: .useSelectionForFind) {
            if performFocusedDockShortcut(
                .useSelectionForFind,
                action: .useSelectionForFind,
                event: event
            ) {
                return true
            }
            restoreFocusedMainPanelFocusForShortcut(event: event)
            tabManager?.searchSelection()
            return true
        }

        if matchConfiguredShortcut(event: event, action: .reopenPreviousSession) {
            if !reopenPreviousSession() {
                NSSound.beep()
            }
            return true
        }

        if matchConfiguredShortcut(event: event, action: .reopenClosedWorkspace) {
            let routedManager = preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
            _ = reopenMostRecentlyClosedWorkspace(preferredTabManager: routedManager)
            return true
        }

        return false
    }

    /// Runs a workspace terminal font size action from a non-keyboard
    /// entrypoint (command palette) through the same coordinator enqueue as
    /// the keyboard shortcut.
    ///
    /// - Returns: Whether a workspace resolved and the change was not rejected.
    @discardableResult
    func performWorkspaceTerminalFontSizeAction(
        _ action: KeyboardShortcutSettings.Action,
        preferredWindow: NSWindow? = nil
    ) -> Bool {
        let routedTabs = activeTabManagerForCommands(
            preferredWindow: preferredWindow ?? shortcutRoutingActiveWindow
        )
        guard let workspace = routedTabs?.selectedWorkspace else { return false }
        switch enqueueWorkspaceTerminalFontSizeChange(
            action,
            workspace: workspace,
            tabManager: routedTabs,
            deferFlush: false
        ) {
        case .rejected:
            return false
        case .acceptedMutation, .consumedWithoutMutation:
            return true
        }
    }

    private func enqueueWorkspaceTerminalFontSizeChange(
        _ action: KeyboardShortcutSettings.Action,
        workspace: Workspace,
        tabManager: TabManager?,
        deferFlush: Bool
    ) -> WorkspaceTerminalFontSizeShortcutOutcome {
        if action == .resetWorkspaceTerminalFontSize, deferFlush {
            return .consumedWithoutMutation
        }
        let change: WorkspaceTerminalFontSizeChange
        if action == .resetWorkspaceTerminalFontSize {
            change = .resetThen([])
        } else {
            let delta: Float32 =
                action == .increaseWorkspaceTerminalFontSize ? 1 : -1
            change = .relative([delta])
        }
        guard let tabManager,
              let context = mainWindowContext(for: tabManager) else {
            return .consumedWithoutMutation
        }
#if DEBUG
        if let override =
                context
                    .debugWorkspaceTerminalFontSizeEnqueueResultOverride {
            return override ? .acceptedMutation : .rejected
        }
#endif
        let accepted = context.workspaceTerminalFontSizeCoordinator.enqueue(
            change,
            workspaceId: workspace.id,
            deferFlush: deferFlush
        )
        return accepted ? .acceptedMutation : .rejected
    }


    func shouldSuppressSplitShortcutForTransientTerminalFocusState(
        direction: SplitDirection? = nil,
        tabManager preferredTabManager: TabManager? = nil
    ) -> Bool {
        let targetTabManager = preferredTabManager ?? tabManager
        guard let targetTabManager,
              let workspace = targetTabManager.selectedWorkspace,
              let terminalPanel = workspace.focusedTerminalInputTarget()?.panel else {
            return false
        }

        let hostedView = terminalPanel.hostedView
        let hostedSize = hostedView.bounds.size
        let hostedHiddenInHierarchy = hostedView.isHiddenOrHasHiddenAncestor
        let hostedAttachedToWindow = terminalPanel.surface.isViewInWindow
        let firstResponderIsWindow = shortcutRoutingKeyWindow?.firstResponder is NSWindow

        let shouldSuppress = shouldSuppressSplitShortcutForTransientTerminalFocusInputs(
            firstResponderIsWindow: firstResponderIsWindow,
            hostedSize: hostedSize,
            hostedHiddenInHierarchy: hostedHiddenInHierarchy,
            hostedAttachedToWindow: hostedAttachedToWindow
        )
        guard shouldSuppress else { return false }

        targetTabManager.reconcileFocusedPanelFromFirstResponderForKeyboard()

#if DEBUG
        let directionLabel = direction.map { String(describing: $0) } ?? "splitGeometry"
        let firstResponderType = shortcutRoutingKeyWindow?.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
        cmdrDebugLog(
            "split.shortcut suppressed dir=\(directionLabel) reason=transient_focus_state " +
            "fr=\(firstResponderType) hidden=\(hostedHiddenInHierarchy ? 1 : 0) " +
            "attached=\(hostedAttachedToWindow ? 1 : 0) " +
            "frame=\(String(format: "%.1fx%.1f", hostedSize.width, hostedSize.height))"
        )
#endif
        return true
    }

#if DEBUG
    private func logBrowserZoomShortcutTrace(
        stage: String,
        event: NSEvent,
        chars: String,
        flags: NSEvent.ModifierFlags,
        action: BrowserZoomShortcutAction?,
        handled: Bool? = nil
    ) {
        cmdrDebugLog("zoom.shortcut stage=\(stage) event=\(NSWindow.keyDescription(event))")
    }

    private func browserFocusStateSnapshot() -> String { "" }

    private func redactedDebugURL(_ url: URL?) -> String {
        guard let url else { return "nil" }
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return "<invalid>"
        }
        components.user = nil
        components.password = nil
        components.query = nil
        components.fragment = nil
        return components.string ?? "<redacted>"
    }
#endif

    @discardableResult
    func focusBrowserAddressBar(panelId: UUID) -> Bool {
        false
    }

    @discardableResult
    func openBrowserAndFocusAddressBar(url: URL? = nil, insertAtEnd: Bool = false) -> UUID? {
        nil
    }

    @discardableResult
    func openSidebarExtensionBrowser(from anchorView: NSView?, title: String) -> UUID? {
        nil
    }

    func focusedBrowserAddressBarPanelId() -> UUID? {
        nil
    }

    func clearBrowserAddressBarFocus(panelId: UUID, reason: String) {}

    func focusedBrowserAddressBarPanelIdForShortcutEvent(_ event: NSEvent) -> UUID? {
        nil
    }

    @discardableResult
    func requestBrowserAddressBarFocus(panelId: UUID) -> Bool {
        false
    }

    @discardableResult
    func performSplitShortcut(direction: SplitDirection, preferredWindow: NSWindow? = nil) -> Bool {
        let targetWindow = preferredWindow ?? shortcutRoutingActiveWindow
        let terminalContext = focusedTerminalShortcutContext(preferredWindow: targetWindow)
        _ = synchronizeActiveMainWindowContext(preferredWindow: targetWindow)

        let directionLabel: String
        switch direction {
        case .left: directionLabel = "left"
        case .right: directionLabel = "right"
        case .up: directionLabel = "up"
        case .down: directionLabel = "down"
        }

        #if DEBUG
        let keyWindow = shortcutRoutingKeyWindow
        let firstResponder = keyWindow?.firstResponder
        let firstResponderType = firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
        let firstResponderPtr = firstResponder.map { String(describing: Unmanaged.passUnretained($0).toOpaque()) } ?? "nil"
        let firstResponderWindow: Int = {
            if let v = firstResponder as? NSView {
                return v.window?.windowNumber ?? -1
            }
            if let w = firstResponder as? NSWindow {
                return w.windowNumber
            }
            return -1
        }()
        let splitContext = "keyWin=\(keyWindow?.windowNumber ?? -1) mainWin=\(NSApp.mainWindow?.windowNumber ?? -1) fr=\(firstResponderType)@\(firstResponderPtr) frWin=\(firstResponderWindow)"
        #endif

        let didCreateSplit: Bool = {
            if let terminalContext {
                return terminalContext.tabManager.createSplitOutcome(
                    tabId: terminalContext.workspaceId,
                    surfaceId: terminalContext.panelId,
                    direction: direction
                ).isAccepted
            }
            return tabManager?.createSplitOutcome(direction: direction).isAccepted ?? false
        }()
#if DEBUG
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            let keyWindow = self?.shortcutRoutingKeyWindow
            let firstResponder = keyWindow?.firstResponder
            let firstResponderType = firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
            let firstResponderPtr = firstResponder.map { String(describing: Unmanaged.passUnretained($0).toOpaque()) } ?? "nil"
            let firstResponderWindow: Int = {
                if let v = firstResponder as? NSView {
                    return v.window?.windowNumber ?? -1
                }
                if let w = firstResponder as? NSWindow {
                    return w.windowNumber
                }
                return -1
            }()
            let splitContext = "keyWin=\(keyWindow?.windowNumber ?? -1) mainWin=\(NSApp.mainWindow?.windowNumber ?? -1) fr=\(firstResponderType)@\(firstResponderPtr) frWin=\(firstResponderWindow)"
        }
        recordGotoSplitSplitIfNeeded(direction: direction)
#endif
        return didCreateSplit
    }

    /// Allow AppKit-backed browser surfaces (WKWebView) to route non-menu shortcuts
    /// through the same app-level shortcut handler used by the local key monitor.
    @discardableResult
    func handleBrowserSurfaceKeyEquivalent(_ event: NSEvent) -> Bool {
        handleConfiguredShortcutKeyEquivalent(event)
    }

    /// Route AppKit key-equivalent fallbacks through the same configured shortcut
    /// dispatcher as the local key monitor before any stale menu item can run.
    @discardableResult
    func handleConfiguredShortcutKeyEquivalent(_ event: NSEvent) -> Bool {
        handleCustomShortcut(event: event)
    }

    /// Route numbered workspace/surface key-equivalent fallbacks through the same
    /// app shortcut dispatcher before terminal-owned non-Command keys go to Ghostty.
    @discardableResult
    func handleRoutableNumberedShortcutKeyEquivalent(_ event: NSEvent) -> Bool {
        guard eventCouldMatchNumberedShortcutDigit(event) else {
            return false
        }
        guard routableNumberedConfiguredShortcutDigit(event: event, action: .selectWorkspaceByNumber) != nil ||
            routableNumberedConfiguredShortcutDigit(event: event, action: .selectSurfaceByNumber) != nil else {
            return false
        }
        return handleCustomShortcut(event: event)
    }

    /// WebKit can consume the configured Find shortcut as a browser find key equivalent before SwiftUI
    /// command actions run. Keep this pre-menu route narrow so normal menu-backed
    /// browser shortcuts such as New Workspace, Close Tab, and Reload Page still use AppKit.
    @discardableResult
    func handleBrowserSurfaceKeyEquivalentBeforeMainMenu(_ event: NSEvent) -> Bool {
        if matchConfiguredShortcut(event: event, action: .find) {
            if performFocusedDockShortcut(
                .startFind,
                action: .find,
                event: event
            ) {
                return true
            }
            let shortcutWindow = resolvedShortcutEventWindow(event)
            cmdrRememberFindSelectionBeforePanelFocusMove(tabManager: tabManager, window: shortcutWindow ?? shortcutRoutingKeyWindow); return performFindShortcutInActiveMainWindow(preferredWindow: shortcutWindow)
        }
        if matchConfiguredShortcut(event: event, action: .findInDirectory) {
            return focusFileSearchInActiveMainWindow(preferredWindow: resolvedShortcutEventWindow(event))
        }
        return false
    }

    @discardableResult
    func requestRenameWorkspaceViaCommandPalette(preferredWindow: NSWindow? = nil) -> Bool {
        let targetWindow = preferredWindow ?? shortcutRoutingActiveWindow
        requestCommandPaletteRenameWorkspace(
            preferredWindow: targetWindow,
            source: "shortcut.renameWorkspace"
        )
        return true
    }

    @discardableResult
    func handleToggleFocusedWorkspaceGroupCollapsedShortcut(preferredWindow: NSWindow? = nil) -> Bool {
        let targetWindow = preferredWindow ?? shortcutRoutingActiveWindow
        let resolvedTabManager: TabManager? = contextForMainWindow(targetWindow)?.tabManager ?? self.tabManager
        guard let tabManager = resolvedTabManager else { return false }
        guard let focusedId = tabManager.selectedTabId,
              let groupId = tabManager.tabs.first(where: { $0.id == focusedId })?.groupId else {
            // Don't consume the event when the focused workspace isn't in a
            // group — let the matched chord propagate (no React Grab
            // collision here, but stay consistent with the group-create
            // shortcut's fall-through policy).
            return false
        }
        tabManager.toggleWorkspaceGroupCollapsed(groupId: groupId)
        return true
    }

    @discardableResult
    func createEmptyWorkspaceGroup(tabManager explicitTabManager: TabManager? = nil, preferredWindow: NSWindow? = nil) -> Bool {
        let targetWindow = preferredWindow ?? shortcutRoutingActiveWindow
        let resolvedTabs: TabManager? = explicitTabManager ?? contextForMainWindow(targetWindow)?.tabManager ?? self.tabManager
        guard let tabs = resolvedTabs, tabs.selectedTab?.isRemoteTmuxMirror != true else { return false }
        return tabs.createWorkspaceGroup(name: "") != nil
    }

    @discardableResult
    func handleGroupSelectedWorkspacesShortcut(preferredWindow: NSWindow? = nil) -> Bool {
        // Resolve the TabManager for the preferred/key/main window first so
        // multi-window users get the group created in the window they were
        // looking at. Fall back to the app-level tabManager only if no window
        // context resolves.
        let targetWindow = preferredWindow ?? shortcutRoutingActiveWindow
        let resolvedTabManager: TabManager? = contextForMainWindow(targetWindow)?.tabManager ?? self.tabManager
        guard let tabManager = resolvedTabManager else { return false }
        let selectedSet = tabManager.sidebarSelectedWorkspaceIds
        // sidebarSelectedWorkspaceIds is a Set; sort by tabs[] order so the
        // anchor is placed before the first sidebar-visible selected workspace
        // (createWorkspaceGroup uses the first child to position the anchor).
        let orderedSelectedIds: [UUID] = selectedSet.isEmpty
            ? []
            : tabManager.tabs.compactMap { selectedSet.contains($0.id) ? $0.id : nil }
        // Only consume the shortcut when there's an explicit sidebar
        // multi-selection. Anything ≤ 1 falls through so ⌘⇧G keeps working as
        // React Grab's default in browser/terminal contexts. A single-tab
        // group can still be created via right-click → New Group from
        // Workspace. `sidebarSelectedWorkspaceIds` is normally synced to the
        // focused workspace (clearSidebarMultiSelection sets it to a
        // singleton after keyboard nav), so the singleton case must be
        // treated the same as "no selection."
        guard orderedSelectedIds.count >= 2 else { return false }
        let candidateIds: [UUID] = orderedSelectedIds
        // Match the workspace context-menu eligibility filter so the shortcut
        // doesn't silently create an anchor-only group when every selected
        // target is already an existing group's anchor.
        let existingAnchorIds = Set(tabManager.workspaceGroups.compactMap(\.liveAnchorWorkspaceId))
        let eligibleIds: [UUID] = candidateIds.filter { id in
            tabManager.tabs.contains(where: { $0.id == id }) && !existingAnchorIds.contains(id)
        }
        guard eligibleIds.count >= 2 else {
            // Don't consume the event — let it propagate to the next handler
            // (e.g. toggleReactGrab on the default Cmd+Shift+G binding) so
            // the user gets the next-best action instead of a dead key. The
            // shortcut contract is "multi-select then ⌘⇧G"; single-workspace
            // groups are only created from the right-click context menu, so
            // a 2-row sidebar selection where only one survives the
            // pinned/anchor filter should also fall through.
            return false
        }
        // No name prompt: TabManager auto-names ("Group N"). Rename via the
        // header context menu.
        tabManager.createWorkspaceGroup(name: "", childWorkspaceIds: eligibleIds)
        return true
    }

    @discardableResult
    func requestEditWorkspaceDescriptionViaCommandPalette(preferredWindow: NSWindow? = nil) -> Bool {
        let targetWindow = preferredWindow ?? shortcutRoutingActiveWindow
#if DEBUG
        cmdrDebugLog(
            "shortcut.editWorkspaceDescription request target={\(debugWindowToken(targetWindow))} " +
            "fr=\(targetWindow?.firstResponder.map { String(describing: type(of: $0)) } ?? "nil")"
        )
#endif
        requestCommandPaletteEditWorkspaceDescription(
            preferredWindow: targetWindow,
            source: "shortcut.editWorkspaceDescription"
        )
        return true
    }

#if DEBUG
    // Debug/test hook: allow socket-driven shortcut simulation to reuse the same shortcut routing
    // logic as the local NSEvent monitor, without relying on AppKit event monitor behavior for
    // synthetic NSEvents.
    func debugHandleCustomShortcut(event: NSEvent) -> Bool {
        handleCustomShortcut(event: event)
    }

    // Debug/test hook: mirrors local monitor routing (keyDown + keyUp lifecycle).
    func debugHandleShortcutMonitorEvent(event: NSEvent) -> Bool {
        if event.type == .systemDefined {
            return false
        }
        if event.type == .keyDown {
            return handleCustomShortcut(event: event)
        }
        return clearEscapeSuppressionForKeyUp(event: event, consumeIfSuppressed: true)
    }

    func debugMatchesConfiguredShortcut(
        event: NSEvent,
        action: KeyboardShortcutSettings.Action
    ) -> Bool {
        matchConfiguredShortcut(event: event, action: action)
    }

    func debugMarkCommandPaletteOpenPending(window: NSWindow) {
        markCommandPaletteOpenRequested(for: window)
    }

    @discardableResult
    func debugSetCommandPalettePendingOpenAge(window: NSWindow, age: TimeInterval) -> Bool {
        guard let windowId = mainWindowId(for: window) else { return false }
        commandPaletteWindowStore.setPendingOpenAge(
            windowId,
            now: ProcessInfo.processInfo.systemUptime,
            age: age
        )
        return true
    }

    // Test hook: remap a window context under a detached window key so direct
    // ObjectIdentifier(window) lookups fail and fallback logic is exercised.
    @discardableResult
    func debugInjectWindowContextKeyMismatch(windowId: UUID) -> Bool {
        guard let context = mainWindowContexts.values.first(where: { $0.windowId == windowId }),
              let window = context.window ?? windowForMainWindowId(windowId) else {
            return false
        }

        let detachedWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 16, height: 16),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        debugDetachedContextWindows.append(detachedWindow)

        guard mainWindowLifecycleCoordinator.reindex(
            context,
            lookupKey: ObjectIdentifier(detachedWindow)
        ) else {
            return false
        }
        context.window = window
        return true
    }
#endif

    private func findButton(in view: NSView, titled title: String) -> NSButton? {
        if let button = view as? NSButton, button.title == title {
            return button
        }
        for subview in view.subviews {
            if let found = findButton(in: subview, titled: title) {
                return found
            }
        }
        return nil
    }

    private func findStaticText(in view: NSView, equals text: String) -> Bool {
        if let field = view as? NSTextField, field.stringValue == text {
            return true
        }
        for subview in view.subviews {
            if findStaticText(in: subview, equals: text) {
                return true
            }
        }
        return false
    }

    @discardableResult
    func handleBrowserPopupCloseShortcutKeyEquivalent(event: NSEvent, popupWindow: NSWindow) -> Bool {
        guard event.type == .keyDown else {
            clearConfiguredShortcutChordState()
            return false
        }
        guard !KeyboardShortcutRecorderActivity.isAnyRecorderActive else {
            clearConfiguredShortcutChordState()
            return false
        }

        let configuredShortcutEventWindowNumber = configuredShortcutChordWindowNumber(for: event)
        if let pendingConfiguredShortcutChord,
           pendingConfiguredShortcutChord.windowNumber == configuredShortcutEventWindowNumber {
            activeConfiguredShortcutChordPrefixForCurrentEvent = pendingConfiguredShortcutChord.firstStroke
        } else {
            activeConfiguredShortcutChordPrefixForCurrentEvent = nil
        }
        pendingConfiguredShortcutChord = nil
        defer {
            activeConfiguredShortcutChordPrefixForCurrentEvent = nil
            clearShortcutEventFocusContextCache(for: event)
        }

        if matchConfiguredShortcut(event: event, action: .closeTab) {
#if DEBUG
            cmdrDebugLog("popup.panel.closeShortcut close")
#endif
            popupWindow.performClose(nil)
            return true
        }
        if activeConfiguredShortcutChordPrefixForCurrentEvent == nil,
           armConfiguredShortcutChordIfNeeded(event: event, actions: [.closeTab]) {
#if DEBUG
            cmdrDebugLog("popup.panel.closeShortcut armChord")
#endif
            return true
        }
        return false
    }

    private func matchConfiguredShortcut(event: NSEvent, shortcut: StoredShortcut) -> Bool {
        shortcutMatcher.matches(
            event: event,
            shortcut: shortcut,
            activeChordPrefix: activeConfiguredShortcutChordPrefixForCurrentEvent
        )
    }

    func matchConfiguredShortcut(event: NSEvent, action: KeyboardShortcutSettings.Action) -> Bool {
        if !shortcutWhenClauseAllows(action: action, event: event) { return false }
        return matchConfiguredShortcut(event: event, shortcut: KeyboardShortcutSettings.shortcut(for: action))
    }

    /// `shortcuts.when` gates opening Search; visible Search owns its toggle so
    /// the auxiliary popover's transient focus context cannot prevent dismissal.
    func globalSearchShortcutWhenClauseAllows(event: NSEvent) -> Bool {
        shortcutWhenClauseAllows(action: .globalSearch, event: event)
    }

    /// Whether `action`'s effective `when` clause (its `shortcuts.when` override,
    /// or its built-in context default) is satisfied by the event's focus state.
    /// Gates every focus-scoped shortcut, including the numbered workspace/surface
    /// handlers that previously ignored context (issue #5189).
    func shortcutWhenClauseAllows(action: KeyboardShortcutSettings.Action, event: NSEvent) -> Bool {
        let clause = KeyboardShortcutSettings.effectiveWhenClause(for: action)
        return clause.evaluate(shortcutWhenClauseContext(for: action, clause: clause, event: event))
    }

    /// Resolves a right-sidebar mode shortcut after applying the action's
    /// effective `when` clause.
    func rightSidebarModeShortcut(for event: NSEvent) -> RightSidebarMode? {
        let shortcutWindow = resolvedShortcutEventWindow(event) ?? event.window ?? shortcutRoutingActiveWindow
        if shortcutRoutingShouldBypassForPrintableOptionText(event: event),
           shortcutResponderHasMarkedText(shortcutWindow?.firstResponder) {
            return nil
        }
        return KeyboardShortcutSettingsObserver.shared.rightSidebarModeShortcutMatcher.modeShortcut(for: event) { [self] action in
            shortcutWhenClauseAllows(action: action, event: event)
        }
    }

    fileprivate func shouldForwardBrowserSurfaceShortcutToTerminal(_ event: NSEvent) -> Bool {
        return KeyboardShortcutSettings.Action.allCases.contains {
            $0.shortcutContext.forwardsMenuEquivalentToFocusedTerminal &&
                !$0.isBrowserContentShortcut &&
                matchConfiguredShortcut(event: event, shortcut: KeyboardShortcutSettings.shortcut(for: $0))
        }
    }

    private func numberedConfiguredShortcutDigit(
        event: NSEvent,
        action: KeyboardShortcutSettings.Action
    ) -> Int? {
        let shortcut = KeyboardShortcutSettings.shortcut(for: action)
        if let prefix = activeConfiguredShortcutChordPrefixForCurrentEvent {
            guard let secondStroke = shortcut.secondStroke,
                  shortcut.firstStroke == prefix else {
                return nil
            }
            return shortcutMatcher.numberedDigit(event: event, stroke: secondStroke)
        }
        return shortcutMatcher.numberedDigit(event: event, shortcut: shortcut)
    }

    func routableNumberedConfiguredShortcutDigit(
        event: NSEvent,
        action: KeyboardShortcutSettings.Action
    ) -> Int? {
        if let digit = numberedConfiguredShortcutDigit(event: event, action: action), shortcutWhenClauseAllows(action: action, event: event) { return digit }
        return nil
    }

    func tabManagerForNumberedShortcut(event: NSEvent) -> TabManager? {
        preferredMainWindowContextForShortcutRouting(event: event)?.tabManager ?? tabManager
    }

    func matchConfiguredDirectionalShortcut(
        event: NSEvent,
        action: KeyboardShortcutSettings.Action,
        arrowGlyph: String,
        arrowKeyCode: UInt16
    ) -> Bool {
        guard shortcutWhenClauseAllows(action: action, event: event) else {
            return false
        }
        let shortcut = KeyboardShortcutSettings.shortcut(for: action)
        guard !shortcut.isUnbound else { return false }
        if let prefix = activeConfiguredShortcutChordPrefixForCurrentEvent {
            guard let secondStroke = shortcut.secondStroke,
                  shortcut.firstStroke == prefix else {
                return false
            }
            return shortcutMatcher.matchesDirectional(
                event: event,
                stroke: secondStroke,
                arrowGlyph: arrowGlyph,
                arrowKeyCode: arrowKeyCode
            )
        }
        return shortcutMatcher.matchesDirectional(
            event: event,
            shortcut: shortcut,
            arrowGlyph: arrowGlyph,
            arrowKeyCode: arrowKeyCode
        )
    }

    func configuredShortcutChordWindowNumber(for event: NSEvent) -> Int? {
        if let window = mainWindowForShortcutEvent(event) {
            return window.windowNumber
        }
        if let window = event.window {
            return window.windowNumber
        }
        return event.windowNumber > 0 ? event.windowNumber : nil
    }

    func armConfiguredShortcutChordIfNeeded(
        event: NSEvent,
        actions: [KeyboardShortcutSettings.Action],
        shortcuts: [StoredShortcut] = []
    ) -> Bool {
        var seen = Set<StoredShortcut>()
        let configuredShortcuts = actions.map {
            KeyboardShortcutSettings.shortcut(for: $0)
        } + shortcuts
        for shortcut in configuredShortcuts {
            guard seen.insert(shortcut).inserted else { continue }
            guard shortcut.hasChord else { continue }
            if matchShortcutStroke(event: event, stroke: shortcut.firstStroke) {
                pendingConfiguredShortcutChord = PendingConfiguredShortcutChord(
                    firstStroke: shortcut.firstStroke,
                    windowNumber: configuredShortcutChordWindowNumber(for: event)
                )
                return true
            }
        }
        return false
    }

    func configuredCmdrShortcutActions(
        for context: MainWindowContext?
    ) -> [CmdrResolvedConfigAction] {
        context?.cmdrConfigStore?.shortcutActions() ?? []
    }

    private func handleConfiguredCmdrShortcut(
        event: NSEvent,
        actions: [CmdrResolvedConfigAction],
        context: MainWindowContext?
    ) -> Bool {
        for action in actions {
            guard let shortcut = action.shortcut,
                  matchConfiguredShortcut(event: event, shortcut: shortcut) else {
                continue
            }
            return executeConfiguredCmdrActionShortcut(
                action,
                event: event,
                context: context
            )
        }
        return false
    }

    private func executeConfiguredCmdrActionShortcut(
        _ action: CmdrResolvedConfigAction,
        event: NSEvent,
        context: MainWindowContext?
    ) -> Bool {
        guard let context else { return false }
        return executeConfiguredCmdrAction(
            action,
            context: context,
            preferredWindow: event.window ?? shortcutRoutingActiveWindow
        )
    }

    /// Public entry for the sidebar group `+` right-click context menu: runs a
    /// resolved configured action and, on success for "new workspace" style
    /// builtIns, joins the newly-created workspace to the given group.
    @discardableResult
    func runWorkspaceGroupConfiguredAction(
        _ action: CmdrResolvedConfigAction,
        tabManager: TabManager,
        groupId: UUID
    ) -> Bool {
        guard let context = mainWindowContexts.values.first(where: { $0.tabManager === tabManager }) else {
            return false
        }
        let anchorId = tabManager.workspaceGroups.first { $0.id == groupId }?.liveAnchorWorkspaceId
        let groupPlacement: WorkspaceGroupNewPlacement = {
            let cwd = anchorId.flatMap { id in
                tabManager.tabs.first(where: { $0.id == id })?.currentDirectory
            }
            let configured = context.cmdrConfigStore?.resolveWorkspaceGroupConfig(forCwd: cwd)?.newWorkspacePlacement
            return configured
                ?? UserDefaultsSettingsClient(defaults: .standard).value(for: SettingCatalog().workspaceGroups.newWorkspacePlacement)
        }()
        // Short-circuit the built-in `newWorkspace` action: it must go through
        // createWorkspaceInGroup so the new workspace inherits the anchor's
        // cwd and honors the group's configured placement, matching
        // the bare `+` button. The generic executor below uses addWorkspace()
        // which skips both behaviors.
        if case .builtIn(.newWorkspace) = action.action {
            return tabManager.createWorkspaceInGroup(
                groupId: groupId,
                placement: groupPlacement,
                referenceWorkspaceId: anchorId
            ) != nil
        }
        // Snapshot tab ids BEFORE the action fires so the onExecuted callback
        // (which runs after any confirmation/authorization flow completes) can
        // diff against the pre-action state and join the newly-created
        // workspace to the group. The previous post-call diff missed actions
        // gated on a first-run trust prompt because the workspace doesn't
        // exist until the user grants permission.
        let beforeIds = Set(tabManager.tabs.map(\.id))
        // Group menu actions should run as if the anchor were the active
        // workspace: the executor derives the new workspace's cwd from
        // `context.tabManager.selectedWorkspace`, and a group menu item is
        // conceptually scoped to the anchor's cwd (that's how it was matched
        // in `workspaceGroups.byCwd` in the first place). Temporarily switch
        // selection to the anchor for the duration of the action; if the user
        // had a different workspace focused before, restore it once the
        // action's onExecuted fires. Skipped when no action workspace was
        // created so we don't strand selection on the anchor.
        let previousSelectedId = tabManager.selectedTabId
        if let anchorId, anchorId != previousSelectedId,
           tabManager.tabs.contains(where: { $0.id == anchorId }) {
            tabManager.selectedTabId = anchorId
        }
        let onExecuted: () -> Void = { [weak tabManager, groupId, beforeIds, previousSelectedId, anchorId, groupPlacement, action] in
            guard let tabManager else { return }
            let afterIds = tabManager.tabs.map(\.id)
            var newlyCreatedId: UUID?
            for id in afterIds where !beforeIds.contains(id) {
                tabManager.addWorkspaceToGroup(
                    workspaceId: id,
                    groupId: groupId,
                    placement: groupPlacement,
                    referenceWorkspaceId: anchorId
                )
                newlyCreatedId = id
                break
            }
            // Restore the prior selection if the action didn't create a new
            // workspace (the gesture wasn't "go work in the new one") and
            // the previous selection still exists. When a new workspace was
            // created, leave it focused — that matches what the equivalent
            // bare `+` button does.
            if newlyCreatedId == nil,
               let previousSelectedId,
               previousSelectedId != tabManager.selectedTabId,
               tabManager.tabs.contains(where: { $0.id == previousSelectedId }) {
                tabManager.selectedTabId = previousSelectedId
            }
        }
        let didRun = executeConfiguredCmdrAction(
            action,
            context: context,
            preferredWindow: resolvedWindow(for: context),
            onExecuted: onExecuted
        )
        // executeConfiguredCmdrAction returns false when the action couldn't
        // start at all (unresolved action ref, missing target terminal, etc.).
        // In that case onExecuted will never fire, so restore the prior
        // selection here. The trust-prompt-cancelled window (action returns
        // true but the user later cancels) leaves selection on the anchor
        // until the user clicks something else; tradeoff documented at the
        // call site.
        if !didRun,
           let previousSelectedId,
           previousSelectedId != tabManager.selectedTabId,
           tabManager.tabs.contains(where: { $0.id == previousSelectedId }) {
            tabManager.selectedTabId = previousSelectedId
        }
        return didRun
    }

    func executeConfiguredCmdrAction(
        _ action: CmdrResolvedConfigAction,
        context: MainWindowContext,
        preferredWindow: NSWindow? = nil,
        onExecuted: (() -> Void)? = nil
    ) -> Bool {
        switch action.action {
        case .builtIn(let builtIn):
            switch builtIn {
            case .newWorkspace:
                guard context.tabManager.addWorkspaceIfActive() != nil else { return false }
                onExecuted?()
                return true
            case .newAgentChat:
                return false
            case .cloudVM, .newCloudWorkspace, .newCloudMachine, .mobileConnect, .newSimulator, .newBrowser:
                return false
            case .newTerminal:
                context.tabManager.newSurface()
                onExecuted?()
                return true
            case .splitRight:
                if shouldSuppressSplitShortcutForTransientTerminalFocusState(
                    direction: .right,
                    tabManager: context.tabManager
                ) {
                    return true
                }
                let didSplit = performSplitShortcut(
                    direction: .right,
                    preferredWindow: preferredWindow ?? shortcutRoutingActiveWindow
                )
                if didSplit { onExecuted?() }
                return didSplit
            case .splitDown:
                if shouldSuppressSplitShortcutForTransientTerminalFocusState(
                    direction: .down,
                    tabManager: context.tabManager
                ) {
                    return true
                }
                let didSplit = performSplitShortcut(
                    direction: .down,
                    preferredWindow: preferredWindow ?? shortcutRoutingActiveWindow
                )
                if didSplit { onExecuted?() }
                return didSplit
            case .copyWorkingDirectory, .copyProjectRoot, .copyScreen:
                guard let copyAction = builtIn.terminalCopyAction else { return false }
                let workspace = context.tabManager.selectedWorkspace
                guard workspace?.copyActionTerminal(panelId: workspace?.focusedPanelId) != nil else {
                    return false
                }
                TerminalCopyActionRunner.run(
                    copyAction,
                    workspace: workspace,
                    panelId: workspace?.focusedPanelId
                )
                onExecuted?()
                return true
            }
        case .command, .agent, .workspaceCommand, .workspace, .setting:
            guard let cmdrConfigStore = context.cmdrConfigStore else {
                return false
            }
            let rawCwd = context.tabManager.selectedWorkspace?.currentDirectory
            let baseCwd = (rawCwd?.isEmpty == false) ? rawCwd!
                : FileManager.default.homeDirectoryForCurrentUser.path
            return CmdrConfigExecutor.execute(
                action: action,
                commands: cmdrConfigStore.loadedCommands,
                commandSourcePaths: cmdrConfigStore.commandSourcePaths,
                tabManager: context.tabManager,
                baseCwd: baseCwd,
                globalConfigPath: cmdrConfigStore.globalConfigPath,
                settingPresets: cmdrConfigStore.settingPresets,
                presentingWindow: preferredWindow,
                onExecuted: onExecuted
            )
        case .actionReference:
            return false
        }
    }

    /// Match a shortcut stroke against an event, handling normal keys.
    func matchShortcutStroke(event: NSEvent, stroke: ShortcutStroke) -> Bool {
        shortcutMatcher.matches(event: event, stroke: stroke)
    }

    private func matchShortcut(event: NSEvent, shortcut: StoredShortcut) -> Bool {
        shortcutMatcher.matches(event: event, shortcut: shortcut)
    }

    fileprivate func shouldRouteGhosttyGotoSplitCycleShortcutToTerminal(_ event: NSEvent) -> Bool {
        matchesGhosttyGotoSplitFallback(event: event, route: .previous)
            || matchesGhosttyGotoSplitFallback(event: event, route: .next)
    }

    private func matchesKeyboardShortcutEvent(
        _ event: NSEvent,
        action: KeyboardShortcutSettings.Action,
        shortcut: StoredShortcut
    ) -> Bool {
        guard !shortcut.isUnbound else { return false }
        if action.usesNumberedDigitMatching {
            return numberedShortcutDigit(event: event, shortcut: shortcut) != nil
        }
        guard !shortcut.hasChord else { return false }
        return matchShortcut(event: event, shortcut: shortcut)
    }

    func shouldSuppressStaleCmdrMenuShortcut(event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        // While a Settings recorder is armed, every keystroke must reach it to be
        // captured — including a remapped-away default like the old ⌘1 the user is
        // trying to record. Suppressing the stale menu shortcut here would consume
        // that keystroke before `RecorderHostButton.performKeyEquivalent` sees it,
        // so stand down for both recorders (issue #5189).
        if KeyboardShortcutRecorderActivity.isAnyRecorderActive || RecorderHostButton.isActivelyRecording {
            return false
        }
        let keyWindow = shortcutRoutingKeyWindow
        if event.window is NSPanel || keyWindow is NSPanel || NSApp.modalWindow != nil || keyWindow?.attachedSheet != nil {
            return false
        }
        let flags = event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
            .subtracting([.numericPad, .function, .capsLock])
        guard flags.contains(.command) else { return false }

        let staleDefaultActions = KeyboardShortcutSettings.Action.allCases.filter { action in
            isMenuBackedShortcutAction(action) &&
                matchesKeyboardShortcutEvent(event, action: action, shortcut: action.defaultShortcut)
        }
        guard !staleDefaultActions.isEmpty else { return false }

        for action in staleDefaultActions {
            if currentShortcutMatchesKeyboardShortcutEvent(event, action: action) {
                return false
            }
        }

        if staleDefaultActions.contains(where: isCloseShortcutAction) {
            return true
        }

        for action in KeyboardShortcutSettings.Action.allCases where canCurrentShortcutPreventStaleMenuSuppression(action) {
            if currentShortcutMatchesKeyboardShortcutEvent(event, action: action) {
                return false
            }
        }
        return true
    }

    private func currentShortcutMatchesKeyboardShortcutEvent(
        _ event: NSEvent,
        action: KeyboardShortcutSettings.Action
    ) -> Bool {
        let currentShortcut = KeyboardShortcutSettings.shortcut(for: action)
        if action.usesNumberedDigitMatching {
            return numberedShortcutDigit(event: event, shortcut: currentShortcut) != nil
        }
        return matchesKeyboardShortcutEvent(event, action: action, shortcut: currentShortcut)
    }

    private func preferredMatchingShortcutAction(
        event: NSEvent,
        actions: [KeyboardShortcutSettings.Action]
    ) -> KeyboardShortcutSettings.Action? {
        let matchingActions = actions.filter {
            matchConfiguredShortcut(event: event, action: $0)
        }
        return matchingActions.first {
            KeyboardShortcutSettings.hasExplicitShortcutOverride(for: $0)
        } ?? matchingActions.first
    }

    private func explicitShortcutOverrideShouldPreemptImplicitDefault(
        event: NSEvent,
        matchedAction: KeyboardShortcutSettings.Action,
        actionFamily: [KeyboardShortcutSettings.Action]
    ) -> Bool {
        guard !KeyboardShortcutSettings.hasExplicitShortcutOverride(for: matchedAction) else {
            return false
        }
        return KeyboardShortcutSettings.Action.allCases.contains { action in
            guard !actionFamily.contains(action),
                  KeyboardShortcutSettings.hasExplicitShortcutOverride(for: action) else {
                return false
            }
            return matchConfiguredShortcut(event: event, action: action)
        }
    }

    private func canCurrentShortcutPreventStaleMenuSuppression(_ action: KeyboardShortcutSettings.Action) -> Bool {
        action != .fileExplorerOpenSelection && action != .fileExplorerOpenSelectionFinderAlias
    }

    private func isCloseShortcutAction(_ action: KeyboardShortcutSettings.Action) -> Bool {
        switch action {
        case .closeTab, .closeWorkspace, .closeWindow:
            return true
        default:
            return false
        }
    }

    private func numberedShortcutDigit(event: NSEvent, stroke: ShortcutStroke) -> Int? {
        shortcutMatcher.numberedDigit(event: event, stroke: stroke)
    }

    private func numberedShortcutDigit(event: NSEvent, shortcut: StoredShortcut) -> Int? {
        shortcutMatcher.numberedDigit(event: event, shortcut: shortcut)
    }

    private func eventCouldMatchNumberedShortcutDigit(_ event: NSEvent) -> Bool {
        shortcutMatcher.eventCouldMatchNumberedDigit(event)
    }

    func matchTabShortcut(event: NSEvent, shortcut: StoredShortcut) -> Bool {
        shortcutMatcher.matchesTab(event: event, shortcut: shortcut)
    }

    func matchDirectionalShortcut(
        event: NSEvent,
        shortcut: StoredShortcut,
        arrowGlyph: String,
        arrowKeyCode: UInt16
    ) -> Bool {
        shortcutMatcher.matchesDirectional(
            event: event,
            shortcut: shortcut,
            arrowGlyph: arrowGlyph,
            arrowKeyCode: arrowKeyCode
        )
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        // User-initiated update checks are always allowed; other items are unconditionally valid
        // (this preserves the prior UpdateController.validateMenuItem behavior).
        true
    }

    private func configureUserNotifications() {}

    private func disableNativeTabbingShortcut() {
        guard let menu = NSApp.mainMenu else { return }
        disableMenuItemShortcut(in: menu, action: #selector(NSWindow.toggleTabBar(_:)))
    }

    private func disableMenuItemShortcut(in menu: NSMenu, action: Selector) {
        for item in menu.items {
            if item.action == action {
                item.keyEquivalent = ""
                item.keyEquivalentModifierMask = []
                item.isEnabled = false
            }
            if let submenu = item.submenu {
                disableMenuItemShortcut(in: submenu, action: action)
            }
        }
    }

    private func ensureApplicationIcon() {
        let mode = AppIconSettings.resolvedMode()
        AppIconSettings.applyIcon(mode)
    }

    private func scheduleLaunchServicesBundleRegistration(
        bundleURL: URL = Bundle.main.bundleURL.standardizedFileURL,
        scheduler: @escaping (@escaping @Sendable () -> Void) -> Void = AppDelegate.enqueueLaunchServicesRegistrationWork,
        register: @escaping (CFURL) -> OSStatus = { url in
            LSRegisterURL(url, true)
        },
        breadcrumb: @escaping (_ message: String, _ data: [String: Any]) -> Void = { message, data in
            sentryBreadcrumb(message, category: "startup", data: data)
        }
    ) {
        let normalizedURL = bundleURL.standardizedFileURL
        breadcrumb("launchservices.register.schedule", [
            "bundlePath": normalizedURL.path
        ])

        scheduler {
            let startedAt = CFAbsoluteTimeGetCurrent()
            let registerStatus = register(normalizedURL as CFURL)
            let durationMs = Int(((CFAbsoluteTimeGetCurrent() - startedAt) * 1000).rounded())

            breadcrumb("launchservices.register.complete", [
                "bundlePath": normalizedURL.path,
                "status": Int(registerStatus),
                "durationMs": durationMs
            ])

            if registerStatus != noErr {
                NSLog("LaunchServices registration failed (status: \(registerStatus)) for \(normalizedURL.path)")
            }
        }
    }

#if DEBUG
    func scheduleLaunchServicesBundleRegistrationForTesting(
        bundleURL: URL,
        scheduler: @escaping (@escaping @Sendable () -> Void) -> Void,
        register: @escaping (CFURL) -> OSStatus,
        breadcrumb: @escaping (_ message: String, _ data: [String: Any]) -> Void = { _, _ in }
    ) {
        scheduleLaunchServicesBundleRegistration(
            bundleURL: bundleURL,
            scheduler: scheduler,
            register: register,
            breadcrumb: breadcrumb
        )
    }
#endif

    private func enforceSingleInstance() {
        guard let bundleId = Bundle.main.bundleIdentifier else {
            StartupBreadcrumbLog.append("singleInstance.enforce.skip", fields: ["reason": "missingBundleId"])
            return
        }
        let currentPid = ProcessInfo.processInfo.processIdentifier
        let environment = ProcessInfo.processInfo.environment
        var quitRequestedPids: [String] = []

        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleId) {
            guard app.processIdentifier != currentPid else { continue }
            guard Self.isDuplicateApplicationExecutable(
                app.executableURL,
                mainExecutableURL: Self.bundleExecutableURL(of: app)
            ) else { continue }
            switch SingleInstanceConflictPolicy(environment: environment).action(
                currentBundleURL: Bundle.main.bundleURL,
                existingBundleURL: app.bundleURL
            ) {
            case .yieldToExisting:
                // Another bundle sharing this id (a local Release build, a
                // tool-launched copy) must not kill the user's running app.
                // Exit without a session save: both share the snapshot file.
                StartupBreadcrumbLog.append(
                    "singleInstance.enforce.yield",
                    fields: [
                        "bundleIdentifier": bundleId,
                        "existingPid": String(app.processIdentifier),
                        "existingBundlePath": app.bundleURL?.path ?? "nil"
                    ]
                )
                NSLog(
                    "cmdr: another instance with bundle id %@ is running from %@; exiting instead of replacing it (set %@=1 to replace)",
                    bundleId,
                    app.bundleURL?.path ?? "an unknown path",
                    SingleInstanceConflictPolicy.allowReplacingEnvironmentKey
                )
                app.activate(options: [.activateAllWindows])
                // _exit: skip atexit handlers and static teardown while
                // Ghostty and Sentry threads are still running.
                _exit(0)
            case .replaceExisting:
                quitRequestedPids.append(String(app.processIdentifier))
                // Graceful quit first so the older instance saves its session;
                // force only if it is still running after the timeout.
                app.terminate()
                DispatchQueue.main.asyncAfter(
                    deadline: .now() + SingleInstanceConflictPolicy.gracefulTerminationTimeout
                ) {
                    if !app.isTerminated {
                        _ = app.forceTerminate()
                    }
                }
            }
        }
        StartupBreadcrumbLog.append(
            "singleInstance.enforce.complete",
            fields: [
                "bundleIdentifier": bundleId,
                "currentPid": String(currentPid),
                "quitRequestedPids": quitRequestedPids.joined(separator: ",")
            ]
        )
    }

    /// The main executable of the bundle `app` was registered with, if any.
    /// A helper that inherits cmdr's bundle identifier runs some other
    /// executable, so comparing against this rejects it without also
    /// rejecting a cmdr launched from a different bundle path.
    nonisolated private static func bundleExecutableURL(of app: NSRunningApplication) -> URL? {
        app.bundleURL.flatMap { Bundle(url: $0)?.executableURL }
    }

    /// Rejects helpers that inherit the application bundle identifier.
    nonisolated static func isDuplicateApplicationExecutable(
        _ executableURL: URL?,
        mainExecutableURL: URL?
    ) -> Bool {
        guard let executableURL, let mainExecutableURL else { return false }
        return executableURL.standardizedFileURL.resolvingSymlinksInPath() ==
            mainExecutableURL.standardizedFileURL.resolvingSymlinksInPath()
    }

    private func observeDuplicateLaunches() {
        guard let bundleId = Bundle.main.bundleIdentifier else {
            StartupBreadcrumbLog.append("singleInstance.observe.skip", fields: ["reason": "missingBundleId"])
            return
        }
        let currentPid = ProcessInfo.processInfo.processIdentifier
        StartupBreadcrumbLog.append(
            "singleInstance.observe.install",
            fields: [
                "bundleIdentifier": bundleId,
                "currentPid": String(currentPid)
            ]
        )

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard self != nil else { return }
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            guard app.bundleIdentifier == bundleId, app.processIdentifier != currentPid else { return }
            guard Self.isDuplicateApplicationExecutable(
                app.executableURL,
                mainExecutableURL: Self.bundleExecutableURL(of: app)
            ) else {
                return
            }
            // Leave same-bundle launches to the incoming process. It yields to
            // this instance by default and can replace it only with the
            // explicit reload override.
            if let launchedBundleURL = app.bundleURL,
               SingleInstanceConflictPolicy.isSameBundle(launchedBundleURL, Bundle.main.bundleURL) {
                StartupBreadcrumbLog.append(
                    "singleInstance.observe.sameBundleLaunch",
                    fields: ["duplicatePid": String(app.processIdentifier)]
                )
                return
            }

            StartupBreadcrumbLog.append(
                "singleInstance.observe.terminateDuplicate",
                fields: [
                    "duplicatePid": String(app.processIdentifier),
                    "duplicateBundleIdentifier": app.bundleIdentifier ?? "nil"
                ]
            )
            app.terminate()
            if !app.isTerminated {
                _ = app.forceTerminate()
            }
            NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        }
    }

    /// Installs window focus routing and returns the registrations to its lifecycle owner.
    @discardableResult
    func installMainWindowKeyObserver() -> [NSObjectProtocol] {
        guard windowKeyObservers.isEmpty else { return windowKeyObservers }
        let center = NotificationCenter.default
        windowKeyObservers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                self?.handleCmdrWindowBecameKey(note)
            }
        })
        windowKeyObservers.append(center.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                self?.handleCmdrWindowResignedKey(note)
            }
        })
        return windowKeyObservers
    }

    @MainActor
    func browserFindBarIsVisible(for webView: AnyObject) -> Bool { false }

    func isBrowserFocusModeActive(for webView: AnyObject) -> Bool { false }

    func handleBrowserFocusModeKeyEvent(_ event: NSEvent, webView: AnyObject, window: NSWindow) -> Bool { false }

    func browserFocusModeContextMenuState(for webView: AnyObject) -> (isActive: Bool, canToggle: Bool) {
        (false, false)
    }

    @discardableResult
    func toggleBrowserFocusModeFromContextMenu(for webView: AnyObject) -> Bool { false }

    private func activateMainWindowContext(_ context: MainWindowContext?) {
        let priorOwner = tabManager
        guard let context else {
            tabManager = nil
            sidebarState = nil
            sidebarSelectionState = nil
            TerminalController.shared.setActiveTabManager(nil)
            if let priorOwner {
                finalizeRejectedMainWindowRegistrationIfUnowned(priorOwner)
            }
            return
        }
        tabManager = context.tabManager
        sidebarState = context.sidebarState
        sidebarSelectionState = context.sidebarSelectionState
        TerminalController.shared.setActiveTabManager(context.tabManager)
        if let priorOwner, priorOwner !== context.tabManager {
            finalizeRejectedMainWindowRegistrationIfUnowned(priorOwner)
        }
    }

    func setActiveMainWindow(_ window: NSWindow) {
        guard let context = senderRelativeMainWindowContext(for: window) else { return }
#if DEBUG
        let beforeManagerToken = debugManagerToken(tabManager)
#endif
        activateMainWindowContext(context)
#if DEBUG
        cmdrDebugLog(
            "mainWindow.active window={\(debugWindowToken(window))} context={\(debugContextToken(context))} beforeMgr=\(beforeManagerToken) afterMgr=\(debugManagerToken(tabManager)) \(debugShortcutRouteSnapshot())"
        )
#endif
    }

    private func handleMainTerminalWindowShouldClose(
        _ candidateWindow: NSWindow,
        onCancel: (() -> Void)?
    ) -> Bool {
        let closeAlreadyConfirmed = isMainWindowClosePreconfirmed(candidateWindow)
#if DEBUG
        mainWindowShouldCloseObserverForTesting?(candidateWindow, closeAlreadyConfirmed)
#endif
        // XCTest has no UI for the warn-before-quit dialog and would either block
        // on runModal or have NSApp.terminate kill the test process.
        if isRunningUnderXCTest(ProcessInfo.processInfo.environment) { return true }
        guard !isTerminatingApp else { return true }

        // AppKit may deliver windowShouldClose again after the close has already
        // committed and the exact window has relinquished its route. Never let
        // that stale callback stand in for the surviving owner.
        guard !hasCommittedMainWindowClose(candidateWindow) else { return true }

        let authoritativeRoutes = mainWindowSessionPersistenceRoutes()
        guard authoritativeRoutes.count == 1,
              authoritativeRoutes[0].window === candidateWindow else {
            return true
        }

        // The user already accepted a close dialog for this window, so that
        // answer covers the quit it turns into. Asking again would show two
        // dialogs for one action.
        if closeAlreadyConfirmed {
            isQuitWarningConfirmed = true
            Self.requestApplicationTermination()
            return false
        }

        // Use the same quit policy as Cmd+Q and app termination. When the
        // policy shows the dialog, Cancel still restores the exited shell.
        _ = handleQuitShortcutWarning(onCancel: onCancel)
        return false
    }

    private func handleMainTerminalWindowCloseRequest(
        _ candidateWindow: NSWindow,
        windowId: UUID,
        onCancel: (() -> Void)?
    ) -> Bool {
        let cancellationAction: (() -> Void)? = onCancel.map { action in
            { [weak self] in
                self?.handleCancelledMainTerminalWindowClose(windowId: windowId)
                action()
            }
        }
        let shouldClose = handleMainTerminalWindowShouldClose(
            candidateWindow,
            onCancel: cancellationAction
        )
        if !shouldClose, onCancel == nil {
            handleCancelledMainTerminalWindowClose(windowId: windowId)
        }
        return shouldClose
    }

    private func handleCancelledMainTerminalWindowClose(windowId: UUID) {
        closedWindowHistorySuppressedWindowIds.remove(windowId)
        // A cancelled close must not leave an explicit kill-on-close marker for
        // a later window or app close. A confirmed quit keeps the marker so
        // applicationWillTerminate kills the remote session before exit.
    }

    func unregisterMainWindow(_ window: NSWindow) {
        _ = commitMainWindowClose(window)
    }

    func hasCommittedMainWindowClose(_ window: NSWindow) -> Bool {
        mainWindowVisibilityController.hasCommittedClose(for: window)
    }

    @discardableResult
    func commitMainWindowClose(_ window: NSWindow) -> Bool {
        // Tombstone the exact AppKit identity before touching route state. A
        // stale duplicate carrying the same identifier must never close the
        // surviving owner.
        mainWindowVisibilityController.commitClose(window)
        if let context = mainWindowContext(forExactWindowIdentity: window) {
            return commitMainWindowClose(context: context, window: window)
        }
        guard let windowId = mainWindowId(from: window),
              let route = recoverableMainWindowRoute(windowId: windowId),
              route.window === window,
              NSApp.windows.contains(where: { $0 === window }),
              let manager = route.tabManager else {
            return false
        }
        return commitMainWindowClose(
            windowId: windowId,
            tabManager: manager,
            context: nil,
            window: window
        )
    }

    @discardableResult
    private func commitMainWindowClose(
        context: MainWindowContext,
        window: NSWindow?
    ) -> Bool {
        commitMainWindowClose(
            windowId: context.windowId,
            tabManager: context.tabManager,
            context: context,
            window: window
        )
    }

    @discardableResult
    private func commitMainWindowClose(
        windowId: UUID,
        tabManager closingTabManager: TabManager,
        context: MainWindowContext?,
        window: NSWindow?
    ) -> Bool {
        let recoverableRoute: RecoverableMainWindowRoute?
        if let context {
            guard mainWindowContexts.values.contains(where: { $0 === context }) else {
                return false
            }
            recoverableRoute = nil
        } else {
            guard let route = recoverableMainWindowRoute(windowId: windowId),
                  route.tabManager === closingTabManager else {
                return false
            }
            recoverableRoute = route
        }

        if let window {
            let frame = window.frame
            lastCascadePoint = NSPoint(x: frame.minX, y: frame.maxY)
        }
        let closingWindowIsCrashDiagnostic: Bool
        if let context {
            closingWindowIsCrashDiagnostic = closeWindowSnapshotPruningCrashDiagnostics(
                for: context,
                includeScrollback: false
            ).isCrashDiagnostic
        } else if let recoverableRoute,
                  let sidebarSnapshot = sessionSidebarSnapshot(for: recoverableRoute) {
            closingWindowIsCrashDiagnostic = closeWindowSnapshotPruningCrashDiagnostics(
                windowId: windowId,
                tabManager: closingTabManager,
                window: window,
                sidebarSnapshot: sidebarSnapshot,
                includeScrollback: false
            ).isCrashDiagnostic
        } else {
            closingWindowIsCrashDiagnostic = false
        }

        if !closingWindowIsCrashDiagnostic {
            if let context {
                recordClosedWindowHistoryIfNeeded(for: context)
            } else if let recoverableRoute,
                      let sidebarSnapshot = sessionSidebarSnapshot(for: recoverableRoute) {
                recordClosedWindowHistoryIfNeeded(
                    windowId: windowId,
                    tabManager: closingTabManager,
                    window: window,
                    sidebarSnapshot: sidebarSnapshot
                )
            }
        } else {
            closedWindowHistorySuppressedWindowIds.remove(windowId)
        }

        if !isTerminatingApp, let window {
            captureWindowConfigFrame(window, reason: "windowClose")
            persistWindowGeometry(from: window)
        }
        if let context {
            if let exactWindow = window ?? context.window {
                guard unregisterMainWindowContext(for: exactWindow) != nil else {
                    return false
                }
            } else {
                // A context can outlive its AppKit window during SwiftUI scene
                // replacement. Move it through the coordinator's orphan phase
                // so the same authoritative close path can retire it.
                saveWorkspaceActionTasks.removeValue(forKey: windowId)?.cancel()
                guard transitionMainWindowContextToOrphaned(context),
                      let route = recoverableMainWindowRoute(windowId: windowId),
                      route.tabManager === closingTabManager else {
                    return false
                }
                forgetRecoverableMainWindowRoute(windowId: windowId)
                notifyMainWindowContextsDidChange()
            }
        } else {
            forgetRecoverableMainWindowRoute(windowId: windowId)
            notifyMainWindowContextsDidChange()
        }

        let closingWorkspaces = Array(closingTabManager.tabs)
        let closingWorkspaceIds = closingWorkspaces.map(\.id)
        closingTabManager.finalizeAllWorkspacesForWindowClose()
        closingTabManager.window = nil
        windowConfigFrames.removeValue(forKey: windowId)
        publishCmdrWindowLifecycle(name: "window.closed", windowId: windowId, origin: "appkit_close")
        commandPaletteWindowStore.removeWindow(windowId)

        let closingManagerOwnsCallerRouting =
            tabManager === closingTabManager
            || TerminalController.shared.activeTabManagerForCallerNotification() === closingTabManager
        if closingManagerOwnsCallerRouting {
            let nextContext: MainWindowContext? = {
                if let keyWindow = shortcutRoutingKeyWindow,
                   let ctx = contextForMainTerminalWindow(keyWindow, reindex: false) {
                    return ctx
                }
                return mainWindowContexts.values.first
            }()
            activateMainWindowContext(nextContext)
        }

        retireRecoverableMainWindowRoutesWithoutRegisteredTerminalSurfaces(
            reason: "window.finalization"
        )
        if Self.shouldPersistSnapshotOnWindowUnregister(isTerminatingApp: isTerminatingApp) {
            saveSessionSnapshotAfterLoadingProcessDetectedIndexes(
                includeScrollback: false,
                removeWhenEmpty: closingWindowIsCrashDiagnostic,
                preserveManualRestoreBackupOnMissingPrimary: closingWindowIsCrashDiagnostic
            )
        }
        return true
    }

    private func closeWindowSnapshotPruningCrashDiagnostics(
        for route: MainWindowRouteSnapshot,
        includeScrollback: Bool
    ) -> (snapshot: SessionWindowSnapshot?, isCrashDiagnostic: Bool) {
        let windowSnapshot = sessionWindowSnapshot(
            for: route,
            includeScrollback: includeScrollback
        )
        let pruned = SessionPersistencePolicy.pruningCmdrCrashDiagnosticWindows(
            from: AppSessionSnapshot(
                version: SessionSnapshotSchema.currentVersion,
                createdAt: Date().timeIntervalSince1970,
                windows: [windowSnapshot]
            )
        )
        return (
            pruned.snapshot?.windows.first,
            pruned.removedAny && pruned.snapshot == nil
        )
    }

    private func closeWindowSnapshotPruningCrashDiagnostics(
        for context: MainWindowContext,
        includeScrollback: Bool
    ) -> (snapshot: SessionWindowSnapshot?, isCrashDiagnostic: Bool) {
        closeWindowSnapshotPruningCrashDiagnostics(
            windowId: context.windowId,
            tabManager: context.tabManager,
            window: context.window ?? windowForMainWindowId(context.windowId),
            sidebarSnapshot: sessionSidebarSnapshot(for: context),
            includeScrollback: includeScrollback
        )
    }

    private func closeWindowSnapshotPruningCrashDiagnostics(
        windowId: UUID,
        tabManager: TabManager,
        window: NSWindow?,
        sidebarSnapshot: SessionSidebarSnapshot,
        includeScrollback: Bool
    ) -> (snapshot: SessionWindowSnapshot?, isCrashDiagnostic: Bool) {
        let windowSnapshot = sessionWindowSnapshot(
            windowId: windowId,
            tabManager: tabManager,
            window: window,
            sidebarSnapshot: sidebarSnapshot,
            includeScrollback: includeScrollback
        )
        let pruned = SessionPersistencePolicy.pruningCmdrCrashDiagnosticWindows(
            from: AppSessionSnapshot(
                version: SessionSnapshotSchema.currentVersion,
                createdAt: Date().timeIntervalSince1970,
                windows: [windowSnapshot]
            )
        )
        return (
            pruned.snapshot?.windows.first,
            pruned.removedAny && pruned.snapshot == nil
        )
    }

    private func recordClosedWindowHistoryIfNeeded(for route: MainWindowRouteSnapshot) {
        _ = closedWindowHistorySuppressedWindowIds.remove(route.windowId)
    }

    private func recordClosedWindowHistoryIfNeeded(for context: MainWindowContext) {
        _ = closedWindowHistorySuppressedWindowIds.remove(context.windowId)
    }

    private func recordClosedWindowHistoryIfNeeded(
        windowId: UUID,
        tabManager: TabManager,
        window: NSWindow?,
        sidebarSnapshot: SessionSidebarSnapshot
    ) {
        _ = closedWindowHistorySuppressedWindowIds.remove(windowId)
    }

#if DEBUG
    func suppressClosedWindowHistoryForTesting(windowId: UUID) {
        closedWindowHistorySuppressedWindowIds.insert(windowId)
    }

    func recordClosedWindowHistoryForTesting(windowId: UUID) {
        guard let context = mainWindowContexts.values.first(where: { $0.windowId == windowId }) else { return }
        recordClosedWindowHistoryIfNeeded(for: registeredMainWindowRouteSnapshot(for: context))
    }

    func isClosedWindowHistorySuppressedForTesting(windowId: UUID) -> Bool {
        closedWindowHistorySuppressedWindowIds.contains(windowId)
    }
#endif

    func isMainTerminalWindow(_ window: NSWindow) -> Bool {
        if mainWindowContexts[ObjectIdentifier(window)] != nil {
            return true
        }
        guard let raw = window.identifier?.rawValue else { return false }
        return raw == "cmdr.main" || raw.hasPrefix("cmdr.main.")
    }

    private func workspaceForMainActor(tabId: UUID) -> Workspace? {
        tabManagerFor(tabId: tabId)?.tabs.first(where: { $0.id == tabId })
    }

    /// Returns the `Workspace` that owns `tabId`, if any.
    @MainActor
    func workspaceFor(tabId: UUID) -> Workspace? {
        workspaceForMainActor(tabId: tabId)
    }

    func closeMainWindowContainingTabId(
        _ tabId: UUID,
        recordHistory: Bool = true,
        closeAlreadyConfirmed: Bool = false,
        onCancelled: (() -> Void)? = nil
    ) {
#if DEBUG
        closeMainWindowContainingTabIdObserverForTesting?(tabId, recordHistory)
#endif
        func closeOwnedRoute(
            windowId: UUID,
            exactWindow: NSWindow?,
            commitWindowlessClose: () -> Bool
        ) {
            if !recordHistory {
                closedWindowHistorySuppressedWindowIds.insert(windowId)
            }
            if let exactWindow,
               NSApp.windows.contains(where: { $0 === exactWindow }) {
                var vetoed = false
                withPreconfirmedMainWindowClose(closeAlreadyConfirmed ? exactWindow : nil) {
                    if let onCancelled,
                       !handleMainTerminalWindowCloseRequest(
                           exactWindow,
                           windowId: windowId,
                           onCancel: onCancelled
                       ) {
                        vetoed = true
                        return
                    }
                    exactWindow.performClose(nil)
                }
                if vetoed { return }
                if !recordHistory,
                   !hasCommittedMainWindowClose(exactWindow) {
                    closedWindowHistorySuppressedWindowIds.remove(windowId)
                }
                return
            }
            let didCommit = commitWindowlessClose()
            if !didCommit, !recordHistory {
                closedWindowHistorySuppressedWindowIds.remove(windowId)
            }
        }

        if let context = contextContainingTabId(tabId) {
            closeOwnedRoute(
                windowId: context.windowId,
                exactWindow: context.window,
                commitWindowlessClose: {
                    commitMainWindowClose(context: context, window: nil)
                }
            )
            return
        }
        guard let route = recoverableMainWindowRouteContainingTabId(tabId),
              let manager = route.tabManager else {
            return
        }
        closeOwnedRoute(
            windowId: route.windowId,
            exactWindow: route.window,
            commitWindowlessClose: {
                commitMainWindowClose(
                    windowId: route.windowId,
                    tabManager: manager,
                    context: nil,
                    window: nil
                )
            }
        )
    }

    @discardableResult
    @MainActor
    func openTerminalNotification(_ notification: Any) -> Bool {
        false
    }

    @discardableResult
    @MainActor
    func performTerminalNotificationClickAction(_ action: Any) -> Bool {
        false
    }

#if DEBUG
    func recordJumpUnreadFocusFromModelIfNeeded(
        tabManager: TabManager,
        tabId: UUID,
        expectedSurfaceId: UUID?
    ) {
        let env = ProcessInfo.processInfo.environment
        guard env["CMDR_UI_TEST_JUMP_UNREAD_SETUP"] == "1" else { return }
        guard let expectedSurfaceId else { return }

        // Ensure the expectation is armed even if the view doesn't become first responder.
        armJumpUnreadFocusRecord(tabId: tabId, surfaceId: expectedSurfaceId)

        if tabManager.selectedTabId == tabId,
           tabManager.focusedSurfaceId(for: tabId) == expectedSurfaceId {
            recordJumpUnreadFocusIfExpected(tabId: tabId, surfaceId: expectedSurfaceId)
        }
    }
#endif

    func tabTitle(for tabId: UUID) -> String? {
        if let context = contextContainingTabId(tabId) {
            return context.tabManager.tabs.first(where: { $0.id == tabId })?.title
        }
        return tabManager?.tabs.first(where: { $0.id == tabId })?.title
    }

    func bringToFront(
        _ window: NSWindow,
        reason: MainWindowVisibilityController.Reason = .focusMainWindow
    ) {
        _ = mainWindowVisibilityController.focus(window, reason: reason)
    }

#if DEBUG
    func recordMultiWindowNotificationOpenFailureIfNeeded(
        tabId: UUID,
        surfaceId: UUID?,
        notificationId: UUID?,
        reason: String
    ) {}

#endif

}

#if DEBUG
private var cmdrFirstResponderGuardCurrentEventOverride: NSEvent?
private var cmdrFirstResponderGuardHitViewOverride: NSView?
#endif
private var cmdrFirstResponderGuardCurrentEventContext: NSEvent?
private var cmdrFirstResponderGuardHitViewContext: NSView?
private var cmdrFirstResponderGuardContextWindowNumber: Int?



private extension NSApplication {
    @objc func cmdr_accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if Thread.isMainThread, let cache = AppDelegate.shared?.accessibilityWindowCache {
            switch cache.resolve(
                attribute: attribute,
                application: self
            ) {
            case .handled(let value):
                return value
            case .passthrough:
                break
            }
        }

        return cmdr_accessibilityAttributeValue(attribute)
    }

    @objc func cmdr_applicationSendEvent(_ event: NSEvent) {
        // WebKit sends a key no page handled back through here, to the key
        // window. For a key browser automation typed into a tab that is the
        // user's window: its terminal would get the text and its menus the
        // Command shortcuts. The page already received the key.
#if DEBUG
        let typingTimingStart = event.type == .keyDown ? CmdrTypingTiming.start() : nil
        let phaseTotalStart = event.type == .keyDown ? ProcessInfo.processInfo.systemUptime : 0
        if event.type == .keyDown {
            CmdrTypingTiming.logEventDelay(path: "app.sendEvent", event: event)
        }
        defer {
            if event.type == .keyDown {
                let totalMs = (ProcessInfo.processInfo.systemUptime - phaseTotalStart) * 1000.0
                CmdrTypingTiming.logBreakdown(
                    path: "app.sendEvent.phase",
                    totalMs: totalMs,
                    event: event,
                    thresholdMs: 1.0,
                    parts: [("dispatchMs", totalMs)]
                )
                CmdrTypingTiming.logDuration(
                    path: "app.sendEvent",
                    startedAt: typingTimingStart,
                    event: event
                )
            }
        }
#endif
        if event.type == .leftMouseDown,
           AppDelegate.shared?.handleMinimalModeTitlebarDoubleClickMouseDown(event: event) == true {
            return
        }
        if ShortcutRecorderEventRouter.dispatchActiveRecordingEvent(
            event,
            preferredWindow: event.window ?? AppDelegate.shared?.shortcutRoutingActiveWindow ?? keyWindow ?? mainWindow
        ) || cmdrRouteApplicationUndoRedoCommandEquivalent(event) {
            return
        }
        if AppDelegate.shared?.shouldSuppressStaleCmdrMenuShortcut(event: event) == true {
            if AppDelegate.shared?.handleFocusedFileExplorerOpenSelectionShortcut(
                event,
                preferredWindow: event.window ?? keyWindow ?? mainWindow
            ) == true {
#if DEBUG
                cmdrDebugLog("app.sendEvent routed file explorer shortcut before stale cmdr menu shortcut")
#endif
                return
            }
            if AppDelegate.shared?.handleConfiguredShortcutKeyEquivalent(event) == true {
#if DEBUG
                cmdrDebugLog("app.sendEvent routed configured shortcut before stale cmdr menu shortcut")
#endif
                return
            }
            let responder = event.window?.firstResponder
                ?? AppDelegate.shared?.shortcutRoutingKeyWindow?.firstResponder
                ?? mainWindow?.firstResponder
            if let ghosttyView = responder.cmdrTerminalKeyEquivalentOwningGhosttyView() {
                ghosttyView.keyDown(with: event)
#if DEBUG
                cmdrDebugLog("app.sendEvent suppressed stale cmdr menu shortcut and forwarded to terminal")
#endif
            } else {
#if DEBUG
                cmdrDebugLog("app.sendEvent suppressed stale cmdr menu shortcut")
#endif
            }
            return
        }
        cmdr_applicationSendEvent(event)
    }

    @objc func cmdr_sendAction(_ action: Selector, to target: Any?, from sender: Any?) -> Bool {
        cmdr_sendAction(action, to: target, from: sender)
    }
}

private extension AppDelegate {
    @discardableResult
    func handleMinimalModeTitlebarDoubleClickMouseDown(event: NSEvent) -> Bool {
        windowDecorationsController.handleMinimalModeTitlebarDoubleClickMouseDown(event: event)
    }

    @discardableResult
    func handleMinimalModeSidebarChromeMouseDown(window: NSWindow, event: NSEvent) -> Bool {
        windowDecorationsController.handleMinimalModeSidebarChromeMouseDown(window: window, event: event)
    }

    @objc func handleThemesReloadNotification(_ notification: Notification) {
        let targetBundleIdentifier =
            notification.userInfo?["bundleIdentifier"] as? String
            ?? notification.object as? String
        if let targetBundleIdentifier,
           let bundleIdentifier = Bundle.main.bundleIdentifier,
           !targetBundleIdentifier.isEmpty,
           targetBundleIdentifier != bundleIdentifier {
            return
        }

        let source = GhosttySurfaceConfigurationRefresh.cmdrThemeReloadSource(
            phase: notification.userInfo?["phase"] as? String
        )
        DispatchQueue.main.async {
            self.reloadGhosttyConfigurationForCmdrThemeSource(source)
        }
    }
}

extension AppDelegate {
    func reloadGhosttyConfigurationForCmdrThemeSource(_ source: String) {
        if GhosttySurfaceConfigurationRefresh.shouldDebounceCmdrThemeReload(source: source) {
            cmdrThemePreviewReloadScheduler.schedule(
                after: .milliseconds(
                    GhosttySurfaceConfigurationRefresh.cmdrThemePreviewReloadDebounceMilliseconds
                )
            ) { [weak self] in
                self?.reloadConfiguration(source: source)
            }
            return
        }

        cmdrThemePreviewReloadScheduler.cancel()
        reloadConfiguration(source: source)
    }
}

private extension NSWindow {
    static func cmdrCommandPaletteOwnsFieldEditor(_ textView: NSTextView?, in window: NSWindow) -> Bool {
        guard let textView,
              textView.isFieldEditor,
              textView.window === window else {
            return false
        }

        if let ownerView = cmdrFieldEditorOwnerView(textView) {
            guard let container = cmdrCommandPaletteOverlayAncestor(of: ownerView) else {
                return false
            }
            return cmdrCommandPaletteOverlayIsPresented(container)
        }

        guard let container = cmdrCommandPaletteOverlayContainer(in: window) else {
            return false
        }

        return cmdrCommandPaletteOverlayIsPresented(container)
    }

    private static func cmdrCommandPaletteOverlayAncestor(of view: NSView) -> NSView? {
        var current: NSView? = view
        while let candidate = current {
            if candidate.identifier == commandPaletteOverlayContainerIdentifier {
                return candidate
            }
            current = candidate.superview
        }
        return nil
    }

    private static func cmdrCommandPaletteOverlayIsPresented(_ container: NSView) -> Bool {
        !container.isHidden && container.alphaValue > 0.001
    }

    private static func cmdrCommandPaletteOverlayContainer(in window: NSWindow) -> NSView? {
        guard let searchRoot = window.contentView?.superview ?? window.contentView else {
            return nil
        }
        var stack: [NSView] = [searchRoot]
        while let candidate = stack.popLast() {
            if candidate.identifier == commandPaletteOverlayContainerIdentifier {
                return candidate
            }
            stack.append(contentsOf: candidate.subviews)
        }
        return nil
    }

    @objc func cmdr_makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let currentEvent = Self.cmdrCurrentEvent(for: self)
        var pointerInitiatedTerminalFocus = false
        if AppDelegate.shared?.shouldBlockFirstResponderChangeWhileCommandPaletteVisible(
            window: self,
            responder: responder
        ) == true {
            return false
        }
        if let request = AppDelegate.shared?.terminalKeyboardFocusRequest(for: responder),
           Self.cmdrShouldAllowPointerInitiatedTerminalFocus(
               window: self,
               request: request,
               event: currentEvent
           ) {
            pointerInitiatedTerminalFocus = true
            AppDelegate.shared?.noteTerminalKeyboardFocusIntent(
                workspaceId: request.workspaceId,
                panelId: request.panelId,
                in: self
            )
        }
        let result = cmdr_makeFirstResponder(responder)
        if result || pointerInitiatedTerminalFocus {
            AppDelegate.shared?.syncKeyboardFocusAfterFirstResponderChange(in: self)
        }
        return result
    }


    @objc func cmdr_sendEvent(_ event: NSEvent) {
#if DEBUG
        let typingTimingStart = event.type == .keyDown ? CmdrTypingTiming.start() : nil
        let phaseTotalStart = event.type == .keyDown ? ProcessInfo.processInfo.systemUptime : 0
        var contextSetupMs: Double = 0
        var focusRepairMs: Double = 0
        var folderGuardMs: Double = 0
        var originalDispatchMs: Double = 0
        let typingTimingExtra: String? = {
            guard event.type == .keyDown else { return nil }
            let responderWebView = self.firstResponder.flatMap {
                Self.cmdrOwningWebView(for: $0, in: self, event: event)
            }
            let firstResponderType = self.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
            return "browser=\(responderWebView != nil ? 1 : 0) firstResponder=\(firstResponderType)"
        }()
        if event.type == .keyDown {
            CmdrTypingTiming.logEventDelay(path: "window.sendEvent", event: event)
        }
#endif
        // recordTypingActivity runs in all builds so the autosave coordinator
        // can honor the typing quiet period in release.
        if event.type == .keyDown, let app = AppDelegate.shared, cmdrCloseFocusedTerminalFindForEscape(event: event, appDelegate: app) { return }
        let terminalInputIsRouted: Bool = {
            guard event.type == .keyDown,
                  let app = AppDelegate.shared,
                  let context = app.contextForMainWindow(self) ?? app.contextForMainTerminalWindow(self),
                  context.tabManager.selectedWorkspace?.focusedTerminalInputTarget() != nil else {
                return false
            }
            guard let firstResponder = self.firstResponder else { return true }
            return !shouldRespectForeignFirstResponder(firstResponder, in: self, isRightSidebarOwner: {
                app.isRightSidebarFocusResponder($0, in: self)
            })
        }()
        if terminalInputIsRouted { AppDelegate.shared?.recordTypingActivity() }
        if event.type == .leftMouseDown,
           AppDelegate.shared?.handleMinimalModeSidebarChromeMouseDown(window: self, event: event) == true {
            return
        }
#if DEBUG
        defer {
            if event.type == .keyDown {
                let totalMs = (ProcessInfo.processInfo.systemUptime - phaseTotalStart) * 1000.0
                CmdrTypingTiming.logBreakdown(
                    path: "window.sendEvent.phase",
                    totalMs: totalMs,
                    event: event,
                    thresholdMs: 1.0,
                    parts: [
                        ("contextSetupMs", contextSetupMs),
                        ("focusRepairMs", focusRepairMs),
                        ("folderGuardMs", folderGuardMs),
                        ("originalDispatchMs", originalDispatchMs),
                    ],
                    extra: typingTimingExtra
                )
                CmdrTypingTiming.logDuration(
                    path: "window.sendEvent",
                    startedAt: typingTimingStart,
                    event: event,
                    extra: typingTimingExtra
                )
            }
        }
        let contextSetupStart = event.type == .keyDown ? ProcessInfo.processInfo.systemUptime : 0
#endif
        let previousContextEvent = cmdrFirstResponderGuardCurrentEventContext
        let previousContextHitView = cmdrFirstResponderGuardHitViewContext
        let previousContextWindowNumber = cmdrFirstResponderGuardContextWindowNumber
        cmdrFirstResponderGuardCurrentEventContext = event
        cmdrFirstResponderGuardHitViewContext = Self.cmdrHitViewForFirstResponderGuard(in: self, event: event)
        cmdrFirstResponderGuardContextWindowNumber = self.windowNumber
#if DEBUG
        if event.type == .keyDown {
            contextSetupMs = (ProcessInfo.processInfo.systemUptime - contextSetupStart) * 1000.0
        }
        let focusRepairStart = event.type == .keyDown ? ProcessInfo.processInfo.systemUptime : 0
#endif
        defer {
            cmdrFirstResponderGuardCurrentEventContext = previousContextEvent
            cmdrFirstResponderGuardHitViewContext = previousContextHitView
            cmdrFirstResponderGuardContextWindowNumber = previousContextWindowNumber
        }
        if event.type == .keyDown,
           AppDelegate.shared?.repairFocusedTerminalKeyboardRoutingIfNeeded(
               window: self, event: event
           ) == true {
            return
        }
#if DEBUG
        if event.type == .keyDown {
            focusRepairMs = (ProcessInfo.processInfo.systemUptime - focusRepairStart) * 1000.0
        }
        let folderGuardStart = event.type == .keyDown ? ProcessInfo.processInfo.systemUptime : 0
#endif
        let suppressionReason = beginOrContinueWindowMoveSuppressionSequenceForEvent(window: self, event: event)
        let hasActiveSuppressionSequence = activeWindowMoveSuppressionSequenceReason(window: self) != nil
        guard suppressionReason != nil || hasActiveSuppressionSequence else {
#if DEBUG
            if event.type == .keyDown {
                folderGuardMs = (ProcessInfo.processInfo.systemUptime - folderGuardStart) * 1000.0
                let originalDispatchStart = ProcessInfo.processInfo.systemUptime
                cmdr_sendEvent(event)
                originalDispatchMs = (ProcessInfo.processInfo.systemUptime - originalDispatchStart) * 1000.0
                return
            }
#endif
            cmdr_sendEvent(event)
            return
        }
#if DEBUG
        if event.type == .keyDown {
            folderGuardMs = (ProcessInfo.processInfo.systemUptime - folderGuardStart) * 1000.0
        }
        let originalDispatchStart = event.type == .keyDown ? ProcessInfo.processInfo.systemUptime : 0
#endif
        let shouldFinishSuppression = shouldFinishWindowMoveSuppressionSequenceAfterDispatch(window: self, event: event)

#if DEBUG
        let hitView = WindowInputRoutingContext(event: event).allowsPortalPointerHitTesting
            ? Self.cmdrHitViewForEventDispatch(in: self, event: event)
            : nil
#endif
        defer {
            let finishedReason: WindowMoveSuppressionReason?
            if shouldFinishSuppression {
                finishedReason = finishWindowMoveSuppressionSequence(window: self)
            } else {
                finishedReason = nil
            }
            #if DEBUG
            let reasonDescription = finishedReason?.rawValue ?? suppressionReason?.rawValue ?? "activeSequence"
            if shouldFinishSuppression {
                cmdrDebugLog("window.sendEvent.\(reasonDescription) finish nowMovable=\(isMovable)")
            } else {
                cmdrDebugLog("window.sendEvent.\(reasonDescription) keepSuppressed nowMovable=\(isMovable)")
            }
            #endif
        }

        #if DEBUG
        let hitDesc = hitView.map { String(describing: type(of: $0)) } ?? "nil"
        let depth = windowDragSuppressionDepth(window: self)
        let reasonDescription = suppressionReason?.rawValue ?? "activeSequence"
        cmdrDebugLog("window.sendEvent.\(reasonDescription) suppress=1 hit=\(hitDesc) movable=\(isMovable) depth=\(depth)")
        #endif

        cmdr_sendEvent(event)
#if DEBUG
        if event.type == .keyDown {
            originalDispatchMs = (ProcessInfo.processInfo.systemUptime - originalDispatchStart) * 1000.0
        }
#endif
    }

    @objc func cmdr_performKeyEquivalent(with event: NSEvent) -> Bool {
        // First app-level point a keyDown reaches: comparing this with the
        // `keyDown` phase splits "queue wait before our code" from "our
        // key-equivalent routing was slow" (Issue #44).
        KeyLatencyProbe.record(event: event, phase: "keyEquivalent")
        if ShortcutRecorderEventRouter.dispatchActiveRecordingEvent(event, preferredWindow: self) {
            return true
        }
        let firstResponderGhosttyView = self.firstResponder
            .cmdrTerminalKeyEquivalentOwningGhosttyView()
        if ShortcutRoutingPolicy.isOptionOnly(event),
           !shortcutResponderHasMarkedText(self.firstResponder),
           !(firstResponderGhosttyView?.hasMarkedText() ?? false),
           AppDelegate.shared?.handleConfiguredShortcutKeyEquivalent(event) == true {
            return true
        }
        if cmdrRouteUndoRedoCommandEquivalentAwayFromAppKit(
            event,
            terminalView: firstResponderGhosttyView
        ) {
            return true
        }
        if AppDelegate.shared?.shouldSuppressStaleCmdrMenuShortcut(event: event) == true {
            if AppDelegate.shared?.handleConfiguredShortcutKeyEquivalent(event) == true {
                return true
            }
            if let firstResponderGhosttyView,
               cmdrForceDispatchKeyDownOnce(
                   event,
                   to: firstResponderGhosttyView,
                   reason: "stale cmdr menu shortcut terminal bypass"
               ) {
                return true
            }
            return false
        }
        if let ghosttyView = firstResponderGhosttyView {
            if ghosttyView.hasMarkedText(),
               !event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command) {
                return false
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if !flags.contains(.command) {
                if AppDelegate.shared?.handleRoutableNumberedShortcutKeyEquivalent(event) == true {
                    return true
                }
                if shouldDispatchTerminalNavigationKeyViaFirstResponderKeyDown(
                    keyCode: event.keyCode,
                    firstResponderIsTerminal: true,
                    firstResponderHasMarkedText: ghosttyView.hasMarkedText(),
                    flags: event.modifierFlags
                ) {
                    return cmdrForceDispatchKeyDownOnce(event, to: ghosttyView, reason: "terminal arrow")
                }
                return ghosttyView.performKeyEquivalent(with: event)
            }
            if shouldRouteTerminalFontZoomShortcutToGhostty(
                firstResponderIsGhostty: true,
                flags: event.modifierFlags,
                chars: event.charactersIgnoringModifiers ?? "",
                keyCode: event.keyCode,
                literalChars: event.characters
            ) {
                return cmdrForceDispatchKeyDownOnce(event, to: ghosttyView, reason: "terminal font zoom")
            }
        }
        if let textBox = self.firstResponder as? TextBoxInputTextView {
            if shouldDispatchTextBoxInputArrowViaFirstResponderKeyDown(
                keyCode: event.keyCode,
                firstResponderIsTextBoxInput: true,
                firstResponderHasMarkedText: shortcutResponderHasMarkedText(self.firstResponder),
                flags: event.modifierFlags
            ) {
                return cmdrForceDispatchKeyDownOnce(event, to: textBox, reason: "text-box input arrow")
            }
        }
        return cmdr_performKeyEquivalent(with: event)
    }


    private static func cmdrAllowsPortalSlotTextEntryFocus(_ view: NSView) -> Bool {
        var current: NSView? = view
        while let candidate = current {
            if let textField = candidate as? NSTextField {
                return textField.isEditable || textField.acceptsFirstResponder
            }
            if let textView = candidate as? NSTextView {
                return textView.isEditable || textView.isSelectable || textView.isFieldEditor
            }
            current = candidate.superview
        }
        return false
    }

    private static func cmdrCurrentEvent(for window: NSWindow) -> NSEvent? {
#if DEBUG
        if let override = cmdrFirstResponderGuardCurrentEventOverride {
            return override
        }
#endif
        if cmdrFirstResponderGuardContextWindowNumber == window.windowNumber {
            return cmdrFirstResponderGuardCurrentEventContext
        }
        return NSApp.currentEvent
    }

    private static func cmdrHitViewInThemeFrame(in window: NSWindow, event: NSEvent) -> NSView? {
        guard let contentView = window.contentView,
              let themeFrame = contentView.superview else {
            return nil
        }
        let pointInTheme = themeFrame.convert(event.locationInWindow, from: nil)
        return themeFrame.hitTest(pointInTheme)
    }

    private static func cmdrHitViewInContentView(in window: NSWindow, event: NSEvent) -> NSView? {
        guard let contentView = window.contentView else {
            return nil
        }
        return contentView.cmdrHitTest(windowPoint: event.locationInWindow)
    }

    private static func cmdrTopHitViewForEvent(in window: NSWindow, event: NSEvent) -> NSView? {
        if let hitInThemeFrame = cmdrHitViewInThemeFrame(in: window, event: event) {
            return hitInThemeFrame
        }
        return cmdrHitViewInContentView(in: window, event: event)
    }

    private static func cmdrHitViewForEventDispatch(in window: NSWindow, event: NSEvent) -> NSView? {
        if event.windowNumber != 0, event.windowNumber != window.windowNumber {
            return nil
        }
        if let eventWindow = event.window, eventWindow !== window {
            return nil
        }
        return cmdrTopHitViewForEvent(in: window, event: event)
    }

    private static func cmdrHitViewForFirstResponderGuard(in window: NSWindow, event: NSEvent) -> NSView? {
        guard WindowInputRoutingContext(event: event).allowsFirstResponderHitTesting else { return nil }
        return cmdrHitViewForEventDispatch(in: window, event: event)
    }

    private static func cmdrHitViewForCurrentEvent(in window: NSWindow, event: NSEvent) -> NSView? {
#if DEBUG
        if let override = cmdrFirstResponderGuardHitViewOverride {
            return override
        }
#endif
        if cmdrFirstResponderGuardContextWindowNumber == window.windowNumber,
           let contextHitView = cmdrFirstResponderGuardHitViewContext {
            return contextHitView
        }
        return cmdrTopHitViewForEvent(in: window, event: event)
    }

    private static func cmdrEventAllowsFirstResponderHitTesting(_ event: NSEvent) -> Bool {
        WindowInputRoutingContext(event: event).allowsFirstResponderHitTesting
    }

    private static func cmdrPointerEventTargetsWindow(_ event: NSEvent, _ window: NSWindow) -> Bool {
        if event.windowNumber != 0, event.windowNumber != window.windowNumber {
            return false
        }
        if let eventWindow = event.window, eventWindow !== window {
            return false
        }
        return true
    }

    private static func cmdrPointerHitGhosttyView(in window: NSWindow, event: NSEvent) -> GhosttyNSView? {
        guard cmdrEventAllowsFirstResponderHitTesting(event) else { return nil }
        guard cmdrPointerEventTargetsWindow(event, window) else { return nil }
        guard let hitView = cmdrHitViewForCurrentEvent(in: window, event: event) else {
            return nil
        }
        return hitView.cmdrTerminalFocusOwningGhosttyView()
    }

    private static func cmdrShouldAllowPointerInitiatedTerminalFocus(
        window: NSWindow,
        request: AppDelegate.TerminalKeyboardFocusRequest,
        event: NSEvent?
    ) -> Bool {
        guard let event,
              let hitGhosttyView = cmdrPointerHitGhosttyView(in: window, event: event) else {
            return false
        }
        return hitGhosttyView === request.ghosttyView
    }

}

extension AppDelegate {
    private func installShortcutMonitor() {
        // Local monitor only receives events when app is active (not global)
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .keyUp, .flagsChanged, .systemDefined]
        ) { [weak self] event in
            guard let self else { return event }
            if ShortcutRecorderEventRouter.dispatchActiveRecordingEvent(
                event,
                preferredWindow: event.window ?? shortcutRoutingActiveWindow
            ) {
                return nil
            }
            if event.type == .systemDefined {
                return event
            }
            if event.type == .keyDown {
#if DEBUG
                let phaseTotalStart = ProcessInfo.processInfo.systemUptime
                let preludeStart = ProcessInfo.processInfo.systemUptime
                var preludeMs: Double = 0
                var shortcutMs: Double = 0
                CmdrTypingTiming.logEventDelay(path: "appMonitor", event: event)
                let shortcutMonitorTraceEnabled =
                    Self.shortcutMonitorTraceEnvironmentEnabled
                    || UserDefaults.standard.bool(forKey: "cmdrShortcutMonitorTrace")
                if shortcutMonitorTraceEnabled {
                    let frType = shortcutRoutingKeyWindow?.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
                    cmdrDebugLog(
                        "monitor.keyDown: \(NSWindow.keyDescription(event)) fr=\(frType) \(self.debugShortcutRouteSnapshot(event: event))"
                    )
                }
                preludeMs = (ProcessInfo.processInfo.systemUptime - preludeStart) * 1000.0
                let shortcutTimingStart = CmdrTypingTiming.start()
#endif
                let shortcutStart = ProcessInfo.processInfo.systemUptime
                let handledByShortcut = cmdrCloseFocusedTerminalFindForEscape(event: event, appDelegate: self)
                    || self.handleCustomShortcut(event: event)
#if DEBUG
                shortcutMs = (ProcessInfo.processInfo.systemUptime - shortcutStart) * 1000.0
                CmdrTypingTiming.logDuration(
                    path: "appMonitor.handleCustomShortcut",
                    startedAt: shortcutTimingStart,
                    event: event,
                    extra: "handled=\(handledByShortcut ? 1 : 0)"
                )
                let shortcutElapsedMs = (ProcessInfo.processInfo.systemUptime - shortcutStart) * 1000.0
                self.logSlowShortcutMonitorLatencyIfNeeded(
                    event: event,
                    handledByShortcut: handledByShortcut,
                    elapsedMs: shortcutElapsedMs
                )
                let totalMs = (ProcessInfo.processInfo.systemUptime - phaseTotalStart) * 1000.0
                CmdrTypingTiming.logBreakdown(
                    path: "appMonitor.phase",
                    totalMs: totalMs,
                    event: event,
                    thresholdMs: 0.75,
                    parts: [
                        ("preludeMs", preludeMs),
                        ("shortcutMs", shortcutMs),
                    ],
                    extra: "handled=\(handledByShortcut ? 1 : 0)"
                )
#endif
                if handledByShortcut {
#if DEBUG
                    cmdrDebugLog("  → consumed by handleCustomShortcut")
#endif
                    return nil // Consume the event
                }
                return event // Pass through
            }
            if self.clearEscapeSuppressionForKeyUp(event: event, consumeIfSuppressed: true) {
                return nil
            }
            return event
        }
    }

    private func installShortcutDefaultsObserver() {
        guard shortcutDefaultsObserver == nil else { return }
        shortcutDefaultsObserver = NotificationCenter.default.addObserver(
            forName: KeyboardShortcutSettings.didChangeNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleShortcutDefaultsDidChange()
            }
        }
    }

    private func installGlobalFontMagnificationObserver() {
        guard globalFontMagnificationObserver == nil else { return }
        globalFontMagnificationObserver = NotificationCenter.default.addObserver(
            forName: GlobalFontMagnification.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            GhosttyConfig.invalidateLoadCache()
            Task { @MainActor [weak self] in
                self?.reloadConfiguration(
                    source: "globalFontMagnificationDidChange",
                    reloadSettingsFromFile: false
                )
            }
        }
    }

    private func installGhosttyConfigObserver() {
        guard ghosttyConfigObserver == nil else { return }
        ghosttyConfigObserver = NotificationCenter.default.addObserver(
            forName: .ghosttyConfigDidReload,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshGhosttyGotoSplitShortcuts()
            Task { @MainActor [weak self] in
                self?.ghosttyConfigDidReloadForLiveReload()
            }
        }
    }

    private func startGhosttyConfigLiveReload() {
        ghosttyConfigLiveReloadCoordinator.start()
        GhosttyApp.shared.configurationFilesWillLoad = { [weak self] in
            self?.ghosttyConfigLiveReloadCoordinator.noteConfigurationFilesWillLoad()
        }
        updateConfigurationDiagnosticsNotice()
    }

    private func refreshGhosttyGotoSplitShortcuts() {
        ghosttyGotoSplitLeftShortcut = GhosttyApp.shared.storedShortcut(
            forBindingAction: "goto_split:left"
        )
        ghosttyGotoSplitRightShortcut = GhosttyApp.shared.storedShortcut(
            forBindingAction: "goto_split:right"
        )
        ghosttyGotoSplitUpShortcut = GhosttyApp.shared.storedShortcut(
            forBindingAction: "goto_split:up"
        )
        ghosttyGotoSplitDownShortcut = GhosttyApp.shared.storedShortcut(
            forBindingAction: "goto_split:down"
        )
        ghosttyGotoSplitPreviousShortcut = GhosttyApp.shared.storedShortcut(
            forBindingAction: "goto_split:previous"
        )
        ghosttyGotoSplitNextShortcut = GhosttyApp.shared.storedShortcut(
            forBindingAction: "goto_split:next"
        )
    }

    private func handleQuitShortcutWarning(
        onCancel: (() -> Void)? = nil
    ) -> Bool {
        if let activeQuitConfirmationAlertPresenter {
            if let onCancel {
                activeQuitConfirmationAlertPresenter.joinCancellationAction(onCancel)
            }
            return true
        }
        let buildFlavor = BuildFlavor.current
        let quitConfirmationStore = QuitConfirmationStore(defaults: .standard)
        let confirmQuitMode = quitConfirmationStore.confirmQuitMode
        let shouldEvaluateDirtyWorkspaces = Self.shouldEvaluateQuitConfirmationDirtyWorkspaces(
            isQuitWarningConfirmed: false,
            buildFlavor: buildFlavor,
            confirmQuitMode: confirmQuitMode
        )
        let hasDirtyWorkspaces = shouldEvaluateDirtyWorkspaces
            ? hasQuitConfirmationDirtyWorkspaces()
            : false
        if !quitConfirmationStore.shouldShowConfirmation(
            isQuitWarningConfirmed: false,
            hasDirtyWorkspaces: hasDirtyWorkspaces,
            isDevBuild: buildFlavor == .dev
        ) {
            Self.requestApplicationTermination()
            return true
        }

        presentQuitConfirmationAlert(ownsTerminateRequest: false) { [weak self] response, suppressionState in
            if suppressionState == .on {
                QuitConfirmationStore(defaults: .standard).setEnabled(false)
            }

            if response == .alertFirstButtonReturn {
                // Mark as confirmed so applicationShouldTerminate does not show a
                // second alert when NSApp.terminate re-enters the delegate callback.
                self?.isQuitWarningConfirmed = true
                AppDelegate.requestApplicationTermination()
            } else {
                onCancel?()
            }
        }
        return true
    }

    func clearConfiguredShortcutChordState() {
        pendingConfiguredShortcutChord = nil
        activeConfiguredShortcutChordPrefixForCurrentEvent = nil
    }

    private func currentConfiguredShortcutChordActions() -> [KeyboardShortcutSettings.Action] {
        KeyboardShortcutSettings.Action.allCases.filter { action in
            // Carbon owns the opt-in hotkey, while Global Search has a cached
            // foreground route before generic chord handling.
            guard !action.isSystemWideHotkey,
                  action != .globalSearch,
                  action.allowsChordShortcut else {
                return false
            }
            guard !action.isBrowserContentShortcut else { return false }
            return KeyboardShortcutSettings.shortcut(for: action).hasChord
        }
    }
}

extension AppDelegate {
    private func installWindowResponderSwizzles() {
        _ = Self.didInstallApplicationAccessibilitySwizzle
        _ = Self.didInstallApplicationSendActionSwizzle
        _ = Self.didInstallApplicationSendEventSwizzle
        _ = Self.didInstallWindowKeyEquivalentSwizzle
        _ = Self.didInstallWindowFirstResponderSwizzle
        _ = Self.didInstallWindowSendEventSwizzle
        SwiftUIKeyViewProxyResponderGuard.install()
    }

    @MainActor
    private func refreshCmdrConfigDiagnostics() {
        var messagesByStore: [String: [String]] = [:]
        for context in mainWindowContexts.values {
            guard let store = context.cmdrConfigStore else { continue }
            let messages = store.configurationIssues.compactMap { issue -> String? in
                guard let path = issue.sourcePath else { return nil }
                let location = issue.line.map { "\(path):\($0)" } ?? path
                return "\(location): \(issue.message ?? issue.settingName)"
            }
            messagesByStore[String(ObjectIdentifier(store).hashValue)] = messages
        }
        messagesByStore[CmdrSettingsFileStore.defaultPrimaryPath] =
            KeyboardShortcutSettings.settingsFileStore.configurationIssues
        cmdrConfigDiagnosticMessages = messagesByStore
        updateConfigurationDiagnosticsNotice()
    }

    @MainActor
    private func updateConfigurationDiagnosticsNotice() {
        var seen = Set<String>()
        let diagnosticMessages = (
            GhosttyApp.shared.lastLoadedConfigDiagnosticMessages
                + cmdrConfigDiagnosticMessages.values.flatMap { $0 }
        ).filter { seen.insert($0).inserted }
        ghosttyConfigDiagnosticsNoticePresenter.update(
            diagnosticMessages: diagnosticMessages
        )
    }
    @discardableResult
    func lockScreenNow() -> Bool { false }
    func armJumpUnreadFocusRecord(tabId: UUID, surfaceId: UUID) {}
}

// MARK: - CmdrAppKitSupportUI seam conformance

extension AppDelegate: WindowDecorating {}

/// Internal bridge for key-event routing. The browser ownership implementation
/// stays private to AppDelegate.swift while the replay guard remains in its
/// focused source file.
extension NSWindow {
}
