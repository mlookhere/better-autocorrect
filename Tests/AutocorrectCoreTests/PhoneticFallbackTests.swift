import Testing
@testable import AutocorrectCore

struct PhoneticFallbackTests {
    private func decide(_ baseline: CorrectionDecision, complete: Bool = true,
                        protected: Bool = false, policy: PhoneticFallback.Policy = .suggestionsOnly,
                        phonetic: [PhoneticFallback.Candidate] = [.init(word:"phone",score:12)]) -> CorrectionDecision {
        PhoneticFallback.decide(original:"foan",originalScore:0,baseline:baseline,
            editCandidates:[.init(word:"foam",score:7),.init(word:"loan",score:6)],
            phoneticCandidates:phonetic,complete:complete,protected:protected,policy:policy)
    }
    @Test func suggestionsNeverPromoteAndAreBounded() {
        #expect(decide(.suggest(["foam","loan"])) == .suggest(["phone","foam"]))
        #expect(decide(.preserve) == .suggest(["phone","foam"]))
        #expect(decide(.replace("foam")) == .replace("foam"))
    }
    @Test func vetoOnlyDowngradesStrongDisagreement() {
        #expect(decide(.replace("foam"),policy:.vetoExperiment) == .suggest(["phone","foam"]))
        #expect(decide(.replace("foam"),policy:.vetoExperiment,phonetic:[.init(word:"phone",score:9)]) == .replace("foam"))
    }
    @Test func protectsIntentAndIncompleteSearch() {
        #expect(decide(.replace("foam"),protected:true) == .preserve)
        #expect(decide(.replace("foam"),complete:false,policy:.vetoExperiment) == .replace("foam"))
        #expect(decide(.suggest(["foam"]),phonetic:[.init(word:"foan",score:99)]) == .suggest(["foam"]))
        #expect(decide(.suggest(["foam"]),phonetic:[.init(word:"phone",score:.nan)]) == .suggest(["foam"]))
    }
    @Test func duplicatesAndTiesAreStable() {
        let values: [PhoneticFallback.Candidate] = [.init(word:"foam",score:100),.init(word:"phone",score:8.5),.init(word:"fone",score:8.5),.init(word:"fone",score:8.5)]
        #expect(decide(.preserve,phonetic:values) == .suggest(["foam","fone"]))
        #expect(decide(.preserve,phonetic:Array(values.reversed())) == .suggest(["foam","fone"]))
    }
}
