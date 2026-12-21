import Foundation
import Testing
@testable import AutocorrectCore

struct VerifiedHostEditTests {
    private final class Host {
        var text = "hello teh"
        var after: String? = ""
        var id = UUID()
        var selected = false
        var allowed = true
        var deletes = 0
        var inserts: [String] = []
        var afterDelete: ((Host) -> Void)?
        var afterInsert: ((Host) -> Void)?

        func snapshot() -> DocumentSnapshot {
            .init(id: id, before: text, after: after, hasSelection: selected,
                  hasText: !text.isEmpty || after?.isEmpty == false)
        }

        func run(_ edit: TextEdit = .init(deleteCount: 3, insert: "the "),
                 at initial: DocumentSnapshot? = nil) -> VerifiedHostEdit.Outcome {
            VerifiedHostEdit.perform(edit, at: initial ?? snapshot(), snapshot: snapshot,
                allowsCorrection: { self.allowed }, deleteBackward: {
                    self.deletes += 1
                    if !self.text.isEmpty { self.text.removeLast() }
                    self.afterDelete?(self)
                }, insertText: {
                    self.inserts.append($0)
                    self.text += $0
                    self.afterInsert?(self)
                })
        }
    }

    @Test func verifiedCorrectionAndUndo() {
        let host = Host()
        #expect(host.run() == .completed(host.snapshot()))
        #expect(host.text == "hello the ")
        #expect(host.deletes == 3)
        #expect(host.inserts == ["the "])
        #expect(host.run(.init(deleteCount: 4, insert: "teh ")) == .completed(host.snapshot()))
        #expect(host.text == "hello teh ")
    }

    @Test func staleOrUnknownPreflightDoesNotMutate() {
        let host = Host()
        let initial = host.snapshot()
        host.text += "x"
        #expect(host.run(at: initial) == .notStarted)
        host.after = nil
        #expect(host.run() == .notStarted)
        host.after = ""
        host.selected = true
        #expect(host.run() == .notStarted)
        host.selected = false
        host.allowed = false
        #expect(host.run() == .notStarted)
        #expect(host.deletes == 0)
        #expect(host.inserts.isEmpty)
    }

    @Test func unexpectedDeletionStopsImmediately() {
        for mutation: (Host) -> Void in [
            { $0.text += "h" }, { $0.text = "unexpected" },
            { $0.id = UUID() }, { $0.selected = true }, { $0.after = nil },
            { $0.after = "changed" }, { $0.allowed = false }
        ] {
            let host = Host()
            host.afterDelete = mutation
            #expect(host.run() == .interrupted)
            #expect(host.deletes == 1)
            #expect(host.inserts.isEmpty)
        }
    }

    @Test func interruptionAfterSecondDeleteNeverInserts() {
        let host = Host()
        host.afterDelete = { if $0.deletes == 2 { $0.id = UUID() } }
        #expect(host.run() == .interrupted)
        #expect(host.deletes == 2)
        #expect(host.inserts.isEmpty)
    }

    @Test func unexpectedInsertionCannotBeVerified() {
        let host = Host()
        host.afterInsert = { $0.text += "!" }
        #expect(host.run() == .interrupted)
        #expect(host.deletes == 3)
        #expect(host.inserts == ["the "])
    }

    @Test func emptyDocumentTransitionAndVisibleSuffix() {
        let host = Host()
        host.text = "teh"
        #expect(host.run() == .completed(host.snapshot()))
        #expect(host.text == "the ")
        host.text = "teh"
        host.after = " next"
        #expect(host.run() == .completed(host.snapshot()))
        #expect(host.after == " next")
    }
}
