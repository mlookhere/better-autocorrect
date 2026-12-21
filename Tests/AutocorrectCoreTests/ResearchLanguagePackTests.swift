import Foundation
import Testing
@testable import AutocorrectCore

struct ResearchLanguagePackTests {
    private func parse(_ rows: String) throws -> ResearchLanguagePack {
        try ResearchLanguagePack(data: Data((ResearchLanguagePack.header + "\n" + rows).utf8))
    }

    @Test func readsCanonicalCompilerOutput() throws {
        let pack = try parse("hello\t90\nworld\t60\n")
        #expect(pack.entries.map(\.word) == ["hello", "world"])
        #expect(pack.entries.map(\.score) == [90, 60])
    }

    @Test func rejectsMalformedAndUnsortedEntries() {
        for rows in ["Hello\t1\n", "hello\t0\n", "hello\t256\n", "hello\t01\n",
                     "hello\t1", "hello\t1\n\n", "hello\t1\textra\n", "你好\t5\n"] {
            #expect(throws: ResearchLanguagePack.ValidationError.self) { try parse(rows) }
        }
        for rows in ["world\t1\nhello\t2\n", "hello\t1\nhello\t2\n"] {
            #expect(throws: ResearchLanguagePack.ValidationError.unorderedOrDuplicate) { try parse(rows) }
        }
    }

    @Test func rejectsEmptyWrongVersionAndOversizedInput() {
        #expect(throws: ResearchLanguagePack.ValidationError.invalidCount) { try parse("") }
        #expect(throws: ResearchLanguagePack.ValidationError.invalidHeader) {
            try ResearchLanguagePack(data: Data("# other\nhello\t1\n".utf8))
        }
        #expect(throws: ResearchLanguagePack.ValidationError.invalidSize) {
            try ResearchLanguagePack(data: Data(repeating: 0, count: 8 * 1024 * 1024 + 1))
        }
    }
}
