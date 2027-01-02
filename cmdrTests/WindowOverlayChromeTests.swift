import AppKit
import Bonsplit
import CmdrAppKitSupportUI
import Foundation
import SwiftUI
import Testing
import WebKit

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@MainActor
@Suite(.serialized)
struct WindowOverlayChromeTests {





    @Test("Pane swap selection keeps source distinct and commits the hovered target")
    func paneSwapSelectionCommitsDistinctHoveredTarget() {
        let sourcePaneID = UUID()
        let targetPaneID = UUID()
        var state = PaneSwapSelectionState(sourcePaneID: sourcePaneID)

        #expect(state.targetPaneID == nil)
        #expect(state.handle(.hover(sourcePaneID)) == .none)
        #expect(state.targetPaneID == nil)
        #expect(state.handle(.hover(targetPaneID)) == .none)
        #expect(state.targetPaneID == targetPaneID)
        #expect(
            state.handle(.primaryClick) == .commit(
                sourcePaneID: sourcePaneID,
                targetPaneID: targetPaneID
            )
        )
        #expect(state.targetPaneID == nil)
    }

    @Test(
        "Pane swap selection cancellation abandons the active target",
        arguments: [
            PaneSwapSelectionCancellationReason.escapeKey,
            .secondaryClick,
            .abandonedInteraction,
            .windowDeactivated,
            .layoutChanged,
        ]
    )
    func paneSwapSelectionCancellation(reason: PaneSwapSelectionCancellationReason) {
        let sourcePaneID = UUID()
        let targetPaneID = UUID()
        var state = PaneSwapSelectionState(sourcePaneID: sourcePaneID)

        _ = state.handle(.hover(targetPaneID))
        #expect(state.targetPaneID == targetPaneID)
        #expect(state.handle(.cancel(reason)) == .cancel(reason))
        #expect(state.targetPaneID == nil)
    }


    private func makeWindow() -> NSWindow {
        makeWindow(withBrowserHost: false)
    }

    private func makeWindow(withBrowserHost: Bool) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        let fixture = chromeFixture.overlay {
            if withBrowserHost {
                WindowContentOverlayBrowserHost()
            }
        }
        window.contentView = MainWindowHostingView(rootView: fixture)
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    private var chromeFixture: some View {
        HStack(spacing: 0) {
            Marker(identifier: "overlay.sidebar").frame(width: 240).frame(maxHeight: .infinity)
            VStack(spacing: 0) {
                Marker(identifier: "overlay.tabs").frame(height: 28)
                HStack(spacing: 0) {
                    Marker(identifier: "overlay.terminal").frame(maxWidth: .infinity, maxHeight: .infinity)
                    Marker(identifier: "overlay.browser").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .ignoresSafeArea(.container, edges: .top)
    }

    private func find(_ identifier: String, in view: NSView) -> NSView? {
        if view.identifier?.rawValue == identifier { return view }
        for child in view.subviews {
            if let found = find(identifier, in: child) { return found }
        }
        return nil
    }

    private struct Marker: NSViewRepresentable {
        let identifier: String

        func makeNSView(context: Context) -> NSView {
            let view = NSView()
            view.identifier = NSUserInterfaceItemIdentifier(identifier)
            return view
        }

        func updateNSView(_ nsView: NSView, context: Context) {}
    }

    private final class FlippedContentView: NSView {
        override var isFlipped: Bool { true }
    }
}
