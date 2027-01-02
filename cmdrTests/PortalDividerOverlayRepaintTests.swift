@preconcurrency import XCTest
import AppKit
import CmdrTerminal

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

extension TerminalWindowPortalLifecycleTests {







    // MARK: - Fixture

    struct DividerOverlayFixture {
        let portal: WindowTerminalPortal
        let anchor: NSView
        let contentView: NSView
        let hostedView: GhosttySurfaceScrollView
        /// A second bound hosted surface, so z-order tests can build real
        /// multi-pane states (two hosted siblings above/below the divider).
        let secondHostedView: GhosttySurfaceScrollView?
        let secondAnchor: NSView?
        let tearDown: () -> Void
    }

    @MainActor
    func makeDividerOverlayFixture(
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> DividerOverlayFixture {
        let window = makeTestWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 340)
        )
        realizeWindowLayout(window)
        let contentView = try XCTUnwrap(window.contentView, "Expected content view", file: file, line: line)

        let portal = makeTrackedPortal(window: window)
        let anchor = NSView(frame: NSRect(x: 8, y: 8, width: 240, height: 160))
        contentView.addSubview(anchor)

        let surface = makeTrackedTerminalSurface()
        portal.bind(hostedView: surface.hostedView, to: anchor, visibleInUI: true)
        portal.synchronizeHostedViewForAnchor(anchor)

        // A second hosted pane so placement tests exercise real sibling sets.
        let secondAnchor = NSView(frame: NSRect(x: 264, y: 8, width: 240, height: 160))
        contentView.addSubview(secondAnchor)
        let secondSurface = makeTrackedTerminalSurface()
        portal.bind(hostedView: secondSurface.hostedView, to: secondAnchor, visibleInUI: true)
        portal.synchronizeHostedViewForAnchor(secondAnchor)

        drainMainQueue()
        realizeWindowLayout(window)

        return DividerOverlayFixture(
            portal: portal,
            anchor: anchor,
            contentView: contentView,
            hostedView: surface.hostedView,
            secondHostedView: secondSurface.hostedView,
            secondAnchor: secondAnchor,
            tearDown: {
                NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: window)
                window.orderOut(nil)
            }
        )
    }

}
