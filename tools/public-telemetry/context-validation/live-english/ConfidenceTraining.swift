import Foundation

/// Train-only conservative veto grid. Never proposes or promotes a replacement.
struct ConfidenceRule: Encodable, Equatable {
    let minimumOriginalMargin: Double
    let minimumRunnerMargin: Double
    let maximumRawErrorCost: Int

    func permits(_ evidence: UnifiedCandidateFacade.AutomaticEvidence?) -> Bool {
        guard let evidence, evidence.originalMargin.isFinite, evidence.runnerMargin.isFinite,
              evidence.rawErrorCost > 0 else { return false }
        return evidence.originalMargin >= minimumOriginalMargin &&
            evidence.runnerMargin >= minimumRunnerMargin &&
            evidence.rawErrorCost <= maximumRawErrorCost
    }

    static let grid = [4.0, 6.0, 8.0, 10.0].flatMap { original in
        [1.5, 2.5, 4.0, 6.0].flatMap { runner in
            [55, 70, 100].map { cost in
                Self(minimumOriginalMargin: original, minimumRunnerMargin: runner, maximumRawErrorCost: cost)
            }
        }
    }
}

struct ConfidenceTraining {
    struct Counts: Encodable {
        var automatic = 0, correct = 0, wrong = 0, falseClean = 0
        mutating func record(correct: Bool, clean: Bool) {
            automatic += 1
            if correct { self.correct += 1 }
            else { wrong += 1; if clean { falseClean += 1 } }
        }
    }

    struct Result: Encodable {
        let rule: ConfidenceRule
        let counts: Counts
        let precisionLower95: Double?
        let falseCleanUpper95: Double?
        let qualifies: Bool
    }

    struct Report: Encodable {
        let evaluation = "participant-split-ite-train-reservoir-only"
        let independent = false
        let automaticApproved = false
        let cases: Int
        let errors: Int
        let clean: Int
        let unfiltered: Counts
        let rules: [Result]
        let selected: ConfidenceRule?

        enum CodingKeys: String, CodingKey {
            case evaluation, independent, automaticApproved, cases, errors, clean, unfiltered, rules, selected
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(evaluation, forKey: .evaluation)
            try container.encode(independent, forKey: .independent)
            try container.encode(automaticApproved, forKey: .automaticApproved)
            try container.encode(cases, forKey: .cases)
            try container.encode(errors, forKey: .errors)
            try container.encode(clean, forKey: .clean)
            try container.encode(unfiltered, forKey: .unfiltered)
            try container.encode(rules, forKey: .rules)
            try container.encode(selected, forKey: .selected)
        }
    }

    private var counts = Array(repeating: Counts(), count: ConfidenceRule.grid.count)
    private var unfiltered = Counts()
    private var cases = 0, errors = 0, clean = 0

    mutating func record(typed: String, intended: String, assessment: UnifiedCandidateFacade.Assessment) {
        cases += 1
        let cleanRow = typed == intended
        if cleanRow { clean += 1 } else { errors += 1 }
        guard assessment.spellingSearchComplete,
              case .replace(let target) = assessment.research, target != typed else { return }
        let correct = !cleanRow && target == intended
        unfiltered.record(correct: correct, clean: cleanRow)
        for (index, rule) in ConfidenceRule.grid.enumerated() where rule.permits(assessment.automaticEvidence) {
            counts[index].record(correct: correct, clean: cleanRow)
        }
    }

    // Wilson score interval, not a calibrated probability. Repeated participant
    // rows are correlated, so this is only a conservative screening heuristic.
    static func interval(successes: Int, total: Int) -> (lower: Double, upper: Double)? {
        guard total > 0, (0...total).contains(successes) else { return nil }
        let n = Double(total), p = Double(successes) / n, z = 1.959963984540054
        let denominator = 1 + z * z / n
        let center = (p + z * z / (2 * n)) / denominator
        let half = z * sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / denominator
        return (max(0, center - half), min(1, center + half))
    }

    func finish() -> Report {
        let results = zip(ConfidenceRule.grid, counts).map { rule, count in
            let lower = Self.interval(successes: count.correct, total: count.automatic)?.lower
            let upper = Self.interval(successes: count.falseClean, total: clean)?.upper
            return Result(rule: rule, counts: count, precisionLower95: lower, falseCleanUpper95: upper,
                qualifies: count.automatic >= 200 && clean >= 1000 &&
                    (lower ?? 0) >= 0.98 && (upper ?? 1) <= 0.002)
        }
        // Stable grid order breaks ties. No holdout input or intended error category.
        let selected = results.filter(\.qualifies).reduce(nil as Result?) { best, next in
            guard let best else { return next }
            return next.counts.correct > best.counts.correct ? next : best
        }?.rule
        return Report(cases: cases, errors: errors, clean: clean, unfiltered: unfiltered,
                      rules: results, selected: selected)
    }

    static func selfTest() {
        precondition(ConfidenceRule.grid.count == 48)
        let rule = ConfidenceRule(minimumOriginalMargin: 6, minimumRunnerMargin: 3, maximumRawErrorCost: 70)
        precondition(!rule.permits(nil))
        precondition(rule.permits(.init(originalMargin: 6, runnerMargin: 3, rawErrorCost: 70)))
        precondition(!rule.permits(.init(originalMargin: 5.9, runnerMargin: 3, rawErrorCost: 70)))
        precondition(!rule.permits(.init(originalMargin: 6, runnerMargin: 2.9, rawErrorCost: 70)))
        precondition(!rule.permits(.init(originalMargin: 6, runnerMargin: 3, rawErrorCost: 100)))
        precondition(!rule.permits(.init(originalMargin: .nan, runnerMargin: 3, rawErrorCost: 70)))
        precondition(Self.interval(successes: 0, total: 0) == nil)
        precondition(Self.interval(successes: 200, total: 200)!.lower > 0.98)
        precondition(Self.interval(successes: 0, total: 3000)!.upper < 0.002)
        let empty = ConfidenceTraining().finish()
        precondition(empty.selected == nil)
        let encoded = try! JSONEncoder().encode(empty)
        let json = try! JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        precondition(json["selected"] is NSNull)
        var train = ConfidenceTraining()
        let decision = UnifiedCandidateFacade.Assessment(baseline: .preserve, research: .replace("the"),
            candidateTexts: ["the"], spellingSearchComplete: true,
            automaticEvidence: .init(originalMargin: 10, runnerMargin: 6, rawErrorCost: 70))
        let preserve = UnifiedCandidateFacade.Assessment(baseline: .preserve, research: .preserve,
            candidateTexts: [], spellingSearchComplete: true, automaticEvidence: nil)
        for _ in 0..<250 { train.record(typed: "teh", intended: "the", assessment: decision) }
        for _ in 0..<3000 { train.record(typed: "dog", intended: "dog", assessment: preserve) }
        let report = train.finish()
        precondition(report.unfiltered.correct == 250 && report.clean == 3000 && report.selected != nil)
    }
}
