import AppKit
import CmdrSettings
import CmdrSidebar

/// Mode shown in the right sidebar (the panel toggled by ⌘⌥B).
enum RightSidebarMode: String, CaseIterable, Codable, Sendable {
    case files
    case find
    case sessions
    case feed
    case dock
    case machines
    case customSidebar = "custom-sidebar"

    var label: String {
        if let descriptor = panelDescriptor {
            // `String(localized:)` 只接受字面量 key，运行期 key 走
            // NSLocalizedString；两者查同一张 Localizable 表、缺翻译时回退
            // 同一个默认标题。
            return NSLocalizedString(
                descriptor.titleKey,
                value: descriptor.defaultTitle,
                comment: ""
            )
        }
        return String(localized: "rightSidebar.mode.customSidebar", defaultValue: "Custom")
    }

    var symbolName: String {
        panelDescriptor?.symbolName ?? "wand.and.stars"
    }

    var shortcutAction: KeyboardShortcutSettings.Action? {
        switch self {
        case .files: return .switchRightSidebarToFiles
        case .find: return .switchRightSidebarToFind
        case .sessions: return .switchRightSidebarToSessions
        case .feed: return .switchRightSidebarToFeed
        case .dock: return .switchRightSidebarToDock
        case .machines: return .switchRightSidebarToMachines
        case .customSidebar: return nil
        }
    }
}

extension RightSidebarMode {
    /// The built-in tool panels as a descriptor registry. S1 only moves the
    /// hard-coded tab metadata into this table; panels registered at runtime
    /// (extensions, later milestones) go through `ToolSidebarPanelRegistry`.
    static let builtInPanelRegistry = ToolSidebarPanelRegistry(descriptors: [
        ToolSidebarPanelDescriptor(
            id: RightSidebarMode.files.rawValue,
            titleKey: "rightSidebar.mode.files",
            defaultTitle: "Files",
            symbolName: "folder",
            minimumWidth: CGFloat(RightSidebarWidthSettings.minimumWidth),
            maximumWidth: CGFloat(RightSidebarWidthSettings.builtInMaximumWidth),
            canOpenAsPane: true,
            origin: .builtIn
        ),
        ToolSidebarPanelDescriptor(
            id: RightSidebarMode.find.rawValue,
            titleKey: "rightSidebar.mode.find",
            defaultTitle: "Find",
            symbolName: "magnifyingglass",
            minimumWidth: CGFloat(RightSidebarWidthSettings.minimumWidth),
            maximumWidth: CGFloat(RightSidebarWidthSettings.builtInMaximumWidth),
            canOpenAsPane: true,
            origin: .builtIn
        ),
        ToolSidebarPanelDescriptor(
            id: RightSidebarMode.sessions.rawValue,
            titleKey: "rightSidebar.mode.sessions",
            defaultTitle: "Vault",
            symbolName: "books.vertical",
            minimumWidth: CGFloat(RightSidebarWidthSettings.minimumWidth),
            maximumWidth: CGFloat(RightSidebarWidthSettings.builtInMaximumWidth),
            canOpenAsPane: true,
            origin: .builtIn
        ),
        ToolSidebarPanelDescriptor(
            id: RightSidebarMode.feed.rawValue,
            titleKey: "rightSidebar.mode.feed",
            defaultTitle: "Feed",
            symbolName: "dot.radiowaves.left.and.right",
            minimumWidth: CGFloat(RightSidebarWidthSettings.minimumWidth),
            maximumWidth: CGFloat(RightSidebarWidthSettings.builtInMaximumWidth),
            canOpenAsPane: false,
            origin: .builtIn
        ),
        ToolSidebarPanelDescriptor(
            id: RightSidebarMode.dock.rawValue,
            titleKey: "rightSidebar.mode.dock",
            defaultTitle: "Dock",
            symbolName: "dock.rectangle",
            minimumWidth: CGFloat(RightSidebarWidthSettings.minimumWidth),
            maximumWidth: CGFloat(RightSidebarWidthSettings.builtInMaximumWidth),
            canOpenAsPane: false,
            origin: .builtIn
        ),
        ToolSidebarPanelDescriptor(
            id: RightSidebarMode.machines.rawValue,
            titleKey: "rightSidebar.mode.machines",
            defaultTitle: "Cloud",
            symbolName: "cloud",
            minimumWidth: CGFloat(RightSidebarWidthSettings.minimumWidth),
            maximumWidth: CGFloat(RightSidebarWidthSettings.builtInMaximumWidth),
            canOpenAsPane: true,
            origin: .builtIn
        ),
    ])

    /// The descriptor backing this mode, or `nil` for the custom sidebar
    /// (which is not one of the built-in tool panels).
    var panelDescriptor: ToolSidebarPanelDescriptor? {
        Self.builtInPanelRegistry.descriptor(id: rawValue)
    }

    /// Modes that can open as a pane, derived from the registry so the mode
    /// bar, command palette, and drag and drop agree on one source.
    static var paneModes: [RightSidebarMode] {
        builtInPanelRegistry.paneCapableIDs.compactMap(RightSidebarMode.init(rawValue:))
    }

    var canOpenAsPane: Bool {
        Self.builtInPanelRegistry.canOpenAsPane(id: rawValue)
    }
}
