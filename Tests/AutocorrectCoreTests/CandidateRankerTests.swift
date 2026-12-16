import Testing
@testable import AutocorrectCore

struct CandidateRankerTests {
    private func rank(_ inputs: [CandidateRanker.Input], original: String = "gey",
                      known: Bool = false, protected: Bool = false,
                      prior: Double = -10) -> CandidateRanker.Assessment {
        CandidateRanker.assess(original: original, originalIsKnown: known,
                               originalIsProtected: protected, originalLogPrior: prior, candidates: inputs)
    }

    @Test func frequentWordCanOutrankCloserRareWord() {
        let result = rank([.init(word: "hey", errorCost: 55, logPrior: -5),
                           .init(word: "get", errorCost: 100, logPrior: -2)])
        #expect(result.decision == .suggest(["get", "hey"]))
        #expect(result.marginOverOriginal == 6)
        #expect(result.marginOverRunnerUp != nil)
    }

    @Test func physicalLikelihoodBreaksEqualPriors() {
        let result = rank([.init(word: "gem", errorCost: 100, logPrior: -3),
                           .init(word: "hey", errorCost: 55, logPrior: -3)])
        #expect(result.decision == .suggest(["hey", "gem"]))
    }

    @Test func originalAndProtectedInputAbstain() {
        let candidates = [CandidateRanker.Input(word: "get", errorCost: 55, logPrior: -2)]
        #expect(rank(candidates, known: true).decision == .preserve)
        #expect(rank(candidates, protected: true).decision == .preserve)
        #expect(rank(candidates, original: "GEY").decision == .preserve)
        #expect(rank(candidates, original: "你好").decision == .preserve)
        #expect(rank(candidates, prior: -1).decision == .preserve)
    }

    @Test func tiesAreDeterministicAndNeverAutoReplace() {
        let inputs = ["get", "hey"].map { CandidateRanker.Input(word: $0, errorCost: 55, logPrior: -3) }
        let result = rank(inputs)
        #expect(result == rank(Array(inputs.reversed())))
        #expect(result.marginOverRunnerUp == 0)
        #expect(result.decision == .suggest(["get", "hey"]))
    }

    @Test func malformedInputsFailClosed() {
        let good = CandidateRanker.Input(word: "get", errorCost: 55, logPrior: -3)
        for bad in [CandidateRanker.Input(word: "get", errorCost: 55, logPrior: .nan),
                    .init(word: "hey", errorCost: 0, logPrior: -3),
                    .init(word: "gey", errorCost: 55, logPrior: -3),
                    .init(word: "HELLO", errorCost: 55, logPrior: -3), good] {
            #expect(rank([good, bad]).decision == .preserve)
        }
        #expect(rank([good], prior: .infinity).decision == .preserve)
        #expect(rank(Array(repeating: good, count: 17)).decision == .preserve)
    }
}
