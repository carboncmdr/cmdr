import Darwin
import Foundation
import Testing

@Suite(.serialized)
struct CLISplitMoveCommandTests {
    @Test func helpPrintsChineseUsageWithoutSocket() throws {
        let result = try Self.runCLI(arguments: ["split-move", "--help"])

        #expect(!result.timedOut, Comment(rawValue: result.output))
        #expect(result.status == 0, Comment(rawValue: result.output))
        #expect(result.output.contains("用法: split-move [left|right|up|down] [选项]（方向默认 right）"))
        #expect(result.output.contains("退出码: 0 成功 / 2 参数错 / 3 找不到 surface 或 cmux / 4 源 pane 只剩一个 tab / 5 cmux 失败"))
        #expect(result.output.contains("cmux new-surface --type terminal --pane"))
    }

    @Test func unknownArgumentExitsTwo() throws {
        let result = try Self.runCLI(arguments: ["split-move", "--typo"])

        #expect(!result.timedOut, Comment(rawValue: result.output))
        #expect(result.status == 2, Comment(rawValue: result.output))
        #expect(result.output.contains("未知参数：--typo"))
        #expect(result.output.contains("用法: split-move"))
    }

    @Test func invalidFocusExitsTwo() throws {
        let result = try Self.runCLI(arguments: [
            "split-move", "--surface", "surface:7", "--focus", "yes",
        ])

        #expect(!result.timedOut, Comment(rawValue: result.output))
        #expect(result.status == 2, Comment(rawValue: result.output))
        #expect(result.output.contains("--focus 只接受 true 或 false，收到：yes"))
    }

    @Test func missingSurfaceExitsThree() throws {
        let result = try Self.runCLI(arguments: ["split-move"])

        #expect(!result.timedOut, Comment(rawValue: result.output))
        #expect(result.status == 3, Comment(rawValue: result.output))
        #expect(result.output.contains("拿不到要搬的 surface"))
    }

    @Test func surfaceNotFoundInWorkspaceExitsThree() throws {
        let socketPath = Self.socketPath("missing")
        let server = try CLISplitMoveMockServer(
            socketPath: socketPath,
            paneListPayloads: [[]]
        )
        server.start()
        defer { server.stop() }

        let result = try Self.runCLI(
            arguments: ["split-move", "--surface", "surface:9", "--workspace", Self.workspaceID],
            socketPath: socketPath
        )

        #expect(server.waitUntilFinished(timeout: 5))
        #expect(!result.timedOut, Comment(rawValue: result.output))
        #expect(result.status == 3, Comment(rawValue: result.output))
        #expect(result.output.contains("在 workspace \(Self.workspaceID) 里找不到 surface surface:9"))
        #expect(try server.requestMethods() == ["pane.list"])
    }

    @Test func singleTabPaneExitsFourWithTips() throws {
        let socketPath = Self.socketPath("single")
        let server = try CLISplitMoveMockServer(
            socketPath: socketPath,
            paneListPayloads: [[Self.paneRow(
                ref: "pane:1",
                index: 0,
                surfaceIDs: [Self.surfaceID],
                surfaceRefs: ["surface:7"],
                selectedRef: "surface:7",
                surfaceCount: 1
            )]]
        )
        server.start()
        defer { server.stop() }

        let result = try Self.runCLI(
            arguments: ["split-move", "--surface", "surface:7", "--workspace", Self.workspaceID],
            socketPath: socketPath
        )

        #expect(server.waitUntilFinished(timeout: 5))
        #expect(!result.timedOut, Comment(rawValue: result.output))
        #expect(result.status == 4, Comment(rawValue: result.output))
        #expect(result.output.contains("只有 1 个 tab"))
        #expect(result.output.contains("cmux new-surface --type terminal --pane pane:1"))
        #expect(result.output.contains("⌥⇧⌘→"))
        #expect(try server.requestMethods() == ["pane.list"])
    }

