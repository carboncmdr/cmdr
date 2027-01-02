import Foundation
import Testing
import CmdrTerminal

#if canImport(cmdr_DEV)
    @testable import cmdr_DEV
#elseif canImport(cmdr)
    @testable import cmdr
#endif

@Suite(.serialized)
struct ShellStartupMatrixTests {
    private struct ProcessRunResult {
        let status: Int32
        let stdout: String
        let stderr: String
        let timedOut: Bool
        let duration: TimeInterval
    }


    @Test
    func zshStartupPreservesUserZdotdirAndLoadsGhosttyIntegration() throws {
        let bundled = try makeBundledIntegrationDir(files: [".zshenv": "# cmdr zsh bootstrap stub\n"])
        defer { try? FileManager.default.removeItem(at: bundled.root) }
        let integrationDir = bundled.integrationDir
        var environment = [
            "ZDOTDIR": "/Users/example/.zsh",
            "GHOSTTY_RESOURCES_DIR": "/Applications/Ghostty.app/Contents/Resources",
        ]
        var protectedKeys: Set<String> = []

        let command = TerminalSurface.applyManagedShellSpecificStartupEnvironment(
            shell: "/bin/zsh",
            integrationDir: integrationDir,
            userGhosttyShellIntegrationMode: "detect",
            to: &environment,
            protectedKeys: &protectedKeys
        )

        expectEqual(command, nil)
        expectEqual(environment["ZDOTDIR"], integrationDir)
        expectEqual(environment["CMDR_ZSH_ZDOTDIR"], "/Users/example/.zsh")
        expectEqual(environment["CMDR_LOAD_GHOSTTY_ZSH_INTEGRATION"], "1")
        expectTrue(protectedKeys.isSuperset(of: ["ZDOTDIR", "CMDR_ZSH_ZDOTDIR", "CMDR_LOAD_GHOSTTY_ZSH_INTEGRATION"]))
    }

    @Test
    func zshStartupDoesNotPreserveGhosttyInjectedZdotdir() throws {
        let bundled = try makeBundledIntegrationDir(files: [".zshenv": "# cmdr zsh bootstrap stub\n"])
        defer { try? FileManager.default.removeItem(at: bundled.root) }
        let ghosttyResources = "/Applications/Ghostty.app/Contents/Resources"
        var environment = [
            "ZDOTDIR": "\(ghosttyResources)/shell-integration/zsh",
            "GHOSTTY_RESOURCES_DIR": ghosttyResources,
        ]
        var protectedKeys: Set<String> = []

        _ = TerminalSurface.applyManagedShellSpecificStartupEnvironment(
            shell: "/bin/zsh",
            integrationDir: bundled.integrationDir,
            userGhosttyShellIntegrationMode: "detect",
            to: &environment,
            protectedKeys: &protectedKeys
        )

        expectEqual(environment["CMDR_ZSH_ZDOTDIR"], nil)
        expectFalse(protectedKeys.contains("CMDR_ZSH_ZDOTDIR"))
    }

    @Test
    func bashStartupUsesBundledPromptCommandAndHonorsGhosttyMode() {
        let integrationDir = "/Applications/cmdr.app/Contents/Resources/shell-integration"
        var environment: [String: String] = [:]
        var protectedKeys: Set<String> = []

        _ = TerminalSurface.applyManagedShellSpecificStartupEnvironment(
            shell: "/opt/homebrew/bin/bash",
            integrationDir: integrationDir,
            userGhosttyShellIntegrationMode: "none",
            to: &environment,
            protectedKeys: &protectedKeys,
            readFile: { path in
                expectEqual(path, "\(integrationDir)/cmdr-bash-bootstrap.bash")
                return """
                # comment

                export CMDR_TEST=1
                   # indented comment
                cmdr-test-command
                """
            }
        )

        expectEqual(environment["CMDR_LOAD_GHOSTTY_BASH_INTEGRATION"], nil)
        expectEqual(environment["PROMPT_COMMAND"], "export CMDR_TEST=1\ncmdr-test-command")
        expectTrue(protectedKeys.contains("PROMPT_COMMAND"))
        expectFalse(protectedKeys.contains("CMDR_LOAD_GHOSTTY_BASH_INTEGRATION"))
    }

