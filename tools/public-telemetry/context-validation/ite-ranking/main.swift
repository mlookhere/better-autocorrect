import Foundation

struct Event: Decodable {
    let typed: String
    let intended: String
    let commercialCorrect: Bool
    let category: String
}
struct Metrics: Encodable, Equatable {
    var cases = 0, errors = 0, clean = 0
    var auto = 0, correct = 0, wrong = 0, falseClean = 0
    var assisted = 0, assistedTopTwo = 0, cleanSuggestions = 0, finalCorrect = 0
    mutating func record(_ event: Event, _ decision: CorrectionDecision) {
        let error = event.typed != event.intended
        cases += 1
        if error { errors += 1 } else { clean += 1 }
        var final = event.typed
        switch decision {
        case .replace(let word):
            final = word
            auto += 1
            if error && word == event.intended { correct += 1; assisted += 1; assistedTopTwo += 1 }
            else { wrong += 1; if !error { falseClean += 1 } }
        case .suggest(let words):
            if error && words.prefix(3).contains(event.intended) { assisted += 1 }
            if error && words.prefix(2).contains(event.intended) { assistedTopTwo += 1 }
            if !error { cleanSuggestions += 1 }
        case .preserve: break
        }
        if final == event.intended { finalCorrect += 1 }
    }
}
struct Commercial: Encodable {
    var cases = 0, errors = 0, clean = 0, finalCorrect = 0
    var correctedError = 0, changedCorrectToWrong = 0
    mutating func record(_ event: Event) {
        cases += 1
        let error = event.typed != event.intended
        if error { errors += 1 } else { clean += 1 }
        if event.commercialCorrect { finalCorrect += 1; if error { correctedError += 1 } }
        else if !error { changedCorrectToWrong += 1 }
    }
}
struct Report: Encodable {
    var baseline = Metrics()
    var ranker = Metrics()
    var recordedKeyboard = Commercial()
    var retrievalHits = 0, knownOrProtectedErrors = 0
    var rankerP95Microseconds: Double = 0
    var categories: [String:Metrics] = [:]
    var confidenceSweep: [ConfidenceTierReport] = []
}
if CommandLine.arguments == [CommandLine.arguments[0], "--self-test"] {
    ConfidenceSweep.selfTest()
    exit(0)
}
guard CommandLine.arguments.count == 9 else { fatalError("expected events, lexical, unigram, four protection packs, domain") }
func read(_ i: Int) throws -> Data { try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[i])) }
let lexicon = try ResearchLanguagePack(data:read(2))
let prior = try FrequencyPrior.load(data:read(3),vocabulary:Set(lexicon.entries.map(\.word)))
let index = try IndexedLexicon(entries:lexicon.entries.map { .init(word:$0.word,frequency:prior.count(for:$0.word)) })
let domain = try String(contentsOfFile:CommandLine.arguments[8],encoding:.utf8)
let protection = try ProtectedVocabulary.load(packs:(4...7).map { try read($0) },
    explicitWords:Set(domain.split(whereSeparator: \.isWhitespace).map(String.init)))
let baseline = EnglishBaseline.engine()
let raw = try read(1)
guard raw.count <= 20*1024*1024, let text = String(data:raw,encoding:.utf8) else { fatalError("invalid transient fixture") }
let decoder = JSONDecoder()
let clock = ContinuousClock()
var report = Report(), times:[Double] = []
var sweep = ConfidenceSweep()
for line in text.split(separator:"\n") {
    let event = try decoder.decode(Event.self,from:Data(line.utf8))
    precondition((3...32).contains(event.typed.utf8.count) && (1...32).contains(event.intended.utf8.count))
    precondition(event.typed.utf8.allSatisfy { (97...122).contains($0) } && event.intended.utf8.allSatisfy { (97...122).contains($0) })
    let error = event.typed != event.intended
    let start = clock.now
    let guarded = index.contains(event.typed) || protection.contains(event.typed)
    var decision: CorrectionDecision = .preserve
    var originalMargin: Double?, runnerMargin: Double?
    if guarded {
        if error { report.knownOrProtectedErrors += 1 }
    } else {
        let lookup = index.lookupAll(event.typed)
        if error && lookup.candidates.contains(where: { $0.entry.word == event.intended }) { report.retrievalHits += 1 }
        let assessment = CandidateRanker.assess(original:event.typed,originalIsKnown:lookup.originalIsKnown,
            originalLogPrior:prior.logPrior(for:event.typed),candidates:lookup.candidates.map {
                .init(word:$0.entry.word,errorCost:$0.errorCost,logPrior:prior.logPrior(for:$0.entry.word),
                      observedCount:prior.count(for:$0.entry.word))
            },completeCandidateSet:lookup.isComplete,mode:.automaticExperiment)
        decision = assessment.decision
        originalMargin = assessment.marginOverOriginal
        runnerMargin = assessment.marginOverRunnerUp
    }
    let d=start.duration(to:clock.now).components
    times.append(Double(d.seconds)*1e6+Double(d.attoseconds)/1e12)
    report.baseline.record(event,baseline.decision(for:event.typed))
    report.ranker.record(event,decision)
    report.recordedKeyboard.record(event)
    report.categories[event.category,default:Metrics()].record(event,decision)
    sweep.record(event, decision: decision, originalMargin: originalMargin, runnerMargin: runnerMargin)
}
precondition(!times.isEmpty && times.count<=100_000)
report.confidenceSweep = sweep.finish(reference: report.ranker, categories: report.categories)
times.sort()
report.rankerP95Microseconds=times[Int(ceil(Double(times.count)*0.95))-1]
let encoder=JSONEncoder()
encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
print(String(decoding:try encoder.encode(report),as:UTF8.self))
