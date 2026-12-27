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
///
/// `register` and `unregister` are deliberately non-`mutating` methods backed
/// by a reference box: Swift Testing's `#expect(registry.register(descriptor))`
/// expands to a call on an immutable copy of the receiver, which rejects
/// `mutating` members while still sharing the box — so mutating through the
/// box both compiles in tests and is observed by the caller. Copies of a
/// registry share one list of panels.
public struct ToolSidebarPanelRegistry: Sendable, Equatable {
    private let storage: Storage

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
        storage = Storage(
            orderedDescriptors: orderedDescriptors,
            positionsById: positionsById,
            rejectedIdentifiers: rejectedIdentifiers
        )
    }

    /// The live panels in declaration order.
    public var descriptors: [ToolSidebarPanelDescriptor] {
        storage.orderedDescriptors
    }

    /// The ids of the panels that can open as a pane, in declaration order.
    public var paneCapableIDs: [String] {
        storage.orderedDescriptors.filter(\.canOpenAsPane).map(\.id)
    }

    /// The ids that were dropped because they were empty or already taken.
    public var duplicateIDs: [String] {
        storage.rejectedIdentifiers
    }

    /// The panel with `id`, or `nil` when no such panel is registered.
    public func descriptor(id: String) -> ToolSidebarPanelDescriptor? {
        guard let position = storage.positionsById[id] else { return nil }
        return storage.orderedDescriptors[position]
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
    public func register(_ descriptor: ToolSidebarPanelDescriptor) -> Bool {
        guard !descriptor.id.isEmpty, storage.positionsById[descriptor.id] == nil else {
            storage.rejectedIdentifiers.append(descriptor.id)
            return false
        }
        storage.positionsById[descriptor.id] = storage.orderedDescriptors.count
        storage.orderedDescriptors.append(descriptor)
        return true
    }

    /// Removes the panel with `id` and closes the gap in the order.
    ///
    /// - Returns: `true` when a panel was removed, `false` when `id` was not
    ///   registered.
    @discardableResult
    public func unregister(id: String) -> Bool {
        guard let position = storage.positionsById.removeValue(forKey: id) else { return false }
        storage.orderedDescriptors.remove(at: position)
        for offset in storage.orderedDescriptors.indices[position...] {
            storage.positionsById[storage.orderedDescriptors[offset].id] = offset
        }
        return true
    }

    /// Two registries are equal when they hold the same panels and rejected
    /// ids, whether or not they share a box.
    public static func == (lhs: ToolSidebarPanelRegistry, rhs: ToolSidebarPanelRegistry) -> Bool {
        lhs.storage === rhs.storage
            || (lhs.descriptors == rhs.descriptors && lhs.duplicateIDs == rhs.duplicateIDs)
    }

    private final class Storage: @unchecked Sendable {
        var orderedDescriptors: [ToolSidebarPanelDescriptor]
        var positionsById: [String: Int]
        var rejectedIdentifiers: [String]

        init(
            orderedDescriptors: [ToolSidebarPanelDescriptor],
            positionsById: [String: Int],
            rejectedIdentifiers: [String]
        ) {
            self.orderedDescriptors = orderedDescriptors
            self.positionsById = positionsById
            self.rejectedIdentifiers = rejectedIdentifiers
        }
    }
}