    @Test func dryRunPrintsCommandAndValidationWithoutMutation() throws {
        let socketPath = Self.socketPath("dryrun")
        let server = try CLISplitMoveMockServer(
            socketPath: socketPath,
            paneListPayloads: [[Self.twoTabPaneRow()]]
        )
        server.start()
        defer { server.stop() }

        let result = try Self.runCLI(
            arguments: [
                "split-move", "left", "--surface", "surface:7",
                "--workspace", Self.workspaceID, "--focus", "false", "--dry-run",
            ],
            socketPath: socketPath
        )

        #expect(server.waitUntilFinished(timeout: 5))
        #expect(!result.timedOut, Comment(rawValue: result.output))
        #expect(result.status == 0, Comment(rawValue: result.output))
        #expect(result.output.contains(
            "将执行: cmux split-off --surface surface:7 left --focus false --workspace \(Self.workspaceID)"
        ))
        #expect(result.output.contains("校验通过: surface surface:7 在 pane:1（该 pane 共 2 个 tab）"))
        #expect(try server.requestMethods() == ["pane.list"])
    }

    @Test func workspaceOnlyPassedWhenExplicit() throws {
        let socketPath = Self.socketPath("envworkspace")
        let server = try CLISplitMoveMockServer(
            socketPath: socketPath,
            paneListPayloads: [[Self.twoTabPaneRow()]]
        )
        server.start()
        defer { server.stop() }

        let result = try Self.runCLI(
            arguments: ["split-move", "--surface", "surface:7", "--dry-run"],
            socketPath: socketPath,
            environmentOverrides: ["CMUX_WORKSPACE_ID": Self.workspaceID]
        )

        #expect(server.waitUntilFinished(timeout: 5))
        #expect(!result.timedOut, Comment(rawValue: result.output))
        #expect(result.status == 0, Comment(rawValue: result.output))
        #expect(result.output.contains("将执行: cmux split-off --surface surface:7 right --focus true"))
        #expect(!result.output.contains("--workspace"))
        #expect(result.output.contains("校验通过: surface surface:7 在 pane:1（该 pane 共 2 个 tab）"))
        #expect(try server.requestMethods() == ["pane.list"])
    }

    @Test func numericSurfaceSkipsPrecheck() throws {
        let socketPath = Self.socketPath("numeric")
        let server = try CLISplitMoveMockServer(
            socketPath: socketPath,
            paneListPayloads: [[]]
        )
        server.start()
        defer { server.stop() }

        let result = try Self.runCLI(
            arguments: [
                "split-move", "--surface", "7", "--workspace", Self.workspaceID, "--dry-run",
            ],
            socketPath: socketPath
        )

        #expect(server.waitUntilFinished(timeout: 5))
        #expect(!result.timedOut, Comment(rawValue: result.output))
        #expect(result.status == 0, Comment(rawValue: result.output))
        #expect(result.output.contains(
            "将执行: cmux split-off --surface 7 right --focus true --workspace \(Self.workspaceID)"
        ))
        #expect(!result.output.contains("校验通过"))
        #expect(try server.requestMethods().isEmpty)
    }

    @Test func successPrintsSplitOffOutputAndLayoutSummary() throws {
        let socketPath = Self.socketPath("success")
        let before = [Self.twoTabPaneRow()]
        let after = [
            Self.paneRow(
                ref: "pane:2",
                index: 1,
                surfaceIDs: [Self.surfaceID2],
                surfaceRefs: ["surface:9"],
                selectedRef: "surface:9",
                surfaceCount: 1
            ),
            Self.paneRow(
                ref: "pane:1",
                index: 0,
                surfaceIDs: [Self.surfaceID],
                surfaceRefs: ["surface:7"],
                selectedRef: "surface:7",
                surfaceCount: 1
            ),
        ]
        let server = try CLISplitMoveMockServer(
            socketPath: socketPath,
            paneListPayloads: [before, after]
        )
        server.start()
        defer { server.stop() }

        let result = try Self.runCLI(
            arguments: ["split-move", "--surface", "surface:7", "--workspace", Self.workspaceID],
            socketPath: socketPath
        )

        #expect(server.waitUntilFinished(timeout: 5))
        #expect(!result.timedOut, Comment(rawValue: result.output))
        #expect(result.status == 0, Comment(rawValue: result.output))
        #expect(result.output.contains("OK surface="))
        let pane1Line = "  pane:1  tabs=1  selected=surface:7"
        let pane2Line = "  pane:2  tabs=1  selected=surface:9"
        #expect(result.output.contains(pane1Line))
        #expect(result.output.contains(pane2Line))
        if let first = result.output.range(of: pane1Line),
           let second = result.output.range(of: pane2Line) {
            #expect(first.lowerBound < second.lowerBound)
        } else {
            Issue.record("missing layout summary lines")
        }

        let requests = try server.requestObjects()
        #expect(requests.compactMap { $0["method"] as? String } == ["pane.list", "surface.split_off", "pane.list"])
        let splitOff = try #require(requests.last(where: { ($0["method"] as? String) == "surface.split_off" }))
        let params = try #require(splitOff["params"] as? [String: Any])
        #expect(params["direction"] as? String == "right")
        #expect(params["focus"] as? Bool == true)
        #expect(params["surface_id"] as? String == "surface:7")
        #expect(params["workspace_id"] as? String == Self.workspaceID)
    }

    @Test func splitOffFailureExitsFive() throws {
        let socketPath = Self.socketPath("failure")
        let server = try CLISplitMoveMockServer(
            socketPath: socketPath,
            paneListPayloads: [[Self.twoTabPaneRow()]],
            splitOffError: "cannot move surface"
        )
        server.start()
        defer { server.stop() }

        let result = try Self.runCLI(
            arguments: ["split-move", "--surface", "surface:7", "--workspace", Self.workspaceID],
            socketPath: socketPath
        )

        #expect(server.waitUntilFinished(timeout: 5))
        #expect(!result.timedOut, Comment(rawValue: result.output))
        #expect(result.status == 5, Comment(rawValue: result.output))
        #expect(result.output.contains("cmux split-off 失败："))
        #expect(try server.requestMethods() == ["pane.list", "surface.split_off"])
    }

    // MARK: - Fixtures

    fileprivate static let workspaceID = "11111111-1111-1111-1111-111111111111"
    fileprivate static let windowID = "22222222-2222-2222-2222-222222222222"
    fileprivate static let paneID = "33333333-3333-3333-3333-333333333333"
    fileprivate static let surfaceID = "44444444-4444-4444-4444-444444444444"
    fileprivate static let surfaceID2 = "55555555-5555-5555-5555-555555555555"

    private static func paneRow(
        ref: String,
        index: Int,
        surfaceIDs: [String],
        surfaceRefs: [String],
        selectedRef: String,
        surfaceCount: Int
    ) -> [String: Any] {
        [
            "id": paneID,
            "ref": ref,
            "index": index,
            "focused": index == 0,
            "surface_count": surfaceCount,
            "surface_ids": surfaceIDs,
            "surface_refs": surfaceRefs,
            "selected_surface_id": surfaceIDs.first ?? "",
            "selected_surface_ref": selectedRef,
        ]
    }

    private static func twoTabPaneRow() -> [String: Any] {
        paneRow(
            ref: "pane:1",
            index: 0,
            surfaceIDs: [surfaceID, surfaceID2],
            surfaceRefs: ["surface:7", "surface:8"],
            selectedRef: "surface:7",
            surfaceCount: 2
        )
    }

    private static func socketPath(_ label: String) -> String {
        let suffix = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8)
        return URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("cli-split-move-\(label)-\(suffix).sock")
            .path
    }

    private static func runCLI(
        arguments: [String],
        socketPath: String? = nil,
        environmentOverrides: [String: String] = [:]
    ) throws -> ProcessResult {
        let process = Process()
        let outputPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: try BundledCLITestSupport.bundledCLIPath(for: BundleToken.self))
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        for key in Array(environment.keys) where key.hasPrefix("CMUX_") {
            environment.removeValue(forKey: key)
        }
        environment["CMUX_CLI_SENTRY_DISABLED"] = "1"
        environment["CMUXTERM_CLI_RESPONSE_TIMEOUT_SEC"] = "2"
        if let socketPath {
            environment["CMUX_SOCKET_PATH"] = socketPath
        }
        for (key, value) in environmentOverrides {
            environment[key] = value
        }
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = outputPipe
        process.standardError = outputPipe

        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            exited.signal()
        }

        do {
            try process.run()
        } catch {
            return ProcessResult(status: -1, output: String(describing: error), timedOut: false)
        }

        let timedOut = exited.wait(timeout: .now() + 5) == .timedOut
        if timedOut {
            process.terminate()
            if exited.wait(timeout: .now() + 1) == .timedOut, process.isRunning {
                kill(process.processIdentifier, SIGKILL)
                _ = exited.wait(timeout: .now() + 1)
            }
        }

        return ProcessResult(
            status: process.terminationStatus,
            output: String(
                data: outputPipe.fileHandleForReading.readDataToEndOfFile(),
                encoding: .utf8
            ) ?? "",
            timedOut: timedOut
        )
    }

    private final class BundleToken {}

    private struct ProcessResult {
        let status: Int32
        let output: String
        let timedOut: Bool
    }
}

