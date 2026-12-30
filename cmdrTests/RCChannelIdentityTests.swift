import CmdrFoundation
import CmdrSettings
import CmdrUpdater
import Foundation
import XCTest

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

/// The `rc` release channel (`com.cmdrterm.app.rc`, "cmdr RC.app") is a fourth
/// lane next to stable, nightly, and staging. These tests pin the identity
/// surfaces that key off the channel: build flavor, socket path, icon
/// persistence, and the update feed.
final class RCChannelIdentityTests: XCTestCase {
    @MainActor
    func testBundleIconPersistenceSkipsRCBundles() {
        XCTAssertFalse(
            AppBundleIconPersistencePolicy.shouldPersist(
                bundleIdentifier: "com.cmdrterm.app.rc",
                appBundleLastPathComponent: "cmdr RC.app",
                persistenceDisabled: false
            )
        )
        XCTAssertFalse(
            AppBundleIconPersistencePolicy.shouldPersist(
                bundleIdentifier: "com.cmdrterm.app.rc.candidate1",
                appBundleLastPathComponent: "cmdr RC candidate1.app",
                persistenceDisabled: false
            )
        )
    }

    func testRCReleaseUsesDedicatedDefaultAndIgnoresAmbientSocketOverride() {
        let path = SocketControlSettings.socketPath(
            environment: [
                "CMDR_SOCKET_PATH": "/tmp/cmdr-debug-issue-153-tmux-compat.sock",
            ],
            bundleIdentifier: "com.cmdrterm.app.rc",
            isDebugBuild: false,
            probeStableDefaultPathEntry: { _ in .missing }
        )

        XCTAssertEqual(path, "/tmp/cmdr-rc.sock")
    }

    func testDefaultSocketPathForRCBundles() {
        XCTAssertEqual(
            SocketControlSettings.defaultSocketPath(
                bundleIdentifier: "com.cmdrterm.app.rc",
                isDebugBuild: false,
                probeStableDefaultPathEntry: { _ in .missing }
            ),
            "/tmp/cmdr-rc.sock"
        )
        XCTAssertEqual(
            SocketControlSettings.defaultSocketPath(
                bundleIdentifier: "com.cmdrterm.app.rc.tag",
                isDebugBuild: false,
                probeStableDefaultPathEntry: { _ in .missing }
            ),
            "/tmp/cmdr-rc-tag.sock"
        )
    }

    func testDetectsRCFromBundleIdentifier() {
        XCTAssertEqual(
            BuildFlavor.detect(bundleName: "cmdr", bundleIdentifier: "com.cmdrterm.app.rc"),
            .rc
        )
        XCTAssertEqual(
            BuildFlavor.detect(bundleName: "cmdr", bundleIdentifier: "com.cmdrterm.app.rc.candidate1"),
            .rc
        )
    }

    func testDetectsRCFromBundleName() {
        XCTAssertEqual(
            BuildFlavor.detect(bundleName: "cmdr RC", bundleIdentifier: "com.cmdrterm.app"),
            .rc
        )
    }

    func testResolvedFeedDetectsRCFromInfoFeedURL() {
        let resolved = UpdateFeedResolver(hostArchitecture: .arm64).resolve(
            infoFeedURL: "https://files.cmdr.com/rc/appcast.xml"
        )
        XCTAssertEqual(resolved.url, "https://files.cmdr.com/rc/appcast-arm64.xml")
        XCTAssertEqual(resolved.channel, .rc)
        XCTAssertFalse(resolved.isNightly)
        XCTAssertFalse(resolved.usedFallback)
    }
}

extension GhosttyConfigPathResolverTests {
    func testCmdrConfigURLsUseFixedLocationRegardlessOfChannel() throws {
        try withTemporaryHomeDirectory { homeDirectory in
            let fileManager = FileManager.default
            let configURL = try writeConfig(
                homeDirectory: homeDirectory,
                filename: "config.ghostty",
                contents: "font-size = 13\n"
            )

            XCTAssertEqual(
                CmdrGhosttyConfigPathResolver().loadConfigURLs(
                    environment: ["CFFIXED_USER_HOME": homeDirectory.path],
                    fileManager: fileManager
                ),
                [configURL]
            )
        }
    }

    func testCmdrConfigURLsIgnoreRCConfigLeftInLegacyAppSupport() throws {
        try withTemporaryHomeDirectory { homeDirectory in
            let fileManager = FileManager.default
            let appSupportDirectory = homeDirectory
                .appendingPathComponent("Library", isDirectory: true)
                .appendingPathComponent("Application Support", isDirectory: true)
            _ = try writeAppSupportConfig(
                appSupportDirectory: appSupportDirectory,
                bundleIdentifier: "com.cmdrterm.app.rc",
                filename: "config.ghostty",
                contents: "font-size = 15\n"
            )

            // The legacy App Support location is only a migration source; it is
            // never read directly, whatever the channel of the running build.
            XCTAssertTrue(
                CmdrGhosttyConfigPathResolver().loadConfigURLs(
                    environment: ["CFFIXED_USER_HOME": homeDirectory.path],
                    fileManager: fileManager
                ).isEmpty
            )
        }
    }
}
