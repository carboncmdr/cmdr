import Foundation
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@Suite(.serialized)
struct CmdrSocketEventMapperTests {
    @Test
    func paneResizeEventDistinguishesAppliedFromRemoteRequested() {
        CmdrEventBus.shared.resetForTesting()
        defer { CmdrEventBus.shared.resetForTesting() }
        let command = #"{"id":1,"method":"pane.resize","params":{"direction":"right","amount":10}}"#
        let localResponse = #"{"id":1,"ok":true,"result":{"pane_id":"local-pane"}}"#
        let remoteResponse = #"{"id":1,"ok":true,"result":{"pane_id":"remote-pane","remote":true}}"#

        CmdrSocketEventMapper.publish(command: command, response: localResponse)
        CmdrSocketEventMapper.publish(command: command, response: remoteResponse)

        // The bus is process-wide and other suites run in parallel, so an
        // unrelated surface teardown can publish between reset and snapshot.
        // Assert only on the events this test's commands map to.
        let events = CmdrEventBus.shared.retainedSnapshot().filter {
            ($0["name"] as? String)?.hasPrefix("pane.resize") == true
        }
        #expect(events.compactMap { $0["name"] as? String } == [
            "pane.resized",
            "pane.resize_requested",
        ])
        #expect(events.compactMap { $0["pane_id"] as? String } == [
            "local-pane",
            "remote-pane",
        ])
    }

    @Test
    func coderouterHandoffResponseIsNotPublishedToEvents() {
        CmdrEventBus.shared.resetForTesting()
        defer { CmdrEventBus.shared.resetForTesting() }
        let command = #"{"id":"coderouter-handoff-complete","method":"coderouter.handoff.complete","params":{}}"#
        let lease = "crh_" + String(repeating: "A", count: 43)
        let response = #"{"id":1,"ok":true,"result":{"teamId":"team_a","lease":"\#(lease)","expiresAt":"2099-01-01T00:00:00.000Z"}}"#

        CmdrSocketEventMapper.publish(command: command, response: response)

        #expect(CmdrEventBus.shared.retainedSnapshot().isEmpty)
        #expect(!CmdrSocketEventMapper.redactedNotificationParams(["body": lease]).values.contains { value in
            (value as? String) == lease
        })
    }

    @Test
    func coderouterHandoffUsesItsStrictRoute() {
        #expect(TerminalController.isCodeRouterHandoffCommand(#"{"method":"coderouter.handoff.complete","params":{}}"#))
        #expect(!TerminalController.isCodeRouterHandoffCommand(
            #"{"method":"coderouter.handoff","params":{}}"#
        ))
        let oversized = #"{"method":"coderouter.handoff.complete","params":{},"padding":""}"#
            .replacingOccurrences(of: #""padding":"""#, with: "\"padding\":\"\(String(repeating: "x", count: 5_000))\"")
        #expect(oversized.utf8.count > 4_096)
        #expect(TerminalController.isCodeRouterHandoffCommand(oversized))
    }

    @Test
    @MainActor
    func whitespaceWrappedHandoffUsesStrictAuthorizationAndNoEvents() {
        CmdrEventBus.shared.resetForTesting()
        defer { CmdrEventBus.shared.resetForTesting() }

        let command = #"{"id":1,"method":" \n coderouter.handoff.complete \t","params":{}}"#
        #expect(TerminalController.isCodeRouterHandoffCommand(command))
        #expect(
            TerminalController.shared.authorizedSocketCommand(
                command,
                peerProcessID: getpid(),
                peerHasSameUID: false
            ) == nil
        )

        let lease = "crh_" + String(repeating: "W", count: 43)
        let response = #"{"id":1,"ok":true,"result":{"teamId":"team_a","lease":"\#(lease)","expiresAt":"2099-01-01T00:00:00.000Z"}}"#
        CmdrSocketEventMapper.publish(command: command, response: response)
        #expect(CmdrEventBus.shared.retainedSnapshot().isEmpty)
    }

    @Test
    func finalHandoffWriteRejectsSignOutAndTeamGenerationChanges() {
        #expect(
            TerminalController.codeRouterHandoffSessionBindingIsCurrent(
                expectedGeneration: 7,
                expectedTeamID: "team_a",
                currentGeneration: 7,
                currentTeamID: "team_a",
                isAuthenticated: true
            )
        )
        // AuthCoordinator.signOut advances the session generation before its
        // first suspension point. The final write must reject the old binding.
        #expect(
            !TerminalController.codeRouterHandoffSessionBindingIsCurrent(
                expectedGeneration: 7,
                expectedTeamID: "team_a",
                currentGeneration: 8,
                currentTeamID: nil,
                isAuthenticated: false
            )
        )
        // Team selection does not advance authSessionGeneration, so the final
        // writer must compare the resolved team separately.
        #expect(
            !TerminalController.codeRouterHandoffSessionBindingIsCurrent(
                expectedGeneration: 7,
                expectedTeamID: "team_a",
                currentGeneration: 7,
                currentTeamID: "team_b",
                isAuthenticated: true
            )
        )
    }
}


private actor CodeRouterHandoffRequestProbe {
    private(set) var request: URLRequest?
    private var continuation: CheckedContinuation<Void, Never>?

    func record(_ request: URLRequest) {
        self.request = request
        continuation?.resume()
        continuation = nil
    }

    func waitForRequest() async {
        if request != nil { return }
        await withCheckedContinuation { continuation in
            self.continuation = continuation
        }
    }
}

private actor CodeRouterHandoffGate {
    private var released = false
    private var continuation: CheckedContinuation<Void, Never>?

    func wait() async {
        if released { return }
        await withCheckedContinuation { continuation in
            self.continuation = continuation
        }
    }

    func release() {
        released = true
        continuation?.resume()
        continuation = nil
    }
}

@Suite("CodeRouter native handoff client")
struct CodeRouterHandoffClientTests {
    private let baseURL = URL(string: "http://127.0.0.1:39123")!









}
