internal import Foundation

/// Builds the shared shell retry state machine for persistent SSH PTY attachment.
///
/// Both app-restored terminals and CLI-created attach commands use this builder
/// so retry limits, backoff, authentication phases, and exit-status handling
/// cannot drift between entrypoints.
public struct SSHPTYAttachRetryScriptBuilder: Sendable {
    /// Creates a persistent SSH PTY retry script builder.
    public init() {}

    /// Builds the shared launch acknowledgement retry functions.
    ///
    /// The caller defines ``<prefix>_register_attempt`` to invoke the local
    /// lifecycle RPC. A timeout is returned as the dedicated launch timeout
    /// status after three acknowledgement attempts; other failures retain
    /// their original status so stale lifecycle rejections remain terminal.
    ///
    /// - Parameter functionPrefix: The shell function prefix, such as
    ///   `cmdr_ssh` or `cmdr_ssh_attach`.
    /// - Returns: Shell lines for the bounded registration loop.
    public func launchRegistrationRetryLines(functionPrefix: String) -> [String] {
        [
            "\(functionPrefix)_registration_timed_out=0",
            "\(functionPrefix)_begin_attempt() { \(functionPrefix)_registration_timed_out=0; CMDR_SSH_ATTEMPT_ID=$(/usr/bin/uuidgen | /usr/bin/tr '[:upper:]' '[:lower:]') || return 1; export CMDR_SSH_ATTEMPT_ID; \(functionPrefix)_attempt_registration_retry=0; while :; do \(functionPrefix)_register_attempt; \(functionPrefix)_attempt_registration_status=$?; if [ \"$\(functionPrefix)_attempt_registration_status\" -eq 0 ]; then return 0; fi; \(functionPrefix)_attempt_registration_retry=$((\(functionPrefix)_attempt_registration_retry + 1)); if [ \"$\(functionPrefix)_attempt_registration_retry\" -ge 3 ]; then if [ \"$\(functionPrefix)_attempt_registration_status\" -eq \(SSHPTYAttachExitCode.launchAcknowledgementTimedOut.rawValue) ]; then \(functionPrefix)_registration_timed_out=1; fi; return \"$\(functionPrefix)_attempt_registration_status\"; fi; /bin/sleep 0.1; done; }",
        ]
    }

