import Foundation
import Testing
@testable import AutocorrectCore

struct NextWordPredictionTests {
    @Test func ranksAttestedContinuationsAndBreaksTies() throws {
        let context = try BigramContext(counts: [
            "i": ["like": 12, "want": 15, "need": 12, "unknown": 100, "have": 4]
        ])
        let allowed: Set<String> = ["have", "like", "need", "want"]
        #expect(context.nextWords(previous: "i", allowed: allowed) == ["want", "like", "need"])
        #expect(context.nextWords(previous: "i", allowed: allowed, limit: 1) == ["want"])
        #expect(context.nextWords(previous: "missing", allowed: allowed).isEmpty)
        #expect(context.nextWords(previous: "i", allowed: allowed, limit: 0).isEmpty)
        #expect(context.nextWords(previous: "i", allowed: allowed, limit: 4).isEmpty)
    }

    @Test func previewRejectsUnsupportedContextAndUnattestedTargets() throws {
        let evidence = try EnglishFrequencyEvidence(
            unigrams: Data("i\t100\nlike\t40\nwant\t50\nxyz\t30\n".utf8),
            bigrams: Data("i\tlike\t20\ni\twant\t30\ni\txyz\t30\n".utf8))
        let vocabulary = try EnglishVocabulary(candidates: Data("i\nlike\nwant\n".utf8),
            protection: Data("i\nlike\nwant\n".utf8))
        let preview = try EnglishCorrectionPreview(evidence: evidence, vocabulary: vocabulary)
        #expect(preview.nextWords(after: "I") == ["want", "like"])
        #expect(preview.nextWords(after: "i") == ["want", "like"])
        for word in ["", "xyz", "http:", "i.", "LIKE", "i like", "é"] {
            #expect(preview.nextWords(after: word).isEmpty)
        }
    }
}
