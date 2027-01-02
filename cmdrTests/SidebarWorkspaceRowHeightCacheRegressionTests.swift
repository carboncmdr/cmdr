import AppKit
import Testing
@testable import cmdr_DEV

/// Red/green regression coverage for the sidebar close-clipping fix
/// (https://github.com/manaflow-ai/cmux/pull/11242). Closing a workspace
/// shifts `index` and `isFirstRow` for every row below it; before the fix the
/// height cache keyed on full model equality, so a close both forgot the
/// cached height of the entire tail (losing the content-matched entries the
/// stale-width `height(for:)` fallback depends on) and re-measured every
/// surviving row through hosted layout. These tests fail on the pre-fix
/// cache (`hasEquivalentContent` keying) and pass on
/// `hasEquivalentHeightContent`.
@Suite
@MainActor
struct SidebarWorkspaceRowHeightCacheRegressionTests {



    /// Pins the premise the cache keying relies on: `index` feeds only the
    /// accessibility label and `isFirstRow` only the drop-indicator frame in
    /// the apply pass, so neither may change what the measurement pass
    /// (`layoutContent(apply: false)`) returns. If a future change makes
    /// either field height-relevant, this fails and
    /// `hasHeightEquivalentContent` must stop neutralizing that field.
    @Test
    func positionFieldsDoNotAffectMeasuredCellHeight() {
        var tailModel = SidebarWorkspaceRowSuspensionTests.makeModel(
            customDescription: Array(
                repeating: "wraps across several sidebar lines to exceed the estimate",
                count: 4
            ).joined(separator: " ")
        )
        tailModel.index = 7
        tailModel.isFirstRow = false
        var headModel = tailModel
        headModel.index = 0
        headModel.isFirstRow = true

        let cell = SidebarWorkspaceRowTableCellView()
        cell.configure(
            model: tailModel,
            actions: SidebarWorkspaceRowSuspensionTests.makeActions(model: tailModel),
            isPointerHovering: false,
            contextMenuDidOpen: {},
            contextMenuDidClose: {}
        )
        let tailHeight = cell.layoutContent(model: tailModel, width: 300, apply: false)
        let headHeight = cell.layoutContent(model: headModel, width: 300, apply: false)
        #expect(tailHeight == headHeight)
        #expect(tailModel.hasHeightEquivalentContent(to: headModel))
    }

}
