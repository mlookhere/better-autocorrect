import Foundation

/// Cross-fitted exact-pair evidence. Labels from the scored fold never enter
/// its lookup table. No words, pairs or learned table are exported.
struct PairConfidence {
    private struct Pair: Hashable {
        let typed: String
        let target: String
    }
    private struct Example {
        let pair: Pair
        let correct: Bool
        let clean: Bool
        let fold: Int
    }
    private struct Support {
        var correct = 0
        var wrong = 0
        var folds: Set<Int> = []
    }
    private static let minimumSupport = [3, 5, 10, 20]
    private var examples: [Example] = []
    private var casesByFold = Array(repeating: 0, count: 5)
    private var cleanByFold = Array(repeating: 0, count: 5)

    mutating func record(typed: String, intended: String, fold: Int,
                         assessment: UnifiedCandidateFacade.Assessment) {
        precondition((0..<5).contains(fold))
        casesByFold[fold] += 1
        let clean = typed == intended
        if clean { cleanByFold[fold] += 1 }
        guard assessment.spellingSearchComplete,
              case .replace(let target) = assessment.research, target != typed,
              let evidence = assessment.automaticEvidence,
              evidence.originalMargin.isFinite, evidence.runnerMargin.isFinite,
              evidence.rawErrorCost > 0 else { return }
        examples.append(.init(pair: .init(typed: typed, target: target),
                              correct: !clean && target == intended,
                              clean: clean, fold: fold))
    }

    struct Result: Encodable {
        let minimumCorrectSupport: Int
        let counts: ConfidenceTraining.Counts
        let precisionLower95: Double?
        let falseCleanUpper95: Double?
        let qualifies: Bool
    }

    struct Report: Encodable {
        let method = "five-participant-fold-exact-pair-veto"
        let independent = false
        let automaticApproved = false
        let minimumSupportingFolds = 3
        let casesByFold: [Int]
        let cleanByFold: [Int]
        let scoredReplacements: Int
        let unseenPairReplacements: Int
        let conflictingPairReplacements: Int
        let results: [Result]
    }

    func finish() -> Report {
        var counts = Array(repeating: ConfidenceTraining.Counts(), count: Self.minimumSupport.count)
        var scored = 0, unseen = 0, conflicting = 0
        for fold in 0..<5 {
            var support: [Pair: Support] = [:]
            for row in examples where row.fold != fold {
                if row.correct {
                    support[row.pair, default: Support()].correct += 1
                    support[row.pair, default: Support()].folds.insert(row.fold)
                } else {
                    support[row.pair, default: Support()].wrong += 1
                }
            }
            for row in examples where row.fold == fold {
                scored += 1
                guard let evidence = support[row.pair] else { unseen += 1; continue }
                guard evidence.wrong == 0 else { conflicting += 1; continue }
                guard evidence.folds.count >= 3 else { continue }
                for (i, minimum) in Self.minimumSupport.enumerated() where evidence.correct >= minimum {
                    counts[i].record(correct: row.correct, clean: row.clean)
                }
            }
        }
        let clean = cleanByFold.reduce(0, +)
        let results = zip(Self.minimumSupport, counts).map { minimum, count in
            let lower = ConfidenceTraining.interval(successes: count.correct, total: count.automatic)?.lower
            let upper = ConfidenceTraining.interval(successes: count.falseClean, total: clean)?.upper
            return Result(minimumCorrectSupport: minimum, counts: count, precisionLower95: lower,
                falseCleanUpper95: upper, qualifies: scored == examples.count &&
                    casesByFold.allSatisfy { $0 > 0 } && count.automatic >= 200 && clean >= 1000 &&
                    (lower ?? 0) >= 0.98 && (upper ?? 1) <= 0.002)
        }
        return Report(casesByFold: casesByFold, cleanByFold: cleanByFold,
                      scoredReplacements: scored, unseenPairReplacements: unseen,
                      conflictingPairReplacements: conflicting, results: results)
    }

    static func selfTest() {
        let decision = UnifiedCandidateFacade.Assessment(baseline: .preserve, research: .replace("the"),
            candidateTexts: ["the"], spellingSearchComplete: true,
            automaticEvidence: .init(originalMargin: 10, runnerMargin: 6, rawErrorCost: 70))
        var evidence = PairConfidence()
        for fold in 0..<5 {
            for _ in 0..<2 { evidence.record(typed: "teh", intended: "the", fold: fold, assessment: decision) }
        }
        let report = evidence.finish()
        precondition(report.scoredReplacements == 10)
        precondition(report.results.map { $0.counts.correct } == [10, 10, 0, 0])
        precondition(report.results.allSatisfy { !$0.qualifies })
        evidence.record(typed: "teh", intended: "teh", fold: 0, assessment: decision)
        let conflict = evidence.finish()
        precondition(conflict.conflictingPairReplacements == 8)
        precondition(conflict.results[0].counts.automatic == 3)
        precondition(conflict.results[0].counts.falseClean == 1)
        var isolated = PairConfidence()
        for _ in 0..<20 { isolated.record(typed: "teh", intended: "the", fold: 0, assessment: decision) }
        precondition(isolated.finish().unseenPairReplacements == 20)
        precondition(isolated.finish().results.allSatisfy { $0.counts.automatic == 0 })
        precondition(PairConfidence().finish().results.allSatisfy { !$0.qualifies })
    }
}
