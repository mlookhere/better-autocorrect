import Foundation

// Reused ITE holdout comparison only. Never authorizes a live correction.
struct Event: Decodable {
    let typed: String
    let intended: String
    let category: String
    var split: String? = nil
    var fold: Int? = nil
    var commercialCorrect: Bool? = nil
}

struct Metrics: Encodable {
    var cases = 0, errors = 0, clean = 0
    var automatic = 0, correctAutomatic = 0, wrongAutomatic = 0, falseClean = 0
    var assistedTopTwo = 0, cleanSuggestions = 0

    mutating func record(_ event: Event, _ decision: CorrectionDecision) {
        cases += 1
        let error = event.typed != event.intended
        if error { errors += 1 } else { clean += 1 }
        switch decision {
        case .preserve: break
        case .replace(let word):
            guard word != event.typed else { return }
            automatic += 1
            if error && word == event.intended {
                correctAutomatic += 1
                assistedTopTwo += 1
            } else {
                wrongAutomatic += 1
                if !error { falseClean += 1 }
            }
        case .suggest(let words):
            if error && words.prefix(2).contains(event.intended) { assistedTopTwo += 1 }
            if !error && words.contains(where: { $0 != event.typed }) { cleanSuggestions += 1 }
        }
    }

    var precision: Double? { automatic == 0 ? nil : Double(correctAutomatic) / Double(automatic) }
    var recall: Double? { errors == 0 ? nil : Double(correctAutomatic) / Double(errors) }
    var falseCleanPer100: Double? { clean == 0 ? nil : 100 * Double(falseClean) / Double(clean) }
}

struct Summary: Encodable {
    let metrics: Metrics
    let automaticPrecision: Double?
    let automaticRecall: Double?
    let falseCleanPer100: Double?

    init(_ metrics: Metrics) {
        self.metrics = metrics
        automaticPrecision = metrics.precision
        automaticRecall = metrics.recall
        falseCleanPer100 = metrics.falseCleanPer100
    }
}

struct Report: Encodable {
    let evaluation = "reused-ite-holdout-word-only"
    let samplingFrame = "commercial-autocorrection-events-only"
    let representativeCleanOpportunityDenominator = false
    let independent = false
    let automaticApproved = false
    let precedingContextAvailable = false
    let contractionTargetsAttested = false
    let baseline: Summary
    let expanded: Summary
    let draftLiveWordOnly: LivePolicyAudit
    // Automatic decisions only, before host restrictions and session vetoes.
    let trialAutomaticWordOnly: Summary
    let selectedCommercialComparison: SelectedCommercialComparison
    let categories: [String: Summary]
    let candidateVocabulary: Int
    let preservationVocabulary: Int
    let targetInVocabulary: Int
    let targetRetrieved: Int
    let protectedErrors: Int
    let incompleteSearches: Int
    let pairedCorrectGains: Int
    let pairedCorrectLosses: Int
    let p95Microseconds: Double
}

func valid(_ token: String) -> Bool {
    (1...32).contains(token.utf8.count) && token.utf8.allSatisfy { (97...122).contains($0) }
}

func isCorrectReplacement(_ decision: CorrectionDecision, event: Event) -> Bool {
    event.typed != event.intended && decision == .replace(event.intended)
}

func selfTest() {
    var m = Metrics()
    m.record(Event(typed: "teh", intended: "the", category: "error"), .replace("the"))
    m.record(Event(typed: "cat", intended: "cat", category: "clean"), .replace("cut"))
    m.record(Event(typed: "adn", intended: "and", category: "error"), .suggest(["and"]))
    m.record(Event(typed: "dog", intended: "dog", category: "clean"), .preserve)
    precondition(m.cases == 4 && m.automatic == 2 && m.correctAutomatic == 1)
    precondition(m.wrongAutomatic == 1 && m.falseClean == 1 && m.assistedTopTwo == 2)
    precondition(m.precision == 0.5 && m.recall == 0.5 && m.falseCleanPer100 == 50)
    precondition(Metrics().precision == nil && Metrics().recall == nil && Metrics().falseCleanPer100 == nil)
}

