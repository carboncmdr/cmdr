import Foundation

/// Settings under the dotted-id prefix `account.*` — account-related
/// preferences that persist locally regardless of whether the user is
/// signed in to the cmdr backend.
///
/// The sign-in flow, token storage, and `CMDRAuthUser` model itself
/// live in the host app's auth package and reach the package's
/// ``AccountSection`` via an injected delegate (see ``AccountFlow``
/// in CmdrSettingsUI), not through this catalog.
public struct AccountCatalogSection: SettingCatalogSection {
    public let piiDisplayMode = DefaultsKey<PIIDisplayMode>(
        id: "account.piiDisplayMode",
        defaultValue: .visible,
        userDefaultsKey: "cmdr.settings.piiDisplayMode"
    )

    public let selectedTeamID = DefaultsKey<String>(
        id: "account.selectedTeamID",
        defaultValue: "",
        userDefaultsKey: "cmdr.auth.selectedTeamID"
    )

    public let welcomeShown = DefaultsKey<Bool>(
        id: "account.welcomeShown",
        defaultValue: false,
        userDefaultsKey: "cmdrWelcomeShown"
    )

    public init() {}
}
