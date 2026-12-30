import Foundation

/// A deserialized cmdr.json schema that validators share instead of re-parsing.
///
/// The tree is never mutated after parsing, so concurrent reads are safe.
struct CmdrParsedConfigSchema: @unchecked Sendable {
    /// The schema embedded in CmdrFoundation, parsed on first use.
    static let embedded = CmdrParsedConfigSchema(data: CmdrEmbeddedConfigSchema.data)

    let root: [String: Any]

    init(data: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any] else {
            preconditionFailure("cmdr.json schema is not a JSON object")
        }
        self.root = root
    }
}
