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

    @Test func protectedInputNeverOffersAlternatives() {
        #expect(LiveSuggestionPolicy.decision(baseline: .suggest(["color"]),
            expanded: ["color"], token: "colour", protected: true) == .preserve)
        #expect(LiveSuggestionPolicy.decision(baseline: .preserve,
            expanded: [], token: "unknown", protected: false) == .preserve)
    }
}
