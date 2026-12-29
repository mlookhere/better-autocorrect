import Foundation
import Testing
@testable import AutocorrectCore

struct EnglishFrequencyEvidenceTests {
    private func evidence(_ words: String = "cat\t40\nthe\t100\nthen\t10\nxyz\t30\n",
                          _ pairs: String = "the\tcat\t20\nthe\txyz\t15\n") throws -> EnglishFrequencyEvidence {
        try .init(unigrams: Data(words.utf8), bigrams: Data(pairs.utf8))
    }

    @Test func typedCountsReachExistingRanker() throws {
        let data = try evidence()
        #expect(data.unigrams["the"] == 100)
        #expect(data.context.count(previous: "the", word: "cat") == 20)
        #expect(data.context.observedPairCount == 2)
        let engine = try data.candidateFacade(vocabulary: ["cat", "the", "then"],
            protection: .init(words: ["catt"]), contractions: .init(attestedTargets: []))
        let result = engine.assess("teh")
        #expect(result.candidateTexts.contains("the"))
        #expect(result.baseline == .replace("the"))
        #expect(engine.assess("catt").research == .preserve)
        #expect(!engine.assess("xyzz").candidateTexts.contains("xyz"))
        #expect(engine.assess("cat").research == .preserve)
    }

    @Test func rejectsMalformedUnigrams() {
        for words in ["", "cat\t1", "cat\t0\n", "cat\t01\n", "Cat\t1\n",
                      "cat\t18446744073709551616\n", "cat\t1\ncat\t2\n",
                      "the\t3\ncat\t3\n", "cat\t1\n\n", "cat\t1\textra\n"] {
            #expect(throws: EnglishFrequencyEvidence.ValidationError.self) { try evidence(words) }
        }
    }

    @Test func rejectsInvalidOrInconsistentPairs() {
        let words = "cat\t40\nthe\t100\nthen\t10\nxyz\t30\n"
        for pairs in ["", "the\tcat\t1\n", "the\tcat\t41\n", "the\tmissing\t2\n",
                      "the\tcat\t20\nthe\tcat\t20\n", "the\txyz\t15\nthe\tcat\t20\n",
                      "the\tcat\t40\nthen\tcat\t2\n", "the\tcat\t20\nthe\tthen\t11\n",
                      "THE\tcat\t2\n", "the\tcat\t2\textra\n"] {
            #expect(throws: EnglishFrequencyEvidence.ValidationError.self) { try evidence(words, pairs) }
        }
        #expect(throws: EnglishFrequencyEvidence.ValidationError.self) {
            try evidence("cat\t50\nthe\t50\nthen\t50\n", "the\tcat\t30\nthe\tthen\t30\n")
        }
    }

    @Test func typedContextRequiresPositiveValidPairs() throws {
        #expect(throws: BigramContext.ValidationError.self) { try BigramContext(counts: [:]) }
        #expect(throws: BigramContext.ValidationError.self) { try BigramContext(counts: ["the": [:]]) }
        #expect(throws: BigramContext.ValidationError.self) { try BigramContext(counts: ["the": ["cat": 0]]) }
        #expect(throws: BigramContext.ValidationError.self) { try BigramContext(counts: ["THE": ["cat": 1]]) }
        let context = try BigramContext(counts: ["the": ["cat": 20]])
        #expect(context.count(previous: "the", word: "cat") == 20)
        #expect(context.adjustment(previous: "the", word: "cat", unigramLogPrior: -6) > 0)
        #expect(context.adjustment(previous: "the", word: "dog", unigramLogPrior: -6) == 0)
    }
}
