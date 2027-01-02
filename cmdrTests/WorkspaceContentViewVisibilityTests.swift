import Testing
import AppKit
import Combine
import CoreGraphics
import Observation
import SwiftUI
import Bonsplit

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@Suite(.serialized)
final class WorkspaceContentViewVisibilityTests {
    private final class MinimalModeBodyProbeCounts {
        var isMeasuringInvalidations = false
        var contentViewBody = 0
        var workspaceContentBody = 0
        var verticalTabsSidebarBody = 0

        func reset() {
            contentViewBody = 0
            workspaceContentBody = 0
            verticalTabsSidebarBody = 0
        }
    }


    @Test(.timeLimit(.minutes(1)))
    @MainActor
    func sidebarResizerCursorReleaseSchedulerCancelsReplacedDelayedRelease() async {
        let clock = SidebarTestManualClock()
        let scheduler = SidebarResizerCursorReleaseScheduler(clock: clock)
        let releaseEvents = AsyncStream<Bool>.makeStream()
        defer { releaseEvents.continuation.finish() }
        var releaseIterator = releaseEvents.stream.makeAsyncIterator()
        var releases: [Bool] = []

        scheduler.schedule(force: false, delay: .zero) { force in
            releases.append(force)
            releaseEvents.continuation.yield(force)
        }
        #expect(releases.isEmpty)
        let immediateRelease = await releaseIterator.next()
        #expect(immediateRelease == false)
        #expect(releases == [false])
        releases.removeAll()

        scheduler.schedule(force: false, delay: .milliseconds(50)) { force in
            releases.append(force)
            releaseEvents.continuation.yield(force)
        }
        await clock.waitUntilSleeping(for: .milliseconds(50))
        clock.advance(by: .milliseconds(49))
        for _ in 0..<3 {
            await Task.yield()
        }
        #expect(releases.isEmpty)

        clock.advance(by: .milliseconds(1))
        let hoverExitRelease = await releaseIterator.next()
        #expect(hoverExitRelease == false)
        #expect(releases == [false])
        releases.removeAll()

        scheduler.schedule(force: false, delay: .milliseconds(200)) { force in
            releases.append(force)
            releaseEvents.continuation.yield(force)
        }
        await clock.waitUntilSleeping(for: .milliseconds(200))
        scheduler.schedule(force: true, delay: .milliseconds(10)) { force in
            releases.append(force)
            releaseEvents.continuation.yield(force)
        }
        await clock.waitUntilSleeping(for: .milliseconds(10))

        clock.advance(by: .milliseconds(10))
        let replacementRelease = await releaseIterator.next()
        #expect(replacementRelease == true)
        #expect(releases == [true])

        await clock.waitUntilIdle()
        clock.advance(by: .milliseconds(190))
        scheduler.schedule(force: true, delay: .zero) { force in
            releases.append(force)
            releaseEvents.continuation.yield(force)
        }
        let sentinelRelease = await releaseIterator.next()
        #expect(sentinelRelease == true)
        #expect(releases == [true, true])
    }





    @Test
    func minimalModeSidebarFooterKeepsOnlyUpgradeControl() {
        let minimalControls = SidebarFooterControl.allCases.filter {
            SidebarFooterPresentationPolicy.isVisible($0, presentationMode: .minimal)
        }
        let standardControls = SidebarFooterControl.allCases.filter {
            SidebarFooterPresentationPolicy.isVisible($0, presentationMode: .standard)
        }

        #expect(minimalControls == [.upgrade])
        #expect(standardControls == SidebarFooterControl.allCases)
    }

    @Test
    func upgradeVisibilityRequiresKnownFreeEntitlement() {
        #expect(
            SidebarFooterPresentationPolicy.isUpgradeVisible(
                isProActive: false,
                isProStatusKnown: true
            )
        )
        #expect(
            !SidebarFooterPresentationPolicy.isUpgradeVisible(
                isProActive: true,
                isProStatusKnown: true
            )
        )
        #expect(
            !SidebarFooterPresentationPolicy.isUpgradeVisible(
                isProActive: false,
                isProStatusKnown: false
            )
        )
    }

    @Test
    func sidebarAccountPictureAndIconPresentationsStayDistinct() {
        let picture = SidebarAccountButtonPresentation.resolve(
            isSignedIn: true,
            prefersProfileIcon: false,
            hasProfilePicture: true
        )
        let toggledIcon = SidebarAccountButtonPresentation.resolve(
            isSignedIn: true,
            prefersProfileIcon: true
        )
        let signedOutIcon = SidebarAccountButtonPresentation.resolve(
            isSignedIn: false,
            prefersProfileIcon: false
        )
        let missingPictureIcon = SidebarAccountButtonPresentation.resolve(
            isSignedIn: true,
            prefersProfileIcon: false,
            hasProfilePicture: false
        )

        #expect(picture.visual == .profilePicture)
        #expect(picture.size == SidebarFooterButtonMetrics.accountAndHelpVisualSize)
        #expect(
            SidebarAccountButtonPresentation.defaultProfileIconSystemName
                == "person.crop.circle"
        )
        #expect(
            toggledIcon.visual == .profileIcon(
                systemName: SidebarAccountButtonPresentation.defaultProfileIconSystemName
            )
        )
        #expect(toggledIcon.size == SidebarFooterButtonMetrics.accountAndHelpVisualSize)
        #expect(signedOutIcon == toggledIcon)
        #expect(missingPictureIcon == toggledIcon)
        #expect(
            SidebarFooterButtonMetrics.profilePictureSize
                == SidebarFooterButtonMetrics.helpIconSize
        )
        #expect(
            SidebarFooterButtonMetrics.profileIconSize
                == SidebarFooterButtonMetrics.helpIconSize
        )
        #expect(
            SidebarFooterCircularIconStyle.standard.pointSize
                == SidebarFooterButtonMetrics.accountAndHelpVisualSize
        )
        #expect(SidebarFooterCircularIconStyle.standard.weight == .regular)
