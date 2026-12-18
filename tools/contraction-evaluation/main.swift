import Foundation

struct Fixture: Decodable {
    let id: Int
    let category: String
    let typed: String
    let intended: String
    let protect: Bool
    let previous: String?
}
struct Input: Decodable {
    let attested: Set<String>
    let known: Set<String>
    let protected: Set<String>
    let fixtures: [Fixture]
    let contextCounts: [String: UInt64]
    let requestedContextPairs: Int
}
struct Metrics: Encodable {
    var cases = 0, errors = 0, clean = 0, replacements = 0, correct = 0
    var wrong = 0, falseClean = 0, assisted = 0, cleanSuggestions = 0
    var guardedErrors = 0
}
struct Report: Encodable {
    let policy: String
    let observedContextPairs: Int
    let requestedContextPairs: Int
    let reviewedTargets: Int
    let attestedTargets: Int
    let missingTargets: [String]
    let knownOrProtectedReviewedForms: Int
    let total: Metrics
    let categories: [String: Metrics]
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys,.prettyPrinted]
if CommandLine.arguments.count == 2 && CommandLine.arguments[1] == "--targets" {
    print(String(decoding: try encoder.encode(ContractionRules.reviewedTargets.sorted()), as: UTF8.self))
} else {
    guard CommandLine.arguments.count == 2 || (CommandLine.arguments.count == 3 && CommandLine.arguments[2] == "--context") else { fatalError("expected fixture snapshot") }
    let contextual = CommandLine.arguments.count == 3
    let input = try JSONDecoder().decode(Input.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
    precondition(!input.fixtures.isEmpty && Set(input.fixtures.map(\.id)).count == input.fixtures.count)
    let rules = ContractionRules(attestedTargets: input.attested)
    func record(_ fixture: Fixture, _ metrics: inout Metrics) {
        let known = input.known.contains(fixture.typed.lowercased())
        let protected = fixture.protect || input.protected.contains(fixture.typed.lowercased())
        let error = fixture.typed != fixture.intended
        metrics.cases += 1
        if error { metrics.errors += 1 } else { metrics.clean += 1 }
        if error && (known || protected) { metrics.guardedErrors += 1 }
        let baseline = rules.decision(for: fixture.typed, originalIsKnown: known, originalIsProtected: protected)
        var evidence: ContractionRules.ContextEvidence?
        if let previous = fixture.previous, case .replace(let target) = baseline {
            let originalKey = previous + " " + fixture.typed
            let targetKey = previous + " " + target
            if let count = input.contextCounts[targetKey] {
                evidence = .init(originalCount: input.contextCounts[originalKey, default: 0], targetCount: count)
            }
        }
        let decision = contextual ? rules.contextualDecision(for: fixture.typed, evidence: evidence,
                                    originalIsKnown: known, originalIsProtected: protected) : baseline
        switch decision {
        case .replace(let word):
            metrics.replacements += 1
            if error && word == fixture.intended { metrics.correct += 1; metrics.assisted += 1 }
            else { metrics.wrong += 1; if !error { metrics.falseClean += 1 } }
        case .suggest(let words):
            if error && words.prefix(2).contains(fixture.intended) { metrics.assisted += 1 }
            if !error { metrics.cleanSuggestions += 1 }
        case .preserve: break
        }
    }
    var total = Metrics(), categories: [String:Metrics] = [:]
    for fixture in input.fixtures {
        record(fixture,&total)
        record(fixture,&categories[fixture.category,default:Metrics()])
    }
    let reviewed = ContractionRules.reviewedTargets
    let originals = Set(reviewed.map { $0.replacingOccurrences(of:"'",with:"") })
    let report = Report(policy: contextual ? "contextGated" : "baseline", observedContextPairs: input.contextCounts.count,
        requestedContextPairs: input.requestedContextPairs, reviewedTargets:reviewed.count,attestedTargets:rules.attestedTargetCount,
        missingTargets:reviewed.subtracting(input.attested).sorted(),
        knownOrProtectedReviewedForms:originals.intersection(input.known.union(input.protected)).count,
        total:total,categories:categories)
    print(String(decoding: try encoder.encode(report),as:UTF8.self))
}
