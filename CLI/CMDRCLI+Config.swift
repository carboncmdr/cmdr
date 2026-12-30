import Foundation
import CmdrFoundation
import CmdrSettings

extension CMDRCLI {
    func runConfigCommand(
        commandArgs: [String],
        socketPath: String?,
        explicitPassword: String?,
        jsonOutput: Bool
    ) throws {
        let parsedArgs = docsSettingsArguments(commandArgs)
        let wantsJSON = jsonOutput || parsedArgs.head.contains("--json")
        let args = parsedArgs.arguments
        let subcommand = args.first?.lowercased() ?? "help"

        if hasHelpRequest(beforeSeparator: parsedArgs.head) {
            print(configUsage())
            return
        }

        switch subcommand {
        case "help":
            print(configUsage())
        case "get":
            guard args.count == 2 else {
                throw CLIError(message: "Usage: cmdr config get <setting.path|sidebar-font-size|surface-tab-bar-font-size>")
            }
            if let key = canonicalFontSizeKey(args[1]) {
                try runConfigGetFontSize(forKey: key, jsonOutput: wantsJSON)
            } else {
                try runConfigGetSetting(path: args[1], jsonOutput: wantsJSON)
            }
        case "set":
            guard args.count == 3 else {
                throw CLIError(message: "Usage: cmdr config set <setting.path> <value>")
            }
            if let key = canonicalFontSizeKey(args[1]) {
                try runConfigSetFontSize(
                    forKey: key,
                    rawValue: args[2],
                    socketPath: socketPath,
                    explicitPassword: explicitPassword,
                    jsonOutput: wantsJSON
                )
            } else {
                try runConfigSettingChange(
                    .set(path: args[1], value: CmdrSettingValue(commandLineArgument: args[2])),
                    jsonOutput: wantsJSON
                )
            }
        case "unset":
            guard args.count == 2 else {
                throw CLIError(message: "Usage: cmdr config unset <setting.path>")
            }
            try runConfigSettingChange(.unset(path: args[1]), jsonOutput: wantsJSON)
        case "toggle":
            guard args.count == 2 else {
                throw CLIError(message: "Usage: cmdr config toggle <setting.path>")
            }
            try runConfigSettingChange(.toggle(path: args[1]), jsonOutput: wantsJSON)
        case "cycle":
            guard args.count >= 3 else {
                throw CLIError(message: "Usage: cmdr config cycle <setting.path> <value> [value...]")
            }
            try runConfigSettingChange(
                .cycle(path: args[1], values: args.dropFirst(2).map { CmdrSettingValue(commandLineArgument: $0) }),
                jsonOutput: wantsJSON
            )
        case "preset":
            guard args.count == 2 else {
                throw CLIError(message: "Usage: cmdr config preset <name>")
            }
            try runConfigSettingChange(.preset(name: args[1]), jsonOutput: wantsJSON)
        case CmdrGhosttyConfigSettingEditor.sidebarFontSizeKey, CmdrGhosttyConfigSettingEditor.surfaceTabBarFontSizeKey:
            if args.count == 1 {
                try runConfigGetFontSize(forKey: subcommand, jsonOutput: wantsJSON)
            } else if args.count == 2 {
                try runConfigSetFontSize(
                    forKey: subcommand,
                    rawValue: args[1],
                    socketPath: socketPath,
                    explicitPassword: explicitPassword,
                    jsonOutput: wantsJSON
                )
            } else {
                throw CLIError(message: "Usage: cmdr config \(subcommand) [points]")
            }
        case "path", "paths":
            guard args.count == 1 else {
                throw CLIError(message: "Usage: cmdr config path")
            }
            printSettingsPaths(jsonOutput: wantsJSON)
        case "docs", "documentation":
            guard args.count == 1 else {
                throw CLIError(message: "Usage: cmdr config docs")
            }
            try runDocsCommand(commandArgs: ["settings"], jsonOutput: wantsJSON)
        case "doctor", "check", "validate":
            let doctorArgs = Array(args.dropFirst())
            let report = try runConfigDoctor(
                arguments: doctorArgs,
                jsonOutput: wantsJSON,
                commandName: subcommand
            )
            if report.errorCount > 0 {
                throw CLIError(
                    message: CmdrConfigValidationLocalization().format(
                        "config.validation.cli.errorCount",
                        defaultValue: "cmdr config %@ found %lld error(s)",
                        subcommand,
                        Int64(report.errorCount)
                    )
                )
            }
        case "reload":
            guard args.count == 1 else {
                throw CLIError(message: "Usage: cmdr config reload")
            }
            guard let socketPath else {
                throw CLIError(message: "cmdr config reload requires a socket-backed cmdr command path")
            }
            let client = try connectClient(
                socketPath: socketPath,
                explicitPassword: explicitPassword,
                launchIfNeeded: false
            )
            defer { client.close() }
            let response = try client.send(command: "reload_config")
            if response.hasPrefix("ERROR:") {
                throw CLIError(message: response)
            }
            print(response)
        default:
            throw CLIError(message: "Unknown config subcommand '\(subcommand)'. Run 'cmdr config --help'.")
        }
    }

