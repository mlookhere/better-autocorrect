import Foundation
import Testing
@testable import AutocorrectCore

struct BigramContextTests {
    private func pack(_ rows: [String], source: String = "symspell-bigram",
                      role: String = "context") -> Data {
        let header = "{\"schema\":1,\"research_only\":true,\"role\":\"\(role)\",\"source\":\"\(source)\"}"
        return Data(([header] + rows + [""]).joined(separator: "\n").utf8)
    }

    @Test func observedContextDisambiguatesEqualPriors() throws {
        let model = try BigramContext(data: pack([
            #"["drink water","drink water",100]"#,
            #"["drink wine","drink wine",10]"#,
            #"["red wine","red wine",100]"#
        ]))
        #expect(model.observedPairCount == 3)
        #expect(model.previousWordCount == 2)
        #expect(model.count(previous: "drink", word: "water") == 100)
        #expect(model.adjustment(previous: "drink", word: "water", unigramLogPrior: -3) >
                model.adjustment(previous: "drink", word: "wine", unigramLogPrior: -3))
        #expect(model.adjustment(previous: "red", word: "wine", unigramLogPrior: -3) >
                model.adjustment(previous: "red", word: "water", unigramLogPrior: -3))
    }

    @Test func missingAndInvalidContextIsNeutral() throws {
        let model = try BigramContext(data: pack([#"["a word","a word",2]"#]))
        #expect(model.adjustment(previous: nil, word: "word", unigramLogPrior: -5) == 0)
        #expect(model.adjustment(previous: "unknown", word: "word", unigramLogPrior: -5) == 0)
        #expect(model.adjustment(previous: "a", word: "unknown", unigramLogPrior: -5) == 0)
        #expect(model.adjustment(previous: "A", word: "word", unigramLogPrior: -5) == 0)
        #expect(model.adjustment(previous: "a", word: "word", unigramLogPrior: .nan) == 0)
        #expect(model.adjustment(previous: "a", word: "word", unigramLogPrior: 1) == 0)
    }

    @Test func boundedAndOverflowSafe() throws {
        let max = UInt64.max
        let model = try BigramContext(data: pack([
            "[\"a word\",\"a word\",\(max)]",
            "[\"a other\",\"a other\",\(max)]",
            #"["a empty","a empty",0]"#
        ]))
        #expect(model.adjustment(previous: "a", word: "word", unigramLogPrior: -40) == 4)
        #expect(model.adjustment(previous: "a", word: "word", unigramLogPrior: 0) == 0)
        #expect(model.adjustment(previous: "a", word: "empty", unigramLogPrior: -5) == 0)
    }

    @Test func exactFormsAndDeterministicCounts() throws {
        let rows = [#"["a word","a word",12]"#, #"["a name","a Name",5]"#,
                    #"["a café","a café",5]"#, #"["a other","a other",3]"#]
        let a = try BigramContext(data: pack(rows))
        let b = try BigramContext(data: pack(Array(rows.reversed())))
        #expect(a.observedPairCount == 2)
        #expect(a.count(previous: "a", word: "name") == 0)
        #expect(a.adjustment(previous: "a", word: "word", unigramLogPrior: -5) ==
                b.adjustment(previous: "a", word: "word", unigramLogPrior: -5))
    }

    @Test func rejectsMalformedAndDuplicatePairs() {
        let row = #"["a word","a word",2]"#
        #expect(throws: BigramContext.ValidationError.duplicatePair) {
            try BigramContext(data: pack([row, row]))
        }
        #expect(throws: BigramContext.ValidationError.invalidSource) {
            try BigramContext(data: pack([row], role: "frequency"))
        }
        #expect(throws: BigramContext.ValidationError.invalidRow) {
            try BigramContext(data: pack([#"["a  word","a  word",2]"#]))
        }
        #expect(throws: (any Error).self) {
            try BigramContext(data: pack([#"["a word","a word",-1]"#]))
        }
        #expect(throws: BigramContext.ValidationError.empty) {
            try BigramContext(data: pack([#"["a word","A word",2]"#]))
        }
    }
}
