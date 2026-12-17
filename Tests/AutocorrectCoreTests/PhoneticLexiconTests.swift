import Foundation
import Testing
@testable import AutocorrectCore

struct PhoneticLexiconTests {
    private func pack(_ rows: [String], source: String = "cmudict") -> Data {
        let header = "{\"schema\":1,\"research_only\":true,\"role\":\"phonetics\",\"source\":\"\(source)\"}"
        return Data(([header] + rows + [""]).joined(separator: "\n").utf8)
    }
    private let rows = [
        #"["night","night","night","N AY1 T"]"#,
        #"["knight","knight","knight","N AY2 T"]"#,
        #"["phone","phone","phone","F OW1 N"]"#,
        #"["fone","fone","fone","F OW0 N"]"#,
        #"["read","read","read","R IY1 D"]"#,
        #"["read","read","read(2)","R EH1 D"]"#,
        #"["red","red","red","R EH1 D"]"#
    ]
    @Test func stressInsensitiveVariantsAndVocabularyGuard() throws {
        let model = try PhoneticLexicon(data: pack(rows), vocabulary: ["night","knight","phone","red"])
        #expect(model.lookup("night").candidates.contains("knight"))
        #expect(model.lookup("read").candidates.contains("red"))
        #expect(model.lookup("fone").candidates.contains("phone"))
        #expect(!model.lookup("phone").candidates.contains("fone"))
        #expect(!model.lookup("night").candidates.contains("night"))
    }
    @Test func unfamiliarSpellingAndBounds() throws {
        let model = try PhoneticLexicon(data: pack(rows), vocabulary: ["night","knight","phone","red"])
        let found = model.lookup("foan")
        #expect(found.usedSpellingFallback)
        #expect(found.candidates.contains("phone"))
        #expect(!model.lookup("Phone").isComplete)
        #expect(!model.lookup("foan", maxMatches: 0).isComplete)
        let capped = model.lookup("nite", maxMatches: 1)
        #expect(!capped.isComplete)
        #expect(capped.candidates.isEmpty)
    }
    @Test func validatesSourceAndPhones() {
        #expect(throws: PhoneticLexicon.ValidationError.invalidPack) {
            try PhoneticLexicon(data: pack(rows, source: "unknown"), vocabulary: [])
        }
        #expect(throws: PhoneticLexicon.ValidationError.invalidRow) {
            try PhoneticLexicon(data: pack([#"["word","word","word","W XYZ D"]"#]), vocabulary: ["word"])
        }
        #expect(throws: PhoneticLexicon.ValidationError.duplicateRow) {
            try PhoneticLexicon(data: pack([rows[0], rows[0]]), vocabulary: ["night"])
        }
    }
}