#if DEBUG
        #expect(SidebarFooterProfileIconDebugSettings.defaultIcon == .cropCircle)
        #expect(
            SidebarFooterHelpIconDebugSettings.defaultWeight.fontWeight
                == SidebarFooterCircularIconStyle.standard.weight
        )
#endif
    }

    /// Drains until three consecutive drains re-evaluate no chrome body, so a
    /// measurement only counts what the change under test invalidates.
    @MainActor
    private static func waitForQuietChromeBodies(
        counts: MinimalModeBodyProbeCounts,
        window: NSWindow
    ) async -> Bool {
        var quietRounds = 0
        for _ in 0..<100 where quietRounds < 3 {
            counts.reset()
            await drainMainRunLoop(for: window)
            let settled = counts.contentViewBody == 0
                && counts.workspaceContentBody == 0
                && counts.verticalTabsSidebarBody == 0
            quietRounds = settled ? quietRounds + 1 : 0
        }
        return quietRounds >= 3
    }

    @MainActor
    private static func drainMainRunLoop(for window: NSWindow, iterations: Int = 20) async {
        for _ in 0..<iterations {
            window.contentView?.layoutSubtreeIfNeeded()
            _ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.001))
            await Task.yield()
        }
    }

    private static func descendants(of view: NSView) -> [NSView] {
        view.subviews + view.subviews.flatMap { descendants(of: $0) }
    }

    @Test
    func testPanelVisibleInUIReturnsFalseWhenWorkspaceHidden() {
        #expect(
            !WorkspaceContentView.panelVisibleInUI(
                isWorkspaceVisible: false,
                paneHasSelectedTab: true,
                isSelectedInPane: true,
                isFocused: true
            )
        )
    }

    @Test
    func testPanelVisibleInUIReturnsTrueForSelectedPanel() {
        #expect(
            WorkspaceContentView.panelVisibleInUI(
                isWorkspaceVisible: true,
                paneHasSelectedTab: true,
                isSelectedInPane: true,
                isFocused: false
            )
        )
    }

    @Test
    func testPanelVisibleInUIReturnsTrueForFocusedPanelDuringTransientSelectionGap() {
        #expect(
            WorkspaceContentView.panelVisibleInUI(
                isWorkspaceVisible: true,
                paneHasSelectedTab: false,
                isSelectedInPane: false,
                isFocused: true
            )
        )
    }

    @Test
    func testPanelVisibleInUIReturnsFalseForStaleFocusedPanelWhenAnotherTabIsSelected() {
        #expect(
            !WorkspaceContentView.panelVisibleInUI(
                isWorkspaceVisible: true,
                paneHasSelectedTab: true,
                isSelectedInPane: false,
                isFocused: true
            )
        )
    }

    @Test
    func testPanelVisibleInUIReturnsFalseWhenNeitherSelectedNorFocused() {
        #expect(
            !WorkspaceContentView.panelVisibleInUI(
                isWorkspaceVisible: true,
                paneHasSelectedTab: false,
                isSelectedInPane: false,
                isFocused: false
            )
        )
    }

    @Test
    func testRenderedVisiblePanelPolicyPrefersSelectedTabOverStaleFocusedPanel() {
        let paneId = UUID()
        let selectedPanelId = UUID()
        let staleFocusedPanelId = UUID()

        #expect(
            WorkspacePanelVisibilityPolicy.visiblePanelIdForRenderedPane(
                paneId: paneId,
                selectedPanelId: selectedPanelId,
                firstPanelId: selectedPanelId,
                focusedPanelId: staleFocusedPanelId,
                focusedPanelPaneId: paneId
            ) == selectedPanelId
        )
    }

    @Test
    func testRenderedVisiblePanelPolicyFallsBackToFocusedPanelOnlyDuringSelectionGap() {
        let paneId = UUID()
        let focusedPanelId = UUID()

        #expect(
            WorkspacePanelVisibilityPolicy.visiblePanelIdForRenderedPane(
                paneId: paneId,
                selectedPanelId: nil,
                firstPanelId: UUID(),
                focusedPanelId: focusedPanelId,
                focusedPanelPaneId: paneId
            ) == focusedPanelId
        )
    }

    @Test
    func testTmuxWorkspacePaneOverlayRectReturnsMatchingPaneFrame() {
        let paneID = PaneID(id: UUID())
        let snapshot = LayoutSnapshot(
            containerFrame: PixelRect(x: 200, y: 32, width: 1200, height: 800),
            panes: [
                PaneGeometry(
                    paneId: paneID.id.uuidString,
                    frame: PixelRect(x: 877.5, y: 32, width: 500, height: 320),
                    selectedTabId: nil,
                    tabIds: []
                )
            ],
            focusedPaneId: paneID.id.uuidString,
            timestamp: 0
        )

        #expect(
            WorkspaceContentView.tmuxWorkspacePaneOverlayRect(
                layoutSnapshot: snapshot,
                paneId: paneID
            ) ==
            CGRect(x: 677.5, y: 28, width: 500, height: 292)
        )
    }

}
