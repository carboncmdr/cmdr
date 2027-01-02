import AppKit
import Foundation
import WebKit

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

enum SurfaceSelectionTestError: Error {
    case expectedSnapshot
    case navigationFailed(String)
}
