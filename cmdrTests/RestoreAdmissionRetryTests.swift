import Foundation
import os
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

/// Regression coverage for #12084: a restore must not give up on the first
/// `busy` answer from the app's ownership scan.
///
/// Right after a relaunch several restored panes fire their session-start
/// hooks at once, so the app's ownership-sensitive process scan cannot settle
/// for a few seconds and answers `busy` with `retryable`. Aborting on that
/// answer left a bare shell whose binding then retired, so resumes only worked
/// once. The CLI now waits through a bounded delay budget.
@Suite struct RestoreAdmissionRetryPolicyTests {
    private struct AdmissionFailure: Error {
        let retryable: Bool
    }

    private static func isRetryable(_ error: Error) -> Bool {
        (error as? AdmissionFailure)?.retryable == true
    }




}

/// Ownership refreshes must finish while either Pi or another agent writes
/// its hook store. Main's fresh-scan contract (#12166) supersedes this branch's
/// per-kind quiescence checks: admission revalidates process identity and
/// claims the launch after this scan, without waiting for hook traffic to stop.
@MainActor
@Suite(.serialized)
struct LiveAgentIndexRelevantChurnTests {
    private static func makeHookStoreDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-relevant-churn-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }





}

/// #20186: retries of one restore share the anchor of its first request.
@Suite struct AgentRestoreAdmissionFreshnessAnchorTests {

}
