import Foundation

/// Presentation command a provider can request from the CMDR sidebar host.
public enum CmdrSidebarProviderPresentationRequest: Codable, Equatable, Sendable {
    /// Open the workspace popover on a preferred tab.
    case openWorkspacePopover(workspaceId: UUID, preferredTab: CmdrSidebarProviderWorkspacePopoverTab)
    /// Open a detached workspace window on a preferred tab.
    case openWorkspaceWindow(workspaceId: UUID, preferredTab: CmdrSidebarProviderWorkspacePopoverTab)
    /// Ask CMDR to open a URL.
    case openURL(String)
}
