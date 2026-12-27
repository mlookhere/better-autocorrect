import Foundation
import Testing
@testable import AutocorrectCore

struct LiveTypingObservationTests {
    private let id = UUID()
    private func state(_ before: String?, after: String? = "", selected: Bool = false,
                       id: UUID? = nil, hasText: Bool = true) -> DocumentSnapshot {
        DocumentSnapshot(id: id ?? self.id, before: before, after: after,
                         hasSelection: selected, hasText: hasText)
    }

    @Test func delayedLiteralObservationRecoversExactTracking() throws {
        let empty = state(nil, after: nil, hasText: false)
        let pending = try #require(PendingLetter(previous: nil, letter: "t", before: empty))
        #expect(pending.isWaiting(at: empty))
        #expect(pending.resolve(at: empty) == nil)
        let first = try #require(pending.resolve(at: state("t")))
        let second = try #require(PendingLetter(previous: first, letter: "e", before: first.snapshot))
        let te = try #require(second.resolve(at: state("te")))
        let third = try #require(PendingLetter(previous: te, letter: "h", before: te.snapshot))
        let teh = try #require(third.resolve(at: state("teh")))
        #expect(teh.replacement(with: "the", separator: " ", at: teh.snapshot) == TextEdit(deleteCount: 3, insert: "the "))
    }

    @Test func delayedObservationCannotAuthorizeUnknownSuffixOrChangedHost() throws {
        let start = state("hello ", after: nil)
        let pending = try #require(PendingLetter(previous: nil, letter: "t", before: start))
        for current in [state("hello t", after: "suffix"), state("hello t", after: nil, selected: true),
                        state("hello t", after: nil, id: UUID()), state("unrelated t", after: nil)] {
            #expect(!pending.isWaiting(at: current))
            #expect(pending.resolve(at: current) == nil)
        }
        let tracked = try #require(pending.resolve(at: state("hello t", after: nil)))
        #expect(tracked.replacement(with: "the", separator: " ", at: tracked.snapshot) == nil)
        #expect(PendingLetter(previous: nil, letter: "h", before: state("te")) == nil)
    }

    @Test func visiblePreviewDoesNotRequireVerifiedWordOrKnownSuffix() {
        let preview = LiveTypingPreview()
        #expect(preview.token(at: state("hello teh", after: nil)) == "teh")
        #expect(preview.token(at: state("teh")) == "teh")
        #expect(preview.token(at: state("old 👋 hel")) == "hel")
        for input in ["", "hello ", "https://teh", "test@example", "123abc", "a-b", "éabc", String(repeating: "a", count: 33)] {
            #expect(preview.token(at: state(input)) == nil)
        }
        #expect(preview.token(at: state("teh", selected: true)) == nil)
    }

    @Test func localPreviewUsesOnlyRecentKeysWhenPrefixUnavailable() {
        var preview = LiveTypingPreview()
        let unavailable = state(nil, after: nil)
        for letter in "teh" { preview.record(String(letter), at: unavailable) }
        #expect(preview.token(at: unavailable) == "teh")
        #expect(preview.token(at: state(nil, id: UUID())) == nil)
        #expect(preview.token(at: state(nil, selected: true)) == nil)
        preview.record(" ", at: unavailable)
        #expect(preview.token(at: unavailable) == nil)
        for _ in 0..<40 { preview.record("a", at: unavailable) }
        #expect(preview.token(at: unavailable) == nil)
        preview.reset()
        #expect(preview.token(at: unavailable) == nil)
    }
    @Test func visibleFallbackProducesReviewedSpellingAndCompletionWithoutNativeData() throws {
        let preview = LiveTypingPreview()
        let baseline = EnglishBaseline.engine()
        for (input, expected) in [("teh", "the"), ("hel", "help")] {
            let token = try #require(preview.token(at: state(input, after: nil)))
            let decision = LiveSuggestionPolicy.draftDecision(baseline: baseline.decision(for: token),
                expanded: [], token: token, protected: baseline.recognizes(token))
            let candidates = TypingAssistance.candidates(for: token, baseline: decision, guesses: [],
                completions: baseline.prefixCompletions(for: token), originalKnown: baseline.recognizes(token),
                originalProtected: false)
            #expect(candidates.contains(expected))
        }
    }

}
