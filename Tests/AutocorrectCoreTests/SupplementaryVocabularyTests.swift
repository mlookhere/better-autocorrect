import Foundation
import Testing
@testable import AutocorrectCore

struct SupplementaryVocabularyTests {
    private let document = UUID()

    @Test func optInProtectsExactNormalizedInputOnly() throws {
        var vocabulary = SupplementaryVocabulary()
        #expect(vocabulary.decision(for: "teh", baseline: .replace("the")) == .replace("the"))
        let requestID = vocabulary.begin(documentID: document, allowsCorrection: true)
        let request = try #require(requestID)
        #expect(vocabulary.state == .loading)
        #expect(vocabulary.decision(for: "teh", baseline: .replace("the")) == .replace("the"))
        let mutation8 = vocabulary.complete(request: request, documentID: document, allowsCorrection: true,
                                    inputs: ["Teh", "TEH", "freind", "a b", "ab", "x.y", "你好"])
        #expect(mutation8)
        #expect(vocabulary.state == .enabled)
        #expect(vocabulary.count == 2)
        #expect(vocabulary.decision(for: "teh", baseline: .replace("the")) == .preserve)
        #expect(vocabulary.decision(for: "FREIND", baseline: .suggest(["friend"])) == .preserve)
        #expect(vocabulary.decision(for: "adn", baseline: .replace("and")) == .replace("and"))
        #expect(vocabulary.decision(for: "a b", baseline: .suggest(["ab"])) == .suggest(["ab"]))
        #expect(vocabulary.decision(for: "unknown", baseline: .preserve) == .preserve)
    }

    @Test func staleCompletionCannotReenableOrReplaceNewRequest() throws {
        var vocabulary = SupplementaryVocabulary()
        let oldID = vocabulary.begin(documentID: document, allowsCorrection: true)
        let old = try #require(oldID)
        vocabulary.reset()
        let mutation9 = vocabulary.complete(request: old, documentID: document, allowsCorrection: true, inputs: ["teh"])
        #expect(!mutation9)
        let newID = vocabulary.begin(documentID: document, allowsCorrection: true)
        let new = try #require(newID)
        let mutation10 = vocabulary.complete(request: old, documentID: document, allowsCorrection: true, inputs: ["teh"])
        #expect(!mutation10)
        #expect(vocabulary.state == .loading)
        let mutation11 = vocabulary.complete(request: new, documentID: document, allowsCorrection: true, inputs: ["adn"])
        #expect(mutation11)
        #expect(vocabulary.decision(for: "teh", baseline: .replace("the")) == .replace("the"))
        #expect(vocabulary.decision(for: "adn", baseline: .replace("and")) == .preserve)
    }

    @Test func documentAndTraitChangesClearPendingAndLoadedProtection() throws {
        var vocabulary = SupplementaryVocabulary()
        let mutation12 = vocabulary.begin(documentID: document, allowsCorrection: false)
        #expect(mutation12 == nil)
        let requestID = vocabulary.begin(documentID: document, allowsCorrection: true)
        let request = try #require(requestID)
        let mutation13 = vocabulary.begin(documentID: document, allowsCorrection: true)
        #expect(mutation13 == nil)
        let mutation14 = vocabulary.complete(request: request, documentID: UUID(), allowsCorrection: true, inputs: ["teh"])
        #expect(!mutation14)
        #expect(vocabulary.state == .disabled)
        let nextID = vocabulary.begin(documentID: document, allowsCorrection: true)
        let next = try #require(nextID)
        let mutation15 = vocabulary.complete(request: next, documentID: document, allowsCorrection: true, inputs: ["teh"])
        #expect(mutation15)
        vocabulary.synchronize(documentID: document, allowsCorrection: true)
        #expect(vocabulary.count == 1)
        vocabulary.synchronize(documentID: document, allowsCorrection: false)
        #expect(vocabulary.count == 0)
        #expect(vocabulary.state == .disabled)
    }

    @Test func capsUniqueWordsAndScannedEntries() throws {
        var vocabulary = SupplementaryVocabulary()
        let requestID = vocabulary.begin(documentID: document, allowsCorrection: true)
        let request = try #require(requestID)
        let words = (0...SupplementaryVocabulary.capacity).map { n in
            "z" + String(UnicodeScalar(97 + n / 676)!) +
            String(UnicodeScalar(97 + n / 26 % 26)!) + String(UnicodeScalar(97 + n % 26)!)
        }
        let mutation16 = vocabulary.complete(request: request, documentID: document, allowsCorrection: true, inputs: words)
        #expect(mutation16)
        #expect(vocabulary.count == SupplementaryVocabulary.capacity)
        #expect(vocabulary.decision(for: words.last!, baseline: .replace("the")) == .replace("the"))
        vocabulary.reset()
        let nextID = vocabulary.begin(documentID: document, allowsCorrection: true)
        let next = try #require(nextID)
        let inputs = Array(repeating: "invalid input", count: SupplementaryVocabulary.scanLimit) + ["teh"]
        let mutation17 = vocabulary.complete(request: next, documentID: document, allowsCorrection: true, inputs: inputs)
        #expect(mutation17)
        #expect(vocabulary.count == 0)
    }
}
