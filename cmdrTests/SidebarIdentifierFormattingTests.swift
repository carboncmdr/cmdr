import XCTest

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

final class SidebarIdentifierFormattingTests: XCTestCase {
    func testSidebarPortLabelFormatsCatalogPlaceholder() {
        let label = SidebarPortDisplayText.label(for: 2014)

        XCTAssertEqual(label, ":2014")
        XCTAssertFalse(label.contains("%lld"))
        XCTAssertFalse(label.contains(":2,014"))
    }

    func testSidebarPortTooltipFormatsCatalogPlaceholder() {
        let tooltip = SidebarPortDisplayText.openTooltip(for: 2014)

        XCTAssertTrue(tooltip.contains("2014"))
        XCTAssertFalse(tooltip.contains("%lld"))
        XCTAssertFalse(tooltip.contains("2,014"))
    }
}
