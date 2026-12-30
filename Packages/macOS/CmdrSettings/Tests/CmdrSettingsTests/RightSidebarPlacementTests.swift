import CoreGraphics
import Foundation
import Testing
@testable import CmdrSettings

@Suite("RightSidebarPlacement")
struct RightSidebarPlacementTests {
    // MARK: - Setting value

    @Test func settingDefaultsToTheRightEdge() {
        let catalog = SettingCatalog()

        #expect(catalog.sidebar.rightPosition.id == "sidebar.rightPosition")
        #expect(catalog.sidebar.rightPosition.defaultValue == .right)
    }

    @Test func positionRoundTripsThroughJSONAndUserDefaults() {
        #expect(RightSidebarPosition.decodeFromJSON("left") == .left)
        #expect(RightSidebarPosition.decodeFromJSON("right") == .right)
        #expect(RightSidebarPosition.decodeFromJSON("middle") == nil)
        #expect(RightSidebarPosition.decodeFromJSON(nil) == nil)
        #expect(RightSidebarPosition.left.encodeForJSON() as? String == "left")
        #expect(RightSidebarPosition.decodeFromUserDefaults("left") == .left)
        #expect(RightSidebarPosition.right.encodeForUserDefaults() as? String == "right")
    }

    // MARK: - Divider geometry

    @Test func leadingPlacementOffsetsTheDividerPastTheWorkspacesSidebar() {
        let placement = RightSidebarPlacement(position: .left)

        #expect(
            placement.dividerX(totalWidth: 1_400, sidebarWidth: 320, leadingInset: 260) == 580
        )
        #expect(
            placement.dividerX(totalWidth: 1_400, sidebarWidth: 320, leadingInset: 0) == 320
        )
    }

    @Test func trailingPlacementIgnoresTheLeadingInset() {
        #expect(
            RightSidebarPlacement(position: .right)
                .dividerX(totalWidth: 1_400, sidebarWidth: 320, leadingInset: 260) == 1_080
        )
    }

    @Test func leadingInsetStaysClampedToTheContentArea() {
        #expect(
            RightSidebarPlacement(position: .left)
                .dividerX(totalWidth: 500, sidebarWidth: 320, leadingInset: 400) == 500
        )
        #expect(
            RightSidebarPlacement(position: .left)
                .dividerX(totalWidth: 500, sidebarWidth: -40, leadingInset: -100) == 0
        )
        #expect(
            RightSidebarPlacement(position: .left)
                .dividerX(totalWidth: 0, sidebarWidth: 320, leadingInset: 100) == 0
        )
    }

    @Test func rightPlacementKeepsTheDividerAtTheTrailingEdge() {
        let placement = RightSidebarPlacement(position: .right)

        #expect(placement.edge == .trailing)
        #expect(!placement.isLeading)
        #expect(placement.dividerX(totalWidth: 1_200, sidebarWidth: 320) == 880)
    }

    @Test func leftPlacementPutsTheDividerAtTheLeadingEdge() {
        let placement = RightSidebarPlacement(position: .left)

        #expect(placement.edge == .leading)
        #expect(placement.isLeading)
        #expect(placement.dividerX(totalWidth: 1_200, sidebarWidth: 320) == 320)
    }

    @Test func dividerStaysInsideTheContentAreaForOversizedWidths() {
        #expect(
            RightSidebarPlacement(position: .right)
                .dividerX(totalWidth: 500, sidebarWidth: 900) == 0
        )
        #expect(
            RightSidebarPlacement(position: .right)
                .dividerX(totalWidth: 500, sidebarWidth: -40) == 500
        )
        #expect(
            RightSidebarPlacement(position: .left)
                .dividerX(totalWidth: 500, sidebarWidth: 900) == 500
        )
        #expect(
            RightSidebarPlacement(position: .left)
                .dividerX(totalWidth: 500, sidebarWidth: -40) == 0
        )
    }

    // MARK: - Divider drag

    @Test func draggingLeftGrowsARightSidebar() {
        let placement = RightSidebarPlacement(position: .right)

        #expect(placement.resizedWidth(startWidth: 320, translation: -60) == 380)
        #expect(placement.resizedWidth(startWidth: 320, translation: 60) == 260)
    }

    @Test func draggingRightGrowsALeftSidebar() {
        let placement = RightSidebarPlacement(position: .left)

        #expect(placement.resizedWidth(startWidth: 320, translation: 60) == 380)
        #expect(placement.resizedWidth(startWidth: 320, translation: -60) == 260)
    }

    // MARK: - Region order

    @Test func rightPlacementPutsTheToolSidebarAfterTheTerminal() {
        #expect(
            RightSidebarPlacement.panelOrder(
                position: .right,
                showsWorkspacesSidebar: true,
                showsToolSidebar: true
            ) == [.workspacesSidebar, .terminal, .toolSidebar]
        )
    }

    @Test func leftPlacementReplacesTheWorkspacesSidebarSlotWithTheToolSidebar() {
        #expect(
            RightSidebarPlacement.panelOrder(
                position: .left,
                showsWorkspacesSidebar: true,
                showsToolSidebar: true
            ) == [.toolSidebar, .terminal]
        )
    }

    @Test func leftPlacementNeverShowsTheWorkspacesSidebar() {
        let placement = RightSidebarPlacement(position: .left)

        #expect(!placement.effectiveWorkspacesSidebarVisible(requested: true))
        #expect(!placement.effectiveWorkspacesSidebarVisible(requested: false))
        #expect(RightSidebarPlacement(position: .right).effectiveWorkspacesSidebarVisible(requested: true))
        #expect(!RightSidebarPlacement(position: .right).effectiveWorkspacesSidebarVisible(requested: false))
    }

    @Test func sidebarToggleRoutesToTheVisibleSidebar() {
        #expect(RightSidebarPlacement(position: .left).sidebarToggleTarget == .toolSidebar)
        #expect(RightSidebarPlacement(position: .right).sidebarToggleTarget == .workspacesSidebar)
    }

    @Test func hiddenWorkspacesSidebarLeavesTheToolSidebarAtTheWindowEdge() {
        #expect(
            RightSidebarPlacement.panelOrder(
                position: .left,
                showsWorkspacesSidebar: false,
                showsToolSidebar: true
            ) == [.toolSidebar, .terminal]
        )
        #expect(
            RightSidebarPlacement.panelOrder(
                position: .right,
                showsWorkspacesSidebar: false,
                showsToolSidebar: true
            ) == [.terminal, .toolSidebar]
        )
    }

    @Test func hiddenToolSidebarLeavesOnlyTheWorkspacesSidebarAndTerminal() {
        for position in RightSidebarPosition.allCases {
            #expect(
                RightSidebarPlacement.panelOrder(
                    position: position,
                    showsWorkspacesSidebar: true,
                    showsToolSidebar: false
                ) == [.workspacesSidebar, .terminal]
            )
            #expect(
                RightSidebarPlacement.panelOrder(
                    position: position,
                    showsWorkspacesSidebar: false,
                    showsToolSidebar: false
                ) == [.terminal]
            )
        }
    }
}
