import AutocorrectCore
import BenchmarkSupport
import Foundation

struct Fixture: Decodable {
    let category: String
    let typed: String
    let intended: String
    let prefix: String?
    let previous: String?
    let protect: Bool?
}
struct Attestation: Decodable { let attested: Set<String> }
struct Report: Encodable {
    let baseline: BenchmarkMetrics
    let research: BenchmarkMetrics
    let baselinePrecision: Double?
    let researchPrecision: Double?
    let baselineRecall: Double?
    let researchRecall: Double?
    let researchAssistedTopTwo: Double?
    let researchFalsePer100Clean: Double?
    let retrievedErrors: Int
    let candidateRecall: Double?
    let incompleteSearches: Int
    let p95Microseconds: Double
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
if CommandLine.arguments == [CommandLine.arguments[0], "--self-test"] {
    try RealWordProbe.selfTest()
    IncorrectSpaceProbe.selfTest()
} else if CommandLine.arguments == [CommandLine.arguments[0], "--targets"] {
    print(String(decoding: try encoder.encode(ContractionRules.reviewedTargets.sorted()), as: UTF8.self))
} else {
    guard CommandLine.arguments.count == 4 else { fatalError("expected pack directory, pack name, attestation snapshot") }
    let root = URL(fileURLWithPath: CommandLine.arguments[1])
    let name = CommandLine.arguments[2]
    func read(_ path: String) throws -> Data { try Data(contentsOf: URL(fileURLWithPath: path)) }
    func asset(_ filename: String) throws -> Data { try Data(contentsOf: root.appendingPathComponent(filename)) }
    let pack = try ResearchLanguagePack(data: asset(name + ".tsv"))
    let prior = try FrequencyPrior.load(data: asset("symspell-unigram.jsonl"), vocabulary: Set(pack.entries.map(\.word)))
    let context = try BigramContext(data: asset("symspell-bigram.jsonl"))
    let domain = Set(String(decoding: try read("tools/hybrid-ranking/domain-words.txt"), as: UTF8.self)
        .split(whereSeparator: \.isWhitespace).map(String.init))
    let dialects = ["en_US", "en_GB-ise", "en_CA", "en_AU"]
    let protection = try ProtectedVocabulary.load(packs: dialects.map { try asset("scowl-" + $0 + ".jsonl") },
                                                   explicitWords: domain)
    let attestation = try JSONDecoder().decode(Attestation.self, from: read(CommandLine.arguments[3]))
    guard attestation.attested == ContractionRules.reviewedTargets else { fatalError("attestation coverage changed") }
    let facade = try UnifiedCandidateFacade(pack: pack, prior: prior, context: context,
        protection: protection, contractions: .init(attestedTargets: attestation.attested))
    // Separate report; the existing unified decision metrics are unchanged.
    IncorrectSpaceProbe.selfTest()
    let incorrectSpace = IncorrectSpaceProbe(vocabulary: Set(pack.entries.map(\.word)),
        protected: { protection.contains($0) }, domain: domain,
        pairCount: { context.count(previous: $0, word: $1) })
    let mergeReport = incorrectSpace.evaluate(IncorrectSpaceProbe.fixtures)
    try encoder.encode(mergeReport).write(to: URL(fileURLWithPath: name + "-incorrect-space-report.json"))
    let baseline = EnglishBaseline.engine()
    let clock = ContinuousClock()
    func evaluate(_ items: [BenchmarkCase], previous: [String?], keep: [Bool]) -> Report {
        precondition(!items.isEmpty && items.count == previous.count && items.count == keep.count)
        var current = BenchmarkMetrics(), experimental = BenchmarkMetrics()
        var retrieved = 0, incomplete = 0
        var times: [Double] = []
        for (i, item) in items.enumerated() {
            let start = clock.now
            let result = facade.assess(item.typed, previous: previous[i], keep: keep[i])
            let duration = start.duration(to: clock.now).components
            times.append(Double(duration.seconds) * 1e6 + Double(duration.attoseconds) / 1e12)
            precondition(result.baseline == baseline.decision(for: item.typed), "baseline changed")
            if !result.spellingSearchComplete {
                incomplete += 1
                if case .replace = result.research { preconditionFailure("incomplete search promoted") }
            }
            if keep[i] { precondition(result.research == .preserve, "keep bypassed") }
            if case .replace(let word) = result.research {
                precondition(word.utf8.allSatisfy { (97...122).contains($0) }, "structural promotion")
            }
            if case .suggest(let words) = result.research {
                precondition(words.count <= 2 && Set(words).count == words.count)
            }
            current.record(item, decision: result.baseline)
            experimental.record(item, decision: result.research)
            if item.typed != item.intended && result.candidateTexts.contains(item.intended) { retrieved += 1 }
        }
        times.sort()
        return Report(baseline: current, research: experimental, baselinePrecision: current.precision,
            researchPrecision: experimental.precision, baselineRecall: current.recall, researchRecall: experimental.recall,
            researchAssistedTopTwo: experimental.topTwoRecall, researchFalsePer100Clean: experimental.falseCorrectionsPer100Clean,
            retrievedErrors: retrieved, candidateRecall: experimental.typos == 0 ? nil : Double(retrieved)/Double(experimental.typos),
            incompleteSearches: incomplete, p95Microseconds: times[Int(ceil(0.95 * Double(times.count))) - 1])
    }
    var reports: [String: Report] = [:]
    let inputs = [
        "spelling-regression": "tools/contextual-ranking/fixtures.json",
        "spelling-fresh": "tools/hybrid-ranking/fixtures.json",
        "contraction": "tools/contraction-evaluation/fixtures.json",
        "contraction-context": "tools/contraction-evaluation/context-fixtures.json",
        "spacing": "tools/segmentation-evaluation/fixtures.json"
    ]
    for (key, path) in inputs {
        let fixtures = try JSONDecoder().decode([Fixture].self, from: read(path))
        let items = fixtures.enumerated().map { i, f in
            BenchmarkCase(id: String(i), split: .holdout, category: f.category, typed: f.typed, intended: f.intended)
        }
        reports[key] = evaluate(items, previous: fixtures.map { $0.previous ?? $0.prefix?.split(separator: " ").last.map(String.init) },
                                keep: fixtures.map { $0.protect ?? false })
    }
    let bootstrap = try BenchmarkCorpus.load()
    for split in [BenchmarkCase.Split.calibration, .holdout] {
        let items = bootstrap.filter { $0.split == split }
        reports["bootstrap-" + split.rawValue] = evaluate(items, previous: items.map { _ in nil }, keep: items.map { _ in false })
    }
    let index = try IndexedLexicon(entries: pack.entries.map { .init(word: $0.word, frequency: prior.count(for: $0.word)) })
    let probe = RealWordProbe(index: index, pairCount: { context.count(previous: $0, word: $1) })
    var realWordReports: [String: RealWordCounts] = [:]
    for (key, path) in [("existing", "tools/contextual-ranking/fixtures.json"),
                        ("paired-authored", "tools/unified-shadow/real-word-fixtures.json")] {
        let fixtures = try JSONDecoder().decode([Fixture].self, from: read(path))
        precondition(!fixtures.isEmpty)
        var counts = RealWordCounts()
        for fixture in fixtures { counts.record(fixture, probe: probe, domain: domain, protection: protection) }
        counts.validate()
        realWordReports[key] = counts
    }
    // Preserve the original report schema and emit separate aggregate evidence.
    let output = try encoder.encode(realWordReports)
    try output.write(to: URL(fileURLWithPath: name + "-real-word-report.json"))
    print(String(decoding: try encoder.encode(reports), as: UTF8.self))
}
