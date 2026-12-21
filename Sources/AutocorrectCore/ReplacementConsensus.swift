/// Offline policy experiment: a broader candidate search may veto, but never
/// independently authorize, an automatic replacement.
public enum ReplacementConsensus {
    public static func decide(single: CorrectionDecision, expanded: CorrectionDecision,
                              complete: Bool) -> CorrectionDecision {
        func alternatives(_ decision: CorrectionDecision) -> [String] {
            switch decision {
            case .preserve: []
            case .suggest(let values): values
            case .replace(let value): [value]
            }
        }
        guard single != .preserve else {
            // The caller must perform original-word and domain protection before search.
            let candidates = alternatives(expanded)
            return complete && !candidates.isEmpty ? .suggest(Array(candidates.prefix(2))) : .preserve
        }
        let first = alternatives(single)
        let broader = alternatives(expanded)
        if complete, case .replace(let value) = single, expanded == .replace(value) {
            return .replace(value)
        }
        var seen = Set<String>()
        let suggestions = ((complete ? broader : []) + first)
            .filter { seen.insert($0).inserted }.prefix(2)
        return suggestions.isEmpty ? .preserve : .suggest(Array(suggestions))
    }
}
