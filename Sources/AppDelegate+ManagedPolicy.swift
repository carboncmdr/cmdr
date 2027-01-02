import AppKit
import CmdrSettings
import Foundation

/// Runtime enforcement for MDM managed policies: installs the transition
/// observer and re-applies socket-control restrictions when a managed policy
/// activates or lifts mid-session.
extension AppDelegate {
    /// Installs the managed-policy transition observer once at startup.
    func installManagedPolicyEnforcement() {
        guard managedPolicyEnforcementObserver == nil else { return }
        managedPolicyEnforcementObserver = ManagedPolicyEnforcementObserver(
            socketControlPolicy: {
                CmdrSettingsFileStore.socketControlPolicyResolution()
            },
            enforceBrowserPolicy: {},
            enforceBrowserURLAllowlistPolicy: {},
            enforceRemoteControlPolicy: {},
            enforceIncomingAccessPolicy: {},
            enforceCloudPolicy: {},
            enforceRemoteConnectionsPolicy: {},
            enforceComputerUsePolicy: {},
            enforceSocketControlPolicy: { [weak self] in
                self?.reconcileSocketListenerConfiguration(source: "managed_policy")
            }
        )
    }

    /// `DisableAutoUpdate`: a manual "Check for Updates…" explains the managed
    /// state instead of silently doing nothing. Returns true when the check
    /// may proceed.
    func managedAutoUpdateAllowsCheck() -> Bool {
        guard ManagedDevicePolicy().isEnforced(.disableAutoUpdate) else { return true }
        let alert = NSAlert()
        alert.messageText = String(
            localized: "managedPolicy.autoUpdate.disabled",
            defaultValue: "Software updates are managed by your organization."
        )
        alert.informativeText = String(
            localized: "managedPolicy.autoUpdate.disabledDetail",
            defaultValue: "cmdr does not check for or install updates on this Mac. Your organization deploys new versions."
        )
        alert.alertStyle = .informational
        alert.runModal()
        return false
    }
}