    func configCommandDoesNotNeedSocket(_ commandArgs: [String]) -> Bool {
        let parsedArgs = docsSettingsArguments(commandArgs)
        let subcommand = parsedArgs.arguments.first?.lowercased() ?? "help"
        if ["get", "unset", "toggle", "cycle", "preset"].contains(subcommand) {
            return true
        }
        // `set` only reloads the running app for the Ghostty font-size keys;
        // cmdr.json settings are applied by the app's file watcher.
        if subcommand == "set" {
            let key = parsedArgs.arguments.count > 1 ? parsedArgs.arguments[1] : ""
            return canonicalFontSizeKey(key) == nil
        }
        if subcommand == CmdrGhosttyConfigSettingEditor.sidebarFontSizeKey
            || subcommand == CmdrGhosttyConfigSettingEditor.surfaceTabBarFontSizeKey {
            return parsedArgs.arguments.count == 1
        }
        return hasHelpRequest(beforeSeparator: parsedArgs.head) ||
            ["help", "path", "paths", "docs", "documentation", "doctor", "check", "validate"].contains(subcommand)
    }

    func configUsage() -> String {
        let validationHelp = CmdrConfigValidationLocalization().string(
            "config.validation.cli.help",
            defaultValue: "Validate JSONC syntax and cmdr config semantics."
        )
        return """
        Usage: cmdr config <doctor|check|validate|path|paths|docs|documentation|reload|get|set|unset|toggle|cycle|preset|sidebar-font-size|surface-tab-bar-font-size>

        Inspect and change cmdr.json settings, print configuration references, update selected Ghostty config keys, or reload the running app.

        Subcommands:
          doctor|check|validate [--path <path>] [--scope <global|project>]
                                                   \(validationHelp)
          path|paths                              Print cmdr.json paths, docs URL, and schema URL.
          docs|documentation                      Print the same output as `cmdr docs settings`.
          reload                                  Reload Ghostty config + cmdr.json and refresh terminals (alias for `cmdr reload-config`).
          get <setting.path>                      Print a setting: its cmdr.json value, else the value set in Settings, else the default.
          set <setting.path> <value>              Write a setting to ~/.config/cmdr/cmdr.json. <value> is JSON (true, 1.4, "dark", [...]);
                                                  other text is stored as a string. Comments and other keys are kept.
          unset <setting.path>                    Remove a setting from cmdr.json, so the value set in Settings (or the default) applies.
          toggle <setting.path>                   Flip a true/false setting, starting from the value cmdr is using.
          cycle <setting.path> <value> [value...] Move a setting to the value after its current one, wrapping around.
          preset <name>                           Apply the settings stored at settingPresets.<name> in cmdr.json.
          get <key>                               Print sidebar-font-size or surface-tab-bar-font-size.
          set <key> <points>                      Set sidebar-font-size (10-20 pt) or surface-tab-bar-font-size (8-24 pt), then reload if cmdr is running.
          sidebar-font-size [points]              Get or set the left sidebar text size.
          surface-tab-bar-font-size [points]      Get or set the workspace tab bar text size.

        Setting changes are validated against the cmdr.json schema before anything is written. A running
        cmdr applies them automatically; no reload is needed.

        Config files:
          \(Self.primarySettingsDisplayPath)
          legacy config: \(Self.legacySettingsDisplayPath)
          legacy app support: \(Self.fallbackSettingsDisplayPath)

        Related (cmdr's own Ghostty-format terminal config):
          \(Self.cmdrGhosttyConfigDisplayPath)

        Examples:
          cmdr config get terminal.scrollSpeed
          cmdr config set terminal.scrollSpeed 1.4
          cmdr config toggle fileEditor.wordWrap
          cmdr config cycle terminal.scrollSpeed 1.0 1.4 1.8
          cmdr config preset sidebar.quiet
          cmdr config doctor
          cmdr config doctor --path .cmdr/cmdr.json
          cmdr config set sidebar-font-size 14
          cmdr config sidebar-font-size 12.5
          cmdr config set surface-tab-bar-font-size 13
          cmdr config surface-tab-bar-font-size 11
          cmdr config reload
        """
    }