/// Multi-request control-socket fixture for `cmux split-move`.
private final class CLISplitMoveMockServer: @unchecked Sendable {
    private let socketPath: String
    private let paneListPayloads: [[[String: Any]]]
    private let splitOffResult: [String: Any]
    private let splitOffError: String?
    private let queue = DispatchQueue(label: "com.cmux.tests.cli-split-move-server")
    private let finished = DispatchGroup()
    private let lock = NSLock()
    private var listenerFD: Int32 = -1
    private var clientFD: Int32 = -1
    private var started = false
    private var stopping = false
    private var receivedLines: [String] = []
    private var paneListCount = 0

    init(
        socketPath: String,
        paneListPayloads: [[[String: Any]]],
        splitOffResult: [String: Any] = [
            "surface_id": CLISplitMoveCommandTests.surfaceID,
            "pane_id": CLISplitMoveCommandTests.paneID,
            "workspace_id": CLISplitMoveCommandTests.workspaceID,
            "window_id": CLISplitMoveCommandTests.windowID,
        ],
        splitOffError: String? = nil
    ) throws {
        self.socketPath = socketPath
        self.paneListPayloads = paneListPayloads.isEmpty ? [[]] : paneListPayloads
        self.splitOffResult = splitOffResult
        self.splitOffError = splitOffError

        unlink(socketPath)
        listenerFD = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard listenerFD >= 0 else { throw Self.posixError("socket") }

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let maxPathLength = MemoryLayout.size(ofValue: address.sun_path)
        guard socketPath.utf8.count < maxPathLength else {
            stop()
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(ENAMETOOLONG),
                userInfo: [NSLocalizedDescriptionKey: "Unix socket path is too long: \(socketPath)"]
            )
        }
        socketPath.withCString { source in
            withUnsafeMutablePointer(to: &address.sun_path) { destination in
                let buffer = UnsafeMutableRawPointer(destination).assumingMemoryBound(to: CChar.self)
                strncpy(buffer, source, maxPathLength - 1)
            }
        }
        let bindResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketPointer in
                Darwin.bind(listenerFD, socketPointer, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindResult == 0, Darwin.listen(listenerFD, 1) == 0 else {
            let error = Self.posixError("bind/listen")
            stop()
            throw error
        }
    }

