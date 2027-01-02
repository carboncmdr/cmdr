import AppKit
import CmdrTerminal
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@MainActor
@Suite("Recoverable main window lifecycle", .serialized)
struct RecoverableMainWindowLifecycleTests {





    @Test("Frozen window snapshot strips scrollback from every container")
    func frozenWindowSnapshotStripsScrollbackFromEveryContainer() throws {
        let workspacePanelId = UUID()
        let workspaceDockPanelId = UUID()
        let windowDockPanelId = UUID()
        var workspace = SessionWorkspaceSnapshot(
            processTitle: "Terminal",
            isPinned: false,
            currentDirectory: "/tmp",
            layout: .pane(SessionPaneLayoutSnapshot(
                panelIds: [workspacePanelId],
                selectedPanelId: workspacePanelId
            )),
            panels: [terminalPanelSnapshot(
                id: workspacePanelId,
                scrollback: "workspace output"
            )],
            statusEntries: [],
            logEntries: []
        )
        workspace.dock = splitContainerSnapshot(
            panel: terminalPanelSnapshot(
                id: workspaceDockPanelId,
                scrollback: "workspace dock output"
            )
        )
        let frozen = SessionWindowSnapshot(
            windowId: UUID(),
            frame: nil,
            display: nil,
            tabManager: SessionTabManagerSnapshot(
                selectedWorkspaceIndex: 0,
                workspaces: [workspace]
            ),
            sidebar: SessionSidebarSnapshot(
                isVisible: true,
                selection: .tabs,
                width: SessionPersistencePolicy.defaultSidebarWidth
            ),
            dock: splitContainerSnapshot(
                panel: terminalPanelSnapshot(
                    id: windowDockPanelId,
                    scrollback: "window dock output"
                )
            )
        )

        let lightweight = frozen.respectingScrollbackInclusion(false)
        let full = frozen.respectingScrollbackInclusion(true)

        #expect(lightweight.tabManager.workspaces[0].panels[0].terminal?.scrollback == nil)
        #expect(lightweight.tabManager.workspaces[0].dock?.panels[0].terminal?.scrollback == nil)
        #expect(lightweight.dock?.panels[0].terminal?.scrollback == nil)
        #expect(full.tabManager.workspaces[0].panels[0].terminal?.scrollback == "workspace output")
        #expect(full.tabManager.workspaces[0].dock?.panels[0].terminal?.scrollback == "workspace dock output")
        #expect(full.dock?.panels[0].terminal?.scrollback == "window dock output")
        #expect(frozen.dock?.panels[0].terminal?.scrollback == "window dock output")
    }



    @Test("Autosave projection bounds full route fingerprints")
    func autosaveProjectionBoundsFullRouteFingerprints() {
        let orderedWindowIds = (0..<15).map { _ in UUID() }
        let projection = MainWindowRouteAutosaveProjection(
            orderedWindowIds: orderedWindowIds,
            previouslyPersistedWindowIds: [orderedWindowIds[2], orderedWindowIds[14]],
            maximumFingerprintWindows: 3
        )

        #expect(projection.orderedWindowIds == orderedWindowIds)
        #expect(
            projection.fingerprintWindowIds == [
                orderedWindowIds[2],
                orderedWindowIds[14],
                orderedWindowIds[0],
            ]
        )
    }

    private func makeMainWindow(id: UUID) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.identifier = NSUserInterfaceItemIdentifier("cmdr.main.\(id.uuidString)")
        window.isReleasedWhenClosed = false
        return window
    }

    private func unverifiedProcessDetectedResumeBinding() -> SurfaceResumeBindingSnapshot {
        SurfaceResumeBindingSnapshot(
            name: "tmux",
            kind: "tmux",
            command: "tmux attach-session -t recovered",
            cwd: "/tmp",
            checkpointId: "recovered",
            source: "process-detected",
            autoResume: true,
            approvalPolicy: .auto,
            approvalRecordId: "previously-approved",
            updatedAt: 1_999_999_999
        )
    }


    private func expectManualRecoveryBinding(
        _ binding: SurfaceResumeBindingSnapshot?
    ) throws {
        let binding = try #require(binding)
        #expect(binding.command == "tmux attach-session -t recovered")
        #expect(binding.checkpointId == "recovered")
        #expect(binding.autoResume == false)
        #expect(binding.approvalPolicy == .manual)
        #expect(binding.approvalRecordId == nil)
    }

    private func terminalPanelSnapshot(
        id: UUID,
        scrollback: String
    ) -> SessionPanelSnapshot {
        SessionPanelSnapshot(
            id: id,
            type: .terminal,
            title: "Terminal",
            customTitle: nil,
            directory: "/tmp",
            isPinned: false,
            isManuallyUnread: false,
            listeningPorts: [],
            ttyName: nil,
            terminal: SessionTerminalPanelSnapshot(
                workingDirectory: "/tmp",
                scrollback: scrollback
            ),
            browser: nil,
            markdown: nil,
            filePreview: nil,
            rightSidebarTool: nil
        )
    }

    private func splitContainerSnapshot(
        panel: SessionPanelSnapshot
    ) -> SessionSplitContainerSnapshot {
        SessionSplitContainerSnapshot(
            focusedPanelId: panel.id,
            layout: .pane(SessionPaneLayoutSnapshot(
                panelIds: [panel.id],
                selectedPanelId: panel.id
            )),
            panels: [panel]
        )
    }
}
