import AutocorrectCore

/// Offline only: one exact ASCII-space removal, never a host mutation.
struct IncorrectSpaceProbe {
    struct Observation: Hashable {
        let typed: String
        let previous: String?
        let keep: Bool
    }
    struct Case {
        let observation: Observation
        let intended: String
        init(_ typed: String, _ intended: String, previous: String? = nil, keep: Bool = false) {
            observation = .init(typed: typed, previous: previous, keep: keep)
            self.intended = intended
        }
    }
    struct Evidence {
        let joined: String
        let leftKnown: Bool
        let rightKnown: Bool
        let originalPair: UInt64
        let previousLeft: UInt64
        let previousJoined: UInt64
        let hasPrevious: Bool
        var strictSuggestion: String? { leftKnown || rightKnown ? nil : joined }
    }
    let vocabulary: Set<String>
    let protected: (String) -> Bool
    let domain: Set<String>
    let pairCount: (String, String) -> UInt64

    private static func valid(_ word: Substring) -> Bool {
        (1...32).contains(word.utf8.count) && word.utf8.allSatisfy { (97...122).contains($0) }
    }
    private static func fragments(_ typed: String) -> (String, String)? {
        guard (4...33).contains(typed.utf8.count) else { return nil }
        let parts = typed.split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy(valid) else { return nil }
        return (String(parts[0]), String(parts[1]))
    }
    func hardGuard(_ observation: Observation) -> Bool {
        if observation.keep { return true }
        guard let (left, right) = Self.fragments(observation.typed) else { return false }
        return [left, right, left + right].contains { domain.contains($0) }
    }
    func evidence(_ observation: Observation) -> Evidence? {
        guard !hardGuard(observation), let (left, right) = Self.fragments(observation.typed),
              vocabulary.contains(left + right) else { return nil }
        let previous = observation.previous.flatMap { Self.valid($0[...]) ? $0 : nil }
        return .init(joined: left + right,
                     leftKnown: vocabulary.contains(left) || protected(left),
                     rightKnown: vocabulary.contains(right) || protected(right),
                     originalPair: pairCount(left, right),
                     previousLeft: previous.map { pairCount($0, left) } ?? 0,
                     previousJoined: previous.map { pairCount($0, left + right) } ?? 0,
                     hasPrevious: previous != nil)
    }

    struct Report: Encodable {
        var cases = 0, errors = 0, clean = 0, hardGuarded = 0
        var eligible = 0, eligibleErrors = 0, retrievedErrors = 0
        var bothKnown = 0, eitherKnown = 0, missingPrevious = 0
        var originalPairObserved = 0, previousLeftObserved = 0, previousJoinedObserved = 0
        var bothPreviousPairsObserved = 0, conflictingGroups = 0, conflictingCases = 0
        var eligibleZeroWrongCeiling = 0
        var strict = Outcome(), relaxed = Outcome()
        let releaseReady = false

        struct Outcome: Encodable {
            var suggestions = 0, correct = 0, cleanNoise = 0, wrongErrorSuggestions = 0
            mutating func record(_ item: Case, _ suggestion: String?) {
                guard let suggestion else { return }
                precondition(suggestion != item.observation.typed)
                suggestions += 1
                if item.observation.typed == item.intended { cleanNoise += 1 }
                else if suggestion == item.intended { correct += 1 }
                else { wrongErrorSuggestions += 1 }
            }
        }
    }

    func evaluate(_ cases: [Case]) -> Report {
        precondition(!cases.isEmpty)
        var report = Report()
        for item in cases {
            let error = item.observation.typed != item.intended
            report.cases += 1
            if error { report.errors += 1 } else { report.clean += 1 }
            if hardGuard(item.observation) { report.hardGuarded += 1 }
            guard let evidence = evidence(item.observation) else { continue }
            report.eligible += 1
            if error { report.eligibleErrors += 1 }
            if error && evidence.joined == item.intended { report.retrievedErrors += 1 }
            if evidence.leftKnown && evidence.rightKnown { report.bothKnown += 1 }
            if evidence.leftKnown || evidence.rightKnown { report.eitherKnown += 1 }
            if !evidence.hasPrevious { report.missingPrevious += 1 }
            if evidence.originalPair > 0 { report.originalPairObserved += 1 }
            if evidence.previousLeft > 0 { report.previousLeftObserved += 1 }
            if evidence.previousJoined > 0 { report.previousJoinedObserved += 1 }
            if evidence.previousLeft > 0 && evidence.previousJoined > 0 { report.bothPreviousPairsObserved += 1 }
            report.strict.record(item, evidence.strictSuggestion)
            report.relaxed.record(item, evidence.joined)
        }
        for (observation, group) in Dictionary(grouping: cases, by: \.observation) {
            let intents = Set(group.map(\.intended))
            if intents.count > 1 {
                report.conflictingGroups += 1
                report.conflictingCases += group.count
            }
            // Label-derived oracle ceiling for this exact-join candidate; not an executable policy.
            if let evidence = evidence(observation), intents == Set([evidence.joined]) {
                report.eligibleZeroWrongCeiling += group.count
            }
        }
        precondition(report.cases == report.clean + report.errors &&
                     report.retrievedErrors <= report.eligibleErrors &&
                     report.eligibleErrors <= report.errors && report.eligible <= report.cases &&
                     report.bothKnown <= report.eitherKnown && report.eitherKnown <= report.eligible &&
                     report.strict.suggestions <= report.relaxed.suggestions &&
                     report.relaxed.suggestions == report.eligible &&
                     report.relaxed.correct == report.retrievedErrors &&
                     report.eligibleZeroWrongCeiling <= report.retrievedErrors)
        for outcome in [report.strict, report.relaxed] {
            precondition(outcome.suggestions == outcome.correct + outcome.cleanNoise + outcome.wrongErrorSuggestions)
        }
        return report
    }

