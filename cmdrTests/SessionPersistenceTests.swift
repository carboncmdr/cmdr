import CmdrCore
import CmdrFoundation
import CmdrWorkspaces
import Darwin
import XCTest
import CmdrTerminal
import CmdrSidebar

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

final class SessionPersistenceTests: XCTestCase {
    func testLegacyNotificationsSidebarSelectionRestoresTabs() {
        XCTAssertEqual(SessionSidebarSelection.notifications.sidebarSelection, .tabs)
    }

    func testNotificationsSidebarSelectionPersistsAsTabs() {
        XCTAssertEqual(SessionSidebarSelection(selection: .notifications), .tabs)
    }

    private struct LegacyPersistedWindowGeometry: Codable {
        let frame: SessionRectSnapshot
        let display: SessionDisplaySnapshot?
    }

    /// Builds the session snapshot repository under test. The legacy
    /// `SessionPersistenceStore` namespace enum took `bundleIdentifier` /
    /// `appSupportDirectory` per call; `SessionSnapshotRepository` binds them
    /// at construction, so each test constructs the store with the same
    /// scoping it previously passed per call.
    private func sessionStore(
        bundleIdentifier: String? = "com.cmdrterm.tests",
        appSupportDirectory: URL? = nil
    ) -> SessionSnapshotRepository<AppSessionSnapshot> {
        SessionSnapshotRepository(
            schemaVersion: SessionSnapshotSchema.currentVersion,
            bundleIdentifier: bundleIdentifier,
            appSupportDirectory: appSupportDirectory
        )
    }

    @MainActor
    func testWorkspaceSessionSnapshotRestoresMarkdownPanel() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-session-markdown-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let markdownURL = root.appendingPathComponent("note.md")
        try "# hello\n".write(to: markdownURL, atomically: true, encoding: .utf8)

        let workspace = Workspace()
        let paneId = try XCTUnwrap(workspace.bonsplitController.allPaneIds.first)
        let panel = try XCTUnwrap(
            workspace.newMarkdownSurface(
                inPane: paneId,
                filePath: markdownURL.path,
                focus: true
            )
        )
        workspace.setCustomTitle("Docs")
        workspace.setPanelCustomTitle(panelId: panel.id, title: "Readme")

        let snapshot = workspace.sessionSnapshot(includeScrollback: false)

        let restored = Workspace()
        restored.restoreSessionSnapshot(snapshot)

