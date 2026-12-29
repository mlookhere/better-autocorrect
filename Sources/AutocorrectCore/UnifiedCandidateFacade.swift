/// Research-only comparison. Never applies a decision to a document.
public struct UnifiedCandidateFacade: Sendable {
    /// Observable evidence for an already authorized *research* replacement.
    /// No intended word or label enters this record.
    public struct AutomaticEvidence: Equatable, Sendable {
        public let originalMargin: Double
        public let runnerMargin: Double
        public let rawErrorCost: Int
    }

    public struct Assessment: Equatable, Sendable {
        public let baseline: CorrectionDecision
        public let research: CorrectionDecision
        public let candidateTexts: [String]
        public let spellingSearchComplete: Bool
        public let automaticEvidence: AutomaticEvidence?
    }

    private let baseline: CorrectionEngine
    private let index: IndexedLexicon
    private let trie: TwoEditLexicon
    private let prior: FrequencyPrior
    private let context: BigramContext
    private let protection: ProtectedVocabulary
    private let contractions: ContractionRules

    public init(pack: ResearchLanguagePack, prior: FrequencyPrior, context: BigramContext,
                protection: ProtectedVocabulary, contractions: ContractionRules,
                baseline: CorrectionEngine = EnglishBaseline.engine()) throws {
        try self.init(vocabulary: Set(pack.entries.map(\.word)), prior: prior,
                      context: context, protection: protection, contractions: contractions,
                      baseline: baseline)
    }

    /// Candidate vocabulary is supplied separately from observed frequency evidence.
    /// The caller is responsible for provenance and independent policy validation.
    public init(vocabulary: Set<String>, prior: FrequencyPrior, context: BigramContext,
                protection: ProtectedVocabulary, contractions: ContractionRules,
                baseline: CorrectionEngine = EnglishBaseline.engine()) throws {
        guard !vocabulary.isEmpty, vocabulary.count <= 250_000 else {
            throw FrequencyPrior.ValidationError.invalidVocabulary
        }
        let entries = vocabulary.sorted().map { word in
            IndexedLexicon.Entry(word: word, frequency: prior.count(for: word))
        }
        index = try IndexedLexicon(entries: entries)
        trie = try TwoEditLexicon(entries: entries.map { .init(word: $0.word, frequency: $0.frequency) })
        self.prior = prior
        self.context = context
        self.protection = protection
        self.contractions = contractions
        self.baseline = baseline
    }

    public func assess(_ typed: String, previous: String? = nil, keep: Bool = false,
                       maxVisited: Int = 50_000, maxMatches: Int = 1_024) -> Assessment {
        let current = baseline.decision(for: typed)
        func result(_ decision: CorrectionDecision = .preserve, candidates: [String] = [],
                    complete: Bool = true, evidence: AutomaticEvidence? = nil) -> Assessment {
            .init(baseline: current, research: decision, candidateTexts: candidates,
                  spellingSearchComplete: complete, automaticEvidence: evidence)
        }
        guard !keep, (2...32).contains(typed.utf8.count),
              typed.utf8.allSatisfy({ (97...122).contains($0) }),
              !index.contains(typed), !protection.contains(typed) else { return result() }

        let contraction = Self.alternatives(contractions.decision(for: typed))
        let segmentation = WordSegmentation.assess(typed, known: { index.contains($0) },
            pairCount: { context.count(previous: $0, word: $1) })
        let structural = Self.unique(contraction + Self.alternatives(segmentation.decision))
        let structuralCandidates = contraction + segmentation.candidates.map(\.text)
        guard typed.utf8.count >= 3 else {
            return result(Self.suggest(structural), candidates: Self.unique(structuralCandidates))
        }

        func adjustment(_ word: String) -> Double {
            context.adjustment(previous: previous, word: word, unigramLogPrior: prior.logPrior(for: word))
        }
        func input(_ word: String, cost: Int) -> CandidateRanker.Input {
            .init(word: word, errorCost: RepeatedLetterEvidence.adjustedCost(typed: typed, candidate: word, baseCost: cost),
                  logPrior: prior.logPrior(for: word), contextAdjustment: adjustment(word),
                  observedCount: prior.count(for: word))
        }
        func rank(_ candidates: [CandidateRanker.Input], complete: Bool) -> CandidateRanker.Assessment {
            CandidateRanker.assess(original: typed, originalIsKnown: false,
                originalLogPrior: prior.logPrior(for: typed), candidates: candidates,
                originalContextAdjustment: adjustment(typed), completeCandidateSet: complete,
                mode: .automaticExperiment)
        }
        let one = index.lookupAll(typed)
        let single = rank(one.candidates.map { input($0.entry.word, cost: $0.errorCost) }, complete: one.isComplete)
        let two = trie.lookup(typed, maxVisited: maxVisited, maxMatches: maxMatches)
        let complete = one.isComplete && two.isComplete && two.matches.count <= 53 * typed.utf8.count + 25
        let expanded = complete ? rank(two.matches.map { input($0.entry.word, cost: $0.errorCost) }, complete: true) : nil
        let spelling = ReplacementConsensus.decide(single: single.decision,
            expanded: expanded?.decision ?? .preserve, complete: complete)
        let candidates = Self.unique(structuralCandidates + single.ranked.map(\.word) + (expanded?.ranked.map(\.word) ?? []))
        // Structural candidates are not scored on the spelling scale. They veto promotion,
        // and deterministic family order is a display policy, not calibrated confidence.
        if complete, structuralCandidates.isEmpty, case .replace(let target) = spelling {
            let evidence: AutomaticEvidence?
            if let expanded, let a = single.marginOverOriginal, let b = expanded.marginOverOriginal,
               let cost = KeyboardErrorCost.cost(typed: typed, candidate: target) {
                evidence = .init(originalMargin: min(a, b),
                    runnerMargin: min(single.marginOverRunnerUp ?? a, expanded.marginOverRunnerUp ?? b),
                    rawErrorCost: cost)
            } else { evidence = nil }
            return result(spelling, candidates: candidates, evidence: evidence)
        }
        return result(Self.suggest(structural + Self.alternatives(spelling)), candidates: candidates, complete: complete)
    }

    private static func alternatives(_ decision: CorrectionDecision) -> [String] {
        switch decision {
        case .preserve: []
        case .replace(let value): [value]
        case .suggest(let values): values
        }
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }

    private static func suggest(_ values: [String]) -> CorrectionDecision {
        let suggestions = Array(unique(values).prefix(2))
        return suggestions.isEmpty ? .preserve : .suggest(suggestions)
    }
}
