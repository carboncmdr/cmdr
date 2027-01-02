import CmdrFoundation
import Foundation
import Darwin
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

struct AggregateMemoryRetentionTests {






    @Test("Hibernation requires complete topology even when the known group is exclusive")
    func hibernationRejectsIncompleteTopology() {
        let agent = CmdrTopProcessInfo(
            pid: 42, parentPID: 1, name: "fixture", path: nil,
            ttyDevice: 0x123, cmdrWorkspaceID: nil, cmdrSurfaceID: nil,
            cmdrAttributionReason: nil, processGroupID: 42, terminalProcessGroupID: 42,
            cpuPercent: 0, residentBytes: 100, virtualBytes: 100, threadCount: 1
        )
        for (complete, missing) in [(true, 0), (false, 0), (true, 1)] {
            let snapshot = CmdrTopProcessSnapshot(
                processes: [agent], sampledAt: .now, includesProcessDetails: false,
                enumerationIsComplete: complete, enumerationMissingProcessCount: missing
            )
            let scope = snapshot.agentHibernationProcessScope(panelProcessIDs: [42], agentProcessIDs: [42])
            if complete && missing == 0 {
                #expect(!scope.containsUnrelatedProcess)
                #expect(scope.terminationProcessIDs == [42])
            } else {
                #expect(scope.containsUnrelatedProcess)
                #expect(scope.terminationProcessIDs.isEmpty)
            }
        }
    }


    private func process(
        pid: Int, parentPID: Int, bytes: Int64,
        name: String = "fixture", workspace: UUID? = nil
    ) -> CmdrTopProcessInfo {
        CmdrTopProcessInfo(
            pid: pid, parentPID: parentPID, name: name, path: "/private/project/tool",
            ttyDevice: nil, cmdrWorkspaceID: workspace, cmdrSurfaceID: nil,
            cmdrAttributionReason: nil, processGroupID: nil, terminalProcessGroupID: nil,
            cpuPercent: 0, memoryBytes: bytes, memorySource: .physicalFootprint,
            residentBytes: bytes, virtualBytes: bytes, threadCount: 1
        )
    }
}