    @Test
    func fishStartupReturnsManagedCommandAndPreservesUserConfigHome() throws {
        let bundled = try makeBundledIntegrationDir(files: ["fish/config.fish": "# cmdr fish bootstrap stub\n"])
        defer { try? FileManager.default.removeItem(at: bundled.root) }
        let integrationDir = bundled.integrationDir
        let shell = "/opt/homebrew/bin/fish"
        var environment = ["XDG_CONFIG_HOME": "/Users/example/.config"]
        var protectedKeys: Set<String> = []

        let command = TerminalSurface.applyManagedShellSpecificStartupEnvironment(
            shell: shell,
            integrationDir: integrationDir,
            userGhosttyShellIntegrationMode: "detect",
            to: &environment,
            protectedKeys: &protectedKeys
        )

        expectEqual(command, TerminalSurface.managedFishShellCommand(shell: shell))
        expectEqual(environment["XDG_CONFIG_HOME"], "/Users/example/.config")
        expectEqual(environment["CMDR_FISH_INTEGRATION_FILE"], "\(integrationDir)/fish/config.fish")
        expectEqual(environment["CMDR_FISH_USER_CONFIG_ALREADY_LOADED"], "1")
    }

    @Test
    func nushellStartupReturnsManagedCommandEmbeddingBootstrapAndIntegration() throws {
        let bundled = try makeBundledIntegrationDir(files: [
            "nushell/cmdr-nushell-bootstrap.nu": """
            # cmdr nushell bootstrap stub
            def --env _cmdr_refront_cli_shims [] { $env._CMDR_TEST = "1" }

            _cmdr_refront_cli_shims
            """,
            "nushell/cmdr-nushell-integration.nu": "# cmdr nushell integration stub\n",
        ])
        defer { try? FileManager.default.removeItem(at: bundled.root) }
        let integrationDir = bundled.integrationDir
        let shell = "/opt/homebrew/bin/nu"
        let originalEnvironment = ["CUSTOM": "1"]
        var environment = originalEnvironment
        var protectedKeys: Set<String> = []

        let command = TerminalSurface.applyManagedShellSpecificStartupEnvironment(
            shell: shell,
            integrationDir: integrationDir,
            userGhosttyShellIntegrationMode: "detect",
            to: &environment,
            protectedKeys: &protectedKeys
        )

        let expectedPayload = "def --env _cmdr_refront_cli_shims [] { $env._CMDR_TEST = \"1\" }; "
            + "_cmdr_refront_cli_shims; "
            + "source \"\(integrationDir)/nushell/cmdr-nushell-integration.nu\""
        expectEqual(command, "'\(shell)' -l -e '\(expectedPayload)'")
        // Nushell startup is command-only: no env redirection like ZDOTDIR or
        // PROMPT_COMMAND.
        expectEqual(environment, originalEnvironment)
        expectTrue(protectedKeys.isEmpty)
    }

    @Test
    func nushellStartupOmitsIntegrationSourceWhenIntegrationFileIsMissing() throws {
        let bundled = try makeBundledIntegrationDir(files: [
            "nushell/cmdr-nushell-bootstrap.nu": "_cmdr_stub_statement\n",
        ])
        defer { try? FileManager.default.removeItem(at: bundled.root) }
        var environment: [String: String] = [:]
        var protectedKeys: Set<String> = []

        let command = TerminalSurface.applyManagedShellSpecificStartupEnvironment(
            shell: "/usr/local/bin/nu",
            integrationDir: bundled.integrationDir,
            userGhosttyShellIntegrationMode: "detect",
            to: &environment,
            protectedKeys: &protectedKeys
        )

        expectEqual(command, "'/usr/local/bin/nu' -l -e '_cmdr_stub_statement'")
    }

