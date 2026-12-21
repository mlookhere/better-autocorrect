import Foundation

struct Fixture: Decodable {
    let id: Int
    let typed: String
    let intended: String
    let previous: String?
    let protect: Bool
}
struct Input: Decodable {
    let attested: Set<String>
    let known: Set<String>
    let protected: Set<String>
    let fixtures: [Fixture]
    let contextCounts: [String:UInt64]
    let requestedContextPairs: Int
}
struct Metrics: Encodable {
    var cases = 0, errors = 0, clean = 0, auto = 0, correct = 0
    var falseClean = 0, assisted = 0, cleanSuggestions = 0
    mutating func record(_ f: Fixture, _ decision: CorrectionDecision) {
        let error = f.typed != f.intended
        cases += 1
        if error { errors += 1 } else { clean += 1 }
        switch decision {
        case .replace(let word):
            auto += 1
            if error && word == f.intended { correct += 1; assisted += 1 }
            if !error { falseClean += 1 }
        case .suggest(let words):
            if error && words.prefix(2).contains(f.intended) { assisted += 1 }
            if !error { cleanSuggestions += 1 }
        case .preserve: break
        }
    }
}
struct Report: Encodable {
    let modelPairs: Int
    let requestedPairs: Int
    let symSpellObservedPairs: Int
    let oancObservedPairs: Int
    let oancObservedTargetPairs: Int
    let policies: [String:Metrics]
    let loadMilliseconds: Double
    let lookupP95Microseconds: Double
}
guard CommandLine.arguments.count == 3 else { fatalError("expected binary asset and frozen snapshot") }
let clock = ContinuousClock(), start = clock.now
let model = try ConversationalContext(data: Data(contentsOf: URL(fileURLWithPath:CommandLine.arguments[1]),options:.mappedIfSafe))
func micros(_ duration: Duration) -> Double {
    let c = duration.components
    return Double(c.seconds)*1e6 + Double(c.attoseconds)/1e12
}
let load = micros(start.duration(to:clock.now))/1000
let input = try JSONDecoder().decode(Input.self,from:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2])))
let rules = ContractionRules(attestedTargets:input.attested)
let byOriginal = Dictionary(uniqueKeysWithValues: ContractionRules.reviewedTargets.map { (String($0.filter { $0 != "'" }),$0) })
var requested = Set<String>(), observed = Set<String>(), observedTargets = Set<String>()
var times:[Double] = []
var metrics:[String:Metrics] = [:]
for fixture in input.fixtures {
    let lower = fixture.typed.lowercased()
    let known = input.known.contains(lower)
    let protected = fixture.protect || input.protected.contains(lower)
    let baseline = rules.decision(for:fixture.typed,originalIsKnown:known,originalIsProtected:protected)
    var oldEvidence:ContractionRules.ContextEvidence?
    var newEvidence:ContractionRules.ContextEvidence?
    if let previous = fixture.previous, let target = byOriginal[lower] {
        let originalKey = previous+" "+lower, targetKey = previous+" "+target
        requested.formUnion([originalKey,targetKey])
        let tick = clock.now
        let originalCount = model.count(previous:previous,word:lower)
        let targetCount = model.count(previous:previous,word:target)
        times.append(micros(tick.duration(to:clock.now)))
        if originalCount > 0 { observed.insert(originalKey) }
        if targetCount > 0 { observed.insert(targetKey); observedTargets.insert(targetKey) }
        if let count = input.contextCounts[targetKey] {
            oldEvidence = .init(originalCount:input.contextCounts[originalKey,default:0],targetCount:count)
        }
        if targetCount > 0 {
            newEvidence = .init(originalCount:UInt64(originalCount),targetCount:UInt64(targetCount))
        }
    }
    let old = rules.contextualDecision(for:fixture.typed,evidence:oldEvidence,
                                      originalIsKnown:known,originalIsProtected:protected)
    let unchanged = rules.contextualDecision(for:fixture.typed,evidence:newEvidence,
                                      originalIsKnown:known,originalIsProtected:protected)
    // Predeclared lower-scale hypothesis for this smaller corpus.
    // Never promotes a candidate that the reviewed rules did not authorize.
    var scaled = baseline
    if case .replace(let target) = baseline {
        if let e = newEvidence, e.targetCount >= 20,
           Double(e.targetCount)/(Double(e.originalCount)+1) >= 10 {
            scaled = baseline
        } else {
            scaled = .suggest([target])
        }
    }
    for (name,decision) in [("reviewed",baseline),("symSpellOriginalGate",old),("oancOriginalGate",unchanged),("oancExperimentalGate",scaled)] {
        metrics[name,default:Metrics()].record(fixture,decision)
    }
}
precondition(requested.count == input.requestedContextPairs && !times.isEmpty)
times.sort()
let report = Report(modelPairs:model.pairCount,requestedPairs:requested.count,
    symSpellObservedPairs:input.contextCounts.count,oancObservedPairs:observed.count,
    oancObservedTargetPairs:observedTargets.count,policies:metrics,loadMilliseconds:load,
    lookupP95Microseconds:times[Int(ceil(Double(times.count)*0.95))-1])
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
print(String(decoding:try encoder.encode(report),as:UTF8.self))
