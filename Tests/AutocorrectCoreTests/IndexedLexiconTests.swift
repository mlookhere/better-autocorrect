import Testing
@testable import AutocorrectCore

struct IndexedLexiconTests {
    private func lexicon(_ words: [(String, UInt64)]) throws -> IndexedLexicon {
        try IndexedLexicon(entries: words.map { .init(word: $0.0, frequency: $0.1) })
    }

    @Test func weightedOrderAndFrequencyTieBreak() throws {
        let index = try lexicon([("get", 10), ("hey", 100), ("gem", 1_000)])
        let result = index.lookup("gey")
        #expect(result.original == "gey")
        #expect(!result.originalIsKnown)
        #expect(result.candidates.map(\.entry.word) == ["hey", "get", "gem"])
        #expect(result.candidates.map(\.errorCost) == [55, 55, 100])
    }

    @Test func exactOriginalRemainsSeparate() throws {
        let index = try lexicon([("cat", 3), ("car", 4), ("cut", 8)])
        let result = index.lookup("cat")
        #expect(result.originalIsKnown)
        #expect(!result.candidates.contains { $0.entry.word == "cat" })
        #expect(index.contains("cat"))
        #expect(!index.contains("Cat"))
    }

    @Test func lookupMatchesExhaustiveOneEditReference() throws {
        // Every length 1...3 string over a small alphabet, plus realistic examples.
        let alphabet = ["a", "b", "c"]
        let two = alphabet.flatMap { x in alphabet.map { x + $0 } }
        let three = two.flatMap { x in alphabet.map { x + $0 } }
        let words = alphabet + two + three + ["word", "wrod", "words", "wrd", "wird", "world"]
        let index = try lexicon(words.map { ($0, 1) })
        for query in words {
            let expected = words.filter {
                guard $0 != query, let cost = KeyboardErrorCost.cost(typed: query, candidate: $0) else { return false }
                return cost <= 100
            }.sorted {
                let a = KeyboardErrorCost.cost(typed: query, candidate: $0)!
                let b = KeyboardErrorCost.cost(typed: query, candidate: $1)!
                return a == b ? $0 < $1 : a < b
            }
            #expect(index.lookup(query, limit: 16).candidates.map(\.entry.word) == Array(expected.prefix(16)))
        }
    }

    @Test func orderIndependentAndBounded() throws {
        let words: [(String, UInt64)] = [("word", 10), ("ward", 10), ("wird", 10), ("wrod", 10)]
        let first = try lexicon(words)
        let second = try lexicon(Array(words.reversed()))
        #expect(first.lookup("wurd") == second.lookup("wurd"))
        for length in 1...32 {
            let result = first.lookup(String(repeating: "a", count: length), limit: 100)
            #expect(result.probes <= 53 * length + 25)
            #expect(result.candidates.count <= 16)
        }
        #expect(first.lookup("wurd", limit: 0).probes == 0)
        #expect(first.lookup("Wurd").probes == 0)
        #expect(first.lookup("你好").probes == 0)
        #expect(first.lookup(String(repeating: "a", count: 33)).probes == 0)
    }

    @Test func fullSearchDoesNotHideCompetitors() throws {
        let words = (97...122).map { (String(decoding: [UInt8($0), 97, 116], as: UTF8.self), UInt64(1)) }
        let index = try lexicon(words)
        let limited = index.lookup("cat", limit: 3)
        let full = index.lookupAll("cat")
        #expect(limited.totalMatches == 25)
        #expect(!limited.isComplete)
        #expect(full.isComplete)
        #expect(full.candidates.count == 25)
        #expect(full.candidates.prefix(3).map(\.entry.word) == limited.candidates.map(\.entry.word))
        #expect(!index.lookupAll("CAT").isComplete)
    }

    @Test func invalidAndDuplicateEntriesRejected() {
        #expect(throws: IndexedLexicon.ValidationError.invalidWord("Hello")) {
            try lexicon([("Hello", 1)])
        }
        #expect(throws: IndexedLexicon.ValidationError.duplicateWord("hello")) {
            try lexicon([("hello", 1), ("hello", 2)])
        }
    }
}
