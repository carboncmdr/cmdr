import AppKit

final class TitlebarAccessoryContainerView: NSView {
    static func shouldResolveWindowDragHit(eventType: NSEvent.EventType?) -> Bool {
        eventType == nil || eventType == .leftMouseDown
    }

    /// Called with the new window (or nil) whenever AppKit moves this view.
    var onWindowChange: ((NSWindow?) -> Void)?

    /// Leading strip that belongs to the content underneath (a leading tool
    /// sidebar): clicks there must fall through to its mode bar instead of
    /// being captured by the titlebar accessory container.
    var passthroughLeadingWidth: CGFloat = 0

    override var mouseDownCanMoveWindow: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onWindowChange?(window)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if passthroughLeadingWidth > 0 {
            let localPoint = superview.map { convert(point, from: $0) } ?? point
            if localPoint.x < passthroughLeadingWidth {
                return nil
            }
        }
        guard bounds.contains(point) else { return nil }
        guard Self.shouldResolveWindowDragHit(eventType: NSApp.currentEvent?.type) else {
            return super.hitTest(point)
        }
        return super.hitTest(point) ?? self
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount >= 2 {
            let result = handleTitlebarDoubleClick(
                window: window,
                behavior: .standardAction
            )
            if result.consumesEvent {
                return
            }
        }

        guard !isWindowDragSuppressed(window: window) else { return }

        if let window {
            withTemporaryWindowMovableEnabled(window: window) {
                window.performDrag(with: event)
            }
        } else {
            super.mouseDown(with: event)
        }
    }
}
