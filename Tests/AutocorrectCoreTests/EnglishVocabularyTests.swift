import Foundation
import Testing
@testable import AutocorrectCore

struct EnglishVocabularyTests {
    private func load(_ candidates: String, _ protection: String) throws -> EnglishVocabulary {
        try .init(candidates: Data(candidates.utf8), protection: Data(protection.utf8))
    }

    @Test func separatesTargetsFromDialectProtection() throws {
        let words = try load("color\nthe\n", "color\ncolour\nthe\n")
        #expect(words.candidates == ["color", "the"])
        #expect(words.protected.contains("colour"))
        #expect(!words.candidates.contains("colour"))
    }

    @Test func rejectsUnsupportedTargets() {
        #expect(throws: EnglishVocabulary.ValidationError.unprotectedCandidate) {
            try load("colour\n", "color\n")
        }
    }

    @Test func rejectsMalformedLists() {
        for input in ["", "the", "The\n", "the1\n", "é\n", "the\n\n", "the\r\n",
                      "the\nthe\n", "the\ncat\n", String(repeating: "a", count: 33) + "\n"] {
            #expect(throws: EnglishVocabulary.ValidationError.self) { try load(input, "the\n") }
            #expect(throws: EnglishVocabulary.ValidationError.self) { try load("the\n", input) }
        }
    }
}
