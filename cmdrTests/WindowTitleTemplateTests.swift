import Foundation
import AppKit
import CmdrCore
import CmdrSettings
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@Suite(.serialized)
struct WindowTitleTemplateTests {
    private let backupsDefaultsKey = "cmdr.settingsFile.backups.v1"
    private let importedManagedDefaultsKey = "cmdr.settingsFile.importedManagedDefaults.v1"

    @MainActor
    @Test func socketCreatesWindowWithInitialWorkspaceAndNativeTitle() throws {
        let appDelegate = try #require(AppDelegate.shared)
        let defaults = UserDefaults.standard
        let previousTemplate = defaults.object(forKey: WindowTitleTemplate.userDefaultsKey)
        defaults.set("{activeWorkspace}", forKey: WindowTitleTemplate.userDefaultsKey)
        defer {
            if let previousTemplate {
                defaults.set(previousTemplate, forKey: WindowTitleTemplate.userDefaultsKey)
            } else {
                defaults.removeObject(forKey: WindowTitleTemplate.userDefaultsKey)
            }
        }
        let title = "Build 日本語"
        let request: [String: Any] = [
            "id": "named-window", "method": "window.create", "params": ["title": title]
        ]
        let requestData = try JSONSerialization.data(withJSONObject: request)
        let response = TerminalController.shared.handleSocketLine(String(decoding: requestData, as: UTF8.self))
        let envelope = try #require(JSONSerialization.jsonObject(with: Data(response.utf8)) as? [String: Any])
        #expect(envelope["ok"] as? Bool == true)
        let result = try #require(envelope["result"] as? [String: Any])
        let windowID = try #require((result["window_id"] as? String).flatMap(UUID.init(uuidString:)))
        let window = try #require(appDelegate.mainWindow(for: windowID))
        defer {
            window.orderOut(nil)
            window.close()
        }
        let manager = try #require(appDelegate.tabManagerFor(windowId: windowID))
        #expect(manager.selectedWorkspace?.title == title)
        // No run-loop turn or follow-up rename: the creation response must
        // already expose the name to AppKit/window-manager consumers.
        #expect(window.title == title)
    }

    @Test func resolvesWindowPlaceholdersAndPreservesUnknownPlaceholders() throws {
        let windowId = try #require(UUID(uuidString: "01234567-89AB-CDEF-0123-456789ABCDEF"))
        let template = WindowTitleTemplate(
            rawValue: "[cmdr:{windowToken}] {activeWorkspace} {activeDirectory} {windowId} {defaultTitle} {appName} {unknown}"
        )

        let resolved = template.resolved(context: WindowTitleTemplateContext(
            defaultTitle: "Fallback",
            activeWorkspace: "Build",
            activeDirectory: "/tmp/project",
            windowId: windowId,
            appName: "cmdr"
        ))

        #expect(resolved == "[cmdr:01234567] Build /tmp/project 01234567-89ab-cdef-0123-456789abcdef Fallback cmdr {unknown}")
    }

    @Test func configuredTemplateTreatsBlankDefaultsValueAsDisabled() throws {
        let defaults = try isolatedDefaults()
        defaults.set("   \n", forKey: WindowTitleTemplate.userDefaultsKey)

        #expect(WindowTitleTemplate.configured(defaults: defaults) == nil)
    }

    @Test func resolverDoesNotExpandPlaceholdersInsideReplacementValues() throws {
        let windowId = try #require(UUID(uuidString: "01234567-89AB-CDEF-0123-456789ABCDEF"))
        let template = WindowTitleTemplate(rawValue: "{activeWorkspace} {appName}")

        let resolved = template.resolved(context: WindowTitleTemplateContext(
            defaultTitle: "Fallback",
            activeWorkspace: "{windowId}",
            activeDirectory: "{windowToken}",
            windowId: windowId,
            appName: "cmdr"
        ))

        #expect(resolved == "{windowId} cmdr")
    }

    @Test func settingsFileStoreAppliesAppWindowTitleTemplate() throws {
        let defaults = UserDefaults.standard
        let keys = [
            WindowTitleTemplate.userDefaultsKey,
            backupsDefaultsKey,
            importedManagedDefaultsKey,
        ]
        let previousValues: [String: Any?] = Dictionary(
            uniqueKeysWithValues: keys.map { ($0, defaults.object(forKey: $0)) }
        )
        defer {
            restore(previousValues, defaults: defaults)
        }
        keys.forEach { defaults.removeObject(forKey: $0) }

        let directoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-window-title-template-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }

        let settingsFileURL = directoryURL.appendingPathComponent("cmdr.json", isDirectory: false)
        try """
        {
          "app": {
            "windowTitleTemplate": "[cmdr:{windowToken}] {activeWorkspace}"
          }
        }
        """.write(to: settingsFileURL, atomically: true, encoding: .utf8)

        _ = KeyboardShortcutSettingsFileStore(
            primaryPath: settingsFileURL.path,
            fallbackPath: nil,
            additionalFallbackPaths: [],
            startWatching: false
        )

