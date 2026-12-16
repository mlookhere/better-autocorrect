import Foundation
import AutocorrectCore
import BenchmarkSupport

struct Diagnostics: Codable {
    let split: BenchmarkCase.Split
    var knownTypos = 0
    var intendedInRetrievedCandidates = 0
    var topOneHits = 0
    var cleanSuggestions = 0
}

struct Evaluation: Codable {
    let pack: String
    let lexicalEntries: Int
    let frequencyEntries: Int
    let priorVocabulary: Int
    let loadAndIndexMilliseconds: Double
    let baseline: [BenchmarkReport]
    let ranked: [BenchmarkReport]
    let diagnostics: [Diagnostics]
    let protectedVocabularyCount: Int
    let protectedRanked: [BenchmarkReport]
    let protectedDiagnostics: [Diagnostics]
}

enum EvaluationError: Error { case arguments }

func milliseconds(_ duration: Duration) -> Double {
    let parts = duration.components
    return Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1e15
}

guard CommandLine.arguments.count == 7 else { throw EvaluationError.arguments }
let lexicalURL = URL(fileURLWithPath: CommandLine.arguments[1])
let frequencyURL = URL(fileURLWithPath: CommandLine.arguments[2])
let clock = ContinuousClock()
let started = clock.now
let pack = try ResearchLanguagePack(data: Data(contentsOf: lexicalURL))
let prior = try FrequencyPrior.load(data: Data(contentsOf: frequencyURL),
                                    vocabulary: Set(pack.entries.map(\.word)))
let index = try IndexedLexicon(entries: pack.entries.map {
    .init(word: $0.word, frequency: prior.count(for: $0.word))
})
let elapsed = milliseconds(started.duration(to: clock.now))
let protection = try ProtectedVocabulary.load(packs: CommandLine.arguments.dropFirst(3).map {
    try Data(contentsOf: URL(fileURLWithPath: $0))
})

// Retrieval and priors use occurrence counts on one source. AOSP ordinal
// scores are retained in the pack but not interpreted as counts.
func decision(_ word: String) -> CorrectionDecision {
    guard !index.contains(word) else { return .preserve }
    let lookup = index.lookup(word, limit: 16)
    return CandidateRanker.assess(original: word, originalIsKnown: lookup.originalIsKnown,
        originalLogPrior: prior.logPrior(for: word), candidates: lookup.candidates.map {
            .init(word: $0.entry.word, errorCost: $0.errorCost, logPrior: prior.logPrior(for: $0.entry.word))
        }).decision
}

let cases = try BenchmarkCorpus.load()
let splits: [BenchmarkCase.Split] = [.calibration, .holdout]
let baseline = EnglishBaseline.engine()
let reports = splits.map { BenchmarkReport.run(cases, split: $0, decide: decision) }
func protectedDecision(_ word: String) -> CorrectionDecision {
    protection.contains(word) ? .preserve : decision(word)
}

func diagnose(_ decide: (String) -> CorrectionDecision) -> [Diagnostics] {
    splits.map { split in
    var result = Diagnostics(split: split)
    for item in cases where item.split == split {
        let typo = item.typed != item.intended
        let lookup = index.lookup(item.typed, limit: 16)
        if typo && lookup.originalIsKnown { result.knownTypos += 1 }
        if typo && lookup.candidates.contains(where: { $0.entry.word == item.intended }) {
            result.intendedInRetrievedCandidates += 1
        }
        if case .suggest(let words) = decide(item.typed) {
            if typo && words.first == item.intended { result.topOneHits += 1 }
            if !typo { result.cleanSuggestions += 1 }
        }
    }
        return result
    }
}
let diagnostics = diagnose(decision)
let result = Evaluation(pack: lexicalURL.lastPathComponent, lexicalEntries: index.count,
                        frequencyEntries: prior.observedCount, priorVocabulary: prior.vocabularyCount,
                        loadAndIndexMilliseconds: elapsed,
                        baseline: splits.map { BenchmarkReport.run(cases, split: $0, decide: baseline.decision(for:)) },
                        ranked: reports, diagnostics: diagnostics,
                        protectedVocabularyCount: protection.count,
                        protectedRanked: splits.map { BenchmarkReport.run(cases, split: $0, decide: protectedDecision) },
                        protectedDiagnostics: diagnose(protectedDecision))
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
print(String(decoding: try encoder.encode(result), as: UTF8.self))
