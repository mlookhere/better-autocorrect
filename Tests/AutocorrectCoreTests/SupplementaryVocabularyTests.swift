import Foundation
import Testing
@testable import AutocorrectCore

struct SupplementaryVocabularyTests {
    private let document = UUID()

    @Test func optInProtectsExactNormalizedInputOnly() throws {
        var vocabulary = SupplementaryVocabulary()
        #expect(vocabulary.decision(for: "teh", baseline: .replace("the")) == .replace("the"))
        let request = try #require(vocabulary.begin(documentID: document, allowsCorrection: true))
        #expect(vocabulary.state == .loading)
        #expect(vocabulary.decision(for: "teh", baseline: .replace("the")) == .replace("the"))
        #expect(vocabulary.complete(request: request, documentID: document, allowsCorrection: true,
                                    inputs: ["Teh", "TEH", "freind", "a b", "ab", "x.y", "你好"]))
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
        let old = try #require(vocabulary.begin(documentID: document, allowsCorrection: true))
        vocabulary.reset()
        #expect(!vocabulary.complete(request: old, documentID: document, allowsCorrection: true, inputs: ["teh"]))
        let new = try #require(vocabulary.begin(documentID: document, allowsCorrection: true))
        #expect(!vocabulary.complete(request: old, documentID: document, allowsCorrection: true, inputs: ["teh"]))
        #expect(vocabulary.state == .loading)
        #expect(vocabulary.complete(request: new, documentID: document, allowsCorrection: true, inputs: ["adn"]))
        #expect(vocabulary.decision(for: "teh", baseline: .replace("the")) == .replace("the"))
        #expect(vocabulary.decision(for: "adn", baseline: .replace("and")) == .preserve)
    }

    @Test func documentAndTraitChangesClearPendingAndLoadedProtection() throws {
        var vocabulary = SupplementaryVocabulary()
        #expect(vocabulary.begin(documentID: document, allowsCorrection: false) == nil)
        let request = try #require(vocabulary.begin(documentID: document, allowsCorrection: true))
        #expect(vocabulary.begin(documentID: document, allowsCorrection: true) == nil)
        #expect(!vocabulary.complete(request: request, documentID: UUID(), allowsCorrection: true, inputs: ["teh"]))
        #expect(vocabulary.state == .disabled)
        let next = try #require(vocabulary.begin(documentID: document, allowsCorrection: true))
        #expect(vocabulary.complete(request: next, documentID: document, allowsCorrection: true, inputs: ["teh"]))
        vocabulary.synchronize(documentID: document, allowsCorrection: true)
        #expect(vocabulary.count == 1)
        vocabulary.synchronize(documentID: document, allowsCorrection: false)
        #expect(vocabulary.count == 0)
        #expect(vocabulary.state == .disabled)
    }

    @Test func capsUniqueWordsAndScannedEntries() throws {
        var vocabulary = SupplementaryVocabulary()
        let request = try #require(vocabulary.begin(documentID: document, allowsCorrection: true))
        let words = (0...SupplementaryVocabulary.capacity).map { n in
            "z" + String(UnicodeScalar(97 + n / 676)!) +
            String(UnicodeScalar(97 + n / 26 % 26)!) + String(UnicodeScalar(97 + n % 26)!)
        }
        #expect(vocabulary.complete(request: request, documentID: document, allowsCorrection: true, inputs: words))
        #expect(vocabulary.count == SupplementaryVocabulary.capacity)
        #expect(vocabulary.decision(for: words.last!, baseline: .replace("the")) == .replace("the"))
        vocabulary.reset()
        let next = try #require(vocabulary.begin(documentID: document, allowsCorrection: true))
        let inputs = Array(repeating: "invalid input", count: SupplementaryVocabulary.scanLimit) + ["teh"]
        #expect(vocabulary.complete(request: next, documentID: document, allowsCorrection: true, inputs: inputs))
        #expect(vocabulary.count == 0)
    }
}
