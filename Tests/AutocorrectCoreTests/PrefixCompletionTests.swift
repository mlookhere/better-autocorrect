import Testing
@testable import AutocorrectCore

struct PrefixCompletionTests {
    private let engine = CorrectionEngine(
        words: ["there", "the", "their", "them", "then", "these", "the.com", "the1",
                "hello", "help", "hello" + String(repeating: "a", count: 28)],
        reviewedTypos: ["teh": "the"], protectedWords: ["them", "hello"]
    )

    @Test func strictPrefixAndDeterministicLimit() {
        #expect(engine.prefixCompletions(for: "th") == ["the", "then"])
        #expect(engine.prefixCompletions(for: "the") == ["then", "their"])
        #expect(engine.prefixCompletions(for: "he") == ["help"])
        #expect(engine.prefixCompletions(for: "hello").isEmpty)
    }

    @Test func caseAndInputGuards() {
        #expect(engine.prefixCompletions(for: "Th") == ["The", "Then"])
        for value in ["", "t", "THE", "tH", "the.", "the1", "the/", "é", "hello",
                      String(repeating: "a", count: 32)] {
            #expect(engine.prefixCompletions(for: value).isEmpty)
        }
    }

    @Test func leavesCorrectionPolicyIndependent() {
        #expect(engine.decision(for: "teh") == .replace("the"))
        #expect(engine.decision(for: "the") == .preserve)
        #expect(engine.decision(for: "th") == .preserve)
        #expect(engine.prefixCompletions(for: "teh").isEmpty)
    }
}
