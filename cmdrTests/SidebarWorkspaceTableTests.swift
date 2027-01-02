import AppKit
import CmdrFoundation
import SwiftUI
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@Suite(.serialized)
struct SidebarWorkspaceTableTests {
    @Test
    @MainActor
    func reorderDropDestinationIsOverlayNotTable() throws {
        let container = SidebarWorkspaceTableController().makeContainerView()
        let pasteboardType = SidebarWorkspaceReorderDropOverlay.pasteboardType

        #expect(!container.tableView.registeredDraggedTypes.contains(pasteboardType))
        let reorderDropView = try #require(
            container.subviews.lazy.compactMap { $0 as? SidebarWorkspaceReorderDropView }.first
        )
        #expect(reorderDropView.registeredDraggedTypes.contains(pasteboardType))
    }

    @Test
    @MainActor
    func nativeWorkspaceDragKeepsTableControllerAttachedThroughTeardown() {
        let controller = SidebarWorkspaceTableController()
        let container = controller.makeContainerView()

        // AppKit has accepted the source drag, but SwiftUI is about to dismantle
        // the representable (the fullscreen/display-transition repro). The
        // controller must remain the table's delegate until native completion.
        controller.workspaceDragSessionDidBegin()
        controller.dismantleContainerView(container)

        #expect(container.tableView.dataSource === controller)
        #expect(container.tableView.delegate === controller)

        controller.workspaceDragSessionDidEnd()
        #expect(container.tableView.dataSource == nil)
        #expect(container.tableView.delegate == nil)
    }

#if DEBUG








    @Test
    @MainActor
    func reconstructedWorkspaceDragKeepsTheOriginalSourceTableOwned() {
        let controller = SidebarWorkspaceTableController()
        let originalContainer = controller.makeContainerView()
        let reconstructedContainer = controller.makeContainerView()

        // AppKit's callback still belongs to the original table even though a
        // newer representable is now the controller's current presentation.
        controller.workspaceDragSessionDidBegin(
            sourceTableView: originalContainer.tableView
        )

        #expect(originalContainer.tableView.activeWorkspaceDragController === controller)
        #expect(reconstructedContainer.tableView.activeWorkspaceDragController == nil)

        controller.workspaceDragSessionDidEnd()
        #expect(originalContainer.tableView.activeWorkspaceDragController == nil)
    }




#endif

    @Test
    @MainActor
    func containerHasNoStructuralHorizontalRowInsetAndAlwaysActiveHoverTracking() throws {
        let container = SidebarWorkspaceTableController().makeContainerView()
        let column = try #require(container.tableView.tableColumns.first)
        container.tableView.updateTrackingAreas()
        let hoverTrackingArea = try #require(container.tableView.trackingAreas.first { area in
            area.options.contains(.mouseEnteredAndExited)
                && area.options.contains(.mouseMoved)
                && area.options.contains(.inVisibleRect)
        })

        // .plain intentionally: fullWidth insets cell frames ~6pt per side
        // (see makeContainerView); stale .fullWidth expectation slipped in
        // while PR CI was disabled.
        #expect(container.tableView.style == .plain)
        #expect(container.scrollView.contentInsets.left == 0)
        #expect(container.scrollView.contentInsets.right == 0)
        #expect(container.tableView.intercellSpacing.width == 0)
        #expect(!container.tableView.usesAutomaticRowHeights)
        #expect(container.tableView.columnAutoresizingStyle == .uniformColumnAutoresizingStyle)
        #expect(column.resizingMask.contains(.autoresizingMask))
        #expect(hoverTrackingArea.options.contains(.activeAlways))
        #expect(!hoverTrackingArea.options.contains(.activeInKeyWindow))
    }

    @Test
    func rowHeightEstimateAccountsForScaleWrappingAndDetails() {
        let calculator = SidebarWorkspaceTableRowHeightCalculator()
        let compact = calculator.estimatedWorkspaceHeight(
            fontScale: 1,
            titleLineCount: 1,
            auxiliaryLineCount: 0
        )
        let detailed = calculator.estimatedWorkspaceHeight(
            fontScale: 1.2,
            titleLineCount: 3,
            auxiliaryLineCount: 4
        )

        #expect(compact == 31)
        #expect(detailed == 144)
        #expect(calculator.estimatedGroupHeaderHeight(fontScale: 1) == 36)
        #expect(detailed > compact)
    }





