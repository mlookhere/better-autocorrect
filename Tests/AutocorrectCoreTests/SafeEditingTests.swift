import Foundation
import Testing
@testable import AutocorrectCore

struct SafeEditingTests {
    private let id = UUID()

    private func state(_ before: String?, after: String? = "", selected: Bool = false,
                       id: UUID? = nil, hasText: Bool? = nil) -> DocumentSnapshot {
        DocumentSnapshot(id: id ?? self.id, before: before, after: after,
                         hasSelection: selected, hasText: hasText ?? (before?.isEmpty == false || after?.isEmpty == false))
    }

    private func word(after: String? = "") throws -> TrackedWord {
        let first = try #require(TrackedWord.advance(previous: nil, letter: "t",
                                 from: state("hello ", after: after), to: state("hello t", after: after)))
        let second = try #require(TrackedWord.advance(previous: first, letter: "e",
                                  from: first.snapshot, to: state("hello te", after: after)))
        return try #require(TrackedWord.advance(previous: second, letter: "h",
                            from: second.snapshot, to: state("hello teh", after: after)))
    }

    @Test func replacesAndReversesVerifiedWord() throws {
        let tracked = try word()
        let edit = try #require(tracked.replacement(with: "the", separator: " ", at: tracked.snapshot))
        #expect(edit == TextEdit(deleteCount: 3, insert: "the "))
        let corrected = state("hello the ")
        let receipt = try #require(CorrectionReceipt(word: tracked, edit: edit, after: corrected))
        #expect(receipt.undo(at: corrected) == TextEdit(deleteCount: 4, insert: "teh "))
        #expect(receipt.undo(at: state("hello the x")) == nil)
        #expect(receipt.undo(at: state("hello the ", id: UUID())) == nil)
        #expect(receipt.undo(at: state("hello the ", selected: true)) == nil)
    }

    @Test func rejectsStaleUnknownAndMidwordContext() throws {
        let tracked = try word()
        for current in [state("hello teh", selected: true), state("hello teh", id: UUID()),
                        state("other teh"), state("hello teh", after: "word"), state(nil)] {
            #expect(tracked.replacement(with: "the", separator: " ", at: current) == nil)
        }
        for after in [nil, "suffix", ".com"] as [String?] {
            let unsafe = try word(after: after)
            #expect(unsafe.replacement(with: "the", separator: " ", at: unsafe.snapshot) == nil)
        }
    }

    @Test func neverTracksExistingWordOrIdentifier() {
        #expect(TrackedWord.advance(previous: nil, letter: "h", from: state("te"), to: state("teh")) == nil)
        #expect(TrackedWord.advance(previous: nil, letter: "t", from: state("https://"), to: state("https://t")) == nil)
        #expect(TrackedWord.advance(previous: nil, letter: "t", from: state(""), to: state("t")) != nil)
        #expect(TrackedWord.advance(previous: nil, letter: "t", from: state(""), to: state("t", id: UUID())) == nil)
    }

    @Test func emptyFieldCanExposeKnownEndOnFirstInsert() throws {
        let empty = state(nil, after: nil, hasText: false)
        let first = try #require(TrackedWord.advance(previous: nil, letter: "t",
            from: empty, to: state("t")))
        let second = try #require(TrackedWord.advance(previous: first, letter: "e",
            from: first.snapshot, to: state("te")))
        let third = try #require(TrackedWord.advance(previous: second, letter: "h",
            from: second.snapshot, to: state("teh")))
        #expect(third.replacement(with: "the", separator: " ", at: third.snapshot) ==
                TextEdit(deleteCount: 3, insert: "the "))
    }

    @Test func emptyFieldContextExceptionDoesNotApplyToExistingTextOrUnexpectedChanges() {
        for (before, after) in [
            (state("hello ", after: nil), state("hello t")),
            (state(nil, after: nil, hasText: true), state("t")),
            (state(nil, after: nil, selected: true, hasText: false), state("t")),
            (state(nil, after: nil, hasText: false), state("t", selected: true)),
            (state(nil, after: nil, hasText: false), state("t", id: UUID())),
            (state(nil, after: nil, hasText: false), state("t", after: "suffix")),
            (state("unexpected", after: nil, hasText: false), state("unexpectedt")),
            (state(nil, after: nil, hasText: false), state("other t")),
            (state("", after: "suffix", hasText: false), state("t"))
        ] {
            #expect(TrackedWord.advance(previous: nil, letter: "t", from: before, to: after) == nil)
        }
    }

    @Test func rejectsUnexpectedHostMutations() throws {
        #expect(TrackedWord.advance(previous: nil, letter: "t",
                                    from: state("hello "), to: state("different t")) == nil)
        #expect(TrackedWord.advance(previous: nil, letter: "t",
                                    from: state("hello "), to: state("t")) == nil)
        #expect(TrackedWord.advance(previous: nil, letter: "t",
                                    from: state(nil, hasText: true), to: state("t")) == nil)
        let tracked = try word()
        let edit = try #require(tracked.replacement(with: "the", separator: " ", at: tracked.snapshot))
        #expect(CorrectionReceipt(word: tracked, edit: edit, after: state("different the ")) == nil)
    }

    @Test func punctuationKeepsExactSeparatorAndUndo() throws {
        let tracked = try word()
        for separator in [",", "!", "?"] {
            let edit = try #require(tracked.replacement(with: "the", separator: separator, at: tracked.snapshot))
            #expect(edit == TextEdit(deleteCount: 3, insert: "the" + separator))
            let corrected = state("hello the" + separator)
            let receipt = try #require(CorrectionReceipt(word: tracked, edit: edit, after: corrected))
            #expect(receipt.undo(at: corrected) == TextEdit(deleteCount: 4, insert: "teh" + separator))
            #expect(receipt.undo(at: state("hello the" + separator + "x")) == nil)
        }
        for separator in [".", ":", "'", "-", "/", "\n"] {
            #expect(tracked.replacement(with: "the", separator: separator, at: tracked.snapshot) == nil)
        }
    }

    @Test func apostropheRestorationAndUndoRequireExactSnapshots() throws {
        var tracked: TrackedWord?
        var text = "hello "
        for letter in "dont" {
            let next = text + String(letter)
            tracked = try #require(TrackedWord.advance(previous: tracked, letter: String(letter),
                                    from: state(text), to: state(next)))
            text = next
        }
        let word = try #require(tracked)
        for separator in [" ", ",", "!", "?"] {
            let edit = try #require(word.replacement(with: "don't", separator: separator, at: word.snapshot))
            #expect(edit == TextEdit(deleteCount: 4, insert: "don't" + separator))
            let corrected = state("hello don't" + separator)
            let receipt = try #require(CorrectionReceipt(word: word, edit: edit, after: corrected))
            #expect(receipt.undo(at: corrected) == TextEdit(deleteCount: 6, insert: "dont" + separator))
            #expect(receipt.undo(at: state("hello don’t" + separator)) == nil)
            #expect(CorrectionReceipt(word: word, edit: edit, after: state("hello don’t" + separator)) == nil)
            #expect(receipt.undo(at: state("hello don't" + separator, selected: true)) == nil)
        }
        for candidate in ["'dont", "dont'", "do'n't", "can't", "don’t", "do n't", "don't.com", "don'1"] {
            #expect(word.replacement(with: candidate, separator: " ", at: word.snapshot) == nil)
        }
        #expect(word.replacement(with: "don't", separator: " ", at: state("hello dont", after: "more")) == nil)
        #expect(word.replacement(with: "don't", separator: " ", at: state("hello dont", selected: true)) == nil)
    }

    @Test func rejectsUnsupportedEdits() throws {
        let tracked = try word()
        for candidate in ["", "teh", "the.com", "two words", "你好"] {
            #expect(tracked.replacement(with: candidate, separator: " ", at: tracked.snapshot) == nil)
        }
        #expect(tracked.replacement(with: "the", separator: "\n", at: tracked.snapshot) == nil)
    }

    @Test func observedHostRestrictionDiscardsWordEvenWhenSnapshotIsUnchanged() throws {
        let tracked = try word()
        var pending = PendingHostCorrection(word: tracked)
        pending.synchronize(at: tracked.snapshot, allowsCorrection: true)
        #expect(pending.word == tracked)
        pending.synchronize(at: tracked.snapshot, allowsCorrection: false)
        #expect(pending.word == nil)
        pending.synchronize(at: tracked.snapshot, allowsCorrection: true)
        #expect(pending.word == nil)
    }

    @Test func observedHostRestrictionDiscardsUndoEvenWhenSnapshotIsUnchanged() throws {
        let tracked = try word()
        let edit = try #require(tracked.replacement(with: "the", separator: " ", at: tracked.snapshot))
        let corrected = state("hello the ")
        let receipt = try #require(CorrectionReceipt(word: tracked, edit: edit, after: corrected))
        var pending = PendingHostCorrection(receipt: receipt)
        pending.synchronize(at: corrected, allowsCorrection: true)
        #expect(pending.receipt?.undo(at: corrected) == TextEdit(deleteCount: 4, insert: "teh "))
        pending.synchronize(at: corrected, allowsCorrection: false)
        #expect(pending.receipt == nil)
        pending.synchronize(at: corrected, allowsCorrection: true)
        #expect(pending.receipt == nil)
    }

    @Test func pendingStateCannotReturnAfterObservedSnapshotChange() throws {
        let tracked = try word()
        let edit = try #require(tracked.replacement(with: "the", separator: " ", at: tracked.snapshot))
        let corrected = state("hello the ")
        let receipt = try #require(CorrectionReceipt(word: tracked, edit: edit, after: corrected))
        for changed in [state("hello teh", selected: true), state("hello teh", id: UUID()),
                        state("hello teh", after: "suffix")] {
            var pending = PendingHostCorrection(word: tracked)
            pending.synchronize(at: changed, allowsCorrection: true)
            pending.synchronize(at: tracked.snapshot, allowsCorrection: true)
            #expect(pending.word == nil)
        }
        for changed in [state("hello the ", selected: true), state("hello the ", id: UUID()),
                        state("hello the ", after: "suffix")] {
            var pending = PendingHostCorrection(receipt: receipt)
            pending.synchronize(at: changed, allowsCorrection: true)
            pending.synchronize(at: corrected, allowsCorrection: true)
            #expect(pending.receipt == nil)
        }
    }
}
