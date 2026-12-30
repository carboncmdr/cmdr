import CoreText
import Foundation
import Testing
@testable import CmdrTerminalCore

/// In-memory config files keyed by absolute path.
private struct InMemoryConfigFiles: GhosttyConfigFileReading {
    var contentsByPath: [String: String]

    func fileSize(atPath path: String) -> Int? {
        contentsByPath[path].map { $0.lengthOfBytes(using: .utf8) }
    }

    func contents(atPath path: String) -> String? {
        contentsByPath[path]
    }
}

private struct NoFonts: GhosttyFontProbing {
    func discoveredFont(named _: String, size _: CGFloat, weightTrait _: CGFloat?) -> CTFont? { nil }
    func configuredFont(named _: String, size _: CGFloat) -> CTFont? { nil }
}

@Suite struct GhosttyConfigLiveReloadSnapshotTests {
    private func snapshot(
        _ files: [String: String],
        topLevelPaths: [String] = ["/home/.config/cmdr/config", "/home/.config/cmdr/config.ghostty"]
    ) -> GhosttyConfigLiveReloadSnapshot {
        GhosttyConfigDiscovery(
            fileReader: InMemoryConfigFiles(contentsByPath: files),
            fontProbe: NoFonts()
        ).liveReloadSnapshot(
            topLevelPaths: topLevelPaths,
            configHomeDirectory: "/home/.config",
            resolvesSymlinks: false
        )
    }

    @Test func watchesMissingTopLevelCandidatesSoCreatingOneIsNoticed() {
        let result = snapshot(["/home/.config/cmdr/config": "font-size = 13\n"])

        #expect(result.watchedPaths == [
            "/home/.config/cmdr/config",
            "/home/.config/cmdr/config.ghostty",
        ])
        #expect(result.contentsByPath == ["/home/.config/cmdr/config": "font-size = 13\n"])
    }

    @Test func followsRelativeOptionalAndNestedConfigFileIncludes() {
        let result = snapshot([
            "/home/.config/cmdr/config": """
            config-file = colors.conf
            config-file = ?"/opt/shared/optional.conf"
            """,
            "/home/.config/cmdr/colors.conf": "config-file = nested/keys.conf\n",
            "/home/.config/cmdr/nested/keys.conf": "keybind = cmd+k=clear_screen\n",
        ])

        #expect(result.watchedPaths.contains("/home/.config/cmdr/colors.conf"))
        #expect(result.watchedPaths.contains("/opt/shared/optional.conf"))
        #expect(result.watchedPaths.contains("/home/.config/cmdr/nested/keys.conf"))
        #expect(result.contentsByPath["/home/.config/cmdr/nested/keys.conf"] == "keybind = cmd+k=clear_screen\n")
        #expect(result.contentsByPath["/opt/shared/optional.conf"] == nil)
    }

    @Test func includeCycleTerminates() {
        let result = snapshot([
            "/home/.config/cmdr/config": "config-file = a.conf\n",
            "/home/.config/cmdr/a.conf": "config-file = config\n",
        ])

        #expect(result.watchedPaths.filter { $0 == "/home/.config/cmdr/config" }.count == 1)
        #expect(result.watchedPaths.contains("/home/.config/cmdr/a.conf"))
    }

    @Test func watchesUserThemeFilesForBothSidesOfAConditionalTheme() {
        let result = snapshot([
            "/home/.config/cmdr/config": "theme = light:Paper,dark:Night Owl\n",
            "/home/.config/cmdr/themes/Night Owl": "background = #011627\n",
        ])

        #expect(result.watchedPaths.contains("/home/.config/cmdr/themes/Paper"))
        #expect(result.watchedPaths.contains("/home/.config/cmdr/themes/Night Owl"))
        #expect(result.contentsByPath["/home/.config/cmdr/themes/Night Owl"] == "background = #011627\n")
    }

    @Test func watchesAbsoluteThemePathAsWritten() {
        let result = snapshot([
            "/home/.config/cmdr/config": "theme = /Users/me/themes/custom\n",
        ])

        #expect(result.watchedPaths.contains("/Users/me/themes/custom"))
        #expect(!result.watchedPaths.contains { $0.hasSuffix("cmdr/themes//Users/me/themes/custom") })
    }

    @Test func themeEditChangesContentsButNotWatchedPaths() {
        let before = snapshot([
            "/home/.config/cmdr/config": "theme = Mine\n",
            "/home/.config/cmdr/themes/Mine": "background = #000000\n",
        ])
        let after = snapshot([
            "/home/.config/cmdr/config": "theme = Mine\n",
            "/home/.config/cmdr/themes/Mine": "background = #111111\n",
        ])

        #expect(before.watchedPaths == after.watchedPaths)
        #expect(!before.hasSameContents(as: after))
    }

    @Test func liveReloadTopLevelPathsContainOnlyCmdrCandidates() {
        let discovery = GhosttyConfigDiscovery(
            fileReader: InMemoryConfigFiles(contentsByPath: [:]),
            fontProbe: NoFonts()
        )

        let paths = discovery.liveReloadTopLevelPaths(
            configHomeDirectory: "/home/.config"
        )

        #expect(paths == [
            "/home/.config/cmdr/config",
            "/home/.config/cmdr/config.ghostty",
        ])
        #expect(Set(paths).count == paths.count)
    }

    /// cmdr reads `<configHome>/cmdr/config.ghostty` when `$XDG_CONFIG_HOME`
    /// is set, so an edit there must be watched and reloaded.
    @Test func readerWatchesTheConfigUnderXDGConfigHome() {
        let files = InMemoryConfigFiles(contentsByPath: [
            "/xdg-home/cmdr/config.ghostty": "font-size = 13\n",
        ])
        let reader = DiscoveryGhosttyConfigLiveReloadSnapshotReader(
            configHomeDirectory: "/xdg-home"
        ) {
            GhosttyConfigDiscovery(fileReader: files, fontProbe: NoFonts())
        }

        let result = reader.snapshot()

        #expect(result.watchedPaths.contains("/xdg-home/cmdr/config"))
        #expect(result.watchedPaths.contains("/xdg-home/cmdr/config.ghostty"))
        #expect(result.contentsByPath["/xdg-home/cmdr/config.ghostty"] == "font-size = 13\n")
    }

    /// Ghostty's own config locations are no longer loaded, so they are not
    /// watched either.
    @Test func readerDoesNotWatchGhosttyOwnConfigLocations() {
        let files = InMemoryConfigFiles(contentsByPath: [
            "/xdg-home/ghostty/config": "background = #ff0000\n",
            "/xdg-home/cmdr/config.ghostty": "font-size = 13\n",
        ])
        let reader = DiscoveryGhosttyConfigLiveReloadSnapshotReader(
            configHomeDirectory: "/xdg-home"
        ) {
            GhosttyConfigDiscovery(fileReader: files, fontProbe: NoFonts())
        }

        let result = reader.snapshot()

        #expect(!result.watchedPaths.contains("/xdg-home/ghostty/config"))
        #expect(!result.watchedPaths.contains("/xdg-home/ghostty/config.ghostty"))
        #expect(result.watchedPaths.contains("/xdg-home/cmdr/config.ghostty"))
    }
}