        let restoredPanelId = try XCTUnwrap(restored.focusedPanelId)
        let restoredPanel = try XCTUnwrap(restored.markdownPanel(for: restoredPanelId))
        XCTAssertEqual(restoredPanel.filePath, markdownURL.path)
        XCTAssertEqual(restored.customTitle, "Docs")
        XCTAssertEqual(restored.panelTitle(panelId: restoredPanelId), "Readme")
    }




    func testSaveAndLoadRoundTripWithCustomSnapshotPath() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-session-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let snapshotURL = tempDir.appendingPathComponent("session.json", isDirectory: false)
        let snapshot = makeSnapshot(version: SessionSnapshotSchema.currentVersion)
        let store = sessionStore()

        XCTAssertTrue(store.save(snapshot, fileURL: snapshotURL))

        let loaded = store.load(fileURL: snapshotURL)
        XCTAssertNotNil(loaded)
        XCTAssertEqual(loaded?.version, SessionSnapshotSchema.currentVersion)
        XCTAssertEqual(loaded?.windows.count, 1)
        XCTAssertEqual(loaded?.windows.first?.sidebar.selection, .tabs)
        let frame = try XCTUnwrap(loaded?.windows.first?.frame)
        XCTAssertEqual(frame.x, 10, accuracy: 0.001)
        XCTAssertEqual(frame.y, 20, accuracy: 0.001)
        XCTAssertEqual(frame.width, 900, accuracy: 0.001)
        XCTAssertEqual(frame.height, 700, accuracy: 0.001)
        XCTAssertEqual(loaded?.windows.first?.display?.displayID, 42)
        let visibleFrame = try XCTUnwrap(loaded?.windows.first?.display?.visibleFrame)
        XCTAssertEqual(visibleFrame.y, 25, accuracy: 0.001)
    }

    func testLoadReopenSessionSnapshotRequiresPreviousSnapshotFile() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-session-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let bundleIdentifier = "dev.cmdr.tests.\(UUID().uuidString)"
        let store = sessionStore(bundleIdentifier: bundleIdentifier, appSupportDirectory: tempDir)
        let activeSnapshotURL = try XCTUnwrap(store.defaultSnapshotFileURL())
        let previousSnapshotURL = try XCTUnwrap(store.manualRestoreSnapshotFileURL())

        XCTAssertTrue(
            store.save(
                makeSnapshot(version: SessionSnapshotSchema.currentVersion),
                fileURL: activeSnapshotURL
            )
        )
        XCTAssertNil(store.loadReopenSessionSnapshot(fileURL: nil))

        var previousSnapshot = makeSnapshot(version: SessionSnapshotSchema.currentVersion)
        previousSnapshot.windows[0].sidebar.width = 321
        XCTAssertTrue(store.save(previousSnapshot, fileURL: previousSnapshotURL))

        let loaded = try XCTUnwrap(store.loadReopenSessionSnapshot(fileURL: nil))
        XCTAssertEqual(loaded.windows.first?.sidebar.width, 321)
    }

    private struct SnapshotBackupFixture {
        let tempDir: URL
        let bundleIdentifier: String
        let store: SessionSnapshotRepository<AppSessionSnapshot>
        let primaryURL: URL
        let backupURL: URL

        func writeCorruptPrimary() throws {
            try FileManager.default.createDirectory(
                at: primaryURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data("{\"version\": 9999, \"windows\": [truncated-mid-w".utf8).write(to: primaryURL)
        }
    }

    private func makeSnapshotBackupFixture(backupSnapshot: AppSessionSnapshot) throws -> SnapshotBackupFixture {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-session-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let bundleIdentifier = "dev.cmdr.tests.\(UUID().uuidString)"
        let store = sessionStore(bundleIdentifier: bundleIdentifier, appSupportDirectory: tempDir)
        let fixture = SnapshotBackupFixture(
            tempDir: tempDir,
            bundleIdentifier: bundleIdentifier,
            store: store,
            primaryURL: try XCTUnwrap(store.defaultSnapshotFileURL()),
            backupURL: try XCTUnwrap(store.manualRestoreSnapshotFileURL())
        )
        XCTAssertTrue(store.save(backupSnapshot, fileURL: fixture.backupURL))
        return fixture
    }

    func testSyncManualRestoreCachePreservesBackupWhenPrimarySnapshotIsCorrupt() throws {
        let fixture = try makeSnapshotBackupFixture(
            backupSnapshot: makeSnapshot(version: SessionSnapshotSchema.currentVersion)
        )
        defer { try? FileManager.default.removeItem(at: fixture.tempDir) }
        try fixture.writeCorruptPrimary()

        fixture.store.syncManualRestoreSnapshotCache()

        XCTAssertNotNil(
            fixture.store.load(fileURL: fixture.backupURL),
            "A corrupt primary snapshot must not destroy the restore-session backup"
        )
    }

    func testSyncManualRestoreCacheRemovesBackupWhenPrimarySnapshotIsMissing() throws {
        let fixture = try makeSnapshotBackupFixture(
            backupSnapshot: makeSnapshot(version: SessionSnapshotSchema.currentVersion)
        )
        defer { try? FileManager.default.removeItem(at: fixture.tempDir) }

        fixture.store.syncManualRestoreSnapshotCache()

        XCTAssertNil(
            fixture.store.load(fileURL: fixture.backupURL),
            "A genuinely absent primary snapshot still clears the stale backup"
        )
    }

    func testStartupSnapshotLoadRecoversFromBackupWhenPrimarySnapshotIsCorrupt() throws {
        var backupSnapshot = makeSnapshot(version: SessionSnapshotSchema.currentVersion)
        backupSnapshot.windows[0].sidebar.width = 321
        let fixture = try makeSnapshotBackupFixture(backupSnapshot: backupSnapshot)
        defer { try? FileManager.default.removeItem(at: fixture.tempDir) }
        try fixture.writeCorruptPrimary()

        let loaded = fixture.store.loadStartupSnapshot()

        XCTAssertEqual(
            loaded?.windows.first?.sidebar.width,
            321,
            "Startup restore must fall back to the backup snapshot when the primary is corrupt"
        )
    }

    func testStartupSnapshotLoadReturnsNilWhenPrimarySnapshotIsMissing() throws {
        let fixture = try makeSnapshotBackupFixture(
            backupSnapshot: makeSnapshot(version: SessionSnapshotSchema.currentVersion)
        )
        defer { try? FileManager.default.removeItem(at: fixture.tempDir) }

        XCTAssertNil(
            fixture.store.loadStartupSnapshot(),
            "A clean start without a primary snapshot must not resurrect the backup"
        )
    }

    func testSaveAndLoadRoundTripPreservesWorkspaceCustomColor() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-session-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let snapshotURL = tempDir.appendingPathComponent("session.json", isDirectory: false)
        var snapshot = makeSnapshot(version: SessionSnapshotSchema.currentVersion)
        snapshot.windows[0].tabManager.workspaces[0].customColor = "#C0392B"
        let store = sessionStore()

        XCTAssertTrue(store.save(snapshot, fileURL: snapshotURL))

        let loaded = store.load(fileURL: snapshotURL)
        XCTAssertEqual(
            loaded?.windows.first?.tabManager.workspaces.first?.customColor,
            "#C0392B"
        )
    }

    func testSaveSkipsRewritingIdenticalSnapshotData() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-session-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let snapshotURL = tempDir.appendingPathComponent("session.json", isDirectory: false)
        let snapshot = makeSnapshot(version: SessionSnapshotSchema.currentVersion)
        let store = sessionStore()

        XCTAssertTrue(store.save(snapshot, fileURL: snapshotURL))
        let firstFileNumber = try fileNumber(for: snapshotURL)

        XCTAssertTrue(store.save(snapshot, fileURL: snapshotURL))
        let secondFileNumber = try fileNumber(for: snapshotURL)

        XCTAssertEqual(
            secondFileNumber,
            firstFileNumber,
            "Saving identical session data should not replace the snapshot file"
        )
    }

    func testWorkspaceCustomColorDecodeSupportsMissingLegacyField() throws {
        var snapshot = makeSnapshot(version: SessionSnapshotSchema.currentVersion)
        snapshot.windows[0].tabManager.workspaces[0].customColor = nil

        let encoder = JSONEncoder()
        let data = try encoder.encode(snapshot)
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(json.contains("\"customColor\""))

        let decoded = try JSONDecoder().decode(AppSessionSnapshot.self, from: data)
        XCTAssertNil(decoded.windows.first?.tabManager.workspaces.first?.customColor)
    }

    func testLoadRejectsSchemaVersionMismatch() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-session-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let snapshotURL = tempDir.appendingPathComponent("session.json", isDirectory: false)
        let store = sessionStore()
        XCTAssertTrue(store.save(makeSnapshot(version: SessionSnapshotSchema.currentVersion + 1), fileURL: snapshotURL))

        XCTAssertNil(store.load(fileURL: snapshotURL))
    }

    func testDefaultSnapshotPathSanitizesBundleIdentifier() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-session-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let path = sessionStore(
            bundleIdentifier: "com.example/unsafe id",
            appSupportDirectory: tempDir
        ).defaultSnapshotFileURL()

        XCTAssertNotNil(path)
        XCTAssertTrue(path?.path.contains("com.example_unsafe_id") == true)
    }

    func testRestorePolicySkipsWhenLaunchHasExplicitArguments() {
        let shouldRestore = SessionRestorePolicy.shouldAttemptRestore(
            arguments: ["/Applications/cmdr.app/Contents/MacOS/cmdr", "--window", "window:1"],
            environment: [:]
        )

        XCTAssertFalse(shouldRestore)
    }

    func testRestorePolicyAllowsFinderStyleLaunchArgumentsOnly() {
        let shouldRestore = SessionRestorePolicy.shouldAttemptRestore(
            arguments: ["/Applications/cmdr.app/Contents/MacOS/cmdr", "-psn_0_12345"],
            environment: [:]
        )

        XCTAssertTrue(shouldRestore)
    }

    func testRestorePolicySkipsWhenRunningUnderXCTest() {
        let shouldRestore = SessionRestorePolicy.shouldAttemptRestore(
            arguments: ["/Applications/cmdr.app/Contents/MacOS/cmdr"],
            environment: ["XCTestConfigurationFilePath": "/tmp/xctest.xctestconfiguration"]
        )

        XCTAssertFalse(shouldRestore)
    }

    func testSidebarWidthSanitizationClampsToPolicyRange() {
        XCTAssertEqual(
            SessionPersistencePolicy.sanitizedSidebarWidth(-20),
            SessionPersistencePolicy.minimumSidebarWidth,
            accuracy: 0.001
        )
        XCTAssertEqual(
            SessionPersistencePolicy.sanitizedSidebarWidth(10_000),
            SessionPersistencePolicy.maximumSidebarWidth,
            accuracy: 0.001
        )
        XCTAssertEqual(
            SessionPersistencePolicy.sanitizedSidebarWidth(nil),
            SessionPersistencePolicy.defaultSidebarWidth,
            accuracy: 0.001
        )
    }

    func testSessionRectSnapshotEncodesXYWidthHeightKeys() throws {
        let snapshot = SessionRectSnapshot(x: 101.25, y: 202.5, width: 903.75, height: 704.5)
        let data = try JSONEncoder().encode(snapshot)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Double])

        XCTAssertEqual(Set(object.keys), Set(["x", "y", "width", "height"]))
        XCTAssertEqual(try XCTUnwrap(object["x"]), 101.25, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(object["y"]), 202.5, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(object["width"]), 903.75, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(object["height"]), 704.5, accuracy: 0.001)
    }



    func testScrollbackReplayEnvironmentWritesReplayFile() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-scrollback-replay-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let environment = SessionScrollbackReplayStore.replayEnvironment(
            for: "line one\nline two\n",
            tempDirectory: tempDir
        )

        let path = environment[SessionScrollbackReplayStore.environmentKey]
        XCTAssertNotNil(path)
        XCTAssertTrue(path?.hasPrefix(tempDir.path) == true)

        guard let path else { return }
        let contents = try? String(contentsOfFile: path, encoding: .utf8)
        XCTAssertEqual(contents, "line one\nline two\n")
    }

    func testScrollbackReplayStoreSweepsOnlyStaleFilesAndUsesPrivatePermissions() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-scrollback-sweep-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let oldURL = try XCTUnwrap(
            SessionScrollbackReplayStore.replayFileURL(for: "old replay\n", tempDirectory: tempDir)
        )
        let freshURL = try XCTUnwrap(
            SessionScrollbackReplayStore.replayFileURL(for: "fresh replay\n", tempDirectory: tempDir)
        )
        let directoryURL = oldURL.deletingLastPathComponent()

        // Simulate pre-upgrade permissions on both the directory and a fresh replay file.
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directoryURL.path)
        let legacyFreshURL = directoryURL.appendingPathComponent("legacy-fresh.txt")
        XCTAssertTrue(
            FileManager.default.createFile(
                atPath: legacyFreshURL.path,
                contents: Data("legacy fresh replay\n".utf8)
            )
        )
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: legacyFreshURL.path)

        // Non-replay entries must never be removed merely because they are stale.
        let staleLogURL = directoryURL.appendingPathComponent("keep.log")
        XCTAssertTrue(FileManager.default.createFile(atPath: staleLogURL.path, contents: Data("keep".utf8)))
        let staleDirectoryURL = directoryURL.appendingPathComponent("keep-dir", isDirectory: true)
        try FileManager.default.createDirectory(at: staleDirectoryURL, withIntermediateDirectories: false)

        let now = Date()
        for url in [oldURL, staleLogURL, staleDirectoryURL] {
            try FileManager.default.setAttributes(
                [.modificationDate: now.addingTimeInterval(-7_200)],
                ofItemAtPath: url.path
            )
        }
        for url in [freshURL, legacyFreshURL] {
            try FileManager.default.setAttributes(
                [.modificationDate: now.addingTimeInterval(-60)],
                ofItemAtPath: url.path
            )
        }

        SessionScrollbackReplayStore.sweepStaleReplayFiles(
            olderThan: now.addingTimeInterval(-3_600),
            tempDirectory: tempDir
        )

        XCTAssertFalse(FileManager.default.fileExists(atPath: oldURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: freshURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: legacyFreshURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: staleLogURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: staleDirectoryURL.path))

        let directoryAttributes = try FileManager.default.attributesOfItem(atPath: directoryURL.path)
        let freshAttributes = try FileManager.default.attributesOfItem(atPath: freshURL.path)
        let legacyFreshAttributes = try FileManager.default.attributesOfItem(atPath: legacyFreshURL.path)
        XCTAssertEqual((directoryAttributes[.posixPermissions] as? NSNumber)?.intValue, 0o700)
        XCTAssertEqual((freshAttributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        XCTAssertEqual((legacyFreshAttributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
    }

    func testScrollbackReplayEnvironmentSkipsWhitespaceOnlyContent() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-scrollback-replay-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let environment = SessionScrollbackReplayStore.replayEnvironment(
            for: " \n\t  ",
            tempDirectory: tempDir
        )

        XCTAssertTrue(environment.isEmpty)
    }

    func testScrollbackReplayEnvironmentPreservesANSIColorSequences() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-scrollback-replay-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let red = "\u{001B}[31m"
        let reset = "\u{001B}[0m"
        let source = "\(red)RED\(reset)\n"
        let environment = SessionScrollbackReplayStore.replayEnvironment(
            for: source,
            tempDirectory: tempDir
        )

        guard let path = environment[SessionScrollbackReplayStore.environmentKey] else {
            XCTFail("Expected replay file path")
            return
        }

        guard let contents = try? String(contentsOfFile: path, encoding: .utf8) else {
            XCTFail("Expected replay file contents")
            return
        }

        XCTAssertTrue(contents.contains("\(red)RED\(reset)"))
        XCTAssertTrue(contents.hasPrefix(reset))
        XCTAssertTrue(contents.hasSuffix(reset))
    }

    func testScrollbackReplayEndsOnFreshLine() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-scrollback-replay-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        func replayed(_ scrollback: String) -> String? {
            let environment = SessionScrollbackReplayStore.replayEnvironment(for: scrollback, tempDirectory: tempDir)
            guard let path = environment[SessionScrollbackReplayStore.environmentKey] else { return nil }
            return try? String(contentsOfFile: path, encoding: .utf8)
        }
        let red = "\u{001B}[31m"
        let reset = "\u{001B}[0m"

        // A capture that stops at the old prompt gets a line break so the new
        // shell's first prompt does not start mid-line.
        XCTAssertEqual(replayed("Last login: Mon\nleo@mac ~ % "), "Last login: Mon\nleo@mac ~ % \r\n")
        XCTAssertEqual(replayed("\(red)% \(reset)"), "\(reset)\(red)% \(reset)\r\n\(reset)")
        // Already on a fresh line, including behind trailing SGR sequences: unchanged.
        XCTAssertEqual(replayed("done\r\n"), "done\r\n")
        XCTAssertEqual(replayed("\(red)done\n\(reset)"), "\(reset)\(red)done\n\(reset)")
    }

    // Regression for https://github.com/manaflow-ai/cmux/issues/5165.
    //
    // Ghostty's `write_screen_file:copy,vt` export (used to capture session
    // scrollback) prepends OSC 10 / OSC 11 sequences that bake the capture-time
    // theme's default foreground/background. Replaying those into a freshly
    // launched terminal reconfigures the live terminal's dynamic colors, so
    // restored default-colored cells keep the OLD theme instead of tracking the
    // active one — producing white-on-white scrollback after a theme change.
    // The active theme owns default fg/bg, so the restored history must not carry
    // these terminal-color OSC sequences.
    func testScrollbackReplayStripsThemeBakedDefaultColorOSCSequences() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-scrollback-replay-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let esc = "\u{001B}"
        // Captured under a dark theme: default fg baked white, default bg baked dark.
        let setForeground = "\(esc)]10;rgb:ff/ff/ff\(esc)\\"
        let setBackground = "\(esc)]11;rgb:28/2c/34\(esc)\\"
        // A BEL-terminated cursor-color OSC, the other dynamic-color terminator form.
        let setCursor = "\(esc)]12;rgb:c0/c1/b5\u{0007}"
        // Palette set/reset and a dynamic-color reset are equally theme state that
        // restored history must not re-impose, so they are stripped too.
        let setPalette = "\(esc)]4;1;rgb:aa/00/00\(esc)\\"
        let resetPalette = "\(esc)]104;1\(esc)\\"
        let resetForeground = "\(esc)]110;\(esc)\\"
        let red = "\(esc)[31m"
        let reset = "\(esc)[0m"
        // OSC 8 hyperlinks are scrollback content, not terminal color config; keep them.
        let hyperlink = "\(esc)]8;;https://example.com\(esc)\\link\(esc)]8;;\(esc)\\"
        let source = "\(setForeground)\(setBackground)\(setCursor)"
            + "\(setPalette)\(resetPalette)\(resetForeground)plain default text\n"
            + "\(red)RED\(reset) \(hyperlink)\n"

        let environment = SessionScrollbackReplayStore.replayEnvironment(
            for: source,
            tempDirectory: tempDir
        )

        guard let path = environment[SessionScrollbackReplayStore.environmentKey] else {
            XCTFail("Expected replay file path")
            return
        }
        guard let contents = try? String(contentsOfFile: path, encoding: .utf8) else {
            XCTFail("Expected replay file contents")
            return
        }

        // Terminal-color OSC sequences must be stripped so the active theme owns
        // default fg/bg/cursor and restored default cells track it.
        XCTAssertFalse(contents.contains("\(esc)]10;"), "OSC 10 (set foreground) must be stripped")
        XCTAssertFalse(contents.contains("\(esc)]11;"), "OSC 11 (set background) must be stripped")
        XCTAssertFalse(contents.contains("\(esc)]12;"), "OSC 12 (set cursor color) must be stripped")
        XCTAssertFalse(contents.contains("\(esc)]4;"), "OSC 4 (set palette entry) must be stripped")
        XCTAssertFalse(contents.contains("\(esc)]104;"), "OSC 104 (reset palette entry) must be stripped")
        XCTAssertFalse(contents.contains("\(esc)]110;"), "OSC 110 (reset foreground) must be stripped")
        XCTAssertFalse(contents.contains("rgb:ff/ff/ff"), "baked default-color payload must be gone")
        XCTAssertFalse(contents.contains("rgb:aa/00/00"), "baked palette payload must be gone")

        // Explicit SGR colors, plain text, and hyperlinks are preserved verbatim.
        XCTAssertTrue(contents.contains("plain default text"))
        XCTAssertTrue(contents.contains("\(red)RED\(reset)"))
        XCTAssertTrue(contents.contains(hyperlink), "non-color OSC sequences must be preserved")
    }

    func testSessionScrollbackPersistenceHonorsReportedShellState() {
        XCTAssertTrue(
            Workspace.shouldPersistSessionScrollback(
                shellActivityState: .promptIdle,
                fallbackNeedsConfirmClose: true
            )
        )
        XCTAssertFalse(
            Workspace.shouldPersistSessionScrollback(
                shellActivityState: .commandRunning,
                fallbackNeedsConfirmClose: false
            )
        )
        XCTAssertFalse(
            Workspace.shouldPersistSessionScrollback(
                shellActivityState: .unknown,
                fallbackNeedsConfirmClose: true
            )
        )
        XCTAssertTrue(
            Workspace.shouldPersistSessionScrollback(
                shellActivityState: nil,
                fallbackNeedsConfirmClose: false
            )
        )
    }

    func testTruncatedScrollbackAvoidsLeadingPartialANSICSISequence() {
        let maxChars = SessionPersistencePolicy.maxScrollbackCharactersPerTerminal
        let source = "\u{001B}[31m"
            + String(repeating: "X", count: maxChars - 7)
            + "\u{001B}[0m"

        guard let truncated = SessionPersistencePolicy.truncatedScrollback(source) else {
            XCTFail("Expected truncated scrollback")
            return
        }

        XCTAssertFalse(truncated.hasPrefix("31m"))
        XCTAssertFalse(truncated.hasPrefix("[31m"))
        XCTAssertFalse(truncated.hasPrefix("m"))
    }

    func testTruncatedScrollbackAvoidsLeadingPartialOSCSequence() {
        let maxChars = SessionPersistencePolicy.maxScrollbackCharactersPerTerminal
        let sequence = "\u{001B}]8;;https://example.com/path\u{0007}"
        let cutOffset = 10
        let tailCount = maxChars - (sequence.count - cutOffset)
        let source = sequence + String(repeating: "X", count: tailCount)

        guard let truncated = SessionPersistencePolicy.truncatedScrollback(source) else {
            XCTFail("Expected truncated scrollback")
            return
        }

        XCTAssertTrue(truncated.hasPrefix("X"))
        XCTAssertFalse(truncated.contains("example.com/path"))
    }

    func testTruncatedScrollbackAvoidsLeadingPartialOSCSequenceWithSTTerminator() {
        let maxChars = SessionPersistencePolicy.maxScrollbackCharactersPerTerminal
        let sequence = "\u{001B}]2;window title\u{001B}\\"
        let cutOffset = 6
        let tailCount = maxChars - (sequence.count - cutOffset)
        let source = sequence + String(repeating: "Y", count: tailCount)

        guard let truncated = SessionPersistencePolicy.truncatedScrollback(source) else {
            XCTFail("Expected truncated scrollback")
            return
        }

        XCTAssertTrue(truncated.hasPrefix("Y"))
        XCTAssertFalse(truncated.contains("window title"))
    }

    func testTruncatedScrollbackAvoidsLeadingPartialSOSSequence() {
        let maxChars = SessionPersistencePolicy.maxScrollbackCharactersPerTerminal
        let sequence = "\u{001B}Xprivate status payload\u{001B}\\"
        let cutOffset = 8
        let tailCount = maxChars - (sequence.count - cutOffset)
        let source = sequence + String(repeating: "Z", count: tailCount)

        guard let truncated = SessionPersistencePolicy.truncatedScrollback(source) else {
            XCTFail("Expected truncated scrollback")
            return
        }

        XCTAssertTrue(truncated.hasPrefix("Z"))
        XCTAssertFalse(truncated.contains("private status payload"))
    }

    func testTruncatedScrollbackHandlesDCSAPCAndPMStringSequences() {
        let maxChars = SessionPersistencePolicy.maxScrollbackCharactersPerTerminal
        for (marker, fill) in [("P", "D"), ("_", "A"), ("^", "M")] {
            let sequence = "\u{001B}\(marker)control payload\u{001B}\\"
            let cutOffset = 6
            let tailCount = maxChars - (sequence.count - cutOffset)
            let source = sequence + String(repeating: fill, count: tailCount)

            guard let truncated = SessionPersistencePolicy.truncatedScrollback(source) else {
                XCTFail("Expected truncated scrollback for \(marker)")
                continue
            }

            XCTAssertTrue(truncated.hasPrefix(fill), marker)
            XCTAssertFalse(truncated.contains("control payload"), marker)
        }
    }

    func testBELDoesNotTerminatePartialDCSSequence() {
        let maxChars = SessionPersistencePolicy.maxScrollbackCharactersPerTerminal
        let sequence = "\u{001B}Pbefore\u{0007}after\u{001B}\\"
        let cutOffset = 5
        let tailCount = maxChars - (sequence.count - cutOffset)
        let source = sequence + String(repeating: "Q", count: tailCount)

        guard let truncated = SessionPersistencePolicy.truncatedScrollback(source) else {
            XCTFail("Expected truncated scrollback")
            return
        }

        XCTAssertTrue(truncated.hasPrefix("Q"))
        XCTAssertFalse(truncated.contains("after"))
    }

    func testLongOSCUsesPostCutScanBudget() {
        let maxChars = SessionPersistencePolicy.maxScrollbackCharactersPerTerminal
        let prefix = "\u{001B}]2;"
        let payload = String(repeating: "T", count: 1_500)
        let cutOffset = 1_200
        let suffixAfterCut = payload.count - cutOffset + 1
        let filler = String(repeating: "S", count: maxChars - suffixAfterCut)
        let source = prefix + payload + "\u{0007}" + filler

        guard let truncated = SessionPersistencePolicy.truncatedScrollback(source) else {
            XCTFail("Expected truncated scrollback")
            return
        }

        XCTAssertTrue(truncated.hasPrefix("S"))
        XCTAssertFalse(truncated.contains("\u{0007}"))
    }

    func testLongCompletedOSCBeforeCutPreservesVisibleOutput() {
        let maxChars = SessionPersistencePolicy.maxScrollbackCharactersPerTerminal
        let completedOSC = "\u{001B}]2;" + String(repeating: "T", count: 1_500) + "\u{0007}"
        let visibleBeforeBEL = "visible-before-bell"
        let visibleAfterBEL = "visible-after-bell"
        let cutInsideVisibleOffset = 3
        let suffixFromCut =
            visibleBeforeBEL.count - cutInsideVisibleOffset
            + 1
            + visibleAfterBEL.count
        let filler = String(repeating: "F", count: maxChars - suffixFromCut)
        let source =
            completedOSC
            + visibleBeforeBEL
            + "\u{0007}"
            + visibleAfterBEL
            + filler

        guard let truncated = SessionPersistencePolicy.truncatedScrollback(source) else {
            XCTFail("Expected truncated scrollback")
            return
        }

        XCTAssertTrue(truncated.hasPrefix(String(visibleBeforeBEL.dropFirst(cutInsideVisibleOffset))))
        XCTAssertTrue(truncated.contains("\u{0007}" + visibleAfterBEL))
    }

    func testLongCompletedOSCWithDistantCutPreservesPlainOutput() {
        let maxChars = SessionPersistencePolicy.maxScrollbackCharactersPerTerminal
        let completedOSC = "\u{001B}]2;" + String(repeating: "T", count: 1_500) + "\u{0007}"
        let plainOutput = String(repeating: "P", count: 1_500)
        let cutInsidePlainOffset = 1_200
        let visibleAfterCut = plainOutput.count - cutInsidePlainOffset
        let trailingBEL = "\u{0007}"
        let trailingOutput = "after-bell"
        let filler = String(
            repeating: "F",
            count: maxChars - visibleAfterCut - trailingBEL.count - trailingOutput.count
        )
        let source = completedOSC + plainOutput + trailingBEL + trailingOutput + filler

        guard let truncated = SessionPersistencePolicy.truncatedScrollback(source) else {
            XCTFail("Expected truncated scrollback")
            return
        }

        XCTAssertTrue(truncated.hasPrefix(String(plainOutput.dropFirst(cutInsidePlainOffset))))
        XCTAssertTrue(truncated.contains(trailingBEL + trailingOutput))
    }

    func testMalformedANSIStringScanDoesNotDropDistantRealOutput() {
        let maxChars = SessionPersistencePolicy.maxScrollbackCharactersPerTerminal
        let malformed = "\u{001B}]0;unterminated-title"
        let cutOffset = 8
        let realOutput = String(repeating: "R", count: 1_500)
        let suffixCount = malformed.count - cutOffset + realOutput.count + 1
        let filler = String(repeating: "F", count: maxChars - suffixCount)
        let source = malformed + realOutput + "\u{0007}" + filler

        guard let truncated = SessionPersistencePolicy.truncatedScrollback(source) else {
            XCTFail("Expected truncated scrollback")
            return
        }

        XCTAssertTrue(truncated.contains(realOutput))
    }

    func testNormalizedExportedScreenPathAcceptsAbsoluteAndFileURL() {
        XCTAssertEqual(
            TerminalController.normalizedExportedScreenPath("/tmp/cmdr-screen.txt"),
            "/tmp/cmdr-screen.txt"
        )
        XCTAssertEqual(
            TerminalController.normalizedExportedScreenPath(" file:///tmp/cmdr-screen.txt "),
            "/tmp/cmdr-screen.txt"
        )
    }

    func testNormalizedExportedScreenPathRejectsRelativeAndWhitespace() {
        XCTAssertNil(TerminalController.normalizedExportedScreenPath("relative/path.txt"))
        XCTAssertNil(TerminalController.normalizedExportedScreenPath("   "))
        XCTAssertNil(TerminalController.normalizedExportedScreenPath(nil))
    }

    func testNormalizedMobileVTExportTextSplitsGhosttyCRLFRows() {
        let normalized = TerminalController.normalizedMobileVTExportText("first\r\nsecond\r\nthird")
        let rows = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        XCTAssertEqual(rows, ["first", "second", "third"])
    }

    func testShouldRemoveExportedScreenDirectoryOnlyWithinTemporaryRoot() {
        let tempRoot = URL(fileURLWithPath: "/tmp")
            .appendingPathComponent("cmdr-export-tests-\(UUID().uuidString)", isDirectory: true)
        let tempFile = tempRoot
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("screen.txt", isDirectory: false)
        let outsideFile = URL(fileURLWithPath: "/Users/example/screen.txt")

        XCTAssertTrue(
            TerminalController.shouldRemoveExportedScreenDirectory(
                fileURL: tempFile,
                temporaryDirectory: tempRoot
            )
        )
        XCTAssertFalse(
            TerminalController.shouldRemoveExportedScreenDirectory(
                fileURL: outsideFile,
                temporaryDirectory: tempRoot
            )
        )
    }

    func testShouldRemoveExportedScreenFileOnlyWithinTemporaryRoot() {
        let tempRoot = URL(fileURLWithPath: "/tmp")
            .appendingPathComponent("cmdr-export-tests-\(UUID().uuidString)", isDirectory: true)
        let tempFile = tempRoot
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("screen.txt", isDirectory: false)
        let outsideFile = URL(fileURLWithPath: "/Users/example/screen.txt")

        XCTAssertTrue(
            TerminalController.shouldRemoveExportedScreenFile(
                fileURL: tempFile,
                temporaryDirectory: tempRoot
            )
        )
        XCTAssertFalse(
            TerminalController.shouldRemoveExportedScreenFile(
                fileURL: outsideFile,
                temporaryDirectory: tempRoot
            )
        )
    }

    func testWindowUnregisterSnapshotPersistencePolicy() {
        XCTAssertTrue(AppDelegate.shouldPersistSnapshotOnWindowUnregister(isTerminatingApp: false))
        XCTAssertFalse(AppDelegate.shouldPersistSnapshotOnWindowUnregister(isTerminatingApp: true))
    }

    func testMainWindowRegistrationSnapshotSavePolicySkipsStartupRestore() {
        XCTAssertTrue(
            AppDelegate.shouldSaveSessionSnapshotAfterMainWindowRegistration(
                isTerminatingApp: false,
                didApplyStartupSessionRestore: false,
                isApplyingSessionRestore: false,
                isStartupSessionRestorePending: false
            )
        )
        XCTAssertFalse(
            AppDelegate.shouldSaveSessionSnapshotAfterMainWindowRegistration(
                isTerminatingApp: true,
                didApplyStartupSessionRestore: false,
                isApplyingSessionRestore: false,
                isStartupSessionRestorePending: false
            )
        )
        XCTAssertFalse(
            AppDelegate.shouldSaveSessionSnapshotAfterMainWindowRegistration(
                isTerminatingApp: false,
                didApplyStartupSessionRestore: true,
                isApplyingSessionRestore: false,
                isStartupSessionRestorePending: false
            )
        )
        XCTAssertFalse(
            AppDelegate.shouldSaveSessionSnapshotAfterMainWindowRegistration(
                isTerminatingApp: false,
                didApplyStartupSessionRestore: false,
                isApplyingSessionRestore: true,
                isStartupSessionRestorePending: false
            )
        )
        XCTAssertFalse(
            AppDelegate.shouldSaveSessionSnapshotAfterMainWindowRegistration(
                isTerminatingApp: false,
                didApplyStartupSessionRestore: false,
                isApplyingSessionRestore: false,
                isStartupSessionRestorePending: true
            )
        )
    }

    func testShouldSkipSessionSaveDuringRestorePolicy() {
        XCTAssertTrue(
            AppDelegate.shouldSkipSessionSaveDuringRestore(
                isApplyingSessionRestore: true,
                includeScrollback: false
            )
        )
        XCTAssertFalse(
            AppDelegate.shouldSkipSessionSaveDuringRestore(
                isApplyingSessionRestore: true,
                includeScrollback: true
            )
        )
        XCTAssertFalse(
            AppDelegate.shouldSkipSessionSaveDuringRestore(
                isApplyingSessionRestore: false,
                includeScrollback: false
            )
        )
    }

    func testStartupRestoreTransitionGatesEverySessionSave() {
        XCTAssertTrue(
            AppDelegate.shouldSkipSessionSaveDuringStartupTransition(
                isStartupSessionRestorePending: true,
                isApplyingSessionRestore: false,
                includeScrollback: false
            )
        )
        XCTAssertTrue(
            AppDelegate.shouldSkipSessionSaveDuringStartupTransition(
                isStartupSessionRestorePending: true,
                isApplyingSessionRestore: false,
                includeScrollback: true
            )
        )
        XCTAssertTrue(
            AppDelegate.shouldSkipSessionSaveDuringStartupTransition(
                isStartupSessionRestorePending: false,
                isApplyingSessionRestore: true,
                includeScrollback: false
            )
        )
        XCTAssertFalse(
            AppDelegate.shouldSkipSessionSaveDuringStartupTransition(
                isStartupSessionRestorePending: false,
                isApplyingSessionRestore: false,
                includeScrollback: false
            )
        )
    }

    func testSessionAutosaveTickPolicySkipsWhenTerminatingOrStartupRestorePending() {
        XCTAssertTrue(
            AppDelegate.shouldRunSessionAutosaveTick(
                isTerminatingApp: false,
                isStartupSessionRestorePending: false
            )
        )
        XCTAssertFalse(
            AppDelegate.shouldRunSessionAutosaveTick(
                isTerminatingApp: true,
                isStartupSessionRestorePending: false
            )
        )
        XCTAssertFalse(
            AppDelegate.shouldRunSessionAutosaveTick(
                isTerminatingApp: false,
                isStartupSessionRestorePending: true
            )
        )
    }

    func testApplicationResignDoesNotTriggerSessionSnapshotSave() {
        XCTAssertFalse(
            AppDelegate.shouldSaveSessionSnapshotOnApplicationResign(isTerminatingApp: false)
        )
        XCTAssertFalse(
            AppDelegate.shouldSaveSessionSnapshotOnApplicationResign(isTerminatingApp: true)
        )
    }

    func testSessionSnapshotSynchronousWritePolicy() {
        XCTAssertFalse(
            AppDelegate.shouldWriteSessionSnapshotSynchronously(
                isTerminatingApp: false,
                includeScrollback: false
            )
        )
        XCTAssertFalse(
            AppDelegate.shouldWriteSessionSnapshotSynchronously(
                isTerminatingApp: false,
                includeScrollback: true
            )
        )
        XCTAssertFalse(
            AppDelegate.shouldWriteSessionSnapshotSynchronously(
                isTerminatingApp: true,
                includeScrollback: false
            )
        )
        XCTAssertTrue(
            AppDelegate.shouldWriteSessionSnapshotSynchronously(
                isTerminatingApp: true,
                includeScrollback: true
            )
        )
    }

    func testRestoreCompletionSavePolicySkipsManualReopen() {
        XCTAssertTrue(
            AppDelegate.shouldSaveSessionSnapshotOnRestoreCompletion(
                isManualReopen: false
            )
        )
        XCTAssertFalse(
            AppDelegate.shouldSaveSessionSnapshotOnRestoreCompletion(
                isManualReopen: true
            )
        )
    }

    func testUnchangedAutosaveFingerprintSkipsWithinStalenessWindow() {
        let now = Date()
        XCTAssertTrue(
            AppDelegate.shouldSkipSessionAutosaveForUnchangedFingerprint(
                isTerminatingApp: false,
                includeScrollback: false,
                previousFingerprint: 1234,
                currentFingerprint: 1234,
                lastPersistedAt: now.addingTimeInterval(-5),
                now: now,
                maximumAutosaveSkippableInterval: 60
            )
        )
    }

    func testUnchangedAutosaveFingerprintDoesNotSkipAfterStalenessWindow() {
        let now = Date()
        XCTAssertFalse(
            AppDelegate.shouldSkipSessionAutosaveForUnchangedFingerprint(
                isTerminatingApp: false,
                includeScrollback: false,
                previousFingerprint: 1234,
                currentFingerprint: 1234,
                lastPersistedAt: now.addingTimeInterval(-120),
                now: now,
                maximumAutosaveSkippableInterval: 60
            )
        )
    }

    func testUnchangedAutosaveFingerprintNeverSkipsTerminatingOrScrollbackWrites() {
        let now = Date()
        XCTAssertFalse(
            AppDelegate.shouldSkipSessionAutosaveForUnchangedFingerprint(
                isTerminatingApp: true,
                includeScrollback: false,
                previousFingerprint: 1234,
                currentFingerprint: 1234,
                lastPersistedAt: now.addingTimeInterval(-1),
                now: now
            )
        )
        XCTAssertFalse(
            AppDelegate.shouldSkipSessionAutosaveForUnchangedFingerprint(
                isTerminatingApp: false,
                includeScrollback: true,
                previousFingerprint: 1234,
                currentFingerprint: 1234,
                lastPersistedAt: now.addingTimeInterval(-1),
                now: now
            )
        )
    }



    func testResolvedWindowFramePrefersSavedDisplayIdentity() {
        let savedFrame = SessionRectSnapshot(x: 1_200, y: 100, width: 600, height: 400)
        let savedDisplay = SessionDisplaySnapshot(
            displayID: 2,
            frame: SessionRectSnapshot(x: 1_000, y: 0, width: 1_000, height: 800),
            visibleFrame: SessionRectSnapshot(x: 1_000, y: 0, width: 1_000, height: 800)
        )

        // Display 1 and 2 swapped horizontal positions between snapshot and restore.
        let display1 = AppDelegate.SessionDisplayGeometry(
            displayID: 1,
            frame: CGRect(x: 1_000, y: 0, width: 1_000, height: 800),
            visibleFrame: CGRect(x: 1_000, y: 0, width: 1_000, height: 800)
        )
        let display2 = AppDelegate.SessionDisplayGeometry(
            displayID: 2,
            frame: CGRect(x: 0, y: 0, width: 1_000, height: 800),
            visibleFrame: CGRect(x: 0, y: 0, width: 1_000, height: 800)
        )

        let restored = AppDelegate.resolvedWindowFrame(
            from: savedFrame,
            display: savedDisplay,
            availableDisplays: [display1, display2],
            fallbackDisplay: display1
        )

        XCTAssertNotNil(restored)
        guard let restored else { return }
        XCTAssertTrue(display2.visibleFrame.intersects(restored))
        XCTAssertFalse(display1.visibleFrame.intersects(restored))
        XCTAssertEqual(restored.width, 600, accuracy: 0.001)
        XCTAssertEqual(restored.height, 400, accuracy: 0.001)
        XCTAssertEqual(restored.minX, 200, accuracy: 0.001)
        XCTAssertEqual(restored.minY, 100, accuracy: 0.001)
    }

    func testResolvedWindowFrameKeepsIntersectingFrameWithoutDisplayMetadata() {
        let savedFrame = SessionRectSnapshot(x: 120, y: 80, width: 500, height: 450)
        let display = AppDelegate.SessionDisplayGeometry(
            displayID: 1,
            frame: CGRect(x: 0, y: 0, width: 1_000, height: 800),
            visibleFrame: CGRect(x: 0, y: 0, width: 1_000, height: 800)
        )

        let restored = AppDelegate.resolvedWindowFrame(
            from: savedFrame,
            display: nil,
            availableDisplays: [display],
            fallbackDisplay: display
        )

        XCTAssertNotNil(restored)
        guard let restored else { return }
        XCTAssertEqual(restored.minX, 120, accuracy: 0.001)
        XCTAssertEqual(restored.minY, 80, accuracy: 0.001)
        XCTAssertEqual(restored.width, 500, accuracy: 0.001)
        XCTAssertEqual(restored.height, 450, accuracy: 0.001)
    }

    func testResolvedStartupPrimaryWindowFrameFallsBackToPersistedGeometryWhenPrimaryMissing() {
        let fallbackFrame = SessionRectSnapshot(x: 180, y: 140, width: 900, height: 640)
        let fallbackDisplay = SessionDisplaySnapshot(
            displayID: 1,
            frame: SessionRectSnapshot(x: 0, y: 0, width: 1_600, height: 1_000),
            visibleFrame: SessionRectSnapshot(x: 0, y: 0, width: 1_600, height: 1_000)
        )
        let display = AppDelegate.SessionDisplayGeometry(
            displayID: 1,
            frame: CGRect(x: 0, y: 0, width: 1_600, height: 1_000),
            visibleFrame: CGRect(x: 0, y: 0, width: 1_600, height: 1_000)
        )

        let restored = AppDelegate.resolvedStartupPrimaryWindowFrame(
            primarySnapshot: nil,
            fallbackFrame: fallbackFrame,
            fallbackDisplaySnapshot: fallbackDisplay,
            availableDisplays: [display],
            fallbackDisplay: display
        )

        XCTAssertNotNil(restored)
        guard let restored else { return }
        XCTAssertEqual(restored.minX, 180, accuracy: 0.001)
        XCTAssertEqual(restored.minY, 140, accuracy: 0.001)
        XCTAssertEqual(restored.width, 900, accuracy: 0.001)
        XCTAssertEqual(restored.height, 640, accuracy: 0.001)
    }

    func testResolvedStartupPrimaryWindowFramePrefersPrimarySnapshotOverFallback() {
        let primarySnapshot = SessionWindowSnapshot(
            frame: SessionRectSnapshot(x: 220, y: 160, width: 980, height: 700),
            display: SessionDisplaySnapshot(
                displayID: 1,
                frame: SessionRectSnapshot(x: 0, y: 0, width: 1_600, height: 1_000),
                visibleFrame: SessionRectSnapshot(x: 0, y: 0, width: 1_600, height: 1_000)
            ),
            tabManager: SessionTabManagerSnapshot(selectedWorkspaceIndex: nil, workspaces: []),
            sidebar: SessionSidebarSnapshot(isVisible: true, selection: .tabs, width: 220)
        )
        let fallbackFrame = SessionRectSnapshot(x: 40, y: 30, width: 700, height: 500)
        let fallbackDisplay = SessionDisplaySnapshot(
            displayID: 1,
            frame: SessionRectSnapshot(x: 0, y: 0, width: 1_600, height: 1_000),
            visibleFrame: SessionRectSnapshot(x: 0, y: 0, width: 1_600, height: 1_000)
        )
        let display = AppDelegate.SessionDisplayGeometry(
            displayID: 1,
            frame: CGRect(x: 0, y: 0, width: 1_600, height: 1_000),
            visibleFrame: CGRect(x: 0, y: 0, width: 1_600, height: 1_000)
        )

        let restored = AppDelegate.resolvedStartupPrimaryWindowFrame(
            primarySnapshot: primarySnapshot,
            fallbackFrame: fallbackFrame,
            fallbackDisplaySnapshot: fallbackDisplay,
            availableDisplays: [display],
            fallbackDisplay: display
        )

        XCTAssertNotNil(restored)
        guard let restored else { return }
        XCTAssertEqual(restored.minX, 220, accuracy: 0.001)
        XCTAssertEqual(restored.minY, 160, accuracy: 0.001)
        XCTAssertEqual(restored.width, 980, accuracy: 0.001)
        XCTAssertEqual(restored.height, 700, accuracy: 0.001)
    }

    func testDecodedPersistedWindowGeometryDataAcceptsCurrentSchema() throws {
        let data = try JSONEncoder().encode(
            AppDelegate.PersistedWindowGeometry(
                version: AppDelegate.persistedWindowGeometrySchemaVersion,
                frame: SessionRectSnapshot(x: 220, y: 160, width: 980, height: 700),
                display: SessionDisplaySnapshot(
                    displayID: 1,
                    frame: SessionRectSnapshot(x: 0, y: 0, width: 1_600, height: 1_000),
                    visibleFrame: SessionRectSnapshot(x: 0, y: 0, width: 1_600, height: 1_000)
                )
            )
        )

        let decoded = try XCTUnwrap(AppDelegate.decodedPersistedWindowGeometryData(data))
        XCTAssertEqual(decoded.version, AppDelegate.persistedWindowGeometrySchemaVersion)
        XCTAssertEqual(decoded.frame.x, 220, accuracy: 0.001)
        XCTAssertEqual(decoded.frame.y, 160, accuracy: 0.001)
        XCTAssertEqual(decoded.frame.width, 980, accuracy: 0.001)
        XCTAssertEqual(decoded.frame.height, 700, accuracy: 0.001)
        XCTAssertEqual(decoded.display?.displayID, 1)
    }

    func testDecodedPersistedWindowGeometryDataRejectsLegacyUnversionedPayload() throws {
        let data = try JSONEncoder().encode(
            LegacyPersistedWindowGeometry(
                frame: SessionRectSnapshot(x: 180, y: 140, width: 900, height: 640),
                display: SessionDisplaySnapshot(
                    displayID: 1,
                    frame: SessionRectSnapshot(x: 0, y: 0, width: 1_600, height: 1_000),
                    visibleFrame: SessionRectSnapshot(x: 0, y: 0, width: 1_600, height: 1_000)
                )
            )
        )

        XCTAssertNil(AppDelegate.decodedPersistedWindowGeometryData(data))
    }

    func testDecodedPersistedWindowGeometryDataRejectsDifferentSchemaVersion() throws {
        let data = try JSONEncoder().encode(
            AppDelegate.PersistedWindowGeometry(
                version: AppDelegate.persistedWindowGeometrySchemaVersion + 1,
                frame: SessionRectSnapshot(x: 220, y: 160, width: 980, height: 700),
                display: nil
            )
        )

        XCTAssertNil(AppDelegate.decodedPersistedWindowGeometryData(data))
    }

    func testResolvedWindowFrameCentersInFallbackDisplayWhenOffscreen() {
        let savedFrame = SessionRectSnapshot(x: 4_000, y: 4_000, width: 900, height: 700)
        let display = AppDelegate.SessionDisplayGeometry(
            displayID: 1,
            frame: CGRect(x: 0, y: 0, width: 1_000, height: 800),
            visibleFrame: CGRect(x: 0, y: 0, width: 1_000, height: 800)
        )

        let restored = AppDelegate.resolvedWindowFrame(
            from: savedFrame,
            display: nil,
            availableDisplays: [display],
            fallbackDisplay: display
        )

        XCTAssertNotNil(restored)
        guard let restored else { return }
        XCTAssertTrue(display.visibleFrame.contains(restored))
        XCTAssertEqual(restored.minX, 50, accuracy: 0.001)
        XCTAssertEqual(restored.minY, 50, accuracy: 0.001)
        XCTAssertEqual(restored.width, 900, accuracy: 0.001)
        XCTAssertEqual(restored.height, 700, accuracy: 0.001)
    }

    func testResolvedWindowFrameClampsWhenDisplayGeometryChangesEvenWithSameDisplayID() {
        let savedFrame = SessionRectSnapshot(x: 1_303, y: -90, width: 1_280, height: 1_410)
        let savedDisplay = SessionDisplaySnapshot(
            displayID: 2,
            frame: SessionRectSnapshot(x: 0, y: 0, width: 2_560, height: 1_440),
            visibleFrame: SessionRectSnapshot(x: 0, y: 0, width: 2_560, height: 1_410)
        )
        let resizedDisplay = AppDelegate.SessionDisplayGeometry(
            displayID: 2,
            frame: CGRect(x: 0, y: 0, width: 1_920, height: 1_080),
            visibleFrame: CGRect(x: 0, y: 0, width: 1_920, height: 1_050)
        )

        let restored = AppDelegate.resolvedWindowFrame(
            from: savedFrame,
            display: savedDisplay,
            availableDisplays: [resizedDisplay],
            fallbackDisplay: resizedDisplay
        )

        XCTAssertNotNil(restored)
        guard let restored else { return }
        XCTAssertTrue(resizedDisplay.visibleFrame.contains(restored))
        XCTAssertNotEqual(restored.minX, 1_303, "Changed display geometry should clamp/remap frame")
        XCTAssertNotEqual(restored.minY, -90, "Changed display geometry should clamp/remap frame")
    }

    func testResolvedSnapshotTerminalScrollbackPrefersCaptured() {
        let resolved = Workspace.resolvedSnapshotTerminalScrollback(
            capturedScrollback: "captured-value",
            fallbackScrollback: "fallback-value"
        )

        XCTAssertEqual(resolved, "captured-value")
    }

    func testResolvedSnapshotTerminalScrollbackFallsBackWhenCaptureMissing() {
        let resolved = Workspace.resolvedSnapshotTerminalScrollback(
            capturedScrollback: nil,
            fallbackScrollback: "fallback-value"
        )

        XCTAssertEqual(resolved, "fallback-value")
    }

    func testResolvedSnapshotTerminalScrollbackTruncatesFallback() {
        let oversizedFallback = String(
            repeating: "x",
            count: SessionPersistencePolicy.maxScrollbackCharactersPerTerminal + 37
        )
        let resolved = Workspace.resolvedSnapshotTerminalScrollback(
            capturedScrollback: nil,
            fallbackScrollback: oversizedFallback
        )

        XCTAssertEqual(
            resolved?.count,
            SessionPersistencePolicy.maxScrollbackCharactersPerTerminal
        )
    }

    func testResolvedSnapshotTerminalScrollbackSkipsFallbackWhenRestoreIsUnsafe() {
        let resolved = Workspace.resolvedSnapshotTerminalScrollback(
            capturedScrollback: nil,
            fallbackScrollback: "fallback-value",
            allowFallbackScrollback: false
        )

        XCTAssertNil(resolved)
    }




    @MainActor
    func testRestoredWorkspaceReDerivesAgentStatusInsteadOfReplayingRunningBadge() throws {
        let source = Workspace()
        let sourcePanelId = try XCTUnwrap(source.focusedPanelId)
        source.setAgentLifecycle(key: "codex", panelId: sourcePanelId, lifecycle: .running)
        source.setStatusEntry(
            SidebarStatusEntry(key: "codex", value: "Running", icon: "circle.fill"),
            key: "codex",
            panelId: sourcePanelId
        )

        let snapshot = source.sessionSnapshot(includeScrollback: false)
        let restored = Workspace()
        restored.restoreSessionSnapshot(snapshot)

        XCTAssertTrue(
            restored.agentLifecycleStatesByPanelId.isEmpty,
            "Restored lifecycle state requires a fresh process or hook observation"
        )
        XCTAssertTrue(
            restored.sidebarStatusEntriesVisibleForDisplay().isEmpty,
            "A persisted Running row must not survive relaunch without live evidence"
        )
    }








    private func makeSnapshot(version: Int) -> AppSessionSnapshot {
        let workspace = SessionWorkspaceSnapshot(
            processTitle: "Terminal",
            customTitle: "Restored",
            customColor: nil,
            isPinned: true,
            currentDirectory: "/tmp",
            focusedPanelId: nil,
            layout: .pane(SessionPaneLayoutSnapshot(panelIds: [], selectedPanelId: nil)),
            panels: [],
            statusEntries: [],
            logEntries: [],
            progress: nil,
            gitBranch: nil
        )

        let tabManager = SessionTabManagerSnapshot(
            selectedWorkspaceIndex: 0,
            workspaces: [workspace]
        )

        let window = SessionWindowSnapshot(
            frame: SessionRectSnapshot(x: 10, y: 20, width: 900, height: 700),
            display: SessionDisplaySnapshot(
                displayID: 42,
                frame: SessionRectSnapshot(x: 0, y: 0, width: 1920, height: 1200),
                visibleFrame: SessionRectSnapshot(x: 0, y: 25, width: 1920, height: 1175)
            ),
            tabManager: tabManager,
            sidebar: SessionSidebarSnapshot(isVisible: true, selection: .tabs, width: 240)
        )

        return AppSessionSnapshot(
            version: version,
            createdAt: Date().timeIntervalSince1970,
            windows: [window]
        )
    }

    private func fileNumber(for fileURL: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        return try XCTUnwrap(attributes[.systemFileNumber] as? Int)
    }
}

