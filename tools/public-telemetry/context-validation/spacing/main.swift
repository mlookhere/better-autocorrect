import Foundation

struct Fixture: Decodable {
    let id: Int
    let category: String
    let typed: String
    let intended: String
    let protect: Bool
}
struct Snapshot: Decodable {
    let words: Set<String>
    let protected: Set<String>
    let pairs: [String:UInt64]
    let authored: [Fixture]
    let generated: [Fixture]
}
struct Metrics: Encodable {
    var cases=0, errors=0, clean=0, replacements=0, correct=0, wrong=0
    var falseClean=0, assisted=0, cleanSuggestions=0, guardedErrors=0
    var retrievalHits=0, maxExamined=0, maxCandidates=0
    mutating func record(_ fixture: Fixture, decision: CorrectionDecision, guarded: Bool,
                         result: WordSegmentation.Result) {
        let error=fixture.typed != fixture.intended
        cases += 1
        if error { errors += 1 } else { clean += 1 }
        if error && guarded { guardedErrors += 1 }
        if error && result.candidates.contains(where: { $0.text == fixture.intended }) { retrievalHits += 1 }
        maxExamined=max(maxExamined,result.examined)
        maxCandidates=max(maxCandidates,result.candidates.count)
        switch decision {
        case .replace(let word):
            replacements += 1
            if error && word == fixture.intended { correct += 1; assisted += 1 }
            else { wrong += 1; if !error { falseClean += 1 } }
        case .suggest(let words):
            if error && words.prefix(2).contains(fixture.intended) { assisted += 1 }
            if !error { cleanSuggestions += 1 }
        case .preserve: break
        }
    }
}
struct Evaluation: Encodable {
    let baseline: Metrics
    let evidenceGated: Metrics
    let categories: [String:Metrics]
    let p95Microseconds: Double
}
struct ComplementCounts: Encodable {
    var cases = 0, errors = 0, clean = 0, guarded = 0
    var primaryTopOne = 0, combinedTopOne = 0
    var primaryTopTwo = 0, combinedTopTwo = 0, gainedTopTwo = 0, lostTopTwo = 0
    var primaryCleanSuggestions = 0, combinedCleanSuggestions = 0, newCleanSuggestions = 0
    var primaryRetrieved = 0, secondaryRetrieved = 0, unionRetrieved = 0
    var secondaryOnlyRetrieved = 0, addedSlots = 0
    mutating func record(_ f: Fixture, primary: WordSegmentation.Result,
                         secondary: WordSegmentation.Result, guarded isGuarded: Bool) {
        let single = StructuralComplement.fill(primary: primary.decision, secondary: .preserve, guarded: isGuarded)
        let both = StructuralComplement.fill(primary: primary.decision, secondary: secondary.decision, guarded: isGuarded)
        let a = StructuralComplement.alternatives(single), b = StructuralComplement.alternatives(both)
        precondition(Array(b.prefix(a.count)) == a && b.count <= 2 && Set(b).count == b.count)
        if isGuarded {
            precondition(a.isEmpty && b.isEmpty && primary.candidates.isEmpty && secondary.candidates.isEmpty)
            guarded += 1
        }
        if case .replace = both { preconditionFailure("structural replacement") }
        cases += 1
        addedSlots += b.count - a.count
        if f.typed != f.intended {
            errors += 1
            let p = a.contains(f.intended), c = b.contains(f.intended)
            if a.first == f.intended { primaryTopOne += 1 }
            if b.first == f.intended { combinedTopOne += 1 }
            if p { primaryTopTwo += 1 }
            if c { combinedTopTwo += 1 }
            if c && !p { gainedTopTwo += 1 }
            if p && !c { lostTopTwo += 1 }
            let pr = primary.candidates.contains { $0.text == f.intended }
            let sr = secondary.candidates.contains { $0.text == f.intended }
            if pr { primaryRetrieved += 1 }
            if sr { secondaryRetrieved += 1 }
            if pr || sr { unionRetrieved += 1 }
            if sr && !pr { secondaryOnlyRetrieved += 1 }
        } else {
            clean += 1
            if !a.isEmpty { primaryCleanSuggestions += 1 }
            if !b.isEmpty { combinedCleanSuggestions += 1 }
            if a.isEmpty && !b.isEmpty { newCleanSuggestions += 1 }
        }
    }

