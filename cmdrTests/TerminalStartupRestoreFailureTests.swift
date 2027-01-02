import Bonsplit
import CmdrCore
import Foundation
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@MainActor
private final class RejectingRestoreTabDelegate: BonsplitDelegate {
    func splitTabBar(
        _ controller: BonsplitController,
        shouldCreateTab tab: Bonsplit.Tab,
        inPane pane: PaneID
    ) -> Bool {
        false
    }
}

@MainActor
@Suite("Terminal startup restore failure handling", .serialized)
struct TerminalStartupRestoreFailureTests {




    private func makeAutoResumeDefaults() throws -> (store: UserDefaults, name: String) {
        let name = "cmdr-terminal-startup-failure-\(UUID().uuidString)"
        let store = try #require(UserDefaults(suiteName: name))
        store.set(true, forKey: AgentSessionAutoResumeSettings.autoResumeAgentSessionsKey)
        return (store, name)
    }

}
