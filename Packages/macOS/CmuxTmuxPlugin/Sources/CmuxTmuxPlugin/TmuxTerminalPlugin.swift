public import CmuxFoundation
import CmuxSettings
public import Foundation

/// First-party plugin that runs each plain terminal in a persistent tmux
/// session so foreground processes survive an app restart.
///
/// Core only invokes the spawn hook; every tmux detail (enabling, session
/// naming, attach/create semantics, missing-tmux fallback) lives here.
public final class TmuxTerminalPlugin: CmuxPlugin, CmuxTerminalCommandProvider, @unchecked Sendable {
    /// Plugin identifier.
    public static let pluginID = "com.xhqing.cmux.tmux"

    /// Plugin metadata shown to the host.
    public let manifest = CmuxPluginManifest(
        id: TmuxTerminalPlugin.pluginID,
        displayName: "Tmux Sessions",
        version: "1.0.0",
        capabilities: ["terminal.spawn"]
    )

    /// Hook registration identifier.
    public var providerID: String { Self.pluginID }

    private let defaults: UserDefaults

    /// Creates the plugin.
    /// - Parameter defaults: Settings suite consulted at spawn time.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Wraps plain terminal launches in a tmux session when enabled.
    public func wrapTerminalCommand(
        cwd: String?,
        command: String,
        context: CmuxTerminalSpawnContext
    ) -> String? {
        let catalog = TmuxCatalogSection()
        guard catalog.enabled.value(in: defaults) else { return nil }
        // Explicit launch commands (agent resume, socket commands, layout
        // commands) and remote PTYs keep their own launch behavior.
        guard !context.hasExplicitCommand, !context.isRemoteTerminal else { return nil }
        let fallbackCommand = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fallbackCommand.isEmpty else { return nil }

        let sessionName = TmuxSessionNameResolver(
            prefix: catalog.sessionPrefix.value(in: defaults),
            template: catalog.sessionTemplate.value(in: defaults)
        ).sessionName(
            workspaceId: context.workspaceId,
            surfaceId: context.surfaceId
        )
        let builder = TmuxLaunchScriptBuilder()
        let script = builder.script(
            sessionName: sessionName,
            cwd: cwd,
            fallbackCommand: fallbackCommand,
            isRestore: context.isRestore
        )
        return builder.shellCommand(script: script)
    }
}
