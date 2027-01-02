import Foundation
import Testing
import CmdrSettings

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@MainActor
@Suite(.serialized)
struct TabManagerTitleUpdateStalenessTests {



    @Test
    func delayedTypedTitleChangePreservesSourceLifecycle() {
        let terminalLifecycleID = UUID()
        let change = GhosttyTitleChange(
            tabId: UUID(),
            surfaceId: UUID(),
            title: "Lifecycle payload",
            sourceSurfaceIdentifier: ObjectIdentifier(NSObject()),
            terminalLifecycleID: terminalLifecycleID
        )

        let notification = Notification(
            name: .ghosttyDidSetTitle,
            userInfo: change.userInfo
        )

        #expect(
            GhosttyTitleChange(notification: notification)?.terminalLifecycleID
                == terminalLifecycleID
        )
    }


    private func drainMainQueue() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async {
                continuation.resume()
            }
        }
    }

}
