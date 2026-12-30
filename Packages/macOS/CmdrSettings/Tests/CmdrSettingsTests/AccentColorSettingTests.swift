import CmdrFoundation
import Foundation
import Testing
@testable import CmdrSettings

struct AccentColorSettingTests {
    @Test func catalogKeyStoresTheModeTheResolverReads() throws {
        let suite = "AccentColorSettingTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = AppCatalogSection().accentColor

        #expect(key.id == "app.accentColor")
        #expect(key.userDefaultsKey == CmdrAccentColorMode.userDefaultsKey)
        #expect(key.defaultValue == .cmdr)

        let client = UserDefaultsSettingsClient(defaults: defaults)
        for mode in CmdrAccentColorMode.allCases {
            client.set(mode, for: key)
            #expect(CmdrAccentColorMode.stored(in: defaults) == mode)
            #expect(client.value(for: key) == mode)
        }
    }
}
