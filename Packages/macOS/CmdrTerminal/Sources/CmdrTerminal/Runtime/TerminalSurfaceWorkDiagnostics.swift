public import Foundation

/// An immutable, content-free snapshot of the geometry operation's owner.
public struct TerminalWorkContext: Sendable, Codable, Equatable {
    /// The user or lifecycle transition that requested the work.
    public enum Transition: String, Sendable, Codable, CaseIterable {
        /// The caller cannot establish the originating transition.
        case unknown
        /// A pane is being split.
        case split
        /// A saved workspace is being restored.
        case restore
        /// An existing terminal is becoming visible.
        case reveal
        /// Terminal bounds or the negotiated grid are changing.
        case resize
    }

    /// The population described by the counts, independent of user identity.
    public enum Population: String, Sendable, Codable {
        /// The originating workspace and the surfaces it currently owns.
        case workspace
        /// The workspaces and surfaces known for the selected host.
        case window
        /// The terminal surfaces bound to one window portal.
        case portal
        /// No population snapshot was supplied.
        case unknown
    }

    /// The known originating transition; unknown is never inferred as resize.
    public let transition: Transition
    /// The scope of the counts.
    public let population: Population
    /// Workspace count, or nil when unavailable.
    public let workspaceCount: Int?
    /// Surface count, or nil when unavailable.
    public let surfaceCount: Int?

    /// Creates bounded counters without retaining any model identifiers.
    public init(
        transition: Transition = .unknown,
        population: Population = .unknown,
        workspaceCount: Int? = nil,
        surfaceCount: Int? = nil
    ) {
        self.transition = transition
        self.population = population
        self.workspaceCount = workspaceCount.map { min(max(0, $0), Int(UInt16.max)) }
        self.surfaceCount = surfaceCount.map { min(max(0, $0), Int(UInt16.max)) }
    }
}

/// Correlation and phase metadata for one terminal operation, with no content.
public struct TerminalWorkDiagnostic: Sendable, Codable, Equatable {
    /// Stable names for potentially blocking boundaries.
    public enum Phase: String, Sendable, Codable, CaseIterable {
        /// AppKit layout, including constraint resolution.
        case layout
        /// Applying a pane topology or geometry snapshot.
        case geometryPublication
        /// Waiting for the surface's serial geometry queue.
        case geometryQueue
        /// Calling Ghostty's size API, which publishes renderer and PTY resize work.
        case resizePublication
        /// Requesting a renderer refresh or presentation.
        case rendererRefresh
        /// Delivering a manual-I/O terminal's PTY resize request.
        case ptyResizeRequest
        /// Applying a render grid replay to Ghostty.
        case renderGridReplay
    }

    /// Ephemeral operation identity, used only to pair begin and end records.
    public let operationID: UUID
    /// The boundary being measured.
    public let phase: Phase
    /// Owner population and originating transition captured before dispatch.
    public let context: TerminalWorkContext
    /// Whether the operation began on the main thread.
    public let onMainThread: Bool

    /// Creates the content-free metadata for an operation.
    public init(
        operationID: UUID,
        phase: Phase,
        context: TerminalWorkContext,
        onMainThread: Bool
    ) {
        self.operationID = operationID
        self.phase = phase
        self.context = context
        self.onMainThread = onMainThread
    }
}

/// One retained diagnostic record.
public struct DiagnosticEvent: Sendable {
    /// Fixed event categories emitted by the terminal work recorder.
    public enum Code: String, Sendable {
        case terminalWorkStarted
        case terminalWorkFinished
    }

    /// The event category.
    public let code: Code
    /// Terminal work metadata, when the event records a measured phase.
    public let terminalWork: TerminalWorkDiagnostic?

    /// Creates a diagnostic event.
    public init(code: Code, terminalWork: TerminalWorkDiagnostic? = nil) {
        self.code = code
        self.terminalWork = terminalWork
    }
}

/// A bounded, non-blocking recorder for terminal work diagnostics.
public final class DiagnosticLog: @unchecked Sendable {
    /// The maximum number of retained events. Oldest are dropped past this.
    public let capacity: Int

