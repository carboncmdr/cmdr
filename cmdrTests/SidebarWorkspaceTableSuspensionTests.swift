import AppKit
import CmdrFoundation
import SwiftUI
import Testing
@testable import cmdr_DEV

#if DEBUG
@Suite
@MainActor
struct SidebarWorkspaceTableSuspensionTests {
    private final class MockDraggingInfo: NSObject, NSDraggingInfo {
        let draggingDestinationWindow: NSWindow?
        let draggingSourceOperationMask: NSDragOperation = .move
        let draggingLocation: NSPoint
        let draggedImageLocation: NSPoint
        let draggedImage: NSImage? = nil
        nonisolated(unsafe) let draggingPasteboard: NSPasteboard
        nonisolated(unsafe) let draggingSource: Any? = nil
        let draggingSequenceNumber: Int = 1
        var draggingFormation: NSDraggingFormation = .default
        var animatesToDestination = false
        var numberOfValidItemsForDrop = 1
        let springLoadingHighlight: NSSpringLoadingHighlight = .none

        init(window: NSWindow, location: NSPoint, pasteboard: NSPasteboard) {
            draggingDestinationWindow = window
            draggingLocation = location
            draggedImageLocation = location
            draggingPasteboard = pasteboard
        }

        func slideDraggedImage(to screenPoint: NSPoint) {}

        func enumerateDraggingItems(
            options enumOpts: NSDraggingItemEnumerationOptions = [],
            for view: NSView?,
            classes classArray: [AnyClass],
            searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
            using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
        ) {}

        func resetSpringLoading() {}

        override func namesOfPromisedFilesDropped(atDestination dropDestination: URL) -> [String]? {
            nil
        }
    }













