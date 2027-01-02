import AppKit
import CmdrAppKitSupportUI
import CmdrCore
import CmdrFoundation
import CmdrPanes
import CmdrSettings
import CmdrWorkspaces
import Bonsplit
import Combine
import CmdrTerminal
@_spi(CmdrHostTransport) import CmdrExtensionKit
import CmdrSidebarProviderKit
import CmdrSettingsUI
import CmdrSidebar
import ImageIO
import Observation
import SwiftUI
import ObjectiveC
import UniformTypeIdentifiers
import WebKit

var fileDropOverlayKey: UInt8 = 0
@MainActor
final class WeakWindowReference {
    weak var window: NSWindow?

    init(_ window: NSWindow? = nil) {
        self.window = window
    }
}

// Lifted to `CmdrFoundation.WorkspaceMountPlan` (ContentView decomposition).
// This typealias keeps call sites short.
typealias WorkspaceMountPlan = CmdrFoundation.WorkspaceMountPlan

/// Installs a FileDropOverlayView on the window's theme frame for Finder file drag support.
private func findFileDropOverlayView(in root: NSView?) -> FileDropOverlayView? {
    guard let root else { return nil }
    if let overlay = root as? FileDropOverlayView {
        return overlay
    }
    for subview in root.subviews {
        if let overlay = findFileDropOverlayView(in: subview) {
            return overlay
        }
    }
    return nil
}

private func configureFileDropOverlay(_ overlay: FileDropOverlayView, tabManager: TabManager) {
    overlay.onDrop = { [weak tabManager] urls in
        MainActor.assumeIsolated {
            guard let tabManager,
                  let terminal = tabManager.selectedWorkspace?.focusedTerminalInputTarget()?.panel else {
                return false
            }
            return terminal.hostedView.handleDroppedURLs(urls)
        }
    }
}

private func attachFileDropOverlay(
    _ overlay: FileDropOverlayView,
    to referenceView: NSView,
    in containerView: NSView
) {
    overlay.hitTestReferenceView = referenceView
    overlay.translatesAutoresizingMaskIntoConstraints = false
    containerView.addSubview(overlay, positioned: .above, relativeTo: referenceView)
    NSLayoutConstraint.activate([
        overlay.topAnchor.constraint(equalTo: referenceView.topAnchor),
        overlay.bottomAnchor.constraint(equalTo: referenceView.bottomAnchor),
        overlay.leadingAnchor.constraint(equalTo: referenceView.leadingAnchor),
        overlay.trailingAnchor.constraint(equalTo: referenceView.trailingAnchor)
    ])
}

private func fileDropOverlay(
    _ overlay: FileDropOverlayView,
    isAttachedTo referenceView: NSView,
    in containerView: NSView
) -> Bool {
    guard overlay.superview === containerView else { return false }
    let requiredAttributes: [NSLayoutConstraint.Attribute] = [.top, .bottom, .leading, .trailing]
    return requiredAttributes.allSatisfy { attribute in
        containerView.constraints.contains { constraint in
            let firstView = constraint.firstItem as? NSView
            let secondView = constraint.secondItem as? NSView
            return firstView === overlay &&
                secondView === referenceView &&
                constraint.firstAttribute == attribute &&
                constraint.secondAttribute == attribute
        }
    }
}

@discardableResult
@MainActor
func installFileDropOverlay(on window: NSWindow, tabManager: TabManager) -> Bool {
    guard let target = AppWindowChromeComposition()
        .contentOverlayTargetResolver
        .installationTarget(for: window) else { return false }

    let existingOverlay =
        (objc_getAssociatedObject(window, &fileDropOverlayKey) as? FileDropOverlayView)
        ?? findFileDropOverlayView(in: target.container)

    if let existingOverlay {
        configureFileDropOverlay(existingOverlay, tabManager: tabManager)
        objc_setAssociatedObject(window, &fileDropOverlayKey, existingOverlay, .OBJC_ASSOCIATION_RETAIN)
        guard !fileDropOverlay(existingOverlay, isAttachedTo: target.reference, in: target.container) else {
            return true
        }
        existingOverlay.removeFromSuperview()
        attachFileDropOverlay(existingOverlay, to: target.reference, in: target.container)
        return true
    }

    let overlay = FileDropOverlayView(frame: target.reference.frame)
    configureFileDropOverlay(overlay, tabManager: tabManager)
    // Publish the overlay before mutating the view tree so any re-entrant lookup resolves
    // the in-flight view instead of installing a second overlay during layout.
    objc_setAssociatedObject(window, &fileDropOverlayKey, overlay, .OBJC_ASSOCIATION_RETAIN)
    attachFileDropOverlay(overlay, to: target.reference, in: target.container)
    return true
}

@MainActor
private func installFileDropOverlayWhenReady(
    on window: NSWindow,
    tabManager: TabManager,
    remainingAttempts: Int = 16
) {
    guard !installFileDropOverlay(on: window, tabManager: tabManager),
          remainingAttempts > 0 else { return }

    // Defer retrying until the next main-loop turn so we don't mutate the
    // NSThemeFrame hierarchy while SwiftUI/AppKit is still attaching views.
    let windowIdentifier = ObjectIdentifier(window)
    DispatchQueue.main.async { [weak tabManager] in
        guard let window = NSApp.windows.first(where: { ObjectIdentifier($0) == windowIdentifier }),
              let tabManager else { return }
        installFileDropOverlayWhenReady(
            on: window,
            tabManager: tabManager,
            remainingAttempts: remainingAttempts - 1
        )
    }
}

@MainActor
private final class SelectedWorkspaceDirectoryObserver: ObservableObject {
    private struct Snapshot: Equatable {
        let workspaceId: UUID?
        let currentDirectory: String?
    }

    @Published private(set) var directoryChangeGeneration: UInt64 = 0
    private weak var tabManager: TabManager?
    private var cancellable: AnyCancellable?

    func wire(tabManager: TabManager) {
        guard self.tabManager !== tabManager || cancellable == nil else { return }
        self.tabManager = tabManager
        cancellable = tabManager.selectedTabIdPublisher
            .map { [weak tabManager] tabId -> Workspace? in
                guard let tabId, let tabManager else { return nil }
                return tabManager.tabs.first(where: { $0.id == tabId })
            }
            .removeDuplicates(by: { $0?.id == $1?.id })
            .map { workspace -> AnyPublisher<Snapshot, Never> in
                guard let workspace else {
                    return Just(Snapshot(workspaceId: nil, currentDirectory: nil))
                        .eraseToAnyPublisher()
                }
                return workspace.$currentDirectory
                    .map { directory in
                        Snapshot(workspaceId: workspace.id, currentDirectory: directory)
                    }
                    .eraseToAnyPublisher()
            }
            .switchToLatest()
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.directoryChangeGeneration &+= 1
            }
    }
}

private struct SidebarOriginPresentationInput: Equatable {
    let id: UUID
    let title: String
    let destination: String?
    let cloudVMID: String?
}

@MainActor
private final class SidebarOriginPresentationCache {
    var workspaceInputs: [UUID: SidebarOriginPresentationInput] = [:]
    var workspaceIds: Set<UUID> = []
    var mirrorWorkspaceIds: Set<UUID> = []
    var mirrorDestinations: [UUID: String] = [:]
    var mirrorDestinationsGeneration: UInt64?
    var hasLoadedMirrorDestinations = false
    var colorsEnabled = false
    var hostTitlesEnabled = false
    var hostTitleSuffixes: [UUID: String] = [:]

    func reset() {
        workspaceInputs = [:]
        workspaceIds = []
        mirrorWorkspaceIds = []
        mirrorDestinations = [:]
        mirrorDestinationsGeneration = nil
        hasLoadedMirrorDestinations = false
        colorsEnabled = false
        hostTitlesEnabled = false
        hostTitleSuffixes = [:]
    }
}

struct ContentView: View {
    let windowId: UUID
    let featureFlags: CmdrFeatureFlags

    @MainActor
    init(windowId: UUID, featureFlags: CmdrFeatureFlags? = nil) {
        self.windowId = windowId
        self.featureFlags = featureFlags ?? .shared
    }

