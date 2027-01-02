import AppKit
import Foundation
import Testing
import WebKit

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@MainActor
@Suite("Surface selection", .serialized)
struct SurfaceSelectionTests {
    // A pull request that edits this suite runs it in CI (choose_ci_suite.py).
    @Test func selectionValueTypesRejectInvalidPayloadStates() {
        #expect(SurfaceSelectionLineRange(start: 0, end: 1) == nil)
        #expect(SurfaceSelectionLineRange(start: 3, end: 2) == nil)
        #expect(SurfaceSelectionLineRange(start: 1, end: 1) != nil)

        let snapshot = SurfaceSelectionSnapshot.none(
            kind: .filePreview,
            filePath: "/tmp/example.swift"
        )
        #expect(!snapshot.hasSelection)
        #expect(snapshot.text.isEmpty)
        #expect(snapshot.lineRange == nil)

        let oversizedText = SurfaceSelectionSnapshot.boundedText(
            String(repeating: "x", count: SurfaceSelectionSnapshot.maximumTextBytes + 32)
        )
        #expect(oversizedText.utf8.count <= SurfaceSelectionSnapshot.maximumTextBytes)
        #expect(oversizedText.hasSuffix("…"))

        let oversizedUnicode = SurfaceSelectionSnapshot.boundedText(
            String(repeating: "😀", count: SurfaceSelectionSnapshot.maximumTextBytes / 4 + 32)
        )
        #expect(oversizedUnicode.utf8.count <= SurfaceSelectionSnapshot.maximumTextBytes)
        #expect(!oversizedUnicode.contains("\u{FFFD}"))
    }

    @Test func paneRoutingSelectsItsSurfaceAndFailsClosed() throws {
        let workspace = Workspace()
        let panelID = try #require(workspace.focusedPanelId)
        let paneID = try #require(workspace.paneId(forPanelId: panelID)?.id)

        let resolved = try #require(workspace.controlRequestedSurfaceTarget(
            explicitSurfaceID: nil,
            routedPaneID: paneID
        ))
        #expect(resolved.requestedSurfaceID == panelID)
        #expect(resolved.target?.surfaceID == panelID)
        #expect(workspace.controlRequestedSurfaceTarget(
            explicitSurfaceID: nil,
            routedPaneID: UUID()
        ) == nil)
    }




    private func snapshot(
        from result: SurfaceSelectionReadResult
    ) throws -> SurfaceSelectionSnapshot {
        guard case .snapshot(let snapshot) = result else {
            throw SurfaceSelectionTestError.expectedSnapshot
        }
        return snapshot
    }
}

private final class SurfaceSelectionFirstResponderView: NSView {
    override var acceptsFirstResponder: Bool { true }
}
