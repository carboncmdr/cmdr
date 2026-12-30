import CmuxFoundation
import CmuxTmuxPlugin

/// First-party in-process plugins bundled with Cmdr.
///
/// Core startup calls ``register(into:)`` once; concrete plugin details stay
/// in their own packages.
public enum CmuxBuiltinPlugins {
    /// Registers the bundled plugins into the given host.
    ///
    /// Duplicate registrations are ignored by ``CmuxPluginHost``.
    public static func register(into host: CmuxPluginHost = .shared) {
        host.register(TmuxTerminalPlugin())
    }
}
