import Foundation
import Testing
@testable import AutocorrectCore

struct FrequencyPriorTests {
    private let header = #"{"schema":1,"research_only":true,"role":"frequency","source":"symspell-unigram"}"#

    @Test func addOneSmoothingAndUnknownBucket() throws {
        let model = try FrequencyPrior(counts: ["hello": 9, "world": 2], vocabulary: ["hello", "world", "friend"])
        #expect(model.vocabularyCount == 3)
        #expect(model.observedCount == 2)
        #expect(abs(model.logPrior(for: "hello") - log(10.0 / 15.0)) < 1e-12)
        #expect(model.logPrior(for: "friend") == model.logPrior(for: "unknown"))
        #expect(model.logPrior(for: "hello") > model.logPrior(for: "world"))
    }

    @Test func handlesLargeCountsWithoutOverflow() throws {
        let a = try FrequencyPrior(counts: ["a": .max, "b": .max], vocabulary: ["a", "b"])
        #expect(a.logPrior(for: "a").isFinite)
        #expect(a.logPrior(for: "a") <= 0)
        #expect(a.logPrior(for: "c") == -40)
    }

    @Test func validatesSourceAndPreservesCase() throws {
        let body = #"["hello","hello",9]"# + "\n" + #"["alex","Alex",5]"# + "\n"
        let model = try FrequencyPrior.load(data: Data((header + "\n" + body).utf8), vocabulary: ["friend"])
        #expect(model.count(for: "hello") == 9)
        #expect(model.count(for: "alex") == 0)
        #expect(model.observedCount == 1)
        #expect(throws: FrequencyPrior.ValidationError.invalidPack) {
            try FrequencyPrior.load(data: Data((header.replacingOccurrences(of: "frequency", with: "context") + "\n" + body).utf8), vocabulary: [])
        }
    }

    @Test func rejectsDuplicatesAndInvalidVocabulary() {
        let row = #"["hello","hello",9]"# + "\n"
        #expect(throws: FrequencyPrior.ValidationError.duplicateWord("hello")) {
            try FrequencyPrior.load(data: Data((header + "\n" + row + row).utf8), vocabulary: [])
        }
        #expect(throws: FrequencyPrior.ValidationError.invalidVocabulary) {
            try FrequencyPrior(counts: ["Hello": 5], vocabulary: [])
        }
    }

    @Test func rejectsMalformedRowsAndUnterminatedPack() {
        for row in [#"["hello","hello",-1]"#, #"["hello","hello",9,"extra"]"#, ""] {
            #expect(throws: (any Error).self) {
                try FrequencyPrior.load(data: Data((header + "\n" + row + "\n").utf8), vocabulary: [])
            }
        }
        #expect(throws: FrequencyPrior.ValidationError.invalidPack) {
            try FrequencyPrior.load(data: Data((header + "\n" + #"["hello","hello",9]"#).utf8), vocabulary: [])
        }
    }
}
