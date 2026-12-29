import Foundation
import Testing
@testable import AutocorrectCore

struct PrefixTypingTests {
    private let id = UUID()
    private func state(_ before: String?, after: String? = nil, selected: Bool = false,
                       id: UUID? = nil) -> DocumentSnapshot {
        .init(id: id ?? self.id, before: before, after: after,
              hasSelection: selected, hasText: before?.isEmpty == false || after?.isEmpty == false)
    }

    @Test func readsVisibleWordWithoutTrackingOrKnownSuffix() throws {
        let word = try #require(PrefixWord(at: state("existing text teh")))
        #expect(word.token == "teh")
        #expect(word.canReplace)
        #expect(word.snapshot.after == nil)
        #expect(word.replacement(with: "the", separator: " ") == TextEdit(deleteCount: 2, insert: "he "))
        #expect(PrefixWord(at: state("hello hel"))?.replacement(with: "hello", separator: " ") == TextEdit(deleteCount: 0, insert: "lo "))
        for input in ["", "hello ", "abc.com", "a@teh", "123teh", "éteh", String(repeating: "a", count: 33)] {
            #expect(PrefixWord(at: state(input)) == nil)
        }
        #expect(PrefixWord(at: state(nil)) == nil)
        #expect(PrefixWord(at: state("teh", selected: true)) == nil)
        let midword = try #require(PrefixWord(at: state("teh", after: "word")))
        #expect(!midword.canReplace)
        #expect(midword.replacement(with: "the", separator: " ") == nil)
    }

    @Test func precedingWordComesOnlyFromCurrentVisiblePrefix() {
        #expect(PrefixWord(at: state("please drive carr"))?.previousToken == "drive")
        #expect(PrefixWord(at: state("push carr"))?.previousToken == "push")
        #expect(PrefixWord(at: state("Drive carr"))?.previousToken == "Drive")
        for input in ["carr", "drive\ncarr", "drive  carr", "drive. carr", "123 carr"] {
            #expect(PrefixWord(at: state(input))?.previousToken == nil)
        }
        #expect(PrefixWord(at: state("drive carr", selected: true)) == nil)
    }

    @Test func correctionAndUndoOperateOnPrefixEvenWithUnknownSuffix() throws {
        var prefix = "existing teh"
        let hiddenSuffix = "unchanged"
        var deletions = 0
        func snapshot() -> DocumentSnapshot { state(prefix) }
        func perform(_ edit: TextEdit) -> VerifiedHostEdit.Outcome {
            PrefixEdit.perform(edit, at: snapshot(), snapshot: snapshot, allowsCorrection: { true },
                deleteBackward: { prefix.removeLast(); deletions += 1 }, insertText: { prefix += $0 })
        }
        let word = try #require(PrefixWord(at: snapshot()))
        let edit = try #require(word.replacement(with: "the", separator: " "))
        #expect(perform(edit) == .completed(snapshot()))
        #expect(prefix + hiddenSuffix == "existing the unchanged")
        #expect(deletions == 2)
        let receipt = try #require(PrefixReceipt(word: word, candidate: "the", separator: " ", after: snapshot()))
        let undo = try #require(receipt.undo(at: snapshot()))
        #expect(perform(undo) == .completed(snapshot()))
        #expect(prefix + hiddenSuffix == "existing teh unchanged")
        #expect(receipt.undo(at: snapshot()) == nil)
    }

    @Test func acceptsDelayedSnapshotsDuringBatchAndVerifiesFinalResult() throws {
        var actual = "teh"
        var observed = actual
        let word = try #require(PrefixWord(at: state(actual)))
        let edit = try #require(word.replacement(with: "the", separator: " "))
        let outcome = PrefixEdit.perform(edit, at: word.snapshot, snapshot: { state(observed) },
            allowsCorrection: { true }, deleteBackward: { actual.removeLast() },
            insertText: { actual += $0; observed = actual })
        #expect(actual == "the ")
        #expect(outcome == .completed(state("the ")))
    }

