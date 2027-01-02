import Darwin
import Foundation
import os

nonisolated private let cliForwardingLogger = Logger(subsystem: "com.cmdrterm.app", category: "CLIForwarding")

/// How a launch of the cmdr GUI binary should be routed when its argv may
/// belong to the bundled command-line tool.
enum CLIForwardingDecision: Equatable, Sendable {
    case launchGUI
    case forwardToBundledCLI
    case failForwardingLoop

    private static let guiLaunchSentinels: Set<String> = ["DEV", "STAGING", "NIGHTLY", "RC"]

    init(arguments argv: [String], forwardingGuardIsSet: Bool) {
        if !Self.shouldForwardToBundledCLI(arguments: argv) {
            self = .launchGUI
        } else {
            self = forwardingGuardIsSet ? .failForwardingLoop : .forwardToBundledCLI
        }
    }

    static func shouldForwardToBundledCLI(arguments argv: [String]) -> Bool {
        guard argv.count > 1 else { return false }

        let first = argv[1]
        if first.isEmpty || first.hasPrefix("-") { return false }
        if first.contains("://") { return false }
        if guiLaunchSentinels.contains(first) { return false }

        return true
    }
}

enum CLIForwardingLaunchRouter {
    private static let guardKey = "CMDR_CLI_FORWARDED"

    /// Classifies a launch of the GUI binary via the pure argv/guard policy.
    static func forwardingDecision(
        arguments argv: [String],
        forwardingGuardIsSet: Bool
    ) -> CLIForwardingDecision {
        CLIForwardingDecision(arguments: argv, forwardingGuardIsSet: forwardingGuardIsSet)
    }

    /// If `argv` looks like a CLI invocation, exec the bundled CLI at
    /// `Contents/Resources/bin/cmdr` and never return. macOS-launch arguments
    /// (`-psn_...`, other `-` flags) and `cmdr://` URLs are left to the GUI.
    /// A CLI invocation that cannot be forwarded (the forwarding guard is
    /// already set) exits with an error instead of falling through to the GUI.
    static func forwardToBundledCLIIfNeeded(
        arguments argv: [String] = CommandLine.arguments,
        bundle: Bundle = .main,
        fileManager: FileManager = .default
    ) {
        switch forwardingDecision(arguments: argv, forwardingGuardIsSet: getenv(guardKey) != nil) {
        case .launchGUI:
            return
        case .failForwardingLoop:
            writeStderr(localizedForwardingLoopError())
            Darwin.exit(127)
        case .forwardToBundledCLI:
            break
        }

        guard let cliURL = bundledCLIURL(bundle: bundle, fileManager: fileManager) else {
            #if DEBUG
            let resourcePath = bundle.resourceURL?.appendingPathComponent("bin/cmdr").path ?? "<missing>"
            let executablePath = processExecutableURL()?.path ?? "<missing>"
            cliForwardingLogger.debug("bundled CLI not found for forwarding; bundleID=\(bundle.bundleIdentifier ?? "<missing>", privacy: .public) resourcePath=\(resourcePath, privacy: .public) executablePath=\(executablePath, privacy: .public)")
            #endif
            writeStderr(localizedMissingBundledCLIError())
            Darwin.exit(127)
        }

        guard var cArgs = makeCStringArguments(cliPath: cliURL.path, arguments: argv) else {
            writeStderr(localizedArgumentAllocationError())
            Darwin.exit(ENOMEM)
        }

        setenv(guardKey, "1", 1)

        let execErrno = cliURL.path.withCString { execPath in
            cArgs.withUnsafeMutableBufferPointer { buffer in
                Darwin.execv(execPath, buffer.baseAddress)
                return errno
            }
        }

        freeCStringArguments(cArgs)
        unsetenv(guardKey)

        let errorText = String(cString: strerror(execErrno))
        cliForwardingLogger.warning("failed to exec bundled CLI")
        #if DEBUG
        cliForwardingLogger.debug("failed to exec bundled CLI at \(cliURL.path, privacy: .public): \(errorText, privacy: .public)")
        #endif
        writeStderr(localizedExecFailureError())
        Darwin.exit(127)
    }

    /// Delegates the pure argv classification to ``CLIForwardingDecision``.
    static func shouldForwardToBundledCLI(arguments argv: [String]) -> Bool {
        CLIForwardingDecision.shouldForwardToBundledCLI(arguments: argv)
    }

    static func bundledCLIURL(
        bundle: Bundle = .main,
        fileManager: FileManager = .default,
        executableURL: URL? = processExecutableURL()
    ) -> URL? {
        let bundleCandidate = bundle.resourceURL?.appendingPathComponent("bin/cmdr")
        if let bundleCandidate, fileManager.isExecutableFile(atPath: bundleCandidate.path) {
            return bundleCandidate
        }

        guard let executableURL else { return nil }
        let resourcesURL = executableURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources")
        let executableCandidate = resourcesURL.appendingPathComponent("bin/cmdr")
        if fileManager.isExecutableFile(atPath: executableCandidate.path) {
            return executableCandidate
        }

        return nil
    }

    private static func makeCStringArguments(cliPath: String, arguments argv: [String]) -> [UnsafeMutablePointer<CChar>?]? {
        var cArgs: [UnsafeMutablePointer<CChar>?] = []

        guard let cliPathArgument = strdup(cliPath) else { return nil }
        cArgs.append(cliPathArgument)

        for arg in argv.dropFirst() {
            guard let duplicated = strdup(arg) else {
                freeCStringArguments(cArgs)
                return nil
            }
            cArgs.append(duplicated)
        }
        cArgs.append(nil)
        return cArgs
    }

    private static func freeCStringArguments(_ cArgs: [UnsafeMutablePointer<CChar>?]) {
        for ptr in cArgs where ptr != nil { free(ptr) }
    }

    private static func writeStderr(_ message: String) {
        fputs("\(message)\n", stderr)
        fflush(stderr)
    }

    private static func localizedMissingBundledCLIError() -> String {
        String(
            localized: "cli.forwarding.error.missingBundledCLI",
            defaultValue: "cmdr could not run this command from the app bundle. Reinstall cmdr or run the command from a standard cmdr CLI installation."
        )
    }

    private static func localizedArgumentAllocationError() -> String {
        String(
            localized: "cli.forwarding.error.allocateArguments",
            defaultValue: "cmdr could not start this command. Try again, or reinstall cmdr if the problem continues."
        )
    }

    private static func localizedExecFailureError() -> String {
        String(
            localized: "cli.forwarding.error.execFailed",
            defaultValue: "cmdr could not start the command-line tool from the app bundle. Reinstall cmdr or run the command from a standard cmdr CLI installation."
        )
    }

    /// User-facing message for a detected forwarding loop: the bundled CLI
    /// resolved back to the GUI binary, so the command cannot be handed off.
    private static func localizedForwardingLoopError() -> String {
        String(
            localized: "cli.forwarding.error.forwardingLoop",
            defaultValue: "cmdr could not hand this command to its bundled command-line tool because forwarding resolved back to the app itself. Reinstall cmdr or run the command from a standard cmdr CLI installation."
        )
    }

    private static func processExecutableURL() -> URL? {
        var size: UInt32 = 0
        _ = _NSGetExecutablePath(nil, &size)
        guard size > 0 else { return nil }

        var buffer = [CChar](repeating: 0, count: Int(size))
        guard _NSGetExecutablePath(&buffer, &size) == 0 else { return nil }
        return URL(fileURLWithPath: String(cString: buffer)).resolvingSymlinksInPath()
    }
}