#if DEBUG












    @Test
    func reorderIndicatorPainterMatchesPredicateAndSuppressesDraggedRow() {
        let ids = (0..<5).map { _ in UUID() }

        let topEdge = SidebarWorkspaceTableReorderIndicatorPainter(
            indicator: SidebarDropIndicator(tabId: ids[3], edge: .top),
            scope: .raw,
            draggedWorkspaceId: ids[1],
            indicatorRowIds: ids
        )
        let targetPaint = topEdge.paint(forRowWorkspaceId: ids[3])
        #expect(targetPaint.top)
        #expect(!targetPaint.bottom)
        let bystanderPaint = topEdge.paint(forRowWorkspaceId: ids[2])
        #expect(!bystanderPaint.top)
        #expect(!bystanderPaint.bottom)

        // A bottom-edge indicator canonicalizes to the top of the row after
        // the gap, same as the SwiftUI sidebar's predicate.
        let bottomEdge = SidebarWorkspaceTableReorderIndicatorPainter(
            indicator: SidebarDropIndicator(tabId: ids[2], edge: .bottom),
            scope: .raw,
            draggedWorkspaceId: ids[1],
            indicatorRowIds: ids
        )
        let canonicalPaint = bottomEdge.paint(forRowWorkspaceId: ids[3])
        #expect(canonicalPaint.top)

        // The dragged row never paints: AppKit snapshots it as the drag image
        // lazily, and a painted line would be baked into the ghost.
        let selfTargeting = SidebarWorkspaceTableReorderIndicatorPainter(
            indicator: SidebarDropIndicator(tabId: ids[1], edge: .top),
            scope: .raw,
            draggedWorkspaceId: ids[1],
            indicatorRowIds: ids
        )
        let draggedPaint = selfTargeting.paint(forRowWorkspaceId: ids[1])
        #expect(!draggedPaint.top)
        #expect(!draggedPaint.bottom)
    }
#endif

    @Test
    func hoverRecomputesFromStationaryWindowPointAfterScrollAndReorder() throws {
        let resolver = SidebarWorkspaceTableHoverResolver()
        let pointer = NSPoint(x: 20, y: 15)
        var scrollOffset: CGFloat = 0
        var orderedIds = ["a", "b", "c", "d"]

        func resolvedId() -> String? {
            let row = resolver.hoveredRow(
                windowPoint: pointer,
                convertToTable: { NSPoint(x: $0.x, y: $0.y + scrollOffset) },
                rowAtPoint: { Int(floor($0.y / 20)) },
                rowCount: orderedIds.count
            )
            return row.map { orderedIds[$0] }
        }

        #expect(resolvedId() == "a")
        scrollOffset = 20
        #expect(resolvedId() == "b")
        orderedIds = ["a", "c", "b", "d"]
        #expect(resolvedId() == "c")
    }

    /// row(at:) matches on y alone. A pointer beside the sidebar (over the
    /// terminal, where a context menu item left it) must not hover the row
    /// at the same height.
    @Test
    func hoverIgnoresPointerOutsideVisibleTableRect() {
        let resolver = SidebarWorkspaceTableHoverResolver()
        let visibleRect = NSRect(x: 0, y: 0, width: 200, height: 80)

        func resolvedRow(_ point: NSPoint) -> Int? {
            resolver.hoveredRow(
                windowPoint: point,
                convertToTable: { $0 },
                rowAtPoint: { Int(floor($0.y / 20)) },
                rowCount: 4,
                visibleRect: visibleRect
            )
        }

        #expect(resolvedRow(NSPoint(x: 20, y: 25)) == 1)
        #expect(resolvedRow(NSPoint(x: 260, y: 25)) == nil)
        #expect(resolvedRow(NSPoint(x: 20, y: 95)) == nil)
    }


    @MainActor
    private func flushStagedTableMutations() async {
        await withCheckedContinuation { continuation in
            RunLoop.main.perform(inModes: [.common]) {
                continuation.resume()
            }
        }
    }

    @MainActor
    private func flushUntil(_ predicate: @escaping () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(10)
        while !predicate(), ContinuousClock.now < deadline {
            await flushStagedTableMutations()
            await Task.yield()
        }
    }

