/// Research log-score ranker. Priors must be comparable, not raw AOSP ordinals.
public struct CandidateRanker: Sendable {
    public enum Mode: Sendable { case suggestionsOnly, automaticExperiment }
    public struct Input: Sendable {
        public let word: String
        public let errorCost: Int
        public let logPrior: Double
        public let contextAdjustment: Double
        public let observedCount: UInt64
        public init(word: String, errorCost: Int, logPrior: Double,
                    contextAdjustment: Double = 0, observedCount: UInt64 = 0) {
            self.word = word
            self.errorCost = errorCost
            self.logPrior = logPrior
            self.contextAdjustment = contextAdjustment
            self.observedCount = observedCount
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
    private static func validContext(_ value: Double) -> Bool {
        value.isFinite && (0...4).contains(value)
    }

    /// The replacement policy is an explicitly selected offline experiment.
    /// UI truncation happens after scoring. Never infer completeness from list length.
    public static func assess(original: String, originalIsKnown: Bool,
                              originalIsProtected: Bool = false,
                              originalLogPrior: Double, candidates: [Input],
                              originalContextAdjustment: Double = 0,
                              completeCandidateSet: Bool = false,
                              mode: Mode = .suggestionsOnly) -> Assessment {
        let preserve = Assessment(ranked: [], marginOverOriginal: nil,
                                  marginOverRunnerUp: nil, decision: .preserve)
        guard validWord(original), original.utf8.count >= 3, !originalIsKnown,
              !originalIsProtected, validPrior(originalLogPrior),
              validContext(originalContextAdjustment),
              candidates.count <= 53 * original.utf8.count + 25 else { return preserve }

        var seen = Set<String>()
        var scored: [(input: Input, ranked: Ranked)] = []
        for candidate in candidates {
            guard validWord(candidate.word), candidate.word != original,
                  (1...200).contains(candidate.errorCost), validPrior(candidate.logPrior),
                  validContext(candidate.contextAdjustment),
                  seen.insert(candidate.word).inserted else { return preserve }
            let score = candidate.logPrior - 0.02 * Double(candidate.errorCost) + candidate.contextAdjustment
            scored.append((candidate, Ranked(word: candidate.word, score: score)))
        }
        scored.sort { $0.ranked.score == $1.ranked.score ? $0.ranked.word < $1.ranked.word : $0.ranked.score > $1.ranked.score }
        guard let best = scored.first else { return preserve }
        let originalScore = originalLogPrior + originalContextAdjustment
        let margin = best.ranked.score - originalScore
        let runnerUp = scored.dropFirst().first.map { best.ranked.score - $0.ranked.score }
        let suggestions = scored.filter { $0.ranked.score > originalScore }.prefix(3).map { $0.ranked.word }
        // Fixed hypotheses, not confidence probabilities. Short tokens need extra evidence.
        let short = original.utf8.count == 3
        let replacementEligible = mode == .automaticExperiment && completeCandidateSet &&
            best.input.errorCost <= 100 && best.input.observedCount >= 10_000 &&
            margin >= (short ? 6 : 4) && (runnerUp ?? margin) >= (short ? 2.5 : 1.5)
        let decision: CorrectionDecision = replacementEligible ? .replace(best.ranked.word) :
            (suggestions.isEmpty ? .preserve : .suggest(suggestions))
        return Assessment(ranked: scored.map(\.ranked),
                          marginOverOriginal: margin, marginOverRunnerUp: runnerUp,
                          decision: decision)
    }
}