    @Test
    func transientWindowReparentingKeepsGroupHeaderActionsAttached() {
        let cell = SidebarGroupHeaderTableCellView(
            frame: NSRect(x: 0, y: 0, width: 320, height: 44)
        )
        var collapseToggles = 0
        cell.configure(
            model: makeGroupHeaderModel(),
            actions: makeGroupHeaderActions { collapseToggles += 1 },
            isPointerHovering: false,
            contextMenuDidOpen: {},
            contextMenuDidClose: {}
        )
        let firstRoot = NSView(frame: cell.frame)
        firstRoot.addSubview(cell)
        let window = NSWindow(
            contentRect: firstRoot.bounds,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = firstRoot
        defer { window.close() }

        let replacementRoot = NSView(frame: firstRoot.frame)
        window.contentView = replacementRoot
        replacementRoot.addSubview(firstRoot)

        let chevron = Self.descendants(of: cell).compactMap { $0 as? SidebarHeaderGlyphButton }.first
        chevron?.performClick(nil)
        #expect(collapseToggles == 1, "A transient reparent must not detach group-header actions.")
    }

    @Test
    func optimisticHeaderBailoutRestoresStoredActivePaint() throws {
        let cell = SidebarGroupHeaderTableCellView(
            frame: NSRect(x: 0, y: 0, width: 320, height: 44)
        )
        let model = makeGroupHeaderModel(isAnchorActive: true)
        cell.configure(
            model: model,
            actions: makeGroupHeaderActions {},
            isPointerHovering: false,
            contextMenuDidOpen: {},
            contextMenuDidClose: {}
        )
        let background = try #require(cell.subviews.first)
        cell.showOptimisticDeselection()
        let deselectedAlpha = NSColor(cgColor: try #require(background.layer?.backgroundColor))?
            .alphaComponent

        cell.restoreStoredModelPaint()
        let restoredAlpha = NSColor(cgColor: try #require(background.layer?.backgroundColor))?
            .alphaComponent

        #expect((deselectedAlpha ?? 1) < 0.01)
        #expect((restoredAlpha ?? 0) > 0.01)
    }

    @Test
    func groupHeaderReconfigureAfterSuspensionRestoresAuthoritativePaint() throws {
        let cell = SidebarGroupHeaderTableCellView(
            frame: NSRect(x: 0, y: 0, width: 320, height: 44)
        )
        let model = makeGroupHeaderModel()
        let actions = makeGroupHeaderActions {}
        cell.configure(
            model: model, actions: actions, isPointerHovering: false,
            contextMenuDidOpen: {}, contextMenuDidClose: {}
        )
        let background = try #require(cell.subviews.first)
        cell.showOptimisticAnchorActive()
        let optimisticAlpha = NSColor(cgColor: try #require(background.layer?.backgroundColor))?.alphaComponent
        #expect((optimisticAlpha ?? 0) > 0)

        cell.suspendPresentation()
        cell.configure(
            model: model, actions: actions, isPointerHovering: false,
            contextMenuDidOpen: {}, contextMenuDidClose: {}
        )
        let restoredAlpha = NSColor(cgColor: try #require(background.layer?.backgroundColor))?.alphaComponent
        #expect((restoredAlpha ?? 1) == 0)
    }


    @Test
    func mutationSchedulerKeepsDeferredActionsAliveUntilFlush() async {
        var postUpdateActions = 0
        var scheduler: SidebarWorkspaceTableMutationScheduler? =
            SidebarWorkspaceTableMutationScheduler(
                applyFlush: { _ in },
                viewportChangeFlush: {},
                reloadFlush: {}
            )
        weak var scheduledOwner = scheduler

        scheduler?.stagePostUpdateActions([{ postUpdateActions += 1 }])
        scheduler = nil

        #expect(scheduledOwner != nil, "The scheduled flush must retain its queued actions.")
        await flushStagedTableMutations()
        #expect(postUpdateActions == 1)
        #expect(scheduledOwner == nil)
    }


    private static let groupHeaderGroupID = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
    private static let groupHeaderAnchorWorkspaceID = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
    private static let groupHeaderReplacementWorkspaceID = UUID(uuidString: "33333333-3333-4333-8333-333333333333")!

    private func makeGroupHeaderModel(isAnchorActive: Bool = false) -> SidebarGroupHeaderRowModel {
        SidebarGroupHeaderRowModel(
            groupId: Self.groupHeaderGroupID,
            anchorWorkspaceId: Self.groupHeaderAnchorWorkspaceID,
            name: "Group", iconSymbol: "folder",
            tintHex: nil, isCollapsed: false, isPinned: false, isAnchorActive: isAnchorActive,
            isMultiSelected: false,
            multiSelectionBackgroundStyle: .clear,
            memberCount: 1, anchorUnreadCount: 0, canMarkRead: false, canMarkUnread: true,
            hasLatestNotifications: false, canMarkAllRead: false, canMarkAllUnread: true,
            shortcutHintText: nil, shortcutHintXOffset: 0, shortcutHintYOffset: 0,
            fontScale: 1, globalFontMagnificationPercent: 100, cwdContextMenuItems: [],
            rowSpacing: 2, isFirstRow: true, isBeingDragged: false,
            topDropIndicatorVisible: false, bottomDropIndicatorVisible: false,
            colorSchemeIsDark: false,
            notificationBadgeColorHex: nil
        )
    }

    private func makeGroupHeaderActions(
        onToggleCollapsed: @escaping () -> Void
    ) -> SidebarGroupHeaderRowActions {
        SidebarGroupHeaderRowActions(
            onToggleCollapsed: onToggleCollapsed, onFocusAnchor: { _ in }, onTapPlus: {},
            onRunResolvedItem: { _ in }, onRename: {}, onTogglePinned: {}, onMarkRead: {},
            onMarkUnread: {}, onClearLatestNotifications: {}, onMarkAllRead: {},
            onMarkAllUnread: {}, onUngroup: {}, onDelete: {}, onEditConfig: {}, onOpenDocs: {}
        )
    }

    private func makeTableActions(
        updateWorkspaceDrag: @escaping (
            CGPoint,
            [SidebarWorkspaceReorderDropOverlay.Target],
            UUID?
        ) -> SidebarWorkspaceTableReorderDropUpdate? = { _, _, _ in nil },
        endWorkspaceDrag: @escaping () -> Void = {},
        performPendingWorkspaceDrop: ((SidebarWorkspaceReorderPendingDrop, [SidebarWorkspaceReorderDropOverlay.Target]) -> Bool)? = nil,
        clearWorkspaceDropIndicator: @escaping () -> Void = {}
    ) -> SidebarWorkspaceTableActions {
        SidebarWorkspaceTableActions(
            attachScrollView: { _ in },
            closeWorkspace: { _ in },
            createWorkspaceAtEnd: {},
            createEmptyWorkspaceGroup: {},
            beginWorkspaceDrag: { _ in },
            movingWorkspaceCount: { _ in 1 },
            endWorkspaceDrag: endWorkspaceDrag,
            isValidWorkspaceDrag: { true },
            updateWorkspaceDrag: updateWorkspaceDrag,
            performWorkspaceDrop: { _, _, _ in false },
            performPendingWorkspaceDrop: performPendingWorkspaceDrop,
            commitWorkspaceDropPlan: { _ in false },
            clearWorkspaceDropIndicator: clearWorkspaceDropIndicator,
            currentDropIndicator: { nil },
            currentDropIndicatorScope: { .raw },
            canPerformBonsplitAction: { _, _ in false },
            moveBonsplitToExistingWorkspace: { _, _ in false },
            moveBonsplitToNewWorkspace: { _, _ in nil },
            didMoveBonsplitToWorkspace: { _ in },
            updateDragAutoscroll: {},
            setBonsplitDropTargetCollectionActive: { _ in },
            setBonsplitDropIndicator: { _ in }
        )
    }

    private func flushStagedTableMutations() async {
        await withCheckedContinuation { continuation in
            RunLoop.main.perform(inModes: [.common]) {
                continuation.resume()
            }
        }
    }

    private static func descendants(of view: NSView) -> [NSView] {
        view.subviews + view.subviews.flatMap { descendants(of: $0) }
    }

    /// The active inline-rename field hosted in `cell`.
    private static func inlineRenameField(
        in cell: SidebarWorkspaceRowTableCellView,
        _ sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> SidebarInlineRenameTextField {
        try #require(
            descendants(of: cell)
                .compactMap { $0 as? SidebarInlineRenameTextField }.first,
            "An inline-rename session must be hosting its field",
            sourceLocation: sourceLocation
        )
    }

    /// Types `text` into the cell's active rename session through the live
    /// field editor when one is attached (window-hosted cells), falling back
    /// to the field value for windowless cells.
    private static func setInlineRenameText(
        in cell: SidebarWorkspaceRowTableCellView,
        to text: String,
        _ sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let field = try inlineRenameField(in: cell, sourceLocation)
        if let editor = field.currentEditor() {
            editor.string = text
        } else {
            field.stringValue = text
        }
    }

    private struct TestRowContent: View, Equatable {
        let token: Int
        let fixedHeight: CGFloat?

        var body: some View {
            Color.clear.frame(height: fixedHeight)
        }
    }
}
#endif
