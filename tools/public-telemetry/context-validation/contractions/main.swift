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
struct ObservableInput: Hashable {
    let typed: String
    let previous: String?
    let known: Bool
    let protected: Bool
}
struct CollisionGroup {
    var labels = Set<String>()
    var eligible = 0
    var correct = 0
    var wrong = 0
}
struct CollisionReport: Encodable {
    var groups = 0, conflictingGroups = 0, conflictingCases = 0
    var eligible = 0, eligibleCorrect = 0, eligibleWrong = 0
    var zeroWrongOracleCorrectCeiling = 0, correctInMixedGroups = 0
}
struct AmbiguityAudit {
    private var groups: [ObservableInput: CollisionGroup] = [:]
    private var sizes: [ObservableInput: Int] = [:]
    mutating func record(_ key: ObservableInput, intended: String, decision: CorrectionDecision) {
        groups[key, default: CollisionGroup()].labels.insert(intended)
        sizes[key, default: 0] += 1
        if case .replace(let word) = decision {
            groups[key, default: CollisionGroup()].eligible += 1
            if word == intended && key.typed != intended { groups[key, default: CollisionGroup()].correct += 1 }
            else { groups[key, default: CollisionGroup()].wrong += 1 }
        }
    }
    func report() -> CollisionReport {
        var r = CollisionReport()
        r.groups = groups.count
        for (key, g) in groups {
            precondition(g.eligible == 0 || g.eligible == sizes[key]!)
            if g.labels.count > 1 {
                r.conflictingGroups += 1
                r.conflictingCases += sizes[key]!
            }
            r.eligible += g.eligible
            r.eligibleCorrect += g.correct
            r.eligibleWrong += g.wrong
            if g.wrong == 0 { r.zeroWrongOracleCorrectCeiling += g.correct }
            else { r.correctInMixedGroups += g.correct }
        }
        precondition(r.eligible == r.eligibleCorrect + r.eligibleWrong)
        precondition(r.eligibleCorrect == r.zeroWrongOracleCorrectCeiling + r.correctInMixedGroups)
        return r
    }
}
struct ObservedGate {
    let name: String
    let minimumTarget: UInt64
    let minimumRatio: Double
    func apply(_ baseline: CorrectionDecision, evidence: ContractionRules.ContextEvidence?) -> CorrectionDecision {
        guard case .replace(let target) = baseline else { return baseline }
        guard let evidence, evidence.originalCount > 0, evidence.targetCount >= minimumTarget,
              Double(evidence.targetCount) / (Double(evidence.originalCount) + 1) >= minimumRatio
        else { return .suggest([target]) }
        return baseline
    }
}
let gates = [
    ObservedGate(name: "bothObserved20_10", minimumTarget: 20, minimumRatio: 10),
    ObservedGate(name: "bothObserved100_20", minimumTarget: 100, minimumRatio: 20),
    ObservedGate(name: "bothObserved200_50", minimumTarget: 200, minimumRatio: 50)
]
func selfTest() {
    let gate = gates[0], base = CorrectionDecision.replace("don't")
    precondition(gate.apply(base, evidence: nil) == .suggest(["don't"]))
    precondition(gate.apply(base, evidence: .init(originalCount: 0, targetCount: 1000)) == .suggest(["don't"]))
    precondition(gate.apply(base, evidence: .init(originalCount: 1, targetCount: 19)) == .suggest(["don't"]))
    precondition(gate.apply(base, evidence: .init(originalCount: 1, targetCount: 20)) == base)
    precondition(gate.apply(base, evidence: .init(originalCount: 2, targetCount: 20)) == .suggest(["don't"]))
    precondition(gate.apply(.preserve, evidence: .init(originalCount: 1, targetCount: 1000)) == .preserve)
    precondition(gate.apply(.suggest(["don't"]), evidence: .init(originalCount: 1, targetCount: 1000)) == .suggest(["don't"]))
    let a = ObservableInput(typed: "dont", previous: "i", known: false, protected: false)
    let b = ObservableInput(typed: "dont", previous: "we", known: false, protected: false)
    var audit = AmbiguityAudit()
    audit.record(a, intended: "don't", decision: base)
    audit.record(a, intended: "dont", decision: base)
    audit.record(b, intended: "don't", decision: base)
    let r = audit.report()
    precondition(r.groups == 2 && r.conflictingGroups == 1 && r.conflictingCases == 2)
    precondition(r.eligible == 3 && r.eligibleCorrect == 2 && r.eligibleWrong == 1)
    precondition(r.zeroWrongOracleCorrectCeiling == 1 && r.correctInMixedGroups == 1)
    print("Contraction ambiguity and observed-context self-tests passed")
}
struct GateImpact: Encodable {
    let correctSuppressed: Int
    let wrongSuppressed: Int
    let falseCleanSuppressed: Int
    let assistedTopTwoLost: Int
}

