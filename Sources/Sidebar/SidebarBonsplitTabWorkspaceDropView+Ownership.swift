import AppKit
import CmdrFoundation

extension SidebarBonsplitTabWorkspaceDropView {
    /// SwiftUI and NSTableView sidebars share this same native destination.
    ///
    /// The cloud/remote ownership feedback policy was removed together with the
    /// CmdrCloud package, so workspace drops no longer need rejection badges.
    func updateOwnershipFeedback(action: SidebarDropPlanner.WorkspaceDropAction?, pasteboard: NSPasteboard) {
        _ = action
        _ = pasteboard
    }
}