    /// Builds shell lines that retry PTY attachment and optional foreground authentication.
    ///
    /// The surrounding script supplies `cmdr_ssh_attach_foreground_auth` when
    /// `reauthenticates` is true and installs `cmdr_ssh_attach_signal_exit`
    /// before these lines execute.
    ///
    /// - Parameters:
    ///   - command: Shell command that performs one PTY attachment attempt.
    ///   - reauthenticates: Whether status 255 requires foreground authentication before reattaching.
    ///   - initialAuthentication: Whether the wrapper owns the initial foreground authentication
    ///     phase before its first attach. Compatibility callers that authenticate outside the
    ///     generated loop can disable this while retaining reauthentication after a later loss.
    /// - Returns: macOS `/bin/sh` lines implementing the shared retry state machine.
    public func lines(
        command: String,
        reauthenticates: Bool,
        initialAuthentication: Bool = true
    ) -> [String] {
        let reauthenticate = reauthenticates ? "cmdr_ssh_attach_reauth_required=1" : ":"
        let authPolicy = SSHForegroundAuthenticationRetryPolicy()
        let authenticationResult = authPolicy.persistentAuthenticationResultShellLine(
            variablePrefix: "cmdr_ssh_attach",
            terminalFailureCommand: "exit \"$cmdr_ssh_attach_status\""
        )
        let backoffBuilder = SSHRetryBackoffScriptBuilder(context: .attach)
        let initialReauthentication = reauthenticates && initialAuthentication ? 1 : 0
        let noProgressPolicy = SSHPTYAttachExitCode.noProgressShellPolicy()
        let retryStatusFormat = String(
            localized: "cli.sshPtyAttach.retryStatus",
            defaultValue: "[cmdr] SSH disconnected (%s); retry %s in %ss; input discarded."
        ).remoteCommandShellQuoted
        let hostUnreachableReason = String(
            localized: "cli.sshPtyAttach.retryReason.hostUnreachable",
            defaultValue: "host unreachable"
        ).remoteCommandShellQuoted
        let controlMasterReason = String(
            localized: "cli.sshPtyAttach.retryReason.controlMasterUnavailable",
            defaultValue: "SSH authentication/control unavailable"
        ).remoteCommandShellQuoted
        let daemonNotReadyReason = String(
            localized: "cli.sshPtyAttach.retryReason.daemonNotReady",
            defaultValue: "remote service is starting"
        ).remoteCommandShellQuoted
        let bridgeClosedReason = String(
            localized: "cli.sshPtyAttach.retryReason.bridgeClosed",
            defaultValue: "connection interrupted"
        ).remoteCommandShellQuoted
        let noProgressReason = String(
            localized: "cli.sshPtyAttach.retryReason.noProgress",
            defaultValue: "remote service made no progress"
        ).remoteCommandShellQuoted
        let launchAcknowledgementTimeoutReason = String(
            localized: "cli.sshPtyAttach.retryReason.launchAcknowledgementTimeout",
            defaultValue: "cmdr did not acknowledge the SSH launch"
        ).remoteCommandShellQuoted
        let launchAcknowledgementTimeoutLimitFormat = String(
            localized: "cli.sshPtyAttach.launchAcknowledgementTimeoutLimitReached",
            defaultValue: "[cmdr] SSH pane could not contact cmdr to start the remote session after %s attempts; reconnect to try again."
        ).remoteCommandShellQuoted
        let reconnectedFormat = String(
            localized: "cli.sshPtyAttach.reconnected",
            defaultValue: "[cmdr] remote PTY reconnected (attempt %s/%s)."
        ).remoteCommandShellQuoted
        let retryWithoutReauthenticationStatus =
            SSHPTYAttachExitCode.retryableWithoutReauthentication.rawValue
        let hostUnreachableStatus = SSHPTYAttachExitCode.hostUnreachable.rawValue
        let controlMasterUnavailableStatus = SSHPTYAttachExitCode.controlMasterUnavailable.rawValue
        let daemonNotReadyStatus = SSHPTYAttachExitCode.daemonNotReady.rawValue
        let authenticationRequiredStatus = SSHPTYAttachExitCode.authenticationRequired.rawValue
        let noProgressStatus = SSHPTYAttachExitCode.bridgeClosedWithoutProgress.rawValue
        let sessionRunningStatus = SSHPTYAttachExitCode.bridgeClosedSessionRunning.rawValue
        let transientStatus = SSHPTYAttachExitCode.retryableTransient.rawValue
        let launchAcknowledgementTimeoutStatus = SSHPTYAttachExitCode.launchAcknowledgementTimedOut.rawValue
        let terminalModeReset = SSHTerminalModeResetSequence().shellPrintfFormat.remoteCommandShellQuoted
        // Persisted launchers may predate the retry policy.  A missing or
        // malformed limit must fail closed to the same finite supervisor used
        // by newly generated SSH startup scripts; a well-formed larger budget
        // is honored up to the shared ceiling.
        let reconnectLimitLines = SSHReconnectBudget().limitNormalizationShellLines(
            variable: "cmdr_ssh_attach_reconnect_limit"
        )
        var lines = [
            "cmdr_ssh_attach_restore_terminal() { cmdr_ssh_attach_flush_status=0; if [ \"${cmdr_ssh_attach_input_paused:-0}\" = 1 ] && [ -n \"${cmdr_ssh_attach_cli:-}\" ]; then \"$cmdr_ssh_attach_cli\" __ssh-pty-flush-input <&0 >/dev/null 2>&1; cmdr_ssh_attach_flush_status=$?; fi; cmdr_ssh_attach_restore_status=0; if [ -n \"${cmdr_ssh_attach_terminal_state:-}\" ]; then /bin/stty \"$cmdr_ssh_attach_terminal_state\" <&0 2>/dev/null; cmdr_ssh_attach_restore_status=$?; fi; cmdr_ssh_attach_input_paused=0; if [ \"$cmdr_ssh_attach_flush_status\" -ne 0 ] || [ \"$cmdr_ssh_attach_restore_status\" -ne 0 ]; then cmdr_ssh_attach_terminal_control_failed=1; fi; }",
        ]
        lines.append(contentsOf: reconnectLimitLines)
        lines.append(contentsOf: [
            "cmdr_ssh_attach_reconnect_delay=\"${CMDR_SSH_RECONNECT_DELAY_SECONDS:-2}\"",
            "case \"$cmdr_ssh_attach_reconnect_delay\" in ''|*[!0-9]*|0*) cmdr_ssh_attach_reconnect_delay=2 ;; esac",
            "cmdr_ssh_attach_reconnect_max_delay=\"${CMDR_SSH_RECONNECT_MAX_DELAY_SECONDS:-30}\"",
            "case \"$cmdr_ssh_attach_reconnect_max_delay\" in ''|*[!0-9]*|0*) cmdr_ssh_attach_reconnect_max_delay=30 ;; esac",
            "if [ \"$cmdr_ssh_attach_reconnect_delay\" -gt \"$cmdr_ssh_attach_reconnect_max_delay\" ]; then cmdr_ssh_attach_reconnect_delay=\"$cmdr_ssh_attach_reconnect_max_delay\"; fi",
            "cmdr_ssh_attach_reconnect_initial_delay=\"$cmdr_ssh_attach_reconnect_delay\"",
            "cmdr_ssh_attach_retry_reason=\(bridgeClosedReason)",
            "cmdr_ssh_attach_suppress_replay=0",
        ])
        lines.append(contentsOf: noProgressPolicy.configurationLines)
        lines.append(contentsOf: [
            "cmdr_ssh_attach_no_progress_retry=0",
            "cmdr_ssh_attach_retry=0",
            "cmdr_ssh_attach_auth_retry=0",
            "cmdr_ssh_attach_auth_retry_limit=\(authPolicy.maximumConsecutiveTransientFailures)",
            "cmdr_ssh_attach_auth_succeeded=0",
            "cmdr_ssh_attach_reauth_required=\(initialReauthentication)",
            "cmdr_ssh_attach_auth_launching=0",
            "cmdr_ssh_attach_auth_event_token=",
            "CMDR_SSH_PTY_ATTACH_MANAGED_RECONNECT=1",
            "export CMDR_SSH_PTY_ATTACH_MANAGED_RECONNECT",
        ])
        lines.append(contentsOf: backoffBuilder.stateInitializationLines)
        // Host/daemon phases defer foreground auth after a known successful
        // authentication; explicit auth/control failures still take the auth
        // path, preventing credentialed sessions from silently wedging.
        lines.append(contentsOf: [
            "cmdr_ssh_attach_generate_auth_event_token() {",
            "  cmdr_ssh_attach_auth_event_token=",
            "  if [ -x /usr/bin/uuidgen ]; then cmdr_ssh_attach_auth_event_token=$(/usr/bin/uuidgen 2>/dev/null | /usr/bin/tr '[:upper:]' '[:lower:]' || true); fi",
            "  case \"$cmdr_ssh_attach_auth_event_token\" in ''|*[!A-Za-z0-9_-]*) cmdr_ssh_attach_auth_event_token= ;; esac",
            "  if [ -z \"$cmdr_ssh_attach_auth_event_token\" ] && [ -r /dev/urandom ] && [ -x /usr/bin/od ] && [ -x /usr/bin/tr ]; then cmdr_ssh_attach_auth_event_token=$(/usr/bin/od -An -N16 -tx1 /dev/urandom 2>/dev/null | /usr/bin/tr -d '[:space:]' || true); fi",
            "  case \"$cmdr_ssh_attach_auth_event_token\" in ''|*[!A-Za-z0-9_-]*) cmdr_ssh_attach_auth_event_token= ;; esac",
            "}",
            "while :; do",
            "  if [ \"$cmdr_ssh_attach_reauth_required\" -eq 1 ]; then",
            "    cmdr_ssh_attach_auth_launching=1",
            "    cmdr_ssh_attach_generate_auth_event_token",
            "    CMDR_SSH_AUTH_EVENT_TOKEN=\"$cmdr_ssh_attach_auth_event_token\"; export CMDR_SSH_AUTH_EVENT_TOKEN",
            "    ( cmdr_ssh_attach_foreground_auth ) <&0 &",
            "    cmdr_ssh_attach_auth_pid=$!",
            "    cmdr_ssh_attach_auth_launching=0",
            "    if [ -n \"${cmdr_ssh_attach_pending_signal:-}\" ]; then cmdr_ssh_attach_signal_exit \"$cmdr_ssh_attach_pending_signal\" \"${cmdr_ssh_attach_pending_signal_name:-TERM}\"; fi",
            "    wait \"$cmdr_ssh_attach_auth_pid\"; cmdr_ssh_attach_status=$?; cmdr_ssh_attach_auth_pid=; cmdr_ssh_attach_auth_event_token=; unset CMDR_SSH_AUTH_EVENT_TOKEN",
            "    \(authenticationResult)",
            "    case \"$cmdr_ssh_attach_status\" in 254) cmdr_ssh_attach_retry_reason=\(hostUnreachableReason) ;; 252) cmdr_ssh_attach_retry_reason=\(controlMasterReason) ;; esac",
            "  fi",
            "  if [ \"$cmdr_ssh_attach_reauth_required\" -eq 0 ]; then",
            "  if [ \"$cmdr_ssh_attach_retry\" -lt \"$cmdr_ssh_attach_reconnect_limit\" ]; then cmdr_ssh_attach_can_retry=1; else cmdr_ssh_attach_can_retry=0; fi",
            "  if [ -t 2 ]; then printf '\\r\\033[2K' >&2 || true; fi",
            "  CMDR_SSH_PTY_ATTACH_MANAGED_RECONNECT=1",
            "  CMDR_SSH_PTY_ATTACH_SUPPRESS_REPLAY=\"$cmdr_ssh_attach_suppress_replay\"",
            "  CMDR_SSH_PTY_ATTACH_WRAPPER_CAN_RETRY=\"$cmdr_ssh_attach_can_retry\"",
            "  CMDR_SSH_PTY_ATTACH_NO_PROGRESS_RETRY=\"$cmdr_ssh_attach_no_progress_retry\"",
            "  CMDR_SSH_PTY_ATTACH_NO_PROGRESS_LIMIT=\"$cmdr_ssh_attach_no_progress_limit\"",
            "  export CMDR_SSH_PTY_ATTACH_MANAGED_RECONNECT CMDR_SSH_PTY_ATTACH_SUPPRESS_REPLAY CMDR_SSH_PTY_ATTACH_WRAPPER_CAN_RETRY CMDR_SSH_PTY_ATTACH_NO_PROGRESS_RETRY CMDR_SSH_PTY_ATTACH_NO_PROGRESS_LIMIT",
            "  \(command)",
            "  cmdr_ssh_attach_status=$?",
            "  if [ \"$cmdr_ssh_attach_status\" -ne 0 ] && [ -t 2 ]; then printf \(terminalModeReset) >&2 || true; fi",
            "  if [ \"$cmdr_ssh_attach_status\" -eq \(launchAcknowledgementTimeoutStatus) ] && [ \"${cmdr_ssh_attach_registration_timed_out:-0}\" -ne 1 ]; then exit \"$cmdr_ssh_attach_status\"; fi",
            "  if [ \"$cmdr_ssh_attach_status\" -eq 0 ] && [ \"$cmdr_ssh_attach_retry\" -gt 0 ] && [ -t 2 ]; then printf '\\n\\033[32m%s\\033[0m\\n' \"$(printf \(reconnectedFormat) \"$cmdr_ssh_attach_retry\" \"$cmdr_ssh_attach_reconnect_limit\")\" >&2 || true; fi",
            "  case \"$cmdr_ssh_attach_status\" in",
            "    \(hostUnreachableStatus)) cmdr_ssh_attach_retry_reason=\(hostUnreachableReason); cmdr_ssh_attach_no_progress_retry=0; if [ \"$cmdr_ssh_attach_auth_succeeded\" -eq 0 ]; then \(reauthenticate); fi ;;",
            "    \(controlMasterUnavailableStatus)) cmdr_ssh_attach_retry_reason=\(controlMasterReason); cmdr_ssh_attach_no_progress_retry=0; \(reauthenticate) ;;",
            "    \(daemonNotReadyStatus)) cmdr_ssh_attach_retry_reason=\(daemonNotReadyReason); cmdr_ssh_attach_no_progress_retry=0; if [ \"$cmdr_ssh_attach_auth_succeeded\" -eq 0 ]; then \(reauthenticate); fi ;;",
            "    \(authenticationRequiredStatus)) cmdr_ssh_attach_retry_reason=\(controlMasterReason); cmdr_ssh_attach_no_progress_retry=0; \(reauthenticate) ;;",
            "    \(noProgressStatus)) cmdr_ssh_attach_retry_reason=\(noProgressReason); cmdr_ssh_attach_no_progress_retry=$((cmdr_ssh_attach_no_progress_retry + 1)); cmdr_ssh_attach_reconnect_delay=\"$cmdr_ssh_attach_reconnect_initial_delay\"; \(noProgressPolicy.limitReachedCommand) ;;",
            "    \(retryWithoutReauthenticationStatus)) cmdr_ssh_attach_retry_reason=\(daemonNotReadyReason); cmdr_ssh_attach_no_progress_retry=0 ;;",
            "    \(sessionRunningStatus)) cmdr_ssh_attach_retry_reason=\(bridgeClosedReason); cmdr_ssh_attach_no_progress_retry=0; cmdr_ssh_attach_reconnect_delay=\"$cmdr_ssh_attach_reconnect_initial_delay\" ;;",
            "    \(transientStatus)) cmdr_ssh_attach_retry_reason=\(bridgeClosedReason); cmdr_ssh_attach_no_progress_retry=0; \(reauthenticate) ;;",
            "    \(launchAcknowledgementTimeoutStatus)) cmdr_ssh_attach_retry_reason=\(launchAcknowledgementTimeoutReason); cmdr_ssh_attach_no_progress_retry=0 ;;",
            "    *) exit \"$cmdr_ssh_attach_status\" ;;",
            "  esac",
            "  fi",
            "  if [ \"$cmdr_ssh_attach_retry\" -ge \"$cmdr_ssh_attach_reconnect_limit\" ]; then if [ \"$cmdr_ssh_attach_status\" -eq \(launchAcknowledgementTimeoutStatus) ]; then printf '\\n\\033[31m%s\\033[0m\\n' \"$(printf \(launchAcknowledgementTimeoutLimitFormat) \"$cmdr_ssh_attach_reconnect_limit\")\" >&2 || true; fi; exit \"$cmdr_ssh_attach_status\"; fi",
            "  cmdr_ssh_attach_retry=$((cmdr_ssh_attach_retry + 1))",
            "  if [ \"$cmdr_ssh_attach_retry\" -gt 0 ]; then cmdr_ssh_attach_suppress_replay=1; fi",
            "  \(backoffBuilder.terminalInputModeResetLine)",
            "  if [ -t 2 ]; then printf '\\033[33m%s\\033[0m' \"$(printf \(retryStatusFormat) \"$cmdr_ssh_attach_retry_reason\" \"$cmdr_ssh_attach_retry\" \"$cmdr_ssh_attach_reconnect_delay\")\" >&2 || true; fi",
        ])
        lines.append(contentsOf: backoffBuilder.waitLines)
        lines.append(contentsOf: [
            "  if [ \"$cmdr_ssh_attach_reconnect_delay\" -lt \"$cmdr_ssh_attach_reconnect_max_delay\" ]; then cmdr_ssh_attach_reconnect_delay=$((cmdr_ssh_attach_reconnect_delay * 2)); if [ \"$cmdr_ssh_attach_reconnect_delay\" -gt \"$cmdr_ssh_attach_reconnect_max_delay\" ]; then cmdr_ssh_attach_reconnect_delay=\"$cmdr_ssh_attach_reconnect_max_delay\"; fi; fi",
            "done",
        ])
        return lines
    }
}
