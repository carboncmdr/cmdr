import CoreGraphics
import Foundation

/// Geometry policy for the tool sidebar's physical edge.
///
/// The right sidebar keeps its identity (width, modes, shortcuts, the
/// `rightSidebar*` user defaults keys) no matter which edge it is drawn on.
/// This value only turns the logical position into the geometry the window
/// layout needs: which side the divider sits on, which direction a drag grows
/// the panel, and the left-to-right order of the window's regions.
public struct RightSidebarPlacement: Sendable, Equatable {
    /// The window edge the panel is anchored to.
    public enum Edge: Sendable, Equatable {
        /// The leading (left) edge. The panel replaces the workspaces sidebar
        /// there instead of sitting next to it.
        case leading
        /// The trailing (right) edge, the shipped placement.
        case trailing
    }

    /// The edge the panel is anchored to.
    public let edge: Edge

    /// Creates a placement from the stored position setting.
    ///
    /// - Parameter position: The stored `sidebar.rightPosition` value.
    public init(position: RightSidebarPosition) {
        self.init(edge: position == .left ? .leading : .trailing)
    }

    /// Creates a placement from a resolved edge.
    ///
    /// - Parameter edge: The edge the panel is anchored to.
    public init(edge: Edge) {
        self.edge = edge
    }

    /// Whether the panel sits on the leading edge.
    public var isLeading: Bool { edge == .leading }

    /// The divider's x offset inside the content area.
    ///
    /// - Parameters:
    ///   - totalWidth: The width of the area the panel shares with the terminal.
    ///   - sidebarWidth: The panel's current width, including a collapsed `0`.
    /// - Returns: A divider position clamped into `0...totalWidth`, or `0`
    ///   while the content area has no positive width yet.
    public func dividerX(totalWidth: CGFloat, sidebarWidth: CGFloat) -> CGFloat {
        dividerX(totalWidth: totalWidth, sidebarWidth: sidebarWidth, leadingInset: 0)
    }

    /// The divider's x offset inside the window content area.
    ///
    /// A leading panel sits to the right of the workspaces sidebar, so its
    /// divider moves right by that sidebar's width. A trailing panel is pinned
    /// to the window edge and ignores the leading inset.
    ///
    /// - Parameters:
    ///   - totalWidth: The width of the area the panels share with the terminal.
    ///   - sidebarWidth: The panel's current width, including a collapsed `0`.
    ///   - leadingInset: The width of the workspaces sidebar when it is visible;
    ///     `0` when it is hidden or does not occupy window space.
    /// - Returns: A divider position clamped into `0...totalWidth`, or `0`
    ///   while the content area has no positive width yet.
    public func dividerX(totalWidth: CGFloat, sidebarWidth: CGFloat, leadingInset: CGFloat) -> CGFloat {
        guard totalWidth > 0 else { return 0 }
        let divider = isLeading ? leadingInset + sidebarWidth : totalWidth - sidebarWidth
        return min(max(divider, 0), totalWidth)
    }

    /// The width a divider drag produces.
    ///
    /// Dragging toward the panel grows it: leftward for a trailing panel,
    /// rightward for a leading one. The result is unclamped; the caller applies
    /// the window's width limits.
    ///
    /// - Parameters:
    ///   - startWidth: The panel width captured when the drag began.
    ///   - translation: The horizontal drag translation in points.
    /// - Returns: The requested width after the drag.
    public func resizedWidth(startWidth: CGFloat, translation: CGFloat) -> CGFloat {
        isLeading ? startWidth + translation : startWidth - translation
    }

    /// Whether the workspaces sidebar renders and takes window space.
    ///
    /// A leading tool sidebar replaces that sidebar's slot, so the workspaces
    /// sidebar never shows there. The requested value still carries the
    /// person's intent: switch back to the trailing edge and the workspaces
    /// sidebar returns with it.
    ///
    /// - Parameter requested: `sidebarState.isVisible`, the person's intent.
    /// - Returns: `false` for a leading panel, otherwise `requested`.
    public func effectiveWorkspacesSidebarVisible(requested: Bool) -> Bool {
        isLeading ? false : requested
    }

    /// The sidebar a plain sidebar-toggle action (button, menu, shortcut)
    /// drives at this placement.
    public var sidebarToggleTarget: SidebarToggleTarget {
        isLeading ? .toolSidebar : .workspacesSidebar
    }

    /// The window's regions in left-to-right order.
    ///
    /// A leading tool sidebar takes over the workspaces sidebar's slot: the two
    /// never share the leading edge. A trailing tool sidebar sits after the
    /// terminal, with the workspaces sidebar still outermost.
    ///
    /// - Parameters:
    ///   - position: The stored position setting.
    ///   - showsWorkspacesSidebar: Whether the workspaces sidebar is visible.
    ///   - showsToolSidebar: Whether the tool sidebar is visible.
    /// - Returns: The visible regions from leading to trailing.
    public static func panelOrder(
        position: RightSidebarPosition,
        showsWorkspacesSidebar: Bool,
        showsToolSidebar: Bool
    ) -> [MainWindowPanel] {
        let showsWorkspaces = showsWorkspacesSidebar
            && !(position == .left && showsToolSidebar)
        var panels: [MainWindowPanel] = []
        if showsWorkspaces {
            panels.append(.workspacesSidebar)
        }
        if position == .left {
            if showsToolSidebar {
                panels.append(.toolSidebar)
            }
            panels.append(.terminal)
        } else {
            panels.append(.terminal)
            if showsToolSidebar {
                panels.append(.toolSidebar)
            }
        }
        return panels
    }
}

/// What a plain sidebar-toggle action controls at the tool sidebar's placement.
public enum SidebarToggleTarget: Sendable, Equatable {
    /// The workspaces sidebar, as in the shipped trailing placement.
    case workspacesSidebar
    /// The tool sidebar, which replaces the workspaces sidebar on the leading edge.
    case toolSidebar
}

/// A window region ordered by ``RightSidebarPlacement/panelOrder(position:showsWorkspacesSidebar:showsToolSidebar:)``.
public enum MainWindowPanel: Sendable, Equatable, Hashable {
    /// The workspaces (left) sidebar.
    case workspacesSidebar
    /// The tool sidebar (Files, Find, Vault, Dock, Cloud), whatever edge it sits on.
    case toolSidebar
    /// The terminal / pane content.
    case terminal
}
