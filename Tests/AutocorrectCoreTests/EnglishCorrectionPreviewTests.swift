import Foundation
import Testing
@testable import AutocorrectCore

struct EnglishCorrectionPreviewTests {
    private func preview() throws -> EnglishCorrectionPreview {
        let evidence = try EnglishFrequencyEvidence(
            unigrams: Data("a\t100000\nthe\t1000000\n".utf8),
            bigrams: Data("a\tthe\t1000\n".utf8))
        let vocabulary = try EnglishVocabulary(candidates: Data("the\n".utf8),
                                               protection: Data("colour\nthe\n".utf8))
        return try .init(evidence: evidence, vocabulary: vocabulary)
    }

    @Test func convertsResearchReplacementToTapSuggestion() throws {
        let engine = try preview()
        #expect(engine.suggestions(for: "teh") == ["the"])
        #expect(engine.suggestions(for: "Teh") == ["The"])
        #expect(engine.suggestions(for: "teh", previous: "a") == ["the"])
    }

    @Test func preservesProtectedAndUnsupportedInput() throws {
        let engine = try preview()
        #expect(engine.protects("Colour"))
        #expect(engine.protects("the"))
        for token in ["colour", "the", "TEH", "tEh", "te", "teh.", "teh1", "ééé"] {
            #expect(engine.suggestions(for: token).isEmpty)
        }
        #expect(engine.suggestions(for: "teh", keep: true).isEmpty)
    }

    @Test func missingResourcesFailClosed() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        #expect(throws: EnglishCorrectionPreview.ValidationError.self) {
            try EnglishCorrectionPreview(assetDirectory: directory)
        }
    }
}