    @Test
    func nushellManagedCommandQuotesShellPathWithSpaces() {
        let command = TerminalSurface.managedNushellShellCommand(
            shell: "/Applications/cmdr DEV nush.app/Contents/nu",
            startupPayload: "print 1"
        )
        expectEqual(command, "'/Applications/cmdr DEV nush.app/Contents/nu' -l -e 'print 1'")
    }

    @Test
    func nushellStartupPayloadStripsCommentsAndBlankLinesAndStaysSingleLine() {
        let payload = TerminalSurface.nushellStartupPayload(
            bootstrapContents: """
            # comment

            statement-one
               # indented comment
            statement-two
            """,
            integrationDir: "/nonexistent",
            integrationFileIsReadable: { _ in false }
        )
        expectEqual(payload, "statement-one; statement-two")
        expectFalse(payload.contains("\n"))
    }

    @Test
    func nushellDoubleQuotedEscapesQuotesAndBackslashes() {
        expectEqual(
            TerminalSurface.nushellDoubleQuoted(#"/Apps/we"ird\dir"#),
            #""/Apps/we\"ird\\dir""#
        )
    }



    @Test(arguments: ["/bin/sh", "/bin/dash", "/bin/ksh", "/bin/tcsh", "/bin/csh", "/usr/local/bin/pwsh"])
    func unsupportedLocalShellsKeepEnvironmentUnchanged(shell: String) {
        let originalEnvironment = ["CUSTOM": "1"]
        var environment = originalEnvironment
        var protectedKeys: Set<String> = []

        let command = TerminalSurface.applyManagedShellSpecificStartupEnvironment(
            shell: shell,
            integrationDir: "/Applications/cmdr.app/Contents/Resources/shell-integration",
            userGhosttyShellIntegrationMode: "detect",
            to: &environment,
            protectedKeys: &protectedKeys
        )

        expectEqual(command, nil)
        expectEqual(environment, originalEnvironment)
        expectTrue(protectedKeys.isEmpty)
    }

    struct RemoteShellCase: Sendable, CustomTestStringConvertible {
        let name: String
        let expectedArgs: String
        var testDescription: String { name }
    }

    private struct GeneratedBootstrapResult {
        let home: URL
        let capture: String
        let resumeMarker: String
        let process: ProcessRunResult
    }


    private func writeExecutableShellFile(at url: URL, capturePath: URL) throws {
        try """
        #!/bin/sh
        {
          printf 'ARGS=%s\\n' "$*"
          printf 'PATH=%s\\n' "$PATH"
          printf 'CMDR_SOCKET_PATH=%s\\n' "$CMDR_SOCKET_PATH"
          printf 'GHOSTTY_SHELL_FEATURES=%s\\n' "$GHOSTTY_SHELL_FEATURES"
          printf 'CMDR_SHELL_INTEGRATION_DIR=%s\\n' "$CMDR_SHELL_INTEGRATION_DIR"
          printf 'ZDOTDIR=%s\\n' "$ZDOTDIR"
          printf 'CMDR_REAL_ZDOTDIR=%s\\n' "$CMDR_REAL_ZDOTDIR"
          printf 'CMDR_FISH_INTEGRATION_FILE=%s\\n' "$CMDR_FISH_INTEGRATION_FILE"
          printf 'CMDR_FISH_USER_CONFIG_ALREADY_LOADED=%s\\n' "$CMDR_FISH_USER_CONFIG_ALREADY_LOADED"
          printf 'PERSISTENT_PTY_EXEC_USED=%s\\n' "$CMDR_TEST_PERSISTENT_PTY_EXEC_USED"
          if [ -r "$CMDR_SHELL_INTEGRATION_DIR/cmdr-zsh-integration.zsh" ] && grep -q 'cmdr_zsh_marker=1' "$CMDR_SHELL_INTEGRATION_DIR/cmdr-zsh-integration.zsh"; then
            printf 'ZSH_INTEGRATION_HAS_MARKER=yes\\n'
          fi
          if [ -r "$CMDR_SHELL_INTEGRATION_DIR/cmdr-bash-integration.bash" ] && grep -q 'cmdr_bash_marker=1' "$CMDR_SHELL_INTEGRATION_DIR/cmdr-bash-integration.bash"; then
            printf 'BASH_INTEGRATION_HAS_MARKER=yes\\n'
          fi
          if [ -r "$CMDR_FISH_INTEGRATION_FILE" ] && grep -q 'CMDR_FISH_MARKER' "$CMDR_FISH_INTEGRATION_FILE"; then
            printf 'FISH_HAS_MARKER=yes\\n'
          fi
        } > "\(capturePath.path)"
        """
        .write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private func writePersistentPTYExecHelper(at url: URL) throws {
        try """
        #!/bin/sh
        [ "${1:-}" = "--internal-persistent-pty-exec" ] || exit 2
        shift
        executable="${1:-}"
        [ -n "$executable" ] || exit 2
        shift
        [ "${1:-}" = "$executable" ] || exit 2
        shift
        export CMDR_TEST_PERSISTENT_PTY_EXEC_USED=yes
        exec "$executable" "$@"
        """
        .write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private func writeExecutableCmdrFile(at url: URL, delay: TimeInterval) throws {
        try """
        #!/bin/sh
        if [ "$1" = "rpc" ]; then
          sleep \(String(format: "%.3f", delay))
        fi
        exit 0
        """
        .write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    /// Creates a real on-disk stand-in for the app bundle's
    /// `Resources/shell-integration` dir containing the given relative files,
    /// since the production code now verifies the bundled bootstrap exists
    /// before redirecting shell startup at it.
    private func makeBundledIntegrationDir(
        files: [String: String]
    ) throws -> (root: URL, integrationDir: String) {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory
            .appendingPathComponent("cmdr-shell-matrix-bundle-\(UUID().uuidString)")
        let integrationDir = root.appendingPathComponent("shell-integration")
        for (relativePath, contents) in files {
            let fileURL = integrationDir.appendingPathComponent(relativePath)
            try fileManager.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try contents.write(to: fileURL, atomically: true, encoding: .utf8)
        }
        return (root, integrationDir.path)
    }

    private static func supportedShellExecutable(named shellName: String) -> String? {
        let candidates: [String]
        switch shellName {
        case "zsh":
            candidates = ["/bin/zsh", "/usr/bin/zsh"]
        case "bash":
            candidates = ["/bin/bash", "/usr/bin/bash"]
        case "fish":
            candidates = ["/opt/homebrew/bin/fish", "/usr/local/bin/fish", "/usr/bin/fish", "/bin/fish"]
        default:
            return nil
        }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private func runProcess(
        executablePath: String,
        arguments: [String],
        timeout: TimeInterval
    ) -> ProcessRunResult {
        let process = Process()
        let start = Date()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        do {
            try process.run()
        } catch {
            return ProcessRunResult(
                status: -1,
                stdout: "",
                stderr: error.localizedDescription,
                timedOut: false,
                duration: Date().timeIntervalSince(start)
            )
        }

        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }
        let timedOut = process.isRunning
        if timedOut { process.terminate() }
        process.waitUntilExit()
        let stdoutData = stdout.fileHandleForReading.readDataToEndOfFile()
        let stderrData = stderr.fileHandleForReading.readDataToEndOfFile()
        return ProcessRunResult(
            status: process.terminationStatus,
            stdout: String(data: stdoutData, encoding: .utf8) ?? "",
            stderr: String(data: stderrData, encoding: .utf8) ?? "",
            timedOut: timedOut,
            duration: Date().timeIntervalSince(start)
        )
    }
}
