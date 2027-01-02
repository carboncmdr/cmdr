import Foundation
import Testing

#if canImport(cmdr_DEV)
    @testable import cmdr_DEV
#elseif canImport(cmdr)
    @testable import cmdr
#endif

@Suite("Resume launcher cwd consistency")
struct ResumeLauncherCwdConsistencyTests {




}
