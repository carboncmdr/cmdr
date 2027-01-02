import AppKit
import CmdrTerminalCore
import CmdrSettings
import Foundation
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

/// Regression coverage for the title-update amplification chain in #10507.
///
/// These tests intentionally exercise the model and AppKit seams rather than
/// attempting to reproduce WindowServer or a native full-screen Space in CI.
@MainActor
@Suite("Title update amplification", .serialized)
struct TitleUpdateAmplificationRegressionTests {
    private static let automaticTitleScalarBound = AutomaticTerminalTitle.maximumScalars


    @Test
    func restoringOversizedAutomaticTitlesBoundsWorkspaceAndPanelState() throws {
        let rawTitle = Self.syntheticMultilineTitle(lineCount: 3_000)
        let source = Workspace()
        var persisted = source.sessionSnapshot(includeScrollback: false)
        persisted.processTitle = rawTitle
        for index in persisted.panels.indices {
            persisted.panels[index].title = rawTitle
            persisted.panels[index].customTitle = nil
        }

        let restored = Workspace()
        _ = restored.restoreSessionSnapshot(persisted)
        let restoredSnapshot = restored.sessionSnapshot(includeScrollback: false)

        #expect(restored.processTitle.unicodeScalars.count <= Self.automaticTitleScalarBound)
        for panel in restoredSnapshot.panels {
            #expect(panel.title?.unicodeScalars.count ?? 0 <= Self.automaticTitleScalarBound)
            #expect(!(panel.title ?? "").contains("\n"))
        }
        #expect(restoredSnapshot.processTitle.unicodeScalars.count <= Self.automaticTitleScalarBound)

        var customPersisted = persisted
        customPersisted.customTitle = "Authored custom title"
        let customRestored = Workspace()
        _ = customRestored.restoreSessionSnapshot(customPersisted)
        #expect(customRestored.customTitle == "Authored custom title")
        #expect(customRestored.title == "Authored custom title")
    }

