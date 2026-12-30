import CmdrCloud
import CmdrFoundation
import Foundation
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

/// Swift Testing coverage for the `rc` release channel, kept next to the suites
/// it extends so the RC cases run under the same traits as their nightly twins.
extension AuthEnvironmentTests {
    @Test("rc bundle uses the cmdr-rc callback scheme")
    func rcBundleUsesRCCallbackScheme() {
        #expect(
            AuthEnvironment.callbackScheme(
                environment: [:],
                bundleIdentifier: "com.cmdrterm.app.rc",
                isDebugBuild: false
            ) == "cmdr-rc"
        )
    }
}

extension CMDRCLIErrorOutputRegressionTests {
    @Test func testThemesSetRCOverridePathIsReadableByRCAppConfigResolution() throws {
        try assertThemesSetOverridePathIsReadableByChannelApp(channel: "rc")
    }

    /// `channel` is the socket/bundle infix shared by the release lanes: `cmdr-<channel>-<slug>.sock`
    /// maps to `com.cmdrterm.app.<channel>.<slug>`. The nightly twin in
    /// `CMDRCLIErrorOutputRegressionTests.swift` calls this with `"nightly"`.
    func assertThemesSetOverridePathIsReadableByChannelApp(channel: String) throws {
        let cliPath = try bundledCLIPath()
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory
            .appendingPathComponent("cmdr-themes-\(channel)-path-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: root) }

        let themesURL = root.appendingPathComponent(".config/cmdr/themes", isDirectory: true)
        try fileManager.createDirectory(at: themesURL, withIntermediateDirectories: true)
        try writeTheme(named: "Theme A", background: "#101010", to: themesURL)

        // The reload target comes from the socket file name before CMDR_BUNDLE_ID is even
        // consulted: `cmdr-nightly-<slug>.sock` becomes `com.cmdrterm.app.nightly.<slug>`.
        // So scoping the identifier means scoping the socket name it is read from, and both
        // take the same hex-only suffix — a raw UUID's dashes would turn into dots in the
        // identifier. Scoping matters because the reload goes out machine-wide: on the
        // plain nightly socket name this test told a real nightly build to re-read its
        // config, and two runs at once shared one identifier.
        let uniqueSuffix = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        let socketPath = "/tmp/cmdr-\(channel)-\(uniqueSuffix).sock"
        let bundleIdentifier = "com.cmdrterm.app.\(channel).\(uniqueSuffix)"
        var environment = ProcessInfo.processInfo.environment
        for key in Array(environment.keys) where key.hasPrefix("CMDR_") {
            environment.removeValue(forKey: key)
        }
        environment["CFFIXED_USER_HOME"] = root.path
        environment["HOME"] = root.path
        environment["CMDR_SOCKET_PATH"] = socketPath
        environment["CMDR_BUNDLE_ID"] = bundleIdentifier
        environment["CMDR_CLI_SENTRY_DISABLED"] = "1"

        let result = runProcess(
            executablePath: cliPath,
            arguments: ["--json", "themes", "set", "Theme A"],
            environment: environment
        )

        XCTAssertFalse(result.timedOut, result.diagnostics)
        XCTAssertEqual(result.status, 0, result.diagnostics)

        // Parsed from stdout alone. This is the check that used to break when a stray
        // diagnostic line from the runtime shared the pipe with the payload.
        let payload = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(result.stdout.utf8)) as? [String: Any],
            result.diagnostics
        )
        let configPath = try XCTUnwrap(payload["config_path"] as? String, result.diagnostics)
        XCTAssertEqual(payload["reload_target_bundle_id"] as? String, bundleIdentifier)

        let expectedConfigURL = root
            .appendingPathComponent(".config", isDirectory: true)
            .appendingPathComponent("cmdr", isDirectory: true)
            .appendingPathComponent("config.ghostty", isDirectory: false)
        XCTAssertEqual(configPath, expectedConfigURL.path)

        // The app resolves the same fixed location from the same fixed home, so
        // the override the CLI just wrote is exactly what the app will read.
        let appReadablePaths = CmdrGhosttyConfigPathResolver().loadConfigURLs(
            environment: ["CFFIXED_USER_HOME": root.path]
        ).map(\.path)
        XCTAssertEqual(appReadablePaths, [expectedConfigURL.path])
    }
}
