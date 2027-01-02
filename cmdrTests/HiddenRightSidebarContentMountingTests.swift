import AppKit
import CmdrAppKitSupportUI
import CmdrSettings
import SwiftUI
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@MainActor
@Suite("Hidden right sidebar content mounting", .serialized)
struct HiddenRightSidebarContentMountingTests {
    @Test func coldHiddenRightSidebarDoesNotMountContent() {
        #expect(
            !RightSidebarContentMountPolicy.shouldMountContent(
                isRightSidebarVisible: false,
                hasMountedContent: false
            )
        )
    }

    @Test func hiddenRightSidebarKeepsContentMountedAfterInitialMount() {
        #expect(
            RightSidebarContentMountPolicy.shouldMountContent(
                isRightSidebarVisible: false,
                hasMountedContent: true
            )
        )
    }


    private static func firstSubview(
        in view: NSView,
        matching predicate: (NSView) -> Bool
    ) -> NSView? {
        if predicate(view) {
            return view
        }

        for subview in view.subviews {
            if let match = firstSubview(in: subview, matching: predicate) {
                return match
            }
        }

        return nil
    }
}
