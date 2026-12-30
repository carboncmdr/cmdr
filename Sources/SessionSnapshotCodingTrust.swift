import Foundation

extension CodingUserInfoKey {
    /// Allows app-owned persisted snapshots to decode reserved built-in Vault capabilities.
    static let cmdrTrustedPersistedSessionSnapshot = CodingUserInfoKey(
        rawValue: "com.cmdrterm.session-snapshot.trusted"
    )!
}

extension Decoder {
    var isTrustedCmdrPersistedSessionSnapshot: Bool {
        userInfo[.cmdrTrustedPersistedSessionSnapshot] as? Bool == true
    }
}
