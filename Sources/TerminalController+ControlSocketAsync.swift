import CmdrControlSocket
import Foundation

/// Async socket-dispatch helpers kept separate from the legacy synchronous
/// dispatcher. Socket connections use these methods; in-process callers retain
/// the synchronous `handleSocketLine` contract.
extension TerminalController {
    /// Processes one authenticated socket line without synchronously waiting
    /// for the main actor. The returned authorization value is connection
    /// local and must be fed into the next line in FIFO order.
    nonisolated func processSocketLineAsync(
        _ command: String,
        passwordAuthorization: SocketPasswordAuthorization,
        rateLimiter: ControlClientRateLimiter
    ) async -> (response: String?, passwordAuthorization: SocketPasswordAuthorization) {
        var nextPasswordAuthorization = passwordAuthorization
        if let response = authResponseIfNeeded(
            for: command,
            passwordAuthorization: &nextPasswordAuthorization
        ) {
            return (response, nextPasswordAuthorization)
        }

        if let method = Self.socketPollingMethod(in: command),
           case .limited(let retryAfterMilliseconds) = await rateLimiter.admit(method: method) {
            return (
                Self.socketRateLimitedResponse(
                    command: command,
                    retryAfterMilliseconds: retryAfterMilliseconds
                ),
                nextPasswordAuthorization
            )
        }

        let response = await processCommandUsingSocketExecutionPolicyAsync(command)
        return (response, nextPasswordAuthorization)
    }