    deinit {
        stop()
    }

    func start() {
        lock.lock()
        guard !started, !stopping else {
            lock.unlock()
            return
        }
        started = true
        finished.enter()
        lock.unlock()

        queue.async { [self] in
            serveOneConnection()
        }
    }

    func waitUntilFinished(timeout: TimeInterval) -> Bool {
        finished.wait(timeout: .now() + timeout) == .success
    }

    func receivedLinesSnapshot() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return receivedLines
    }

    func requestObjects() throws -> [[String: Any]] {
        receivedLinesSnapshot().compactMap { line in
            guard let data = line.data(using: .utf8),
                  let value = try? JSONSerialization.jsonObject(with: data),
                  let object = value as? [String: Any] else {
                return nil
            }
            return object
        }
    }

    func requestMethods() throws -> [String] {
        try requestObjects().compactMap { $0["method"] as? String }
    }

    func stop() {
        var listenerToClose: Int32 = -1
        var shouldWakeListener = false
        var shouldWait = false

        lock.lock()
        guard !stopping else {
            lock.unlock()
            return
        }
        stopping = true
        shouldWait = started
        if !started {
            listenerToClose = listenerFD
            listenerFD = -1
        } else if clientFD >= 0 {
            _ = Darwin.shutdown(clientFD, SHUT_RDWR)
        } else {
            shouldWakeListener = listenerFD >= 0
        }
        lock.unlock()

        if listenerToClose >= 0 {
            Darwin.close(listenerToClose)
        }
        if shouldWakeListener {
            wakeListener()
        }
        if shouldWait {
            finished.wait()
        }
        unlink(socketPath)
    }

    private func serveOneConnection() {
        defer {
            closeListener()
            finished.leave()
        }

        lock.lock()
        let listenerFD = self.listenerFD
        lock.unlock()
        guard listenerFD >= 0 else { return }

        var clientAddress = sockaddr_un()
        var clientAddressLength = socklen_t(MemoryLayout<sockaddr_un>.size)
        let clientFD = withUnsafeMutablePointer(to: &clientAddress) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketPointer in
                Darwin.accept(listenerFD, socketPointer, &clientAddressLength)
            }
        }
        guard clientFD >= 0 else { return }
        guard ignoreSIGPIPE(onAcceptedFixtureSocket: clientFD) else {
            Darwin.close(clientFD)
            return
        }
        lock.lock()
        guard !stopping else {
            lock.unlock()
            Darwin.close(clientFD)
            return
        }
        self.clientFD = clientFD
        lock.unlock()
        defer { closeClient(clientFD) }

        var pending = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = Darwin.read(clientFD, &buffer, buffer.count)
            if count < 0 {
                if errno == EINTR { continue }
                return
            }
            if count == 0 { return }
            pending.append(buffer, count: count)

            while let newline = pending.firstRange(of: Data([0x0A])) {
                let lineData = pending.subdata(in: 0..<newline.lowerBound)
                pending.removeSubrange(0...newline.lowerBound)
                guard let line = String(data: lineData, encoding: .utf8) else { continue }
                let response: String
                if line.hasPrefix("auth ") {
                    response = "OK: Authenticated"
                } else {
                    record(line)
                    response = self.response(for: line)
                }
                guard writeAllToFixtureSocket(response + "\n", fd: clientFD) else { return }
            }
        }
    }

    private func closeClient(_ descriptor: Int32) {
        lock.lock()
        if clientFD == descriptor {
            clientFD = -1
        }
        lock.unlock()
        Darwin.close(descriptor)
    }

    private func closeListener() {
        lock.lock()
        let descriptor = listenerFD
        listenerFD = -1
        lock.unlock()
        if descriptor >= 0 {
            Darwin.close(descriptor)
        }
    }

    private func wakeListener() {
        let descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return }
        defer { Darwin.close(descriptor) }

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let maxPathLength = MemoryLayout.size(ofValue: address.sun_path)
        socketPath.withCString { source in
            withUnsafeMutablePointer(to: &address.sun_path) { destination in
                let buffer = UnsafeMutableRawPointer(destination).assumingMemoryBound(to: CChar.self)
                strncpy(buffer, source, maxPathLength - 1)
            }
        }
        _ = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketPointer in
                Darwin.connect(descriptor, socketPointer, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
    }

    private func record(_ line: String) {
        lock.lock()
        receivedLines.append(line)
        lock.unlock()
    }

    private func response(for line: String) -> String {
        guard let data = line.data(using: .utf8),
              let request = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = request["id"] as? String,
              let method = request["method"] as? String else {
            return "ERROR: malformed request"
        }

        switch method {
        case "pane.list":
            lock.lock()
            let index = min(paneListCount, paneListPayloads.count - 1)
            paneListCount += 1
            lock.unlock()
            return v2Response(
                id: id,
                ok: true,
                result: [
                    "workspace_id": CLISplitMoveCommandTests.workspaceID,
                    "workspace_ref": "workspace:1",
                    "panes": paneListPayloads[index],
                ]
            )
        case "surface.split_off":
            if let splitOffError {
                return v2Response(
                    id: id,
                    ok: false,
                    error: ["code": "failed", "message": splitOffError]
                )
            }
            return v2Response(id: id, ok: true, result: splitOffResult)
        case "workspace.list":
            return v2Response(
                id: id,
                ok: true,
                result: [
                    "window_id": CLISplitMoveCommandTests.windowID,
                    "window_ref": "window:1",
                    "workspaces": [[
                        "id": CLISplitMoveCommandTests.workspaceID,
                        "ref": "workspace:1",
                        "index": 0,
                    ]],
                ]
            )
        default:
            return v2Response(
                id: id,
                ok: false,
                error: ["code": "unexpected_method", "message": method]
            )
        }
    }

    private func v2Response(
        id: String,
        ok: Bool,
        result: [String: Any]? = nil,
        error: [String: Any]? = nil
    ) -> String {
        var payload: [String: Any] = ["id": id, "ok": ok]
        if let result { payload["result"] = result }
        if let error { payload["error"] = error }
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let response = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return response
    }

    private static func posixError(_ operation: String) -> NSError {
        NSError(
            domain: NSPOSIXErrorDomain,
            code: Int(errno),
            userInfo: [NSLocalizedDescriptionKey: "\(operation) failed: \(String(cString: strerror(errno)))"]
        )
    }
}
