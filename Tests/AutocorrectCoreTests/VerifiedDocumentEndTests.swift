import Foundation
import Testing
@testable import AutocorrectCore

struct VerifiedDocumentEndTests {
    private let id = UUID()
    private func state(_ before: String?, after: String? = nil, selected: Bool = false,
                       id: UUID? = nil, hasText: Bool? = nil) -> DocumentSnapshot {
        .init(id: id ?? self.id, before: before, after: after, hasSelection: selected,
              hasText: hasText ?? (before?.isEmpty == false || after?.isEmpty == false))
    }

    @Test func emptyFieldEvidenceSurvivesLiteralTypingAndVerifiedCorrection() throws {
        var tail = VerifiedDocumentEnd()
        var raw = state(nil)
        var tracked: TrackedWord?
        for letter in "teh" {
            let before = tail.observe(raw, allowed: true)
            tail.willInsert(String(letter), at: raw, allowed: true)
            raw = state((raw.before ?? "") + String(letter))
            let after = tail.observe(raw, allowed: true)
            let next = TrackedWord.advance(previous: tracked, letter: String(letter), from: before, to: after)
            tracked = try #require(next)
        }
        let word = try #require(tracked)
        let edit = try #require(word.replacement(with: "the", separator: " ", at: tail.observe(raw, allowed: true)))
        let result = VerifiedHostEdit.perform(edit, at: word.snapshot,
            snapshot: { tail.observe(raw, allowed: true) }, allowsCorrection: { true },
            deleteBackward: {
                tail.willDelete(at: raw, allowed: true)
                let next = String((raw.before ?? "").dropLast())
                raw = state(next.isEmpty ? nil : next)
            }, insertText: {
                tail.willInsert($0, at: raw, allowed: true)
                raw = state((raw.before ?? "") + $0)
            })
        #expect(raw.before == "the ")
        guard case .completed(let final) = result else { Issue.record("Correction failed"); return }
        let receipt = try #require(CorrectionReceipt(word: word, edit: edit, after: final))
        let undo = try #require(receipt.undo(at: final))
        let outcome = VerifiedHostEdit.perform(undo, at: final,
            snapshot: { tail.observe(raw, allowed: true) }, allowsCorrection: { true },
            deleteBackward: {
                tail.willDelete(at: raw, allowed: true)
                let next = String((raw.before ?? "").dropLast())
                raw = state(next.isEmpty ? nil : next)
            }, insertText: {
                tail.willInsert($0, at: raw, allowed: true)
                raw = state((raw.before ?? "") + $0)
            })
        #expect(raw.before == "teh ")
        #expect(outcome == .completed(tail.observe(raw, allowed: true)))
        // A second word can begin without needing an explicitly empty suffix again.
        let before = tail.observe(raw, allowed: true)
        tail.willInsert("h", at: raw, allowed: true)
        raw = state("teh h")
        #expect(TrackedWord.advance(previous: nil, letter: "h", from: before,
                                    to: tail.observe(raw, allowed: true)) != nil)
    }

    @Test func unknownExistingTextNeverEstablishesEnd() {
        var tail = VerifiedDocumentEnd()
        let raw = state("hello ")
        #expect(tail.observe(raw, allowed: true).after == nil)
        tail.willInsert("t", at: raw, allowed: true)
        #expect(tail.observe(state("hello t"), allowed: true).after == nil)
    }

    @Test func delayedObservationDoesNotLoseExpectedPrefix() {
        var tail = VerifiedDocumentEnd()
        let raw = state("hello ", after: "")
        tail.willInsert("t", at: raw, allowed: true)
        #expect(tail.observe(state("hello "), allowed: true).after == "")
        #expect(tail.observe(state("hello t"), allowed: true).after == "")
        #expect(tail.observe(state("hello t"), allowed: true).after == "")
    }

    @Test func changesRevokeEvidence() {
        for changed in [state("other"), state("hello", selected: true), state("hello", id: UUID()),
                        state("hello", after: "suffix"), state(nil, hasText: true), state("", hasText: true)] {
            var tail = VerifiedDocumentEnd()
            _ = tail.observe(state("hello", after: ""), allowed: true)
            #expect(tail.observe(changed, allowed: true).after == changed.after)
            #expect(tail.observe(state("hello"), allowed: true).after == nil)
        }
        var tail = VerifiedDocumentEnd()
        _ = tail.observe(state("hello", after: ""), allowed: true)
        #expect(tail.observe(state("hello"), allowed: false).after == nil)
        #expect(tail.observe(state("hello"), allowed: true).after == nil)
    }

    @Test func unexpectedOrOverlappingMutationRevokesEvidence() {
        var tail = VerifiedDocumentEnd()
        tail.willInsert("t", at: state("hello ", after: ""), allowed: true)
        #expect(tail.observe(state("hello x"), allowed: true).after == nil)
        tail.willInsert("t", at: state("hello ", after: ""), allowed: true)
        tail.willInsert("e", at: state("hello "), allowed: true)
        #expect(tail.observe(state("hello te"), allowed: true).after == nil)
    }
}
