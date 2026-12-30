import Bonsplit
import Foundation
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@MainActor
@Suite("Goto split action", .serialized)
struct GotoSplitActionTests {
    @Test(arguments: [
        NavigationDirection.left,
        .right,
        .up,
        .down,
    ])
    func directionalGotoSplitReturnsFalseAtSinglePaneEdge(
        _ direction: NavigationDirection
    ) throws {
        let manager = TabManager()
        let workspace = try #require(manager.selectedWorkspace)
        let panelId = try #require(workspace.focusedPanelId)
        let paneId = try #require(workspace.bonsplitController.focusedPaneId)

        #expect(!manager.moveSplitFocus(
            tabId: workspace.id,
            surfaceId: panelId,
            direction: direction
        ))
        #expect(workspace.bonsplitController.focusedPaneId == paneId)
        #expect(workspace.focusedPanelId == panelId)
    }
}