#if DEBUG
    @MainActor
    private func configure(
        _ cell: SidebarWorkspaceTableCellView,
        row: SidebarWorkspaceTableRowConfiguration,
        isPointerHovering: Bool = false
    ) {
        cell.configure(
            row: row,
            isPointerHovering: isPointerHovering,
            contextMenuDidOpen: {},
            contextMenuDidClose: {}
        )
    }

    @MainActor
    private func makeTableActions(
        updateWorkspaceDrag: @escaping (CGPoint, [SidebarWorkspaceReorderDropOverlay.Target], UUID?) -> SidebarWorkspaceTableReorderDropUpdate? = { _, _, _ in nil },
        beginWorkspaceDrag: @escaping (UUID) -> Void = { _ in },
        movingWorkspaceCount: ((UUID) -> Int)? = { _ in 1 },
        endWorkspaceDrag: @escaping () -> Void = {},
        clearWorkspaceDropIndicator: @escaping () -> Void = {},
        nativeWorkspaceDragLifecycle: SidebarWorkspaceTableActions.NativeWorkspaceDragLifecycle? = nil
    ) -> SidebarWorkspaceTableActions {
        SidebarWorkspaceTableActions(
            attachScrollView: { _ in },
            closeWorkspace: { _ in },
            createWorkspaceAtEnd: {},
            createEmptyWorkspaceGroup: {},
            beginWorkspaceDrag: beginWorkspaceDrag,
            movingWorkspaceCount: movingWorkspaceCount,
            endWorkspaceDrag: endWorkspaceDrag,
            isValidWorkspaceDrag: { true },
            updateWorkspaceDrag: updateWorkspaceDrag,
            performWorkspaceDrop: { _, _, _ in false },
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
            setBonsplitDropIndicator: { _ in },
            nativeWorkspaceDragLifecycle: nativeWorkspaceDragLifecycle
        )
    }

    @MainActor
    private final class TestDraggingSession: NSDraggingSession {
        private let sequence: Int
        private let pasteboard: NSPasteboard
        private let writers: [any NSPasteboardWriting]
        private(set) var enumeratedPasteboardItemCount = 0

        init(
            sequence: Int,
            pasteboard: NSPasteboard,
            writers: [any NSPasteboardWriting] = []
        ) {
            self.sequence = sequence
            self.pasteboard = pasteboard
            self.writers = writers
            super.init()
        }

        override var draggingSequenceNumber: Int { sequence }
        override var draggingPasteboard: NSPasteboard { pasteboard }

        override func enumerateDraggingItems(
            options enumOpts: NSDraggingItemEnumerationOptions = [],
            for view: NSView?,
            classes classArray: [AnyClass],
            searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
            using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
        ) {
            _ = enumOpts
            _ = view
            _ = searchOptions
            var stop = ObjCBool(false)
            for (index, writer) in writers.enumerated() {
                guard classArray.contains(where: { type in
                    type == NSPasteboardItem.self && writer is NSPasteboardItem
                }) else { continue }
                let item = NSDraggingItem(pasteboardWriter: writer)
                item.setDraggingFrame(
                    NSRect(x: 0, y: 0, width: 120, height: 28),
                    contents: NSImage(size: NSSize(width: 120, height: 28))
                )
                enumeratedPasteboardItemCount += 1
                block(item, index, &stop)
                if stop.boolValue { break }
            }
        }
    }
#endif

    private struct TestRowContent: View, Equatable {
        let token: Int
        let fixedHeight: CGFloat?

        @ViewBuilder
        var body: some View {
            if let fixedHeight {
                Color.clear.frame(height: fixedHeight)
            } else {
                EmptyView()
            }
        }
    }
}

#if DEBUG
@Suite(.serialized)
struct SidebarWorkspaceTableResizeLifecycleTests {


    @MainActor
    private func flushStagedTableMutations() async {
        await withCheckedContinuation { continuation in
            RunLoop.main.perform(inModes: [.common]) {
                continuation.resume()
            }
        }
    }

    @MainActor
    private func makeTableActions() -> SidebarWorkspaceTableActions {
        SidebarWorkspaceTableActions(
            attachScrollView: { _ in },
            closeWorkspace: { _ in },
            createWorkspaceAtEnd: {},
            createEmptyWorkspaceGroup: {},
            beginWorkspaceDrag: { _ in },
            movingWorkspaceCount: { _ in 1 },
            endWorkspaceDrag: {},
            isValidWorkspaceDrag: { true },
            updateWorkspaceDrag: { _, _, _ in nil },
            performWorkspaceDrop: { _, _, _ in false },
            commitWorkspaceDropPlan: { _ in false },
            clearWorkspaceDropIndicator: {},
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

    private struct TestRowContent: View, Equatable {
        var body: some View {
            EmptyView()
        }
    }
}
#endif
