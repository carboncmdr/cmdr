import AppKit
import CmdrWorkspaces
import Testing
@testable import cmdr_DEV

#if DEBUG
@Suite(.serialized)
@MainActor
struct SidebarWorkspaceRowRetirementTests {
    @Test
    func tableRetirementInvalidatesDescriptionLinkAccessibility() async throws {
        let url = try #require(URL(string: "https://cmdr.com"))
        let model = SidebarWorkspaceRowSuspensionTests.makeModel(
            customDescription: "[cmdr](\(url.absoluteString))"
        )
        let mounted = try await mount(
            model: model,
            actions: SidebarWorkspaceRowSuspensionTests.makeActions(model: model)
        )
        defer { mounted.window.close() }
        let textView = try #require(
            descendants(of: mounted.cell)
                .compactMap { $0 as? SidebarRowTextView }
                .first { $0.attributedStringValue.string == "cmdr" }
        )
        let accessibilityLink = try #require(
            (textView.accessibilityChildren() ?? [])
                .compactMap { $0 as? SidebarRowTextAccessibilityLink }
                .first { $0.accessibilityURL() == url }
        )
        #expect(accessibilityLink.accessibilityParent() != nil)
        #expect(!accessibilityLink.accessibilityFrameInParentSpace().isEmpty)

        await removeMountedRow(mounted)

        #expect(textView.attributedStringValue.length == 0)
        #expect(accessibilityLink.accessibilityParent() == nil)
        #expect(accessibilityLink.accessibilityFrameInParentSpace().isEmpty)
        #expect(!accessibilityLink.accessibilityPerformPress())
    }


    @Test
    func tableRetirementClosesChecklistPopover() async throws {
        let model = SidebarWorkspaceRowSuspensionTests.makeModel(
            checklistItems: [WorkspaceChecklistItem(text: "Draft")],
            isChecklistPopoverPresented: true,
            checklistStyle: .popover
        )
        let existingWindowIds = Set(NSApplication.shared.windows.map(ObjectIdentifier.init))
        let mounted = try await mount(
            model: model,
            actions: SidebarWorkspaceRowSuspensionTests.makeActions(model: model)
        )
        defer { mounted.window.close() }
        let popoverWindow = try #require(
            NSApplication.shared.windows.first {
                !existingWindowIds.contains(ObjectIdentifier($0))
                    && $0 !== mounted.window
                    && $0.isVisible
            }
        )

        let popoverCloseWaiter = SidebarPopoverCloseWaiter(window: popoverWindow)
        await removeMountedRow(mounted)
        await popoverCloseWaiter.wait()

        #expect(!popoverWindow.isVisible)
    }



    @Test
    func rowEditClassifiesOnlyOrderPreservingDropsAndAdds() {
        #expect(SidebarWorkspaceTableRowEdit(from: [1, 2, 3], to: [1, 3]) == .remove([1]))
        #expect(SidebarWorkspaceTableRowEdit(from: [1, 2, 3, 4], to: [2, 4]) == .remove([0, 2]))
        #expect(SidebarWorkspaceTableRowEdit(from: [1, 3], to: [1, 2, 3, 4]) == .insert([1, 3]))
        #expect(SidebarWorkspaceTableRowEdit(from: [1, 2], to: []) == .remove([0, 1]))
        // Reorders, mixed edits, no-ops, and duplicate ids keep the reload path.
        #expect(SidebarWorkspaceTableRowEdit(from: [1, 2, 3], to: [3, 1]) == nil)
        #expect(SidebarWorkspaceTableRowEdit(from: [1, 2, 3], to: [1, 4]) == nil)
        #expect(SidebarWorkspaceTableRowEdit(from: [1, 2], to: [1, 2]) == nil)
        #expect(SidebarWorkspaceTableRowEdit(from: [1, 1, 2], to: [1, 2]) == nil)
    }



    private func removeMountedRow(_ mounted: (
        controller: SidebarWorkspaceTableController,
        container: SidebarWorkspaceTableContainerView,
        window: NSWindow,
        tableActions: SidebarWorkspaceTableActions,
        cell: SidebarWorkspaceRowTableCellView
    )) async {
        mounted.controller.apply(
            rows: [],
            actions: mounted.tableActions,
            workspaceIds: [],
            selectedWorkspaceId: nil,
            selectedScrollTargetWorkspaceId: nil
        )
        await flushStagedTableMutations()
        mounted.container.tableView.layoutSubtreeIfNeeded()
    }

    private func makeTableActions() -> SidebarWorkspaceTableActions {
        SidebarWorkspaceTableActions(
            attachScrollView: { _ in }, closeWorkspace: { _ in }, createWorkspaceAtEnd: {},
            createEmptyWorkspaceGroup: {}, beginWorkspaceDrag: { _ in },
            movingWorkspaceCount: { _ in 1 }, endWorkspaceDrag: {},
            isValidWorkspaceDrag: { true }, updateWorkspaceDrag: { _, _, _ in nil },
            performWorkspaceDrop: { _, _, _ in false }, commitWorkspaceDropPlan: { _ in false },
            clearWorkspaceDropIndicator: {}, currentDropIndicator: { nil },
            currentDropIndicatorScope: { .raw }, canPerformBonsplitAction: { _, _ in false },
            moveBonsplitToExistingWorkspace: { _, _ in false },
            moveBonsplitToNewWorkspace: { _, _ in nil }, didMoveBonsplitToWorkspace: { _ in },
            updateDragAutoscroll: {}, setBonsplitDropTargetCollectionActive: { _ in },
            setBonsplitDropIndicator: { _ in }
        )
    }

    private func flushStagedTableMutations() async {
        await withCheckedContinuation { continuation in
            RunLoop.main.perform(inModes: [.common]) { continuation.resume() }
        }
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews + view.subviews.flatMap { descendants(of: $0) }
    }
}

@MainActor
private final class SidebarPopoverCloseWaiter: NSObject {
    private let window: NSWindow
    private var didClose = false
    private var waitContinuation: CheckedContinuation<Void, Never>?

    init(window: NSWindow) {
        self.window = window
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(popoverDidClose(_:)),
            name: NSPopover.didCloseNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func wait() async {
        guard window.isVisible, !didClose else {
            finish()
            return
        }
        await withCheckedContinuation { continuation in
            guard window.isVisible, !didClose else {
                finish()
                continuation.resume()
                return
            }
            precondition(waitContinuation == nil)
            waitContinuation = continuation
        }
    }

    @objc
    private func popoverDidClose(_ notification: Notification) {
        // AppKit still has the popover content attached when it posts
        // `didClose`; use that stable relationship to reject unrelated
        // popovers, then let its backing-window visibility settle after the
        // notification-delivery turn.
        guard let popover = notification.object as? NSPopover,
              popover.contentViewController?.view.window === window
        else { return }
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            Task { @MainActor [weak self] in
                self?.finish()
            }
        }
    }

    private func finish() {
        guard !didClose else { return }
        didClose = true
        NotificationCenter.default.removeObserver(self)
        waitContinuation?.resume()
        waitContinuation = nil
    }
}
#endif
