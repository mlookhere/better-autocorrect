/// Research-only phonetic evidence: expand suggestions or veto an existing
/// automatic decision. A phonetic candidate cannot independently authorize it.
public enum PhoneticFallback {
    public struct Candidate: Equatable, Sendable {
        public let word: String
        public let score: Double
        public init(word: String, score: Double) {
            self.word = word
            self.score = score
        }
    }
    public enum Policy: Sendable { case suggestionsOnly, vetoExperiment }

    public static func decide(original: String, originalScore: Double,
                              baseline: CorrectionDecision, editCandidates: [Candidate],
                              phoneticCandidates: [Candidate], complete: Bool,
                              protected: Bool, policy: Policy = .suggestionsOnly) -> CorrectionDecision {
        guard !protected else { return .preserve }
        guard complete, originalScore.isFinite, phoneticCandidates.count <= 1024,
              editCandidates.count <= 4096 else { return baseline }
        func valid(_ value: Candidate) -> Bool {
            value.word != original && (1...32).contains(value.word.utf8.count) &&
                value.word.utf8.allSatisfy { (97...122).contains($0) } && value.score.isFinite
        }
        guard editCandidates.allSatisfy(valid), phoneticCandidates.allSatisfy(valid)
        else { return baseline }
        var scores: [String: Double] = [:]
        for candidate in editCandidates {
            scores[candidate.word] = max(scores[candidate.word] ?? -.infinity, candidate.score)
        }
        let baselineScores = scores
        // Fixed conservative discount for an additional source with coarse collisions.
        for candidate in phoneticCandidates where baselineScores[candidate.word] == nil {
            scores[candidate.word] = max(scores[candidate.word] ?? -.infinity, candidate.score - 1.5)
        }
        let ranked = scores.filter { $0.value > originalScore }.sorted {
            $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
        }
        if case .replace(let word) = baseline {
            guard policy == .vetoExperiment, let winner = ranked.first,
                  let existing = baselineScores[word], baselineScores[winner.key] == nil,
                  winner.value >= existing + 1.5 else { return baseline }
        }
        let suggestions = ranked.prefix(2).map(\.key)
        return suggestions.isEmpty ? baseline : .suggest(suggestions)
    }
}