struct Report: Encodable {
    let modelPairs: Int
    let requestedPairs: Int
    let symSpellObservedPairs: Int
    let oancObservedPairs: Int
    let oancObservedTargetPairs: Int
    let policies: [String:Metrics]
    let ambiguity: CollisionReport
    let evidenceCoverage: [String:Int]
    let observedGateImpacts: [String:GateImpact]
    let releaseReady = false
    let loadMilliseconds: Double
    let lookupP95Microseconds: Double
}
if CommandLine.arguments == [CommandLine.arguments[0], "--self-test"] { selfTest(); exit(0) }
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
var audit = AmbiguityAudit()
var coverage: [String:Int] = [:]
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
    audit.record(.init(typed: fixture.typed, previous: fixture.previous, known: known, protected: protected),
                 intended: fixture.intended, decision: baseline)
    if case .replace = baseline {
        let bucket: String
        if fixture.previous == nil { bucket = "noContext" }
        else if let e = newEvidence { bucket = e.originalCount > 0 ? "bothObserved" : "targetOnly" }
        else if let previous = fixture.previous, model.count(previous: previous, word: lower) > 0 { bucket = "originalOnly" }
        else { bucket = "neitherObserved" }
        coverage[bucket, default: 0] += 1
    }
    for gate in gates {
        let decision = gate.apply(baseline, evidence: newEvidence)
        if case .replace = decision { precondition(decision == scaled) }
        metrics[gate.name, default: Metrics()].record(fixture, decision)
    }
    for (name,decision) in [("reviewed",baseline),("symSpellOriginalGate",old),("oancOriginalGate",unchanged),("oancExperimentalGate",scaled)] {
        metrics[name,default:Metrics()].record(fixture,decision)
    }
}
precondition(requested.count == input.requestedContextPairs && !times.isEmpty)
times.sort()
let ambiguity = audit.report()
let reviewed = metrics["reviewed"]!
let experimental = metrics["oancExperimentalGate"]!
precondition(ambiguity.eligible == reviewed.auto && ambiguity.eligibleCorrect == reviewed.correct)
precondition(coverage.values.reduce(0,+) == reviewed.auto)
var impacts: [String:GateImpact] = [:]
var previous = experimental
for gate in gates {
    let m = metrics[gate.name]!
    precondition(m.cases == previous.cases && m.auto <= previous.auto && m.correct <= previous.correct)
    precondition(m.auto - m.correct <= previous.auto - previous.correct && m.falseClean <= previous.falseClean)
    precondition(m.assisted == experimental.assisted)
    impacts[gate.name] = .init(correctSuppressed: experimental.correct - m.correct,
        wrongSuppressed: (experimental.auto - experimental.correct) - (m.auto - m.correct),
        falseCleanSuppressed: experimental.falseClean - m.falseClean, assistedTopTwoLost: experimental.assisted - m.assisted)
    previous = m
}
let report = Report(modelPairs:model.pairCount,requestedPairs:requested.count,
    symSpellObservedPairs:input.contextCounts.count,oancObservedPairs:observed.count,
    oancObservedTargetPairs:observedTargets.count,policies:metrics,ambiguity:ambiguity,
    evidenceCoverage:coverage,observedGateImpacts:impacts,loadMilliseconds:load,
    lookupP95Microseconds:times[Int(ceil(Double(times.count)*0.95))-1])
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
print(String(decoding:try encoder.encode(report),as:UTF8.self))
