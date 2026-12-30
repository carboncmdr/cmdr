import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@MainActor
@Suite struct PortalDividerCursorOcclusionTests {
    @Test func sameTopmostWindowMayAssertCursor() {
        let occlusion = PortalDividerCursorOcclusion { _ in 10 }

        #expect(occlusion.mayAssertDividerCursor(screenPoint: .zero, windowNumber: 10))
    }

    @Test func overlappingWindowSuppressesCursor() {
        let occlusion = PortalDividerCursorOcclusion { _ in 11 }

        #expect(!occlusion.mayAssertDividerCursor(screenPoint: .zero, windowNumber: 10))
    }

    @Test func nilPointerWindowSuppressesCursor() {
        let occlusion = PortalDividerCursorOcclusion { _ in nil }

        #expect(!occlusion.mayAssertDividerCursor(screenPoint: .zero, windowNumber: 10))
    }

    @Test func nilHostWindowSuppressesCursor() {
        let occlusion = PortalDividerCursorOcclusion { _ in 10 }

        #expect(!occlusion.mayAssertDividerCursor(in: nil))
    }
}
