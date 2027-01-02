import AppKit
import Bonsplit

/// Shared copy for drag feedback over rejected pane transfers.
enum SurfaceTransferRejection: Error, LocalizedError, Equatable, Sendable {
    case cloudMachineMismatch

    var errorDescription: String? { message }

    var message: String {
        String(
            localized: "surfaceDrop.cloudMachineMismatch",
            defaultValue: "This workspace can only hold its own terminal and display splits."
        )
    }
}

/// A destination's ownership rule for transferred surfaces.
struct SurfaceOwnershipPolicy: Equatable, Sendable {
    init(cloudMachine: Any? = nil) {
        _ = cloudMachine
    }

    func rejection(for source: Any?) -> SurfaceTransferRejection? {
        _ = source
        return nil
    }
}

/// Owns a transient warning above AppKit portals without taking keyboard focus.
@MainActor
final class SurfaceDropFeedback {
    private(set) var rejection: SurfaceTransferRejection?
    private var badgeView: FileDropHintBadgeView?
    var badge: FileDropHintBadgeView {
        if let badgeView { return badgeView }
        let view = FileDropHintBadgeView(frame: .zero)
        badgeView = view
        return view
    }

    func update(_ rejection: SurfaceTransferRejection?, over target: NSView) {
        guard let rejection else { clear(); return }
        let host = target.window?.contentView?.superview ?? target
        let targetBounds = host.convert(target.bounds, from: target)
        let visibleBounds = host.bounds.intersection(targetBounds)
        guard !visibleBounds.isEmpty else { clear(); return }
        let changed = self.rejection != rejection || badge.superview == nil
        self.rejection = rejection
        if badge.superview !== host {
            badge.removeFromSuperview()
            host.addSubview(badge, positioned: .above, relativeTo: nil)
        }
        // Keep the warning out of the adjacent sidebar. Retain the window's
        // vertical room so the full message stays visible above a short split.
        let layoutBounds = NSRect(x: visibleBounds.minX, y: host.bounds.minY,
                                  width: visibleBounds.width, height: host.bounds.height)
        badge.show(
            text: rejection.message,
            centeredIn: targetBounds,
            clippedTo: layoutBounds,
            warning: true
        )
        if changed, let application = NSApp {
            NSAccessibility.post(
                element: application,
                notification: .announcementRequested,
                userInfo: [.announcement: rejection.message, .priority: NSAccessibilityPriorityLevel.high.rawValue]
            )
        }
    }

    func clear() {
        rejection = nil
        badgeView?.hideImmediately()
        badgeView?.removeFromSuperview()
    }
}

/// Resolves and performs pane-transfer drops through the target pane's owner.
@MainActor
final class PaneTransferDropRouter {
    /// The complete acceptance result for one pane-transfer payload.
    enum Resolution: Equatable {
        case notTransfer
        case rejected
        case accepted(Plan)
    }

    /// An immutable transfer accepted by one authoritative pane container.
    struct Plan: Equatable {
        let context: PaneDropContext
        let transfer: PaneDragTransfer
        let source: PaneTransferSourceResolver.Source
        let zone: DropZone
    }

    typealias ContainerResolver = @MainActor (PaneDropContext) -> (any PaneDropContainer)?

    private let containerResolver: ContainerResolver
    private let sourceResolver: PaneTransferSourceResolver
    private weak var activeContainer: (any PaneDropContainer)?
    private var activeContext: PaneDropContext?
    private var activePlan: Plan?
    private(set) var rejection: SurfaceTransferRejection?
    let feedback = SurfaceDropFeedback()

    init(
        containerResolver: @escaping ContainerResolver = { context in
            AppDelegate.shared?.paneDropContainer(for: context)
        },
        sourceResolver: PaneTransferSourceResolver? = nil
    ) {
        self.containerResolver = containerResolver
        self.sourceResolver = sourceResolver ?? PaneTransferSourceResolver()
    }

    /// Pins pane ownership at drag entry so every later phase uses the same owner.
    func begin(context: PaneDropContext) {
        activePlan = nil
        activeContainer = containerResolver(context)
        activeContext = activeContainer == nil ? nil : context
    }

    /// Returns the cached owner, resolving it when routing begins after drag entry.
    func container(for context: PaneDropContext) -> (any PaneDropContainer)? {
        if activeContext == context {
            return activeContainer
        }
        begin(context: context)
        return activeContainer
    }

    /// Applies the container's single acceptance and zone policy to a transfer.
    func resolve(
        pasteboard: NSPasteboard,
        context: PaneDropContext,
        proposedZone: DropZone
    ) -> Resolution {
        guard DragOverlayRoutingPolicy.hasBonsplitTabTransfer(pasteboard.types) else {
            activePlan = nil
            rejection = nil
            feedback.clear()
            return .notTransfer
        }
        guard let container = container(for: context) else {
            return reject(nil)
        }
        guard let transfer = sourceResolver.transfer(from: pasteboard) else {
            return reject(container.surfaceOwnershipPolicy.rejection(for: nil))
        }
        guard let source = sourceResolver.source(for: transfer) else {
            return reject(container.surfaceOwnershipPolicy.rejection(for: nil))
        }
        guard container.canPerformPortalPaneDrop(transfer, source: source) else {
            return reject(container.surfaceDropRejection(transfer, source: source))
        }
        rejection = nil
        feedback.clear()
        let zone = container.portalPaneDropZone(
            tabId: transfer.tabId,
            sourcePaneId: transfer.sourcePaneId,
            targetPane: context.paneId,
            proposedZone: proposedZone
        )
        let plan = Plan(
            context: context,
            transfer: transfer,
            source: source,
            zone: zone
        )
        activePlan = plan
        return .accepted(plan)
    }

    /// Executes a previously accepted transfer through the same pane owner.
    func perform(_ plan: Plan, pasteboard: NSPasteboard) -> Bool {
        defer { clear() }
        guard activePlan == plan,
              sourceResolver.transfer(from: pasteboard) == plan.transfer,
              sourceResolver.source(for: plan.transfer) == plan.source,
              let container = container(for: plan.context),
              container.canPerformPortalPaneDrop(plan.transfer, source: plan.source) else { return false }
        let handled = container.performPortalPaneDrop(
            tabId: plan.transfer.tabId,
            sourcePaneId: plan.transfer.sourcePaneId,
            targetPane: plan.context.paneId,
            zone: plan.zone,
            source: plan.source
        )
        if handled {
            sourceResolver.finishAcceptedDrop(
                plan.source,
                id: plan.transfer.tabId,
                pasteboard: pasteboard
            )
        }
        activePlan = nil
        return handled
    }

    /// Releases the owner when the drag or target context ends.
    func clear() {
        rejection = nil
        feedback.clear()
        activePlan = nil
        activeContainer = nil
        activeContext = nil
    }

    private func reject(_ reason: SurfaceTransferRejection?) -> Resolution {
        activePlan = nil
        rejection = reason
        return .rejected
    }
}
