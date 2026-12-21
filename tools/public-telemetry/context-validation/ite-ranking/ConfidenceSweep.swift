import Foundation

/// Fixed, research-only sensitivity tiers. Margins are scores, not calibrated probabilities.
struct ConfidenceTier: Encodable {
    let name: String
    let extraOriginalMargin: Double
    let extraRunnerMargin: Double

    func apply(_ decision: CorrectionDecision, length: Int,
               originalMargin: Double?, runnerMargin: Double?) -> CorrectionDecision {
        guard case .replace(let word) = decision else { return decision }
        if extraOriginalMargin == 0 && extraRunnerMargin == 0 { return decision }
        guard length >= 3, let original = originalMargin, original.isFinite,
              runnerMargin?.isFinite != false else { return .suggest([word]) }
        let originalFloor = length == 3 ? 6.0 : 4.0
        let runnerFloor = length == 3 ? 2.5 : 1.5
        return original >= originalFloor + extraOriginalMargin &&
            (runnerMargin ?? original) >= runnerFloor + extraRunnerMargin
            ? decision : .suggest([word])
    }
}

struct ConfidenceTierReport: Encodable {
    let tier: ConfidenceTier
    var total = Metrics()
    var categories: [String: Metrics] = [:]
    var lengths: [String: Metrics] = [:]
    var downgraded = 0
    var automaticPrecision: Double?
    var automaticRecall: Double?
    var falsePer100Clean: Double?
    var assistedTopTwoRecall: Double?
    var observedPointTargetsMet = false
    let releaseReady = false
}

struct ConfidenceSweep {
    private static let tiers = [
        ConfidenceTier(name: "existing", extraOriginalMargin: 0, extraRunnerMargin: 0),
        ConfidenceTier(name: "plus1", extraOriginalMargin: 1, extraRunnerMargin: 0.5),
        ConfidenceTier(name: "plus2", extraOriginalMargin: 2, extraRunnerMargin: 1),
        ConfidenceTier(name: "plus4", extraOriginalMargin: 4, extraRunnerMargin: 2),
        ConfidenceTier(name: "plus6", extraOriginalMargin: 6, extraRunnerMargin: 3)
    ]
    private var reports = tiers.map { ConfidenceTierReport(tier: $0) }

    mutating func record(_ event: Event, decision: CorrectionDecision,
                         originalMargin: Double?, runnerMargin: Double?) {
        let length = event.typed.utf8.count
        let bucket = length == 3 ? "3" : length <= 5 ? "4-5" : "6-32"
        for index in reports.indices {
            let filtered = reports[index].tier.apply(decision, length: length,
                originalMargin: originalMargin, runnerMargin: runnerMargin)
            if filtered != decision {
                guard case .replace(let word) = decision, filtered == .suggest([word])
                else { preconditionFailure("sweep changed a non-automatic decision") }
                reports[index].downgraded += 1
            }
            reports[index].total.record(event, filtered)
            reports[index].categories[event.category, default: Metrics()].record(event, filtered)
            reports[index].lengths[bucket, default: Metrics()].record(event, filtered)
        }
    }

    mutating func finish(reference: Metrics, categories: [String: Metrics]) -> [ConfidenceTierReport] {
        precondition(reports[0].total == reference && reports[0].categories == categories)
        func ratio(_ a: Int, _ b: Int) -> Double? { b == 0 ? nil : Double(a) / Double(b) }
        func validate(_ current: Metrics, _ previous: Metrics) {
            precondition(current.cases == previous.cases && current.errors == previous.errors && current.clean == previous.clean)
            precondition(current.auto <= previous.auto && current.correct <= previous.correct &&
                         current.wrong <= previous.wrong && current.falseClean <= previous.falseClean)
            precondition(current.assisted == previous.assisted && current.assistedTopTwo == previous.assistedTopTwo)
            precondition(current.auto == current.correct + current.wrong)
        }
        for i in reports.indices {
            let m = reports[i].total
            precondition(reports[i].downgraded == reference.auto - m.auto)
            precondition(reports[i].categories.values.reduce(0) { $0 + $1.cases } == m.cases)
            precondition(reports[i].lengths.values.reduce(0) { $0 + $1.cases } == m.cases)
            if i > 0 {
                let previous = reports[i - 1]
                validate(m, previous.total)
                for (key, counts) in reports[i].categories { validate(counts, previous.categories[key]!) }
                for (key, counts) in reports[i].lengths { validate(counts, previous.lengths[key]!) }
            }
            reports[i].automaticPrecision = ratio(m.correct, m.auto)
            reports[i].automaticRecall = ratio(m.correct, m.errors)
            reports[i].falsePer100Clean = ratio(m.falseClean * 100, m.clean)
            reports[i].assistedTopTwoRecall = ratio(m.assistedTopTwo, m.errors)
            reports[i].observedPointTargetsMet =
                (reports[i].automaticPrecision ?? 0) >= 0.98 &&
                (reports[i].falsePer100Clean ?? .infinity) <= 0.2
        }
        return reports
    }

    static func selfTest() {
        let tier = tiers[1], auto = CorrectionDecision.replace("word")
        func apply(_ length: Int = 4, _ original: Double? = 5, _ runner: Double? = 2) -> CorrectionDecision {
            tier.apply(auto, length: length, originalMargin: original, runnerMargin: runner)
        }
        precondition(apply() == auto)
        precondition(apply(4, 4.99, 2) == .suggest(["word"]))
        precondition(apply(4, 5, 1.99) == .suggest(["word"]))
        precondition(apply(3, 6.99, 3) == .suggest(["word"]))
        precondition(apply(3, 7, 3) == auto)
        precondition(apply(4, nil, 2) == .suggest(["word"]))
        precondition(apply(4, .nan, 2) == .suggest(["word"]))
        precondition(apply(4, 5, .infinity) == .suggest(["word"]))
        precondition(apply(4, 5, nil) == auto)
        precondition(tier.apply(.preserve, length: 4, originalMargin: 99, runnerMargin: 99) == .preserve)
        precondition(tier.apply(.suggest(["word", "ward"]), length: 4, originalMargin: 0, runnerMargin: 0) == .suggest(["word", "ward"]))
        let event = Event(typed: "wrod", intended: "word", commercialCorrect: false, category: "transposition")
        let clean = Event(typed: "word", intended: "word", commercialCorrect: true, category: "identity")
        var reference = Metrics(), categories: [String: Metrics] = [:], sweep = Self()
        for (item, decision, original, runner) in [(event, auto, 5.0, 2.0), (clean, .replace("ward"), 4.0, 1.5)] {
            reference.record(item, decision)
            categories[item.category, default: Metrics()].record(item, decision)
            sweep.record(item, decision: decision, originalMargin: original, runnerMargin: runner)
        }
        let result = sweep.finish(reference: reference, categories: categories)
        precondition(result[0].total.auto == 2 && result[1].total.auto == 1 && result[2].total.auto == 0)
        precondition(result.allSatisfy { $0.total.assistedTopTwo == 1 && !$0.releaseReady })
        precondition(result[1].observedPointTargetsMet && !result[2].observedPointTargetsMet)
        print("Confidence margin sweep self-tests passed")
    }
}
