/// Merge explicit-tap spelling alternatives without granting automatic permission.
/// The reviewed baseline is the only automatic source.
public enum LiveSuggestionPolicy {
    public static func decision(baseline: CorrectionDecision, expanded: [String],
                                token: String, protected: Bool) -> CorrectionDecision {
        guard !protected else { return .preserve }
        if case .replace = baseline { return baseline }
        let original: [String]
        if case .suggest(let words) = baseline { original = words } else { original = [] }
        var seen: Set<String> = [token.lowercased()]
        let values = (expanded + original).filter { candidate in
            (1...32).contains(candidate.utf8.count) &&
                candidate.utf8.allSatisfy { (65...90).contains($0) || (97...122).contains($0) } &&
                seen.insert(candidate.lowercased()).inserted
        }.prefix(2)
        return values.isEmpty ? .preserve : .suggest(Array(values))
    }

    public static func alternatives(_ decision: CorrectionDecision) -> [String] {
        switch decision {
        case .preserve: []
        case .suggest(let words): words
        case .replace(let word): [word]
        }
    }
}