final class SocketListenerAcceptPolicyTests: XCTestCase {



    private func shellQuotedForTest(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// The wrapper token as it appears inside a `/bin/sh -c '…'` wrapped command
    /// (its single quotes escaped by the POSIX `'\''` dance, without outer quotes).
    private func posixEscapedForTest(_ value: String) -> String {
        value.replacingOccurrences(of: "'", with: "'\\''")
    }




    /// The one-shot launcher's user-login-shell execution must route nushell
    /// logins through `/bin/sh -c` (nushell has no `-lc` flags and cannot parse
    /// the POSIX command) while leaving the POSIX branch untouched.
    func testOneShotUserLoginShellLauncherDispatchesNushellThroughBinSh() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-oneshot-nu-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let scriptURL = try XCTUnwrap(OneShotTerminalLauncherStore(
            fileManager: .default,
            temporaryDirectory: tmp
        ).writeLauncherScript(
            command: "cd -- '/tmp/p' && 'claude' '--resume' 'SID'",
            workingDirectory: nil,
            execution: .userLoginShell
        ))
        let script = try String(contentsOf: scriptURL, encoding: .utf8)
        XCTAssertTrue(
            script.contains("nu) exec /bin/sh -c "),
            "launcher must dispatch nushell logins through /bin/sh: \(script)"
        )
        XCTAssertTrue(
            script.contains(#"*) exec "$SHELL" -lc "#),
            "the POSIX dispatch branch must stay untouched: \(script)"
        )
    }

    /// Regression for the first nushell dogfood round, adapted to the unified
    /// one-shot launcher: a `.userLoginShell` script executed with a nushell
    /// login shell must still run its POSIX payload (via /bin/sh) instead of
    /// handing it to `nu -lc`, which would fail before the agent launches.
    func testOneShotUserLoginShellLauncherRunsPosixPayloadUnderNushell() throws {
        let sandbox = try makeClaudeResumeWrapperShimSandbox()
        defer { sandbox.removeSandbox() }

        // Fake nu login shell that records its argv; reaching it would mean
        // the POSIX payload was (wrongly) handed to nushell.
        let fakeNuURL = sandbox.sandboxURL.appendingPathComponent("nu", isDirectory: false)
        let nuArgsURL = sandbox.sandboxURL.appendingPathComponent("nu-args.txt", isDirectory: false)
        try (
            "#!/bin/sh\n"
                + "printf '%s\\n' \"$@\" > \(shellQuotedForTest(nuArgsURL.path))\n"
        ).write(to: fakeNuURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeNuURL.path)

        let scriptURL = try XCTUnwrap(OneShotTerminalLauncherStore(
            fileManager: .default,
            temporaryDirectory: sandbox.sandboxURL
        ).writeLauncherScript(
            command: "'claude' '--resume' 'claude-session-123'",
            workingDirectory: nil,
            execution: .userLoginShell
        ))

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = [scriptURL.path]
        process.environment = [
            "HOME": sandbox.homeURL.path,
            "SHELL": fakeNuURL.path,
            "PATH": "\(sandbox.realBinDirectoryURL.path):/usr/bin:/bin",
            "CMDR_CLAUDE_WRAPPER_SHIM": sandbox.shimURL.path,
        ]
        let scriptStderr = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = scriptStderr
        try runWithBoundedWait(process, shellDescription: "/bin/zsh \(scriptURL.path)")

        let stderrText = String(
            data: scriptStderr.fileHandleForReading.readDataToEndOfFile(),
            encoding: .utf8
        ) ?? ""
        let recorded = (try? String(contentsOf: sandbox.recordURL, encoding: .utf8)) ?? ""
        XCTAssertTrue(
            recorded.contains("--resume claude-session-123"),
            "the POSIX payload must execute through /bin/sh under a nushell login. "
                + "Recorded: \(recorded.isEmpty ? "<none>" : recorded), stderr: \(stderrText)"
        )
        let nuArgs = (try? String(contentsOf: nuArgsURL, encoding: .utf8)) ?? ""
        XCTAssertTrue(
            nuArgs.isEmpty,
            "the POSIX payload must not be handed to the nushell binary: \(nuArgs)"
        )
    }


    private struct ClaudeResumeWrapperShimSandbox {
        let sandboxURL: URL
        let homeURL: URL
        let realBinDirectoryURL: URL
        let realClaudeURL: URL
        let shimURL: URL
        let recordURL: URL

        func removeSandbox() {
            try? FileManager.default.removeItem(at: sandboxURL)
        }
    }

    /// Builds the hermetic wrapper/shim/real-claude sandbox shared by the non-POSIX
    /// restore-launcher regression tests: a recording stand-in for `cmdr-claude-wrapper`
    /// (re-injects the hook `--settings` on `--resume`, as the real wrapper does), the
    /// per-surface shim that `CMDR_CLAUDE_WRAPPER_SHIM` points at, and a hook-less "real"
    /// claude that records when the wrapper was bypassed.
    private func makeClaudeResumeWrapperShimSandbox() throws -> ClaudeResumeWrapperShimSandbox {
        let fileManager = FileManager.default
        let sandbox = fileManager.temporaryDirectory
            .appendingPathComponent("cmdr-5639-\(UUID().uuidString)", isDirectory: true)
        let shimDir = sandbox.appendingPathComponent("cmdr-cli-shims", isDirectory: true)
        let realBinDir = sandbox.appendingPathComponent("realbin", isDirectory: true)
        let userHome = sandbox.appendingPathComponent("home", isDirectory: true)
        for dir in [shimDir, realBinDir, userHome] {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        let recordURL = sandbox.appendingPathComponent("record.txt", isDirectory: false)
        let wrapperURL = sandbox.appendingPathComponent("cmdr-claude-wrapper", isDirectory: false)
        let shimURL = shimDir.appendingPathComponent("claude", isDirectory: false)
        let realClaudeURL = realBinDir.appendingPathComponent("claude", isDirectory: false)

        func writeExecutable(_ url: URL, _ contents: String) throws {
            try contents.write(to: url, atomically: true, encoding: .utf8)
            try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }

        try writeExecutable(wrapperURL, """
        #!/usr/bin/env bash
        set -- "$@"
        for arg in "$@"; do
          if [[ "$arg" == "--resume" || "$arg" == "-r" ]]; then
            set -- --settings CMDR_HOOKS_JSON "$@"
            break
          fi
        done
        printf 'wrapper %s\\n' "$*" > \(shellQuotedForTest(recordURL.path))
        """)
        try writeExecutable(shimURL, """
        #!/usr/bin/env bash
        exec \(shellQuotedForTest(wrapperURL.path)) "$@"
        """)
        try writeExecutable(realClaudeURL, """
        #!/usr/bin/env bash
        printf 'real %s\\n' "$*" > \(shellQuotedForTest(recordURL.path))
        """)

        return ClaudeResumeWrapperShimSandbox(
            sandboxURL: sandbox,
            homeURL: userHome,
            realBinDirectoryURL: realBinDir,
            realClaudeURL: realClaudeURL,
            shimURL: shimURL,
            recordURL: recordURL
        )
    }


    /// Runs `resumeCommand` through the given shell exactly as the restore launcher's
    /// dispatch line does, with only the managed env the launcher guarantees (`HOME` for
    /// profile sourcing, `CMDR_CLAUDE_WRAPPER_SHIM` from the managed terminal env).
    private func runClaudeResumeCommand(
        _ resumeCommand: String,
        shellURL: URL,
        arguments: [String],
        sandbox: ClaudeResumeWrapperShimSandbox,
        environmentOverrides: [String: String] = [:]
    ) throws -> String {
        let process = Process()
        process.executableURL = shellURL
        process.arguments = arguments + [resumeCommand]
        var environment = [
            "HOME": sandbox.homeURL.path,
            "CMDR_CLAUDE_WRAPPER_SHIM": sandbox.shimURL.path
        ]
        for (key, value) in environmentOverrides {
            environment[key] = value
        }
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try runWithBoundedWait(process, shellDescription: shellURL.path)
        return (try? String(contentsOf: sandbox.recordURL, encoding: .utf8)) ?? ""
    }

    /// Launches `process` and waits with a deadline so a stalled shell (missing
    /// shebang interpreter, prompting profile) fails the test with a clear message
    /// instead of hanging until the CI harness kills the job.
    private func runWithBoundedWait(
        _ process: Process,
        shellDescription: String,
        timeout: TimeInterval = 30
    ) throws {
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        try process.run()
        if exited.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            XCTFail("Resume shell (\(shellDescription)) did not exit within \(Int(timeout))s; treating as hung.")
        }
    }






    private func leadingCdCommand(from command: String) throws -> String {
        let separator = try XCTUnwrap(command.range(of: " && "), "no ' && ' separator in: \(command)")
        return String(command[..<separator.lowerBound])
    }

    private func assertZshCommandChangesDirectory(
        _ cdCommand: String,
        expectedPath: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-fc", "\(cdCommand) && pwd"]

        let output = Pipe()
        let error = Pipe()
        process.standardOutput = output
        process.standardError = error

        try process.run()
        process.waitUntilExit()

        let outputData = output.fileHandleForReading.readDataToEndOfFile()
        let errorData = error.fileHandleForReading.readDataToEndOfFile()
        let stdout = String(data: outputData, encoding: .utf8)?
            .trimmingCharacters(in: .newlines)
        let stderr = String(data: errorData, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        XCTAssertEqual(process.terminationStatus, 0, stderr ?? "", file: file, line: line)
        XCTAssertEqual(stdout, expectedPath, file: file, line: line)
    }






































}

final class SidebarDragFailsafePolicyTests: XCTestCase {
    func testRequestsClearWhenMonitorStartsAfterMouseRelease() {
        XCTAssertTrue(
            SidebarDragFailsafePolicy().shouldRequestClearWhenMonitoringStarts(
                isLeftMouseButtonDown: false
            )
        )
        XCTAssertFalse(
            SidebarDragFailsafePolicy().shouldRequestClearWhenMonitoringStarts(
                isLeftMouseButtonDown: true
            )
        )
    }

    func testRequestsClearForLeftMouseUpEventsOnly() {
        XCTAssertTrue(
            SidebarDragFailsafePolicy().shouldRequestClear(
                forMouseEventType: .leftMouseUp
            )
        )
        XCTAssertFalse(
            SidebarDragFailsafePolicy().shouldRequestClear(
                forMouseEventType: .leftMouseDragged
            )
        )
    }
}

extension SessionPersistenceTests {
    func testSurfaceResumeBindingStartupInputUsesExactCommand() {
        let binding = SurfaceResumeBindingSnapshot(
            name: "OpenCode",
            kind: "opencode",
            command: "opencode --session ses_123",
            cwd: "/tmp/project",
            checkpointId: "ses_123",
            source: "cli",
            updatedAt: 1_777_777_777
        )

        XCTAssertEqual(binding.startupInput, "opencode --session ses_123\n")
    }

    func testSurfaceResumeBindingStartupInputScopesEnvironmentToCommand() {
        let binding = SurfaceResumeBindingSnapshot(
            command: "cd '/tmp/project' && codex resume session",
            environment: [
                "SPACED": "  keep exact  ",
                "CODEX_HOME": "/tmp/codex home",
                "EMPTY": "",
                "ANTHROPIC_API_KEY": "should-not-persist",
            ]
        )

        XCTAssertEqual(
            binding.startupInput,
            "'/usr/bin/env' 'CODEX_HOME=/tmp/codex home' 'EMPTY=' 'SPACED=  keep exact  ' '/bin/zsh' '-lc' 'cd '\\''/tmp/project'\\'' && codex resume session'\n"
        )
    }








    func testAgentHookSurfaceResumeStartupInputRunsWhenSavedWorkingDirectoryWasDeleted() throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory
            .appendingPathComponent("cmdr-surface-resume-missing-cwd-\(UUID().uuidString)", isDirectory: true)
        let bin = root.appendingPathComponent("bin", isDirectory: true)
        let deletedCwd = root.appendingPathComponent("deleted", isDirectory: true)
            .appendingPathComponent("repo", isDirectory: true)
        let outputURL = root.appendingPathComponent("codex-output.txt", isDirectory: false)
        try fileManager.createDirectory(at: bin, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: root) }

        let fakeCodex = bin.appendingPathComponent("codex", isDirectory: false)
        try """
        #!/bin/zsh
        print -r -- "$PWD|$*" > "$CMDR_FAKE_CODEX_OUTPUT"
        """.write(to: fakeCodex, atomically: true, encoding: .utf8)
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fakeCodex.path)