    func printSettingsPaths(jsonOutput: Bool) {
        let payload: [String: Any] = [
            "primary": Self.primarySettingsDisplayPath,
            "legacy": Self.legacySettingsDisplayPath,
            "fallback": Self.fallbackSettingsDisplayPath,
            "ghostty_config": [
                "path": Self.cmdrGhosttyConfigDisplayPath,
                "note": "cmdr's own Ghostty-format terminal config. Use for terminal transparency (background-opacity), blur, font, theme, etc. Ghostty's own config files are not read.",
            ],
            "docs_url": Self.settingsDocsURL,
            "schema_url": Self.settingsSchemaURL,
            "reload_command": "cmdr reload-config",
            "reload_scope": "Reloads Ghostty config + cmdr.json and refreshes terminals in place. No app restart needed.",
            "backup": "Back up any existing cmdr.json file to a timestamped .bak copy before editing so the user can revert.",
        ]

        if jsonOutput {
            print(jsonString(payload))
            return
        }

        print("Config files:")
        print("  primary:  \(Self.primarySettingsDisplayPath)")
        print("  legacy config: \(Self.legacySettingsDisplayPath)")
        print("  legacy app support: \(Self.fallbackSettingsDisplayPath)")
        print()
        print("Related (cmdr's own Ghostty-format terminal config):")
        print("  \(Self.cmdrGhosttyConfigDisplayPath)")
        print()
        print("Docs:")
        print("  \(Self.settingsDocsURL)")
        print()
        print("Schema:")
        print("  \(Self.settingsSchemaURL)")
        print()
        print("Before editing cmdr.json:")
        print("  Back up any existing cmdr.json file to a timestamped .bak copy so the user can revert.")
        print()
        print("Reload after editing (covers BOTH cmdr.json and Ghostty config; no app restart needed):")
        print("  cmdr reload-config")
    }

    /// Applies a setting change to the global cmdr.json through the same
    /// ``JSONConfigStore/apply(_:)`` path setting actions use.
    private func runConfigSettingChange(_ change: CmdrSettingChange, jsonOutput: Bool) throws {
        let store = JSONConfigStore(fileURL: CmdrConfigLocation().userConfigFile)
        let result: CmdrSettingChangeResult
        do {
            let liveValues = Self.configSettingLiveValues()
            result = try runConfigSettingsBlocking { try await store.apply(change, liveValues: liveValues) }
        } catch {
            throw CLIError(message: error.localizedDescription)
        }
        let changed = result.receipts.filter { $0.before != $0.installed }

        if jsonOutput {
            let paths: [[String: Any]] = result.receipts.map { receipt in
                var entry: [String: Any] = [
                    "path": receipt.path,
                    "changed": receipt.before != receipt.installed,
                ]
                if let value = result.installedValue(at: receipt.path) {
                    entry["value"] = value.jsonObject
                }
                return entry
            }
            print(jsonString([
                "ok": true,
                "file": store.fileURL.path,
                "paths": paths,
            ]))
            return
        }

        if changed.isEmpty {
            print("OK unchanged")
        }
        for receipt in changed {
            if let value = result.installedValue(at: receipt.path) {
                print("OK \(receipt.path) = \(value.jsonText)")
            } else {
                print("OK \(receipt.path) unset")
            }
        }
        print("path: \(Self.tildePath(store.fileURL.path))")
    }

