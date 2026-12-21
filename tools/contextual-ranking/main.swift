import Foundation
import AutocorrectCore
import BenchmarkSupport

struct Fixture: Decodable {
    let id: String
    let category: String
    let prefix: String
    let typed: String
    let intended: String
}

enum Experiment: String, CaseIterable, Codable {
    case unigram, contextual, contextualRepeated
}

struct Outcome: Codable {
    let mode: Experiment
    let counts: BenchmarkMetrics
    let categories: [String: BenchmarkMetrics]
    let precision: Double?
    let recall: Double?
    let assistedTopTwoRecall: Double?
    let falseCorrectionsPer100Clean: Double?
    let wrongReplacements: [String]
    let missedTypos: [String]
    let unwantedSuggestions: [String]
    let latencyP95Microseconds: Double
}

struct Report: Codable {
    let pack: String
    let fixtureCount: Int
    let acceptedPairs: Int
    let outcomes: [Outcome]
}

enum EvaluationError: Error { case arguments, invalidFixture }

guard CommandLine.arguments.count == 9 else { throw EvaluationError.arguments }
let arguments = Array(CommandLine.arguments.dropFirst())
func read(_ path: String) throws -> Data {
    try Data(contentsOf: URL(fileURLWithPath: path))
}
let pack = try ResearchLanguagePack(data: read(arguments[0]))
let prior = try FrequencyPrior.load(data: read(arguments[1]), vocabulary: Set(pack.entries.map(\.word)))
let index = try IndexedLexicon(entries: pack.entries.map {
    .init(word: $0.word, frequency: prior.count(for: $0.word))
})
let context = try BigramContext(data: read(arguments[2]))
let protection = try ProtectedVocabulary.load(packs: arguments[3...6].map { try read($0) })
let fixtures = try JSONDecoder().decode([Fixture].self, from: read(arguments[7]))
guard !fixtures.isEmpty, Set(fixtures.map(\.id)).count == fixtures.count,
      fixtures.allSatisfy({ !$0.typed.isEmpty && !$0.intended.isEmpty && !$0.prefix.isEmpty })
else { throw EvaluationError.invalidFixture }

func decide(_ fixture: Fixture, mode: Experiment) -> CorrectionDecision {
    let word = fixture.typed
    guard !protection.contains(word), !index.contains(word) else { return .preserve }
    let previous = fixture.prefix.split(separator: " ").last.map(String.init)
    let lookup = index.lookupAll(word)
    func adjustment(_ value: String) -> Double {
        mode == .unigram ? 0 : context.adjustment(previous: previous, word: value,
                                                   unigramLogPrior: prior.logPrior(for: value))
    }
    return CandidateRanker.assess(original: word, originalIsKnown: lookup.originalIsKnown,
        originalLogPrior: prior.logPrior(for: word), candidates: lookup.candidates.map {
            let cost = mode == .contextualRepeated ?
                RepeatedLetterEvidence.adjustedCost(typed: word, candidate: $0.entry.word, baseCost: $0.errorCost) :
                $0.errorCost
            return .init(word: $0.entry.word, errorCost: cost, logPrior: prior.logPrior(for: $0.entry.word),
                         contextAdjustment: adjustment($0.entry.word), observedCount: prior.count(for: $0.entry.word))
        }, originalContextAdjustment: adjustment(word), completeCandidateSet: lookup.isComplete,
        mode: .automaticExperiment).decision
}

let clock = ContinuousClock()
let outcomes = Experiment.allCases.map { mode in
    var metrics = BenchmarkMetrics()
    var categories: [String: BenchmarkMetrics] = [:]
    var wrong: [String] = [], missed: [String] = [], suggestions: [String] = []
    for fixture in fixtures {
        let item = BenchmarkCase(id: fixture.id, split: .holdout, category: fixture.category,
                                 typed: fixture.typed, intended: fixture.intended)
        let decision = decide(fixture, mode: mode)
        metrics.record(item, decision: decision)
        categories[fixture.category, default: BenchmarkMetrics()].record(item, decision: decision)
        switch decision {
        case .replace(let value):
            if value != fixture.intended { wrong.append("\(fixture.id): \(fixture.typed) -> \(value), expected \(fixture.intended)") }
        case .suggest(let values):
            if fixture.typed == fixture.intended { suggestions.append(fixture.id) }
            else if !values.prefix(2).contains(fixture.intended) { missed.append(fixture.id) }
        case .preserve:
            if fixture.typed != fixture.intended { missed.append(fixture.id) }
        }
    }
    var times: [Double] = []
    for _ in 0..<20 {
        for fixture in fixtures {
            let start = clock.now
            _ = decide(fixture, mode: mode)
            let elapsed = start.duration(to: clock.now).components
            times.append(Double(elapsed.seconds) * 1e6 + Double(elapsed.attoseconds) / 1e12)
        }
    }
    times.sort()
    return Outcome(mode: mode, counts: metrics, categories: categories, precision: metrics.precision,
                   recall: metrics.recall, assistedTopTwoRecall: metrics.topTwoRecall,
                   falseCorrectionsPer100Clean: metrics.falseCorrectionsPer100Clean,
                   wrongReplacements: wrong, missedTypos: missed, unwantedSuggestions: suggestions,
                   latencyP95Microseconds: times[Int(ceil(0.95 * Double(times.count))) - 1])
}
let report = Report(pack: URL(fileURLWithPath: arguments[0]).lastPathComponent, fixtureCount: fixtures.count,
                    acceptedPairs: context.observedPairCount, outcomes: outcomes)
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
print(String(decoding: try encoder.encode(report), as: UTF8.self))