    @Test
    func explicitWorkspaceCreationTitleKeepsItsExistingTabSemantics() throws {
        let authoredTitle = "Authored workspace name\n" + String(repeating: "x", count: 300)
        let manager = TabManager(autoWelcomeIfNeeded: false)
        let workspace = try #require(manager.addWorkspaceIfActive(
            title: authoredTitle,
            titleSource: .user,
            select: false,
            autoWelcomeIfNeeded: false,
            autoRefreshMetadata: false
        ))
        let panelId = try #require(workspace.focusedPanelId)
        let surfaceId = try #require(workspace.surfaceIdFromPanelId(panelId))

        #expect(workspace.customTitle == authoredTitle)
        #expect(workspace.bonsplitController.tab(surfaceId)?.title == authoredTitle)
    }


    @Test
    func repeatedWindowTitleRefreshesSkipNoopAppKitWrites() throws {
        let manager = TabManager(autoWelcomeIfNeeded: false)
        let window = CountingTitleWindow()
        window.titleWriteCount = 0
        manager.window = window

        manager.updateWindowTitleForSelectedTab()
        let firstWriteCount = window.titleWriteCount
        #expect(firstWriteCount > 0)

        for _ in 0..<100 {
            manager.updateWindowTitleForSelectedTab()
        }

        // NSWindow.title is a WindowServer-facing mutation. Reassigning the
        // same value still emits the Dock/Spaces work that this regression is
        // about, so no-op writes must be skipped at the source.
        #expect(window.titleWriteCount == firstWriteCount)

        window.title = "External title"
        let externalMutationCount = window.titleWriteCount
        manager.updateWindowTitleForSelectedTab()
        #expect(window.titleWriteCount == externalMutationCount + 1)
    }

    @Test
    func titleIngressUsesAWindowServerSafePublicationInterval() async {
        let intervalRecorder = IntervalRecorder()
        let dispatcher = GhosttyTitleUpdateDispatcher(
            schedule: { interval, _ in
                intervalRecorder.record(interval)
                return {}
            },
            publish: { _ in }
        )
        let source = NSObject()

        await dispatcher.receive(GhosttyTitleUpdate(
            tabId: UUID(),
            surfaceId: UUID(),
            title: "agent frame",
            sourceSurfaceIdentifier: ObjectIdentifier(source),
            terminalLifecycleID: UUID()
        ))

        // The previous 50 ms interval still lets five busy surfaces deliver
        // roughly one hundred main-actor notifications per second. The safety
        // interval is deliberately much longer and is asserted here before
        // the implementation changes.
        #expect(intervalRecorder.value == .milliseconds(1_000))
    }

    // Waits for the callback itself. A racing 2 s sleep failed this on a
    // memory-starved CI runner that took longer to schedule the utility-queue
    // timer; the time limit still fails a deadline that never fires.
    @Test(.timeLimit(.minutes(1)))
    func productionTitleDeadlineDeliversThroughItsCallbackSignal() async {
        let (events, continuation) = AsyncStream<Void>.makeStream(
            bufferingPolicy: .bufferingNewest(1)
        )
        let deadline = GhosttyTitleUpdateDeadline(interval: .milliseconds(1)) {
            continuation.yield(())
            continuation.finish()
        }
        defer {
            deadline.cancel()
            continuation.finish()
        }
        var iterator = events.makeAsyncIterator()
        let didFire = await iterator.next() != nil
        #expect(didFire)
    }

    @Test
    func staleDeadlineCannotFlushAReplacementTitleWindow() async {
        let scheduler = DeadlineRaceScheduler()
        var published: [String] = []
        let dispatcher = GhosttyTitleUpdateDispatcher(
            schedule: scheduler.schedule(interval:action:),
            publish: { updates in
                published.append(contentsOf: updates.map(\.title))
            }
        )
        let source = NSObject()
        let first = GhosttyTitleUpdate(
            tabId: UUID(),
            surfaceId: UUID(),
            title: "first",
            sourceSurfaceIdentifier: ObjectIdentifier(source),
            terminalLifecycleID: UUID()
        )
        let second = GhosttyTitleUpdate(
            tabId: first.tabId,
            surfaceId: first.surfaceId,
            title: "second",
            sourceSurfaceIdentifier: first.sourceSurfaceIdentifier,
            terminalLifecycleID: first.terminalLifecycleID
        )

        await dispatcher.receive(first)
        await dispatcher.flushNow()
        await dispatcher.receive(second)

        await scheduler.fire(index: 0)
        #expect(published == ["first"])
        await scheduler.fire(index: 1)
        #expect(published == ["first", "second"])
    }

    private func drainMainQueue() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                continuation.resume()
            }
        }
    }

    private static func syntheticMultilineTitle(lineCount: Int) -> String {
        (0..<lineCount)
            .map { "synthetic-title-line-\($0): generated fixture text\n" }
            .joined()
    }

    private static func medianEncodeMilliseconds(
        for snapshot: SessionTabManagerSnapshot
    ) -> Double {
        _ = try? JSONEncoder().encode(snapshot)
        let measurements = (0..<10).map { _ in
            let startedAt = DispatchTime.now().uptimeNanoseconds
            _ = try? JSONEncoder().encode(snapshot)
            let elapsedNanoseconds = DispatchTime.now().uptimeNanoseconds - startedAt
            return Double(elapsedNanoseconds) / 1_000_000
        }
        return measurements.sorted()[measurements.count / 2]
    }

    private final class CountingTitleWindow: NSWindow {
        var titleWriteCount = 0

        override var title: String {
            didSet { titleWriteCount += 1 }
        }
    }

    // SAFETY: the lock guards the single recorded value across the scheduler
    // callback and the main-actor assertion.
    private final class IntervalRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var recordedInterval: Duration?

        var value: Duration? {
            lock.lock()
            defer { lock.unlock() }
            return recordedInterval
        }

        func record(_ interval: Duration) {
            lock.lock()
            recordedInterval = interval
            lock.unlock()
        }
    }


    // SAFETY: the lock protects the callback array while a canceled deadline
    // is deliberately fired by the race test.
    private final class DeadlineRaceScheduler: @unchecked Sendable {
        private let lock = NSLock()
        private var actions: [(@Sendable () async -> Void)?] = []

        func schedule(
            interval _: Duration,
            action: @escaping @Sendable () async -> Void
        ) -> GhosttyTitleUpdateDispatcher.Cancellation {
            lock.lock()
            let index = actions.count
            actions.append(action)
            lock.unlock()
            return {}
        }

        func fire(index: Int) async {
            lock.lock()
            let action = actions.indices.contains(index) ? actions[index] : nil
            lock.unlock()
            await action?()
        }
    }
}
