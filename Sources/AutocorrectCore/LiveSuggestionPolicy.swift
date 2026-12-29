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

    /// Word-only projection of the draft keyboard. Reviewed automatic decisions
    /// take precedence over expanded dictionary protection; explicit Keep vetoes all.
    /// Host eligibility and actual edits remain the caller's responsibility.
    public static func draftDecision(baseline: CorrectionDecision, expanded: @autoclosure () -> [String],
                                     token: String, protected: Bool, keep: Bool = false) -> CorrectionDecision {
        guard !keep else { return .preserve }
        if case .replace = baseline { return baseline }
        guard !protected else { return .preserve }
        return decision(baseline: baseline, expanded: expanded(), token: token, protected: false)
    }

    public static func alternatives(_ decision: CorrectionDecision) -> [String] {
        switch decision {
        case .preserve: []
        case .suggest(let words): words
        case .replace(let word): [word]
        }
    }
}
