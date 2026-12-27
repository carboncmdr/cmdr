public import CoreGraphics

/// Where a right-sidebar tool panel comes from.
///
/// The kernel's own tabs are ``builtIn``; panels shipped inside the app bundle
/// as extensions are ``firstParty``; anything installed by a person is
/// ``external``. The registry only records the origin — policy about what each
/// origin may do is decided where a panel is hosted.
public enum ToolSidebarPanelOrigin: String, Sendable, Equatable {
    case builtIn
    case firstParty
    case external
}

/// One tab of the right tool sidebar, described as data instead of a kernel
/// enum case so the same tab can come from the kernel or from an extension.
public struct ToolSidebarPanelDescriptor: Sendable, Equatable, Identifiable {
    /// Stable identity: the tab's persisted raw value and the key the rest of
    /// the app looks it up by.
    public let id: String
    /// Localization key for the tab title.
    public let titleKey: String
    /// Title used when ``titleKey`` has no translation.
    public let defaultTitle: String
    /// SF Symbol name for the tab icon.
    public let symbolName: String
    /// The narrowest width this panel draws at, in points.
    public let minimumWidth: CGFloat
    /// The widest width this panel asks for, in points.
    public let maximumWidth: CGFloat
    /// Whether the panel can also open as a pane beside the terminal.
    public let canOpenAsPane: Bool
    /// Where the panel comes from.
    public let origin: ToolSidebarPanelOrigin

    public init(
        id: String,
        titleKey: String,
        defaultTitle: String,
        symbolName: String,
        minimumWidth: CGFloat,
        maximumWidth: CGFloat,
        canOpenAsPane: Bool,
        origin: ToolSidebarPanelOrigin
    ) {
        self.id = id
        self.titleKey = titleKey
        self.defaultTitle = defaultTitle
        self.symbolName = symbolName
        self.minimumWidth = minimumWidth
        self.maximumWidth = maximumWidth
        self.canOpenAsPane = canOpenAsPane
        self.origin = origin
    }
}

/// The set of tool panels the right sidebar offers, in declaration order.
///
/// Tabs keep the order they were registered in, the first descriptor for an id
/// wins, and empty ids are dropped. Registration is open at runtime so panels
/// can arrive from extensions; a descriptor registered later appends after the
/// existing ones.
public struct ToolSidebarPanelRegistry: Sendable, Equatable {
    private var orderedDescriptors: [ToolSidebarPanelDescriptor]
    private var positionsById: [String: Int]
    private var rejectedIdentifiers: [String]

    /// Builds a registry from `descriptors`, keeping order and the first
    /// descriptor per id. Empty and duplicate ids are dropped and reported by
    /// ``duplicateIDs``.
    public init(descriptors: [ToolSidebarPanelDescriptor]) {
        var orderedDescriptors: [ToolSidebarPanelDescriptor] = []
        var positionsById: [String: Int] = [:]
        var rejectedIdentifiers: [String] = []
        for descriptor in descriptors {
            guard !descriptor.id.isEmpty else {
                rejectedIdentifiers.append(descriptor.id)
                continue
            }
            guard positionsById[descriptor.id] == nil else {
                rejectedIdentifiers.append(descriptor.id)
                continue
            }
            positionsById[descriptor.id] = orderedDescriptors.count
            orderedDescriptors.append(descriptor)
        }
        self.orderedDescriptors = orderedDescriptors
        self.positionsById = positionsById
        self.rejectedIdentifiers = rejectedIdentifiers
    }

    /// The live panels in declaration order.
    public var descriptors: [ToolSidebarPanelDescriptor] {
        orderedDescriptors
    }

    /// The ids of the panels that can open as a pane, in declaration order.
    public var paneCapableIDs: [String] {
        orderedDescriptors.filter(\.canOpenAsPane).map(\.id)
    }

    /// The ids that were dropped because they were empty or already taken.
    public var duplicateIDs: [String] {
        rejectedIdentifiers
    }

    /// The panel with `id`, or `nil` when no such panel is registered.
    public func descriptor(id: String) -> ToolSidebarPanelDescriptor? {
        guard let position = positionsById[id] else { return nil }
        return orderedDescriptors[position]
    }

    /// Whether the panel with `id` can open as a pane. Unknown ids cannot.
    public func canOpenAsPane(id: String) -> Bool {
        descriptor(id: id)?.canOpenAsPane ?? false
    }

    /// Appends `descriptor`, or refuses it when its id is empty or taken.
    ///
    /// - Returns: `true` when the descriptor was appended, `false` when it was
    ///   dropped (the dropped id joins ``duplicateIDs``).
    @discardableResult
    public mutating func register(_ descriptor: ToolSidebarPanelDescriptor) -> Bool {
        guard !descriptor.id.isEmpty, positionsById[descriptor.id] == nil else {
            rejectedIdentifiers.append(descriptor.id)
            return false
        }
        positionsById[descriptor.id] = orderedDescriptors.count
        orderedDescriptors.append(descriptor)
        return true
    }

    /// Removes the panel with `id` and closes the gap in the order.
    ///
    /// - Returns: `true` when a panel was removed, `false` when `id` was not
    ///   registered.
    @discardableResult
    public mutating func unregister(id: String) -> Bool {
        guard let position = positionsById.removeValue(forKey: id) else { return false }
        orderedDescriptors.remove(at: position)
        for offset in orderedDescriptors.indices[position...] {
            positionsById[orderedDescriptors[offset].id] = offset
        }
        return true
    }
}
