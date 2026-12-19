import Foundation
import Testing
@testable import AutocorrectCore

struct ProtectedVocabularyTests {
    private func pack(_ source: String = "scowl-en_US", locale: String = "en_US",
                      role: String = "spelling", rows: [String]) -> Data {
        let header = "{\"schema\":1,\"research_only\":true,\"role\":\"\(role)\",\"source\":\"\(source)\",\"locale\":\"\(locale)\"}"
        return Data(([header] + rows + [""]).joined(separator: "\n").utf8)
    }

    @Test func combinesDialectsAndExplicitTermsWithoutCaseFolding() throws {
        let us = pack(rows: [#"["color","color",true]"#, #"["alex","Alex",true]"#])
        let gb = pack("scowl-en_GB-ise", locale: "en_GB-ise", rows: [#"["colour","colour",true]"#, #"["color","color",true]"#])
        let result = try ProtectedVocabulary.load(packs: [us, gb], explicitWords: ["guildmate", "Alex"])
        #expect(result.count == 4)
        #expect(result.contains("color"))
        #expect(result.contains("colour"))
        #expect(result.contains("guildmate"))
        #expect(result.contains("Alex"))
        #expect(!result.contains("alex"))
    }

    @Test func excludesInvalidAndUnsupportedSurfaces() throws {
        let result = try ProtectedVocabulary.load(packs: [pack(rows: [
            #"["alpha","alpha",false]"#, #"["beta","Beta",true]"#,
            #"["café","café",true]"#, #"["delta","delta",true]"#
        ])])
        #expect(result.count == 1)
        #expect(result.contains("delta"))
    }

    @Test func rejectsWrongSourceAndDuplicatePacks() {
        let data = pack(rows: [#"["word","word",true]"#])
        #expect(throws: ProtectedVocabulary.ValidationError.duplicateSource) {
            try ProtectedVocabulary.load(packs: [data, data])
        }
        #expect(throws: ProtectedVocabulary.ValidationError.invalidSource) {
            try ProtectedVocabulary.load(packs: [pack(role: "frequency", rows: [#"["word","word",true]"#])])
        }
        #expect(throws: ProtectedVocabulary.ValidationError.invalidSource) {
            try ProtectedVocabulary.load(packs: [pack(locale: "en_CA", rows: [#"["word","word",true]"#])])
        }
    }

    @Test func rejectsMalformedRowsAndTruncation() {
        #expect(throws: (any Error).self) {
            try ProtectedVocabulary.load(packs: [pack(rows: [#"["word","word",true,0]"#])])
        }
        #expect(throws: ProtectedVocabulary.ValidationError.invalidPack) {
            try ProtectedVocabulary.load(packs: [Data("{}".utf8)])
        }
    }

    @Test func explicitTermsAreExact() throws {
        let result = try ProtectedVocabulary.load(packs: [], explicitWords: ["OpenAI", "aggro"])
        #expect(result.contains("OpenAI"))
        #expect(!result.contains("openai"))
        #expect(result.contains("aggro"))
    }
}
