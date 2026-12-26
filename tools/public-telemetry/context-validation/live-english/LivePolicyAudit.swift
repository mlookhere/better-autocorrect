import Foundation

/// Measures the draft keyboard's baseline-plus-expanded word-only decisions,
/// not native UITextChecker, physical host eligibility or actual user taps.
struct LivePolicyAudit: Encodable {
    let automaticSource = "reviewed-baseline-only"
    let actualHostEditsMeasured = false
    let nativeSuggestionsIncluded = false
    let precedingContextAvailable = false
    private(set) var metrics = Metrics()
    private(set) var pairedAssistedGains = 0
    private(set) var pairedAssistedLosses = 0
    private(set) var explicitTopOneHits = 0
    private(set) var explicitTopTwoHits = 0
    private(set) var explicitOffers = 0

    @discardableResult
    mutating func record(_ event: Event, baseline: CorrectionEngine,
                         assessment: UnifiedCandidateFacade.Assessment, vocabulary: EnglishVocabulary) -> CorrectionDecision {
        let old = assessment.baseline
        let protected = baseline.recognizes(event.typed) || baseline.protects(event.typed) ||
            vocabulary.protected.contains(event.typed)
        let live: CorrectionDecision
        if case .replace = old {
            live = old
        } else {
            let alternatives = protected ? [] : EnglishCorrectionPreview.tapAlternatives(
                from: assessment.research, normalizedToken: event.typed, titleCase: false,
                allowed: vocabulary.candidates)
            live = LiveSuggestionPolicy.draftDecision(baseline: old, expanded: alternatives,
                                                     token: event.typed, protected: protected)
        }
        // An automatic decision must be byte-for-byte identical to the frozen baseline.
        if case .replace = live { precondition(live == old) }
        metrics.record(event, live)
        if case .suggest(let words) = live, !words.isEmpty {
            explicitOffers += 1
            if event.typed != event.intended {
                if words.first == event.intended { explicitTopOneHits += 1 }
                if words.prefix(2).contains(event.intended) { explicitTopTwoHits += 1 }
            }
        }
        if event.typed != event.intended {
            let before = LiveSuggestionPolicy.alternatives(old).prefix(2).contains(event.intended)
            let after = LiveSuggestionPolicy.alternatives(live).prefix(2).contains(event.intended)
            if after && !before { pairedAssistedGains += 1 }
            if before && !after { pairedAssistedLosses += 1 }
        }
        return live
    }

    static func selfTest() throws {
        let vocabulary = try EnglishVocabulary(candidates: Data("the\nthen\n".utf8),
                                               protection: Data("colour\nthe\nthen\n".utf8))
        let baseline = EnglishBaseline.engine()
        func assessment(_ old: CorrectionDecision, _ new: CorrectionDecision) -> UnifiedCandidateFacade.Assessment {
            .init(baseline: old, research: new, candidateTexts: [], spellingSearchComplete: true, automaticEvidence: nil)
        }
        var audit = LivePolicyAudit()
        audit.record(Event(typed: "teh", intended: "the", category: "error"), baseline: baseline,
                     assessment: assessment(.replace("the"), .replace("then")), vocabulary: vocabulary)
        audit.record(Event(typed: "thn", intended: "then", category: "error"), baseline: baseline,
                     assessment: assessment(.preserve, .replace("then")), vocabulary: vocabulary)
        audit.record(Event(typed: "colour", intended: "colour", category: "clean"), baseline: baseline,
                     assessment: assessment(.suggest(["color"]), .replace("the")), vocabulary: vocabulary)
        audit.record(Event(typed: "thx", intended: "then", category: "error"), baseline: baseline,
                     assessment: assessment(.suggest(["then"]), .suggest(["the"])), vocabulary: vocabulary)
        precondition(audit.metrics.cases == 4 && audit.metrics.automatic == 1)
        precondition(audit.metrics.correctAutomatic == 1 && audit.metrics.falseClean == 0)
        precondition(audit.metrics.assistedTopTwo == 3 && audit.metrics.cleanSuggestions == 0)
        precondition(audit.explicitOffers == 2 && audit.explicitTopOneHits == 1 && audit.explicitTopTwoHits == 2)
        precondition(audit.pairedAssistedGains == 1 && audit.pairedAssistedLosses == 0)
    }
}
