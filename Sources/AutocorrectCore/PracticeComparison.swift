import Foundation

/// Small authored demonstration only. Counts are artificial, not measured frequencies.
/// No acquired research assets are bundled or accessed by this factory.
public enum PracticeComparison {
    public static func makeFacade() throws -> UnifiedCandidateFacade {
        let counts: [String: UInt64] = [
            "a": 100_000, "and": 200_000, "cat": 15_000, "cut": 12_000,
            "do": 80_000, "dog": 10_000, "hello": 30_000, "not": 90_000,
            "thank": 50_000, "the": 1_000_000, "then": 100, "you": 150_000
        ]
        let words = counts.keys.sorted()
        let rows = words.map { "\($0)\t1" }.joined(separator: "\n")
        let pack = try ResearchLanguagePack(data: Data((ResearchLanguagePack.header + "\n" + rows + "\n").utf8))
        let prior = try FrequencyPrior(counts: counts, vocabulary: Set(words))
        let context = try BigramContext(data: Data("""
        {"schema":1,"research_only":true,"role":"context","source":"symspell-bigram"}
        ["do not","do not",200000]
        ["thank you","thank you",200000]

        """.utf8))
        return try UnifiedCandidateFacade(pack: pack, prior: prior, context: context,
            protection: .init(words: ["github", "async"]),
            contractions: .init(attestedTargets: ["don't", "you're"]))
    }
}
