import Foundation
@testable import CmdrTerminal

final class FakeHibernationRecorder: AgentHibernationRecording {
    @MainActor
    func recordTerminalInput(workspaceId: UUID, panelId: UUID) {}
}
