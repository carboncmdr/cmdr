import Testing
@testable import CmdrFoundation

@Suite struct SentryBuildIdentityPolicyTests {
    private static let base = "com.cmdrterm.app"

    @Test(arguments: [
        "com.cmdrterm.app",
        "com.cmdrterm.app.nightly",
        "com.cmdrterm.app.nightly.rc1",
        "com.cmdrterm.app.rc",
        "com.cmdrterm.app.rc.candidate1",
        "com.cmdrterm.app.staging",
        "com.cmdrterm.app.debug",
        "com.cmdrterm.app.debug.snmsc",
        " com.cmdrterm.app "
    ])
    func allowsCmdrBuildIdentities(_ bundleIdentifier: String) {
        #expect(SentryBuildIdentityPolicy(
            bundleIdentifier: bundleIdentifier,
            trustedBaseBundleIdentifier: Self.base
        ).allowsTelemetry)
    }

    @Test(arguments: [
        "mosaic.com.emergent.app",
        "com.emergent.mosaic",
        "com.cmdrterm.application",
        "com.cmdrterm",
        "org.example.cmdr",
        "",
        " "
    ])
    func deniesForeignBuildIdentities(_ bundleIdentifier: String) {
        #expect(!SentryBuildIdentityPolicy(
            bundleIdentifier: bundleIdentifier,
            trustedBaseBundleIdentifier: Self.base
        ).allowsTelemetry)
    }

    @Test func deniesMissingBuildIdentity() {
        #expect(!SentryBuildIdentityPolicy(
            bundleIdentifier: nil,
            trustedBaseBundleIdentifier: Self.base
        ).allowsTelemetry)
    }
}
