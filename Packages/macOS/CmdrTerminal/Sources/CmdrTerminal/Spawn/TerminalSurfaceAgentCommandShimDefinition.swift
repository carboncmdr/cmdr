/// Agent commands that cmdr can intercept with a per-surface launch shim.
public enum TerminalSurfaceAgentCommand: String, CaseIterable, Hashable, Sendable {
    case claude
    case codex
    case pi
    case amp
    case hermes
}

/// Describes one agent command intercepted by the shared per-surface shim path.
struct TerminalSurfaceAgentCommandShimDefinition: Sendable {
    let command: TerminalSurfaceAgentCommand
    let wrapperName: String
    let environmentVariablePrefix: String

    var commandName: String { command.rawValue }

    /// The single capability table for cmdr-managed agent launch wrappers.
    static let bundled: [Self] = [
        Self(
            command: .claude,
            wrapperName: "cmdr-claude-wrapper",
            environmentVariablePrefix: "CMDR_CLAUDE"
        ),
        Self(
            command: .codex,
            wrapperName: "cmdr-codex-wrapper",
            environmentVariablePrefix: "CMDR_CODEX"
        ),
        Self(
            command: .pi,
            wrapperName: "cmdr-pi-wrapper",
            environmentVariablePrefix: "CMDR_PI"
        ),
        Self(
            command: .amp,
            wrapperName: "cmdr-amp-wrapper",
            environmentVariablePrefix: "CMDR_AMP"
        ),
        Self(
            command: .hermes,
            wrapperName: "cmdr-hermes-agent-wrapper",
            environmentVariablePrefix: "CMDR_HERMES_AGENT"
        ),
    ]
}
