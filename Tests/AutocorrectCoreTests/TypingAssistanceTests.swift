import Testing
@testable import AutocorrectCore

struct TypingAssistanceTests {
    @Test func keepsReviewedCorrectionFirstAndDeduplicates() {
        #expect(TypingAssistance.candidates(for: "teh", baseline: .replace("the"),
            guesses: ["the", "ten", "tea"], completions: [], originalKnown: false,
            originalProtected: false) == ["the", "ten"])
    }

    @Test func knownWordsOnlyGetCompletionsAndProtectedWordsGetNothing() {
        #expect(TypingAssistance.candidates(for: "the", baseline: .preserve,
            guesses: ["ten"], completions: ["these", "them", "there"], originalKnown: true,
            originalProtected: false) == ["these", "them"])
        #expect(TypingAssistance.candidates(for: "the", baseline: .preserve,
            guesses: ["ten"], completions: ["them"], originalKnown: true,
            originalProtected: true).isEmpty)
    }

    @Test func rejectsMalformedCandidatesAndPreservesCase() {
        #expect(TypingAssistance.candidates(for: "Th", baseline: .preserve,
            guesses: ["to"], completions: ["t", "th", "th1", "th.com", "these words", "THEM", "there", "their"],
            originalKnown: false, originalProtected: false) == ["There", "Their"])
        for token in ["", "t", "TH", "tH", "a.b", "http:", "2th", "éé"] {
            #expect(TypingAssistance.candidates(for: token, baseline: .replace("the"),
                guesses: ["the"], completions: ["there"], originalKnown: false, originalProtected: false).isEmpty)
        }
    }

    @Test func boundedProviderWorkAndNoAutomaticExpansion() {
        #expect(TypingAssistance.candidates(for: "teh", baseline: .preserve,
            guesses: Array(repeating: "teh", count: 32) + ["the"], completions: [],
            originalKnown: false, originalProtected: false).isEmpty)
        let engine = EnglishBaseline.engine()
        #expect(engine.decision(for: "teh") == .replace("the"))
        #expect(engine.decision(for: "xyzabc") == .preserve)
    }

    @Test func onlyCallsProvidersWhenSlotsRemain() {
        var calls: [String] = []
        func guesses(_ values: [String]) -> [String] {
            calls.append("guesses")
            return values
        }
        func completions() -> [String] {
            calls.append("completions")
            return ["there", "their"]
        }
        func offer(_ token: String, _ baseline: CorrectionDecision, _ values: [String],
                   known: Bool = false, protected: Bool = false) -> [String] {
            TypingAssistance.candidates(for: token, baseline: baseline,
                guesses: guesses(values), completions: completions(),
                originalKnown: known, originalProtected: protected)
        }
        #expect(offer("the", .suggest(["then", "them"]), ["ten"]) == ["then", "them"])
        #expect(calls.isEmpty)
        #expect(offer("teh", .replace("the"), ["the", "ten"]) == ["the", "ten"])
        #expect(calls == ["guesses"])
        calls.removeAll()
        #expect(offer("the", .preserve, ["ten"], known: true) == ["there", "their"])
        #expect(calls == ["completions"])
        calls.removeAll()
        #expect(offer("th", .preserve, ["to"]) == ["there", "their"])
        #expect(calls == ["completions"])
        calls.removeAll()
        #expect(offer("the", .preserve, ["the", "the"]) == ["there", "their"])
        #expect(calls == ["guesses", "completions"])
        calls.removeAll()
        #expect(offer("teh", .replace("the"), ["ten"], protected: true).isEmpty)
        #expect(offer("TEH", .preserve, ["the"]).isEmpty)
        #expect(calls.isEmpty)
    }
    @Test func standalonePrefersLiteralCompletionsButRetainsReviewedCorrection() {
        #expect(TypingAssistance.candidates(for: "hel", baseline: .suggest(["he", "her"]),
            guesses: [], completions: ["help", "hello"], originalKnown: false,
            originalProtected: false, preferCompletions: true) == ["help", "hello"])
        #expect(TypingAssistance.candidates(for: "teh", baseline: .replace("the"),
            guesses: [], completions: ["tehran"], originalKnown: false,
            originalProtected: false, preferCompletions: true) == ["the", "tehran"])
        #expect(TypingAssistance.candidates(for: "recve", baseline: .suggest(["receive"]),
            guesses: [], completions: [], originalKnown: false,
            originalProtected: false, preferCompletions: true) == ["receive"])
    }

}
