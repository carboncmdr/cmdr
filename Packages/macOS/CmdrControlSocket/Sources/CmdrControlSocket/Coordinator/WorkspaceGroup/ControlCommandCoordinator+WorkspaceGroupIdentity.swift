internal import Foundation

/// Normalizes and validates the caller-owned identity accepted by workspace-group creation.
///
/// Both `external_id` and `idempotency_key` are accepted spellings of the same
/// window-scoped identity. This is a local copy of CmdrCore's
/// `WorkspaceGroupIdentityResolution`, kept inside the package so
/// CmdrControlSocket no longer depends on CmdrCore.
struct WorkspaceGroupIdentityResolution: Equatable, Sendable {
    enum Field: String, Equatable, Sendable {
        case externalID = "external_id"
        case idempotencyKey = "idempotency_key"
    }

    enum Input: Equatable, Sendable {
        case absent
        case string(String)
        case invalid
    }

    enum ValidationError: Error, Equatable, Sendable {
        case nonString(field: Field)
        case empty(field: Field)
        case mismatchedAliases
    }

    let value: String?

    init(
        externalID: Input = .absent,
        idempotencyKey: Input = .absent
    ) throws {
        let normalizedExternalID = try Self.normalize(externalID, field: .externalID)
        let normalizedIdempotencyKey = try Self.normalize(idempotencyKey, field: .idempotencyKey)
        if let normalizedExternalID,
           let normalizedIdempotencyKey,
           normalizedExternalID != normalizedIdempotencyKey {
            throw ValidationError.mismatchedAliases
        }
        value = normalizedExternalID ?? normalizedIdempotencyKey
    }

    private static func normalize(_ input: Input, field: Field) throws -> String? {
        switch input {
        case .absent:
            return nil
        case .invalid:
            throw ValidationError.nonString(field: field)
        case .string(let raw):
            let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !normalized.isEmpty else {
                throw ValidationError.empty(field: field)
            }
            return normalized
        }
    }
}

extension ControlCommandCoordinator {
    /// Parses the two accepted spellings for a caller-owned group identity.
    /// `external_id` is the durable model name; `idempotency_key` is the
    /// standard retry-oriented alias. Supplying both is allowed only when they
    /// agree exactly after trimming.
    func workspaceGroupExternalID(
        _ params: [String: JSONValue]
    ) -> (value: String?, error: ControlCallResult?) {
        do {
            let resolution = try WorkspaceGroupIdentityResolution(
                externalID: workspaceGroupIdentityInput(params["external_id"]),
                idempotencyKey: workspaceGroupIdentityInput(params["idempotency_key"])
            )
            return (resolution.value, nil)
        } catch let error as WorkspaceGroupIdentityResolution.ValidationError {
            switch error {
            case .nonString(let field):
                return (nil, .err(
                    code: "invalid_params",
                    message: workspaceGroupStrings().idempotencyKeyMustBeString,
                    data: .object(["field": .string(field.rawValue)])
                ))
            case .empty(let field):
                return (nil, .err(
                    code: "invalid_params",
                    message: workspaceGroupStrings().idempotencyKeyMustNotBeEmpty,
                    data: .object(["field": .string(field.rawValue)])
                ))
            case .mismatchedAliases:
                return (nil, .err(
                    code: "invalid_params",
                    message: workspaceGroupStrings().idempotencyKeysMustMatch,
                    data: nil
                ))
            }
        } catch {
            assertionFailure("Unexpected workspace-group identity validation error: \(error)")
            return (nil, .err(
                code: "invalid_params",
                message: workspaceGroupStrings().idempotencyKeyMustBeString,
                data: nil
            ))
        }
    }

    private func workspaceGroupIdentityInput(
        _ value: JSONValue?
    ) -> WorkspaceGroupIdentityResolution.Input {
        guard let value else { return .absent }
        if case .null = value { return .absent }
        guard case .string(let raw) = value else { return .invalid }
        return .string(raw)
    }
}
