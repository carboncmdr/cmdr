import Foundation
import Testing

private let shellIntegrationFishExecutablePath = [
    "/opt/homebrew/bin/fish",
    "/usr/local/bin/fish",
    "/usr/bin/fish",
    "/bin/fish",
].first { FileManager.default.isExecutableFile(atPath: $0) }

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

struct ShellIntegrationSendTransportTests {






    private struct DeliveryResult {
        let delivered: String?
        let diagnostics: String
        let exitStatus: Int32
    }


    private static func tmuxEnvironmentRefreshScript(scriptFile: URL) -> String {
        """
        source '\(scriptFile.path)'
        tmux() {
          if [ "$1" = show-environment ]; then
            if [ "${2:-}" = -g ]; then
              printf '%s\\n' 'CMDR_SOCKET_PATH=127.0.0.1:63135' 'CMDR_SSH_ATTEMPT_ID=stale-attempt' 'CMDR_TAB_ID=stale-workspace' 'CMDR_TERMINAL_LIFECYCLE_ID=stale-lifecycle' 'CMDR_WORKSPACE_ID=stale-workspace'
            else
              printf '%s\\n' 'CMDR_SOCKET_PATH=127.0.0.1:55272' 'CMDR_SSH_ATTEMPT_ID=current-attempt' 'CMDR_TAB_ID=current-workspace' 'CMDR_TERMINAL_LIFECYCLE_ID=current-lifecycle' 'CMDR_WORKSPACE_ID=current-workspace'
            fi
          fi
        }
        _cmdr_tmux_sync_cmdr_environment
        printf 'workspace=%s\\nsocket=%s\\nlifecycle=%s\\nattempt=%s\\nsurface=%s\\npanel=%s\\n' \
          "${CMDR_WORKSPACE_ID:-<unset>}" "${CMDR_SOCKET_PATH:-<unset>}" \
          "${CMDR_TERMINAL_LIFECYCLE_ID:-<unset>}" "${CMDR_SSH_ATTEMPT_ID:-<unset>}" \
          "${CMDR_SURFACE_ID:-<unset>}" "${CMDR_PANEL_ID:-<unset>}"
        """
    }
}

/// Minimal blocking unix-socket listener: accepts one client, reads one line,
/// replies "OK" and closes so response-waiting clients exit promptly.
private final class UnixLineListener: @unchecked Sendable {
    private let serverFD: Int32
    private let received = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var line: String?

    init(path: String) throws {
        serverFD = socket(AF_UNIX, SOCK_STREAM, 0)
        guard serverFD >= 0 else { throw POSIXError(.EMFILE) }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path) - 1
        try path.withCString { cs in
            guard strlen(cs) <= maxLen else { throw POSIXError(.ENAMETOOLONG) }
            withUnsafeMutableBytes(of: &addr.sun_path) { raw in
                raw.baseAddress!.copyMemory(from: cs, byteCount: Int(strlen(cs)) + 1)
            }
        }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(serverFD, $0, size)
            }
        }
        guard bound == 0, listen(serverFD, 4) == 0 else {
            close(serverFD)
            throw POSIXError(.EADDRINUSE)
        }
        let fd = serverFD
        DispatchQueue.global().async { [weak self] in
            let client = accept(fd, nil, nil)
            guard client >= 0 else { return }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 1024)
            while !data.contains(0x0A) {
                let count = read(client, &buffer, buffer.count)
                guard count > 0 else { break }
                data.append(contentsOf: buffer[0..<count])
            }
            _ = "OK\n".withCString { write(client, $0, 3) }
            close(client)
            guard let self else { return }
            let text = String(decoding: data, as: UTF8.self)
            self.lock.lock()
            self.line = text.split(separator: "\n").first.map(String.init)
            self.lock.unlock()
            self.received.signal()
        }
    }

    func waitForLine(timeout: TimeInterval) -> String? {
        _ = received.wait(timeout: .now() + timeout)
        lock.lock()
        defer { lock.unlock() }
        return line
    }

    deinit { close(serverFD) }
}

/// A bound `default` tmux server socket in a private `TMUX_TMPDIR`. The shell
/// integrations publish cmdr environment to tmux only when the default
/// server's socket exists, so tests of the publish path need one rather than
/// relying on a tmux server the host may or may not be running.
final class TmuxDefaultServerSocketFixture {
    let tmuxTemporaryDirectory: URL
    private let serverFD: Int32

    init() throws {
        // Short root: the socket path must fit sockaddr_un.sun_path (104 bytes
        // on Darwin); the default temporaryDirectory under /var/folders can overflow it.
        let root = URL(fileURLWithPath: "/tmp", isDirectory: true)
            .appendingPathComponent("cmdr-tmx-\(UUID().uuidString.prefix(8))", isDirectory: true)
        let socketDirectory = root.appendingPathComponent("tmux-\(getuid())", isDirectory: true)
        try FileManager.default.createDirectory(
            at: socketDirectory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let socketPath = socketDirectory.appendingPathComponent("default").path

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            try? FileManager.default.removeItem(at: root)
            throw POSIXError(.EMFILE)
        }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let maxLength = MemoryLayout.size(ofValue: addr.sun_path) - 1
        let utf8 = Array(socketPath.utf8)
        guard utf8.count <= maxLength else {
            close(fd)
            try? FileManager.default.removeItem(at: root)
            throw POSIXError(.ENAMETOOLONG)
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: utf8)
            raw[utf8.count] = 0
        }
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0 else {
            close(fd)
            try? FileManager.default.removeItem(at: root)
            throw POSIXError(.EADDRINUSE)
        }
        serverFD = fd
        tmuxTemporaryDirectory = root
    }

    deinit {
        close(serverFD)
        try? FileManager.default.removeItem(at: tmuxTemporaryDirectory)
    }
}
