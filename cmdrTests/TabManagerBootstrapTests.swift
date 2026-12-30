import Testing
import CmdrRemoteSession

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@Suite
struct TabManagerBootstrapTests {
    @MainActor
    @Test
    func appBootstrapManagerDoesNotCreateAWorkspaceOrTerminal() {
        let nativeSSHConnectionBroker = NativeSSHConnectionBroker()
        let manager = TabManager.makeAppBootstrap(
            nativeSSHConnectionBroker: nativeSSHConnectionBroker
        )

        #expect(manager.tabs.isEmpty)
        #expect(manager.selectedWorkspace == nil)
        #expect(manager.selectedSurface == nil)
        #expect(manager.nativeSSHConnectionBroker === nativeSSHConnectionBroker)
    }
}
