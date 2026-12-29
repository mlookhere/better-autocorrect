/// Fixed train-only display-policy ablation. The observed labels affect counts
/// only. No rule is selected, exported, or enabled in the keyboard.
struct SuggestionTraining {
    struct Rule: Encodable {
        let maximumExpandedCost: Int?
        let requireCompleteSearch: Bool
        let baselineFirst: Bool
    }
    static let rules: [Rule] = [
        .init(maximumExpandedCost: nil, requireCompleteSearch: false, baselineFirst: false),
        .init(maximumExpandedCost: nil, requireCompleteSearch: false, baselineFirst: true),
        .init(maximumExpandedCost: nil, requireCompleteSearch: true, baselineFirst: false),
        .init(maximumExpandedCost: 100, requireCompleteSearch: true, baselineFirst: false),
        .init(maximumExpandedCost: 70, requireCompleteSearch: true, baselineFirst: false),
        .init(maximumExpandedCost: 55, requireCompleteSearch: true, baselineFirst: false)
    ]
    struct Result: Encodable {
        let rule: Rule
        let metrics: Metrics
        let errorHitsRetained: Int
        let errorHitsLost: Int
        let errorHitsGained: Int
        let cleanOffersRemoved: Int
        let cleanOffersAdded: Int
    }
    private struct Counts {
        var metrics = Metrics()
        var retained = 0, lost = 0, gained = 0, removed = 0, added = 0
    }
    struct Report: Encodable {
        let evaluation = "fixed-train-only-suggestion-ablation"
        let independent = false
        let automaticApproved = false
        let displayPolicyApproved = false
        let results: [Result]
    }
    private var counts = Array(repeating: Counts(), count: SuggestionTraining.rules.count)

    private static func decision(_ rule: Rule, old: CorrectionDecision, expanded: [String],
                                 typed: String, protected: Bool, complete: Bool) -> CorrectionDecision {
        if case .replace = old { return old }
        guard !protected else { return .preserve }
        let filtered = rule.requireCompleteSearch && !complete ? [] : expanded.filter { word in
            guard let maximum = rule.maximumExpandedCost else { return true }
            guard let cost = KeyboardErrorCost.cost(typed: typed, candidate: word) else { return false }
            return cost > 0 && cost <= maximum
        }
        if rule.baselineFirst {
            return LiveSuggestionPolicy.decision(baseline: .preserve,
                expanded: LiveSuggestionPolicy.alternatives(old) + filtered,
                token: typed, protected: false)
        }
        return LiveSuggestionPolicy.decision(baseline: old, expanded: filtered,
                                            token: typed, protected: false)
    }

    mutating func record(_ event: Event, baseline: CorrectionEngine,
                         assessment: UnifiedCandidateFacade.Assessment, vocabulary: EnglishVocabulary) {
        let old = assessment.baseline
        let protected = baseline.recognizes(event.typed) || baseline.protects(event.typed) ||
            vocabulary.protected.contains(event.typed)
        let expanded = protected ? [] : EnglishCorrectionPreview.tapAlternatives(
            from: assessment.research, normalizedToken: event.typed, titleCase: false,
            allowed: vocabulary.candidates)
        let reference = Self.decision(Self.rules[0], old: old, expanded: expanded, typed: event.typed,
                                      protected: protected, complete: assessment.spellingSearchComplete)
        let originalHit = LiveSuggestionPolicy.alternatives(reference).prefix(2).contains(event.intended)
        let clean = event.typed == event.intended
        func offers(_ decision: CorrectionDecision) -> Bool {
            if case .suggest(let words) = decision { return words.contains { $0 != event.typed } }
            return false
        }
        for (index, rule) in Self.rules.enumerated() {
            let result = Self.decision(rule, old: old, expanded: expanded, typed: event.typed,
                                       protected: protected, complete: assessment.spellingSearchComplete)
            if case .replace = result { precondition(result == old) }
            counts[index].metrics.record(event, result)
            if clean {
                if offers(reference) && !offers(result) { counts[index].removed += 1 }
                if !offers(reference) && offers(result) { counts[index].added += 1 }
            } else {
                let hit = LiveSuggestionPolicy.alternatives(result).prefix(2).contains(event.intended)
                if originalHit && hit { counts[index].retained += 1 }
                if originalHit && !hit { counts[index].lost += 1 }
                if !originalHit && hit { counts[index].gained += 1 }
            }
        }
    }

    func finish() -> Report {
        Report(results: zip(Self.rules, counts).map { rule, count in
            Result(rule: rule, metrics: count.metrics, errorHitsRetained: count.retained,
                   errorHitsLost: count.lost, errorHitsGained: count.gained,
                   cleanOffersRemoved: count.removed, cleanOffersAdded: count.added)
        })
    }

    static func selfTest() {
        let strict = rules.last!
        precondition(decision(strict, old: .replace("the"), expanded: ["then"],
                              typed: "teh", protected: true, complete: false) == .replace("the"))
        precondition(decision(strict, old: .preserve, expanded: ["the"],
                              typed: "teh", protected: false, complete: true) == .preserve)
        precondition(decision(rules[3], old: .preserve, expanded: ["the"],
                              typed: "teh", protected: false, complete: true) == .suggest(["the"]))
        precondition(decision(rules[2], old: .suggest(["then"]), expanded: ["the"],
                              typed: "teh", protected: false, complete: false) == .suggest(["then"]))
        precondition(decision(rules[1], old: .suggest(["then", "there"]), expanded: ["the"],
                              typed: "teh", protected: false, complete: true) == .suggest(["then", "there"]))
        precondition(decision(rules[0], old: .suggest(["color"]), expanded: ["color"],
                              typed: "colour", protected: true, complete: true) == .preserve)
    }
}