    @Test func refusesStaleAndRestrictedEditsBeforeMutation() throws {
        let word = try #require(PrefixWord(at: state("teh")))
        let edit = try #require(word.replacement(with: "the", separator: " "))
        for changed in [state("other"), state("teh", after: "suffix"), state("teh", selected: true), state("teh", id: UUID()), state(nil)] {
            #expect(PrefixEdit.perform(edit, at: word.snapshot, snapshot: { changed }, allowsCorrection: { true },
                deleteBackward: { Issue.record("unexpected delete") }, insertText: { _ in Issue.record("unexpected insert") }) == .notStarted)
        }
        #expect(PrefixEdit.perform(edit, at: word.snapshot, snapshot: { word.snapshot }, allowsCorrection: { false },
            deleteBackward: { Issue.record("unexpected delete") }, insertText: { _ in Issue.record("unexpected insert") }) == .notStarted)
    }

    @Test func unexpectedHostChangeStopsBatchWithoutRetry() throws {
        let word = try #require(PrefixWord(at: state("teh")))
        let edit = try #require(word.replacement(with: "the", separator: " "))
        var current = word.snapshot
        var deletes = 0
        let result = PrefixEdit.perform(edit, at: current, snapshot: { current }, allowsCorrection: { true },
            deleteBackward: { deletes += 1; current = state("different") },
            insertText: { _ in Issue.record("unexpected insert") })
        #expect(result == .interrupted)
        #expect(deletes == 1)
    }

    @Test func unavailableDocumentBeforeEditNeverMutates() throws {
        let word = try #require(PrefixWord(at: state("teh")))
        let edit = try #require(word.replacement(with: "the", separator: " "))
        #expect(PrefixEdit.perform(edit, at: word.snapshot, snapshot: { nil }, allowsCorrection: { true },
            deleteBackward: { Issue.record("unexpected delete") },
            insertText: { _ in Issue.record("unexpected insert") }) == .notStarted)
    }

    @Test func unavailableDocumentDuringEditStopsWithoutRetry() throws {
        let word = try #require(PrefixWord(at: state("teh")))
        let edit = try #require(word.replacement(with: "the", separator: " "))
        var current: DocumentSnapshot? = word.snapshot
        var deletions = 0
        let outcome = PrefixEdit.perform(edit, at: word.snapshot, snapshot: { current }, allowsCorrection: { true },
            deleteBackward: { deletions += 1; current = nil },
            insertText: { _ in Issue.record("unexpected insert") })
        #expect(outcome == .interrupted)
        #expect(deletions == 1)
    }

    @Test func unavailableDocumentAfterInsertionDoesNotCreateReceipt() throws {
        let word = try #require(PrefixWord(at: state("hel")))
        let edit = try #require(word.replacement(with: "hello", separator: " "))
        var current: DocumentSnapshot? = word.snapshot
        var insertions: [String] = []
        let outcome = PrefixEdit.perform(edit, at: word.snapshot, snapshot: { current }, allowsCorrection: { true },
            deleteBackward: { Issue.record("unexpected delete") },
            insertText: { insertions.append($0); current = nil })
        #expect(outcome == .interrupted)
        #expect(insertions == ["lo "])
    }

    @Test func completionAndNextWordNeverDeleteText() throws {
        var prefix = "hel"
        func snapshot() -> DocumentSnapshot { state(prefix) }
        let word = try #require(PrefixWord(at: snapshot()))
        let edit = try #require(word.replacement(with: "hello", separator: " "))
        #expect(PrefixEdit.perform(edit, at: snapshot(), snapshot: snapshot, allowsCorrection: { true },
            deleteBackward: { Issue.record("unexpected delete") }, insertText: { prefix += $0 }) == .completed(snapshot()))
        #expect(prefix == "hello ")
        prefix = "I "
        let candidate = try #require(BasicNextWords.after("I").first)
        let prediction = try #require(PrefixEdit.nextWord(candidate, offered: BasicNextWords.after("I"), at: snapshot()))
        #expect(PrefixEdit.nextWord("other", offered: BasicNextWords.after("I"), at: snapshot()) == nil)
        #expect(PrefixEdit.perform(prediction, at: snapshot(), snapshot: snapshot,
            allowsCorrection: { true }, deleteBackward: { Issue.record("unexpected delete") }, insertText: { prefix += $0 }) == .completed(snapshot()))
        #expect(prefix == "I am ")
    }
    @Test func actualBaselineDrivesAutomaticCorrectionAndTapCompletion() throws {
        let engine = EnglishBaseline.engine()
        for (input, target) in [("teh", "the"), ("adn", "and"), ("recieve", "receive"),
                                ("definately", "definitely"), ("becuase", "because"),
                                ("freind", "friend"), ("thier", "their"), ("tomorow", "tomorrow")] {
            var prefix = "existing " + input
            func snapshot() -> DocumentSnapshot { state(prefix) }
            let word = try #require(PrefixWord(at: snapshot()))
            #expect(engine.decision(for: word.token) == .replace(target))
            let edit = try #require(word.replacement(with: target, separator: " "))
            #expect(PrefixEdit.perform(edit, at: snapshot(), snapshot: snapshot, allowsCorrection: { true },
                deleteBackward: { prefix.removeLast() }, insertText: { prefix += $0 }) == .completed(snapshot()))
            #expect(prefix == "existing " + target + " ")
        }
        let word = try #require(PrefixWord(at: state("hel")))
        let candidates = TypingAssistance.candidates(for: word.token, baseline: engine.decision(for: word.token),
            guesses: [], completions: engine.prefixCompletions(for: word.token),
            originalKnown: engine.recognizes(word.token), originalProtected: false)
        #expect(candidates.contains("hello"))
        #expect(word.replacement(with: "hello", separator: " ")?.deleteCount == 0)
        #expect(engine.decision(for: "hello") == .preserve)
    }

    @Test func prefixKeepAndUndoOnlyLearnConfirmedFeedback() throws {
        let word = try #require(PrefixWord(at: state("teh")))
        var memory = SessionVocabulary()
        memory.recordPrefixKeep(word, offered: ["the"], after: state("teh ", id: UUID()), allowsCorrection: true)
        #expect(memory.count == 0)
        memory.recordPrefixKeep(word, offered: [], after: state("teh "), allowsCorrection: true)
        #expect(memory.count == 0)
        memory.recordPrefixKeep(word, offered: ["the"], after: state("teh "), allowsCorrection: true)
        #expect(memory.protects("teh"))
        memory.reset()
        let receipt = try #require(PrefixReceipt(word: word, candidate: "the", separator: " ", after: state("the ")))
        memory.recordPrefixUndo(receipt, at: state("the "), outcome: .interrupted, allowsCorrection: true)
        #expect(memory.count == 0)
        memory.recordPrefixUndo(receipt, at: state("the "), outcome: .completed(state("teh ")), allowsCorrection: true)
        #expect(memory.protects("teh"))
        #expect(memory.decision(for: "teh", baseline: .replace("the")) == .preserve)
    }

}
