import XCTest

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

final class SidebarIdentifierFormattingTests: XCTestCase {

}
