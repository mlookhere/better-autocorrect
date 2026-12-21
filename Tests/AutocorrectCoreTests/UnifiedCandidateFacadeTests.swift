import Foundation
import Testing
@testable import AutocorrectCore

struct UnifiedCandidateFacadeTests {
    private func facade(protected: Set<String> = []) throws -> UnifiedCandidateFacade {
        let words = ["a", "and", "cat", "cut", "do", "dog", "not", "the", "then"]
        let pack = try ResearchLanguagePack(data: Data((ResearchLanguagePack.header + "\n" +
            words.map { "\($0)\t1" }.joined(separator: "\n") + "\n").utf8))
        let prior = try FrequencyPrior(counts: ["the": 1_000_000, "then": 100, "and": 100_000,
                                                "cat": 100_000, "cut": 50_000, "do": 10_000, "not": 10_000],
                                       vocabulary: Set(words))
        let context = try BigramContext(data: Data("""
        {"schema":1,"research_only":true,"role":"context","source":"symspell-bigram"}
        ["do not","do not",200000]
        ["a cat","a cat",100000]

        """.utf8))
        return try UnifiedCandidateFacade(pack: pack, prior: prior, context: context,
            protection: .init(words: protected), contractions: .init(attestedTargets: ["don't"]))
    }

    @Test func baselineRemainsIndependent() throws {
        let engine = try facade()
        for token in ["teh", "adn", "dont", "donot", "cat", "CAT", "teh.com", "你好"] {
            #expect(engine.assess(token).baseline == EnglishBaseline.engine().decision(for: token))
        }
    }

    @Test func protectedAndUnsupportedInputsPreserve() throws {
        let engine = try facade(protected: ["teh"])
        for token in ["teh", "cat", "CAT", "Teh", "teh.com", "你好", "a", String(repeating: "a", count: 33)] {
            #expect(engine.assess(token).research == .preserve)
        }
        #expect(engine.assess("dont", keep: true).research == .preserve)
    }

    @Test func structuralCandidatesNeverAutomaticallyReplace() throws {
        let engine = try facade()
        for (typed, target) in [("dont", "don't"), ("donot", "do not")] {
            let value = engine.assess(typed)
            #expect(value.candidateTexts.contains(target))
            if case .suggest(let suggestions) = value.research {
                #expect(suggestions.contains(target))
                #expect(suggestions.count <= 2)
                #expect(Set(suggestions).count == suggestions.count)
            } else { Issue.record("Expected structural suggestion") }
        }
    }

    @Test func incompleteSearchCannotPromote() throws {
        let engine = try facade()
        let value = engine.assess("teh", maxVisited: 1)
        #expect(!value.spellingSearchComplete)
        #expect(value.baseline == .replace("the"))
        #expect(value.research != .replace("the"))
        if case .replace = value.research { Issue.record("Incomplete search promoted") }
    }

    @Test func deterministicBoundedComparison() throws {
        let engine = try facade()
        let value = engine.assess("teh", previous: "a")
        #expect(value.spellingSearchComplete)
        #expect(value.candidateTexts.contains("the"))
        #expect(value == engine.assess("teh", previous: "a"))
        if case .suggest(let words) = value.research { #expect(words.count <= 2) }
    }
}
