import Foundation
import Testing
@testable import AutocorrectCore

struct EmpiricalErrorChannelTests {
    private func report(change: (inout [String:[String:Int]]) -> Void = { _ in },
                        countOverride: Int? = nil, revision: String = "b7a6d7fb3d2ce9f8d5bb24ec492a720636da7bd4") throws -> Data {
        let letters = "abcdefghijklmnopqrstuvwxyz".map(String.init)
        var matrix = Dictionary(uniqueKeysWithValues: letters.map { a in
            (a, Dictionary(uniqueKeysWithValues: letters.map { b in (b, a == b ? 100 : 0) }))
        })
        matrix["a"]?["o"] = 20
        change(&matrix)
        let count = countOverride ?? matrix.values.flatMap { $0.values }.reduce(0,+)
        return try JSONSerialization.data(withJSONObject: ["schema":1,"research_only":true,
            "source_revision":revision,"source_license":"CC BY 4.0","train_taps":count,
            "train_nearest_confusion":matrix])
    }

    @Test func directionalAndSmoothed() throws {
        let model = try EmpiricalErrorChannel(data: report())
        let forward = try #require(model.substitutionPenalty(observed: 111, intended: 97))
        let reverse = try #require(model.substitutionPenalty(observed: 97, intended: 111))
        #expect(forward < reverse)
        #expect(abs(forward - (log(100.5/113)-log(20.5/133))) < 1e-12)
        #expect(model.substitutionPenalty(observed: 97,intended: 97) == 0)
        #expect(model.substitutionPenalty(observed: 65,intended: 97) == nil)
    }

    @Test func weightedEditPathsAndBounds() throws {
        let model = try EmpiricalErrorChannel(data: report())
        #expect(model.editPenalty(typed: "word", candidate: "word") == 0)
        #expect(model.editPenalty(typed: "wrod", candidate: "word") == 1.4)
        #expect(model.editPenalty(typed: "", candidate: "word") == 8)
        #expect(model.editPenalty(typed: "cat", candidate: "coat") == 2)
        let cost = try #require(model.editPenalty(typed: "cot", candidate: "cat"))
        #expect(cost < 2)
        #expect(model.editPenalty(typed: "CAT", candidate: "cat") == nil)
        #expect(model.editPenalty(typed: String(repeating: "a", count: 33), candidate: "a") == nil)
    }

    @Test func malformedMatrixFailsClosed() throws {
        for data in [try report(change: { $0.removeValue(forKey: "a") }),
                     try report(change: { $0["a"]?["o"] = -1 }),
                     try report(countOverride: 1)] {
            #expect(throws: EmpiricalErrorChannel.ValidationError.invalidMatrix) {
                try EmpiricalErrorChannel(data: data)
            }
        }
        #expect(throws: EmpiricalErrorChannel.ValidationError.invalidReport) {
            try EmpiricalErrorChannel(data: report(revision: "other"))
        }
        #expect(throws: EmpiricalErrorChannel.ValidationError.invalidReport) {
            try EmpiricalErrorChannel(data: Data(repeating: 0, count: 1_048_577))
        }
    }
}
