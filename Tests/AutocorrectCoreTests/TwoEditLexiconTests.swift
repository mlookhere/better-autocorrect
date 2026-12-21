import Testing
@testable import AutocorrectCore

struct TwoEditLexiconTests {
    private func make(_ words: [String]) throws -> TwoEditLexicon {
        try TwoEditLexicon(entries: words.map { .init(word: $0, frequency: 1) })
    }

    // Independent whole-word matrix reference; no trie traversal or pruning.
    private func reference(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        var d = Array(repeating: Array(repeating: 0, count: y.count + 1), count: x.count + 1)
        for i in 0...x.count { d[i][0] = i }
        for j in 0...y.count { d[0][j] = j }
        for i in 1...x.count {
            for j in 1...y.count {
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1,
                              d[i - 1][j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
                if i > 1, j > 1, x[i - 1] == y[j - 2], x[i - 2] == y[j - 1] {
                    d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1)
                }
            }
        }
        return d[x.count][y.count]
    }

    @Test func exhaustiveSmallAlphabetMatchesReference() throws {
        var words = ["a", "b", "c"]
        var layer = words
        for _ in 2...4 {
            layer = layer.flatMap { prefix in ["a", "b", "c"].map { prefix + $0 } }
            words += layer
        }
        let trie = try make(words)
        for query in words {
            let search = trie.lookup(query)
            #expect(search.isComplete)
            #expect(search.originalIsKnown)
            let expected = Set(words.filter { (1...2).contains(reference(query, $0)) })
            #expect(Set(search.matches.map(\.entry.word)) == expected)
            for match in search.matches { #expect(match.edits == reference(query, match.entry.word)) }
        }
    }

    @Test func handlesMultipleErrorsAndPrefixWords() throws {
        let trie = try make(["definitely", "define", "definite", "a", "ab", "abc", "word", "world"])
        #expect(trie.contains("a"))
        #expect(trie.contains("abc"))
        #expect(!trie.contains("defnitly"))
        let search = trie.lookup("defnitly")
        #expect(search.isComplete)
        #expect(search.matches.contains { $0.entry.word == "definitely" && $0.edits == 2 })
        #expect(trie.lookup("wrod").matches.contains { $0.entry.word == "word" && $0.edits == 1 })
    }

    @Test func deterministicAndBounded() throws {
        let words = ["cat", "car", "cart", "cut", "dog", "dot", "coat"]
        let trie = try make(words)
        let reversed = try make(Array(words.reversed()))
        #expect(trie.lookup("cot") == reversed.lookup("cot"))
        let limited = trie.lookup("cot", maxVisited: 1)
        #expect(!limited.isComplete)
        #expect(limited.visitedNodes == 1)
        let capped = trie.lookup("cot", maxMatches: 1)
        #expect(!capped.isComplete)
        #expect(capped.matches.count == 1)
        #expect(!trie.lookup("CAT").isComplete)
        #expect(!trie.lookup("", maxVisited: 0).isComplete)
    }

    @Test func rejectsInvalidAndDuplicateEntries() {
        #expect(throws: TwoEditLexicon.ValidationError.invalidWord("Hello")) { try make(["Hello"]) }
        #expect(throws: TwoEditLexicon.ValidationError.duplicateWord("cat")) { try make(["cat", "cat"]) }
    }
}
