import Foundation
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@Suite struct Issue8759FreezeRegressionTests {



    @Test func resumeApprovalLookupWaitsForSigningSecretResolution() {
        let binding = SurfaceResumeBindingSnapshot(
            command: "tmux attach -t work",
            cwd: "/tmp/project",
            source: "cli",
            autoResume: true,
            approvalPolicy: .auto,
            approvalRecordId: "unverified-record"
        )
        let missingStore = URL(fileURLWithPath: "/tmp/cmdr-missing-\(UUID().uuidString).json")

        let pending = SurfaceResumeApprovalStore.applyingStoredApprovalLookup(
            to: binding,
            fileURL: missingStore,
            signingSecretResolution: .pending
        )
        guard case .pendingSigningSecret = pending else {
            Issue.record("a pending secret must not produce an approval decision")
            return
        }
        let pendingPresentation = SurfaceResumeApprovalStore.bindingWithoutStoredApproval(to: binding)
        #expect(pendingPresentation.command == binding.command)
        #expect(pendingPresentation.approvalPolicy == .manual)
        #expect(!pendingPresentation.allowsAutomaticResume)
        #expect(pendingPresentation.approvalRecordId == nil)

        let unavailable = SurfaceResumeApprovalStore.applyingStoredApprovalLookup(
            to: binding,
            fileURL: missingStore,
            signingSecretResolution: .ready(nil)
        )
        guard case let .resolved(effectiveBinding) = unavailable else {
            Issue.record("a definitively unavailable secret must resolve the existing fallback policy")
            return
        }
        #expect(effectiveBinding.approvalPolicy == .manual)
        #expect(!effectiveBinding.allowsAutomaticResume)
        #expect(effectiveBinding.approvalRecordId == nil)
    }

    @Test func trustedResumeProposalsDoNotWaitForSigningSecretResolution() {
        for source in ["agent-hook", "process-detected"] {
            let binding = SurfaceResumeBindingSnapshot(
                command: "codex resume trusted-session",
                cwd: "/tmp/project",
                source: source,
                autoResume: true
            )

            let result = SurfaceResumeApprovalStore.approvalProposalContext(
                for: binding,
                signingSecretResolution: .pending
            )
            guard case let .resolved(context) = result else {
                Issue.record("\(source) must not depend on the signing secret")
                continue
            }
            #expect(context.effectiveBinding.allowsAutomaticResume)
            #expect(context.effectiveBinding.approvalPolicy == .auto)
            #expect(context.existingRecord == nil)
        }
    }


}

private final class LockedCallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private let result: Data
    private var calls = 0

    init(result: Data) {
        self.result = result
    }

    var callCount: Int {
        lock.withLock { calls }
    }

    func call() -> Data? {
        lock.withLock {
            calls += 1
            return result
        }
    }
}

private final class LockedJobScheduler: @unchecked Sendable {
    private let lock = NSLock()
    private var jobs: [@Sendable () -> Void] = []

    var count: Int {
        lock.withLock { jobs.count }
    }

    func append(_ job: @escaping @Sendable () -> Void) {
        lock.withLock {
            jobs.append(job)
        }
    }

    func runNext() {
        let job = lock.withLock {
            jobs.isEmpty ? nil : jobs.removeFirst()
        }
        job?()
    }
}

private final class LockedResultRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Data] = []

    var values: [Data] {
        lock.withLock { recorded }
    }

    func record(_ value: Data?) {
        if let value {
            lock.withLock { recorded.append(value) }
        }
    }
}

private final class LockedTaskRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recordedTask: Task<Void, Never>?

    var task: Task<Void, Never>? {
        lock.withLock { recordedTask }
    }

    func record(_ task: Task<Void, Never>) {
        lock.withLock {
            recordedTask = task
        }
    }
}
