import Foundation
import Testing
@testable import CmdrFoundation

/// Covers ``CmdrInternalHostnames``: the slug algorithm shared by the app
/// (building a link) and the CLI (writing `/etc/hosts`), and the managed-block
/// splice that must never disturb the user's own entries.
@Suite("Internal hostnames")
struct CmdrInternalHostnamesTests {
    @Test("Prefers a slugged label over the id; falls back when the label has nothing usable")
    func hostnamePrefersLabel() {
        #expect(CmdrInternalHostnames().hostname(id: "vm-abc123", label: "My Server!") == "my-server.internal")
        #expect(CmdrInternalHostnames().hostname(id: "vm-abc123", label: nil) == "vm-abc123.internal")
        #expect(CmdrInternalHostnames().hostname(id: "vm-abc123", label: "🎉🎉🎉") == "vm-abc123.internal")
    }

    @Test("Slugging lowercases, collapses runs of separators, and trims edges")
    func slugNormalizes() {
        #expect(CmdrInternalHostnames().slug("My  Cool_Server!!") == "my-cool-server")
        #expect(CmdrInternalHostnames().slug("  --leading and trailing--  ") == "leading-and-trailing")
        #expect(CmdrInternalHostnames().slug("") == nil)
        #expect(CmdrInternalHostnames().slug("!!!") == nil)
    }

    @Test("Renders one sorted line per hostname, across machines")
    func rendersSortedBody() {
        let entries = [
            CmdrInternalHostnames.Entry(address: "10.0.0.2", hostnames: ["vm-b.internal", "staging.internal"]),
            CmdrInternalHostnames.Entry(address: "10.0.0.1", hostnames: ["vm-a.internal"]),
        ]
        #expect(CmdrInternalHostnames().renderBlockBody(entries) == [
            "10.0.0.1 vm-a.internal",
            "10.0.0.2 staging.internal",
            "10.0.0.2 vm-b.internal",
        ].joined(separator: "\n"))
    }

    @Test("Appends the managed block to a file with no prior block")
    func appendsWhenAbsent() {
        let current = "127.0.0.1 localhost\n"
        let merged = CmdrInternalHostnames().mergedHostsFile(current: current, body: "10.0.0.1 vm-a.internal")
        #expect(merged.contains("127.0.0.1 localhost"))
        #expect(merged.contains(CmdrInternalHostnames().blockBeginMarker))
        #expect(merged.contains("10.0.0.1 vm-a.internal"))
        #expect(merged.contains(CmdrInternalHostnames().blockEndMarker))
    }

    @Test("Replaces a prior block in place, leaving surrounding lines untouched")
    func replacesExistingBlock() {
        let current = """
        127.0.0.1 localhost
        \(CmdrInternalHostnames().blockBeginMarker)
        10.0.0.1 vm-old.internal
        \(CmdrInternalHostnames().blockEndMarker)
        192.168.1.1 nas.local
        """
        let merged = CmdrInternalHostnames().mergedHostsFile(current: current, body: "10.0.0.2 vm-new.internal")
        #expect(!merged.contains("vm-old.internal"))
        #expect(merged.contains("vm-new.internal"))
        #expect(merged.contains("192.168.1.1 nas.local"))
        #expect(merged.contains("127.0.0.1 localhost"))
    }

    @Test("An empty body removes the block entirely, without leaving a stray blank line")
    func emptyBodyRemovesBlock() {
        let current = """
        127.0.0.1 localhost

        \(CmdrInternalHostnames().blockBeginMarker)
        10.0.0.1 vm-old.internal
        \(CmdrInternalHostnames().blockEndMarker)
        """
        let merged = CmdrInternalHostnames().mergedHostsFile(current: current, body: "")
        #expect(!merged.contains("cmdr managed"))
        #expect(!merged.contains("vm-old.internal"))
        #expect(merged == "127.0.0.1 localhost")
    }

    @Test("An already-empty file with an empty body changes nothing")
    func emptyBodyOnFileWithNoBlockIsANoOp() {
        let current = "127.0.0.1 localhost\n"
        #expect(CmdrInternalHostnames().mergedHostsFile(current: current, body: "") == current)
    }

    @Test("A port link is always the raw private address, never the .internal name")
    func directPortURLUsesTheRawAddress() {
        // Deliberately not the `.internal` name: it only resolves once
        // `cmdr vpn hosts` has synced `/etc/hosts`, and a link that only
        // sometimes works is worse than one that always does.
        #expect(CmdrInternalHostnames().directPortURL(privateAddress: "10.0.0.2", port: 8000) == "http://10.0.0.2:8000")
    }

    @Test("Brackets an IPv6 address the way every URL scheme requires")
    func directPortURLBracketsIPv6() {
        #expect(
            CmdrInternalHostnames().directPortURL(privateAddress: "fd60:1e5e:6720::3", port: 22)
                == "http://[fd60:1e5e:6720::3]:22"
        )
    }

    @Test("A dev build's scoped block coexists with the production block; each clears only its own")
    func scopedBlocksCoexist() {
        let prod = CmdrInternalHostnames().mergedHostsFile(current: "127.0.0.1 localhost\n", body: "10.16.179.2 prod.internal")
        let both = CmdrInternalHostnames().mergedHostsFile(current: prod, body: "10.16.170.2 dev.internal", scope: "cmdr-staging")
        #expect(both.contains("10.16.179.2 prod.internal"))
        #expect(both.contains("10.16.170.2 dev.internal"))
        #expect(both.contains("# BEGIN cmdr managed hosts [cmdr-staging] (cmdr vpn hosts)"))
        #expect(both.contains(CmdrInternalHostnames().blockBeginMarker), "the production block keeps its historical markers")
        // The default scope name is the unscoped block.
        #expect(CmdrInternalHostnames().blockBeginMarker(scope: "cmdr") == CmdrInternalHostnames().blockBeginMarker)
        #expect(CmdrInternalHostnames().blockBeginMarker(scope: nil) == CmdrInternalHostnames().blockBeginMarker)
        let devCleared = CmdrInternalHostnames().mergedHostsFile(current: both, body: "", scope: "cmdr-staging")
        #expect(devCleared.contains("prod.internal") && !devCleared.contains("dev.internal"))
        let prodCleared = CmdrInternalHostnames().mergedHostsFile(current: both, body: "", scope: "cmdr")
        #expect(!prodCleared.contains("prod.internal") && prodCleared.contains("dev.internal"))
    }
}
