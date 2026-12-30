import CmdrTerminal
import CmdrTerminalCore
import Foundation

extension WorkspaceTerminalFontSizeSnapshotProjection {
    struct LineageProjection {
        let lineage: TerminalFontSizeLineage?
        let representedRequestTokens: Set<UUID>
    }
}
