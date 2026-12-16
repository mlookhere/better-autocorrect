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

    @Test func automaticReplacementRequiresEvidenceAndCompleteSearch() {
        let inputs = [CandidateRanker.Input(word: "hello", errorCost: 55, logPrior: -3, observedCount: 1_000_000),
                      .init(word: "help", errorCost: 100, logPrior: -8, observedCount: 100_000)]
        func decide(complete: Bool, known: Bool = false, protected: Bool = false,
                    mode: CandidateRanker.Mode = .automaticExperiment) -> CorrectionDecision {
            CandidateRanker.assess(original: "gello", originalIsKnown: known,
                originalIsProtected: protected, originalLogPrior: -12, candidates: inputs,
                completeCandidateSet: complete, mode: mode).decision
        }
        #expect(decide(complete: true) == .replace("hello"))
        #expect(decide(complete: false) == .suggest(["hello", "help"]))
        #expect(decide(complete: true, mode: .suggestionsOnly) == .suggest(["hello", "help"]))
        #expect(decide(complete: true, known: true) == .preserve)
        #expect(decide(complete: true, protected: true) == .preserve)
    }

    @Test func ambiguityRareTargetsAndMultipleErrorsStaySuggestions() {
        for inputs in [
            [CandidateRanker.Input(word: "hello", errorCost: 55, logPrior: -3, observedCount: 1_000_000),
             .init(word: "help", errorCost: 55, logPrior: -3, observedCount: 1_000_000)],
            [.init(word: "hello", errorCost: 55, logPrior: -3, observedCount: 9_999)],
            [.init(word: "hello", errorCost: 200, logPrior: -3, observedCount: 1_000_000)]
        ] {
            let decision = CandidateRanker.assess(original: "gello", originalIsKnown: false,
                originalLogPrior: -12, candidates: inputs, completeCandidateSet: true, mode: .automaticExperiment).decision
            if case .suggest = decision {} else { Issue.record("Expected suggestions, got \(decision)") }
        }
    }

    @Test func contextualEvidenceChangesRankingAndProtectsOriginal() {
        let inputs = [CandidateRanker.Input(word: "water", errorCost: 55, logPrior: -5, contextAdjustment: 4, observedCount: 50_000),
                      .init(word: "waiter", errorCost: 55, logPrior: -3, observedCount: 50_000)]
        let result = CandidateRanker.assess(original: "watre", originalIsKnown: false,
            originalLogPrior: -12, candidates: inputs, completeCandidateSet: true, mode: .automaticExperiment)
        #expect(result.decision == .replace("water"))
        let preserve = CandidateRanker.assess(original: "watre", originalIsKnown: false,
            originalLogPrior: -4, candidates: inputs, originalContextAdjustment: 4,
            completeCandidateSet: true, mode: .automaticExperiment)
        #expect(preserve.decision == .preserve)
    }

    @Test func fullRankingBeyondSixteenCandidates() {
        let inputs = (97...122).map {
            CandidateRanker.Input(word: String(decoding: [UInt8($0), 97, 116], as: UTF8.self),
                                  errorCost: 100, logPrior: -5, observedCount: 1_000)
        }
        let result = CandidateRanker.assess(original: "gatx", originalIsKnown: false,
            originalLogPrior: -12, candidates: inputs)
        #expect(result.ranked.count == 26)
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
