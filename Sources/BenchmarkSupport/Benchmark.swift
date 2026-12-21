import AutocorrectCore
import Foundation

public struct BenchmarkCase: Codable, Sendable {
    public enum Split: String, Codable, Sendable { case calibration, holdout }
    public let id: String
    public let split: Split
    public let category: String
    public let typed: String
    public let intended: String

    public init(id: String, split: Split, category: String, typed: String, intended: String) {
        self.id = id
        self.split = split
        self.category = category
        self.typed = typed
        self.intended = intended
    }
}

public enum CorpusError: Error { case empty, invalidCase, duplicateID, duplicateInput, missingSplit }

public enum BenchmarkCorpus {
    public static func load() throws -> [BenchmarkCase] {
        guard let url = Bundle.module.url(forResource: "baseline-v1", withExtension: "json")
        else { throw CorpusError.empty }
        let cases = try JSONDecoder().decode([BenchmarkCase].self, from: Data(contentsOf: url))
        try validate(cases)
        return cases
    }

    public static func validate(_ cases: [BenchmarkCase]) throws {
        guard !cases.isEmpty else { throw CorpusError.empty }
        var ids = Set<String>(), inputs = Set<String>()
        var splits = Set<BenchmarkCase.Split>()
        for item in cases {
            guard !item.id.isEmpty, !item.category.isEmpty,
                  !item.typed.isEmpty, !item.intended.isEmpty else { throw CorpusError.invalidCase }
            guard ids.insert(item.id).inserted else { throw CorpusError.duplicateID }
            guard inputs.insert(item.typed.lowercased()).inserted else { throw CorpusError.duplicateInput }
            splits.insert(item.split)
        }
        guard splits == [.calibration, .holdout] else { throw CorpusError.missingSplit }
    }
}

public struct BenchmarkMetrics: Codable, Equatable, Sendable {
    public private(set) var total = 0
    public private(set) var clean = 0
    public private(set) var typos = 0
    public private(set) var replacements = 0
    public private(set) var correctReplacements = 0
    public private(set) var falseCleanReplacements = 0
    public private(set) var topOneHits = 0
    public private(set) var topTwoHits = 0
    public private(set) var topThreeHits = 0
    public private(set) var cleanSuggestions = 0
    public private(set) var wrongTypoReplacements = 0

    public init() {}

    public mutating func record(_ item: BenchmarkCase, decision: CorrectionDecision) {
        total += 1
        let needsCorrection = item.typed != item.intended
        if needsCorrection { typos += 1 } else { clean += 1 }
        switch decision {
        case .preserve:
            break
        case .suggest(let values):
            if needsCorrection {
                if values.first == item.intended { topOneHits += 1 }
                if values.prefix(2).contains(item.intended) { topTwoHits += 1 }
                if values.prefix(3).contains(item.intended) { topThreeHits += 1 }
            } else if values.contains(where: { $0 != item.typed }) { cleanSuggestions += 1 }
        case .replace(let value):
            guard value != item.typed else { return }
            replacements += 1
            if value == item.intended {
                correctReplacements += 1
                if needsCorrection { topOneHits += 1; topTwoHits += 1; topThreeHits += 1 }
            } else if needsCorrection {
                wrongTypoReplacements += 1
            } else {
                falseCleanReplacements += 1
            }
        }
    }

    private func ratio(_ numerator: Int, _ denominator: Int) -> Double? {
        denominator == 0 ? nil : Double(numerator) / Double(denominator)
    }
    public var precision: Double? { ratio(correctReplacements, replacements) }
    public var recall: Double? { ratio(correctReplacements, typos) }
    public var topOneRecall: Double? { ratio(topOneHits, typos) }
    public var topTwoRecall: Double? { ratio(topTwoHits, typos) }
    public var topThreeRecall: Double? { ratio(topThreeHits, typos) }
    public var falseCorrectionsPer100Clean: Double? { ratio(falseCleanReplacements * 100, clean) }
}

public struct BenchmarkReport: Codable, Sendable {
    public let split: BenchmarkCase.Split
    public let counts: BenchmarkMetrics
    public let categories: [String: BenchmarkMetrics]
    public let precision: Double?
    public let recall: Double?
    public let topOneRecall: Double?
    public let topTwoRecall: Double?
    public let topThreeRecall: Double?
    public let falseCorrectionsPer100Clean: Double?
    public let latencyP50Microseconds: Double
    public let latencyP95Microseconds: Double

    public static func run(_ cases: [BenchmarkCase], split: BenchmarkCase.Split,
                           repetitions: Int = 20,
                           decide: (String) -> CorrectionDecision) -> Self {
        let selected = cases.filter { $0.split == split }
        var counts = BenchmarkMetrics()
        var categories: [String: BenchmarkMetrics] = [:]
        for item in selected {
            let decision = decide(item.typed)
            counts.record(item, decision: decision)
            categories[item.category, default: BenchmarkMetrics()].record(item, decision: decision)
        }
        let clock = ContinuousClock()
        var times: [Double] = []
        for _ in 0..<max(1, min(repetitions, 100)) {
            for item in selected {
                let start = clock.now
                _ = decide(item.typed)
                let elapsed = start.duration(to: clock.now).components
                times.append(Double(elapsed.seconds) * 1_000_000 + Double(elapsed.attoseconds) / 1_000_000_000_000)
            }
        }
        times.sort()
        func percentile(_ fraction: Double) -> Double {
            guard !times.isEmpty else { return 0 }
            return times[max(0, Int(ceil(fraction * Double(times.count))) - 1)]
        }
        return Self(split: split, counts: counts, categories: categories,
                    precision: counts.precision, recall: counts.recall,
                    topOneRecall: counts.topOneRecall, topTwoRecall: counts.topTwoRecall,
                    topThreeRecall: counts.topThreeRecall,
                    falseCorrectionsPer100Clean: counts.falseCorrectionsPer100Clean,
                    latencyP50Microseconds: percentile(0.5),
                    latencyP95Microseconds: percentile(0.95))
    }
}
