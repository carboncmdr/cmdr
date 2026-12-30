public import Foundation

/// Metadata describing one in-process Cmdr plugin.
public struct CmuxPluginManifest: Codable, Equatable, Sendable {
    /// Stable reverse-DNS identifier.
    public let id: String
    /// Human-readable plugin name.
    public let displayName: String
    /// Plugin version string.
    public let version: String
    /// Capability identifiers the plugin registers (for diagnostics).
    public let capabilities: [String]

    /// Creates a plugin manifest.
    public init(
        id: String,
        displayName: String,
        version: String,
        capabilities: [String] = []
    ) {
        self.id = id
        self.displayName = displayName
        self.version = version
        self.capabilities = capabilities
    }
}

/// Lifecycle contract for an in-process Cmdr plugin.
///
/// The host owns registration and activation; core call sites only consult
/// the hook registries on ``CmuxPluginHost``, never concrete plugins.
public protocol CmuxPlugin: AnyObject, Sendable {
    /// Manifest declared by the plugin.
    var manifest: CmuxPluginManifest { get }

    /// Called once when the plugin is registered/activated by the host.
    func activate()

    /// Called when the plugin is unregistered or the host shuts down.
    func deactivate()
}

public extension CmuxPlugin {
    func activate() {}
    func deactivate() {}
}

/// In-process registry and lifecycle host for Cmdr plugins and their hooks.
public final class CmuxPluginHost: @unchecked Sendable {
    /// Process-wide plugin host.
    public static let shared = CmuxPluginHost()

    private struct Entry {
        let plugin: any CmuxPlugin
        let terminalCommandProvider: (any CmuxTerminalCommandProvider)?
    }

    private let lock = NSLock()
    private var order: [String] = []
    private var entries: [String: Entry] = [:]

    /// Creates an isolated host (tests or embedded instances).
    public init() {}

    /// Registers a plugin and activates it.
    ///
    /// Registering the same manifest id twice is ignored.
    /// - Returns: `true` when the plugin was newly registered.
    @discardableResult
    public func register(_ plugin: any CmuxPlugin) -> Bool {
        let id = plugin.manifest.id
        lock.lock()
        if entries[id] != nil {
            lock.unlock()
            return false
        }
        entries[id] = Entry(
            plugin: plugin,
            terminalCommandProvider: plugin as? any CmuxTerminalCommandProvider
        )
        order.append(id)
        lock.unlock()
        plugin.activate()
        return true
    }

    /// Deactivates and removes the plugin with the given manifest id.
    public func unregister(id: String) {
        lock.lock()
        let entry = entries.removeValue(forKey: id)
        if entry != nil {
            order.removeAll { $0 == id }
        }
        lock.unlock()
        entry?.plugin.deactivate()
    }

    /// Registered plugin ids in registration order.
    public var registeredPluginIDs: [String] {
        lock.lock()
        defer { lock.unlock() }
        return order
    }

    /// Runs the terminal spawn hooks in registration order.
    ///
    /// - Returns: The wrapped command if any provider changed it, otherwise `nil`.
    public func wrapTerminalCommand(
        cwd: String?,
        command: String,
        context: CmuxTerminalSpawnContext
    ) -> String? {
        lock.lock()
        let providers = order.compactMap { entries[$0]?.terminalCommandProvider }
        lock.unlock()
        guard !providers.isEmpty else { return nil }
        var current = command
        for provider in providers {
            if let wrapped = provider.wrapTerminalCommand(
                cwd: cwd,
                command: current,
                context: context
            ) {
                current = wrapped
            }
        }
        return current == command ? nil : current
    }
}
