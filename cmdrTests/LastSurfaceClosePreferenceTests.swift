import Foundation
import Testing
import CmdrSettings

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

/// A @MainActor Swift Testing body already runs inside a main queue block, so
/// the main queue cannot drain until the test returns and every
/// `drainMainQueue` call spins the run loop until its timeout. Spin briefly.
private let mainActorTestMainQueueSpin: TimeInterval = 0.1

@MainActor
@Suite(.serialized)
struct LastSurfaceClosePreferenceTests {
    private func drainMainQueueForCloseTest(timeout: TimeInterval) {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        } while Date() < deadline
    }
    private let closeWorkspaceOnLastSurfaceKey = "closeWorkspaceOnLastSurfaceShortcut"















}
