import Foundation
import OSLog

let workspaceCreateIdempotencyLogger = Logger(
    subsystem: "com.cmdrterm.app",
    category: "WorkspaceCreateIdempotency"
)

extension TerminalController {
    protocol WorkspaceCreateIdempotencyPersisting: Sendable {
        func loadOperationIDs() throws -> [UUID]
        func saveOperationIDs(_ operationIDs: [UUID]) throws
    }
}
