import Testing
@testable import AutocorrectCore

struct PracticeComparisonTests {
    @Test func demoIsDeterministicAndBaselineUnchanged() throws {
        let demo = try PracticeComparison.makeFacade()
        let baseline = EnglishBaseline.engine()
        for token in ["teh", "adn", "dont", "thankyou", "cat", "CAT", "github", "你好", "teh.com"] {
            let assessment = demo.assess(token)
            #expect(assessment.baseline == baseline.decision(for: token))
            #expect(assessment == demo.assess(token))
        }
        #expect(demo.assess("teh").candidateTexts.contains("the"))
    }

    @Test func structuralExamplesAreSuggestions() throws {
        let demo = try PracticeComparison.makeFacade()
        for (token, expected) in [("dont", "don't"), ("thankyou", "thank you"), ("donot", "do not")] {
            let result = demo.assess(token)
            if case .suggest(let alternatives) = result.research {
                #expect(alternatives.contains(expected))
                #expect(alternatives.count <= 2)
            } else { Issue.record("Expected structural suggestion") }
        }
    }

    @Test func guardsRemainConservative() throws {
        let demo = try PracticeComparison.makeFacade()
        for token in ["cat", "CAT", "github", "async", "teh.com", "你好", ""] {
            #expect(demo.assess(token).research == .preserve)
        }
        #expect(demo.assess("teh", keep: true).research == .preserve)
        #expect(demo.assess("teh", keep: true).baseline == .replace("the"))
    }
}
