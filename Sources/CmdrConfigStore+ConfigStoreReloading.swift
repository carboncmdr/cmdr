import CmdrTerminalCore

/// Lets `CmdrConfigStoreReloadCoordinator` drive per-window config reloads through a
/// protocol seam. `CmdrConfigStore`'s existing `loadAll()` already satisfies the
/// requirement, so this conformance is empty.
extension CmdrConfigStore: CmdrConfigStoreReloading {}