    static func selfTest() {
        let counts: [String: UInt64] = ["some day": 10, "one some": 20, "one someday": 30]
        let probe = Self(vocabulary: ["some", "day", "someday", "because", "cannot", "foo", "foobar"],
                         protected: { $0 == "can" }, domain: ["foo"],
                         pairCount: { counts[$0 + " " + $1, default: 0] })
        let paired = [Case("some day", "someday", previous: "one"),
                      Case("some day", "some day", previous: "one")]
        let e = probe.evidence(paired[0].observation)
        precondition(e?.joined == "someday" && e?.strictSuggestion == nil)
        precondition(e?.originalPair == 10 && e?.previousLeft == 20 && e?.previousJoined == 30)
        let report = probe.evaluate(paired)
        precondition(report.relaxed.correct == 1 && report.relaxed.cleanNoise == 1 &&
                     report.strict.suggestions == 0 && report.conflictingGroups == 1 &&
                     report.conflictingCases == 2 && report.eligibleZeroWrongCeiling == 0)
        precondition(probe.evidence(Case("be cause", "because").observation)?.strictSuggestion == "because")
        precondition(probe.evidence(Case("can not", "cannot").observation)?.strictSuggestion == nil)
        precondition(probe.evidence(Case("foo bar", "foobar").observation) == nil)
        precondition(probe.evidence(Case("be cause", "because", keep: true).observation) == nil)
        precondition(probe.evidence(Case("be cause", "because", previous: "UP").observation)?.hasPrevious == false)
        for invalid in [" be cause", "be  cause", "be cause ", "be\tcause", "Be cause", "b é", "b e cause", "a b", "x y", String(repeating: "a", count: 32) + " b"] {
            precondition(probe.evidence(Case(invalid, invalid).observation) == nil)
        }
        let missing = probe.evidence(Case("be cause", "because").observation)
        precondition(missing?.originalPair == 0 && missing?.previousJoined == 0 && missing?.hasPrevious == false)
    }

    /// Frozen authored cases. Paired observations intentionally have contradictory intents.
    static let fixtures: [Case] = [
        .init("be cause", "because", previous: "just"),
        .init("to gether", "together", previous: "work"),
        .init("re ceive", "receive", previous: "will"),
        .init("al ready", "already", previous: "have"),
        .init("some day", "someday", previous: "maybe"),
        .init("some day", "some day", previous: "maybe"),
        .init("any one", "anyone", previous: "ask"),
        .init("any one", "any one", previous: "ask"),
        .init("every day", "everyday", previous: "my"),
        .init("every day", "every day", previous: "my"),
        .init("a part", "apart", previous: "be"),
        .init("a part", "a part", previous: "be"),
        .init("in side", "inside", previous: "go"),
        .init("in side", "in side", previous: "go"),
        .init("note book", "notebook"),
        .init("note book", "note book"),
        .init("some thing", "something", previous: "say"),
        .init("some thing", "some thing", previous: "say"),
        .init("can not", "cannot", previous: "i"),
        .init("can not", "can not", previous: "i"),
        .init("with out", "without"),
        .init("my self", "myself", previous: "by"),
        .init("the dog", "the dog"),
        .init("new york", "new york"),
        .init("be cause", "be cause", keep: true),
        .init("be  cause", "be  cause"),
        .init("Be cause", "Be cause"),
        .init("be\tcause", "be\tcause"),
        .init("be cause ", "be cause "),
        .init("a b", "a b")
    ]
}
