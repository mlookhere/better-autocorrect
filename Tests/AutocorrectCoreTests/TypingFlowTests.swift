import Foundation
import Testing
@testable import AutocorrectCore

/// Compose the actual core policies and verified host mutations. The host is a
/// synthetic buffer, not UIKit; native candidates are supplied test inputs.
struct TypingFlowTests {
    private final class Host {
        let id = UUID()
        var text = ""
        let suffix: String?
        init(suffix: String? = "") { self.suffix = suffix }

        func snapshot() -> DocumentSnapshot {
            .init(id: id, before: text, after: suffix, hasSelection: false,
                  hasText: !text.isEmpty || suffix?.isEmpty == false)
        }

        func type(_ value: String) throws -> TrackedWord {
            var tracked: TrackedWord?
            for letter in value {
                let before = snapshot()
                text.append(letter)
                tracked = TrackedWord.advance(previous: tracked, letter: String(letter),
                                              from: before, to: snapshot())
            }
            return try #require(tracked)
        }

        func apply(_ edit: TextEdit) -> VerifiedHostEdit.Outcome {
            VerifiedHostEdit.perform(edit, at: snapshot(), snapshot: snapshot,
                allowsCorrection: { true }, deleteBackward: { self.text.removeLast() },
                insertText: { self.text += $0 })
        }
    }

    @Test func nativeTapAndVerifiedUndoProtectTheOriginal() throws {
        let host = Host()
        let word = try host.type("recve")
        let engine = EnglishBaseline.engine()
        let reviewed = engine.decision(for: word.token)
        #expect(reviewed == .preserve)
        let choices = TypingAssistance.candidates(for: word.token, baseline: reviewed,
            guesses: ["receive", "receives"], completions: [],
            originalKnown: false, originalProtected: false)
        #expect(choices.first == "receive")
        #expect(choices.count <= 2)
        let edit = try #require(word.replacement(with: choices[0], separator: " ", at: host.snapshot()))
        #expect(host.apply(edit) == .completed(host.snapshot()))
        #expect(host.text == "receive ")
        let corrected = host.snapshot()
        let receipt = try #require(CorrectionReceipt(word: word, edit: edit, after: corrected))
        let undo = try #require(receipt.undo(at: corrected))
        let outcome = host.apply(undo)
        #expect(outcome == .completed(host.snapshot()))
        #expect(host.text == "recve ")
        var session = SessionVocabulary()
        session.recordUndo(receipt, at: corrected, outcome: outcome, allowsCorrection: true)
        #expect(session.protects("recve"))
        #expect(TypingAssistance.candidates(for: "recve", baseline: reviewed,
            guesses: ["receive"], completions: [], originalKnown: false,
            originalProtected: session.protects("recve")).isEmpty)
        session.synchronize(documentID: UUID(), allowsCorrection: true)
        #expect(!session.protects("recve"))
    }

    @Test func unknownSuffixCanPreviewButCannotAuthorizeAnEdit() throws {
        let host = Host(suffix: nil)
        let word = try host.type("teh")
        let reviewed = EnglishBaseline.engine().decision(for: word.token)
        #expect(reviewed == .replace("the"))
        let choices = TypingAssistance.candidates(for: word.token, baseline: reviewed,
            guesses: ["ten"], completions: [], originalKnown: false, originalProtected: false)
        #expect(choices.first == "the")
        #expect(word.replacement(with: "the", separator: " ", at: host.snapshot()) == nil)
        #expect(host.text == "teh")
    }

    @Test func independentVetoesSurviveOnlyTheirAuthorizedLifecycle() throws {
        let host = Host()
        let word = try host.type("teh")
        let engine = EnglishBaseline.engine()
        var session = SessionVocabulary()
        var supplementary = SupplementaryVocabulary()
        host.text += " "
        session.recordKeep(word, offered: engine.decision(for: word.token),
            after: host.snapshot(), allowsCorrection: true)
        let requestID = supplementary.begin(documentID: host.id, allowsCorrection: true)
        let request = try #require(requestID)
        let loaded = supplementary.complete(request: request, documentID: host.id,
            allowsCorrection: true, inputs: ["adn"])
        #expect(loaded)
        func decision(_ token: String) -> CorrectionDecision {
            supplementary.decision(for: token, baseline: session.decision(for: token,
                baseline: engine.decision(for: token)))
        }
        #expect(decision("teh") == .preserve)
        #expect(decision("adn") == .preserve)
        #expect(decision("freind") == .replace("friend"))
        #expect(TypingAssistance.candidates(for: "adn", baseline: decision("adn"),
            guesses: ["and"], completions: [], originalKnown: false,
            originalProtected: supplementary.protects("adn")).isEmpty)
        supplementary.reset()
        #expect(decision("teh") == .preserve)
        #expect(decision("adn") == .replace("and"))
        let pendingID = supplementary.begin(documentID: host.id, allowsCorrection: true)
        let pending = try #require(pendingID)
        let nextDocument = UUID()
        session.synchronize(documentID: nextDocument, allowsCorrection: true)
        supplementary.synchronize(documentID: nextDocument, allowsCorrection: true)
        let stale = supplementary.complete(request: pending, documentID: nextDocument,
            allowsCorrection: true, inputs: ["adn"])
        #expect(!stale)
        #expect(decision("teh") == .replace("the"))
        #expect(decision("adn") == .replace("and"))
    }
}
