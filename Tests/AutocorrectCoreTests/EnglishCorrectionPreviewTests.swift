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

    @Test func experimentalAutomaticRequiresExplicitOptIn() throws {
        let engine = try preview()
        #expect(engine.experimentalReplacement(for: "thhe") == nil)
        #expect(engine.experimentalReplacement(for: "thhe", enabled: true) == "the")
        for token in ["the", "colour", "THHE", "Thhe", "th", "thhe.", "thhe1", "ééé"] {
            #expect(engine.experimentalReplacement(for: token, enabled: true) == nil)
        }
        #expect(engine.suggestions(for: "thhe") == ["the"])
    }

    @Test func precedingWordChangesExperimentalChoice() throws {
        // Same misspelling and priors. Only the immediately preceding word differs.
        let evidence = try EnglishFrequencyEvidence(
            unigrams: Data("car\t1000000\ncart\t1000000\ndrive\t10000000\npush\t10000000\n".utf8),
            bigrams: Data("drive\tcar\t900000\npush\tcart\t900000\n".utf8))
        let vocabulary = try EnglishVocabulary(candidates: Data("car\ncart\ndrive\npush\n".utf8),
                                               protection: Data("car\ncart\ndrive\npush\n".utf8))
        let engine = try EnglishCorrectionPreview(evidence: evidence, vocabulary: vocabulary)
        #expect(engine.experimentalReplacement(for: "carr", enabled: true) == nil)
        #expect(engine.experimentalReplacement(for: "carr", previous: "drive", enabled: true) == "car")
        #expect(engine.experimentalReplacement(for: "carr", previous: "push", enabled: true) == "cart")
        #expect(engine.experimentalReplacement(for: "carr", previous: "Drive", enabled: true) == "car")
        #expect(engine.experimentalReplacement(for: "carr", previous: "unknown", enabled: true) == nil)
        #expect(engine.experimentalReplacement(for: "carr", previous: "drive") == nil)
        #expect(engine.experimentalReplacement(for: "car", previous: "push", enabled: true) == nil)
    }

    @Test func experimentalProjectionRejectsIncompleteAndUnattestedResults() throws {
        let vocabulary = try EnglishVocabulary(candidates: Data("the\n".utf8),
                                               protection: Data("colour\nthe\n".utf8))
        let evidence = UnifiedCandidateFacade.AutomaticEvidence(originalMargin: 10,
                                                                runnerMargin: 3, rawErrorCost: 100)
        func proposal(_ decision: CorrectionDecision, complete: Bool = true,
                      evidence: UnifiedCandidateFacade.AutomaticEvidence? = nil) -> String? {
            EnglishCorrectionPreview.experimentalReplacement(for: "thhe", enabled: true,
                vocabulary: vocabulary, assessment: .init(baseline: .preserve, research: decision,
                    candidateTexts: [], spellingSearchComplete: complete, automaticEvidence: evidence))
        }
        #expect(proposal(.replace("the"), evidence: evidence) == "the")
        #expect(proposal(.replace("the"), complete: false, evidence: evidence) == nil)
        #expect(proposal(.replace("the")) == nil)
        #expect(proposal(.suggest(["the"]), evidence: evidence) == nil)
        #expect(proposal(.replace("then"), evidence: evidence) == nil)
        #expect(proposal(.replace("do not"), evidence: evidence) == nil)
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

    @Test func tapProjectionRejectsStructuralAndUnattestedCandidates() {
        let allowed: Set<String> = ["the", "then", "there", "teh"]
        #expect(EnglishCorrectionPreview.tapAlternatives(from: .suggest(["teh", "do not", "x", "the", "then", "there"]),
            normalizedToken: "teh", titleCase: false, allowed: allowed) == ["the", "then"])
        #expect(EnglishCorrectionPreview.tapAlternatives(from: .replace("the"),
            normalizedToken: "teh", titleCase: true, allowed: allowed) == ["The"])
        #expect(EnglishCorrectionPreview.tapAlternatives(from: .preserve,
            normalizedToken: "teh", titleCase: false, allowed: allowed).isEmpty)
    }

    #if canImport(CryptoKit)
    @Test func actualReviewedResourcesLoad() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("data/live-english", isDirectory: true)
        let engine = try EnglishCorrectionPreview(assetDirectory: root)
        #expect(engine.protects("colour"))
        #expect(engine.protects("the"))
        #expect(!engine.protects("teh"))
        #expect(engine.suggestions(for: "colour").isEmpty)
        #expect(engine.suggestions(for: "teh", keep: true).isEmpty)
    }

    @Test func sameSizeResourceTamperFailsClosed() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("data/live-english", isDirectory: true)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.copyItem(at: root, to: temp)
        defer { try? FileManager.default.removeItem(at: temp) }
        let file = temp.appendingPathComponent("fiction/unigrams.tsv")
        var data = try Data(contentsOf: file)
        data[0] ^= 1
        try data.write(to: file)
        #expect(throws: EnglishCorrectionPreview.ValidationError.missingOrChangedAsset("fiction/unigrams.tsv")) {
            try EnglishCorrectionPreview(assetDirectory: temp)
        }
    }
    #endif

    @Test func missingResourcesFailClosed() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        #expect(throws: EnglishCorrectionPreview.ValidationError.self) {
            try EnglishCorrectionPreview(assetDirectory: directory)
        }
    }
}
