import Foundation
@testable import CmdrWorkspaces

@MainActor
final class ObservedStubTab: WorkspaceTabRepresenting {
    let id = UUID()
    var groupId: UUID?
    var isPinned = false
    var currentDirectory = "/tmp"
}
