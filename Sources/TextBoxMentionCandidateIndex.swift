import Foundation

/// Ranks text-box mention candidates for an inline query.
struct TextBoxMentionCandidateIndex: Sendable {
    private let candidates: [TextBoxMentionCandidate]
    private let emptyQueryCandidates: [TextBoxMentionCandidate]

    init(candidates: [TextBoxMentionCandidate]) {
        self.candidates = candidates
        emptyQueryCandidates = candidates.sorted { lhs, rhs in
            if lhs.priority != rhs.priority {
                return lhs.priority < rhs.priority
            }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
    }

    func rankedCandidates(
        matching rawQuery: String,
        limit: Int,
        shouldCancel: @escaping () -> Bool = { false }
    ) -> [TextBoxMentionCandidate] {
        guard limit > 0, !shouldCancel() else { return [] }
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return Array(emptyQueryCandidates.prefix(limit))
        }

        let loweredQuery = query.lowercased()
        var matches: [TextBoxMentionCandidate] = []
        matches.reserveCapacity(min(candidates.count, limit))
        for candidate in candidates {
            if shouldCancel() { return [] }
            let haystack = (candidate.title + "\n" + candidate.searchKey).lowercased()
            if haystack.contains(loweredQuery) {
                matches.append(candidate)
                if matches.count >= limit { break }
            }
        }
        return matches
    }
}