    @EnvironmentObject var tabManager: TabManager
    @EnvironmentObject var sidebarState: SidebarState
    @EnvironmentObject var sidebarSelectionState: SidebarSelectionState
    @EnvironmentObject var cmdrConfigStore: CmdrConfigStore
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppearanceSettings.appearanceModeKey) private var appearanceMode = AppearanceSettings.defaultMode.rawValue
    @AppStorage(SessionPersistencePolicy.sidebarMinimumWidthKey) private var sidebarMinimumWidthSetting = SessionPersistencePolicy.defaultMinimumSidebarWidth
    @AppStorage("sidebarRightPosition") private var rightSidebarPositionRaw = RightSidebarPosition.right.rawValue

    @State private var displayAccessibility = DisplayAccessibilityOptions.current
    @State private var cmdrAccent = AppDelegate.shared?.accentColor ?? CmdrAccentColor()
    @State private var terminalThemeForeground = GhosttyApp.shared.defaultForegroundColor
    @LiveSetting(\.notifications.paneFlashColorHex) private var paneFlashColorHex
    @AppStorage("notificationPaneFlashThemeColor") private var paneFlashThemeColor = false
    @LiveSetting(\.shortcuts.showModifierHoldHints) private var showModifierHoldHints

    @State private var sidebarLayout = SidebarLayoutModel(
        width: CGFloat(SessionPersistencePolicy.defaultSidebarWidth)
    )
    @State private var sidebarFocusBoundary = SidebarFocusBoundaryReference()
    private var sidebarWidth: CGFloat {
        get { sidebarLayout.width }
        nonmutating set { sidebarLayout.width = newValue }
    }
    @State private var selectedTabIds: Set<UUID> = []
    @State private var mountedWorkspaceIds: [UUID] = []
    @State private var lastReconciledPortalRenderingStatesByWorkspaceId: [UUID: Bool] = [:]
    @State private var lastSidebarSelectionIndex: Int? = nil
    @State private var titlebarText: String = ""
    @State private var isFullScreen: Bool = false
    @State private var observedWindowReference = WeakWindowReference()
    var observedWindow: NSWindow? { observedWindowReference.window }
    @State private var workspaceSwitchPortalSignalRouter = WorkspaceSwitchPortalSignalRouter()
    @StateObject private var selectedWorkspaceDirectoryObserver = SelectedWorkspaceDirectoryObserver()
    @State private var backgroundWorkspacePrimeCoordinator = BackgroundWorkspacePrimeCoordinator()
    @State private var workspacePresentationModeRuntimeCache = WorkspacePresentationModeRuntimeCache()
    @State private var previousSelectedWorkspaceId: UUID?
    @State private var didApplyUITestSidebarSelection = false
    @State private var titlebarThemeGeneration: UInt64 = 0
    private let windowChrome = AppWindowChromeComposition()

    static let minimumRightSidebarWidth: CGFloat = CGFloat(RightSidebarWidthSettings.minimumWidth)
    static let maximumRightSidebarWidth: CGFloat = CGFloat(RightSidebarWidthSettings.builtInMaximumWidth)
    static let minimumTerminalWidthWithRightSidebar: CGFloat = 360

    private var resolvedWorkspaceAttentionColor: WorkspaceAttentionColor {
        WorkspaceAttentionColor(
            configuredHex: paneFlashColorHex,
            accent: cmdrAccent,
            themeForeground: terminalThemeForeground,
            useThemeForeground: paneFlashThemeColor
        )
    }

    /// Finds the AppKit content view for terminal panels.
    static func tmuxWorkspacePaneExactRect(
        for panel: any Panel,
        in contentView: NSView
    ) -> CGRect? {
        let targetView: NSView?
        switch panel {
        case let terminal as TerminalPanel:
            targetView = terminal.hostedView
        default:
            targetView = nil
        }
        guard let targetView else { return nil }
        return tmuxWorkspacePaneExactRect(for: targetView, in: contentView)
    }

    static func tmuxWorkspacePaneExactRect(
        for targetView: NSView,
        in contentView: NSView
    ) -> CGRect? {
        guard let contentWindow = contentView.window,
              let targetWindow = targetView.window,
              contentWindow === targetWindow,
              targetView.superview != nil else {
            return nil
        }

        let rectInWindow = targetView.convert(targetView.bounds, to: nil)
        let rectInContent = contentView.convert(rectInWindow, from: nil)
        guard rectInContent.width > 1, rectInContent.height > 1 else { return nil }
        return rectInContent
    }

    private var minimumSidebarWidth: CGFloat {
        var minimum = CGFloat(SessionPersistencePolicy.defaultMinimumSidebarWidth)
        if sidebarMinimumWidthSetting.isFinite {
            minimum = max(minimum, sidebarMinimumWidthSetting)
        }
        return minimum
    }

    private var maximumSidebarWidth: CGFloat {
        max(minimumSidebarWidth, 420)
    }

    private func normalizedSidebarWidth(_ candidate: CGFloat) -> CGFloat {
        let sanitized = candidate.isFinite ? candidate : CGFloat(SessionPersistencePolicy.defaultSidebarWidth)
        return min(max(sanitized, minimumSidebarWidth), maximumSidebarWidth)
    }

    private var workspacesSidebarVisible: Bool {
        sidebarState.isVisible
    }

    private var currentIsMinimalMode: Bool {
        workspacePresentationModeRuntimeCache.isMinimalMode
    }

    static func effectiveTitlebarPadding(
        isMinimalMode: Bool,
        isFullScreen: Bool,
        titlebarPadding: CGFloat,
        hostingSafeAreaTop: CGFloat
    ) -> CGFloat {
        guard isMinimalMode else { return WindowChromeMetrics.appTitlebarHeight }
        guard !isFullScreen else { return 0 }
        return -max(0, min(titlebarPadding, hostingSafeAreaTop))
    }

    nonisolated static func customTitlebarLeadingPadding(
        isFullScreen: Bool,
        isSidebarVisible: Bool,
        sidebarWidth: CGFloat,
        minimumSidebarWidth: CGFloat,
        titlebarLeadingInset: CGFloat
    ) -> CGFloat {
        if isFullScreen && !isSidebarVisible {
            return 8
        }
        let minimumSidebarTitleInset = max(titlebarLeadingInset, minimumSidebarWidth + 12)
        guard isSidebarVisible else {
            return minimumSidebarTitleInset
        }
        guard sidebarWidth > minimumSidebarWidth + 0.5 else {
            return minimumSidebarTitleInset
        }
        return max(titlebarLeadingInset, sidebarWidth + 12)
    }

    struct FullscreenControlsPlacement: Equatable {
        var leadingPadding: CGFloat
        var topPadding: CGFloat
    }

    nonisolated static func fullscreenControlsPlacement(
        isFullScreen: Bool,
        isSidebarVisible: Bool
    ) -> FullscreenControlsPlacement? {
        guard isFullScreen else { return nil }
        return FullscreenControlsPlacement(leadingPadding: 10, topPadding: 2)
    }

    private var windowIdentifier: String { "cmdr.main.\(windowId.uuidString)" }

    private var windowAppearanceSnapshot: WindowAppearanceSnapshot {
        _ = titlebarThemeGeneration
        return windowChrome.appearanceSnapshotFromUserDefaults()
    }

    private func terminalContent(appearance: WindowAppearanceSnapshot) -> some View {
        let selectedWorkspaceId = tabManager.selectedTabId
        let presentationMountedIds: [UUID]
        if let selectedWorkspaceId, !mountedWorkspaceIds.contains(selectedWorkspaceId) {
            presentationMountedIds = resolvedMountedWorkspaceIds(
                tabs: tabManager.tabs,
                selectedId: selectedWorkspaceId
            )
        } else {
            presentationMountedIds = mountedWorkspaceIds
        }
        let mountedWorkspaceIdSet = Set(presentationMountedIds)
        let mountedWorkspaces = tabManager.tabs.filter { mountedWorkspaceIdSet.contains($0.id) }

        return ZStack {
            ForEach(mountedWorkspaces) { tab in
                let isSelectedWorkspace = selectedWorkspaceId == tab.id
                WorkspaceContentView(
                    workspace: tab,
                    isWorkspaceVisible: isSelectedWorkspace,
                    isWorkspaceInputActive: isSelectedWorkspace,
                    rightSidebarOwnsInputFocus: false,
                    isFullScreen: isFullScreen,
                    workspacePortalPriority: isSelectedWorkspace ? 2 : 0,
                    windowAppearance: appearance,
                    onThemeRefreshRequest: { reason, eventId, source, payloadHex in
                        scheduleTitlebarThemeRefreshFromWorkspace(
                            workspaceId: tab.id,
                            reason: reason,
                            backgroundEventId: eventId,
                            backgroundSource: source,
                            notificationPayloadHex: payloadHex
                        )
                    }
                )
                .opacity(isSelectedWorkspace ? 1 : 0)
                .allowsHitTesting(isSelectedWorkspace)
                .accessibilityHidden(!isSelectedWorkspace)
                .zIndex(isSelectedWorkspace ? 2 : 0)
            }
        }
        .modifier(WorkspacePresentationModeContentTopPaddingModifier(
            isFullScreen: isFullScreen,
            runtimeCache: workspacePresentationModeRuntimeCache
        ))
    }

    private var sidebarView: some View {
        VerticalTabsSidebar(
            featureFlags: featureFlags,
            isPresented: workspacesSidebarVisible,
            windowId: windowId,
            onToggleSidebar: { sidebarState.toggle() },
            onNewTab: {
                AppDelegate.shared?.performNewWorkspaceAction(
                    tabManager: tabManager,
                    debugSource: "titlebar.hiddenNewWorkspace",
                    localOnly: true
                )
            },
            observedWindowReference: observedWindowReference,
            chromeBackgroundColor: windowAppearanceSnapshot.resolvedChromeBackgroundColor,
            selection: $sidebarSelectionState.selection,
            selectedTabIds: $selectedTabIds,
            lastSidebarSelectionIndex: $lastSidebarSelectionIndex
        )
        .frame(width: sidebarWidth)
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    private func contentAndSidebarLayout(appearance: WindowAppearanceSnapshot) -> some View {
        HStack(spacing: 0) {
            if workspacesSidebarVisible {
                sidebarView
            }
            terminalContent(appearance: appearance)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func workspaceTitlebarBand(appearance: WindowAppearanceSnapshot) -> some View {
        HStack(spacing: 8) {
            if !workspacesSidebarVisible {
                Button(action: { sidebarState.toggle() }) {
                    Image(systemName: "sidebar.left")
                }
                .buttonStyle(.plain)
            }
            _ = appearance
            Text(titlebarText)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(.primary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .frame(height: WindowChromeMetrics.defaultTitlebarHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func resolvedMountedWorkspaceIds(tabs: [Workspace], selectedId: UUID?) -> [UUID] {
        let pinnedIds = tabManager.mountedBackgroundWorkspaceLoadIds
            .union(tabManager.debugPinnedWorkspaceLoadIds)
        let selectedCount = selectedId == nil ? 0 : 1
        return WorkspaceMountPlan(
            current: mountedWorkspaceIds,
            selected: selectedId,
            pinnedIds: pinnedIds,
            orderedTabIds: tabs.map { $0.id },
            maxMounted: max(WorkspaceMountPlan.maxMountedWorkspaces, selectedCount + pinnedIds.count)
        ).mountedWorkspaceIds
    }

    private func reconcileMountedWorkspaceIds(tabs: [Workspace]? = nil, selectedId: UUID? = nil) {
        let resolvedTabs = tabs ?? tabManager.tabs
        let resolvedSelected = selectedId ?? tabManager.selectedTabId
        mountedWorkspaceIds = resolvedMountedWorkspaceIds(tabs: resolvedTabs, selectedId: resolvedSelected)
    }

    @MainActor
    private func updateTitlebarText() {
        if let tab = tabManager.selectedWorkspace {
            titlebarText = tabManager.resolvedWorkspaceWindowTitle(for: tab)
        } else {
            titlebarText = ""
        }
        lastReconciledPortalRenderingStatesByWorkspaceId.removeAll(keepingCapacity: true)
    }

    @MainActor
    private func scheduleTitlebarTextRefresh() {
        updateTitlebarText()
    }

    private func scheduleTitlebarThemeRefresh(reason: String) {
        _ = reason
        titlebarThemeGeneration &+= 1
    }

    private func scheduleTitlebarThemeRefreshFromWorkspace(
        workspaceId: UUID,
        reason: String,
        backgroundEventId: UInt64?,
        backgroundSource: String?,
        notificationPayloadHex: String?
    ) {
        _ = workspaceId
        _ = backgroundEventId
        _ = backgroundSource
        _ = notificationPayloadHex
        scheduleTitlebarThemeRefresh(reason: reason)
    }

    private func syncTrafficLightInset(isMinimalMode: Bool? = nil) {
        _ = isMinimalMode
    }

    private func handleWorkspacePresentationModeChange(isMinimalMode: Bool) {
        workspacePresentationModeRuntimeCache.isMinimalMode = isMinimalMode
    }

    private func syncSidebarSelectedWorkspaceIds() {
        if selectedTabIds.isEmpty, let selectedId = tabManager.selectedTabId {
            selectedTabIds = [selectedId]
        }
    }

    private func applyUITestSidebarSelectionIfNeeded(tabs: [Workspace]) {
        _ = tabs
    }

    var focusedPanelContext: (workspace: Workspace, panelId: UUID, panel: any Panel)? {
        guard let workspace = tabManager.selectedWorkspace,
              let panelId = workspace.focusedPanelId,
              let panel = workspace.panels[panelId] else {
            return nil
        }
        return (workspace, panelId, panel)
    }

    private func openWorkspacePullRequestsInConfiguredBrowser() -> Bool {
        false
    }

    private func updateWindowGlassTint() {}

    var body: some View {
        let appearance = windowAppearanceSnapshot
        var view = AnyView(
            ZStack(alignment: .topLeading) {
                WindowBackdropLayer(role: .windowRoot, snapshot: appearance)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                contentAndSidebarLayout(appearance: appearance)

                WorkspaceTitlebarModeLayer {
                    workspaceTitlebarBand(appearance: appearance)
                        .zIndex(100)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .frame(minWidth: CGFloat(SessionPersistencePolicy.minimumWindowWidth), minHeight: CGFloat(SessionPersistencePolicy.minimumWindowHeight))
            .background(Color.clear)
            .background(MinimalModeTitlebarEventSurfaceLayer(isFullScreen: isFullScreen))
            .background(
                WorkspacePresentationModeChangeObserver { isMinimalMode in
                    handleWorkspacePresentationModeChange(isMinimalMode: isMinimalMode)
                }
            )
        )

        view = AnyView(view.onAppear {
            sidebarState.installVisibilityWillChangeHandler(ownerId: windowId) { _ in }
            selectedWorkspaceDirectoryObserver.wire(tabManager: tabManager)
            tabManager.applyWindowBackgroundForSelectedTab()
            reconcileMountedWorkspaceIds()
            previousSelectedWorkspaceId = tabManager.selectedTabId
            let restoredWidth = normalizedSidebarWidth(sidebarState.persistedWidth)
            if abs(sidebarWidth - restoredWidth) > 0.5 {
                sidebarWidth = restoredWidth
            }
            if selectedTabIds.isEmpty, let selectedId = tabManager.selectedTabId {
                selectedTabIds = [selectedId]
                lastSidebarSelectionIndex = tabManager.tabs.firstIndex { $0.id == selectedId }
            }
            updateTitlebarText()
            syncTrafficLightInset()
        })

        view = AnyView(view.onChange(of: tabManager.selectedTabId) { _ in
            let authoritativeSelection = tabManager.selectedTabId
            tabManager.applyWindowBackgroundForSelectedTab()
            reconcileMountedWorkspaceIds(selectedId: authoritativeSelection)
            AppDelegate.shared?.syncBonsplitTabShortcutHintEligibility(in: observedWindow)
            guard let authoritativeSelection else {
                updateTitlebarText()
                return
            }
            if selectedTabIds.count <= 1 {
                selectedTabIds = [authoritativeSelection]
                lastSidebarSelectionIndex = tabManager.tabs.firstIndex { $0.id == authoritativeSelection }
            }
            updateTitlebarText()
        })

        view = AnyView(view.onChange(of: selectedTabIds) { _ in
            syncSidebarSelectedWorkspaceIds()
        })

        view = AnyView(view.task(id: backgroundWorkspacePrimeCoordinator.taskKey(for: tabManager)) {
            await backgroundWorkspacePrimeCoordinator.primePendingBackgroundWorkspaces(tabManager: tabManager)
        })

        view = AnyView(view.onReceive(tabManager.$debugPinnedWorkspaceLoadIds) { _ in
            reconcileMountedWorkspaceIds()
        })

        view = AnyView(view.onReceive(tabManager.$mountedBackgroundWorkspaceLoadIds) { _ in
            reconcileMountedWorkspaceIds()
        })

        view = AnyView(view.onReceive(NotificationCenter.default.publisher(for: .ghosttyDidSetTitle)) { notification in
            guard tabManager.shouldScheduleRawTitleRefresh(forWorkspaceId: GhosttyTitleChange(notification: notification)?.tabId) else { return }
            scheduleTitlebarTextRefresh()
        })

        view = AnyView(view.onReceive(NotificationCenter.default.publisher(for: .workspaceTitleDidChange, object: tabManager)) { notification in
            guard tabManager.shouldRefreshTitleChrome(for: notification) else { return }
            updateTitlebarText()
        })

        view = AnyView(view.onReceive(NotificationCenter.default.publisher(for: .ghosttyDefaultBackgroundDidChange)) { notification in
            let payloadHex = (notification.userInfo?[GhosttyNotificationKey.backgroundColor] as? NSColor)?.hexString()
            let eventId = (notification.userInfo?[GhosttyNotificationKey.backgroundEventId] as? NSNumber)?.uint64Value
            let source = notification.userInfo?[GhosttyNotificationKey.backgroundSource] as? String
            scheduleTitlebarThemeRefreshFromWorkspace(
                workspaceId: tabManager.selectedTabId ?? UUID(),
                reason: "ghosttyDefaultBackgroundDidChange",
                backgroundEventId: eventId,
                backgroundSource: source,
                notificationPayloadHex: payloadHex
            )
        }.onReceive(NotificationCenter.default.publisher(for: .systemAppearanceDidChange)) { _ in
            titlebarThemeGeneration &+= 1
        })

        view = AnyView(view.onReceive(NotificationCenter.default.publisher(for: .ghosttyDidFocusTab)) { _ in
            sidebarSelectionState.selection = .tabs
            scheduleTitlebarTextRefresh()
        })

        view = AnyView(view.onReceive(NotificationCenter.default.publisher(for: .workspaceGroupNameDidChange, object: tabManager)) { _ in
            scheduleTitlebarTextRefresh()
        })

        view = AnyView(view.onReceive(NotificationCenter.default.publisher(for: CmdrAccentColor.didChangeNotification)) { notification in
            guard let observer = notification.object as? CmdrAccentColorObserver else { return }
            cmdrAccent = observer.current
        })

        view = AnyView(view.onReceive(tabManager.tabsPublisher) { tabs in
            let existingIds = Set(tabs.map { $0.id })
            if let previousSelectedWorkspaceId, !existingIds.contains(previousSelectedWorkspaceId) {
                self.previousSelectedWorkspaceId = tabManager.selectedTabId
            }
            tabManager.pruneBackgroundWorkspaceLoads(existingIds: existingIds)
            reconcileMountedWorkspaceIds(tabs: tabs)
            selectedTabIds = selectedTabIds.filter { existingIds.contains($0) }
            if selectedTabIds.isEmpty, let selectedId = tabManager.selectedTabId {
                selectedTabIds = [selectedId]
            }
            if let lastIndex = lastSidebarSelectionIndex, lastIndex >= tabs.count {
                if let selectedId = tabManager.selectedTabId {
                    lastSidebarSelectionIndex = tabs.firstIndex { $0.id == selectedId }
                } else {
                    lastSidebarSelectionIndex = nil
                }
            }
            syncSidebarSelectedWorkspaceIds()
        })

        view = AnyView(view.onReceive(NotificationCenter.default.publisher(for: NSWindow.didResizeNotification)) { notification in
            guard let window = notification.object as? NSWindow,
                  window === observedWindow else { return }
            let availableWidth = window.contentView?.bounds.width ?? window.contentLayoutRect.width
            let nextWidth = normalizedSidebarWidth(sidebarWidth)
            if abs(nextWidth - sidebarWidth) > 0.5 {
                sidebarWidth = nextWidth
            }
            _ = availableWidth
        })

        view = AnyView(view.onChange(of: sidebarMinimumWidthSetting) { _ in
            sidebarWidth = normalizedSidebarWidth(sidebarWidth)
        })

        view = AnyView(view.onChange(of: sidebarState.persistedWidth) { newValue in
            let sanitized = normalizedSidebarWidth(newValue)
            if abs(newValue - sanitized) > 0.5 {
                sidebarState.persistedWidth = sanitized
                return
            }
            if abs(sidebarWidth - sanitized) > 0.5 {
                sidebarWidth = sanitized
            }
        })

        view = AnyView(view.onChange(of: tabManager.tabs.map(\.id)) { _ in
            syncTrafficLightInset()
        })

        view = AnyView(view.onDisappear {
            sidebarState.removeVisibilityWillChangeHandler(ownerId: windowId)
            workspaceSwitchPortalSignalRouter.clearSources()
            tabManager.applyWindowBackgroundForSelectedTab()
        })

        let appKitWindowMutationID = appearance.appKitWindowMutationID(
            windowBackgroundPolicy: windowChrome.windowBackgroundPolicy
        )
        let mainWindowAccessor = WindowAccessor(refreshID: appKitWindowMutationID) { [appearance] window in
            configureMainWindowChrome(window, appearance: appearance)
        }
        view = AnyView(view.background(mainWindowAccessor))

        return AnyView(
            view
                .environment(\.workspaceAttentionColor, resolvedWorkspaceAttentionColor)
                .cmdrAppearanceColorScheme(appearanceMode)
        )
    }

    @MainActor
    private func configureMainWindowChrome(
        _ window: NSWindow,
        appearance: WindowAppearanceSnapshot
    ) {
        window.identifier = NSUserInterfaceItemIdentifier(windowIdentifier)
        window.isRestorable = false
        setMinimalModeSidebarTitlebarControlsAvailable(workspacesSidebarVisible, in: window)
        window.titlebarAppearsTransparent = true
        configureCmdrMainWindowDragBehavior(window)
        window.styleMask.insert(.fullSizeContentView)

        workspaceSwitchPortalSignalRouter.attach(to: window)
        if observedWindow !== window {
            DispatchQueue.main.async {
                observedWindowReference = WeakWindowReference(window)
                isFullScreen = window.styleMask.contains(.fullScreen)
                let availableWidth = window.contentView?.bounds.width ?? window.contentLayoutRect.width
                let nextWidth = normalizedSidebarWidth(sidebarWidth)
                if abs(nextWidth - sidebarWidth) > 0.5 { sidebarWidth = nextWidth }
                _ = availableWidth
            }
        }

        let backdropPlan = appearance.backdropPlan(
            glassEffectAvailable: windowChrome.glassEffect.isAvailable,
            windowBackgroundPolicy: windowChrome.windowBackgroundPolicy
        )
        windowChrome.nativeTitlebarBackdropCoordinator.removeNativeTitlebarBackdrop(in: window)
        let backdropResult = windowChrome.backdropController.apply(plan: backdropPlan, to: window)
        if backdropResult.didChangeGlassRoot {
            TerminalWindowPortalRegistry.scheduleExternalGeometrySynchronize(for: window)
        }
        AppDelegate.shared?.attachUpdateAccessory(to: window)
        AppDelegate.shared?.applyWindowDecorations(to: window)
        windowChrome.nativeTitlebarBackdropCoordinator.syncNativeTitlebarBackdrop(
            in: window,
            enabled: true,
            usesGlassStyle: backdropResult.usesWindowGlass
        )
        AppDelegate.shared?.registerMainWindow(
            window,
            windowId: windowId,
            tabManager: tabManager,
            sidebarState: sidebarState,
            sidebarSelectionState: sidebarSelectionState,
            cmdrConfigStore: cmdrConfigStore
        )
        installFileDropOverlayWhenReady(on: window, tabManager: tabManager)
    }
}

// `SidebarDragState`, `SidebarWorkspaceDragRegistry`, and the DEBUG-only
// `SidebarDragStateRegistry` now live in the `CmdrSidebar`// package. This app-side convenience keeps the `SidebarDragState()` call site
// unchanged by injecting the process-wide cross-window registry the app owns
// at its composition root (`AppDelegate`).
extension SidebarDragState {
    /// Builds a drag state wired to the app's process-wide cross-window drag
    /// registry. Falls back to a fresh registry only if `AppDelegate.shared` is
    /// not yet available (never the case once a sidebar has mounted).
    convenience init() {
        self.init(
            workspaceDragRegistry: AppDelegate.shared?.sidebarWorkspaceDragRegistry
                ?? SidebarWorkspaceDragRegistry()
        )
    }
}

/// Freezes `showsModifierShortcutHints` for the row whose context menu is open,
/// so pressing/releasing the modifier key while the menu is up does not flip
/// the underlying row's shortcut badges (which would be visible around the
/// open context menu). All other rows transition live.
struct VerticalTabsSidebar: View, Equatable {
    let featureFlags: CmdrFeatureFlags
    let isPresented: Bool
    let windowId: UUID
    let onToggleSidebar: () -> Void
    let onNewTab: () -> Void
    let observedWindowReference: WeakWindowReference
    let chromeBackgroundColor: NSColor
    @Binding var selection: SidebarSelection
    @Binding var selectedTabIds: Set<UUID>
    @Binding var lastSidebarSelectionIndex: Int?

    @EnvironmentObject var tabManager: TabManager
    @Environment(\.colorScheme) private var colorScheme

    nonisolated static func == (lhs: VerticalTabsSidebar, rhs: VerticalTabsSidebar) -> Bool {
        lhs.isPresented == rhs.isPresented
            && lhs.windowId == rhs.windowId
            && lhs.featureFlags === rhs.featureFlags
            && lhs.selectedTabIds == rhs.selectedTabIds
            && lhs.lastSidebarSelectionIndex == rhs.lastSidebarSelectionIndex
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(String(localized: "sidebar.workspaces", defaultValue: "Workspaces"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                Spacer()
                Button(action: onNewTab) {
                    Image(systemName: "plus")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("SidebarNewWorkspaceButton")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(tabManager.tabs.enumerated()), id: \.element.id) { index, workspace in
                        workspaceRow(workspace, index: index)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }

            Spacer(minLength: 0)
        }
        .background(Color(nsColor: chromeBackgroundColor))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func workspaceRow(_ workspace: Workspace, index: Int) -> some View {
        let isSelected = tabManager.selectedTabId == workspace.id
        return HStack(spacing: 6) {
            Image(systemName: workspace.isPinned ? "pin.fill" : "rectangle")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Text(workspace.title)
                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            tabManager.selectedTabId = workspace.id
            selectedTabIds = [workspace.id]
            lastSidebarSelectionIndex = index
            selection = .tabs
        }
        .accessibilityIdentifier("sidebarWorkspace.\(workspace.id.uuidString)")
    }
}

struct TabItemView: View, Equatable {
    nonisolated static func == (lhs: TabItemView, rhs: TabItemView) -> Bool {
        lhs.snapshot == rhs.snapshot
    }

    @Environment(\.colorScheme) private var colorScheme
    // Global font magnification percent, read once per row instead of through a
    // per-label `CmdrFontModifier`. Each `.cmdrFont(...)` is a custom
    // `@Environment`-reading `ViewModifier`; with 100+ workspaces continuously
    // re-rendering rows under agent churn, ~20 of those per row multiplied the
    // SwiftUI `DynamicBody`/environment node count the sidebar must re-evaluate
    // on every render pass (issue #6612, regression from #6554). Reading the
    // percent here and applying a primitive `.font(...)` keeps magnification
    // working while dropping those per-label modifier bodies.
    @Environment(\.cmdrGlobalFontMagnificationPercent) private var globalFontMagnificationPercent
    // Increase Contrast strengthens the multi-selection and subtle selection
    // washes; it changes only when the accessibility option does. Window
    // activation is read by `SidebarSelectionWindowActivationReader`, and
    // only for subtle-selection rows that are selected, so focus changes
    // don't invalidate every row.
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
#if DEBUG
    // Plain-value environment probe (closure struct, not an object reference):
    // set only by SidebarLazyLayoutScaleTests, default no-op, excluded from ==
    // like all closures. See SidebarLazyContractProbe.
    @Environment(\.sidebarLazyContractProbe) private var sidebarLazyContractProbe
#endif
    let snapshot: SidebarWorkspaceRowSnapshot
    let actions: SidebarWorkspaceRowActions

    @State private var contextMenuVisible = false
    @State var workspaceFinderDirectoryOpenRequest: WorkspaceFinderDirectoryOpenRequest?
    @State private var isEditing = false
    @State private var renameDraft = ""
    @State private var renameBaselineHadUserCustomTitle = false

    private static let maxWrappedTitleLines = 8
    private static let maxDisplayedTitleCharacters = 2048

    var workspaceSnapshot: SidebarWorkspaceSnapshotBuilder.Snapshot { snapshot.workspace }
    var workspaceId: UUID { snapshot.workspaceId }
    var index: Int { snapshot.index }
    var isActive: Bool { snapshot.isActive }
    var isMultiSelected: Bool { snapshot.isMultiSelected }
    var workspaceShortcutDigit: Int? { snapshot.workspaceShortcutDigit }
    var workspaceShortcutModifierSymbol: String { snapshot.workspaceShortcutModifierSymbol }
    var canCloseWorkspace: Bool { snapshot.canCloseWorkspace }
    var accessibilityWorkspaceCount: Int { snapshot.workspaceCount }
    var unreadCount: Int { snapshot.unreadCount }
    var latestNotificationText: String? { snapshot.latestNotificationText }
    var showsAgentActivity: Bool { snapshot.showsAgentActivity }
    var rowSpacing: CGFloat { snapshot.rowSpacing }
    var showsModifierShortcutHints: Bool { snapshot.showsModifierShortcutHints }
    var isPointerHovering: Bool { snapshot.isPointerHovering }
    var isBeingDragged: Bool { snapshot.isBeingDragged }
    var topDropIndicatorVisible: Bool { snapshot.topDropIndicatorVisible }
    var bottomDropIndicatorVisible: Bool { snapshot.bottomDropIndicatorVisible }
    var contextMenuWorkspaceIds: [UUID] { snapshot.contextMenu.targetWorkspaceIds }
    var settings: SidebarTabItemSettingsSnapshot { snapshot.settings }
    var isChecklistExpanded: Bool { snapshot.isChecklistExpanded }
    var checklistAddFieldActivationToken: Int { snapshot.checklistAddFieldActivationToken }
    var isChecklistPopoverPresented: Bool { snapshot.isChecklistPopoverPresented }

    private var sidebarShortcutHintXOffset: Double {
        settings.sidebarShortcutHintXOffset
    }

    private var sidebarShortcutHintYOffset: Double {
        settings.sidebarShortcutHintYOffset
    }

    private var alwaysShowShortcutHints: Bool {
        settings.alwaysShowShortcutHints
    }

    private var sidebarShowGitBranch: Bool {
        settings.showsGitBranch
    }

    private var sidebarBranchLayout: SidebarWorkspaceBranchDirectorySettings.BranchLayout {
        settings.branchDirectory.branchLayout
    }

    private var sidebarBranchDirectoryPlacement: SidebarWorkspaceBranchDirectorySettings.BranchDirectoryPlacement {
        settings.branchDirectory.branchDirectoryPlacement
    }

    private var sidebarUsesLastSegmentPath: Bool {
        settings.usesLastSegmentPath
    }

    private var sidebarShowGitBranchIcon: Bool {
        settings.showsGitBranchIcon
    }

    private var sidebarShowSSH: Bool {
        settings.showsSSH
    }

    private var activeTabIndicatorStyle: WorkspaceIndicatorStyle {
        settings.activeTabIndicatorStyle
    }

    private var sidebarSelectionColorHex: String? {
        settings.selectionColorHex
    }

    private var sidebarNotificationBadgeColorHex: String? {
        settings.notificationBadgeColorHex
    }

    private var sidebarWorkspaceDescriptionColor: Color? {
        guard let hex = settings.workspaceDescriptionColorHex,
              let nsColor = NSColor(hex: hex)
        else {
            return nil
        }
        return Color(nsColor: nsColor)
    }

    private var selectedWorkspaceBackgroundNSColor: NSColor {
        sidebarSelectedWorkspaceBackgroundNSColor(
            for: colorScheme,
            sidebarSelectionColorHex: sidebarSelectionColorHex,
            activeTabIndicatorStyle: activeTabIndicatorStyle,
            subtleSelection: settings.subtleSelection,
            accent: settings.accentColor
        )
    }

    private func selectedWorkspaceForegroundNSColor(opacity: CGFloat) -> NSColor {
        sidebarSelectedWorkspaceForegroundNSColor(
            on: selectedWorkspaceBackgroundNSColor,
            opacity: opacity
        )
    }

    private var titleFontWeight: Font.Weight {
        .semibold
    }

    private var fontScale: CGFloat {
        settings.sidebarFontScale
    }

    private func scaledFontSize(_ baseSize: CGFloat) -> CGFloat {
        baseSize * fontScale
    }

    /// Resolves a system font scaled by the global magnification percent,
    /// matching `CmdrFontModifier` exactly but without introducing a per-label
    /// custom `ViewModifier` (and its `@Environment` attribute + `DynamicBody`)
    /// for each `Text` in the row. The row reads the magnification percent once
    /// (`globalFontMagnificationPercent`) and applies a primitive `.font(...)`,
    /// removing ~20 redundant modifier bodies per row from the sidebar render
    /// pass (issue #6612).
    private func magnifiedFont(
        _ baseSize: CGFloat,
        weight: Font.Weight = .regular,
        design: Font.Design = .default,
        monospacedDigit: Bool = false
    ) -> Font {
        var font = Font.system(
            size: GlobalFontMagnification.scaledSize(baseSize, percent: globalFontMagnificationPercent),
            weight: weight,
            design: design
        )
        if monospacedDigit {
            font = font.monospacedDigit()
        }
        return font
    }

    private func showsLeadingRail(
        for workspaceSnapshot: SidebarWorkspaceSnapshotBuilder.Snapshot
    ) -> Bool {
        explicitRailColor(for: workspaceSnapshot) != nil
    }

    private func activeBorderLineWidth(for style: SidebarWorkspaceRowBackgroundStyle) -> CGFloat {
        switch activeTabIndicatorStyle {
        case .leftRail:
            return style.edgeColor == nil ? 0 : 1
        case .solidFill:
            return isActive ? 1.5 : 0
        }
    }

    private func activeBorderColor(for style: SidebarWorkspaceRowBackgroundStyle) -> Color {
        switch activeTabIndicatorStyle {
        case .leftRail:
            return style.edgeColor.map { Color(nsColor: $0) } ?? .clear
        case .solidFill:
            guard isActive else { return .clear }
            return Color.primary.opacity(0.5)
        }
    }

    private var usesInvertedActiveForeground: Bool {
        isActive
    }

    private var activePrimaryTextColor: Color {
        usesInvertedActiveForeground
            ? Color(nsColor: selectedWorkspaceForegroundNSColor(opacity: 1.0))
            : .primary
    }

    private func activeSecondaryColor(_ opacity: Double = 0.75) -> Color {
        usesInvertedActiveForeground
            ? Color(nsColor: selectedWorkspaceForegroundNSColor(opacity: CGFloat(opacity)))
            : .secondary
    }

    private var activeUnreadBadgeFillColor: Color {
        if let hex = sidebarNotificationBadgeColorHex, let nsColor = NSColor(hex: hex) {
            return Color(nsColor: nsColor)
        }
        return usesInvertedActiveForeground ? activePrimaryTextColor.opacity(0.25) : settings.accentColor.color
    }

    private var activeUnreadBadgeTextColor: Color {
        usesInvertedActiveForeground ? activePrimaryTextColor : .white
    }

    private var activeProgressTrackColor: Color {
        usesInvertedActiveForeground ? activeSecondaryColor(0.15) : Color.secondary.opacity(0.2)
    }

    private var activeProgressFillColor: Color {
        usesInvertedActiveForeground ? activeSecondaryColor(0.8) : settings.accentColor.color
    }

    private var shortcutHintEmphasis: Double {
        usesInvertedActiveForeground ? 1.0 : 0.9
    }

    private var showCloseButton: Bool {
        isPointerHovering
            && !contextMenuVisible
            && canCloseWorkspace
            && !(showsModifierShortcutHints || alwaysShowShortcutHints)
    }

    private var workspaceShortcutLabel: String? {
        guard let workspaceShortcutDigit else { return nil }
        return "\(workspaceShortcutModifierSymbol)\(workspaceShortcutDigit)"
    }

    private var showsWorkspaceShortcutHint: Bool {
        (showsModifierShortcutHints || alwaysShowShortcutHints) && workspaceShortcutLabel != nil
    }

    @ViewBuilder
    private func remoteWorkspaceSection(
        snapshot workspaceSnapshot: SidebarWorkspaceSnapshotBuilder.Snapshot
    ) -> some View {
        if !settings.hidesAllDetails, sidebarShowSSH, let remoteWorkspaceSidebarText = workspaceSnapshot.remoteWorkspaceSidebarText {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(remoteWorkspaceSidebarText)
                        .font(magnifiedFont(scaledFontSize(10), design: .monospaced))
                        .foregroundColor(activeSecondaryColor(0.8))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer(minLength: 0)

                    Text(workspaceSnapshot.remoteConnectionStatusText)
                        .font(magnifiedFont(scaledFontSize(9), weight: .medium))
                        .foregroundColor(activeSecondaryColor(0.58))
                        .lineLimit(1)

                    if workspaceSnapshot.showsRemoteReconnectAffordance {
                        Button {
                            actions.reconnectTargets([workspaceId])
                        } label: {
                            Label(
                                String(localized: "sidebar.remote.reconnect.button", defaultValue: "Reconnect"),
                                systemImage: "arrow.clockwise"
                            )
                            .labelStyle(.titleAndIcon)
                            .font(magnifiedFont(scaledFontSize(9), weight: .semibold))
                        }
                        .buttonStyle(.borderless)
                        .foregroundColor(activeSecondaryColor(0.9))
                        .safeHelp(String(
                            format: String(
                                localized: "sidebar.remote.reconnect.help",
                                defaultValue: "Reconnect to %@"
                            ),
                            locale: .current,
                            remoteWorkspaceSidebarText
                        ))
                    }
                }
            }
            .padding(.top, latestNotificationText == nil ? 1 : 2)
            .safeHelp(workspaceSnapshot.remoteStateHelpText)
        }
    }

    func copyWorkspaceIdsToPasteboard(_ ids: [UUID], includeRefs: Bool = false) {
        WorkspaceSurfaceIdentifierClipboardText.copyWorkspaceIds(ids, includeRefs: includeRefs)
    }

    func copyWorkspaceLinksToPasteboard(_ ids: [UUID]) {
        actions.copyWorkspaceLinks(ids)
    }

    private var visibleAuxiliaryDetails: SidebarWorkspaceAuxiliaryDetailVisibility {
        settings.visibleAuxiliaryDetails
    }

    var body: some View {
#if DEBUG
        let _ = { sidebarLazyContractProbe.workspaceRowBody?() }()
#endif
        let workspaceSnapshot = self.workspaceSnapshot
        let rowRailColor = railColor(for: workspaceSnapshot)
        let accessibilityTitle = workspaceSnapshot.accessibilityLabel(index: index, workspaceCount: accessibilityWorkspaceCount)
        let closeWorkspaceTooltip = String(localized: "sidebar.closeWorkspace.tooltip", defaultValue: "Close Workspace")
        let protectedWorkspaceTooltip = String(
            localized: "sidebar.pinnedWorkspaceProtected.tooltip",
            defaultValue: "Pinned workspace. Closing requires confirmation."
        )
        let closeButtonTooltip = workspaceSnapshot.isPinned ? protectedWorkspaceTooltip : KeyboardShortcutSettings.Action.closeWorkspace.tooltip(closeWorkspaceTooltip)
        let accessibilityHintText = String(localized: "sidebar.workspace.accessibilityHint", defaultValue: "Activate to focus this workspace. Drag to reorder, or use Move Up and Move Down actions.")
        let moveUpActionText = String(localized: "sidebar.workspace.moveUpAction", defaultValue: "Move Up")
        let moveDownActionText = String(localized: "sidebar.workspace.moveDownAction", defaultValue: "Move Down")
        let latestNotificationSubtitle = latestNotificationText
        let conversationMessageSubtitle = !settings.hidesAllDetails && settings.iMessageModeEnabled
            ? workspaceSnapshot.latestConversationMessage?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            : nil
        let effectiveSubtitle = latestNotificationSubtitle ?? conversationMessageSubtitle
        let subtitleLineLimit = latestNotificationSubtitle == nil ? 2 : settings.notificationMessageLineLimit
        // Bound notification payloads before shaping so pathological text stays cheap in lazy, Equatable rows.
        // Compact status rows are one line; the notification leads the glyph's tooltip instead.
        let displayedSubtitle = workspaceSnapshot.compactStatusGlyph != nil
            ? nil
            : effectiveSubtitle.map { subtitle in
                let display = subtitle.sidebarBoundedDisplayString(maxDisplayedLines: subtitleLineLimit, maxDisplayedCharacters: 4096)
                return latestNotificationSubtitle == nil
                    ? display
                    : SidebarMarkdownRenderer(markdown: display).plainText
            }
        let detailVisibility = visibleAuxiliaryDetails
        // Compact status rows are one line, so title wrapping does not undo it.
        let titleLineLimit = settings.wrapsWorkspaceTitles && workspaceSnapshot.compactStatusGlyph == nil
            ? Self.maxWrappedTitleLines
            : 1
        let displayedTitle = workspaceSnapshot.displayTitle.sidebarBoundedDisplayString(
            maxDisplayedLines: titleLineLimit,
            maxDisplayedCharacters: Self.maxDisplayedTitleCharacters
        )
        let scaledUnreadBadgeSize = 16 * fontScale
        let scaledLoadingSpinnerSize = max(10, 12 * fontScale)
        let titleFirstLineCenter = GlobalFontMagnification.scaledSize(
            scaledFontSize(12.5),
            percent: globalFontMagnificationPercent
        ) * 0.6
        let todoControlsEnabled = false
        let scaledCloseButtonHitSize = max(16, 16 * fontScale)
        let scaledCloseButtonWidth = max(
            SidebarTrailingAccessoryWidthPolicy().closeButtonWidth,
            scaledCloseButtonHitSize
        )

        // Compact status draws running and unread as its one glyph instead.
        let compactStatusGlyph = workspaceSnapshot.compactStatusGlyph?.applyingUnread(unreadCount, latestNotificationText: latestNotificationText)
        let showsLoadingSpinner = compactStatusGlyph == nil
            && showsAgentActivity && workspaceSnapshot.activeCodingAgentCount > 0
        let showsUnreadBadge = compactStatusGlyph == nil && unreadCount > 0
        let badgeOnLeading = showsUnreadBadge && settings.notificationBadgePosition == .leading
        let badgeOnTrailing = showsUnreadBadge && settings.notificationBadgePosition == .trailing
        let spinnerOnLeading = showsLoadingSpinner && settings.loadingSpinnerPosition == .leading
        let spinnerOnTrailing = showsLoadingSpinner && settings.loadingSpinnerPosition == .trailing
        let leadingSlotActive = badgeOnLeading || spinnerOnLeading
        let trailingStatusActive = badgeOnTrailing || spinnerOnTrailing
        let titleRowSpacing: CGFloat = spinnerOnLeading ? 6 : 8
        let badgeFont = magnifiedFont(scaledFontSize(9), weight: .semibold)
        let spinnerTooltip = SidebarWorkspaceLoadingTooltip.text(count: workspaceSnapshot.activeCodingAgentCount)
        let spinnerColor = usesInvertedActiveForeground ? selectedWorkspaceForegroundNSColor(opacity: 0.55) : .secondaryLabelColor
        let rowView = VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .sidebarTitleFirstLineCenter, spacing: titleRowSpacing) {

                if leadingSlotActive {
                    SidebarWorkspaceLeadingStatusSlot(showsBadge: badgeOnLeading, showsSpinner: spinnerOnLeading, unreadCount: unreadCount, side: badgeOnLeading ? scaledUnreadBadgeSize : scaledLoadingSpinnerSize, spinnerSide: scaledLoadingSpinnerSize, badgeFont: badgeFont, badgeFillColor: activeUnreadBadgeFillColor, badgeTextColor: activeUnreadBadgeTextColor, spinnerColor: spinnerColor, spinnerTooltip: spinnerTooltip)
                }

                if workspaceSnapshot.isPinned {
                    CmdrSystemSymbolImage(magnified: "pin.fill", pointSize: scaledFontSize(9), weight: .semibold, tint: activeSecondaryColor(0.8))
                        .safeHelp(protectedWorkspaceTooltip)
                }

                if workspaceSnapshot.isMuted {
                    CmdrSystemSymbolImage(magnified: "bell.slash.fill", pointSize: scaledFontSize(9), weight: .semibold, tint: activeSecondaryColor(0.8))
                        .safeHelp(String(localized: "sidebar.mutedWorkspace.tooltip", defaultValue: "Notifications muted for this workspace"))
                }

                if let compactStatusGlyph, compactStatusGlyph.isDrawn {
                    SidebarCompactStatusGlyphView(glyph: compactStatusGlyph, pointSize: GlobalFontMagnification.scaledSize(scaledFontSize(11), percent: globalFontMagnificationPercent), color: compactStatusGlyph.color(isActive: usesInvertedActiveForeground, selected: selectedWorkspaceForegroundNSColor(opacity: 0.95), secondary: usesInvertedActiveForeground ? selectedWorkspaceForegroundNSColor(opacity: 0.8) : .secondaryLabelColor))
                        // Same geometry as the AppKit row: pulled into the leading padding, tighter gap to the title.
                        .padding(.leading, -SidebarCompactStatusGlyph.leadingPullIn)
                        .padding(.trailing, SidebarCompactStatusGlyph.titleSpacing - titleRowSpacing)
                }

                if isEditing {
                    SidebarInlineRenameField(
                        initialText: renameDraft,
                        fontSize: GlobalFontMagnification.scaledSize(scaledFontSize(12.5), percent: globalFontMagnificationPercent), textColor: selectedWorkspaceForegroundNSColor(opacity: 1.0),
                        accessibilityLabel: String(
                            localized: "sidebar.workspace.rename.field.accessibilityLabel",
                            defaultValue: "Rename workspace"
                        ),
                        placeholder: String(
                            localized: "commandPalette.rename.workspacePlaceholder",
                            defaultValue: "Workspace name"
                        ),
                        onCommit: { newName in
                            if let title = SidebarInlineRenameCommit().titleToCommit(
                                draft: newName,
                                baseline: renameDraft,
                                baselineHadUserCustomTitle: renameBaselineHadUserCustomTitle
                            ) {
                                actions.setCustomTitle(title)
                            }
                            isEditing = false
                        },
                        onCancel: { isEditing = false }
                    )
                    .opacity(workspaceSnapshot.isMuted ? 0.6 : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .alignmentGuide(.sidebarTitleFirstLineCenter) { _ in titleFirstLineCenter }
                    .layoutPriority(1)
                } else {
                    Text(displayedTitle)
                        .font(magnifiedFont(scaledFontSize(12.5), weight: titleFontWeight))
                        .foregroundColor(activePrimaryTextColor)
                        .opacity(workspaceSnapshot.isMuted ? 0.6 : 1)
                        .lineLimit(titleLineLimit)
                        .truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .alignmentGuide(.sidebarTitleFirstLineCenter) { _ in titleFirstLineCenter }
                        .layoutPriority(1)
                }

                if trailingStatusActive || canCloseWorkspace {
                    SidebarWorkspaceTrailingStatusSlot(showsSpinner: spinnerOnTrailing, showsBadge: badgeOnTrailing, unreadCount: unreadCount, side: scaledUnreadBadgeSize, width: scaledCloseButtonWidth, height: scaledCloseButtonHitSize, badgeFont: badgeFont, badgeFillColor: activeUnreadBadgeFillColor, badgeTextColor: activeUnreadBadgeTextColor, spinnerColor: spinnerColor, spinnerTooltip: spinnerTooltip, canCloseWorkspace: canCloseWorkspace, showsCloseButton: showCloseButton, closeButtonTooltip: closeButtonTooltip, closeButtonColor: activeSecondaryColor(0.7), closeButtonFontSize: scaledFontSize(9), closeAction: actions.closeWorkspace)
                }
            }

            if let description = workspaceSnapshot.customDescription {
                SidebarWorkspaceDescriptionText(
                    markdown: description,
                    isActive: usesInvertedActiveForeground,
                    activeForegroundColor: activeSecondaryColor(0.84),
                    customForegroundColor: sidebarWorkspaceDescriptionColor,
                    fontScale: fontScale
                )
            }

            if let subtitle = displayedSubtitle {
                Text(subtitle)
                    .font(magnifiedFont(scaledFontSize(10)))
                    .foregroundColor(activeSecondaryColor(0.8))
                    .lineLimit(subtitleLineLimit)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }

            remoteWorkspaceSection(snapshot: workspaceSnapshot)

            if detailVisibility.showsMetadata {
                let metadataEntries = workspaceSnapshot.metadataEntries
                let metadataBlocks = workspaceSnapshot.metadataBlocks
                if !metadataEntries.isEmpty {
                    SidebarMetadataRows(
                        entries: metadataEntries,
                        isActive: usesInvertedActiveForeground,
                        activeForegroundColor: activeSecondaryColor(0.95),
                        activeSecondaryForegroundColor: activeSecondaryColor(0.65),
                        fontScale: fontScale,
                        onFocus: { updateSelection() }
                    )
                    .transition(.opacity)
                }
                if !metadataBlocks.isEmpty {
                    SidebarMetadataMarkdownBlocks(
                        blocks: metadataBlocks,
                        isActive: usesInvertedActiveForeground,
                        activeForegroundColor: activeSecondaryColor(0.8),
                        activeSecondaryForegroundColor: activeSecondaryColor(0.65),
                        fontScale: fontScale,
                        onFocus: { updateSelection() }
                    )
                    .transition(.opacity)
                }
            }

            if detailVisibility.showsLog, let latestLog = workspaceSnapshot.latestLog {
                HStack(alignment: .center, spacing: 4) {
                    CmdrSystemSymbolImage(magnified: logLevelIcon(latestLog.level), pointSize: scaledFontSize(8), tint: logLevelColor(latestLog.level, isActive: usesInvertedActiveForeground))
                    Text(latestLog.message)
                        .font(magnifiedFont(scaledFontSize(10)))
                        .foregroundColor(activeSecondaryColor(0.8))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .transition(.opacity)
            }

            if detailVisibility.showsProgress, let progress = workspaceSnapshot.progress {
                VStack(alignment: .leading, spacing: 2) {
                    let progressFraction = CGFloat(max(0, min(progress.value, 1)))
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(activeProgressTrackColor)
                        Capsule()
                            .fill(activeProgressFillColor)
                            .scaleEffect(x: progressFraction, y: 1, anchor: .leading)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: max(3, 3 * fontScale))

                    if let label = progress.label {
                        Text(label)
                            .font(magnifiedFont(scaledFontSize(9)))
                            .foregroundColor(activeSecondaryColor(0.6))
                            .lineLimit(1)
                    }
                }
                .transition(.opacity)
            }

            // Branch + directory row
            if detailVisibility.showsBranchDirectory {
                if sidebarBranchLayout == .vertical {
                    if !workspaceSnapshot.branchDirectoryLines.isEmpty {
                        HStack(alignment: .top, spacing: 3) {
                            if sidebarShowGitBranchIcon, workspaceSnapshot.branchLinesContainBranch {
                                CmdrSystemSymbolImage(magnified: "arrow.triangle.branch", pointSize: scaledFontSize(9), tint: activeSecondaryColor(0.6))
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                ForEach(Array(workspaceSnapshot.branchDirectoryLines.enumerated()), id: \.offset) { _, line in
                                    if sidebarBranchDirectoryPlacement == .stacked {
                                        if let branch = line.branch {
                                            Text(branch)
                                                .font(magnifiedFont(scaledFontSize(10), design: .monospaced))
                                                .foregroundColor(activeSecondaryColor(0.75))
                                                .lineLimit(1)
                                                .truncationMode(.tail)
                                        }
                                        if !line.directoryCandidates.isEmpty {
                                            SidebarDirectoryText(
                                                candidates: line.directoryCandidates,
                                                color: activeSecondaryColor(0.75),
                                                fontScale: fontScale
                                            )
                                        }
                                    } else {
                                        HStack(spacing: 3) {
                                            if let branch = line.branch {
                                                Text(branch)
                                                    .font(magnifiedFont(scaledFontSize(10), design: .monospaced))
                                                    .foregroundColor(activeSecondaryColor(0.75))
                                                    .lineLimit(1)
                                                    .truncationMode(.tail)
                                            }
                                            if line.branch != nil, !line.directoryCandidates.isEmpty {
                                                CmdrSystemSymbolImage(magnified: "circle.fill", pointSize: scaledFontSize(3), tint: activeSecondaryColor(0.6))
                                                    .padding(.horizontal, 1)
                                            }
                                            if !line.directoryCandidates.isEmpty {
                                                SidebarDirectoryText(
                                                    candidates: line.directoryCandidates,
                                                    color: activeSecondaryColor(0.75),
                                                    fontScale: fontScale
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                } else if sidebarBranchDirectoryPlacement == .stacked,
                          (workspaceSnapshot.compactGitBranchSummaryText != nil
                           || !workspaceSnapshot.compactDirectoryCandidates.isEmpty) {
                    HStack(alignment: .top, spacing: 3) {
                        if sidebarShowGitBranchIcon, workspaceSnapshot.compactGitBranchSummaryText != nil {
                            CmdrSystemSymbolImage(magnified: "arrow.triangle.branch", pointSize: scaledFontSize(9), tint: activeSecondaryColor(0.6))
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            if let branchRow = workspaceSnapshot.compactGitBranchSummaryText {
                                Text(branchRow)
                                    .font(magnifiedFont(scaledFontSize(10), design: .monospaced))
                                    .foregroundColor(activeSecondaryColor(0.75))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            if !workspaceSnapshot.compactDirectoryCandidates.isEmpty {
                                SidebarDirectoryText(
                                    candidates: workspaceSnapshot.compactDirectoryCandidates,
                                    color: activeSecondaryColor(0.75),
                                    fontScale: fontScale
                                )
                            }
                        }
                    }
                } else if !workspaceSnapshot.compactBranchDirectoryCandidates.isEmpty {
                    HStack(spacing: 3) {
                        if sidebarShowGitBranchIcon, workspaceSnapshot.compactGitBranchSummaryText != nil {
                            CmdrSystemSymbolImage(magnified: "arrow.triangle.branch", pointSize: scaledFontSize(9), tint: activeSecondaryColor(0.6))
                        }
                        SidebarDirectoryText(
                            candidates: workspaceSnapshot.compactBranchDirectoryCandidates,
                            color: activeSecondaryColor(0.75),
                            fontScale: fontScale
                        )
                    }
                }
            }

            // Pull request rows
            if detailVisibility.showsPullRequests, !workspaceSnapshot.pullRequestRows.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(workspaceSnapshot.pullRequestRows) { pullRequest in
                        let pullRequestNumber = String(pullRequest.number)
                        let pullRequestTitle = "\(pullRequest.label) #\(pullRequestNumber)"
                        let rowContent = HStack(alignment: .center, spacing: 4) {
                            PullRequestStatusIcon(
                                status: pullRequest.status,
                                color: pullRequestForegroundColor,
                                fontScale: fontScale
                            )
                            Text(pullRequestTitle).underline(settings.makesPullRequestsClickable).lineLimit(1).truncationMode(.tail)
                            Text(pullRequestStatusLabel(pullRequest.status)).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .font(magnifiedFont(scaledFontSize(10), weight: .semibold))
                        .foregroundColor(pullRequestForegroundColor)
                        .opacity(pullRequest.isStale ? 0.5 : 1)
                        if settings.makesPullRequestsClickable {
                            Button(action: { openPullRequestLink(pullRequest.url) }) { rowContent }
                                .buttonStyle(.plain)
                                .tint(pullRequestForegroundColor)
                                .safeHelp(
                                    String(
                                        format: String(localized: "sidebar.pullRequest.openTooltip", defaultValue: "Open %1$@ #%2$lld"),
                                        pullRequest.label,
                                        Int64(pullRequest.number)
                                    )
                                )
                                .accessibilityIdentifier("SidebarPullRequestRow")
                        } else {
                            rowContent.accessibilityElement(children: .combine).accessibilityIdentifier("SidebarPullRequestRow")
                        }
                    }
                }
            }

            // Ports row
            if detailVisibility.showsPorts, !workspaceSnapshot.listeningPorts.isEmpty {
                HStack(spacing: 4) {
                    ForEach(workspaceSnapshot.listeningPorts, id: \.self) { port in
                        let portLabel = "\(port)"
                        let portTooltip = String(localized: "sidebar.port.openTooltip", defaultValue: "Open in browser")
                        Button(action: {
                            openPortLink(port)
                        }) {
                            Text(portLabel)
                                .underline()
                        }
                        .buttonStyle(.plain)
                        .safeHelp(portTooltip)
                    }
                    Spacer(minLength: 0)
                }
                .font(magnifiedFont(scaledFontSize(10), design: .monospaced))
                .foregroundColor(activeSecondaryColor(0.75))
                .lineLimit(1)
            }

        }
        // Done rows read as settled: dim the row content (not the selection
        // background) to ~60%; hit-testing is unaffected by opacity.
        .opacity(workspaceSnapshot.taskStatus == .done ? 0.6 : 1)
        // No implicit .animation(value:) on agent-mutable fields: animating a
        // row-height change interpolates the LazyVStack's measured height over
        // every frame of the 0.2s curve, and with dozens of agent sessions some
        // row is always animating, so the sidebar-wide layout re-runs at display
        // refresh rate (#5764 / #5845). Lazy rows must be height-stable after
        // they appear; content changes now apply in one discrete layout pass.
        .padding(.horizontal, SidebarWorkspaceListMetrics.rowContentHorizontalPadding)
        .padding(.vertical, 8)
        .background(rowBackground(for: workspaceSnapshot, railColor: rowRailColor))
        .sidebarShortcutHintOverlay(
            text: showsWorkspaceShortcutHint ? workspaceShortcutLabel : nil,
            emphasis: shortcutHintEmphasis,
            offsetX: sidebarShortcutHintXOffset,
            offsetY: sidebarShortcutHintYOffset,
            fontSize: scaledFontSize(10)
        )
        .shortcutHintVisibilityAnimation(value: showsWorkspaceShortcutHint)
        .padding(.horizontal, SidebarWorkspaceListMetrics.rowOuterHorizontalPadding)
        .contentShape(Rectangle())
        .opacity(isBeingDragged ? 0.6 : 1)
        .overlay(alignment: .top) {
            SidebarWorkspaceTopDropIndicator(
                isVisible: topDropIndicatorVisible,
                isFirstRow: index == 0,
                rowSpacing: rowSpacing
            )
        }
        .overlay(alignment: .bottom) {
            SidebarWorkspaceTopDropIndicator(
                isVisible: bottomDropIndicatorVisible,
                isFirstRow: false,
                rowSpacing: rowSpacing,
                isBottomEdge: true
            )
        }
        .task(id: workspaceFinderDirectoryOpenRequest) {
            guard let request = workspaceFinderDirectoryOpenRequest else { return }
            await WorkspaceFinderDirectoryOpener.openInFinder(request.directoryURL)
            guard !Task.isCancelled, workspaceFinderDirectoryOpenRequest == request else { return }
            workspaceFinderDirectoryOpenRequest = nil
        }
        .onTapGesture {
            if !isEditing { updateSelection() }
        }
        .onAppear {
            actions.onPointerDragEligibilityChange(!isEditing)
        }
        .onChange(of: isEditing) { _, isEditing in
            actions.onPointerDragEligibilityChange(!isEditing)
        }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                guard !isEditing else { return }
                beginInlineRename()
            }
        )
        .safeHelp(workspaceSnapshot.displayTitle)
        .modifier(SidebarRowAccessibilityModifier(
            isEditing: isEditing,
            label: accessibilityTitle,
            hint: accessibilityHintText,
            moveUpLabel: moveUpActionText,
            moveDownLabel: moveDownActionText,
            onMoveUp: { moveBy(-1) },
            onMoveDown: { moveBy(1) }
        ))
        .contextMenu {
            TabItemWorkspaceContextMenuContent(row: self)
                .onAppear {
                    contextMenuVisible = true
                    actions.onContextMenuAppear()
                }
                .onDisappear {
                    contextMenuVisible = false
                    actions.onContextMenuDisappear()
                }
        }
#if DEBUG
        let _ = { sidebarLazyContractProbe.workspaceRowBodyEnd?() }()
#endif
        rowView
    }
    /// Double-click selects the row (the gesture is also a click), then edits
    /// its title in place.
    private func beginInlineRename() {
        updateSelection()
        startInlineRenameEditing()
    }

    /// "Rename Workspace…" from the row's context menu edits that row in place
    /// without touching selection: selecting would switch workspaces (moving
    /// focus to the terminal and blurring, and so committing, the new field)
    /// or collapse a multi-selection. Editing starts on the next run-loop turn
    /// so the field takes first responder after the menu has dismissed.
    func beginInlineRenameFromContextMenu() {
        DispatchQueue.main.async {
            guard !isEditing else { return }
            startInlineRenameEditing()
        }
    }

    private func startInlineRenameEditing() {
        renameDraft = workspaceSnapshot.title
        renameBaselineHadUserCustomTitle = snapshot.hasUserCustomTitle
        isEditing = true
    }

    /// Only a selected row painted with the subtle selection changes with
    /// window activation. Legacy and unselected rows never read it.
    private var selectionChromeTracksWindowActivation: Bool {
        (isActive || isMultiSelected)
            && sidebarUsesSubtleSelection(
                activeTabIndicatorStyle: activeTabIndicatorStyle,
                subtleSelection: settings.subtleSelection,
                sidebarSelectionColorHex: sidebarSelectionColorHex
            )
    }

    @ViewBuilder
    private func rowBackground(
        for workspaceSnapshot: SidebarWorkspaceSnapshotBuilder.Snapshot,
        railColor: Color
    ) -> some View {
        if selectionChromeTracksWindowActivation {
            SidebarSelectionWindowActivationReader { isEmphasized in
                rowBackgroundShape(
                    style: backgroundStyle(for: workspaceSnapshot, isEmphasized: isEmphasized),
                    workspaceSnapshot: workspaceSnapshot,
                    railColor: railColor
                )
            }
        } else {
            rowBackgroundShape(
                style: backgroundStyle(for: workspaceSnapshot, isEmphasized: true),
                workspaceSnapshot: workspaceSnapshot,
                railColor: railColor
            )
        }
    }

    private func rowBackgroundShape(
        style: SidebarWorkspaceRowBackgroundStyle,
        workspaceSnapshot: SidebarWorkspaceSnapshotBuilder.Snapshot,
        railColor: Color
    ) -> some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(style.color.map { Color(nsColor: $0).opacity(style.opacity) } ?? .clear)
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(
                        activeBorderColor(for: style),
                        lineWidth: activeBorderLineWidth(for: style)
                    )
            }
            .overlay(alignment: .leading) {
                if showsLeadingRail(for: workspaceSnapshot) {
                    Capsule(style: .continuous)
                        .fill(railColor)
                        .frame(width: 3)
                        .padding(.leading, 4)
                        .padding(.vertical, 5)
                        .offset(x: -1)
                }
            }
    }

    private func backgroundStyle(
        for workspaceSnapshot: SidebarWorkspaceSnapshotBuilder.Snapshot,
        isEmphasized: Bool
    ) -> SidebarWorkspaceRowBackgroundStyle {
        sidebarWorkspaceRowBackgroundStyle(
            activeTabIndicatorStyle: activeTabIndicatorStyle,
            isActive: isActive,
            isMultiSelected: isMultiSelected,
            customColorHex: workspaceSnapshot.customColorHex,
            colorScheme: colorScheme,
            sidebarSelectionColorHex: sidebarSelectionColorHex,
            subtleSelection: settings.subtleSelection,
            brightenInDarkMode: settings.brightenInDarkMode,
            isEmphasized: isEmphasized,
            increaseContrast: colorSchemeContrast == .increased,
            accent: settings.accentColor
        )
    }

    private func railColor(
        for workspaceSnapshot: SidebarWorkspaceSnapshotBuilder.Snapshot
    ) -> Color {
        explicitRailColor(for: workspaceSnapshot) ?? .clear
    }

    private func explicitRailColor(
        for workspaceSnapshot: SidebarWorkspaceSnapshotBuilder.Snapshot
    ) -> Color? {
        guard let railColor = sidebarWorkspaceRowExplicitRailNSColor(
            activeTabIndicatorStyle: activeTabIndicatorStyle,
            customColorHex: workspaceSnapshot.customColorHex,
            colorScheme: colorScheme
        ) else {
            return nil
        }
        return Color(nsColor: railColor).opacity(0.95)
    }

    func tabColorSwatchColor(for hex: String) -> NSColor {
        WorkspaceTabColorSettings.displayNSColor(
            hex: hex,
            colorScheme: colorScheme,
            forceBright: activeTabIndicatorStyle == .leftRail,
            brightenInDarkMode: settings.brightenInDarkMode
        ) ?? NSColor(hex: hex) ?? .gray
    }

    func moveBy(_ delta: Int) {
        actions.moveBy(delta)
    }

    private func updateSelection() {
        actions.select(NSEvent.modifierFlags)
    }

    private var pullRequestForegroundColor: Color {
        isActive ? activeSecondaryColor(0.75) : .secondary
    }

    private func openPullRequestLink(_ url: URL) {
        actions.openPullRequest(url)
    }

    private func openPortLink(_ port: Int) {
        actions.openPort(port)
    }

    private func pullRequestStatusLabel(_ status: SidebarPullRequestStatus) -> String {
        switch status {
        case .open: return String(localized: "sidebar.pullRequest.statusOpen", defaultValue: "open")
        case .merged: return String(localized: "sidebar.pullRequest.statusMerged", defaultValue: "merged")
        case .closed: return String(localized: "sidebar.pullRequest.statusClosed", defaultValue: "closed")
        }
    }

    private func logLevelIcon(_ level: SidebarLogLevel) -> String {
        switch level {
        case .info: return "circle.fill"
        case .progress: return "arrowtriangle.right.fill"
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.circle.fill"
        }
    }

    private func logLevelColor(_ level: SidebarLogLevel, isActive: Bool) -> Color {
        if isActive {
            switch level {
            case .info:
                return activeSecondaryColor(0.5)
            case .progress:
                return activeSecondaryColor(0.8)
            case .success:
                return activeSecondaryColor(0.9)
            case .warning:
                return activeSecondaryColor(0.9)
            case .error:
                return activeSecondaryColor(0.9)
            }
        }
        switch level {
        case .info: return .secondary
        case .progress: return settings.accentColor.color
        case .success: return .green
        case .warning: return .orange
        case .error: return .red
        }
    }

    private func shortenPath(_ path: String, home: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return path }
        if trimmed == home {
            return "~"
        }
        if trimmed.hasPrefix(home + "/") {
            return "~" + trimmed.dropFirst(home.count)
        }
        return trimmed
    }

    private struct PullRequestStatusIcon: View {
        let status: SidebarPullRequestStatus
        let color: Color
        var fontScale: CGFloat = 1
        private static let closedFrameSize: CGFloat = 12
        private static let customFrameSize: CGFloat = 13

        private var closedFrameSize: CGFloat {
            Self.closedFrameSize * fontScale
        }

        private var customFrameSize: CGFloat {
            Self.customFrameSize * fontScale
        }

        var body: some View {
            switch status {
            case .open:
                PullRequestOpenIcon(color: color)
                    .scaleEffect(fontScale)
                    .frame(width: customFrameSize, height: customFrameSize)
            case .merged:
                PullRequestMergedIcon(color: color)
                    .scaleEffect(fontScale)
                    .frame(width: customFrameSize, height: customFrameSize)
            case .closed:
                CmdrSystemSymbolImage(magnified: "xmark.circle", pointSize: 7 * fontScale, weight: .regular, tint: color)
                    .frame(width: closedFrameSize, height: closedFrameSize)
            }
        }
    }

    private struct PullRequestOpenIcon: View {
        let color: Color
        private static let stroke = StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round)
        private static let nodeDiameter: CGFloat = 3.0
        private static let frameSize: CGFloat = 13

        var body: some View {
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 3.0, y: 4.8))
                    path.addLine(to: CGPoint(x: 3.0, y: 9.2))

                    path.move(to: CGPoint(x: 4.8, y: 3.0))
                    path.addLine(to: CGPoint(x: 9.4, y: 3.0))
                    path.addLine(to: CGPoint(x: 11.0, y: 4.6))
                    path.addLine(to: CGPoint(x: 11.0, y: 9.2))
                }
                .stroke(color, style: Self.stroke)

                Circle()
                    .stroke(color, lineWidth: Self.stroke.lineWidth)
                    .frame(width: Self.nodeDiameter, height: Self.nodeDiameter)
                    .position(x: 3.0, y: 3.0)

                Circle()
                    .stroke(color, lineWidth: Self.stroke.lineWidth)
                    .frame(width: Self.nodeDiameter, height: Self.nodeDiameter)
                    .position(x: 3.0, y: 11.0)

                Circle()
                    .stroke(color, lineWidth: Self.stroke.lineWidth)
                    .frame(width: Self.nodeDiameter, height: Self.nodeDiameter)
                    .position(x: 11.0, y: 11.0)
            }
            .frame(width: Self.frameSize, height: Self.frameSize)
        }
    }

    private struct PullRequestMergedIcon: View {
        let color: Color
        private static let stroke = StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round)
        private static let nodeDiameter: CGFloat = 3.0
        private static let frameSize: CGFloat = 13

        var body: some View {
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 4.6, y: 4.6))
                    path.addLine(to: CGPoint(x: 7.1, y: 7.0))
                    path.addLine(to: CGPoint(x: 9.2, y: 7.0))

                    path.move(to: CGPoint(x: 4.6, y: 9.4))
                    path.addLine(to: CGPoint(x: 7.1, y: 7.0))
                }
                .stroke(color, style: Self.stroke)

                Circle()
                    .stroke(color, lineWidth: Self.stroke.lineWidth)
                    .frame(width: Self.nodeDiameter, height: Self.nodeDiameter)
                    .position(x: 3.0, y: 3.0)

                Circle()
                    .stroke(color, lineWidth: Self.stroke.lineWidth)
                    .frame(width: Self.nodeDiameter, height: Self.nodeDiameter)
                    .position(x: 3.0, y: 11.0)

                Circle()
                    .stroke(color, lineWidth: Self.stroke.lineWidth)
                    .frame(width: Self.nodeDiameter, height: Self.nodeDiameter)
                    .position(x: 11.0, y: 7.0)
            }
            .frame(width: Self.frameSize, height: Self.frameSize)
        }
    }

    func applyTabColor(_ hex: String?, targetIds: [UUID]) {
        actions.applyColor(hex, targetIds)
    }

    func promptCustomColor(targetIds: [UUID]) {
        guard let hex = WorkspaceCustomColorPrompt.run(
            currentHex: workspaceSnapshot.hasManualCustomColor ? workspaceSnapshot.customColorHex : nil,
            presentingWindow: AppDelegate.shared?.mainWindowContainingWorkspace(workspaceId)
        ) else { return }
        applyTabColor(hex, targetIds: targetIds)
    }

    func beginWorkspaceDescriptionEditFromContextMenu() {
        actions.editDescription()
    }
}