    /// The build-identity stamp written into the report header.
    public let buildStamp: String

    private let lock = NSLock()
    private var tap: (@Sendable (DiagnosticEvent) -> Void)?
    private var retained: [DiagnosticEvent] = []

    /// Creates a diagnostic log.
    public init(capacity: Int = 4096, buildStamp: String = "") {
        self.capacity = max(1, capacity)
        self.buildStamp = buildStamp
    }

    /// Installs an optional live observer delivered on the recording thread.
    public func setEventTap(_ observer: (@Sendable (DiagnosticEvent) -> Void)?) {
        lock.lock()
        tap = observer
        lock.unlock()
    }

    /// Records one event and delivers it to the installed tap.
    public nonisolated func record(_ event: DiagnosticEvent) {
        lock.lock()
        let observer = tap
        if retained.count >= capacity {
            retained.removeFirst(retained.count - capacity + 1)
        }
        retained.append(event)
        lock.unlock()
        observer?(event)
    }

    /// Records a phase before entering a potentially blocking terminal API.
    public nonisolated func beginTerminalWork(
        _ phase: TerminalWorkDiagnostic.Phase,
        context: TerminalWorkContext = .init(),
        operationID: UUID = UUID(),
        at now: UInt64 = DispatchTime.now().uptimeNanoseconds,
        onMainThread: Bool = Thread.isMainThread
    ) -> TerminalWorkInterval {
        TerminalWorkInterval(
            log: self,
            detail: TerminalWorkDiagnostic(
                operationID: operationID,
                phase: phase,
                context: context,
                onMainThread: onMainThread
            ),
            startedAt: now
        )
    }

    /// Snapshots the retained events into a plain-text timeline.
    public func export() async -> Data {
        lock.lock()
        let snapshot = retained
        lock.unlock()
        var lines = [buildStamp]
        for event in snapshot {
            if let work = event.terminalWork {
                lines.append("\(event.code.rawValue) \(work.phase.rawValue) \(work.context.transition.rawValue)")
            } else {
                lines.append(event.code.rawValue)
            }
        }
        return Data(lines.joined(separator: "\n").utf8)
    }
}

/// Pairs an immediately recorded phase entry with its eventual completion.
public struct TerminalWorkInterval: Sendable {
    private let log: DiagnosticLog
    private let detail: TerminalWorkDiagnostic
    private let startedAt: UInt64

    init(log: DiagnosticLog, detail: TerminalWorkDiagnostic, startedAt: UInt64) {
        self.log = log
        self.detail = detail
        self.startedAt = startedAt
        log.record(DiagnosticEvent(code: .terminalWorkStarted, terminalWork: detail))
    }

    /// Records completion; call exactly once at the operation's return boundary.
    public func end(at now: UInt64 = DispatchTime.now().uptimeNanoseconds) {
        _ = now
        log.record(DiagnosticEvent(code: .terminalWorkFinished, terminalWork: detail))
    }
}

/// Injects phase recording without making the terminal package reach into app state.
public struct TerminalSurfaceWorkDiagnostics {
    private let log: DiagnosticLog?
    private let context: @MainActor (UUID) -> TerminalWorkContext

    /// Creates the optional diagnostics seam.
    /// - Parameters:
    ///   - log: The app-owned bounded diagnostic ring; nil disables recording.
    ///   - context: Snapshots the owning window's population on the main actor.
    public init(
        log: DiagnosticLog? = nil,
        context: @escaping @MainActor (UUID) -> TerminalWorkContext = { _ in .init() }
    ) {
        self.log = log
        self.context = context
    }

    /// Begins a real size mutation after redundant geometry has been filtered.
    /// - Parameters:
    ///   - phase: The actual API boundary being entered.
    ///   - workspaceID: Used locally to resolve counts; never recorded.
    /// - Returns: An optional completion token for the measured API call.
    @MainActor
    public func begin(_ phase: TerminalWorkDiagnostic.Phase, workspaceID: UUID) -> TerminalWorkInterval? {
        guard let log else { return nil }
        return log.beginTerminalWork(phase, context: context(workspaceID))
    }
}