        #expect(defaults.string(forKey: WindowTitleTemplate.userDefaultsKey) == "[cmdr:{windowToken}] {activeWorkspace}")
    }

    @Test func settingsFileStoreAppliesWorkspaceAutoNamingAutomationSetting() throws {
        let defaults = UserDefaults.standard
        let workspaceAutoNamingKey = AutomationCatalogSection().workspaceAutoNaming.userDefaultsKey
        let keys = [
            workspaceAutoNamingKey,
            backupsDefaultsKey,
            importedManagedDefaultsKey,
        ]
        let previousValues: [String: Any?] = Dictionary(
            uniqueKeysWithValues: keys.map { ($0, defaults.object(forKey: $0)) }
        )
        defer {
            restore(previousValues, defaults: defaults)
        }
        keys.forEach { defaults.removeObject(forKey: $0) }

        let directoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-workspace-auto-naming-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }

        let settingsFileURL = directoryURL.appendingPathComponent("cmdr.json", isDirectory: false)
        try """
        {
          "automation": {
            "workspaceAutoNaming": true
          }
        }
        """.write(to: settingsFileURL, atomically: true, encoding: .utf8)

        _ = KeyboardShortcutSettingsFileStore(
            primaryPath: settingsFileURL.path,
            fallbackPath: nil,
            additionalFallbackPaths: [],
            startWatching: false
        )

        #expect(defaults.bool(forKey: workspaceAutoNamingKey))
    }

    @Test func settingsFileStoreAppliesAutoNamingAgentAutomationSetting() throws {
        // App-host observers and other suites also use standard defaults.
        // Exercise the importer in its own domain while keeping the exact
        // configured-value assertion below.
        let suiteName = "cmdr.auto-naming-agent-test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let autoNamingAgentKey = AutomationCatalogSection().autoNamingAgent.userDefaultsKey

        let directoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-auto-naming-agent-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }

        let settingsFileURL = directoryURL.appendingPathComponent("cmdr.json", isDirectory: false)
        try """
        {
          "automation": {
            "autoNamingAgent": "codex"
          }
        }
        """.write(to: settingsFileURL, atomically: true, encoding: .utf8)

        _ = KeyboardShortcutSettingsFileStore(
            primaryPath: settingsFileURL.path,
            fallbackPath: nil,
            additionalFallbackPaths: [],
            userDefaults: defaults,
            startWatching: false
        )

        #expect(defaults.string(forKey: autoNamingAgentKey) == "codex")
    }

    @MainActor
    @Test func selectedWorkspaceDirectoryChangeRefreshesActiveDirectoryTitle() throws {
        let defaults = UserDefaults.standard
        let previousValues: [String: Any?] = [
            WindowTitleTemplate.userDefaultsKey: defaults.object(forKey: WindowTitleTemplate.userDefaultsKey),
        ]
        defer {
            restore(previousValues, defaults: defaults)
        }
        defaults.set("[cmdr:{windowToken}] {activeDirectory}", forKey: WindowTitleTemplate.userDefaultsKey)

        let windowId = try #require(UUID(uuidString: "01234567-89AB-CDEF-0123-456789ABCDEF"))
        let manager = TabManager(
            initialWorkspaceTitle: "Build",
            initialWorkingDirectory: "/tmp/old",
            autoWelcomeIfNeeded: false
        )
        manager.windowId = windowId

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        // AppKit defaults to isReleasedWhenClosed, so the close() below would release a
        // window ARC still owns and the over-release lands in a later autorelease pool drain.
        window.isReleasedWhenClosed = false
        manager.window = window
        defer {
            manager.window = nil
            window.close()
        }

        manager.refreshWindowTitle()
        #expect(window.title == "[cmdr:01234567] /tmp/old")

        let workspace = try #require(manager.tabs.first)
        let panelId = try #require(workspace.focusedPanelId)
        #expect(workspace.updatePanelDirectory(panelId: panelId, directory: "/tmp/new"))
        manager.workspaceCurrentDirectoryDidChange(workspaceId: workspace.id)
        #expect(window.title == "[cmdr:01234567] /tmp/new")
    }




    @MainActor
    @Test func remoteTmuxMirrorRequiresTrustedDirectoryBeforePresentationFallback() throws {
        let localDirectory = "/Users/alice/development"
        let remoteDirectory = "/home/seepine/tmux-workspace"
        let workspace = Workspace(workingDirectory: localDirectory)
        let panelId = try #require(workspace.focusedPanelId)
        #expect(workspace.updatePanelDirectory(panelId: panelId, directory: localDirectory))

        workspace.isRemoteTmuxMirror = true
        #expect(workspace.presentedCurrentDirectory == nil)
        #expect(workspace.reportedPanelDirectory(panelId: panelId) == nil)

        workspace.updateRemotePanelDirectoryWithMetadata(panelId: panelId, directory: remoteDirectory)
        #expect(workspace.presentedCurrentDirectory == remoteDirectory)
        #expect(workspace.reportedPanelDirectory(panelId: panelId) == remoteDirectory)
    }



    private func isolatedDefaults() throws -> UserDefaults {
        let suiteName = "cmdr.WindowTitleTemplateTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    private func restore(_ values: [String: Any?], defaults: UserDefaults) {
        for (key, value) in values {
            if let value {
                defaults.set(value, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
    }
}