extension String {
    func sidebarBoundedDisplayString(maxDisplayedLines: Int, maxDisplayedCharacters: Int) -> String {
        var result = ""
        result.reserveCapacity(maxDisplayedCharacters)
        var lineCount = 1
        var characterCount = 0
        var truncated = false
        var cutMidToken = false

        for character in self {
            if characterCount >= maxDisplayedCharacters {
                truncated = true
                cutMidToken = true
                break
            }
            if character == "\n" {
                if lineCount >= maxDisplayedLines {
                    truncated = true
                    break
                }
                lineCount += 1
            }
            result.append(character)
            characterCount += 1
        }

        guard truncated else { return self }
        let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "…" }

        // A single ellipsis character, not three periods, and attached in the
        // way the cut earns. Sidebar text is scanned for GitHub references
        // after it is bounded, and the reference parser trims a trailing `.`
        // before reading a number but leaves `…` alone, so the marker decides
        // whether the last token still parses.
        //
        // The character bound can stop in the middle of a token, and a cut
        // `owner/repo#8471` reads as `owner/repo#847`, which links to an issue
        // nobody wrote. Attaching the marker to that token is what keeps it
        // from parsing, so the row shows text instead of a wrong link.
        //
        // The line bound cannot: the loop breaks on `\n` before appending it,
        // so the kept text always ends with a whole line and a whole token.
        // Attaching the marker there would only break a reference that is
        // complete and correct, which is why it gets a space first.
        return cutMidToken ? trimmed + "…" : trimmed + " …"
    }
}

