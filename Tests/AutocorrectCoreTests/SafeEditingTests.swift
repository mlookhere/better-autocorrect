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

    @Test func rejectsUnsupportedEdits() throws {
        let tracked = try word()
        for candidate in ["", "teh", "the.com", "two words", "你好"] {
            #expect(tracked.replacement(with: candidate, separator: " ", at: tracked.snapshot) == nil)
        }
        #expect(tracked.replacement(with: "the", separator: "\n", at: tracked.snapshot) == nil)
    }
}