    private func runConfigGetSetting(path: String, jsonOutput: Bool) throws {
        let store = JSONConfigStore(fileURL: CmdrConfigLocation().userConfigFile)
        let reading: CmdrSettingReading
        do {
            reading = try store.reading(at: path, liveValues: Self.configSettingLiveValues())
        } catch {
            throw CLIError(message: error.localizedDescription)
        }

        let source: String
        if reading.configured != nil {
            source = "cmdr.json"
        } else if reading.live != nil {
            source = "settings"
        } else {
            source = "default"
        }

        if jsonOutput {
            var payload: [String: Any] = [
                "path": reading.path,
                "file": store.fileURL.path,
                "configured": reading.configured != nil,
                "source": source,
            ]
            payload["value"] = reading.effective?.jsonObject ?? NSNull()
            if let defaultValue = reading.defaultValue {
                payload["default"] = defaultValue.jsonObject
            }
            print(jsonString(payload))
            return
        }

        let suffix: String
        switch source {
        case "settings": suffix = " (set in Settings, not cmdr.json)"
        case "default": suffix = " (default)"
        default: suffix = ""
        }
        print("\(reading.path) = \(reading.effective?.jsonText ?? "null")\(suffix)")
    }

    /// Reads settings the Settings window stored in the cmdr app's
    /// UserDefaults, so `get`, `toggle`, and `cycle` start from the value
    /// the app is using when cmdr.json doesn't set the key.
    private static func configSettingLiveValues() -> CmdrSettingLiveValues {
        .userDefaults(suiteName: CLISocketPathResolver.currentAppBundleIdentifier())
    }

    /// Bridges the actor-backed store to this synchronous command. The
    /// semaphore orders the result hand-off after the task's write.
    private func runConfigSettingsBlocking<T: Sendable>(
        _ work: @escaping @Sendable () async throws -> T
    ) throws -> T {
        let semaphore = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var output: Result<T, any Error>!
        Task {
            do { output = .success(try await work()) }
            catch { output = .failure(error) }
            semaphore.signal()
        }
        semaphore.wait()
        return try output.get()
    }

    /// Normalizes a user-supplied key to a supported editable font-size key, or nil if unsupported.
    private func canonicalFontSizeKey(_ raw: String) -> String? {
        switch raw.lowercased() {
        case CmdrGhosttyConfigSettingEditor.sidebarFontSizeKey:
            return CmdrGhosttyConfigSettingEditor.sidebarFontSizeKey
        case CmdrGhosttyConfigSettingEditor.surfaceTabBarFontSizeKey:
            return CmdrGhosttyConfigSettingEditor.surfaceTabBarFontSizeKey
        default:
            return nil
        }
    }

    private func fontSizeConfig(
        forKey key: String
    ) -> (defaultValue: Double, clamp: (Double) -> Double, format: (Double) -> String, parse: (String) -> Double?)? {
        switch key {
        case CmdrGhosttyConfigSettingEditor.sidebarFontSizeKey:
            return (
                CmdrGhosttyConfigSettingEditor.defaultSidebarFontSize,
                CmdrGhosttyConfigSettingEditor().clampedSidebarFontSize,
                CmdrGhosttyConfigSettingEditor().formattedSidebarFontSize,
                { CmdrGhosttyConfigSettingEditor().parsedSidebarFontSize(in: $0) }
            )
        case CmdrGhosttyConfigSettingEditor.surfaceTabBarFontSizeKey:
            return (
                CmdrGhosttyConfigSettingEditor.defaultSurfaceTabBarFontSize,
                CmdrGhosttyConfigSettingEditor().clampedSurfaceTabBarFontSize,
                CmdrGhosttyConfigSettingEditor().formattedSurfaceTabBarFontSize,
                { CmdrGhosttyConfigSettingEditor().parsedSurfaceTabBarFontSize(in: $0) }
            )
        default:
            return nil
        }
    }