private struct SidebarMetadataRows: View {
    let entries: [SidebarStatusEntry]
    let isActive: Bool
    let activeForegroundColor: Color
    let activeSecondaryForegroundColor: Color
    let fontScale: CGFloat
    let onFocus: () -> Void

    @State private var isExpanded: Bool = false
    private let collapsedEntryLimit = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(visibleEntries, id: \.key) { entry in
                SidebarMetadataEntryRow(
                    entry: entry,
                    isActive: isActive,
                    activeForegroundColor: activeForegroundColor,
                    fontScale: fontScale,
                    onFocus: onFocus
                )
            }

            if shouldShowToggle {
                Button(isExpanded ? String(localized: "sidebar.metadata.showLess", defaultValue: "Show less") : String(localized: "sidebar.metadata.showMore", defaultValue: "Show more")) {
                    onFocus()
                    withAnimation(.easeInOut(duration: 0.15)) {
                        isExpanded.toggle()
                    }
                }
                .buttonStyle(.plain)
                .cmdrFont(size: 10 * fontScale, weight: .semibold)
                .foregroundColor(isActive ? activeSecondaryForegroundColor : .secondary.opacity(0.9))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .safeHelp(helpText)
    }

    private var visibleEntries: [SidebarStatusEntry] {
        guard !isExpanded, entries.count > collapsedEntryLimit else { return entries }
        return Array(entries.prefix(collapsedEntryLimit))
    }

