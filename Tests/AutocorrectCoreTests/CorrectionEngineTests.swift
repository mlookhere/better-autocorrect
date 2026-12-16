import Testing
@testable import AutocorrectCore

struct CorrectionEngineTests {
    private let engine = EnglishBaseline.engine()

    @Test(arguments: [
        ["teh", "the"], ["adn", "and"], ["recieve", "receive"],
        ["definately", "definitely"], ["becuase", "because"], ["freind", "friend"],
        ["thier", "their"], ["tomorow", "tomorrow"]
    ])
    func reviewedTypos(pair: [String]) {
        #expect(engine.decision(for: pair[0]) == .replace(pair[1]))
    }

    @Test(arguments: [
        "their", "there", "then", "THE", "tEh", "iPhone", "Alex",
        "teh.com", "foo@bar.com", "#teh", "@teh", "teh!", "don't", "3rd",
        "你好", "😊", "a", "", "xyzzy"
    ])
    func preservesIntent(token: String) {
        #expect(engine.decision(for: token) == .preserve)
    }

    @Test func titleCaseIsSuggestionOnly() {
        #expect(engine.decision(for: "Teh") == .suggest(["The"]))
    }

    @Test func protectedWordWins() {
        let custom = EnglishBaseline.engine(protectedWords: ["TEH"])
        #expect(custom.decision(for: "teh") == .preserve)
    }

    @Test func validWordWinsOverTypoMapping() {
        let custom = CorrectionEngine(words: ["cat", "cut"], reviewedTypos: ["cat": "cut"])
        #expect(custom.decision(for: "cat") == .preserve)
    }

    @Test func approximateAndAmbiguousMatchesNeverReplace() {
        #expect(engine.decision(for: "cot") == .suggest(["cat", "cut", "not"]))
        #expect(engine.decision(for: "helo") == .suggest(["hello", "help"]))
        #expect(engine.decision(for: "hlelo") == .suggest(["hello"]))
    }

    @Test func insertionDeletionAndTransposition() {
        let custom = CorrectionEngine(words: ["word"])
        for typo in ["wrd", "words", "wrod", "wird"] {
            #expect(custom.decision(for: typo) == .suggest(["word"]))
        }
        #expect(custom.decision(for: "wxxd") == .preserve)
    }

    @Test func invalidReviewedTargetDoesNotReplace() {
        let custom = CorrectionEngine(words: ["hello"], reviewedTypos: ["helo": "missing"])
        #expect(custom.decision(for: "helo") == .suggest(["hello"]))
    }
}
