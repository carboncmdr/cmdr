import Testing
import CmdrCore

@Suite("Workspace group identity resolution")
struct WorkspaceGroupIdentityResolutionTests {
    @Test("normalizes either accepted alias")
    func normalizesAliases() throws {
        let external = try WorkspaceGroupIdentityResolution(
            externalID: .string("  repo:cmdr  ")
        )
        #expect(external.value == "repo:cmdr")

        let retry = try WorkspaceGroupIdentityResolution(
            idempotencyKey: .string(" repo:cmdr ")
        )
        #expect(retry.value == "repo:cmdr")
    }

    @Test("accepts matching aliases after normalization")
    func matchingAliases() throws {
        let resolution = try WorkspaceGroupIdentityResolution(
            externalID: .string("repo:cmdr"),
            idempotencyKey: .string(" repo:cmdr ")
        )
        #expect(resolution.value == "repo:cmdr")
    }

    @Test("omitted and null-equivalent inputs produce no identity")
    func absentInputs() throws {
        let resolution = try WorkspaceGroupIdentityResolution()
        #expect(resolution.value == nil)
    }

    @Test("rejects malformed, blank, and mismatched inputs")
    func validationErrors() {
        #expect(throws: WorkspaceGroupIdentityResolution.ValidationError.nonString(field: .externalID)) {
            try WorkspaceGroupIdentityResolution(externalID: .invalid)
        }
        #expect(throws: WorkspaceGroupIdentityResolution.ValidationError.empty(field: .idempotencyKey)) {
            try WorkspaceGroupIdentityResolution(idempotencyKey: .string(" \n "))
        }
        #expect(throws: WorkspaceGroupIdentityResolution.ValidationError.mismatchedAliases) {
            try WorkspaceGroupIdentityResolution(
                externalID: .string("repo:a"),
                idempotencyKey: .string("repo:b")
            )
        }
    }
}
