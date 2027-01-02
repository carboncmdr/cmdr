import AppKit
import Testing
import CmdrTerminal

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@MainActor
@Suite(.serialized)
struct WorkspaceTerminalFocusRecoverySwiftTests {
#if DEBUG





    @Test
    func rightSidebarDockHiddenTinyFirstResponderReappliesGhosttyFocusAfterGeometrySettles() async throws {
        try await AppContextSerialGate.withExclusiveAppContext {
            let originalAppDelegate = AppDelegate.shared
            AppDelegate.shared = nil
            defer { AppDelegate.shared = originalAppDelegate }

            let panel = TerminalPanel(
                workspaceId: UUID(),
                focusPlacement: .rightSidebarDock
            )
            let window = makeWindow()
            defer { window.orderOut(nil) }
            let contentView = try #require(window.contentView, "Expected content view")

            panel.hostedView.frame = contentView.bounds
            contentView.addSubview(panel.hostedView)
            panel.hostedView.setVisibleInUI(true)
            panel.hostedView.setActive(true)

            window.makeKeyAndOrderFront(nil)
            window.displayIfNeeded()
            contentView.layoutSubtreeIfNeeded()
            panel.hostedView.layoutSubtreeIfNeeded()
            await AppKitTestEventPump().startSurface(panel.surface)
            panel.hostedView.reconcileGeometryNow()
            try #require(panel.surface.hasLiveSurface)
            await AppKitTestEventPump().drain()

            let surfaceView = try #require(findSurfaceView(in: panel.hostedView), "Expected terminal surface view")

            window.makeFirstResponder(nil)
            panel.surface.setFocus(false)
            #expect(!panel.surface.debugDesiredFocusState())

            surfaceView.frame = NSRect(x: 0, y: 0, width: 0, height: 0)
            #expect(window.makeFirstResponder(surfaceView))
            _ = await AppKitTestEventPump().waitUntil { panel.hostedView.isSurfaceViewFirstResponder() }
            #expect(panel.hostedView.isSurfaceViewFirstResponder())
            #expect(panel.hostedView.debugRenderStats().desiredFocus)
            #expect(
                !panel.surface.debugDesiredFocusState(),
                "Right-sidebar dock handoff should defer Ghostty focus until geometry is usable"
            )

            await AppKitTestEventPump().drain()
            #expect(
                !panel.surface.debugDesiredFocusState(),
                "The dock deferred apply can fire while geometry is still unusable"
            )

            surfaceView.frame = NSRect(x: 0, y: 0, width: 180, height: 220)
            surfaceView.layoutSubtreeIfNeeded()
            panel.hostedView.layoutSubtreeIfNeeded()
            await AppKitTestEventPump().drain()

            _ = await AppKitTestEventPump().waitUntil { panel.surface.debugDesiredFocusState() }
            #expect(
                panel.surface.debugDesiredFocusState(),
                "Right-sidebar dock deferred focus reconciliation should reapply Ghostty focus once geometry becomes usable"
            )
        }
    }

    @Test
    func rightSidebarDockAutomaticVisibilityApplyDoesNotStealMainTerminalFocus() async throws {
        try await AppContextSerialGate.withExclusiveAppContext {
            let originalAppDelegate = AppDelegate.shared
            AppDelegate.shared = nil
            defer { AppDelegate.shared = originalAppDelegate }

            let mainPanel = TerminalPanel(workspaceId: UUID())
            let dockPanel = TerminalPanel(
                workspaceId: UUID(),
                focusPlacement: .rightSidebarDock
            )
            let window = makeWindow()
            defer { window.orderOut(nil) }
            let contentView = try #require(window.contentView, "Expected content view")

            mainPanel.hostedView.frame = contentView.bounds
            dockPanel.hostedView.frame = contentView.bounds
            contentView.addSubview(mainPanel.hostedView)
            contentView.addSubview(dockPanel.hostedView)
            mainPanel.hostedView.setVisibleInUI(true)
            mainPanel.hostedView.setActive(true)
            dockPanel.hostedView.setVisibleInUI(false)
            dockPanel.hostedView.setActive(true)

            window.makeKeyAndOrderFront(nil)
            window.displayIfNeeded()
            contentView.layoutSubtreeIfNeeded()
            mainPanel.hostedView.layoutSubtreeIfNeeded()
            dockPanel.hostedView.layoutSubtreeIfNeeded()
            await AppKitTestEventPump().drain()

            let mainSurfaceView = try #require(findSurfaceView(in: mainPanel.hostedView), "Expected main terminal surface view")
            _ = try #require(findSurfaceView(in: dockPanel.hostedView), "Expected dock terminal surface view")

            #expect(window.makeFirstResponder(mainSurfaceView))
            #expect(window.firstResponder === mainSurfaceView)
            dockPanel.surface.setFocus(false)
            #expect(!dockPanel.surface.debugDesiredFocusState())

            dockPanel.hostedView.setVisibleInUI(true)
            dockPanel.hostedView.layoutSubtreeIfNeeded()
            await AppKitTestEventPump().drain()

            #expect(window.firstResponder === mainSurfaceView)
            #expect(!dockPanel.hostedView.debugRenderStats().desiredFocus)
            #expect(
                !dockPanel.surface.debugDesiredFocusState(),
                "Dock visibility/readiness applies must not steal keyboard focus without an active hidden/tiny handoff"
            )
        }
    }
#endif

    private func makeWindow() -> NSWindow {
        KeyStatusTestWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 220),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
    }

    private func findSurfaceView(in hostedView: GhosttySurfaceScrollView) -> GhosttyNSView? {
        var stack: [NSView] = [hostedView]
        while let current = stack.popLast() {
            if let surfaceView = current as? GhosttyNSView {
                return surfaceView
            }
            stack.append(contentsOf: current.subviews)
        }
        return nil
    }

#if DEBUG
    private func findMountedSearchField(in hostedView: GhosttySurfaceScrollView) -> NSTextField? {
        guard let overlay = hostedView.debugSearchOverlayHostingViewForTesting() else { return nil }
        var stack: [NSView] = [overlay]
        while let current = stack.popLast() {
            if let field = current as? NSTextField, field.isEditable {
                return field
            }
            stack.append(contentsOf: current.subviews)
        }
        return nil
    }
#endif
}