    private func runConfigGetFontSize(forKey key: String, jsonOutput: Bool) throws {
        guard let descriptor = fontSizeConfig(forKey: key) else {
            throw CLIError(message: "Unknown font size key '\(key)'")
        }
        let url = try cmdrGhosttyConfigURLForCLI()
        let contents = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let configuredValue = descriptor.parse(contents)
        let effectiveValue = configuredValue ?? descriptor.defaultValue
        let formattedValue = descriptor.format(effectiveValue)

        if jsonOutput {
            var payload: [String: Any] = [
                "key": key,
                "value": effectiveValue,
                "formatted": formattedValue,
                "path": url.path,
                "configured": configuredValue != nil,
            ]
            if let configuredValue {
                payload["configured_value"] = configuredValue
            }
            print(jsonString(payload))
            return
        }

        print("\(key) = \(formattedValue)")
        print("path: \(Self.tildePath(url.path))")
    }

    private func runConfigSetFontSize(
        forKey key: String,
        rawValue: String,
        socketPath: String?,
        explicitPassword: String?,
        jsonOutput: Bool
    ) throws {
        guard let descriptor = fontSizeConfig(forKey: key) else {
            throw CLIError(message: "Unknown font size key '\(key)'")
        }
        guard let requestedValue = Double(rawValue), requestedValue.isFinite else {
            throw CLIError(message: "\(key) requires a numeric point size")
        }

        let value = descriptor.clamp(requestedValue)
        let formattedValue = descriptor.format(value)
        let url = try cmdrGhosttyConfigURLForCLI()
        try CmdrGhosttyConfigSettingEditor().writeSetting(
            key: key,
            value: formattedValue,
            to: url
        )

        let reloadResult = reloadConfigAfterFontSizeSet(
            socketPath: socketPath,
            explicitPassword: explicitPassword
        )

        if jsonOutput {
            var payload: [String: Any] = [
                "ok": true,
                "key": key,
                "value": value,
                "formatted": formattedValue,
                "path": url.path,
                "reload": reloadResult.status,
                "clamped": value != requestedValue,
            ]
            if let message = reloadResult.message {
                payload["reload_message"] = message
            }
            print(jsonString(payload))
            return
        }

        switch reloadResult.status {
        case "reloaded":
            print("OK \(key) = \(formattedValue) (reloaded)")
        case "failed":
            print("OK \(key) = \(formattedValue) (saved; reload failed)")
            if let message = reloadResult.message {
                print("reload: \(message)")
            }
            print("Run `cmdr config reload` after cmdr is running to apply it.")
        default:
            print("OK \(key) = \(formattedValue) (saved)")
            print("Run `cmdr config reload` to apply it.")
        }
        print("path: \(Self.tildePath(url.path))")
    }

    private func cmdrGhosttyConfigURLForCLI() throws -> URL {
        let fileManager = FileManager.default
        // Prefer an existing config at the fixed location, so `config get/set`
        // touches the same file the app reads. Fall back to the editable
        // target when none exists yet.
        return CmdrGhosttyConfigPathResolver().activeOrEditableConfigURL(
            fileManager: fileManager
        )
    }

    private func reloadConfigAfterFontSizeSet(
        socketPath: String?,
        explicitPassword: String?
    ) -> (status: String, message: String?) {
        guard let socketPath else {
            return ("skipped", nil)
        }
        do {
            let client = try connectClient(
                socketPath: socketPath,
                explicitPassword: explicitPassword,
                launchIfNeeded: false
            )
            defer { client.close() }
            let response = try client.send(command: "reload_config")
            if response.hasPrefix("ERROR:") {
                return ("failed", response)
            }
            return ("reloaded", response)
        } catch {
            return ("failed", Self.configDoctorErrorMessage(error))
        }
    }

}