if CommandLine.arguments.dropFirst() == ["--self-test"] {
    selfTest()
    ConfidenceTraining.selfTest()
    LearnedConfidence.selfTest()
    PairConfidence.selfTest()
    try LivePolicyAudit.selfTest()
    SelectedCommercialComparison.selfTest()
    SuggestionTraining.selfTest()
    try LearnedTypoMapping.selfTest()
    try WordOpportunityAudit.selfTest()
    exit(0)
}
let trainingOnly = CommandLine.arguments.count == 4 && CommandLine.arguments[3] == "--train"
let prospective = CommandLine.arguments.count == 4 && CommandLine.arguments[3] == "--word-opportunities"
guard CommandLine.arguments.count == 3 || trainingOnly || prospective else { fatalError("expected local events and asset directory, optionally --train or --word-opportunities") }
let root = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
func asset(_ name: String) throws -> Data { try Data(contentsOf: root.appendingPathComponent(name)) }

let evidence = try EnglishFrequencyEvidence(unigrams: asset("fiction/unigrams.tsv"),
                                             bigrams: asset("fiction/bigrams.tsv"))
let vocabulary = try EnglishVocabulary(candidates: asset("validity/candidates.txt"),
                                      protection: asset("validity/protected-dialects.txt"))
let engine = try evidence.candidateFacade(vocabulary: vocabulary,
                                         contractions: .init(attestedTargets: []))
