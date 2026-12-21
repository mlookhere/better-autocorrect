import Foundation
import Testing
@testable import AutocorrectCore

struct SessionVocabularyTests {
    private let id = UUID()

    private func state(_ text: String?, id: UUID? = nil, after: String? = "",
                       selected: Bool = false, hasText: Bool? = nil) -> DocumentSnapshot {
        .init(id: id ?? self.id, before: text, after: after, hasSelection: selected,
              hasText: hasText ?? (text?.isEmpty == false || after?.isEmpty == false))
    }

    private func tracked(_ token: String, after: String? = "") throws -> TrackedWord {
        var word: TrackedWord?
        var prefix = "hello "
        for char in token {
            let next = prefix + String(char)
            word = try #require(TrackedWord.advance(previous: word, letter: String(char),
                from: state(prefix, after: after), to: state(next, after: after)))
            prefix = next
        }
        return try #require(word)
    }

    private func keep(_ token: String, in memory: inout SessionVocabulary) throws {
        let word = try tracked(token)
        memory.recordKeep(word, offered: .suggest(["the"]), after: state("hello " + token + " "),
                          allowsCorrection: true)
    }

    @Test func explicitKeepVetoesOnlyExactNormalizedWord() throws {
        var memory = SessionVocabulary()
        try keep("Teh", in: &memory)
        #expect(memory.count == 1)
        #expect(memory.decision(for: "teh", baseline: .replace("the")) == .preserve)
        #expect(memory.decision(for: "TEH", baseline: .suggest(["THE"])) == .preserve)
        #expect(memory.decision(for: "adn", baseline: .replace("and")) == .replace("and"))
        #expect(memory.decision(for: "hello", baseline: .preserve) == .preserve)
        try keep("teh", in: &memory)
        #expect(memory.count == 1)
    }

    @Test func rejectsUnverifiedKeepAndNoAlternative() throws {
        let word = try tracked("teh")
        var memory = SessionVocabulary()
        for invalid in [state("hello teh"), state("hello the "), state(nil),
                        state("hello teh ", selected: true), state("hello teh ", id: UUID()),
                        state("hello teh ", after: nil), state("hello teh ", hasText: false)] {
            memory.recordKeep(word, offered: .replace("the"), after: invalid, allowsCorrection: true)
            #expect(memory.count == 0)
        }
        memory.recordKeep(word, offered: .preserve, after: state("hello teh "), allowsCorrection: true)
        memory.recordKeep(word, offered: .replace("the"), after: state("hello teh "), allowsCorrection: false)
        let unknown = try tracked("teh", after: nil)
        memory.recordKeep(unknown, offered: .replace("the"), after: state("hello teh ", after: nil), allowsCorrection: true)
        #expect(memory.count == 0)
    }

    @Test func onlyVerifiedUndoProtectsOriginal() throws {
        let word = try tracked("teh")
        let edit = try #require(word.replacement(with: "the", separator: "!", at: word.snapshot))
        let corrected = state("hello the!")
        let receipt = try #require(CorrectionReceipt(word: word, edit: edit, after: corrected))
        var memory = SessionVocabulary()
        for outcome: VerifiedHostEdit.Outcome in [.notStarted, .interrupted, .completed(state("hello the!")),
                                                   .completed(state("hello teh!", id: UUID()))] {
            memory.recordUndo(receipt, at: corrected, outcome: outcome, allowsCorrection: true)
            #expect(memory.count == 0)
        }
        memory.recordUndo(receipt, at: state("hello the!x"), outcome: .completed(state("hello teh!")), allowsCorrection: true)
        #expect(memory.count == 0)
        memory.recordUndo(receipt, at: corrected, outcome: .completed(state("hello teh!")), allowsCorrection: true)
        #expect(memory.decision(for: "teh", baseline: .replace("the")) == .preserve)
        #expect(memory.decision(for: "the", baseline: .suggest(["then"])) == .suggest(["then"]))
    }

    @Test func scopeAndLifecycleClearFeedback() throws {
        var memory = SessionVocabulary()
        try keep("teh", in: &memory)
        memory.synchronize(documentID: id, allowsCorrection: true)
        #expect(memory.count == 1)
        memory.synchronize(documentID: UUID(), allowsCorrection: true)
        #expect(memory.count == 0)
        try keep("teh", in: &memory)
        memory.synchronize(documentID: id, allowsCorrection: false)
        #expect(memory.count == 0)
        try keep("teh", in: &memory)
        memory.reset()
        #expect(memory.count == 0)
    }

    @Test func boundedEvictionUsesExplicitFeedbackRecency() throws {
        var memory = SessionVocabulary()
        let tokens = (0...SessionVocabulary.capacity).map {
            "z" + String(UnicodeScalar(97 + $0 / 26)!) + String(UnicodeScalar(97 + $0 % 26)!)
        }
        for token in tokens.prefix(SessionVocabulary.capacity) { try keep(token, in: &memory) }
        #expect(memory.count == SessionVocabulary.capacity)
        try keep(tokens[0], in: &memory)
        try keep(tokens[SessionVocabulary.capacity], in: &memory)
        #expect(memory.count == SessionVocabulary.capacity)
        #expect(memory.decision(for: tokens[0], baseline: .replace("the")) == .preserve)
        #expect(memory.decision(for: tokens[1], baseline: .replace("the")) == .replace("the"))
    }

    @Test func shortAndUnsupportedTokensAreNotLearned() throws {
        var memory = SessionVocabulary()
        try keep("ab", in: &memory)
        #expect(memory.count == 0)
        for token in ["", "你好", "a.b", String(repeating: "a", count: 33)] {
            #expect(memory.decision(for: token, baseline: .suggest(["the"])) == .suggest(["the"]))
        }
    }
}
