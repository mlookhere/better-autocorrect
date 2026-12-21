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
    print(String(decoding:try encoder.encode(["symSpell":report(symSpell),"oanc":report(oanc)]),as:UTF8.self))
} else {
    print(String(decoding:try encoder.encode(report(symSpell)),as:UTF8.self))
}
