import Foundation
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@Suite("Duplicate instance handling")
struct DuplicateInstanceHandlerTests {
    @Test("only the cmdr executable is considered a duplicate")
    func onlyCmdrExecutableMatches() {
        let app = URL(fileURLWithPath: "/Applications/cmdr.app/Contents/MacOS/cmdr")
        let cli = URL(fileURLWithPath: "/Applications/cmdr.app/Contents/Resources/bin/cmdr")
        #expect(!AppDelegate.isDuplicateApplicationExecutable(nil, mainExecutableURL: app))
        #expect(!AppDelegate.isDuplicateApplicationExecutable(app, mainExecutableURL: nil))
        let helper = URL(fileURLWithPath: "/usr/bin/osascript")

        #expect(AppDelegate.isDuplicateApplicationExecutable(app, mainExecutableURL: app))
        #expect(!AppDelegate.isDuplicateApplicationExecutable(cli, mainExecutableURL: app))
        #expect(!AppDelegate.isDuplicateApplicationExecutable(helper, mainExecutableURL: app))
    }
}
