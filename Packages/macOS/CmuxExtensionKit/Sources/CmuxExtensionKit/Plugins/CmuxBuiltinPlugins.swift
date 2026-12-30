import CmuxFoundation

/// Loading entry point for in-process Cmdr plugins.
///
/// Core startup calls ``register(into:)`` once. Plugin implementations do
/// **not** live in this repository: first-party plugins are developed in the
/// separate `carboncmdr/cmdr-plugins` repository and installed/loaded into
/// ``CmuxPluginHost`` from there. Core keeps only the host, the manifest
/// contract and the hook seams (see `CmuxPluginHost`).
public enum CmuxBuiltinPlugins {
    /// Registers the bundled plugins into the given host.
    ///
    /// No plugin is bundled in-tree today; the seam stays so the host has one
    /// stable startup entry point. Duplicate registrations are ignored by
    /// ``CmuxPluginHost``.
    public static func register(into host: CmuxPluginHost = .shared) {
        _ = host
    }
}
