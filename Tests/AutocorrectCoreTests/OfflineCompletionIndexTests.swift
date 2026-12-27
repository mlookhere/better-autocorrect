import Testing
@testable import AutocorrectCore

struct OfflineCompletionIndexTests {
    private let index = OfflineCompletionIndex(
        words: ["help", "hello", "helmet", "hel", "helicopter", "world", "invalid word", "zero"],
        frequencies: ["hel": 1000, "hello": 300, "help": 300, "helmet": 20, "world": 100,
                      "invalid word": 900, "zero": 0, "helicopters": 900])

    @Test func ranksByFrequencyAndStableTieBreak() {
        #expect(index.completions(for: "hel") == ["hello", "help"])
        #expect(index.completions(for: "Hel") == ["Hello", "Help"])
        #expect(index.completions(for: "hell") == ["hello"])
    }

    @Test func rejectsInvalidAndUnattestedInputs() {
        for token in ["", "h", "HEL", "hEl", "he.l", "hé", "hel1", "heli", "zero", "world", "zz", String(repeating: "h", count: 32)] {
            #expect(index.completions(for: token).isEmpty)
        }
    }

    @Test func matchesIndependentReferenceForManyPrefixes() {
        let words = Set((0..<676).map { n in
            "a" + String(UnicodeScalar(97 + n / 26)!) + String(UnicodeScalar(97 + n % 26)!)
        })
        let counts = Dictionary(uniqueKeysWithValues: words.sorted().enumerated().map { ($0.element, UInt64($0.offset % 13 + 1)) })
        let actual = OfflineCompletionIndex(words: words, frequencies: counts)
        for n in 0..<26 {
            let prefix = "a" + String(UnicodeScalar(97 + n)!)
            let expected = words.filter { $0.hasPrefix(prefix) }.sorted {
                counts[$0]! == counts[$1]! ? $0 < $1 : counts[$0]! > counts[$1]!
            }.prefix(2)
            #expect(actual.completions(for: prefix) == Array(expected))
        }
    }
}