    private var helpText: String {
        entries.map(\.sidebarHelpText)
        .joined(separator: "\n")
    }

    private var shouldShowToggle: Bool {
        entries.count > collapsedEntryLimit
    }
}

private struct SidebarMetadataEntryRow: View {
    let entry: SidebarStatusEntry
    let isActive: Bool
    let activeForegroundColor: Color
    let fontScale: CGFloat
    let onFocus: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cmdrAccentColor) private var cmdrAccent

    var body: some View {
        Group {
            if let url = entry.url {
                Button {
                    onFocus()
                    NSWorkspace.shared.open(url)
                } label: {
                    rowContent(underlined: true)
                }
                .buttonStyle(.plain)
                .safeHelp(entry.sidebarToolTip(linkURL: url) ?? url.absoluteString)
            } else {
                rowContent(underlined: false)
                    .contentShape(Rectangle())
                    .onTapGesture { onFocus() }
            }
        }
    }

    @ViewBuilder
    private func rowContent(underlined: Bool) -> some View {
        HStack(alignment: .center, spacing: 4) {
            if let icon = iconView {
                // `emoji:` / `text:` icons are SwiftUI text and take the row
                // color from here; the SF Symbol branch bakes it as `tint`.
                icon
                    .foregroundColor(foregroundColor.opacity(0.95))
            }
            metadataText(underlined: underlined)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .cmdrFont(size: 10 * fontScale)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var foregroundColor: Color {
        let explicit = cmdrAccent.statusEntryColor(hex: entry.color, isDark: colorScheme == .dark)
        if isActive, explicit != nil {
            return activeForegroundColor
        }
        if let explicit {
            return Color(nsColor: explicit)
        }
        return isActive ? activeForegroundColor.opacity(0.84) : .secondary
    }

    private var iconView: AnyView? {
        guard let iconRaw = entry.icon?.trimmingCharacters(in: .whitespacesAndNewlines),
              !iconRaw.isEmpty else {
            return nil
        }
        if iconRaw.hasPrefix("emoji:") {
            let value = String(iconRaw.dropFirst("emoji:".count))
            guard !value.isEmpty else { return nil }
            return AnyView(Text(value).cmdrFont(size: 9 * fontScale))
        }
        if iconRaw.hasPrefix("text:") {
            let value = String(iconRaw.dropFirst("text:".count))
            guard !value.isEmpty else { return nil }
            return AnyView(Text(value).cmdrFont(size: 8 * fontScale, weight: .semibold))
        }
        let symbolName: String
        if iconRaw.hasPrefix("sf:") {
            symbolName = String(iconRaw.dropFirst("sf:".count))
        } else {
            symbolName = iconRaw
        }
        guard !symbolName.isEmpty else { return nil }
        return AnyView(CmdrSystemSymbolImage(
            magnified: symbolName,
            pointSize: 8 * fontScale,
            weight: .medium,
            tint: foregroundColor.opacity(0.95)
        ))
    }

    @ViewBuilder
    private func metadataText(underlined: Bool) -> some View {
        let display = entry.sidebarDisplayText
        if entry.format == .markdown,
           let parsed = try? AttributedString(
                markdown: display,
                options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
           ) {
            let attributed = parsed.applyingSidebarRowLinkPolicy(
                activeForegroundColor: isActive ? foregroundColor : nil
            )
            Text(attributed)
                .underline(underlined)
                .foregroundColor(foregroundColor)
        } else {
            Text(display)
                .underline(underlined)
                .foregroundColor(foregroundColor)
        }
    }
}

private struct SidebarMetadataMarkdownBlocks: View {
    let blocks: [SidebarMetadataBlock]
    let isActive: Bool
    let activeForegroundColor: Color
    let activeSecondaryForegroundColor: Color
    let fontScale: CGFloat
    let onFocus: () -> Void

    @State private var isExpanded: Bool = false
    private let collapsedBlockLimit = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(visibleBlocks, id: \.key) { block in
                SidebarMetadataMarkdownBlockRow(
                    block: block,
                    isActive: isActive,
                    activeForegroundColor: activeForegroundColor,
                    fontScale: fontScale,
                    onFocus: onFocus
                )
            }

            if shouldShowToggle {
                Button(isExpanded ? String(localized: "sidebar.metadata.showLessDetails", defaultValue: "Show less details") : String(localized: "sidebar.metadata.showMoreDetails", defaultValue: "Show more details")) {
                    onFocus()
                    withAnimation(.easeInOut(duration: 0.15)) {
                        isExpanded.toggle()
                    }
                }
                .buttonStyle(.plain)
                .cmdrFont(size: 10 * fontScale, weight: .semibold)
                .foregroundColor(isActive ? activeSecondaryForegroundColor : .secondary.opacity(0.9))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var visibleBlocks: [SidebarMetadataBlock] {
        guard !isExpanded, blocks.count > collapsedBlockLimit else { return blocks }
        return Array(blocks.prefix(collapsedBlockLimit))
    }

    private var shouldShowToggle: Bool {
        blocks.count > collapsedBlockLimit
    }
}

private struct SidebarMetadataMarkdownBlockRow: View {
    let block: SidebarMetadataBlock
    let isActive: Bool
    let activeForegroundColor: Color
    let fontScale: CGFloat
    let onFocus: () -> Void
    private static let maxDisplayedLines = 12
    private static let maxDisplayedCharacters = 4096

    var body: some View {
        // Render inline (memoized) so the FIRST render is already attributed.
        // Parsing in onAppear into @State performed a guaranteed nil ->
        // attributed swap on every first appearance, changing the row's height
        // mid-scroll and re-feeding the sidebar-wide layout cycle (#5764).
        let displayMarkdown = Self.displayMarkdown(from: block.markdown)
        Text(displayMarkdown)
            .foregroundColor(foregroundColor)
        .cmdrFont(size: 10 * fontScale)
        .multilineTextAlignment(.leading)
        .lineLimit(Self.maxDisplayedLines)
        .truncationMode(.tail)
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .onTapGesture { onFocus() }
    }

    private var foregroundColor: Color {
        isActive ? activeForegroundColor : .secondary
    }

    private static func displayMarkdown(from markdown: String) -> String {
        markdown.sidebarBoundedDisplayString(
            maxDisplayedLines: maxDisplayedLines,
            maxDisplayedCharacters: maxDisplayedCharacters
        )
    }
}

enum BonsplitTabDragPayload {
    // Keep this declaration nonisolated: SwiftUI's UTType construction and
    // AppKit registration can occur while the app target is still being
    // composed. It is intentionally byte-identical to Bonsplit's public
    // registry type, whose runtime accessors are MainActor-isolated.
    static let typeIdentifier = "com.splittabbar.tabtransfer"
    static let dropContentType = UTType(exportedAs: typeIdentifier)
    static let dropContentTypes: [UTType] = [dropContentType]

    struct Transfer: Equatable {
        struct TabInfo: Equatable {
            let id: UUID
            let kind: String?
        }

        let tab: TabInfo
        let sourcePaneId: UUID

        init(_ transfer: TabDragTransfer) {
            self.tab = TabInfo(
                id: transfer.tab.id.uuid,
                kind: transfer.tab.kind
            )
            self.sourcePaneId = transfer.sourcePaneId.id
        }
    }

    @MainActor
    static func currentTransfer(registry: TabDragTransferRegistry? = nil) -> Transfer? {
        transfer(from: NSPasteboard(name: .drag), registry: registry)
    }

    @MainActor
    static func canRouteWorkspaceDrop(
        pasteboardTypes: [NSPasteboard.PasteboardType]?,
        registry: TabDragTransferRegistry? = nil,
        pasteboard: NSPasteboard? = nil
    ) -> Bool {
        guard DragOverlayRoutingPolicy.hasBonsplitTabTransfer(pasteboardTypes),
              !DragOverlayRoutingPolicy.hasFilePreviewTransfer(pasteboardTypes) else {
            return false
        }
        return liveTransfer(
            from: pasteboard ?? NSPasteboard(name: .drag),
            registry: registry
        ) != nil
    }

    @MainActor
    static func transfer(
        from pasteboard: NSPasteboard,
        registry: TabDragTransferRegistry? = nil
    ) -> Transfer? {
        // A workspace row exports both its reorder payload and a pane merge
        // capability; sidebar destinations must keep reading it as a reorder.
        guard !DragOverlayRoutingPolicy.hasFilePreviewTransfer(pasteboard.types),
              !DragOverlayRoutingPolicy.hasSidebarTabReorder(pasteboard.types) else {
            return nil
        }
        return liveTransfer(from: pasteboard, registry: registry).map(Transfer.init)
    }

    @MainActor
    static func liveTransfer(
        from pasteboard: NSPasteboard,
        registry: TabDragTransferRegistry?
    ) -> TabDragTransfer? {
        if let app = AppDelegate.shared,
           registry == nil || registry === app.tabDragTransferRegistry {
            return app.liveTabDragCapabilityResolver.resolve(from: pasteboard)
        }
        return registry?.resolve(from: pasteboard)
    }
}

@MainActor
struct SidebarTabDropDelegate: DropDelegate {
    let targetTabId: UUID?
    let tabManager: TabManager
    let workspaceGroupIdByWorkspaceId: [UUID: UUID?]
    let dragState: SidebarDragState
    @Binding var selectedTabIds: Set<UUID>
    @Binding var lastSidebarSelectionIndex: Int?
    let targetRowHeight: CGFloat?
    let dragAutoScrollController: SidebarDragAutoScrollController

    /// The identity of the workspace being dragged, resolved from this window's
    /// `SidebarDragState` first and falling back to the process-wide
    /// ``SidebarWorkspaceDragRegistry`` for a drag that originated in another
    /// window. This single resolver is the one source of truth the drop path
    /// keys on, so an intra-window reorder and a cross-window move share the same
    /// code instead of forking into parallel drop delegates.
    private var effectiveDraggedTabId: UUID? {
        dragState.draggedTabId ?? dragState.currentWorkspaceDragId
    }

    /// Whether `draggedTabId` belongs to a *different* window than this drop
    /// target — i.e. dropping here moves the workspace into this window rather
    /// than reordering within it.
    private func isCrossWindowDrag(_ draggedTabId: UUID) -> Bool {
        !tabManager.tabs.contains { $0.id == draggedTabId }
            && !tabManager.workspaceGroups.contains { $0.id == draggedTabId && $0.isEmpty }
    }

    /// Whether the foreign dragged workspace is a group *anchor* in its source
    /// window. A group-header drag carries the anchor id, and moving only the
    /// anchor across windows would dissolve the group and strand its members,
    /// so cross-window drops of a group header are disallowed — the group stays
    /// intact and members can still be dragged out individually. (Migrating a
    /// whole group across windows is out of scope for this feature.)
    private func isCrossWindowGroupAnchorDrag(_ draggedTabId: UUID) -> Bool {
        guard isCrossWindowDrag(draggedTabId) else {
            return false
        }
        if let sourceManager = AppDelegate.shared?.tabManagerFor(tabId: draggedTabId) {
            return sourceManager.workspaceGroups.contains {
                $0.liveAnchorWorkspaceId == draggedTabId
            }
        }
        // An empty group's stable identity is not present in any workspace
        // index, so `tabManagerFor(tabId:)` cannot find its source window.
        // Reject the foreign drag explicitly until whole-group transfer exists.
        return AppDelegate.shared?.mainWindowContexts.values.contains { context in
            context.tabManager !== tabManager
                && context.tabManager.workspaceGroups.contains {
                    $0.id == draggedTabId && $0.isEmpty
                }
        } == true
    }

    /// A sidebar UTI is only a hint. SwiftUI row drops must carry the same
    /// token as the registry's current native workspace session, otherwise a
    /// late payload from an older drag could be applied to a newer one.
    private func acceptsLiveSidebarPayload() -> Bool {
        dragState.acceptsLiveSidebarSessionForCurrentPasteboard()
    }

    /// The destination's top-level sidebar ids (each group is represented by its
    /// anchor; members are folded into the run). A workspace moved in from
    /// another window arrives ungrouped and `attachWorkspace` normalizes it to a
    /// top-level boundary, so the planner and indicator reason in this space —
    /// not raw `tabs` — to match where the workspace actually lands.
    private func crossWindowTopLevelTabIds() -> [UUID] {
        tabManager.sidebarReorderWorkspaceIds(
            forDraggedWorkspaceId: nil,
            targetWorkspaceId: nil,
            usesTopLevelRows: true
        )
    }

    private func crossWindowTopLevelPinnedTabIds() -> Set<UUID> {
        tabManager.sidebarReorderPinnedWorkspaceIds(
            forDraggedWorkspaceId: nil,
            targetWorkspaceId: nil,
            usesTopLevelRows: true
        )
    }

    /// Map the hovered destination row to its top-level representative: a group
    /// member resolves to its group's anchor, since an incoming ungrouped
    /// workspace lands at the group boundary, never inside the run.
    private func crossWindowTopLevelTarget() -> UUID? {
        guard let targetTabId else { return nil }
        if let groupId = tabManager.tabs.first(where: { $0.id == targetTabId })?.groupId,
           let anchorId = tabManager.workspaceGroups.first(where: { $0.id == groupId })?.anchorWorkspaceId {
            return anchorId
        }
        return targetTabId
    }

    /// Translate a top-level insertion slot into a raw `tabs` index so the
    /// attach lands the workspace just before that top-level item's run (or at
    /// the end); `attachWorkspace` then normalizes the group runs around it.
    private func crossWindowRawInsertIndex(forTopLevelSlot slot: Int, topLevelIds: [UUID]) -> Int {
        guard slot < topLevelIds.count else { return tabManager.tabs.count }
        let topLevelId = topLevelIds[slot]
        if let liveIndex = tabManager.tabs.firstIndex(where: { $0.id == topLevelId }) {
            return liveIndex
        }
        for nextId in topLevelIds.dropFirst(slot + 1) {
            if let nextIndex = tabManager.tabs.firstIndex(where: { $0.id == nextId }) {
                return nextIndex
            }
        }
        return tabManager.tabs.count
    }

    /// Mirror a foreign drag's identity into this window's `SidebarDragState`
    /// so the existing drop-indicator and frame-anchor machinery can activate.
    /// The native source completion clears the mirrored presentation.
    private func activateForeignDragIfNeeded() {
        guard dragState.draggedTabId == nil,
              acceptsLiveSidebarPayload(),
              let foreignId = dragState.currentWorkspaceDragId,
              isCrossWindowDrag(foreignId),
              !isCrossWindowGroupAnchorDrag(foreignId) else { return }
        // Resolve the foreign workspace's pin state once; it can't change while
        // the drag is in flight, so later hover updates reuse it.
        guard dragState.mirrorDragging(tabId: foreignId) else { return }
        dragState.foreignDraggedIsPinned = AppDelegate.shared?
            .tabManagerFor(tabId: foreignId)?
            .tabs.first { $0.id == foreignId }?.isPinned ?? false
    }

    func validateDrop(info: DropInfo) -> Bool {
        let hasType = info.hasItemsConforming(to: [SidebarTabDragPayload.typeIdentifier])
        guard hasType, acceptsLiveSidebarPayload(), let draggedTabId = effectiveDraggedTabId else {
            #if DEBUG
            cmdrDebugLog(
                "sidebar.validateDrop target=\(targetTabId?.uuidString.prefix(5) ?? "end") " +
                "hasType=\(hasType) hasDrag=false"
            )
            #endif
            return false
        }
        if isCrossWindowDrag(draggedTabId) {
            // A group header drag carries its anchor id; moving only the anchor
            // would dissolve the source group, so reject cross-window header
            // drops (the group stays intact in its window).
            if isCrossWindowGroupAnchorDrag(draggedTabId) {
                #if DEBUG
                cmdrDebugLog("sidebar.validateDrop crossWindow=true rejected=groupAnchor")
                #endif
                return false
            }
            // Foreign workspace: any row (or the end strip) in this window is a
            // valid drop target — the workspace will be moved into this window.
            #if DEBUG
            cmdrDebugLog(
                "sidebar.validateDrop target=\(targetTabId?.uuidString.prefix(5) ?? "end") " +
                "hasType=true crossWindow=true"
            )
            #endif
            return true
        }
        let targetIsInReorderScope: Bool = {
            guard let targetTabId else { return true }
            let usesTopLevelRows = tabManager.sidebarReorderUsesTopLevelRows(
                forDraggedWorkspaceId: draggedTabId,
                targetWorkspaceId: targetTabId,
                workspaceGroupIdByWorkspaceId: workspaceGroupIdByWorkspaceId
            )
            if tabManager.workspaceGroups.contains(where: { $0.anchorWorkspaceId == targetTabId }) {
                return tabManager.sidebarReorderWorkspaceIds(
                    forDraggedWorkspaceId: draggedTabId,
                    targetWorkspaceId: targetTabId,
                    usesTopLevelRows: true
                ).contains(targetTabId)
            }
            return tabManager.sidebarReorderWorkspaceIds(
                forDraggedWorkspaceId: draggedTabId,
                targetWorkspaceId: targetTabId,
                usesTopLevelRows: usesTopLevelRows
            ).contains(targetTabId)
        }()
        #if DEBUG
        cmdrDebugLog(
            "sidebar.validateDrop target=\(targetTabId?.uuidString.prefix(5) ?? "end") " +
            "hasType=\(hasType) hasDrag=true inScope=\(targetIsInReorderScope)"
        )
        #endif
        return targetIsInReorderScope
    }

    func dropEntered(info: DropInfo) {
        #if DEBUG
        cmdrDebugLog("sidebar.dropEntered target=\(targetTabId?.uuidString.prefix(5) ?? "end")")
        #endif
        activateForeignDragIfNeeded()
        dragAutoScrollController.updateFromDragLocation()
        updateDropIndicator(for: info)
    }

    func dropExited(info: DropInfo) {
#if DEBUG
        cmdrDebugLog("sidebar.dropExited target=\(targetTabId?.uuidString.prefix(5) ?? "end")")
#endif
        // SwiftUI can emit row exits while a valid drag is still over the
        // sidebar, especially after indicator state invalidates row overlays.
        // Hover updates and drag-end own indicator changes.
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        activateForeignDragIfNeeded()
        dragAutoScrollController.updateFromDragLocation()
        updateDropIndicator(pointerX: info.location.x, pointerY: plannerPointerY(for: info))
#if DEBUG
        cmdrDebugLog(
            "sidebar.dropUpdated target=\(targetTabId?.uuidString.prefix(5) ?? "end") " +
            "indicator=\(debugIndicator(dragState.dropIndicator))"
        )
#endif
        return DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        performDrop(
            pointerX: info.location.x,
            pointerY: plannerPointerY(for: info),
            shouldClearDrag: true
        )
    }

    func performDrop(pointerX: CGFloat, pointerY: CGFloat?, shouldClearDrag: Bool = true) -> Bool {
        defer {
            if shouldClearDrag {
                // SwiftUI drop delivery is presentation cleanup only. The
                // retained native source is the single owner of session end.
                dragState.dismissPresentation()
            }
            dragAutoScrollController.stop()
        }
        #if DEBUG
        cmdrDebugLog("sidebar.drop target=\(targetTabId?.uuidString.prefix(5) ?? "end")")
        #endif
        guard acceptsLiveSidebarPayload() else { return false }
        guard let draggedTabId = effectiveDraggedTabId else {
#if DEBUG
            cmdrDebugLog("sidebar.drop.abort reason=missingDraggedTab")
#endif
            return false
        }
        if isCrossWindowDrag(draggedTabId) {
            return performCrossWindowDrop(draggedTabId: draggedTabId)
        }
        let defaultUsesTopLevelRows = tabManager.sidebarReorderUsesTopLevelRows(
            forDraggedWorkspaceId: draggedTabId,
            targetWorkspaceId: targetTabId,
            workspaceGroupIdByWorkspaceId: workspaceGroupIdByWorkspaceId
        )
        let explicitGroupId: UUID? = nil
        let usesTopLevelRows = usesTopLevelRowsForDrop(
            draggedTabId: draggedTabId,
            explicitGroupId: explicitGroupId,
            defaultUsesTopLevelRows: defaultUsesTopLevelRows
        )
        let plannerTargetTabId = plannerTargetTabId(usesTopLevelRows: usesTopLevelRows)
        let reorderTabIds = tabManager.sidebarReorderWorkspaceIds(
            forDraggedWorkspaceId: draggedTabId,
            targetWorkspaceId: plannerTargetTabId,
            usesTopLevelRows: usesTopLevelRows
        )
        let pinnedTabIds = tabManager.sidebarReorderPinnedWorkspaceIds(
            forDraggedWorkspaceId: draggedTabId,
            targetWorkspaceId: plannerTargetTabId,
            usesTopLevelRows: usesTopLevelRows
        )
        let legalInsertionRange = tabManager.sidebarReorderLegalInsertionRange(
            forDraggedWorkspaceId: draggedTabId,
            targetWorkspaceId: plannerTargetTabId,
            usesTopLevelRows: usesTopLevelRows,
            explicitGroupId: explicitGroupId
        )
        guard let fromIndex = reorderTabIds.firstIndex(of: draggedTabId) else {
#if DEBUG
            cmdrDebugLog("sidebar.drop.abort reason=draggedTabMissing tab=\(draggedTabId.uuidString.prefix(5))")
#endif
            return false
        }
        guard let targetIndex = SidebarDropPlanner().targetIndex(
            draggedTabId: draggedTabId,
            targetTabId: plannerTargetTabId,
            indicator: dragState.dropIndicator,
            tabIds: reorderTabIds,
            pinnedTabIds: pinnedTabIds,
            legalInsertionRange: legalInsertionRange
        ) else {
#if DEBUG
            cmdrDebugLog(
                "sidebar.drop.abort reason=noTargetIndex tab=\(draggedTabId.uuidString.prefix(5)) " +
                "target=\(targetTabId?.uuidString.prefix(5) ?? "end") indicator=\(debugIndicator(dragState.dropIndicator))"
            )
#endif
            return false
        }

        let movingIds = SidebarWorkspaceDragBlockResolver().movingWorkspaceIds(
            orderedWorkspaceIds: tabManager.tabs.map(\.id),
            selectedIds: selectedTabIds,
            draggedId: draggedTabId,
            anchorIds: Set(tabManager.workspaceGroups.compactMap(\.liveAnchorWorkspaceId))
        )
        if movingIds.count > 1 {
#if DEBUG
            cmdrDebugLog("sidebar.drop.commit tabs=\(movingIds.count) dragged=\(draggedTabId.uuidString.prefix(5)) to=\(targetIndex)")
#endif
            let blockSelectionBeforeReorder = selectedTabIds
            let blockAnchorWorkspaceIdBeforeReorder = SidebarWorkspaceSelectionSyncPolicy().anchorWorkspaceId(
                existingAnchorIndex: lastSidebarSelectionIndex,
                liveWorkspaceIds: tabManager.tabs.map(\.id)
            )
            let didReorder = tabManager.reorderSidebarWorkspaces(
                tabIds: movingIds,
                draggedTabId: draggedTabId,
                toIndex: targetIndex,
                isDragOperation: true,
                usesTopLevelRows: usesTopLevelRows,
                explicitGroupId: explicitGroupId
            )
            syncSidebarSelection(
                preserving: blockSelectionBeforeReorder,
                preferredAnchorWorkspaceId: blockAnchorWorkspaceIdBeforeReorder
            )
            return didReorder
        }

        guard fromIndex != targetIndex || explicitGroupId != nil else {
#if DEBUG
            cmdrDebugLog("sidebar.drop.noop from=\(fromIndex) to=\(targetIndex)")
#endif
            return true
        }

#if DEBUG
        cmdrDebugLog("sidebar.drop.commit tab=\(draggedTabId.uuidString.prefix(5)) from=\(fromIndex) to=\(targetIndex)")
#endif
        let selectionBeforeReorder = selectedTabIds
        let anchorWorkspaceIdBeforeReorder = SidebarWorkspaceSelectionSyncPolicy().anchorWorkspaceId(
            existingAnchorIndex: lastSidebarSelectionIndex,
            liveWorkspaceIds: tabManager.tabs.map(\.id)
        )
        let didReorder = tabManager.reorderSidebarWorkspace(
            tabId: draggedTabId,
            toIndex: targetIndex,
            isDragOperation: true,
            usesTopLevelRows: usesTopLevelRows,
            explicitGroupId: explicitGroupId
        )
        syncSidebarSelection(
            preserving: selectionBeforeReorder,
            preferredAnchorWorkspaceId: anchorWorkspaceIdBeforeReorder
        )
        return didReorder
    }

    private func usesTopLevelRowsForDrop(
        draggedTabId: UUID?,
        explicitGroupId: UUID?,
        defaultUsesTopLevelRows: Bool
    ) -> Bool {
        guard explicitGroupId == nil else { return false }
        guard !defaultUsesTopLevelRows else { return true }
        guard let draggedTabId,
              tabManager.tabs.contains(where: { $0.id == draggedTabId }),
              let targetTabId,
              let targetGroupId = workspaceGroupIdByWorkspaceId[targetTabId] ?? nil,
              let group = tabManager.workspaceGroups.first(where: { $0.id == targetGroupId }),
              group.anchorWorkspaceId != targetTabId else {
            return false
        }
        return true
    }

    private func plannerTargetTabId(usesTopLevelRows: Bool) -> UUID? {
        guard usesTopLevelRows,
              let targetTabId,
              let targetGroupId = workspaceGroupIdByWorkspaceId[targetTabId] ?? nil,
              let group = tabManager.workspaceGroups.first(where: { $0.id == targetGroupId }),
              group.anchorWorkspaceId != targetTabId else {
            return targetTabId
        }
        return group.anchorWorkspaceId
    }

    private func plannerPointerY(for info: DropInfo) -> CGFloat? {
        return plannerPointerY(pointerY: info.location.y)
    }

    private func plannerPointerY(pointerY: CGFloat?) -> CGFloat? {
        guard targetTabId != nil else { return nil }
        return pointerY
    }

    /// Move a workspace dragged in from another window into this window at the
    /// indicated drop position. Mirrors the existing "Move Workspace to Window"
    /// action but honors the drop index and multi-selection.
    private func performCrossWindowDrop(draggedTabId: UUID) -> Bool {
        guard let app = AppDelegate.shared,
              let destinationWindowId = app.windowId(for: tabManager),
              let sourceManager = app.tabManagerFor(tabId: draggedTabId),
              // A group header drag carries its anchor; moving only the anchor
              // would dissolve the group, so cross-window header drops are
              // disallowed (also gated in validateDrop).
              !sourceManager.workspaceGroups.contains(where: { $0.liveAnchorWorkspaceId == draggedTabId }) else {
#if DEBUG
            cmdrDebugLog("sidebar.drop.crossWindow.abort reason=unresolvedRouteOrGroupAnchor tab=\(draggedTabId.uuidString.prefix(5))")
#endif
            return false
        }

        let movingIds = SidebarWorkspaceDragBlockResolver().movingWorkspaceIds(
            orderedWorkspaceIds: sourceManager.tabs.map(\.id),
            selectedIds: sourceManager.sidebarSelectedWorkspaceIds,
            draggedId: draggedTabId,
            anchorIds: Set(sourceManager.workspaceGroups.compactMap(\.liveAnchorWorkspaceId))
        )
        guard !movingIds.isEmpty else { return false }

#if DEBUG
        cmdrDebugLog(
            "sidebar.drop.crossWindow.commit count=\(movingIds.count) " +
            "to=\(destinationWindowId.uuidString.prefix(5))"
        )
#endif
        // A cross-window selection can span pinned and unpinned workspaces, and
        // `attachWorkspace` normalizes each insert into the leading-pinned /
        // unpinned region individually. Plan one base slot *per pin tier* (so a
        // mixed selection doesn't scatter), then insert that tier's workspaces
        // at base + running-offset so they stay a contiguous block in source
        // order — recomputing the slot per workspace against the same indicator
        // would re-anchor to the hovered row and reverse the batch. Pin state
        // can't change mid-drag, so snapshot it once. A skipped move simply
        // doesn't advance the offset (no index gap, no stale selection).
        let pinStateById: [UUID: Bool] = Dictionary(
            uniqueKeysWithValues: movingIds.map { id in
                (id, sourceManager.tabs.first { $0.id == id }?.isPinned ?? false)
            }
        )
        var movedIds: [UUID] = []
        for isPinnedTier in [false, true] {
            let tierIds = movingIds.filter { (pinStateById[$0] ?? false) == isPinnedTier }
            guard !tierIds.isEmpty else { continue }
            // Recompute against the live destination so the tier base reflects
            // workspaces inserted by the previous tier.
            let topLevelIds = crossWindowTopLevelTabIds()
            let slot = SidebarDropPlanner().crossWindowInsertion(
                targetTabId: crossWindowTopLevelTarget(),
                draggedIsPinned: isPinnedTier,
                indicator: dragState.dropIndicator,
                tabIds: topLevelIds,
                pinnedTabIds: crossWindowTopLevelPinnedTabIds()
            ).insertionIndex
            let base = crossWindowRawInsertIndex(forTopLevelSlot: slot, topLevelIds: topLevelIds)
            var tierOffset = 0
            for workspaceId in tierIds {
                if app.moveWorkspaceToWindow(
                    workspaceId: workspaceId,
                    windowId: destinationWindowId,
                    atIndex: base + tierOffset,
                    focus: false
                ) {
                    movedIds.append(workspaceId)
                    tierOffset += 1
                }
            }
        }

        guard !movedIds.isEmpty else { return false }
        // Focus the workspace the user actually grabbed when it moved, else the
        // last successful move. It now lives in this window, so this resolves to
        // the same-manager focus path (no second move).
        let focusId = movedIds.contains(draggedTabId) ? draggedTabId : (movedIds.last ?? draggedTabId)
        _ = app.moveWorkspaceToWindow(workspaceId: focusId, windowId: destinationWindowId, focus: true)
        selectedTabIds = Set(movedIds)
        syncSidebarSelection()
        return true
    }

    private func updateDropIndicator(for info: DropInfo) {
        updateDropIndicator(pointerX: info.location.x, pointerY: plannerPointerY(for: info))
    }

    func updateDropIndicator(pointerX: CGFloat, pointerY: CGFloat?) {
        if let draggedTabId = effectiveDraggedTabId, isCrossWindowDrag(draggedTabId) {
            updateCrossWindowDropIndicator(pointerY: pointerY)
            return
        }
        let defaultUsesTopLevelRows = tabManager.sidebarReorderUsesTopLevelRows(
            forDraggedWorkspaceId: dragState.draggedTabId,
            targetWorkspaceId: targetTabId,
            workspaceGroupIdByWorkspaceId: workspaceGroupIdByWorkspaceId
        )
        let explicitGroupId: UUID? = nil
        let usesTopLevelRows = usesTopLevelRowsForDrop(
            draggedTabId: dragState.draggedTabId,
            explicitGroupId: explicitGroupId,
            defaultUsesTopLevelRows: defaultUsesTopLevelRows
        )
        let plannerTargetTabId = plannerTargetTabId(usesTopLevelRows: usesTopLevelRows)
        let tabIds = tabManager.sidebarReorderWorkspaceIds(
            forDraggedWorkspaceId: dragState.draggedTabId,
            targetWorkspaceId: plannerTargetTabId,
            usesTopLevelRows: usesTopLevelRows
        )
        let pinnedTabIds = tabManager.sidebarReorderPinnedWorkspaceIds(
            forDraggedWorkspaceId: dragState.draggedTabId,
            targetWorkspaceId: plannerTargetTabId,
            usesTopLevelRows: usesTopLevelRows
        )
        let legalInsertionRange = tabManager.sidebarReorderLegalInsertionRange(
            forDraggedWorkspaceId: dragState.draggedTabId,
            targetWorkspaceId: plannerTargetTabId,
            usesTopLevelRows: usesTopLevelRows,
            explicitGroupId: explicitGroupId
        )
        // A noncontiguous selection block coalesces at ANY gap, including the
        // dragged row's own edges, so those gaps are real drop targets.
        let blockCoalesces: Bool
        if let draggedTabId = dragState.draggedTabId {
            let blockResolver = SidebarWorkspaceDragBlockResolver()
            blockCoalesces = blockResolver.blockOccupiesNoncontiguousRows(
                blockIds: Set(blockResolver.movingWorkspaceIds(
                    orderedWorkspaceIds: tabManager.tabs.map(\.id),
                    selectedIds: selectedTabIds,
                    draggedId: draggedTabId,
                    anchorIds: Set(tabManager.workspaceGroups.map(\.anchorWorkspaceId))
                )),
                rowSpaceIds: tabIds
            )
        } else {
            blockCoalesces = false
        }
        let plannedIndicator = SidebarDropPlanner().indicator(
            draggedTabId: dragState.draggedTabId,
            targetTabId: plannerTargetTabId,
            tabIds: tabIds,
            pinnedTabIds: pinnedTabIds,
            legalInsertionRange: legalInsertionRange,
            pointerY: pointerY,
            targetHeight: targetRowHeight,
            suppressesNoOp: !blockCoalesces
        )
        let nextIndicator = plannedIndicator
        let nextUsesTopLevelRows = nextIndicator != nil && usesTopLevelRows
        guard dragState.dropIndicator != nextIndicator ||
                dragState.dropIndicatorUsesTopLevelRows != nextUsesTopLevelRows else {
            return
        }
        dragState.setDropIndicator(nextIndicator, usesTopLevelRows: usesTopLevelRows)
    }

    /// Drop indicator for a foreign workspace hovering this window. The dragged
    /// workspace is not in this window's list, so the reorder planner (which
    /// removes a source index) does not apply — use the cross-window planner.
    private func updateCrossWindowDropIndicator(pointerY: CGFloat?) {
        // Reuse the pin state stashed when the foreign drag was mirrored in,
        // avoiding a per-pointer-move cross-window lookup.
        let draggedIsPinned = dragState.foreignDraggedIsPinned ?? false
        // Plan in top-level space so the indicator lands on the same group/pin
        // boundary `attachWorkspace` will normalize the dropped workspace to.
        let nextIndicator = SidebarDropPlanner().crossWindowInsertion(
            targetTabId: crossWindowTopLevelTarget(),
            draggedIsPinned: draggedIsPinned,
            indicator: nil,
            tabIds: crossWindowTopLevelTabIds(),
            pinnedTabIds: crossWindowTopLevelPinnedTabIds(),
            pointerY: targetTabId == nil ? nil : pointerY,
            targetHeight: targetRowHeight
        ).indicator
        let usesTopLevelRows = !tabManager.workspaceGroups.isEmpty
        guard dragState.dropIndicator != nextIndicator ||
                dragState.dropIndicatorUsesTopLevelRows != usesTopLevelRows else {
            return
        }
        dragState.setDropIndicator(nextIndicator, usesTopLevelRows: usesTopLevelRows)
    }

    private func syncSidebarSelection(preferredSelectedTabId: UUID? = nil) {
        let selectedId = preferredSelectedTabId ?? tabManager.selectedTabId
        if let selectedId {
            lastSidebarSelectionIndex = tabManager.tabs.firstIndex { $0.id == selectedId }
        } else {
            lastSidebarSelectionIndex = nil
        }
    }

    private func syncSidebarSelection(
        preserving previousSelectionIds: Set<UUID>,
        preferredAnchorWorkspaceId: UUID?
    ) {
        let liveWorkspaceIds = tabManager.tabs.map(\.id)
        let nextSelectionIds = SidebarWorkspaceSelectionSyncPolicy().reconciledSelection(
            previousSelectionIds: previousSelectionIds,
            liveWorkspaceIds: liveWorkspaceIds,
            fallbackSelectedWorkspaceId: tabManager.selectedTabId
        )
        selectedTabIds = nextSelectionIds
        lastSidebarSelectionIndex = SidebarWorkspaceSelectionSyncPolicy().anchorIndexAfterWorkspaceReorder(
            preferredAnchorWorkspaceId: preferredAnchorWorkspaceId,
            selectedWorkspaceIds: nextSelectionIds,
            focusedWorkspaceId: tabManager.selectedTabId,
            liveWorkspaceIds: liveWorkspaceIds
        )
    }

    private func debugIndicator(_ indicator: SidebarDropIndicator?) -> String {
        guard let indicator else { return "nil" }
        let tabText = indicator.tabId.map { String($0.uuidString.prefix(5)) } ?? "end"
        return "\(tabText):\(indicator.edge == .top ? "top" : "bottom")"
    }
}

private struct ExtensionSidebarBrowserStackDropDelegate: DropDelegate {
    let targetWorkspaceId: UUID
    let orderedRows: [ExtensionSidebarBrowserStackDropRow]
    @Binding var draggedTabId: UUID?
    let targetRowHeight: CGFloat?
    let dragAutoScrollController: SidebarDragAutoScrollController
    @Binding var dropIndicator: SidebarDropIndicator?
    let onMove: (CmdrSidebarProviderWorkspaceMove) -> Bool

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [SidebarTabDragPayload.typeIdentifier])
            && draggedTabId != nil
            && orderedRows.count > 1
    }

    func dropEntered(info: DropInfo) {
        dragAutoScrollController.updateFromDragLocation()
        updateDropIndicator(for: info)
    }

    func dropExited(info: DropInfo) {
        if dropIndicator?.tabId == targetWorkspaceId {
            dropIndicator = nil
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        dragAutoScrollController.updateFromDragLocation()
        updateDropIndicator(for: info)
        return DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        defer {
            draggedTabId = nil
            dropIndicator = nil
            dragAutoScrollController.stop()
        }
        guard let draggedTabId else {
            return false
        }
        let resolvedDropIndicator = plannedDropIndicator(for: info)
        guard let insertionPosition = insertionPosition(
            draggedWorkspaceId: draggedTabId,
            indicator: resolvedDropIndicator
        ) else {
            return false
        }
        guard let move = move(
            draggedWorkspaceId: draggedTabId,
            insertionPosition: insertionPosition,
            indicator: resolvedDropIndicator
        ) else {
            return false
        }
        return onMove(move)
    }

    private func updateDropIndicator(for info: DropInfo) {
        let nextIndicator = plannedDropIndicator(for: info)
        guard dropIndicator != nextIndicator else { return }
        dropIndicator = nextIndicator
    }

    private func plannedDropIndicator(for info: DropInfo) -> SidebarDropIndicator? {
        let workspaceIds = orderedRows.map(\.workspaceId)
        return SidebarDropPlanner().indicator(
            draggedTabId: draggedTabId,
            targetTabId: targetWorkspaceId,
            tabIds: workspaceIds,
            pinnedTabIds: [],
            pointerY: info.location.y,
            targetHeight: targetRowHeight
        ) ?? ExtensionSidebarBrowserStackDropPlanner(orderedRows: orderedRows).sectionBoundaryIndicator(
            draggedWorkspaceId: draggedTabId,
            targetWorkspaceId: targetWorkspaceId,
            pointerY: info.location.y,
            targetHeight: targetRowHeight
        )
    }

    private func insertionPosition(draggedWorkspaceId: UUID, indicator: SidebarDropIndicator?) -> Int? {
        let workspaceIds = orderedRows.map(\.workspaceId)
        if let indicator {
            if let indicatorWorkspaceId = indicator.tabId {
                guard let indicatorIndex = workspaceIds.firstIndex(of: indicatorWorkspaceId) else { return nil }
                return indicator.edge == .bottom ? indicatorIndex + 1 : indicatorIndex
            }
            return workspaceIds.count
        }

        guard let sourceIndex = workspaceIds.firstIndex(of: draggedWorkspaceId),
              let targetIndex = workspaceIds.firstIndex(of: targetWorkspaceId) else {
            return nil
        }
        return sourceIndex < targetIndex ? targetIndex + 1 : targetIndex
    }

    private func move(
        draggedWorkspaceId: UUID,
        insertionPosition: Int,
        indicator: SidebarDropIndicator?
    ) -> CmdrSidebarProviderWorkspaceMove? {
        ExtensionSidebarBrowserStackDropPlanner(orderedRows: orderedRows).move(
            draggedWorkspaceId: draggedWorkspaceId,
            insertionPosition: insertionPosition,
            preferredTargetSectionId: preferredTargetSectionId(indicator: indicator)
        )
    }

    private func preferredTargetSectionId(indicator: SidebarDropIndicator?) -> String? {
        ExtensionSidebarBrowserStackDropPlanner(orderedRows: orderedRows).preferredSectionId(
            targetWorkspaceId: targetWorkspaceId,
            indicator: indicator
        )
    }
}

enum SidebarSelection {
    case tabs
    case notifications
}
