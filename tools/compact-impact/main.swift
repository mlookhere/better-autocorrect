import Foundation

func selfTest() {
    var impact = ProtectionImpact()
    let fixtures: [(String, String, CorrectionDecision, Bool)] = [
        ("teh", "the", .replace("the"), true),
        ("adn", "and", .replace("ant"), true),
        ("cat", "cat", .replace("cut"), true),
        ("helo", "hello", .suggest(["help", "hello"]), true),
        ("dog", "dog", .suggest(["dig"]), true),
        ("wrod", "word", .suggest(["ward", "wood", "word"]), true),
        ("cat", "cat", .preserve, true),
        ("recieve", "receive", .replace("receive"), false)
    ]
    for (typed, intended, decision, member) in fixtures {
        impact.record(.init(typed: typed, intended: intended, category: "synthetic"),
                      baseline: decision, protected: member ? .preserve : decision,
                      typedMatch: member, intendedMatch: true)
    }
    impact.validate()
    precondition(impact.cases == 8 && impact.changedDecisions == 6)
    precondition(impact.correctAutomaticSuppressed == 1 && impact.wrongErrorAutomaticPrevented == 1)
    precondition(impact.falseCleanAutomaticPrevented == 1 && impact.assistedTopTwoLost == 2)
    precondition(impact.cleanSuggestionsSuppressed == 1 && impact.baseline.finalCorrect == impact.protected.finalCorrect)
    precondition(impact.protected.automatic == 1 && impact.protected.assistedTopTwo == 1)
    print("Paired synthetic impact checks passed (8 cases)")
}

if CommandLine.arguments.count == 2 && CommandLine.arguments[1] == "--self-test" {
    selfTest()
} else {
    guard CommandLine.arguments.count == 3 else { fatalError("expected transient events and verified candidate") }
    // Linux research executable only: the workflow checks both pinned digests immediately before
    // this format-only read. Public app loading still requires CryptoKit and full notice verification.
    let candidate = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))
    let vocabulary = try CompactProtectionVocabulary(validatingFormat: candidate)
    precondition(candidate.count == CompactProtectionVocabulary.expectedBytes)
    precondition(vocabulary.count == CompactProtectionVocabulary.expectedCount)
    let raw = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
    guard raw.count <= 20 * 1024 * 1024, let text = String(data: raw, encoding: .utf8) else {
        fatalError("invalid transient cohort")
    }
    let decoder = JSONDecoder()
    let baseline = EnglishBaseline.engine()
    let categories: Set<String> = ["identity", "substitution", "transposition", "extra", "missing", "complex"]
    var total = ProtectionImpact(), groups: [String: ProtectionImpact] = [:]
    for line in text.split(separator: "\n") {
        let event = try decoder.decode(ImpactEvent.self, from: Data(line.utf8))
        precondition((3...32).contains(event.typed.utf8.count) && (1...32).contains(event.intended.utf8.count))
        precondition(event.typed.utf8.allSatisfy { (97...122).contains($0) } && event.intended.utf8.allSatisfy { (97...122).contains($0) })
        precondition(categories.contains(event.category) && (event.category == "identity") == !event.isError)
        precondition(total.cases < 100_000)
        let decision = baseline.decision(for: event.typed)
        let protected = vocabulary.decision(for: event.typed, baseline: decision)
        let typedMatch = vocabulary.contains(event.typed), intendedMatch = vocabulary.contains(event.intended)
        total.record(event, baseline: decision, protected: protected, typedMatch: typedMatch, intendedMatch: intendedMatch)
        groups[event.category, default: ProtectionImpact()].record(event, baseline: decision, protected: protected,
            typedMatch: typedMatch, intendedMatch: intendedMatch)
    }
    precondition(total.cases == 71_197 && total.errors > 0 && total.clean > 0, "unexpected frozen cohort")
    total.validate()
    for group in groups.values { group.validate() }
    precondition(groups.values.reduce(0) { $0 + $1.cases } == total.cases)
    struct Report: Encodable {
        let status = "research-only"
        let cohort = "reused-ite-participant-holdout"
        let total: ProtectionImpact
        let categories: [String: ProtectionImpact]
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    print(String(decoding: try encoder.encode(Report(total: total, categories: groups)), as: UTF8.self))
}
