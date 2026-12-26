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
