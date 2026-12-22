import AutocorrectCore
import Foundation

/// Isolated diagnostic; never used by the keyboard or unified facade.
struct RealWordProbe {
    struct Evidence {
        let originalCount: UInt64
        let alternatives: [(word: String, count: UInt64, cost: Int)]
        let retrieved: Set<String>
    }
    let index: IndexedLexicon
    let pairCount: (String, String) -> UInt64
    func evidence(typed: String, previous: String?, hardGuard: Bool) -> Evidence? {
        guard !hardGuard, (3...32).contains(typed.utf8.count),
              typed.utf8.allSatisfy({ (97...122).contains($0) }), index.contains(typed),
              let previous, (1...32).contains(previous.utf8.count),
              previous.utf8.allSatisfy({ (97...122).contains($0) }) else { return nil }
        let lookup = index.lookupAll(typed)
        guard lookup.isComplete else { return nil }
        let alternatives = lookup.candidates.map {
            (word: $0.entry.word, count: pairCount(previous, $0.entry.word), cost: $0.errorCost)
        }.filter { $0.count > 0 }.sorted {
            if $0.count != $1.count { return $0.count > $1.count }
            if $0.cost != $1.cost { return $0.cost < $1.cost }
            return $0.word < $1.word
        }
        return Evidence(originalCount: pairCount(previous, typed), alternatives: alternatives,
                        retrieved: Set(lookup.candidates.map { $0.entry.word }))
    }
    static func decide(_ evidence: Evidence?, dictionaryGuard: Bool, ratio: Double) -> CorrectionDecision {
        guard !dictionaryGuard, let evidence, evidence.originalCount > 0 else { return .preserve }
        let words = evidence.alternatives.filter {
            $0.count >= 100_000 && Double($0.count) / Double(evidence.originalCount) >= ratio
        }.prefix(2).map(\.word)
        return words.isEmpty ? .preserve : .suggest(words)
    }
    static func selfTest() throws {
        let index = try IndexedLexicon(entries: ["night","light","right","sight","might"].map {
            .init(word: $0, frequency: 1)
        })
        let counts: [String: UInt64] = ["the night": 10_000, "the light": 1_000_000,
                                        "the right": 100_000, "the sight": 99_999]
        let p = Self(index: index, pairCount: { counts[$0 + " " + $1, default: 0] })
        let e = p.evidence(typed: "night", previous: "the", hardGuard: false)
        precondition(decide(e, dictionaryGuard: false, ratio: 10) == .suggest(["light","right"]))
        precondition(decide(e, dictionaryGuard: false, ratio: 100) == .suggest(["light"]))
        precondition(decide(e, dictionaryGuard: true, ratio: 10) == .preserve)
        precondition(p.evidence(typed: "night", previous: nil, hardGuard: false) == nil)
        precondition(p.evidence(typed: "Night", previous: "the", hardGuard: false) == nil)
        precondition(p.evidence(typed: "night", previous: "the", hardGuard: true) == nil)
        precondition(p.evidence(typed: "nigt", previous: "the", hardGuard: false) == nil)
        let missing = Self(index: index, pairCount: { _, word in word == "light" ? 1_000_000 : 0 })
        precondition(decide(missing.evidence(typed: "night", previous: "the", hardGuard: false),
                            dictionaryGuard: false, ratio: 10) == .preserve)
        print("Real-word context self-tests passed (8 cases)")
    }
}

struct RealWordCounts: Encodable {
    var cases = 0, errors = 0, clean = 0
    var knownOriginal = 0, knownErrors = 0, hardGuarded = 0, dictionaryGuarded = 0
    var eligible = 0, eligibleErrors = 0, retrievedErrors = 0
    var missingOriginalPair = 0, missingAlternativePairs = 0
    var strict10 = Outcome(), relaxed10 = Outcome(), relaxed100 = Outcome()
    let releaseReady = false
    struct Outcome: Encodable {
        var suggestions = 0, topOne = 0, topTwo = 0, cleanSuggestions = 0
        mutating func record(_ fixture: Fixture, _ decision: CorrectionDecision) {
            switch decision {
            case .preserve: break
            case .replace: preconditionFailure("real-word automatic replacement")
            case .suggest(let words):
                precondition((1...2).contains(words.count) && Set(words).count == words.count &&
                             !words.contains(fixture.typed))
                suggestions += 1
                if fixture.typed == fixture.intended { cleanSuggestions += 1 }
                else {
                    if words.first == fixture.intended { topOne += 1 }
                    if words.contains(fixture.intended) { topTwo += 1 }
                }
            }
        }
    }
    mutating func record(_ f: Fixture, probe: RealWordProbe, domain: Set<String>, protection: ProtectedVocabulary) {
        cases += 1
        let error = f.typed != f.intended
        if error { errors += 1 } else { clean += 1 }
        if probe.index.contains(f.typed) {
            knownOriginal += 1
            if error { knownErrors += 1 }
        }
        let hardGuard = f.protect == true || domain.contains(f.typed.lowercased())
        let dictionaryGuard = protection.contains(f.typed)
        if hardGuard { hardGuarded += 1 }
        if dictionaryGuard { dictionaryGuarded += 1 }
        let previous = f.previous ?? f.prefix?.split(separator: " ").last.map(String.init)
        let evidence = probe.evidence(typed: f.typed, previous: previous, hardGuard: hardGuard)
        if let evidence {
            eligible += 1
            if error {
                eligibleErrors += 1
                if evidence.retrieved.contains(f.intended) { retrievedErrors += 1 }
            }
            if evidence.originalCount == 0 { missingOriginalPair += 1 }
            if evidence.alternatives.isEmpty { missingAlternativePairs += 1 }
        }
        let a = RealWordProbe.decide(evidence, dictionaryGuard: dictionaryGuard, ratio: 10)
        let b = RealWordProbe.decide(evidence, dictionaryGuard: false, ratio: 10)
        let c = RealWordProbe.decide(evidence, dictionaryGuard: false, ratio: 100)
        if hardGuard { precondition(a == .preserve && b == .preserve && c == .preserve) }
        if dictionaryGuard { precondition(a == .preserve) }
        if case .suggest(let strict) = c {
            guard case .suggest(let relaxed) = b else { preconditionFailure("non-nested gate") }
            precondition(Array(relaxed.prefix(strict.count)) == strict)
        }
        strict10.record(f,a); relaxed10.record(f,b); relaxed100.record(f,c)
    }
    func validate() {
        precondition(cases == errors + clean && retrievedErrors <= eligibleErrors &&
                     eligibleErrors <= knownErrors && eligible <= knownOriginal)
        precondition(strict10.suggestions <= relaxed10.suggestions && relaxed100.suggestions <= relaxed10.suggestions)
        precondition(strict10.topTwo <= relaxed10.topTwo && relaxed100.topTwo <= relaxed10.topTwo)
        precondition(strict10.cleanSuggestions <= relaxed10.cleanSuggestions && relaxed100.cleanSuggestions <= relaxed10.cleanSuggestions)
    }
}
