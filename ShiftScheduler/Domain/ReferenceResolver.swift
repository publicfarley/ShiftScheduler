import Foundation

/// Pure lookup of shift types and locations from a human-written reference:
/// a UUID, a title/name (case-insensitive), or, for shift types, a symbol.
/// A reference must match exactly one value.
nonisolated enum ReferenceResolver {
    struct Candidate: Equatable, Sendable {
        let id: UUID
        let name: String
    }

    enum Failure: Error, Equatable, Sendable {
        case notFound(reference: String)
        case ambiguous(reference: String, candidates: [Candidate])
    }

    /// Matches by UUID, then title (case-insensitive), then exact symbol.
    static func shiftType(_ reference: String, in types: [ShiftType]) -> Result<ShiftType, Failure> {
        if let id = UUID(uuidString: reference), let match = types.first(where: { $0.id == id }) {
            return .success(match)
        }
        let byTitle = types.filter { $0.title.caseInsensitiveCompare(reference) == .orderedSame }
        if let result = unique(byTitle, reference: reference, candidate: { Candidate(id: $0.id, name: $0.title) }) { return result }
        let bySymbol = types.filter { $0.symbol == reference }
        if let result = unique(bySymbol, reference: reference, candidate: { Candidate(id: $0.id, name: $0.title) }) { return result }
        return .failure(.notFound(reference: reference))
    }

    /// Matches by UUID, then name (case-insensitive).
    static func location(_ reference: String, in locations: [Location]) -> Result<Location, Failure> {
        if let id = UUID(uuidString: reference), let match = locations.first(where: { $0.id == id }) {
            return .success(match)
        }
        let byName = locations.filter { $0.name.caseInsensitiveCompare(reference) == .orderedSame }
        if let result = unique(byName, reference: reference, candidate: { Candidate(id: $0.id, name: $0.name) }) { return result }
        return .failure(.notFound(reference: reference))
    }

    /// Nil when nothing matched, so the caller can try the next rule.
    private static func unique<T>(
        _ matches: [T],
        reference: String,
        candidate: (T) -> Candidate
    ) -> Result<T, Failure>? {
        guard let first = matches.first else { return nil }
        guard matches.count == 1 else {
            return .failure(.ambiguous(
                reference: reference,
                candidates: matches.map(candidate)
            ))
        }
        return .success(first)
    }
}