    /// Async counterpart of the socket execution-policy dispatcher. Parsing
    /// and JSON encoding remain on the connection task; only the minimal
    /// main-actor action is awaited, and that hop is deadline-bounded: a
    /// stalled main thread answers with a structured `timeout` error instead
    /// of holding the connection (and its pool slot) forever (#13369).
    nonisolated func processCommandUsingSocketExecutionPolicyAsync(
        _ command: String
    ) async -> String? {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") {
            let request: ControlRequest
            switch Self.v2Parser.request(fromLine: trimmed) {
            case .failure(let parseError):
                return Self.v2Encoder.response(for: parseError)
            case .success(let parsed):
                request = parsed
            }
            do {
                return try await processV2CommandUsingSocketExecutionPolicyAsync(request)
            } catch let timeout as SocketMainActorHopTimeout {
                return await socketMainHopTimeoutResponse(
                    id: request.id,
                    method: request.method,
                    isV2: true,
                    error: timeout
                )
            } catch {
                // Only cancellation reaches here: the connection is being torn
                // down, so there is nobody left to answer.
                return nil
            }
        }
        let parts = trimmed.split(separator: " ", maxSplits: 1).map(String.init)
        let commandName = parts.first?.lowercased() ?? ""
        do {
            return try await processV1CommandUsingSocketExecutionPolicyAsync(
                command,
                commandName: commandName,
                args: parts.count > 1 ? parts[1] : ""
            )
        } catch let timeout as SocketMainActorHopTimeout {
            return await socketMainHopTimeoutResponse(
                id: nil,
                method: commandName,
                isV2: false,
                error: timeout
            )
        } catch {
            return nil
        }
    }

    private nonisolated func processV2CommandUsingSocketExecutionPolicyAsync(
        _ request: ControlRequest
    ) async throws -> String? {
        if let workspaceParamError = v2UnsupportedWorkspaceAliasError(
            method: request.method,
            params: request.params.mapValues(\.foundationObject)
        ) {
            return v2Result(
                id: request.id?.foundationObject,
                workspaceParamError
            )
        }

        let policy = Self.executionPolicy(forV2Method: request.method)
        return try await withSocketCommandPolicyAsync(
            commandKey: request.method,
            isV2: true,
            params: request.params
        ) {
            if policy.runsOnSocketWorker {
                return try await self.socketWorkerV2ResponseAsync(request)
            }
            return try await self.processParsedV2CommandAsync(request)
        }
    }

    private nonisolated func processV1CommandUsingSocketExecutionPolicyAsync(
        _ command: String,
        commandName: String,
        args: String
    ) async throws -> String? {
        guard !commandName.isEmpty else {
            return try await v2MainAsync {
                self.processCommand(command)
            }
        }
        let policy = ControlCommandExecutionPolicy(forV1Command: commandName)
        return try await withSocketCommandPolicyAsync(
            commandKey: commandName,
            isV2: false,
            params: [:]
        ) {
            if policy.runsOnSocketWorker {
                // The existing worker implementation is synchronous and may
                // block on `v2MainSync`, so it runs on the blocking worker
                // lane, serial within this connection task, preserving v1
                // FIFO semantics.
                let worker = await self.runSocketWorkerBlockingBody {
                    self.socketWorkerV1ResponseIfHandled(
                        cmd: commandName,
                        args: args
                    )
                }
                if worker.handled { return worker.response }
            }
            return try await self.v2MainAsync {
                self.processCommand(command)
            }
        }
    }

    /// Handles a v2 worker request. Snapshot hits are entirely off-main;
    /// topology misses use the coordinator's typed result seam once and cache
    /// that result for subsequent polls. Legacy worker methods remain on their
    /// established worker path.
    private nonisolated func socketWorkerV2ResponseAsync(
        _ request: ControlRequest
    ) async throws -> String? {
        if request.method == "surface.read_selection" {
            return await socketSurfaceSelectionResponseAsync(request)
        }
        if ControlCommandExecutionPolicy.servesFromPublishedReadSnapshot(method: request.method),
           let snapshotResult = socketReadSnapshotStore.response(
                method: request.method,
                params: request.params,
                maximumAgeNanoseconds: Self.snapshotMaximumAgeNanoseconds(
                    for: request.method
                )
           ) {
            return Self.v2Encoder.response(id: request.id, snapshotResult)
        }
        if ControlCommandExecutionPolicy.servesFromPublishedReadSnapshot(method: request.method),
           let coordinatorResult = try await v2MainAsync({
               self.controlCommandCoordinator.handleSocketWorkerV2(
                   request,
                   context: self
               )
           }) {
            socketReadSnapshotStore.publishResponse(
                method: request.method,
                params: request.params,
                result: coordinatorResult
            )
            return Self.v2Encoder.response(id: request.id, coordinatorResult)
        }

        if Self.socketWorkerCoordinatorHopMethods.contains(request.method) {
            let response = try await v2MainAsync {
                self.socketWorkerV2Response(handling: request)
            }
            Task { @MainActor [weak self] in
                self?.scheduleSocketReadSnapshotRefresh()
            }
            return response
        }

        if request.method == "system.top" {
            let foundationParams = request.params.mapValues(\.foundationObject)
            let result = await v2MainAsync {
                self.v2SystemTopBasePayload(params: foundationParams)
            }
            socketReadSnapshotStore.publishResponse(
                method: request.method,
                params: request.params,
                result: result
            )
            return Self.v2Encoder.response(id: request.id, result)
        }

        if request.method == "surface.input_state" {
            // Several main-actor hops; run them on a GCD thread rather than
            // parking a cooperative-pool thread while main is busy.
            return await runSocketWorkerBlockingBody {
                self.socketWorkerV2Response(
                    handling: ControlRequest(
                        id: request.id,
                        method: request.method,
                        params: request.params
                    )
                )
            }
        }

        if request.method == "surface.read_text" {
            // The fallback performs one short v2MainSync capture hop, then
            // formats potentially large scrollback off-main. Keep the whole
            // legacy body on the blocking worker lane so this command remains
            // off the main actor and preserves the worker-lane contract.
            let response = await runSocketWorkerBlockingBody {
                self.socketWorkerV2Response(
                    handling: ControlRequest(
                        id: request.id,
                        method: request.method,
                        params: request.params
                    )
                )
            }
            if let response,
               let result = Self.controlCallResult(fromEncodedResponse: response) {
                socketReadSnapshotStore.publishResponse(
                    method: request.method,
                    params: request.params,
                    result: result
                )
            }
            return response
        }

        // Legacy synchronous worker bodies may block in `v2MainSync`; keep
        // them off the cooperative pool.
        return await runSocketWorkerBlockingBody {
            self.socketWorkerV2Response(handling: request)
        }
    }

    /// Runs the live selection read without parking the cooperative executor.
    /// Synchronous in-process callers keep the legacy adapter, but socket
    /// connections race the read against a cancellable request deadline.
    private nonisolated func socketSurfaceSelectionResponseAsync(
        _ request: ControlRequest
    ) async -> String {
        let (responses, continuation) = AsyncStream<String>.makeStream(
            bufferingPolicy: .bufferingOldest(1)
        )
        let operation = Task {
            let result = await self.v2SurfaceReadSelection(params: request.params)
            continuation.yield(self.v2Result(id: request.id?.foundationObject, result))
            continuation.finish()
        }
        let deadlineClock = ContinuousClock()
        let timeout = Task {
            do {
                // Genuine request deadline; cancellation tears down the sleeper.
                try await deadlineClock.sleep(for: .seconds(5))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            continuation.yield(self.v2Error(
                id: request.id?.foundationObject,
                code: "timeout",
                message: String(
                    localized: "socket.surfaceSelection.timeout",
                    defaultValue: "Request timed out after 5 seconds"
                )
            ))
            continuation.finish()
        }
        continuation.onTermination = { @Sendable _ in
            operation.cancel()
            timeout.cancel()
        }

        let response = await withTaskCancellationHandler(
            operation: {
                var iterator = responses.makeAsyncIterator()
                return await iterator.next()
            },
            onCancel: {
                operation.cancel()
                timeout.cancel()
                continuation.finish()
            }
        )
        operation.cancel()
        timeout.cancel()
        continuation.finish()
        return response ?? v2Error(
            id: request.id?.foundationObject,
            code: "request_error",
            message: "Request failed before returning a result"
        )
    }

    private nonisolated func processParsedV2CommandAsync(
        _ request: ControlRequest
    ) async throws -> String {
        let bridgedParams = request.params.mapValues(\.foundationObject)
        let method = request.method
        let id = request.id?.foundationObject
        if let workspaceParamError = v2UnsupportedWorkspaceAliasError(
            method: method,
            params: bridgedParams
        ) {
            return v2Result(id: id, workspaceParamError)
        }

        let outcome = try await v2MainAsync {
            let mainParams = request.params.mapValues(\.foundationObject)
            let mainID = request.id?.foundationObject
            return self.v2MainActorResponse(
                request: request,
                id: mainID,
                method: method,
                params: mainParams
            )
        }
        Task { @MainActor [weak self] in
            self?.scheduleSocketReadSnapshotRefresh()
        }
        switch outcome {
        case .callResult(let result):
            return Self.v2Encoder.response(id: request.id, result)
        case .encoded(let response):
            return response
        }
    }

    private nonisolated static func socketPollingMethod(in command: String) -> String? {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") {
            guard case .success(let request) = v2Parser.request(fromLine: trimmed) else {
                return nil
            }
            return request.method
        }
        return trimmed.split(separator: " ", maxSplits: 1)
            .first
            .map { String($0).lowercased() }
    }

    private nonisolated static func snapshotMaximumAgeNanoseconds(
        for method: String
    ) -> UInt64? {
        switch method {
        case "surface.read_text":
            return 100_000_000
        case "system.top":
            return 500_000_000
        default:
            return nil
        }
    }

    private nonisolated static func socketRateLimitedResponse(
        command: String,
        retryAfterMilliseconds: Int
    ) -> String {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{"),
           case .success(let request) = v2Parser.request(fromLine: trimmed) {
            return v2Encoder.error(
                id: request.id,
                code: "rate_limited",
                message: "Polling rate limited for this connection",
                data: .object([
                    "retry_after_ms": .int(Int64(retryAfterMilliseconds)),
                ])
            )
        }
        return "ERROR: rate_limited retry_after_ms=\(retryAfterMilliseconds)"
    }
}