    func validate() {
        precondition(cases == errors + clean && lostTopTwo == 0)
        precondition(combinedTopTwo == primaryTopTwo + gainedTopTwo)
        precondition(combinedTopOne >= primaryTopOne)
        precondition(combinedCleanSuggestions == primaryCleanSuggestions + newCleanSuggestions)
        precondition(unionRetrieved == primaryRetrieved + secondaryOnlyRetrieved)
    }
}
struct ComplementReport: Encodable {
    var total = ComplementCounts()
    var lengths: [String: ComplementCounts] = [:]
    mutating func record(_ f: Fixture, primary: WordSegmentation.Result,
                         secondary: WordSegmentation.Result, guarded: Bool) {
        let length = f.typed.utf8.count
        let bucket = length <= 5 ? "1-5" : length <= 10 ? "6-10" : "11-plus"
        total.record(f, primary: primary, secondary: secondary, guarded: guarded)
        lengths[bucket, default: ComplementCounts()].record(f, primary: primary, secondary: secondary, guarded: guarded)
    }

    func validate() {
        total.validate()
        for value in lengths.values { value.validate() }
        precondition(lengths.values.reduce(0) { $0 + $1.cases } == total.cases)
    }
}
struct IntegratedReport: Encodable {
    let symSpell: [String: Evaluation]
    let oanc: [String: Evaluation]
    let complementary: [String: [String: ComplementReport]]
    let releaseReady = false
}

if CommandLine.arguments == [CommandLine.arguments[0], "--self-test"] {
    StructuralComplement.selfTest()
    exit(0)
}
guard (2...3).contains(CommandLine.arguments.count) else { fatalError("expected snapshot and optional OANC binary") }
let input=try JSONDecoder().decode(Snapshot.self,from:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1])))
let context = CommandLine.arguments.count == 3
    ? try ConversationalContext(data: Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2]),options:.mappedIfSafe))
    : nil
func evaluate(_ fixtures:[Fixture], pairCount:(String,String)->UInt64) -> Evaluation {
    precondition(!fixtures.isEmpty && Set(fixtures.map(\.id)).count == fixtures.count)
    let clock=ContinuousClock()
    var baseline=Metrics(), evidence=Metrics(), categories:[String:Metrics]=[:], times:[Double]=[]
    for f in fixtures {
        let guarded=f.protect || input.protected.contains(f.typed) || input.words.contains(f.typed)
        let start=clock.now
        let result=WordSegmentation.assess(f.typed,protected:guarded,known:{input.words.contains($0)},
            pairCount:pairCount)
        let d=start.duration(to:clock.now).components
        times.append(Double(d.seconds)*1e6+Double(d.attoseconds)/1e12)
        // Reviewed rule comparator ignores pair count evidence but retains identical guards.
        let reviewed=WordSegmentation.reviewedSplits[f.typed]
        let base: CorrectionDecision
        if !guarded, let reviewed, reviewed.split(separator:" ").allSatisfy({input.words.contains(String($0))}) {
            base = .replace(reviewed)
        } else { base = .preserve }
        baseline.record(f,decision:base,guarded:guarded,result:result)
        evidence.record(f,decision:result.decision,guarded:guarded,result:result)
        categories[f.category,default:Metrics()].record(f,decision:result.decision,guarded:guarded,result:result)
    }
    times.sort()
    return Evaluation(baseline:baseline,evidenceGated:evidence,categories:categories,
                      p95Microseconds:times[Int(ceil(0.95*Double(times.count)))-1])
}
let encoder=JSONEncoder()
encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
let symSpell: (String,String)->UInt64 = { input.pairs[$0+" "+$1,default:0] }
func report(_ counts:(String,String)->UInt64) -> [String:Evaluation] {
    ["authored":evaluate(input.authored,pairCount:counts),"generated":evaluate(input.generated,pairCount:counts)]
}
if let context {
    // Source-specific counts are never added together. Keep the identical
    // decision policy for this controlled ablation; do not tune thresholds.
    let oanc: (String,String)->UInt64 = { UInt64(context.count(previous:$0,word:$1)) }
    func complement(_ fixtures: [Fixture]) -> [String: ComplementReport] {
        var first = ComplementReport(), second = ComplementReport()
        for f in fixtures {
            let guarded = f.protect || input.protected.contains(f.typed) || input.words.contains(f.typed)
            let a = WordSegmentation.assess(f.typed, protected: guarded, known: { input.words.contains($0) }, pairCount: symSpell)
            let b = WordSegmentation.assess(f.typed, protected: guarded, known: { input.words.contains($0) }, pairCount: oanc)
            first.record(f, primary: a, secondary: b, guarded: guarded)
            second.record(f, primary: b, secondary: a, guarded: guarded)
        }
        first.validate()
        second.validate()
        precondition(first.total.unionRetrieved == second.total.unionRetrieved)
        return ["symSpellFirst": first, "oancFirst": second]
    }
    let integrated = IntegratedReport(symSpell: report(symSpell), oanc: report(oanc),
        complementary: ["authored": complement(input.authored), "generated": complement(input.generated)])
    print(String(decoding: try encoder.encode(integrated), as: UTF8.self))
} else {
    print(String(decoding:try encoder.encode(report(symSpell)),as:UTF8.self))
}
