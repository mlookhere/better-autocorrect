import Testing
@testable import AutocorrectCore

struct WordSegmentationTests {
    private func assess(_ word: String, protected: Bool = false,
                        words: Set<String> = ["a","lot","thank","you","how","are","see","sea","in","the"],
                        counts: [String:UInt64] = ["a lot":2_000_000,"thank you":2_000_000,"how are":2_000_000,"are you":2_000_000]) -> WordSegmentation.Result {
        WordSegmentation.assess(word, protected: protected, known: { words.contains($0) },
                                pairCount: { counts[$0 + " " + $1, default:0] })
    }
    @Test func reviewedAndAttestedCanReplace() {
        #expect(assess("alot").decision == .replace("a lot"))
        #expect(assess("thankyou").decision == .replace("thank you"))
        #expect(assess("howareyou").decision == .replace("how are you"))
    }
    @Test func knownAndProtectedOriginalsWin() {
        #expect(assess("alot",protected:true).decision == .preserve)
        #expect(assess("alot",words:["alot","a","lot"]).decision == .preserve)
        for word in ["Thankyou","THANKYOU","thankyou.com","thank_you","你好","a",""] {
            #expect(assess(word).decision == .preserve)
        }
    }
    @Test func genericOrWeakEvidenceOnlySuggests() {
        #expect(assess("seathe",counts:["sea the":5_000_000]).decision == .suggest(["sea the"]))
        #expect(assess("alot",counts:["a lot":99]).decision == .suggest(["a lot"]))
        #expect(assess("alot",counts:[:]).decision == .preserve)
    }
    @Test func alternativesVetoAutomaticReplacement() {
        let result = assess("inthe",words:["in","the","int","he"],counts:["in the":1_000_000,"int he":900_000])
        #expect(result.decision == .suggest(["in the","int he"]))
        #expect(result.candidates.count == 2)
    }
    @Test func boundedEnumerationAndExactLetters() {
        let word = String(repeating:"a",count:32)
        let result = assess(word,words:["a","aa"],counts:["a a":100])
        #expect(result.examined == 496)
        let actual = assess("howareyou")
        #expect(!actual.candidates.isEmpty)
        #expect(actual.candidates.allSatisfy { $0.text.replacingSpaces == "howareyou" })
        #expect(assess(word+"a").examined == 0)
    }
}
private extension String {
    var replacingSpaces: String { String(filter { $0 != " " }).lowercased() }
}
