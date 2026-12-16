import Testing
@testable import AutocorrectCore

struct RepeatedLetterEvidenceTests {
    @Test func duplicateInsertionAndDeletion() {
        for (a,b) in [("helo","hello"), ("helllo","hello"), ("adress","address"), ("coool","cool"), ("aab","ab"), ("abb","ab")] {
            #expect(RepeatedLetterEvidence.adjustedCost(typed: a, candidate: b, baseCost: 100) == 45)
        }
    }
    @Test func unrelatedErrorsKeepTheirCost() {
        for (a,b) in [("helo","help"), ("helo","hero"), ("wrod","word"), ("abc","aabcd"), ("abc","abdc"), ("a",""), ("HELLO","HELO")] {
            #expect(RepeatedLetterEvidence.adjustedCost(typed: a, candidate: b, baseCost: 100) == 100)
        }
        #expect(RepeatedLetterEvidence.adjustedCost(typed: "helo", candidate: "hello", baseCost: 200) == 200)
    }
}