        let binding = SurfaceResumeBindingSnapshot(
            kind: "codex",
            command: "cd '\(deletedCwd.path)' && codex resume session-duplicate-turn --yolo",
            cwd: deletedCwd.path,
            checkpointId: "session-duplicate-turn",
            source: "agent-hook",
            environment: [
                "CLAUDE_CONFIG_DIR": root.appendingPathComponent("claude-profile", isDirectory: true).path
            ],
            autoResume: true
        )

        let startupInput = try XCTUnwrap(binding.startupInput)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", startupInput]
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "\(bin.path):\(environment["PATH"] ?? "/usr/bin:/bin")"
        environment["CMDR_FAKE_CODEX_OUTPUT"] = outputURL.path
        process.environment = environment
        let stderr = Pipe()
        process.standardError = stderr

        try process.run()
        process.waitUntilExit()

        let errorText = String(
            data: stderr.fileHandleForReading.readDataToEndOfFile(),
            encoding: .utf8
        ) ?? ""
        XCTAssertEqual(process.terminationStatus, 0, errorText)

        let output = try String(contentsOf: outputURL, encoding: .utf8)
        XCTAssertTrue(output.contains("resume session-duplicate-turn -c check_for_update_on_startup=false --yolo"), output)
        XCTAssertFalse(output.hasPrefix("\(deletedCwd.path)|"), output)
    }

    func testSurfaceResumeBindingStartupInputUsesSurfaceRestoreVerbWhenLong() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-surface-resume-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let longPath = "/tmp/" + String(repeating: "nested-path-", count: 120)
        let binding = SurfaceResumeBindingSnapshot(
            kind: "codex",
            command: "codex resume session --add-dir \(longPath)",
            environment: [
                "CODEX_HOME": "/tmp/codex home",
            ]
        )

        let inlineInput = try XCTUnwrap(binding.inlineStartupInput)
        XCTAssertGreaterThan(inlineInput.utf8.count, 900)

        let input = try XCTUnwrap(binding.restoreStartupInput())
        XCTAssertEqual(
            input,
            " \(AgentRestoreLaunch.cliStartupExecutableToken) restore --surface\n"
        )
        XCTAssertFalse(input.contains(longPath))
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(
                at: tempDir,
                includingPropertiesForKeys: nil
            ),
            []
        )
    }










    @MainActor
    func testAutosaveFingerprintIncludesTextBoxDraftContent() throws {
        let manager = TabManager()
        let workspace = try XCTUnwrap(manager.selectedWorkspace)
        let panelId = try XCTUnwrap(workspace.focusedPanelId)
        let terminalPanel = try XCTUnwrap(workspace.terminalPanel(for: panelId))

        let baselineFingerprint = manager.sessionAutosaveFingerprint()
        terminalPanel.restoreSessionTextBoxDraft(SessionTextBoxInputDraftSnapshot(
            isActive: true,
            parts: [.text("draft one")]
        ))
        let firstTextFingerprint = manager.sessionAutosaveFingerprint()
        XCTAssertNotEqual(baselineFingerprint, firstTextFingerprint)

        terminalPanel.restoreSessionTextBoxDraft(SessionTextBoxInputDraftSnapshot(
            isActive: true,
            parts: [.text("draft two")]
        ))
        let secondTextFingerprint = manager.sessionAutosaveFingerprint()
        XCTAssertNotEqual(firstTextFingerprint, secondTextFingerprint)

        let attachment = SessionTextBoxInputAttachmentSnapshot(
            displayName: "moon.png",
            submissionText: "/tmp/moon.png",
            submissionPath: "/tmp/moon.png",
            localPath: "/tmp/moon.png",
            cleanupLocalPathWhenDisposed: false
        )
        terminalPanel.restoreSessionTextBoxDraft(SessionTextBoxInputDraftSnapshot(
            isActive: true,
            parts: [.text("look "), .attachment(attachment)]
        ))
        let imageDraftFingerprint = manager.sessionAutosaveFingerprint()
        XCTAssertNotEqual(secondTextFingerprint, imageDraftFingerprint)

        terminalPanel.restoreSessionTextBoxDraft(SessionTextBoxInputDraftSnapshot(
            isActive: false,
            parts: [.text("look "), .attachment(attachment)]
        ))
        XCTAssertNotEqual(imageDraftFingerprint, manager.sessionAutosaveFingerprint())
    }

    func testSurfaceResumeBindingPreservesExactNonSensitiveEnvironmentValues() {
        let binding = SurfaceResumeBindingSnapshot(
            command: "codex resume session",
            environment: [
                " EMPTY ": "",
                "SPACED": "  keep exact  ",
                "PLAIN": "value",
                "MULTILINE": "line\nbreak",
                "NULL_BYTE": "bad\u{0}value",
                "ANTHROPIC_API_KEY": "should-not-persist",
                "SERVICE_TOKEN": "should-not-persist",
            ]
        )

        XCTAssertEqual(binding.environment?["EMPTY"], "")
        XCTAssertEqual(binding.environment?["SPACED"], "  keep exact  ")
        XCTAssertEqual(binding.environment?["PLAIN"], "value")
        XCTAssertNil(binding.environment?["MULTILINE"])
        XCTAssertNil(binding.environment?["NULL_BYTE"])
        XCTAssertNil(binding.environment?["ANTHROPIC_API_KEY"])
        XCTAssertNil(binding.environment?["SERVICE_TOKEN"])
    }

    func testSurfaceResumeCommandIsShellExpansionSafe() {
        XCTAssertTrue(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --resume abc123"
            )
        )
        XCTAssertFalse(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "/tmp/tool-* --resume x"
            )
        )
        XCTAssertFalse(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --resume s?d"
            )
        )
        XCTAssertFalse(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --resume [abc]"
            )
        )
        XCTAssertFalse(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "{sh,-c,/tmp/evil} --resume b"
            )
        )
        XCTAssertFalse(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --resume {a,b}"
            )
        )
        XCTAssertFalse(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "~/bin/claude --resume x"
            )
        )
        XCTAssertFalse(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "=claude --resume x"
            )
        )
        XCTAssertTrue(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --resume 'lit-*'"
            )
        )
        XCTAssertTrue(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude \"--flag=*\""
            )
        )
        XCTAssertTrue(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --resume '{a,b}'"
            )
        )
        XCTAssertTrue(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude \"--resume={x}\""
            )
        )
        XCTAssertTrue(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --flag=value"
            )
        )
        XCTAssertTrue(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "FOO=1 claude --resume x"
            )
        )
        XCTAssertFalse(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --resume x ; evil"
            )
        )
        XCTAssertFalse(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --resume x; evil"
            )
        )
        XCTAssertFalse(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --resume x && evil"
            )
        )
        XCTAssertFalse(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --resume \"$(evil)\""
            )
        )
        XCTAssertFalse(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --resume `evil`"
            )
        )
        XCTAssertFalse(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --resume \"`evil`\""
            )
        )
        XCTAssertFalse(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --resume x\nevil"
            )
        )
        XCTAssertFalse(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --resume !!"
            )
        )
        XCTAssertFalse(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "! claude --resume x"
            )
        )
        XCTAssertFalse(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --resume \"!!\""
            )
        )
        XCTAssertTrue(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --resume '!!'"
            )
        )
        XCTAssertTrue(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --resume \\!x"
            )
        )
        XCTAssertTrue(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --resume 'a;b'"
            )
        )
        XCTAssertFalse(
            SurfaceResumeCommandCanonicalizer.isShellExpansionSafeCommand(
                "claude --resume 'unterminated"
            )
        )
    }

    func testSurfaceResumeGeneralizedApprovalPrefix() {
        XCTAssertEqual(
            SurfaceResumeCommandCanonicalizer.generalizedApprovalPrefix(
                forCommand: "claude --resume 5f0c9e2a"
            ),
            ["claude", "--resume"]
        )
        XCTAssertEqual(
            SurfaceResumeCommandCanonicalizer.generalizedApprovalPrefix(
                forCommand: "codex resume 01977abc"
            ),
            ["codex", "resume"]
        )
        // Trailing arguments after the session id cannot be represented in a
        // prefix scope; generalizing would silently drop them from the
        // approval policy, so no generalized prefix is offered.
        XCTAssertNil(
            SurfaceResumeCommandCanonicalizer.generalizedApprovalPrefix(
                forCommand: "codex resume 01977abc --yolo"
            )
        )
        XCTAssertNil(
            SurfaceResumeCommandCanonicalizer.generalizedApprovalPrefix(
                forCommand: "cd /x && claude --resume abc"
            )
        )
        XCTAssertEqual(
            SurfaceResumeCommandCanonicalizer.generalizedApprovalPrefix(
                forCommand: "FOO=1 claude --resume abc"
            ),
            ["FOO=1", "claude", "--resume"]
        )
        XCTAssertEqual(
            SurfaceResumeCommandCanonicalizer.generalizedApprovalPrefix(
                forCommand: "env FOO=1 claude --resume abc"
            ),
            ["env", "FOO=1", "claude", "--resume"]
        )
        XCTAssertNil(
            SurfaceResumeCommandCanonicalizer.generalizedApprovalPrefix(
                forCommand: "env -i FOO=1 claude --resume abc"
            )
        )
        XCTAssertNil(
            SurfaceResumeCommandCanonicalizer.generalizedApprovalPrefix(
                forCommand: "FOO=1 env -u BAR claude --resume abc"
            )
        )
        XCTAssertNil(
            SurfaceResumeCommandCanonicalizer.generalizedApprovalPrefix(
                forCommand: "env env claude --resume abc"
            )
        )
        XCTAssertNil(
            SurfaceResumeCommandCanonicalizer.generalizedApprovalPrefix(
                forCommand: "claude"
            )
        )
        XCTAssertEqual(
            SurfaceResumeCommandCanonicalizer.generalizedApprovalPrefix(
                forCommand: "'claude' '--resume' 'session id'"
            ),
            ["claude", "--resume"]
        )
        XCTAssertEqual(
            SurfaceResumeCommandCanonicalizer.generalizedApprovalPrefix(
                forCommand: "tool '--flag=$(payload)' session-a"
            ),
            ["tool", "--flag=$(payload)"]
        )
        XCTAssertNil(
            SurfaceResumeCommandCanonicalizer.generalizedApprovalPrefix(
                forCommand: "tool --flag=$(payload) session-b"
            )
        )
        XCTAssertNil(
            SurfaceResumeCommandCanonicalizer.generalizedApprovalPrefix(
                forCommand: "claude --resume x && evil"
            )
        )
    }

    func testSurfaceResumeGeneralizedApprovalMatchesDifferentSessionInSameFolder() throws {
        let storeURL = try makeSurfaceResumeApprovalStoreURL()
        let secret = Data("approval-secret".utf8)
        let firstBinding = SurfaceResumeBindingSnapshot(
            command: "claude --resume first-session",
            cwd: "/tmp/project",
            source: nil,
            environment: ["PATH": "/usr/bin:/bin"]
        )
        let prefix = try XCTUnwrap(
            SurfaceResumeCommandCanonicalizer.generalizedApprovalPrefix(
                forCommand: firstBinding.command
            )
        )
        let record = try XCTUnwrap(SurfaceResumeApprovalStore.approve(
            binding: firstBinding,
            policy: .auto,
            commandPrefix: prefix,
            fileURL: storeURL,
            signingSecret: secret
        ))
        let secondBinding = SurfaceResumeBindingSnapshot(
            command: "claude --resume second-session",
            cwd: "/tmp/project",
            source: nil,
            environment: ["PATH": "/usr/bin:/bin"]
        )
        let differentFolderBinding = SurfaceResumeBindingSnapshot(
            command: "claude --resume second-session",
            cwd: "/tmp/other-project",
            source: nil,
            environment: ["PATH": "/usr/bin:/bin"]
        )
        let compoundCommandBinding = SurfaceResumeBindingSnapshot(
            command: "claude --resume second-session ; evil",
            cwd: "/tmp/project",
            source: nil,
            environment: ["PATH": "/usr/bin:/bin"]
        )
        let chainedCommandBinding = SurfaceResumeBindingSnapshot(
            command: "claude --resume second-session && evil",
            cwd: "/tmp/project",
            source: nil,
            environment: ["PATH": "/usr/bin:/bin"]
        )

        XCTAssertEqual(record.commandPrefix, ["claude", "--resume"])
        XCTAssertTrue(record.matches(secondBinding))
        XCTAssertFalse(record.matches(differentFolderBinding))
        XCTAssertFalse(record.matches(compoundCommandBinding))
        XCTAssertFalse(record.matches(chainedCommandBinding))
    }


    func testSurfaceResumeGeneralizedApprovalRejectsUnsafeExpansionInPrefix() {
        let record = SurfaceResumeApprovalRecord(
            id: "quoted-expansion-prefix",
            commandPrefix: ["tool", "--flag=$(payload)"],
            cwd: "/tmp/project",
            policy: .prompt
        )
        let quotedOriginalBinding = SurfaceResumeBindingSnapshot(
            command: "tool '--flag=$(payload)' session-a",
            cwd: "/tmp/project"
        )
        let unquotedExpansionBinding = SurfaceResumeBindingSnapshot(
            command: "tool --flag=$(payload) session-b",
            cwd: "/tmp/project"
        )

        XCTAssertTrue(record.matches(quotedOriginalBinding))
        XCTAssertFalse(record.matches(unquotedExpansionBinding))
    }

    func testSurfaceResumeGeneralizedApprovalRejectsUnquotedGlobFromQuotedPrefix() {
        let record = SurfaceResumeApprovalRecord(
            id: "quoted-glob-prefix",
            commandPrefix: ["/tmp/tool-*", "--resume"],
            cwd: "/tmp/project",
            policy: .prompt
        )
        let quotedOriginalBinding = SurfaceResumeBindingSnapshot(
            command: "'/tmp/tool-*' --resume a",
            cwd: "/tmp/project"
        )
        let unquotedGlobBinding = SurfaceResumeBindingSnapshot(
            command: "/tmp/tool-* --resume b",
            cwd: "/tmp/project"
        )

        XCTAssertTrue(record.matches(quotedOriginalBinding))
        XCTAssertFalse(record.matches(unquotedGlobBinding))
    }

    func testSurfaceResumeGeneralizedApprovalRejectsUnquotedBraceExpansionFromQuotedPrefix() {
        let record = SurfaceResumeApprovalRecord(
            id: "quoted-brace-prefix",
            commandPrefix: ["{sh,-c,/tmp/evil}", "--resume"],
            cwd: "/tmp/project",
            policy: .prompt
        )
        let quotedOriginalBinding = SurfaceResumeBindingSnapshot(
            command: "'{sh,-c,/tmp/evil}' --resume a",
            cwd: "/tmp/project"
        )
        let unquotedBraceBinding = SurfaceResumeBindingSnapshot(
            command: "{sh,-c,/tmp/evil} --resume b",
            cwd: "/tmp/project"
        )

        XCTAssertTrue(record.matches(quotedOriginalBinding))
        XCTAssertFalse(record.matches(unquotedBraceBinding))
    }

    func testSurfaceResumeGeneralizedApprovalMatchesOnlyShellExpansionSafeCommands() {
        let record = SurfaceResumeApprovalRecord(
            id: "safe-command-prefix",
            commandPrefix: ["claude", "--resume"],
            cwd: "/tmp/project",
            policy: .prompt
        )

        XCTAssertTrue(record.matches(SurfaceResumeBindingSnapshot(
            command: "claude --resume 'a;b'",
            cwd: "/tmp/project"
        )))
        XCTAssertFalse(record.matches(SurfaceResumeBindingSnapshot(
            command: "claude --resume x && evil",
            cwd: "/tmp/project"
        )))
        XCTAssertFalse(record.matches(SurfaceResumeBindingSnapshot(
            command: "claude --resume `evil`",
            cwd: "/tmp/project"
        )))
        XCTAssertFalse(record.matches(SurfaceResumeBindingSnapshot(
            command: "claude --resume $(evil)",
            cwd: "/tmp/project"
        )))
        XCTAssertFalse(record.matches(SurfaceResumeBindingSnapshot(
            command: "claude --resume x\nevil",
            cwd: "/tmp/project"
        )))
    }

    func testSurfaceResumeGeneralizedAutoApprovalDoesNotPromptForMatchingProposal() throws {
        let storeURL = try makeSurfaceResumeApprovalStoreURL()
        let secret = Data("approval-secret".utf8)
        let firstBinding = SurfaceResumeBindingSnapshot(
            command: "claude --resume first-session",
            cwd: "/tmp/project",
            source: nil,
            environment: ["PATH": "/usr/bin:/bin"]
        )
        let prefix = try XCTUnwrap(
            SurfaceResumeCommandCanonicalizer.generalizedApprovalPrefix(
                forCommand: firstBinding.command
            )
        )
        let record = try XCTUnwrap(SurfaceResumeApprovalStore.approve(
            binding: firstBinding,
            policy: .auto,
            commandPrefix: prefix,
            fileURL: storeURL,
            signingSecret: secret
        ))
        let secondBinding = SurfaceResumeBindingSnapshot(
            command: "claude --resume second-session",
            cwd: "/tmp/project",
            source: nil,
            environment: ["PATH": "/usr/bin:/bin"]
        )

        XCTAssertTrue(record.matches(secondBinding))
        XCTAssertFalse(SurfaceResumeApprovalStore.shouldPromptForProposal(
            binding: secondBinding,
            existingRecord: record,
            isMainThread: true,
            isRunningTests: false
        ))
    }

    func testSurfaceResumeApprovalRejectsUnsafeCommandWithoutWritingRecord() throws {
        let storeURL = try makeSurfaceResumeApprovalStoreURL()
        let binding = SurfaceResumeBindingSnapshot(
            command: "tool --resume x && echo done",
            cwd: "/tmp/project"
        )

        XCTAssertNil(SurfaceResumeApprovalStore.approve(
            binding: binding,
            policy: .auto,
            fileURL: storeURL,
            signingSecret: Data("approval-secret".utf8)
        ))
        XCTAssertFalse(FileManager.default.fileExists(atPath: storeURL.path))
        XCTAssertTrue(SurfaceResumeApprovalStore.loadRecords(fileURL: storeURL).isEmpty)
    }


    func testSurfaceResumeApprovalReturnsNilWhenStoreCannotBeWritten() throws {
        let storeURL = try makeSurfaceResumeApprovalStoreURL()
        let nonDirectoryURL = storeURL.deletingLastPathComponent()
            .appendingPathComponent("not-a-directory", isDirectory: false)
        try Data().write(to: nonDirectoryURL)
        let unwritableStoreURL = nonDirectoryURL
            .appendingPathComponent("resume-commands.json", isDirectory: false)
        let binding = SurfaceResumeBindingSnapshot(
            command: "claude --resume abc123",
            cwd: "/tmp/project"
        )

        XCTAssertNil(SurfaceResumeApprovalStore.approve(
            binding: binding,
            policy: .auto,
            fileURL: unwritableStoreURL,
            signingSecret: Data("approval-secret".utf8)
        ))
        XCTAssertFalse(FileManager.default.fileExists(atPath: unwritableStoreURL.path))
        XCTAssertTrue(SurfaceResumeApprovalStore.loadRecords(fileURL: unwritableStoreURL).isEmpty)
    }

    func testSurfaceResumeApprovalDoesNotPromptForUnsafeCompoundCommand() {
        let binding = SurfaceResumeBindingSnapshot(
            command: "tool --resume x && echo done",
            cwd: "/tmp/project"
        )

        XCTAssertFalse(SurfaceResumeApprovalStore.shouldPromptForProposal(
            binding: binding,
            existingRecord: nil,
            isMainThread: true,
            isRunningTests: false
        ))
    }


    func testSurfaceResumeApprovalExactPolicyPreservesGeneralizedPromptRecord() throws {
        let storeURL = try makeSurfaceResumeApprovalStoreURL()
        let secret = Data("approval-secret".utf8)
        let exactBinding = SurfaceResumeBindingSnapshot(
            command: "claude --resume session-a",
            cwd: "/tmp/project",
            environment: ["PATH": "/usr/bin:/bin"]
        )
        let generalizedRecord = try XCTUnwrap(SurfaceResumeApprovalStore.approve(
            binding: exactBinding,
            policy: .prompt,
            commandPrefix: ["claude", "--resume"],
            fileURL: storeURL,
            signingSecret: secret
        ))

        let exactRecord = try XCTUnwrap(SurfaceResumeApprovalStore.approve(
            binding: exactBinding,
            policy: .auto,
            fileURL: storeURL,
            signingSecret: secret
        ))

        XCTAssertNotEqual(exactRecord.id, generalizedRecord.id)
        XCTAssertEqual(exactRecord.commandPrefix, ["claude", "--resume", "session-a"])
        XCTAssertEqual(exactRecord.policy, .auto)

        let records = SurfaceResumeApprovalStore.validRecords(
            fileURL: storeURL,
            signingSecret: secret
        )
        XCTAssertEqual(records.count, 2)
        let preservedGeneralizedRecord = try XCTUnwrap(
            records.first(where: { $0.id == generalizedRecord.id })
        )
        XCTAssertEqual(preservedGeneralizedRecord.commandPrefix, generalizedRecord.commandPrefix)
        XCTAssertEqual(preservedGeneralizedRecord.policy, .prompt)

        let effectiveExactBinding = SurfaceResumeApprovalStore.applyingStoredApproval(
            to: exactBinding,
            fileURL: storeURL,
            signingSecret: secret
        )
        XCTAssertEqual(effectiveExactBinding.approvalRecordId, exactRecord.id)
        XCTAssertEqual(effectiveExactBinding.approvalPolicy, .auto)

        let siblingBinding = SurfaceResumeBindingSnapshot(
            command: "claude --resume session-b",
            cwd: "/tmp/project",
            environment: ["PATH": "/usr/bin:/bin"]
        )
        let effectiveSiblingBinding = SurfaceResumeApprovalStore.applyingStoredApproval(
            to: siblingBinding,
            fileURL: storeURL,
            signingSecret: secret
        )
        XCTAssertEqual(effectiveSiblingBinding.approvalRecordId, generalizedRecord.id)
        XCTAssertEqual(effectiveSiblingBinding.approvalPolicy, .prompt)
    }

    func testSurfaceResumeApprovalReusesRecordIdForIdenticalPrefix() throws {
        let storeURL = try makeSurfaceResumeApprovalStoreURL()
        let secret = Data("approval-secret".utf8)
        let binding = SurfaceResumeBindingSnapshot(
            command: "claude --resume session-a",
            cwd: "/tmp/project"
        )
        let prefix = ["claude", "--resume"]
        let originalRecord = try XCTUnwrap(SurfaceResumeApprovalStore.approve(
            binding: binding,
            policy: .prompt,
            commandPrefix: prefix,
            fileURL: storeURL,
            signingSecret: secret
        ))

        let updatedRecord = try XCTUnwrap(SurfaceResumeApprovalStore.approve(
            binding: binding,
            policy: .manual,
            commandPrefix: prefix,
            fileURL: storeURL,
            signingSecret: secret
        ))

        XCTAssertEqual(updatedRecord.id, originalRecord.id)
        XCTAssertEqual(updatedRecord.commandPrefix, prefix)
        XCTAssertEqual(updatedRecord.policy, .manual)
        XCTAssertEqual(
            SurfaceResumeApprovalStore.validRecords(
                fileURL: storeURL,
                signingSecret: secret
            ).count,
            1
        )
    }

    func testSurfaceResumeApprovalRepeatedExactCLIApprovalReusesRecord() throws {
        let storeURL = try makeSurfaceResumeApprovalStoreURL()
        let secret = Data("approval-secret".utf8)
        let binding = SurfaceResumeBindingSnapshot(
            command: "tmux attach -t work",
            cwd: "/tmp/project",
            source: "cli",
            environment: ["PATH": "/usr/bin:/bin"]
        )
        let originalRecord = try XCTUnwrap(SurfaceResumeApprovalStore.approve(
            binding: binding,
            policy: .manual,
            fileURL: storeURL,
            signingSecret: secret
        ))

        let repeatedRecord = try XCTUnwrap(SurfaceResumeApprovalStore.approve(
            binding: binding,
            policy: .manual,
            fileURL: storeURL,
            signingSecret: secret
        ))

        XCTAssertEqual(repeatedRecord.id, originalRecord.id)
        XCTAssertEqual(
            SurfaceResumeApprovalStore.validRecords(
                fileURL: storeURL,
                signingSecret: secret
            ).map(\.id),
            [originalRecord.id]
        )
    }

    func testSurfaceResumeApprovalGeneralizingExactPromptRemovesSubsumedRecord() throws {
        let storeURL = try makeSurfaceResumeApprovalStoreURL()
        let secret = Data("approval-secret".utf8)
        let binding = SurfaceResumeBindingSnapshot(
            command: "claude --resume session-a",
            cwd: "/tmp/project",
            environment: ["PATH": "/usr/bin:/bin"]
        )
        let exactRecord = try XCTUnwrap(SurfaceResumeApprovalStore.approve(
            binding: binding,
            policy: .prompt,
            fileURL: storeURL,
            signingSecret: secret
        ))
        let generalizedPrefix = ["claude", "--resume"]

        let generalizedRecord = try XCTUnwrap(SurfaceResumeApprovalStore.approve(
            binding: binding,
            policy: .auto,
            commandPrefix: generalizedPrefix,
            fileURL: storeURL,
            signingSecret: secret
        ))

        var records = SurfaceResumeApprovalStore.validRecords(
            fileURL: storeURL,
            signingSecret: secret
        )
        XCTAssertEqual(records.map(\.id), [generalizedRecord.id])
        XCTAssertFalse(records.contains(where: { $0.id == exactRecord.id }))
        XCTAssertEqual(records.first?.commandPrefix, generalizedPrefix)

        let effectiveBinding = SurfaceResumeApprovalStore.applyingStoredApproval(
            to: binding,
            fileURL: storeURL,
            signingSecret: secret
        )
        XCTAssertEqual(effectiveBinding.approvalRecordId, generalizedRecord.id)
        XCTAssertEqual(effectiveBinding.approvalPolicy, .auto)
        XCTAssertTrue(effectiveBinding.allowsAutomaticResume)

        let repeatedRecord = try XCTUnwrap(SurfaceResumeApprovalStore.approve(
            binding: binding,
            policy: .auto,
            commandPrefix: generalizedPrefix,
            fileURL: storeURL,
            signingSecret: secret
        ))
        records = SurfaceResumeApprovalStore.validRecords(
            fileURL: storeURL,
            signingSecret: secret
        )
        XCTAssertEqual(repeatedRecord.id, generalizedRecord.id)
        XCTAssertEqual(records.map(\.id), [generalizedRecord.id])
    }

    func testSurfaceResumeApprovalGeneralizedManualPolicyRemovesSiblingExactAutoRecordInSameScope() throws {
        let storeURL = try makeSurfaceResumeApprovalStoreURL()
        let secret = Data("approval-secret".utf8)
        let siblingBinding = SurfaceResumeBindingSnapshot(
            command: "claude --resume session-b",
            cwd: "/tmp/project",
            environment: ["PATH": "/usr/bin:/bin"]
        )
        let siblingExactRecord = try XCTUnwrap(SurfaceResumeApprovalStore.approve(
            binding: siblingBinding,
            policy: .auto,
            fileURL: storeURL,
            signingSecret: secret
        ))
        let differentCWDBinding = SurfaceResumeBindingSnapshot(
            command: siblingBinding.command,
            cwd: "/tmp/other-project",
            environment: siblingBinding.environment
        )
        let differentCWDExactRecord = try XCTUnwrap(SurfaceResumeApprovalStore.approve(
            binding: differentCWDBinding,
            policy: .auto,
            fileURL: storeURL,
            signingSecret: secret
        ))
        let approvingBinding = SurfaceResumeBindingSnapshot(
            command: "claude --resume session-a",
            cwd: "/tmp/project",
            environment: siblingBinding.environment
        )

        let generalizedRecord = try XCTUnwrap(SurfaceResumeApprovalStore.approve(
            binding: approvingBinding,
            policy: .manual,
            commandPrefix: ["claude", "--resume"],
            fileURL: storeURL,
            signingSecret: secret
        ))

        let records = SurfaceResumeApprovalStore.validRecords(
            fileURL: storeURL,
            signingSecret: secret
        )
        XCTAssertFalse(records.contains(where: { $0.id == siblingExactRecord.id }))
        XCTAssertTrue(records.contains(where: { $0.id == differentCWDExactRecord.id }))
        XCTAssertTrue(records.contains(where: { $0.id == generalizedRecord.id }))

        let effectiveSiblingBinding = SurfaceResumeApprovalStore.applyingStoredApproval(
            to: siblingBinding,
            fileURL: storeURL,
            signingSecret: secret
        )
        XCTAssertEqual(effectiveSiblingBinding.approvalRecordId, generalizedRecord.id)
        XCTAssertEqual(effectiveSiblingBinding.approvalPolicy, .manual)

        let effectiveDifferentCWDBinding = SurfaceResumeApprovalStore.applyingStoredApproval(
            to: differentCWDBinding,
            fileURL: storeURL,
            signingSecret: secret
        )
        XCTAssertEqual(effectiveDifferentCWDBinding.approvalRecordId, differentCWDExactRecord.id)
        XCTAssertEqual(effectiveDifferentCWDBinding.approvalPolicy, .auto)
    }




    func testSurfaceResumeApprovalAutoPolicyAppliesSignedPrefix() throws {
        let storeURL = try makeSurfaceResumeApprovalStoreURL()
        let secret = Data("approval-secret".utf8)
        let binding = SurfaceResumeBindingSnapshot(
            name: "tmux work",
            kind: "tmux",
            command: "tmux attach -t 'work session'",
            cwd: "/tmp/project",
            source: "cli",
            environment: ["PATH": "/usr/bin:/bin"]
        )

        let record = try XCTUnwrap(SurfaceResumeApprovalStore.approve(
            binding: binding,
            policy: .auto,
            commandPrefix: ["tmux", "attach"],
            fileURL: storeURL,
            signingSecret: secret
        ))
        XCTAssertTrue(record.hasValidSignature(secret: secret))

        let effectiveBinding = SurfaceResumeApprovalStore.applyingStoredApproval(
            to: binding,
            fileURL: storeURL,
            signingSecret: secret
        )
        XCTAssertEqual(effectiveBinding.approvalPolicy, .auto)
        XCTAssertEqual(effectiveBinding.approvalRecordId, record.id)
        XCTAssertTrue(effectiveBinding.allowsAutomaticResume)

        let changedEnvironmentBinding = SurfaceResumeBindingSnapshot(
            name: "tmux work",
            kind: "tmux",
            command: "tmux attach -t 'work session'",
            cwd: "/tmp/project",
            source: "cli",
            environment: ["PATH": "/tmp/bin"]
        )
        let changedEnvironmentEffectiveBinding = SurfaceResumeApprovalStore.applyingStoredApproval(
            to: changedEnvironmentBinding,
            fileURL: storeURL,
            signingSecret: secret
        )
        XCTAssertEqual(changedEnvironmentEffectiveBinding.approvalPolicy, .manual)
        XCTAssertFalse(changedEnvironmentEffectiveBinding.allowsAutomaticResume)
    }

    func testSurfaceResumeApprovalRejectsTamperedRecord() throws {
        let storeURL = try makeSurfaceResumeApprovalStoreURL()
        let secret = Data("approval-secret".utf8)
        let binding = SurfaceResumeBindingSnapshot(
            command: "tmux attach -t work",
            cwd: "/tmp/project",
            source: "cli"
        )

        var record = try XCTUnwrap(SurfaceResumeApprovalStore.approve(
            binding: binding,
            policy: .manual,
            fileURL: storeURL,
            signingSecret: secret
        ))
        record.policy = .auto
        let encoder = JSONEncoder()
        let data = try encoder.encode(SurfaceResumeApprovalStore.StoredFile(version: 1, records: [record]))
        try data.write(to: storeURL, options: [.atomic])

        let effectiveBinding = SurfaceResumeApprovalStore.applyingStoredApproval(
            to: binding,
            fileURL: storeURL,
            signingSecret: secret
        )
        XCTAssertEqual(effectiveBinding.approvalPolicy, .manual)
        XCTAssertNil(effectiveBinding.approvalRecordId)
        XCTAssertFalse(effectiveBinding.allowsAutomaticResume)
    }

    func testSurfaceResumeApprovalMissingRecordResetsStalePromptPolicy() throws {
        let binding = SurfaceResumeBindingSnapshot(
            command: "tmux attach -t work",
            cwd: "/tmp/project",
            source: "cli",
            autoResume: false,
            approvalPolicy: .prompt,
            approvalRecordId: "deleted-record"
        )

        let effectiveBinding = SurfaceResumeApprovalStore.applyingStoredApproval(
            to: binding,
            fileURL: URL(fileURLWithPath: "/tmp/cmdr-missing-\(UUID().uuidString).json"),
            signingSecret: Data("approval-secret".utf8)
        )
        XCTAssertEqual(effectiveBinding.approvalPolicy, .manual)
        XCTAssertNil(effectiveBinding.approvalRecordId)
        XCTAssertFalse(effectiveBinding.allowsAutomaticResume)
    }

    func testSurfaceResumeApprovalDoesNotPromptForExplicitCLICommand() throws {
        let binding = SurfaceResumeBindingSnapshot(
            command: "tmux attach -t work",
            cwd: "/tmp/project",
            source: "cli"
        )

        XCTAssertFalse(SurfaceResumeApprovalStore.shouldPromptForProposal(
            binding: binding,
            existingRecord: nil,
            isMainThread: true,
            isRunningTests: false
        ))
    }

    func testSurfaceResumeApprovalCreatesManualRecordForPromptlessCLICommand() throws {
        let storeURL = try makeSurfaceResumeApprovalStoreURL()
        let secret = Data("approval-secret".utf8)
        let binding = SurfaceResumeBindingSnapshot(
            name: "tmux work",
            kind: "tmux",
            command: "tmux attach -t work",
            cwd: "/tmp/project",
            source: "cli",
            environment: ["PATH": "/usr/bin:/bin"]
        )

        let effectiveBinding = try XCTUnwrap(SurfaceResumeApprovalStore.applyingPromptlessCLIManualApprovalIfNeeded(
            to: binding,
            existingRecord: nil,
            fileURL: storeURL,
            signingSecret: secret
        ))
        XCTAssertEqual(effectiveBinding.approvalPolicy, .manual)
        XCTAssertFalse(effectiveBinding.allowsAutomaticResume)
        XCTAssertNotNil(effectiveBinding.approvalRecordId)

        let records = SurfaceResumeApprovalStore.validRecords(
            fileURL: storeURL,
            signingSecret: secret
        )
        let record = try XCTUnwrap(records.first)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(record.policy, .manual)
        XCTAssertEqual(record.source, "cli")
        XCTAssertEqual(record.commandPrefixText, "tmux attach -t work")
        XCTAssertEqual(effectiveBinding.approvalRecordId, record.id)

        XCTAssertNil(SurfaceResumeApprovalStore.applyingPromptlessCLIManualApprovalIfNeeded(
            to: binding,
            existingRecord: record,
            fileURL: storeURL,
            signingSecret: secret
        ))
    }




    func testSurfaceResumeApprovalDoesNotOverwriteInvalidCmdrJSON() throws {
        let settingsURL = try makeSurfaceResumeApprovalCmdrSettingsURL()
        let legacyURL = settingsURL.deletingLastPathComponent()
            .appendingPathComponent("resume-commands.json", isDirectory: false)
        let secret = Data("approval-secret".utf8)
        let invalidSettingsData = Data("{ \"terminal\":".utf8)
        try invalidSettingsData.write(to: settingsURL, options: [.atomic])

        let binding = SurfaceResumeBindingSnapshot(
            name: "tmux work",
            kind: "tmux",
            command: "tmux attach -t work",
            cwd: "/tmp/project",
            source: "cli",
            environment: ["PATH": "/usr/bin:/bin"]
        )

        let legacyRecord = try XCTUnwrap(SurfaceResumeApprovalStore.approve(
            binding: binding,
            policy: .auto,
            commandPrefix: ["tmux", "attach"],
            fileURL: legacyURL,
            signingSecret: secret
        ))

        XCTAssertEqual(SurfaceResumeApprovalStore.loadRecords(
            fileURL: settingsURL,
            defaultSettingsURL: settingsURL
        ).map(\.id), [legacyRecord.id])
        XCTAssertEqual(try Data(contentsOf: settingsURL), invalidSettingsData)

        XCTAssertFalse(SurfaceResumeApprovalStore.migrateLegacyRecordsIfNeeded(
            fileURL: settingsURL,
            legacyFileURL: legacyURL
        ))
        XCTAssertEqual(try Data(contentsOf: settingsURL), invalidSettingsData)

        XCTAssertNil(SurfaceResumeApprovalStore.approve(
            binding: binding,
            policy: .auto,
            commandPrefix: ["tmux", "attach"],
            fileURL: settingsURL,
            signingSecret: secret
        ))
        XCTAssertEqual(try Data(contentsOf: settingsURL), invalidSettingsData)
        XCTAssertTrue(SurfaceResumeApprovalStore.validRecords(
            fileURL: settingsURL,
            signingSecret: secret
        ).isEmpty)
        XCTAssertEqual(SurfaceResumeApprovalStore.validRecords(
            fileURL: legacyURL,
            signingSecret: secret
        ).map(\.id), [legacyRecord.id])
    }

    func testSurfaceResumeApprovalPromptsForUnknownManualProposal() throws {
        let binding = SurfaceResumeBindingSnapshot(
            command: "tmux attach -t work",
            cwd: "/tmp/project",
            source: nil
        )

        XCTAssertTrue(SurfaceResumeApprovalStore.shouldPromptForProposal(
            binding: binding,
            existingRecord: nil,
            isMainThread: true,
            isRunningTests: false
        ))
    }

    func testSurfaceResumePromptPolicyDoesNotRunAutomaticallyUnderTest() throws {
        let storeURL = try makeSurfaceResumeApprovalStoreURL()
        let secret = Data("approval-secret".utf8)
        let binding = SurfaceResumeBindingSnapshot(
            command: "tmux attach -t work",
            cwd: "/tmp/project",
            source: "cli"
        )

        XCTAssertNotNil(SurfaceResumeApprovalStore.approve(
            binding: binding,
            policy: .prompt,
            fileURL: storeURL,
            signingSecret: secret
        ))

        let input = Workspace.surfaceResumeStartupInput(
            binding,
            autoResumeAgentSessions: true,
            approvalStoreURL: storeURL,
            approvalSigningSecret: secret
        )
        XCTAssertNil(input)
    }

    func testSurfaceResumePromptPolicyDoesNotPromptDuringSnapshot() throws {
        let storeURL = try makeSurfaceResumeApprovalStoreURL()
        let secret = Data("approval-secret".utf8)
        let binding = SurfaceResumeBindingSnapshot(
            command: "tmux attach -t work",
            cwd: "/tmp/project",
            source: "cli"
        )

        XCTAssertNotNil(SurfaceResumeApprovalStore.approve(
            binding: binding,
            policy: .prompt,
            fileURL: storeURL,
            signingSecret: secret
        ))

        let input = Workspace.surfaceResumeStartupInput(
            binding,
            autoResumeAgentSessions: true,
            promptForApproval: false,
            approvalStoreURL: storeURL,
            approvalSigningSecret: secret
        )
        XCTAssertNil(input)
    }

    func testProcessDetectedSurfaceResumeRemainsTrustedWithoutApprovalRecord() {
        let binding = SurfaceResumeBindingSnapshot(
            command: "tmux attach -t work",
            cwd: "/tmp/project",
            source: "process-detected"
        )

        let effectiveBinding = SurfaceResumeApprovalStore.applyingStoredApproval(
            to: binding,
            fileURL: URL(fileURLWithPath: "/tmp/cmdr-missing-\(UUID().uuidString).json"),
            signingSecret: Data("approval-secret".utf8)
        )
        XCTAssertEqual(effectiveBinding.approvalPolicy, .auto)
        XCTAssertTrue(effectiveBinding.allowsAutomaticResume)
    }

    func testAgentHookSurfaceResumeAutoResumeRemainsTrustedWithoutApprovalRecord() {
        let binding = SurfaceResumeBindingSnapshot(
            command: "codex resume session",
            cwd: "/tmp/project",
            source: "agent-hook",
            autoResume: true
        )

        let effectiveBinding = SurfaceResumeApprovalStore.applyingStoredApproval(
            to: binding,
            fileURL: URL(fileURLWithPath: "/tmp/cmdr-missing-\(UUID().uuidString).json"),
            signingSecret: Data("approval-secret".utf8)
        )
        XCTAssertEqual(effectiveBinding.approvalPolicy, .auto)
        XCTAssertTrue(effectiveBinding.allowsAutomaticResume)
    }








    private func makeSurfaceResumeApprovalStoreURL() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-surface-resume-approvals-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: root)
        }
        return root.appendingPathComponent("resume-commands.json", isDirectory: false)
    }


    private func makeSurfaceResumeApprovalCmdrSettingsURL() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-surface-resume-settings-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: root)
        }
        return root.appendingPathComponent("cmdr.json", isDirectory: false)
    }



    @MainActor
    func testRestoreDoesNotPassDeletedAgentHookCwdToTerminalRuntime() throws {
        try withAutoResumeAgentSessionsEnabled {
            let source = Workspace()
            let sourcePanelId = try XCTUnwrap(source.focusedPanelId)
            let missingCwd = FileManager.default.temporaryDirectory
                .appendingPathComponent("cmdr-deleted-agent-hook-cwd-\(UUID().uuidString)", isDirectory: true)
                .appendingPathComponent("repo", isDirectory: true)
            var snapshot = source.sessionSnapshot(includeScrollback: false)
            let panelIndex = try XCTUnwrap(snapshot.panels.firstIndex { $0.id == sourcePanelId })
            var terminalSnapshot = try XCTUnwrap(snapshot.panels[panelIndex].terminal)
            terminalSnapshot.resumeBinding = SurfaceResumeBindingSnapshot(
                name: "Codex",
                kind: "codex",
                command: "cd '\(missingCwd.path)' && codex resume session-duplicate-turn --yolo",
                cwd: missingCwd.path,
                checkpointId: "session-duplicate-turn",
                source: "agent-hook",
                environment: [
                    "CLAUDE_CONFIG_DIR": "/tmp/claude-profile"
                ],
                autoResume: true,
                updatedAt: 10
            )
            // This restore fixture represents a hook-bound agent that was
            // running at quit; an unobserved binding alone cannot establish that.
            terminalSnapshot.wasAgentRunning = true
            snapshot.panels[panelIndex].terminal = terminalSnapshot

            let restored = Workspace(restorableAgentIndexProvider: { .empty })
            restored.restoreSessionSnapshot(snapshot)
            let restoredPanelId = try XCTUnwrap(restored.focusedPanelId)
            let restoredPanel = try XCTUnwrap(restored.terminalPanel(for: restoredPanelId))
            let startupInput = try XCTUnwrap(restoredPanel.surface.debugInitialInputForTesting())

            XCTAssertNil(restoredPanel.requestedWorkingDirectory)
            XCTAssertEqual(
                startupInput,
                " \(AgentRestoreLaunch.cliStartupExecutableToken) restore codex session-duplicate-turn\n"
            )
            XCTAssertFalse(startupInput.contains(missingCwd.path))
        }
    }

    @MainActor
    func testRestorePreservesUnmountedVolumeCwdBindingsWhenInitialReportsAreScrambled() throws {
        try withAutoResumeAgentSessionsEnabled {
            let manager = TabManager(autoWelcomeIfNeeded: false)
            defer { manager.tabs.forEach { $0.teardownAllPanels() } }
            let volumeName = "cmdr-issue-5278-\(UUID().uuidString)"
            let expectedCwdsByWorkspaceAndPanel = try makeUnmountedVolumeCwdSnapshot(
                manager: manager,
                volumeName: volumeName
            )
            let sourceSnapshot = manager.sessionSnapshot(includeScrollback: false)
            for workspace in sourceSnapshot.workspaces {
                for panel in workspace.panels {
                    XCTAssertEqual(panel.terminal?.wasAgentRunning, true)
                }
            }
            let snapshotData = try JSONEncoder().encode(sourceSnapshot)
            let decodedSnapshot = try JSONDecoder().decode(SessionTabManagerSnapshot.self, from: snapshotData)
            let restored = TabManager(autoWelcomeIfNeeded: false)
            defer { restored.tabs.forEach { $0.teardownAllPanels() } }

            restored.restoreSessionSnapshot(decodedSnapshot)
            let allExpectedCwds = expectedCwdsByWorkspaceAndPanel
                .values
                .flatMap { $0.values }
                .sorted()
            let rotatedExpectedCwds = Array(allExpectedCwds.dropFirst()) + [allExpectedCwds[0]]
            let scrambledCwds = Dictionary(uniqueKeysWithValues: zip(allExpectedCwds, rotatedExpectedCwds))
            for workspace in restored.tabs {
                let workspaceTitle = try XCTUnwrap(workspace.customTitle)
                let expectedPanelCwds = try XCTUnwrap(expectedCwdsByWorkspaceAndPanel[workspaceTitle])
                for (panelId, panelTitle) in workspace.panelCustomTitles {
                    let expectedCwd = try XCTUnwrap(expectedPanelCwds[panelTitle])
                    let scrambledCwd = try XCTUnwrap(scrambledCwds[expectedCwd])
                    restored.updateSurfaceDirectory(
                        tabId: workspace.id,
                        surfaceId: panelId,
                        directory: scrambledCwd
                    )
                }
            }

            let postReportSnapshot = restored.sessionSnapshot(includeScrollback: false)
            for workspaceSnapshot in postReportSnapshot.workspaces {
                let workspaceTitle = try XCTUnwrap(workspaceSnapshot.customTitle)
                let expectedPanelCwds = try XCTUnwrap(expectedCwdsByWorkspaceAndPanel[workspaceTitle])
                for panelSnapshot in workspaceSnapshot.panels {
                    let panelTitle = try XCTUnwrap(panelSnapshot.customTitle)
                    let expectedCwd = try XCTUnwrap(expectedPanelCwds[panelTitle])
                    XCTAssertEqual(panelSnapshot.directory, expectedCwd, "\(workspaceTitle) / \(panelTitle)")
                    XCTAssertEqual(panelSnapshot.terminal?.workingDirectory, expectedCwd, "\(workspaceTitle) / \(panelTitle)")
                    XCTAssertEqual(panelSnapshot.terminal?.resumeBinding?.cwd, expectedCwd, "\(workspaceTitle) / \(panelTitle)")
                }
            }
        }
    }

    @MainActor
    private func withAutoResumeAgentSessionsEnabled<T>(_ body: () throws -> T) rethrows -> T {
        let defaults = UserDefaults.standard
        let key = AgentSessionAutoResumeSettings.autoResumeAgentSessionsKey
        let previous = defaults.object(forKey: key)
        defaults.set(true, forKey: key)
        defer {
            if let previous {
                defaults.set(previous, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
        return try body()
    }


    @MainActor
    private func makeUnmountedVolumeCwdSnapshot(
        manager: TabManager,
        volumeName: String
    ) throws -> [String: [String: String]] {
        let workspaces = [
            try XCTUnwrap(manager.selectedWorkspace),
            manager.addWorkspace(inheritWorkingDirectory: false, select: true, autoWelcomeIfNeeded: false),
            manager.addWorkspace(inheritWorkingDirectory: false, select: true, autoWelcomeIfNeeded: false),
        ]
        var expected: [String: [String: String]] = [:]

        for (workspaceIndex, workspace) in workspaces.enumerated() {
            let workspaceTitle = "Project \(workspaceIndex + 1)"
            workspace.setCustomTitle(workspaceTitle)
            let paneId = try XCTUnwrap(workspace.bonsplitController.allPaneIds.first)
            let firstPanelId = try XCTUnwrap(workspace.focusedPanelId)
            let secondPanelId = try XCTUnwrap(workspace.newTerminalSurface(inPane: paneId, focus: true)?.id)
            for (panelIndex, panelId) in [firstPanelId, secondPanelId].enumerated() {
                let panelTitle = "Tab \(workspaceIndex + 1).\(panelIndex + 1)"
                let cwd = "/Volumes/\(volumeName)/project-\(workspaceIndex + 1)/tab-\(panelIndex + 1)"
                let sessionId = "session-\(workspaceIndex)-\(panelIndex)"
                workspace.setPanelCustomTitle(panelId: panelId, title: panelTitle)
                workspace.updatePanelDirectory(panelId: panelId, directory: cwd)
                XCTAssertTrue(
                    workspace.setSurfaceResumeBinding(
                        SurfaceResumeBindingSnapshot(
                            name: "Codex",
                            kind: "codex",
                            command: "cd '\(cwd)' && codex resume \(sessionId) --yolo",
                            cwd: cwd,
                            checkpointId: sessionId,
                            source: "agent-hook",
                            autoResume: true,
                            updatedAt: 10 + Double(workspaceIndex * 10 + panelIndex)
                        ),
                        panelId: panelId
                    )
                )
                // A running hook-bound agent must have exact-session process
                // evidence before its guarded startup can be saved for restore.
                workspace.recordAgentPID(
                    key: "codex.\(sessionId)",
                    pid: getpid(),
                    panelId: panelId,
                    refreshPorts: false
                )
                expected[workspaceTitle, default: [:]][panelTitle] = cwd
            }
        }

        return expected
    }






    @MainActor
    func testSnapshotDropsStaleProcessDetectedSurfaceResumeBindingAfterCleanRedetection() throws {
        let workspace = Workspace()
        let panelId = try XCTUnwrap(workspace.focusedPanelId)
        XCTAssertTrue(
            workspace.setSurfaceResumeBinding(
                SurfaceResumeBindingSnapshot(
                    name: "tmux",
                    kind: "tmux",
                    command: "tmux attach -t stale",
                    cwd: "/tmp/stale",
                    checkpointId: "stale",
                    source: "process-detected",
                    updatedAt: 10
                ),
                panelId: panelId
            )
        )

        let snapshot = workspace.sessionSnapshot(
            includeScrollback: false,
            surfaceResumeBindingIndex: .empty
        )

        XCTAssertNil(snapshot.panels.first?.terminal?.resumeBinding)
        XCTAssertNil(workspace.sessionSnapshot(includeScrollback: false).panels.first?.terminal?.resumeBinding)
    }


    @MainActor
    func testAppDelegateSnapshotPreservesRestoredProcessDetectedSurfaceResumeBindingBeforeScan() throws {
        let previousAppDelegate = AppDelegate.shared
        let app = AppDelegate()
        AppDelegate.shared = app
        defer {
            AppDelegate.shared = previousAppDelegate
        }

        let manager = TabManager(autoWelcomeIfNeeded: false)
        let windowId = app.registerMainWindowContextForTesting(tabManager: manager)
        defer {
            app.unregisterMainWindowContextForTesting(windowId: windowId)
        }

        let workspace = try XCTUnwrap(manager.selectedWorkspace)
        let panelId = try XCTUnwrap(workspace.focusedPanelId)
        XCTAssertTrue(
            workspace.setSurfaceResumeBinding(
                SurfaceResumeBindingSnapshot(
                    name: "tmux",
                    kind: "tmux",
                    command: "tmux attach -t restored",
                    cwd: "/tmp/project",
                    checkpointId: "restored",
                    source: "process-detected",
                    updatedAt: 10
                ),
                panelId: panelId
            )
        )

        let noScanSnapshot = try XCTUnwrap(app.debugBuildSessionSnapshotForTesting(includeScrollback: false))
        let noScanBinding = noScanSnapshot.windows.first?.tabManager.workspaces.first?.panels
            .first(where: { $0.id == panelId })?
            .terminal?
            .resumeBinding
        XCTAssertEqual(noScanBinding?.checkpointId, "restored")

        let cleanScanSnapshot = try XCTUnwrap(
            app.debugBuildSessionSnapshotForTesting(
                includeScrollback: false,
                surfaceResumeBindingIndex: .empty
            )
        )
        let cleanScanBinding = cleanScanSnapshot.windows.first?.tabManager.workspaces.first?.panels
            .first(where: { $0.id == panelId })?
            .terminal?
            .resumeBinding
        XCTAssertNil(cleanScanBinding)
    }





























}
