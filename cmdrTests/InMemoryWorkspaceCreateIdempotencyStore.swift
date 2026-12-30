import Foundation

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

final class InMemoryWorkspaceCreateIdempotencyStore:
    TerminalController.WorkspaceCreateIdempotencyPersisting {
    private var operationIDs: [UUID] = []

    func loadOperationIDs() -> [UUID] { operationIDs }

    func saveOperationIDs(_ operationIDs: [UUID]) {
        self.operationIDs = operationIDs
    }
}
