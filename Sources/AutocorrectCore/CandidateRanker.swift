/// Experimental log-score ranker. Priors must already be calibrated on one
/// comparable scale; raw AOSP ordinals and corpus counts are not probabilities.
public struct CandidateRanker: Sendable {
    public struct Input: Sendable {
        public let word: String
        public let errorCost: Int
        public let logPrior: Double
        public init(word: String, errorCost: Int, logPrior: Double) {
            self.word = word
            self.errorCost = errorCost
            self.logPrior = logPrior
        }
    }

    public struct Ranked: Equatable, Sendable {
        public let word: String
        public let score: Double
    }

    public struct Assessment: Equatable, Sendable {
        public let ranked: [Ranked]
        public let marginOverOriginal: Double?
        public let marginOverRunnerUp: Double?
        public let decision: CorrectionDecision
    }

    private static func validWord(_ word: String) -> Bool {
        (1...32).contains(word.utf8.count) && word.utf8.allSatisfy { (97...122).contains($0) }
    }

    private static func validPrior(_ value: Double) -> Bool {
        value.isFinite && (-40...0).contains(value)
    }

    /// Suggestions only. Automatic correction remains a separate, evaluated policy.
    public static func assess(original: String, originalIsKnown: Bool,
                              originalIsProtected: Bool = false,
                              originalLogPrior: Double, candidates: [Input]) -> Assessment {
        let preserve = Assessment(ranked: [], marginOverOriginal: nil,
                                  marginOverRunnerUp: nil, decision: .preserve)
        guard validWord(original), original.utf8.count >= 3, !originalIsKnown,
              !originalIsProtected, validPrior(originalLogPrior), candidates.count <= 16 else { return preserve }

        var seen = Set<String>()
        var ranked: [Ranked] = []
        for candidate in candidates {
            guard validWord(candidate.word), candidate.word != original,
                  (1...200).contains(candidate.errorCost), validPrior(candidate.logPrior),
                  seen.insert(candidate.word).inserted else { return preserve }
            // Hypothesis for calibration: 100 cost units = 2 log-score units.
            ranked.append(Ranked(word: candidate.word,
                                 score: candidate.logPrior - 0.02 * Double(candidate.errorCost)))
        }
        ranked.sort { $0.score == $1.score ? $0.word < $1.word : $0.score > $1.score }
        guard let best = ranked.first else { return preserve }
        let suggestions = ranked.filter { $0.score > originalLogPrior }.prefix(3).map(\.word)
        return Assessment(ranked: ranked,
                          marginOverOriginal: best.score - originalLogPrior,
                          marginOverRunnerUp: ranked.dropFirst().first.map { best.score - $0.score },
                          decision: suggestions.isEmpty ? .preserve : .suggest(suggestions))
    }
}
