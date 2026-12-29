import Foundation
import Testing
@testable import AutocorrectCore

struct NextWordInsertionTests {
    private let id = UUID()

    private func snapshot(_ before: String?, after: String? = "", selected: Bool = false,
                          hasText: Bool = true) -> DocumentSnapshot {
        .init(id: id, before: before, after: after, hasSelection: selected, hasText: hasText)
    }

    @Test func requiresKnownTrailingSpaceAndToken() {
        #expect(NextWordInsertion.previousToken(at: snapshot("I ")) == "I")
        #expect(NextWordInsertion.previousToken(at: snapshot("we like ")) == "like")
        for value in ["", " ", "like", "like  ", "like. ", "https://example.com ", "like\n", "é "] {
            #expect(NextWordInsertion.previousToken(at: snapshot(value)) == nil)
        }
        #expect(NextWordInsertion.previousToken(at: snapshot("like ", after: nil)) == nil)
        #expect(NextWordInsertion.previousToken(at: snapshot("like ", after: " existing")) == nil)
        #expect(NextWordInsertion.previousToken(at: snapshot("like ", selected: true)) == nil)
    }

    @Test func sharedContextRequiresSingleSpace() {
        #expect(NextWordInsertion.previousToken(before: "I ") == "I")
        #expect(NextWordInsertion.previousToken(before: "we like ") == "like")
        #expect(NextWordInsertion.previousToken(before: "we\nlike ") == "like")
        for value in ["", "like", "like  ", "like\n", "like\n ", "like\t", "like. ", "like\t "] {
            #expect(NextWordInsertion.previousToken(before: value) == nil)
        }
    }

    @Test func boundedContextMatchesFullSplit() {
        let histories = ["", "word ", "prefix\n", "prefix\t", String(repeating: "old ", count: 10_000)]
        let tokens = ["", "a", "want", "é", "e\u{301}", "👩‍💻", "foo-bar", String(repeating: "a", count: 32),
                      String(repeating: "a", count: 33), String(repeating: "a", count: 10_000)]
        let endings = ["", " ", "  ", "\n", "\t", "\u{00a0}"]
        func reference(_ before: String) -> String? {
            guard before.last == " " else { return nil }
            let prefix = before.dropLast()
            guard let last = prefix.last, !last.isWhitespace else { return nil }
            let token = String(prefix.split(whereSeparator: \.isWhitespace).last ?? "")
            guard (1...32).contains(token.utf8.count),
                  token.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) }) else { return nil }
            return token
        }
        for history in histories {
            for token in tokens {
                for ending in endings {
                    let input = history + token + ending
                    #expect(NextWordInsertion.previousToken(before: input) == reference(input))
                }
            }
        }
    }

    @Test func explicitInsertionVerifiesExactResult() {
        let initial = snapshot("I ")
        var state = initial
        var calls = 0
        let result = NextWordInsertion.perform("want", offered: ["want", "like"], at: initial,
            snapshot: { state }, allowsCorrection: { true }, insertText: { value in
                calls += 1
                state = snapshot("I " + value)
            })
        #expect(calls == 1)
        #expect(result == .completed(snapshot("I want ")))
    }

    @Test func staleRestrictedAndUnlistedNeverInsert() {
        let initial = snapshot("I ")
        var calls = 0
        for (candidate, current, allowed) in [
            ("want", snapshot("we "), true), ("want", initial, false),
            ("wrong", initial, true), ("want now", initial, true), ("Want", initial, true)
        ] {
            let result = NextWordInsertion.perform(candidate, offered: ["want"], at: initial,
                snapshot: { current }, allowsCorrection: { allowed }, insertText: { _ in calls += 1 })
            #expect(result == .notStarted)
        }
        #expect(calls == 0)
    }

    @Test func undisplayedThirdCandidateCannotInsert() {
        let initial = snapshot("I ")
        var calls = 0
        let result = NextWordInsertion.perform("need", offered: ["want", "like", "need"], at: initial,
            snapshot: { initial }, allowsCorrection: { true }, insertText: { _ in calls += 1 })
        #expect(result == .notStarted)
        #expect(calls == 0)
    }

    @Test func changedDocumentSelectionOrTraitsInterruptInsertion() {
        let initial = snapshot("I ")
        for kind in 0..<3 {
            var state = initial
            var allowed = true
            var calls = 0
            let result = NextWordInsertion.perform("want", offered: ["want"], at: initial,
                snapshot: { state }, allowsCorrection: { allowed }, insertText: { value in
                    calls += 1
                    state = DocumentSnapshot(id: kind == 0 ? UUID() : initial.id,
                        before: "I " + value, after: "", hasSelection: kind == 1, hasText: true)
                    allowed = kind != 2
                })
            #expect(result == .interrupted)
            #expect(calls == 1)
        }
    }

    @Test func unexpectedHostMutationIsInterruptedWithoutRetry() {
        let initial = snapshot("I ")
        var state = initial
        var calls = 0
        let result = NextWordInsertion.perform("want", offered: ["want"], at: initial,
            snapshot: { state }, allowsCorrection: { true }, insertText: { _ in
                calls += 1
                state = snapshot("I WANT ")
            })
        #expect(result == .interrupted)
        #expect(calls == 1)
    }
}
