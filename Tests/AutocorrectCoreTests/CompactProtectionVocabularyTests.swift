import Foundation
import Testing
@testable import AutocorrectCore

struct CompactProtectionVocabularyTests {
    private let header = "# better-autocorrect-protection-v1 candidate-only\n"
    private func load(_ rows: String) throws -> CompactProtectionVocabulary {
        try .init(validatingFormat: Data((header + rows).utf8))
    }

    @Test func exactMembershipAndVetoOnly() throws {
        let pack = try load("ant\nanteater\ncat\nxyz\nzebra\n")
        #expect(pack.count == 5)
        for word in ["ant", "anteater", "cat", "xyz", "zebra"] {
            #expect(pack.contains(word))
            #expect(pack.decision(for: word, baseline: .replace("the")) == .preserve)
            #expect(pack.decision(for: word, baseline: .suggest(["the"])) == .preserve)
        }
        for word in ["Ant", "CAT", "ante", "anteaters", "bat", "zzzz", "cat!", "你好", ""] {
            #expect(!pack.contains(word))
            #expect(pack.decision(for: word, baseline: .replace("the")) == .replace("the"))
            #expect(pack.decision(for: word, baseline: .preserve) == .preserve)
        }
        #expect(pack.payloadBytes == (header + "ant\nanteater\ncat\nxyz\nzebra\n").utf8.count + 24)
    }

    @Test func malformedRowsAndWrongHeader() throws {
        for rows in ["cat", "cat\n\n", "Cat\n", "ab\n", "a b\n", "cat\r\n", "cät\n",
                     "cat\u{0000}\n", String(repeating: "a", count: 33) + "\n"] {
            #expect(throws: CompactProtectionVocabulary.ValidationError.malformedWord) { try load(rows) }
        }
        #expect(throws: CompactProtectionVocabulary.ValidationError.invalidHeader) {
            try CompactProtectionVocabulary(validatingFormat: Data("research-only\ncat\n".utf8))
        }
        #expect(throws: CompactProtectionVocabulary.ValidationError.invalidCount) { try load("") }
        #expect(throws: CompactProtectionVocabulary.ValidationError.invalidSize) {
            try CompactProtectionVocabulary(validatingFormat: Data())
        }
        #expect(throws: CompactProtectionVocabulary.ValidationError.invalidSize) {
            try CompactProtectionVocabulary(validatingFormat: Data(repeating: 97, count: 4 * 1024 * 1024 + 1))
        }
    }

    @Test func rejectsOrderAndDuplicate() throws {
        for rows in ["dog\ncat\n", "cat\ncat\n", "anteater\nant\n"] {
            #expect(throws: CompactProtectionVocabulary.ValidationError.unorderedOrDuplicate) { try load(rows) }
        }
    }

    @Test func publicLoaderRejectsUnreviewedBytes() {
        #expect(throws: CompactProtectionVocabulary.ValidationError.candidateMismatch) {
            try CompactProtectionVocabulary.load(candidate: Data((header + "cat\n").utf8), notice: Data("notice".utf8))
        }
        let fake = Data(repeating: 97, count: CompactProtectionVocabulary.expectedBytes)
        #expect(throws: CompactProtectionVocabulary.ValidationError.noticeMismatch) {
            try CompactProtectionVocabulary.load(candidate: fake, notice: Data())
        }
        #if canImport(CryptoKit)
        #expect(throws: CompactProtectionVocabulary.ValidationError.candidateMismatch) {
            try CompactProtectionVocabulary.load(candidate: fake, notice: Data("notice".utf8))
        }
        #else
        #expect(throws: CompactProtectionVocabulary.ValidationError.unavailableDigest) {
            try CompactProtectionVocabulary.load(candidate: fake, notice: Data("notice".utf8))
        }
        #endif
    }
}
