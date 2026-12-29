import Foundation

/// Research-only supervised typo mapping, evaluated on participant-disjoint folds.
/// Learn from all eligible observations, not only the ranker's existing replacements.
/// No map or individual words are exported.
struct LearnedTypoMapping {
    private struct Example {
        let typed: String
        let intended: String
        let fold: Int
        let eligible: Bool
        let reviewedAutomatic: Bool
        let researchAutomatic: Bool
    }
    private struct Support {
        var target: String
        var count = 0
        var folds: Set<Int> = []
        var conflicting = false
    }
    private static let minimumSupport = [3, 5, 10, 20]
    private var examples: [Example] = []

    mutating func record(_ event: Event, assessment: UnifiedCandidateFacade.Assessment,
                         vocabulary: EnglishVocabulary, baseline: CorrectionEngine) {
        guard let fold = event.fold, (0..<5).contains(fold) else {
            preconditionFailure("missing training fold")
        }
        // Every observation contributes evidence, including clean words, protected
        // words, unsupported targets and contradictory intended words.
        let protected = vocabulary.protected.contains(event.typed) ||
            baseline.recognizes(event.typed) || baseline.protects(event.typed)
        func automatic(_ decision: CorrectionDecision) -> Bool {
            if case .replace = decision { return true }
            return false
        }
        examples.append(.init(typed: event.typed, intended: event.intended, fold: fold,
            eligible: !protected && assessment.spellingSearchComplete,
            reviewedAutomatic: automatic(assessment.baseline),
            researchAutomatic: automatic(assessment.research)))
    }

    struct Result: Encodable {
        let minimumSupport: Int
        let counts: ConfidenceTraining.Counts
        let outsideReviewedAutomatic: ConfidenceTraining.Counts
        let outsideResearchAutomatic: ConfidenceTraining.Counts
        let precisionLower95: Double?
        let falseCleanUpper95: Double?
        let qualifies: Bool
    }
    struct Report: Encodable {
        let method = "five-fold-unanimous-attested-typo-mapping"
        let independent = false
        let automaticApproved = false
        let minimumSupportingFolds = 3
        let casesByFold: [Int]
        let clean: Int
        let errors: Int
        let results: [Result]
    }

    func finish(vocabulary: EnglishVocabulary) -> Report {
        var counts = Array(repeating: ConfidenceTraining.Counts(), count: Self.minimumSupport.count)
        var outsideReviewed = counts
        var outsideResearch = counts
        var casesByFold = Array(repeating: 0, count: 5)
        let clean = examples.filter { $0.typed == $0.intended }.count
        for fold in 0..<5 {
            var mappings: [String: Support] = [:]
            for row in examples where row.fold != fold {
                var support = mappings[row.typed] ?? Support(target: row.intended)
                if row.intended != support.target { support.conflicting = true }
                support.count += 1
                support.folds.insert(row.fold)
                mappings[row.typed] = support
            }
            for row in examples where row.fold == fold {
                casesByFold[fold] += 1
                guard row.eligible, let support = mappings[row.typed],
                      !support.conflicting, support.folds.count >= 3,
                      support.target != row.typed, vocabulary.candidates.contains(support.target),
                      let cost = KeyboardErrorCost.cost(typed: row.typed, candidate: support.target),
                      (1...100).contains(cost) else { continue }
                for (i, minimum) in Self.minimumSupport.enumerated() where support.count >= minimum {
                    let correct = support.target == row.intended
                    let clean = row.typed == row.intended
                    counts[i].record(correct: correct, clean: clean)
                    if !row.reviewedAutomatic {
                        outsideReviewed[i].record(correct: correct, clean: clean)
                    }
                    if !row.researchAutomatic {
                        outsideResearch[i].record(correct: correct, clean: clean)
                    }
                }
            }
        }
        let results = Self.minimumSupport.enumerated().map { i, minimum in
            let count = counts[i]
            let lower = ConfidenceTraining.interval(successes: count.correct, total: count.automatic)?.lower
            let upper = ConfidenceTraining.interval(successes: count.falseClean, total: clean)?.upper
            return Result(minimumSupport: minimum, counts: count,
                outsideReviewedAutomatic: outsideReviewed[i], outsideResearchAutomatic: outsideResearch[i], precisionLower95: lower,
                falseCleanUpper95: upper, qualifies: casesByFold.allSatisfy { $0 > 0 } &&
                    count.automatic >= 200 && clean >= 1000 &&
                    (lower ?? 0) >= 0.98 && (upper ?? 1) <= 0.002)
        }
        return Report(casesByFold: casesByFold, clean: clean, errors: examples.count - clean, results: results)
    }

    static func selfTest() throws {
        let vocabulary = try EnglishVocabulary(candidates: Data("the\nthen\n".utf8),
                                               protection: Data("the\nthen\n".utf8))
        let baseline = EnglishBaseline.engine()
        let assessment = UnifiedCandidateFacade.Assessment(baseline: .preserve,
            research: .suggest(["the"]), candidateTexts: ["the"], spellingSearchComplete: true,
            automaticEvidence: nil)
        var mapping = Self()
        for fold in 0..<5 {
            for _ in 0..<2 {
                mapping.record(Event(typed: "teh", intended: "the", category: "error", fold: fold),
                    assessment: assessment, vocabulary: vocabulary, baseline: baseline)
            }
        }
        precondition(mapping.finish(vocabulary: vocabulary).results.map { $0.counts.correct } == [10, 10, 0, 0])
        mapping.record(Event(typed: "teh", intended: "teh", category: "identity", fold: 0),
            assessment: assessment, vocabulary: vocabulary, baseline: baseline)
        let conflict = mapping.finish(vocabulary: vocabulary)
        precondition(conflict.results[0].counts.automatic == 3)
        precondition(conflict.results[0].counts.falseClean == 1)
        precondition(conflict.results[0].outsideReviewedAutomatic.automatic == 3)
        precondition(conflict.results[0].outsideResearchAutomatic.correct == 2)
        precondition(conflict.results.allSatisfy { !$0.qualifies })
        var isolated = Self()
        for _ in 0..<20 {
            isolated.record(Event(typed: "teh", intended: "the", category: "error", fold: 0),
                assessment: assessment, vocabulary: vocabulary, baseline: baseline)
        }
        precondition(isolated.finish(vocabulary: vocabulary).results.allSatisfy { $0.counts.automatic == 0 })
    }
}
