import Testing
@testable import AutocorrectCore

struct LiveSuggestionPolicyTests {
    @Test func expandedNeverAuthorizesAutomaticReplacement() {
        #expect(LiveSuggestionPolicy.decision(baseline: .preserve, expanded: ["receive"],
            token: "receve", protected: false) == .suggest(["receive"]))
        #expect(LiveSuggestionPolicy.decision(baseline: .replace("the"), expanded: ["then"],
            token: "teh", protected: false) == .replace("the"))
    }

    @Test func mergesAndBoundsExplicitAlternatives() {
        #expect(LiveSuggestionPolicy.decision(baseline: .suggest(["the", "then"]),
            expanded: ["teh", "do not", "The", "the", "then", "there"],
            token: "teh", protected: false) == .suggest(["The", "then"]))
    }

    @Test func draftProjectionMatchesReviewedPrecedenceAndKeep() {
        #expect(LiveSuggestionPolicy.draftDecision(baseline: .replace("the"), expanded: ["then"],
            token: "teh", protected: true) == .replace("the"))
        #expect(LiveSuggestionPolicy.draftDecision(baseline: .replace("the"), expanded: ["then"],
            token: "teh", protected: false, keep: true) == .preserve)
        #expect(LiveSuggestionPolicy.draftDecision(baseline: .suggest(["color"]), expanded: ["color"],
            token: "colour", protected: true) == .preserve)
        #expect(LiveSuggestionPolicy.draftDecision(baseline: .suggest(["then", "there"]), expanded: ["the"],
            token: "thx", protected: false) == .suggest(["the", "then"]))
        #expect(LiveSuggestionPolicy.draftDecision(baseline: .preserve, expanded: ["the"],
            token: "thx", protected: false, keep: true) == .preserve)
    }

    @Test func draftOnlyLooksUpExpandedCandidatesWhenNeeded() {
        var calls = 0
        func lookup() -> [String] {
            calls += 1
            return ["the"]
        }
        #expect(LiveSuggestionPolicy.draftDecision(baseline: .replace("the"), expanded: lookup(),
            token: "teh", protected: true) == .replace("the"))
        #expect(LiveSuggestionPolicy.draftDecision(baseline: .suggest(["color"]), expanded: lookup(),
            token: "colour", protected: true) == .preserve)
        #expect(LiveSuggestionPolicy.draftDecision(baseline: .preserve, expanded: lookup(),
            token: "teh", protected: false, keep: true) == .preserve)
        #expect(calls == 0)
        #expect(LiveSuggestionPolicy.draftDecision(baseline: .preserve, expanded: lookup(),
            token: "teh", protected: false) == .suggest(["the"]))
        #expect(calls == 1)
    }

    @Test func protectedInputNeverOffersAlternatives() {
        #expect(LiveSuggestionPolicy.decision(baseline: .suggest(["color"]),
            expanded: ["color"], token: "colour", protected: true) == .preserve)
        #expect(LiveSuggestionPolicy.decision(baseline: .preserve,
            expanded: [], token: "unknown", protected: false) == .preserve)
    }
}
