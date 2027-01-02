import Foundation
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

struct CmdrConfigActionSaverTests {

    private func temporaryRoot(_ label: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "cmdr-action-saver-\(label)-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    // MARK: - Slugs and ids

    @Test func slugForTitle() {
        #expect(CmdrConfigActionSaver.slug(forTitle: "My Dev Setup!") == "my-dev-setup")
        #expect(CmdrConfigActionSaver.slug(forTitle: "  --  ") == "workspace")
        #expect(CmdrConfigActionSaver.slug(forTitle: "日本語 Dev") == "日本語-dev")
    }

    @Test func uniqueActionID() {
        #expect(CmdrConfigActionSaver.uniqueActionID(forTitle: "Dev", existingIDs: []) == "dev")
        #expect(
            CmdrConfigActionSaver.uniqueActionID(forTitle: "Dev", existingIDs: ["dev", "dev-2"]) == "dev-3"
        )
    }

    // MARK: - Saving


    @Test func saveRejectsNonObjectActionsBlock() throws {
        let root = try temporaryRoot("nonobject")
        defer { try? FileManager.default.removeItem(at: root) }
        let configPath = root.appendingPathComponent("cmdr.json").path
        let original = "{\n  \"actions\": [\"not\", \"an\", \"object\"]\n}\n"
        try original.write(toFile: configPath, atomically: true, encoding: .utf8)

        #expect(throws: (any Error).self) {
            try CmdrConfigActionSaver.saveWorkspaceAction(
                title: "Nope",
                definition: CmdrWorkspaceDefinition(name: "Nope"),
                globalConfigPath: configPath
            )
        }
        #expect(try String(contentsOfFile: configPath, encoding: .utf8) == original)
    }

    @Test func saveRejectsUnparseableConfig() throws {
        let root = try temporaryRoot("unparseable")
        defer { try? FileManager.default.removeItem(at: root) }
        let configPath = root.appendingPathComponent("cmdr.json").path
        let original = "{ \"actions\": tru }\n"
        try original.write(toFile: configPath, atomically: true, encoding: .utf8)

        #expect(throws: (any Error).self) {
            try CmdrConfigActionSaver.saveWorkspaceAction(
                title: "Nope",
                definition: CmdrWorkspaceDefinition(name: "Nope"),
                globalConfigPath: configPath
            )
        }
        // Broken user content must survive byte-identical.
        #expect(try String(contentsOfFile: configPath, encoding: .utf8) == original)
    }

    @Test func savePreservesSymlinkedConfig() throws {
        let root = try temporaryRoot("symlink")
        defer { try? FileManager.default.removeItem(at: root) }
        let realConfig = root.appendingPathComponent("dotfiles-cmdr.json")
        try "{}\n".write(to: realConfig, atomically: true, encoding: .utf8)
        let linkPath = root.appendingPathComponent("cmdr.json").path
        try FileManager.default.createSymbolicLink(
            atPath: linkPath,
            withDestinationPath: realConfig.path
        )

        _ = try CmdrConfigActionSaver.saveWorkspaceAction(
            title: "Linked",
            definition: CmdrWorkspaceDefinition(name: "Linked"),
            globalConfigPath: linkPath
        )

        let attributes = try FileManager.default.attributesOfItem(atPath: linkPath)
        #expect(attributes[.type] as? FileAttributeType == .typeSymbolicLink)
        let saved = try String(contentsOf: realConfig, encoding: .utf8)
        #expect(saved.contains("\"linked\""))
    }

    @Test func saveRespectsReservedIDs() throws {
        let root = try temporaryRoot("reserved")
        defer { try? FileManager.default.removeItem(at: root) }
        let configPath = root.appendingPathComponent("cmdr.json").path

        let result = try CmdrConfigActionSaver.saveWorkspaceAction(
            title: "Dev",
            definition: CmdrWorkspaceDefinition(name: "Dev"),
            globalConfigPath: configPath,
            reservedActionIDs: ["dev"]
        )
        #expect(result.actionID == "dev-2", "id reserved by the active store must not be reused")
    }


    // MARK: - Deleting





    @Test func deleteMissingActionThrowsAndPreservesFile() throws {
        let root = try temporaryRoot("delete-missing")
        defer { try? FileManager.default.removeItem(at: root) }
        let configPath = root.appendingPathComponent("cmdr.json").path
        let original = "{\n  \"actions\": {}\n}\n"
        try original.write(toFile: configPath, atomically: true, encoding: .utf8)

        #expect(throws: (any Error).self) {
            try CmdrConfigActionSaver.deleteAction(id: "ghost", globalConfigPath: configPath)
        }
        #expect(try String(contentsOfFile: configPath, encoding: .utf8) == original)
    }

    // MARK: - Foreground command capture

    @Test func commandLinePreservesInvocationFormAndQuotes() {
        #expect(TerminalForegroundCommandCapture.commandLine(fromArgv: ["htop"]) == "htop")
        #expect(
            TerminalForegroundCommandCapture.commandLine(fromArgv: ["./gradlew", "test"]) == "./gradlew test"
        )
        #expect(
            TerminalForegroundCommandCapture.commandLine(fromArgv: ["/usr/bin/npm", "run", "dev server"])
                == "/usr/bin/npm run 'dev server'"
        )
        #expect(
            TerminalForegroundCommandCapture.commandLine(fromArgv: ["/Apps/My Tool.app/Contents/MacOS/my tool", "--flag"])
                == "'/Apps/My Tool.app/Contents/MacOS/my tool' --flag"
        )
        #expect(TerminalForegroundCommandCapture.commandLine(fromArgv: ["-zsh"]) == nil)
        #expect(TerminalForegroundCommandCapture.commandLine(fromArgv: ["/bin/zsh"]) == nil)
        #expect(TerminalForegroundCommandCapture.commandLine(fromArgv: []) == nil)
    }

    @Test func commandLineStripsAgentResumeArtifacts() {
        #expect(
            TerminalForegroundCommandCapture.commandLine(fromArgv: [
                "/opt/homebrew/bin/claude", "--resume", "abc-123", "--dangerously-skip-permissions",
            ]) == "/opt/homebrew/bin/claude --dangerously-skip-permissions"
        )
        #expect(
            TerminalForegroundCommandCapture.commandLine(fromArgv: [
                "codex", "resume", "0199d9c1", "--yolo",
            ]) == "codex --yolo"
        )
        #expect(
            TerminalForegroundCommandCapture.commandLine(fromArgv: [
                "mytool", "--resume", "state.bin",
            ]) == "mytool --resume state.bin"
        )
        #expect(
            TerminalForegroundCommandCapture.commandLine(fromArgv: [
                "agy", "--continue", "old-conversation", "--sandbox", "danger-full-access",
            ]) == "agy --sandbox danger-full-access"
        )
    }

    @Test func commandLineStripsNodeCodexCmdrHooksAndResume() {
        let command = TerminalForegroundCommandCapture.commandLine(fromArgv: nodeWrappedCodexHookArgv())
        #expect(command?.hasPrefix("node /opt/homebrew/lib/node_modules/@openai/codex/bin/codex ") == true)
        #expect(command?.contains("cmdr-codex-hook") == false)
        #expect(command?.contains("019dad34-d218-7943-b81a-eddac5c87951") == false)
        #expect(command?.contains("--model gpt-5.5") == true)
    }

    @Test func commandLinePreservesNodeClaudeRuntimeAndUserSettingsOnly() {
        let mergedHookSettings = #"{"env":{"USER_FLAG":"1"},"preferredNotifChannel":"notifications_disabled","hooks":{"SessionStart":[{"matcher":"","hooks":[{"type":"command","command":"\"${CMDR_CLAUDE_HOOK_CMDR_BIN:-cmdr}\" hooks claude session-start","timeout":10}]}]}}"#
        let command = TerminalForegroundCommandCapture.commandLine(fromArgv: [
            "node", "/opt/homebrew/lib/node_modules/@anthropic-ai/claude-code/cli.js",
            "--settings", mergedHookSettings, "--model", "claude-fable-5",
        ])
        #expect(command?.hasPrefix("node /opt/homebrew/lib/node_modules/@anthropic-ai/claude-code/cli.js --settings ") == true)
        #expect(command?.contains("USER_FLAG") == true)
        #expect(command?.contains("hooks claude session-start") == false)
        #expect(command?.hasPrefix("claude --settings") == false)
    }


    @Test func commandLineKeepsClaudeDirectBinaryBehavior() {
        #expect(
            TerminalForegroundCommandCapture.commandLine(fromArgv: [
                "/Users/u/.local/bin/claude",
                "--dangerously-skip-permissions",
                "--model",
                "claude-fable-5",
                "--effort",
                "high",
            ]) == "/Users/u/.local/bin/claude --dangerously-skip-permissions --model claude-fable-5 --effort high"
        )
    }

    @Test func commandLineStripsNativeClaudeCmdrHookSettingsWithoutRewritingExecutable() {
        let mergedHookSettings = #"{"env":{"USER_FLAG":"1"},"preferredNotifChannel":"notifications_disabled","hooks":{"SessionStart":[{"matcher":"","hooks":[{"type":"command","command":"\"${CMDR_CLAUDE_HOOK_CMDR_BIN:-cmdr}\" hooks claude session-start","timeout":10}]}]}}"#
        let command = TerminalForegroundCommandCapture.commandLine(fromArgv: [
            "/opt/homebrew/bin/claude", "--settings", mergedHookSettings, "--model", "claude-fable-5",
        ])
        #expect(command?.hasPrefix("/opt/homebrew/bin/claude --settings ") == true)
        #expect(command?.contains("USER_FLAG") == true)
        #expect(command?.contains("hooks claude session-start") == false)
        #expect(command?.hasPrefix("claude ") == false)
    }

    @Test func knownAgentKindCoversAliasesAndArchSuffixedBuilds() {
        #expect(TerminalForegroundCommandCapture.knownAgentKind(forExecutableName: "claude") == "claude")
        #expect(TerminalForegroundCommandCapture.knownAgentKind(forExecutableName: "agy") == "antigravity")
        #expect(TerminalForegroundCommandCapture.knownAgentKind(forExecutableName: "cursor-agent") == "cursor")
        #expect(TerminalForegroundCommandCapture.knownAgentKind(forExecutableName: "grok-macos-aarch64") == "grok")
        // Registry-owned kinds are omitted from allCases but must still match.
        #expect(TerminalForegroundCommandCapture.knownAgentKind(forExecutableName: "pi") == "pi")
        #expect(TerminalForegroundCommandCapture.knownAgentKind(forExecutableName: "grok") == "grok")
        #expect(TerminalForegroundCommandCapture.knownAgentKind(forExecutableName: "antigravity") == "antigravity")
        #expect(TerminalForegroundCommandCapture.knownAgentKind(forExecutableName: "mytool") == nil)
    }

    @Test func snapshotDisclosuresListEveryPersistedCommandURLAndEnvKey() {
        let snapshot = WorkspaceConfigActionSnapshot(
            definition: CmdrWorkspaceDefinition(
                name: "W",
                env: ["API_TOKEN": "secret"],
                layout: .split(CmdrSplitDefinition(
                    direction: .horizontal,
                    split: 0.5,
                    children: [
                        .pane(CmdrPaneDefinition(surfaces: [
                            CmdrSurfaceDefinition(type: .terminal, command: "claude", env: ["RUST_LOG": "debug"])
                        ])),
                        .pane(CmdrPaneDefinition(surfaces: [
                            CmdrSurfaceDefinition(type: .browser, url: "https://example.com/callback?code=abc"),
                            CmdrSurfaceDefinition(type: .terminal, command: "curl -H 'Authorization: Bearer x'"),
                        ])),
                    ]
                ))
            ),
            skippedPanelCount: 0
        )
        #expect(snapshot.capturedCommands == ["claude", "curl -H 'Authorization: Bearer x'"])
        #expect(snapshot.capturedURLs == ["https://example.com/callback?code=abc"])
        #expect(snapshot.capturedEnvironmentKeys == ["API_TOKEN", "RUST_LOG"])

        let plain = WorkspaceConfigActionSnapshot(
            definition: CmdrWorkspaceDefinition(name: "P"),
            skippedPanelCount: 0
        )
        #expect(plain.capturedCommands == [])
        #expect(plain.capturedURLs == [])
        #expect(plain.capturedEnvironmentKeys == [])
    }

    @Test func snapshotReportsOversizedCommands() {
        let exactLimit = String(repeating: "a", count: TerminalForegroundCommandCapture.maxReplayableCommandUTF8Length)
        let oversized = exactLimit + "b"
        let snapshot = WorkspaceConfigActionSnapshot(
            definition: CmdrWorkspaceDefinition(
                name: "W",
                setup: oversized,
                layout: .pane(CmdrPaneDefinition(surfaces: [
                    CmdrSurfaceDefinition(type: .terminal, command: exactLimit),
                    CmdrSurfaceDefinition(type: .terminal, command: oversized),
                ]))
            ),
            skippedPanelCount: 0
        )
        #expect(snapshot.oversizedCommands == [oversized, oversized])
    }

    private func nodeWrappedCodexHookArgv() -> [String] {
        [
            "node",
            "/opt/homebrew/lib/node_modules/@openai/codex/bin/codex",
            "--enable",
            "hooks",
            "--dangerously-bypass-hook-trust",
            "-c",
            "hooks.SessionStart=[{hooks=[{type=\"command\",command='''/Users/u/.cmdr/hooks/cmdr-codex-hook-session-start.sh''',timeout=10000}]}]",
            "-c",
            "hooks.UserPromptSubmit=[{hooks=[{type=\"command\",command='''/Users/u/.cmdr/hooks/cmdr-codex-hook-user-prompt-submit.sh''',timeout=10000}]}]",
            "-c",
            "hooks.PreToolUse=[{hooks=[{type=\"command\",command='''/Users/u/.cmdr/hooks/cmdr-codex-hook-pre-tool-use.sh''',timeout=10000}]}]",
            "-c",
            "hooks.PostToolUse=[{hooks=[{type=\"command\",command='''/Users/u/.cmdr/hooks/cmdr-codex-hook-post-tool-use.sh''',timeout=10000}]}]",
            "-c",
            "hooks.Notification=[{hooks=[{type=\"command\",command='''/Users/u/.cmdr/hooks/cmdr-codex-hook-notification.sh''',timeout=10000}]}]",
            "-c",
            "hooks.Stop=[{hooks=[{type=\"command\",command='''/Users/u/.cmdr/hooks/cmdr-codex-hook-stop.sh''',timeout=10000}]}]",
            "resume",
            "019dad34-d218-7943-b81a-eddac5c87951",
            "--dangerously-bypass-approvals-and-sandbox",
            "--model",
            "gpt-5.5",
            "-c",
            "model_reasoning_effort=xhigh",
        ]
    }

}
