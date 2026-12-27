import Foundation

/// Which side of the main window the tool sidebar (Files, Find, Vault, Dock,
/// Cloud) is drawn on. The panel keeps its name, its shortcuts and its modes
/// either way; only its physical edge changes.
public enum RightSidebarPosition: String, CaseIterable, Sendable, SettingCodable {
    /// The shipped placement: the panel sits at the trailing (right) edge.
    case right
    /// The panel sits at the leading (left) edge, inside the workspaces sidebar.
    case left
}
