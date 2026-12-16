import Testing
@testable import AutocorrectCore

struct KeyboardErrorCostTests {
    @Test(arguments: [
        ("hello", "hello", 0),
        ("gello", "hello", 55),
        ("qello", "hello", 100),
        ("teh", "the", 70),
        ("helo", "hello", 100),
        ("helloo", "hello", 100),
        ("gellp", "hello", 110),
        ("", "abc", 300),
        ("abc", "", 300),
        ("", "", 0)
    ])
    func weightedCosts(typed: String, candidate: String, expected: Int) {
        #expect(KeyboardErrorCost.cost(typed: typed, candidate: candidate) == expected)
    }

    @Test func rejectsUnsupportedInputs() {
        for input in ["Hello", "hello!", "你好", String(repeating: "a", count: 33)] {
            #expect(KeyboardErrorCost.cost(typed: input, candidate: "hello") == nil)
            #expect(KeyboardErrorCost.cost(typed: "hello", candidate: input) == nil)
        }
    }
}
