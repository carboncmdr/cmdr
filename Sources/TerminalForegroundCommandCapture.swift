import Foundation

/// Resolves the shell command to save for each live terminal when capturing a
/// workspace action: the tty's foreground process argv, cleaned so re-running
/// it starts a fresh session.
enum TerminalForegroundCommandCapture {
    /// Maximum UTF-8 byte length for a command replayed by typing it into a fresh shell.
    ///
    /// Workspace layout replay writes the command plus a newline into a just-spawned
    /// shell pty. That tty is still in canonical mode, and macOS silently discards
    /// canonical input lines beyond MAX_CANON (1024 bytes) mid-token. The 1000-byte
    /// limit leaves room for the trailing newline and shell-integration prefix bytes.
    static let maxReplayableCommandUTF8Length = 1000

    /// Foreground, non-shell command lines keyed by tty device id.
    ///
    /// The foreground process snapshot service is not part of this slim build, so
    /// live command capture reports no commands and layout capture falls back to
    /// directories only.
    #if compiler(>=6.2)
    @concurrent
    #else
    @Sendable
    #endif
    static func liveCommands(forTTYDevices ttyDevices: Set<Int64>) async throws -> [Int64: String] {
        _ = ttyDevices
        return [:]
    }

    static func isShellProcessName(_ rawName: String) -> Bool {
        let name = rawName.hasPrefix("-") ? String(rawName.dropFirst()) : rawName
        return Self.shellNames.contains(name)
    }

    private static let shellNames: Set<String> = [
        "zsh", "bash", "fish", "sh", "dash", "tcsh", "csh", "ksh", "nu", "pwsh", "login",
    ]

    /// Turns a captured argv into a re-runnable one-liner. argv[0] is preserved
    /// verbatim for ordinary commands (it is the form the user invoked). Every
    /// token including the executable is shell-quoted so nothing replays as
    /// shell syntax.
    static func commandLine(fromArgv argv: [String]) -> String? {
        guard let executable = argv.first, !executable.isEmpty else { return nil }
        let executableName = (executable as NSString).lastPathComponent
        guard !executableName.isEmpty, !isShellProcessName(executableName) else { return nil }
        return argv.map(shellQuoted).joined(separator: " ")
    }

    /// Maps a foreground executable basename to a known agent kind.
    static func knownAgentKind(forExecutableName name: String) -> String? {
        if knownAgentExecutables.contains(name) {
            return name
        }
        if let alias = agentExecutableAliases[name] {
            return alias
        }
        if name.hasPrefix("grok-") {
            return "grok"
        }
        return nil
    }

    private static let knownAgentExecutables: Set<String> = [
        "claude", "codex", "cursor", "opencode", "rovodev", "grok", "pi",
        "antigravity", "kimi", "muse", "ollama",
    ]

    private static let agentExecutableAliases: [String: String] = [
        "agy": "antigravity",
        "omp": "pi",
        "acli": "rovodev",
        "cursor-agent": "cursor",
        "hermes": "hermes-agent",
        "kimi-cli": "kimi",
        "kimi-code": "kimi",
    ]

    private static let unquotedArgumentScalars: CharacterSet = {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "._-/=:,@+%")
        return allowed
    }()

    static func shellQuoted(_ argument: String) -> String {
        guard !argument.isEmpty else { return "''" }
        if argument.unicodeScalars.allSatisfy({ unquotedArgumentScalars.contains($0) }) {
            return argument
        }
        return "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
