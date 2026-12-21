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
    case contextualRepeated, domainProtected, hybridConsensus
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
    let explicitProtectionCount: Int
    let trieNodes: Int
}

enum EvaluationError: Error { case arguments, invalidFixture }

guard CommandLine.arguments.count == 10 else { throw EvaluationError.arguments }
let arguments = Array(CommandLine.arguments.dropFirst())
func read(_ path: String) throws -> Data {
    try Data(contentsOf: URL(fileURLWithPath: path))
}
let pack = try ResearchLanguagePack(data: read(arguments[0]))
let prior = try FrequencyPrior.load(data: read(arguments[1]), vocabulary: Set(pack.entries.map(\.word)))
let index = try IndexedLexicon(entries: pack.entries.map {
    .init(word: $0.word, frequency: prior.count(for: $0.word))
})
let trie = try TwoEditLexicon(entries: pack.entries.map {
    .init(word: $0.word, frequency: prior.count(for: $0.word))
})
let context = try BigramContext(data: read(arguments[2]))
let protection = try ProtectedVocabulary.load(packs: arguments[3...6].map { try read($0) })
let domain = Set(String(decoding: try read(arguments[8]), as: UTF8.self).split(whereSeparator: \.isWhitespace).map(String.init))
guard !domain.isEmpty, domain.allSatisfy({ (1...32).contains($0.utf8.count) && $0.utf8.allSatisfy { (97...122).contains($0) } }) else {
    throw EvaluationError.invalidFixture
}
let fixtures = try JSONDecoder().decode([Fixture].self, from: read(arguments[7]))
guard !fixtures.isEmpty, Set(fixtures.map(\.id)).count == fixtures.count,
      fixtures.allSatisfy({ !$0.typed.isEmpty && !$0.intended.isEmpty && !$0.prefix.isEmpty })
else { throw EvaluationError.invalidFixture }

func decide(_ fixture: Fixture, mode: Experiment) -> CorrectionDecision {
    let word = fixture.typed
    guard !protection.contains(word), !index.contains(word),
          mode == .contextualRepeated || !domain.contains(word) else { return .preserve }
    let previous = fixture.prefix.split(separator: " ").last.map(String.init)
    func adjustment(_ value: String) -> Double {
        context.adjustment(previous: previous, word: value, unigramLogPrior: prior.logPrior(for: value))
    }
    func input(_ value: String, cost: Int) -> CandidateRanker.Input {
        .init(word: value, errorCost: RepeatedLetterEvidence.adjustedCost(typed: word, candidate: value, baseCost: cost),
              logPrior: prior.logPrior(for: value), contextAdjustment: adjustment(value),
              observedCount: prior.count(for: value))
    }
    func assess(_ candidates: [CandidateRanker.Input], complete: Bool) -> CorrectionDecision {
        CandidateRanker.assess(original: word, originalIsKnown: false,
            originalLogPrior: prior.logPrior(for: word), candidates: candidates,
            originalContextAdjustment: adjustment(word), completeCandidateSet: complete,
            mode: .automaticExperiment).decision
    }
    let lookup = index.lookupAll(word)
    let single = assess(lookup.candidates.map { input($0.entry.word, cost: $0.errorCost) },
                        complete: lookup.isComplete)
    guard mode == .hybridConsensus else { return single }
    let expanded = trie.lookup(word)
    let complete = expanded.isComplete && expanded.matches.count <= 53 * word.utf8.count + 25
    let broader = complete ? assess(expanded.matches.map { input($0.entry.word, cost: $0.errorCost) }, complete: true) : .preserve
    return ReplacementConsensus.decide(single: single, expanded: broader, complete: complete)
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
                    acceptedPairs: context.observedPairCount, outcomes: outcomes,
                    explicitProtectionCount: domain.count, trieNodes: trie.nodeCount)
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
print(String(decoding: try encoder.encode(report), as: UTF8.self))
