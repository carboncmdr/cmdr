internal import Foundation

/// Builds a terminal-attached tmux session launcher with shell integration.
///
/// A new session receives the supplied shell command for both its first pane
/// and future windows. Before attaching an existing session, its cmdr workspace
/// environment is rebound to the current relay without changing user options
/// or already-running commands.
public struct RemoteTmuxSessionCommandBuilder: Sendable {
    private let sessionName: String
    private let shellCommand: String

    /// Creates a named tmux session launcher.
    ///
    /// - Parameters:
    ///   - sessionName: Validated exact tmux session name.
    ///   - shellCommand: Shell command used for panes in a newly created session.
    public init(sessionName: String, shellCommand: String) {
        self.sessionName = sessionName
        self.shellCommand = shellCommand
    }

    /// A shell-quoted command that creates or attaches to the named session.
    public var remoteShellCommand: String {
        let resolver = RemoteExecutableCommandBuilder(
            executableName: "tmux",
            notFoundSentinel: RemoteTmuxCommandBuilder.notFoundSentinel
        )
        var scriptLines = [
            "cmdr_session_name=$1",
            "cmdr_shell_command=$2",
            "cmdr_session_target=\"=$cmdr_session_name\"",
            "cmdr_tmux=\"$(\(resolver.resolutionProbeShellCommand))\" || exit $?",
            "if \"$cmdr_tmux\" has-session -t \"$cmdr_session_target\" 2>/dev/null; then",
        ]
        scriptLines.append(contentsOf: Self.workspaceEnvironmentRebindingLines.map { "  " + $0 })
        scriptLines += [
            "  exec \"$cmdr_tmux\" attach-session -t \"$cmdr_session_target\"",
            "fi",
            "if \"$cmdr_tmux\" new-session -d \(Self.newSessionEnvironmentArguments) -s \"$cmdr_session_name\" \"$cmdr_shell_command\"; then",
        ]
        scriptLines.append(contentsOf: Self.workspaceEnvironmentRebindingLines.map { "  " + $0 })
        scriptLines += [
            "  \"$cmdr_tmux\" set-option -t \"$cmdr_session_target:\" default-command \"$cmdr_shell_command\" >/dev/null || exit $?",
            "fi",
            "exec \"$cmdr_tmux\" attach-session -t \"$cmdr_session_target\"",
        ]
        let script = scriptLines.joined(separator: "\n")
        return ([
            "/bin/sh",
            "-c",
            script,
            "cmdr-remote-tmux-session",
            sessionName,
            shellCommand,
        ])
        .map(\.remoteCommandShellQuoted)
        .joined(separator: " ")
    }

    private static let workspaceEnvironmentKeys = [
        "CMDR_BUNDLED_CLI_PATH",
        "CMDR_PERSISTENT_PTY_EXEC_HELPER",
        "CMDR_SHELL_INTEGRATION",
        "CMDR_SHELL_INTEGRATION_DIR",
        "CMDR_SOCKET_PATH",
        "CMDR_SSH_ATTEMPT_ID",
        "CMDR_TAB_ID",
        "CMDR_TERMINAL_LIFECYCLE_ID",
        "CMDR_WORKSPACE_ID",
    ]

    private static let surfaceEnvironmentKeys = [
        "CMDR_PANEL_ID",
        "CMDR_SURFACE_ID",
    ]

    private static let transientEnvironmentKeys = [
        "CMDR_INITIAL_COMMAND_FILE",
    ]

    private static var workspaceEnvironmentRebindingLines: [String] {
        workspaceEnvironmentKeys.map { key in
            "if [ \"${\(key)+x}\" = x ]; then \"$cmdr_tmux\" set-environment -t \"$cmdr_session_target\" \(key) \"$\(key)\" >/dev/null || exit $?; else \"$cmdr_tmux\" set-environment -t \"$cmdr_session_target\" -u \(key) >/dev/null || exit $?; fi"
        } + transientEnvironmentClearingLines + surfaceEnvironmentClearingLines
    }

    private static var newSessionEnvironmentArguments: String {
        let workspaceArguments = workspaceEnvironmentKeys.map { key in
            "-e \"\(key)=${\(key)-}\""
        }
        let transientArguments = transientEnvironmentKeys.map { key in
            "-e \"\(key)=${\(key)-}\""
        }
        let surfaceArguments = surfaceEnvironmentKeys.map { key in
            "-e \"\(key)=\""
        }
        return (workspaceArguments + transientArguments + surfaceArguments).joined(separator: " ")
    }

    private static var transientEnvironmentClearingLines: [String] {
        transientEnvironmentKeys.map { key in
            "\"$cmdr_tmux\" set-environment -t \"$cmdr_session_target\" -u \(key) >/dev/null || exit $?"
        }
    }

    private static var surfaceEnvironmentClearingLines: [String] {
        surfaceEnvironmentKeys.map { key in
            "\"$cmdr_tmux\" set-environment -t \"$cmdr_session_target\" -u \(key) >/dev/null || exit $?"
        }
    }
}
