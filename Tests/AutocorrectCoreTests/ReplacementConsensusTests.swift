import Testing
@testable import AutocorrectCore

struct ReplacementConsensusTests {
    @Test func agreementAllowsExistingAutomaticDecision() {
        #expect(ReplacementConsensus.decide(single: .replace("hello"), expanded: .replace("hello"), complete: true) == .replace("hello"))
    }
    @Test func agreementWithoutConfidenceStillDowngrades() {
        #expect(ReplacementConsensus.decide(single: .replace("hello"), expanded: .suggest(["hello","help"]), complete: true) == .suggest(["hello","help"]))
    }
    @Test func disagreementDowngradesReplacement() {
        #expect(ReplacementConsensus.decide(single: .replace("help"), expanded: .suggest(["hello","help"]), complete: true) == .suggest(["hello","help"]))
    }
    @Test func incompleteSearchNeverAuthorizesReplacement() {
        #expect(ReplacementConsensus.decide(single: .replace("hello"), expanded: .suggest(["hello"]), complete: false) == .suggest(["hello"]))
        #expect(ReplacementConsensus.decide(single: .preserve, expanded: .suggest(["hello"]), complete: false) == .preserve)
    }
    @Test func expandedSearchOnlyAddsSuggestions() {
        #expect(ReplacementConsensus.decide(single: .preserve, expanded: .suggest(["definitely"]), complete: true) == .suggest(["definitely"]))
        #expect(ReplacementConsensus.decide(single: .suggest(["help"]), expanded: .replace("hello"), complete: true) == .suggest(["hello","help"]))
    }
    @Test func displayLimitAndDeduplication() {
        #expect(ReplacementConsensus.decide(single: .suggest(["one","two"]), expanded: .suggest(["one","one","three"]), complete: true) == .suggest(["one","three"]))
    }
}
