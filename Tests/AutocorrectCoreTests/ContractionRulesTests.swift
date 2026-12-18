import Testing
@testable import AutocorrectCore

struct ContractionRulesTests {
    private let rules = ContractionRules(attestedTargets: ContractionRules.reviewedTargets)
    @Test func reviewedLowercaseContractionsAutomaticallyReplace() {
        for pair in [("dont","don't"),("doesnt","doesn't"),("couldnt","couldn't"),
                     ("youre","you're"),("theyve","they've"),("youll","you'll")] {
            #expect(rules.decision(for:pair.0) == .replace(pair.1))
        }
    }
    @Test func ambiguousAndShortFormsNeverAutomaticallyReplace() {
        for pair in [("cant","can't"),("wont","won't"),("well","we'll"),
                     ("its","it's"),("im","I'm"),("ive","I've"),("yall","y'all")] {
            #expect(rules.decision(for:pair.0) == .suggest([pair.1]))
            #expect(rules.decision(for:pair.0,originalIsKnown:true) == .preserve)
        }
    }
    @Test func originalAndProtectedVocabularyWin() {
        #expect(rules.decision(for:"dont",originalIsKnown:true) == .preserve)
        #expect(rules.decision(for:"dont",originalIsProtected:true) == .preserve)
        #expect(rules.decision(for:"Cant",originalIsProtected:true) == .preserve)
    }
    @Test func capitalizationAndNonproseAreConservative() {
        #expect(rules.decision(for:"Dont") == .suggest(["Don't"]))
        #expect(rules.decision(for:"Im") == .suggest(["I'm"]))
        for word in ["DONT","IM","dOnt","don't","don’t","dont.com","@dont","#dont","dont_","3dont","你好","", "unrelated"] {
            #expect(rules.decision(for:word) == .preserve)
        }
    }
    @Test func contextualEvidenceNeverOverridesProtection() {
        let strong = ContractionRules.ContextEvidence(originalCount: 100, targetCount: 1_000_000)
        let weak = ContractionRules.ContextEvidence(originalCount: 10_000, targetCount: 100_000)
        #expect(rules.contextualDecision(for:"dont", evidence:strong) == .replace("don't"))
        #expect(rules.contextualDecision(for:"dont", evidence:nil) == .suggest(["don't"]))
        #expect(rules.contextualDecision(for:"dont", evidence:weak) == .suggest(["don't"]))
        #expect(rules.contextualDecision(for:"dont", evidence:strong, originalIsProtected:true) == .preserve)
        #expect(rules.contextualDecision(for:"cant", evidence:strong, originalIsKnown:true) == .preserve)
        #expect(rules.contextualDecision(for:"Dont", evidence:strong) == .suggest(["Don't"]))
        #expect(rules.contextualDecision(for:"im", evidence:strong) == .suggest(["I'm"]))
    }
    @Test func attestationIsRequiredAndBounded() {
        let limited = ContractionRules(attestedTargets:["don't","doesn’t","unreviewed"])
        #expect(limited.attestedTargetCount == 1)
        #expect(limited.decision(for:"dont") == .replace("don't"))
        #expect(limited.decision(for:"doesnt") == .preserve)
    }
}