let input = URL(fileURLWithPath: CommandLine.arguments[1])
let maximumBytes = 20 * 1024 * 1024
if prospective {
    // Do not print decoder diagnostics or raw participant data on failure.
    do {
        let attributes = try input.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard attributes.isRegularFile == true, let size = attributes.fileSize,
              (1...maximumBytes).contains(size) else { throw WordOpportunityAudit.ValidationError.invalidStudy }
        let handle = try FileHandle(forReadingFrom: input)
        defer { try? handle.close() }
        let raw = try handle.read(upToCount: maximumBytes + 1) ?? Data()
        guard raw.count == size, raw.count <= maximumBytes else { throw WordOpportunityAudit.ValidationError.invalidStudy }
        let study = try JSONDecoder().decode(WordOpportunityAudit.Study.self, from: raw)
        let report = try WordOpportunityAudit.run(study, engine: engine, vocabulary: vocabulary)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(String(decoding: try encoder.encode(report), as: UTF8.self))
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("Invalid local word-opportunity study. No report emitted.\n".utf8))
        exit(1)
    }
}
let raw = try Data(contentsOf: input)
guard raw.count <= maximumBytes, let text = String(data: raw, encoding: .utf8)
else { fatalError("invalid transient benchmark") }
let rows = text.split(separator: "\n")
guard (1...(trainingOnly ? 32_768 : 100_000)).contains(rows.count) else { fatalError("invalid event count") }
let decoder = JSONDecoder()
let clock = ContinuousClock()
var training = ConfidenceTraining()
var learned = LearnedConfidence()
var pairConfidence = PairConfidence()
var suggestionTraining = SuggestionTraining()
var typoMapping = LearnedTypoMapping()
var baseline = Metrics(), expanded = Metrics(), trial = Metrics(), categories: [String: Metrics] = [:]
let liveBaseline = EnglishBaseline.engine()
var liveAudit = LivePolicyAudit()
var commercialComparison = SelectedCommercialComparison()
var targetInVocabulary = 0, targetRetrieved = 0, protectedErrors = 0, incomplete = 0
var gains = 0, losses = 0
var times: [Double] = []
times.reserveCapacity(rows.count)
for row in rows {
    let event = try decoder.decode(Event.self, from: Data(row.utf8))
    guard (trainingOnly ? event.split == "train" && (0..<5).contains(event.fold ?? -1) : event.split == nil && event.fold == nil),
          event.commercialCorrect != nil, valid(event.typed), event.typed.utf8.count >= 3, valid(event.intended),
          (1...40).contains(event.category.utf8.count),
          event.category.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 95 || $0 == 45 })
    else { fatalError("unsupported benchmark row") }
    let start = clock.now
    let result = engine.assess(event.typed)
    if trainingOnly {
        training.record(typed: event.typed, intended: event.intended, assessment: result)
        learned.record(typed: event.typed, intended: event.intended, fold: event.fold!, assessment: result)
        pairConfidence.record(typed: event.typed, intended: event.intended, fold: event.fold!, assessment: result)
        suggestionTraining.record(event, baseline: liveBaseline, assessment: result, vocabulary: vocabulary)
        typoMapping.record(event, assessment: result, vocabulary: vocabulary, baseline: liveBaseline)
        continue
    }
    let elapsed = start.duration(to: clock.now).components
    times.append(Double(elapsed.seconds) * 1e6 + Double(elapsed.attoseconds) / 1e12)
    baseline.record(event, result.baseline)
    expanded.record(event, result.research)
    // Match the trial controller's baseline precedence and additional vetoes.
    // Do not count suggestions or infer host mutations.
    let automatic: CorrectionDecision
    if case .replace = result.baseline {
        automatic = result.baseline
    } else if !liveBaseline.recognizes(event.typed), !liveBaseline.protects(event.typed),
              let target = EnglishCorrectionPreview.experimentalReplacement(for: event.typed,
                  enabled: true, vocabulary: vocabulary, assessment: result) {
        automatic = .replace(target)
    } else {
        automatic = .preserve
    }
    trial.record(event, automatic)
    let live = liveAudit.record(event, baseline: liveBaseline, assessment: result, vocabulary: vocabulary)
    commercialComparison.record(event, draft: live)
    categories[event.category, default: Metrics()].record(event, result.research)
    if !result.spellingSearchComplete { incomplete += 1 }
    if event.typed != event.intended {
        if vocabulary.candidates.contains(event.intended) { targetInVocabulary += 1 }
        if result.candidateTexts.contains(event.intended) { targetRetrieved += 1 }
        if vocabulary.protected.contains(event.typed) { protectedErrors += 1 }
        let old = isCorrectReplacement(result.baseline, event: event)
        let new = isCorrectReplacement(result.research, event: event)
        if new && !old { gains += 1 }
        if old && !new { losses += 1 }
    }
}
if trainingOnly {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    struct TrainingReport: Encodable {
        let samplingFrame = "commercial-autocorrection-events-only"
        let representativeCleanOpportunityDenominator = false
        let grid: ConfidenceTraining.Report
        let learned: LearnedConfidence.Report
        let pairEvidence: PairConfidence.Report
        let suggestionAblation: SuggestionTraining.Report
        let learnedTypoMapping: LearnedTypoMapping.Report
    }
    print(String(decoding: try encoder.encode(TrainingReport(grid: training.finish(), learned: learned.finish(), pairEvidence: pairConfidence.finish(), suggestionAblation: suggestionTraining.finish(), learnedTypoMapping: typoMapping.finish(vocabulary: vocabulary))), as: UTF8.self))
    exit(0)
}
times.sort()
let report = Report(baseline: Summary(baseline), expanded: Summary(expanded),
    draftLiveWordOnly: liveAudit, trialAutomaticWordOnly: Summary(trial),
    selectedCommercialComparison: commercialComparison,
    categories: categories.mapValues(Summary.init), candidateVocabulary: vocabulary.candidates.count,
    preservationVocabulary: vocabulary.protected.count, targetInVocabulary: targetInVocabulary,
    targetRetrieved: targetRetrieved, protectedErrors: protectedErrors, incompleteSearches: incomplete,
    pairedCorrectGains: gains, pairedCorrectLosses: losses,
    p95Microseconds: times[Int(ceil(Double(times.count) * 0.95)) - 1])
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
print(String(decoding: try encoder.encode(report), as: UTF8.self))
