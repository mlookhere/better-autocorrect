import Foundation

/// Offline cross-fitted veto classifier. Features come only from typed input and
/// the existing consensus candidate. Intended text is used only as a label.
struct LearnedConfidence {
    private struct Example {
        let features: [Double]
        let correct: Bool
        let clean: Bool
        let fold: Int
    }
    private static let thresholds = [0.98, 0.99, 0.995]
    private var examples: [Example] = []
    private var cleanByFold = Array(repeating: 0, count: 5)
    private var casesByFold = Array(repeating: 0, count: 5)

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
        let a = Array(typed.utf8), b = Array(target.utf8)
        let sameLength = a.count == b.count
        let mismatch = sameLength ? a.indices.filter { a[$0] != b[$0] } : []
        let substitution = sameLength && mismatch.count == 1
        let transpose = sameLength && mismatch.count == 2 && mismatch[1] == mismatch[0] + 1 &&
            a[mismatch[0]] == b[mismatch[1]] && a[mismatch[1]] == b[mismatch[0]]
        let features: [Double] = [
            1, min(evidence.originalMargin, 20) / 20, min(evidence.runnerMargin, 10) / 10,
            min(Double(evidence.rawErrorCost), 200) / 200,
            Double(min(a.count, 16)) / 16,
            substitution ? 1 : 0, transpose ? 1 : 0,
            a.count < b.count ? 1 : 0, a.count > b.count ? 1 : 0,
            a.first == b.first ? 1 : 0, a.last == b.last ? 1 : 0,
            min(Double(assessment.candidateTexts.count), 100) / 100,
            assessment.baseline == .replace(target) ? 1 : 0
        ]
        examples.append(Example(features: features, correct: !clean && target == intended,
                                clean: clean, fold: fold))
    }

    private static func probability(_ x: [Double], weights: [Double]) -> Double {
        let score = zip(x, weights).reduce(0.0) { $0 + $1.0 * $1.1 }
        return 1 / (1 + exp(-max(-40, min(40, score))))
    }

    // Fixed hyperparameters, bounded batch gradient descent, L2 regularization.
    // A fold's labels are never supplied to its model.
    private static func fit(_ rows: [Example]) -> [Double]? {
        guard let first = rows.first, rows.contains(where: \.correct),
              rows.contains(where: { !$0.correct }) else { return nil }
        var weights = Array(repeating: 0.0, count: first.features.count)
        for _ in 0..<200 {
            var gradient = Array(repeating: 0.0, count: weights.count)
            for row in rows {
                let error = probability(row.features, weights: weights) - (row.correct ? 1 : 0)
                for j in weights.indices { gradient[j] += error * row.features[j] }
            }
            for j in weights.indices {
                let penalty = j == 0 ? 0 : 0.001 * weights[j]
                weights[j] -= 0.5 * (gradient[j] / Double(rows.count) + penalty)
            }
        }
        return weights.allSatisfy(\.isFinite) ? weights : nil
    }

    struct Result: Encodable {
        let threshold: Double
        let counts: ConfidenceTraining.Counts
        let precisionLower95: Double?
        let falseCleanUpper95: Double?
        let qualifies: Bool
    }
    struct Report: Encodable {
        let method = "five-participant-fold-out-of-fold-logistic-veto"
        let automaticApproved = false
        let independent = false
        let foldCases: [Int]
        let foldClean: [Int]
        let scoredReplacements: Int
        let unscoredReplacements: Int
        let results: [Result]
    }

    func finish() -> Report {
        var counts = Array(repeating: ConfidenceTraining.Counts(), count: Self.thresholds.count)
        var scored = 0
        for fold in 0..<5 {
            guard let weights = Self.fit(examples.filter { $0.fold != fold }) else { continue }
            for row in examples where row.fold == fold {
                scored += 1
                let p = Self.probability(row.features, weights: weights)
                for (i, threshold) in Self.thresholds.enumerated() where p >= threshold {
                    counts[i].record(correct: row.correct, clean: row.clean)
                }
            }
        }
        let clean = cleanByFold.reduce(0, +)
        let results = zip(Self.thresholds, counts).map { threshold, count in
            let lower = ConfidenceTraining.interval(successes: count.correct, total: count.automatic)?.lower
            let upper = ConfidenceTraining.interval(successes: count.falseClean, total: clean)?.upper
            return Result(threshold: threshold, counts: count, precisionLower95: lower,
                falseCleanUpper95: upper, qualifies: scored == examples.count &&
                    casesByFold.allSatisfy { $0 > 0 } && count.automatic >= 200 && clean >= 1000 &&
                    (lower ?? 0) >= 0.98 && (upper ?? 1) <= 0.002)
        }
        return Report(foldCases: casesByFold, foldClean: cleanByFold, scoredReplacements: scored,
                      unscoredReplacements: examples.count - scored, results: results)
    }

    static func selfTest() {
        let rows = (0..<20).map { i in
            Example(features: [1, i < 10 ? 0 : 1], correct: i >= 10, clean: false, fold: i % 5)
        }
        let weights = fit(rows)!
        precondition(probability([1, 1], weights: weights) > probability([1, 0], weights: weights))
        precondition(fit([]) == nil && fit(Array(rows.prefix(10))) == nil)
        precondition(LearnedConfidence().finish().results.allSatisfy { !$0.qualifies })
    }
}
