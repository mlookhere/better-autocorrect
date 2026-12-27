import Foundation
import Testing
@testable import AutocorrectCore

struct CombinedTypingAssistanceTests {
    @Test func fullExpandedSlotsSkipNativeProviders() {
        var calls = 0
        func native() -> [String] { calls += 1; return ["receiver"] }
        let combined = LiveSuggestionPolicy.draftDecision(baseline: .preserve,
            expanded: ["receive", "receives"], token: "Receve", protected: false)
        #expect(combined == .suggest(["receive", "receives"]))
        #expect(TypingAssistance.candidates(for: "Receve", baseline: combined,
            guesses: native(), completions: native(), originalKnown: false,
            originalProtected: false) == ["Receive", "Receives"])
        #expect(calls == 0)
    }

    @Test func nativeFillsOnlyRemainingDistinctSlot() {
        var completionCalls = 0
        func completions() -> [String] { completionCalls += 1; return ["recves"] }
        let combined = LiveSuggestionPolicy.draftDecision(baseline: .preserve,
            expanded: ["receive"], token: "recve", protected: false)
        #expect(TypingAssistance.candidates(for: "recve", baseline: combined,
            guesses: ["Receive", "receiver", "receives"], completions: completions(),
            originalKnown: false, originalProtected: false) == ["receive", "receiver"])
        #expect(completionCalls == 0)
    }

    @Test func knownWordCanCompleteWithoutSpellingLookup() {
        var calls = 0
        func spell() -> [String] { calls += 1; return ["colour"] }
        let combined = LiveSuggestionPolicy.draftDecision(baseline: .suggest(["colour"]),
            expanded: spell(), token: "color", protected: true)
        #expect(combined == .preserve)
        #expect(TypingAssistance.candidates(for: "color", baseline: combined,
            guesses: spell(), completions: ["colorful", "colors"], originalKnown: true,
            originalProtected: false) == ["colorful", "colors"])
        #expect(calls == 0)
    }

    @Test func reviewedReplacementRemainsFirstAndProtectedTokenSkipsAll() {
        var calls = 0
        func lookup() -> [String] { calls += 1; return ["then"] }
        let combined = LiveSuggestionPolicy.draftDecision(baseline: .replace("the"),
            expanded: lookup(), token: "teh", protected: false)
        #expect(combined == .replace("the"))
        #expect(TypingAssistance.candidates(for: "teh", baseline: combined,
            guesses: lookup(), completions: lookup(), originalKnown: false,
            originalProtected: false) == ["the", "then"])
        #expect(calls == 1)
        #expect(TypingAssistance.candidates(for: "teh", baseline: .preserve,
            guesses: lookup(), completions: lookup(), originalKnown: false,
            originalProtected: true).isEmpty)
        #expect(calls == 1)
    }

    @Test func staleNextWordOfferCannotSurviveVerifiedUndo() throws {
        let id = UUID()
        var text = ""
        func snapshot() -> DocumentSnapshot {
            .init(id: id, before: text, after: "", hasSelection: false, hasText: !text.isEmpty)
        }
        var tracked: TrackedWord?
        for letter in "recve" {
            let before = snapshot()
            text.append(letter)
            tracked = TrackedWord.advance(previous: tracked, letter: String(letter),
                                          from: before, to: snapshot())
        }
        let word = try #require(tracked)
        let combined = LiveSuggestionPolicy.draftDecision(baseline: .preserve,
            expanded: ["receive"], token: word.token, protected: false)
        let choices = TypingAssistance.candidates(for: word.token, baseline: combined,
            guesses: ["receives"], completions: [], originalKnown: false, originalProtected: false)
        let candidate = try #require(choices.first)
        let edit = try #require(word.replacement(with: candidate, separator: " ", at: snapshot()))
        func perform(_ edit: TextEdit) -> VerifiedHostEdit.Outcome {
            VerifiedHostEdit.perform(edit, at: snapshot(), snapshot: snapshot,
                allowsCorrection: { true }, deleteBackward: { text.removeLast() }, insertText: { text += $0 })
        }
        #expect(perform(edit) == .completed(snapshot()))
        #expect(text == "receive ")
        let corrected = snapshot()
        #expect(NextWordInsertion.previousToken(at: corrected) == "receive")
        let receipt = try #require(CorrectionReceipt(word: word, edit: edit, after: corrected))
        let undo = try #require(receipt.undo(at: corrected))
        #expect(perform(undo) == .completed(snapshot()))
        #expect(text == "recve ")
        var insertions = 0
        let result = NextWordInsertion.perform("it", offered: ["it"], at: corrected,
            snapshot: snapshot, allowsCorrection: { true }, insertText: { insertions += 1; text += $0 })
        #expect(result == .notStarted)
        #expect(insertions == 0)
        #expect(text == "recve ")
    }
}
