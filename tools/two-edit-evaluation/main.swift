import Foundation

struct Fixture: Decodable {
    let typed: String
    let intended: String
}
struct Report: Codable {
    let pack: String
    let entries: Int
    let nodes: Int
    let loadMilliseconds: Double
    let typoCases: Int
    let oneEditHits: Int
    let twoEditHits: Int
    let completeSearches: Int
    let maximumVisitedNodes: Int
    let lookupP95Milliseconds: Double
}

enum EvaluationError: Error { case arguments, empty }

func milliseconds(_ duration: Duration) -> Double {
    let p = duration.components
    return Double(p.seconds) * 1_000 + Double(p.attoseconds) / 1e15
}

guard CommandLine.arguments.count == 3 else { throw EvaluationError.arguments }
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let pack = try ResearchLanguagePack(data: Data(contentsOf: url))
let clock = ContinuousClock()
let start = clock.now
let trie = try TwoEditLexicon(entries: pack.entries.map { .init(word: $0.word, frequency: UInt64($0.score)) })
let load = milliseconds(start.duration(to: clock.now))
let fixtures = try JSONDecoder().decode([Fixture].self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2])))
let typos = fixtures.filter { $0.typed != $0.intended }
guard !typos.isEmpty else { throw EvaluationError.empty }
var one = 0, two = 0, completed = 0, maxVisited = 0
var times: [Double] = []
for (i, fixture) in typos.enumerated() {
    let result = trie.lookup(fixture.typed)
    if result.isComplete { completed += 1 }
    maxVisited = max(maxVisited, result.visitedNodes)
    if let match = result.matches.first(where: { $0.entry.word == fixture.intended }) {
        if match.edits == 1 { one += 1 }
        two += 1
    }
    // Exercise each query twice; include bounded incomplete searches in latency.
    for _ in 0..<2 {
        let began = clock.now
        let again = trie.lookup(fixture.typed)
        times.append(milliseconds(began.duration(to: clock.now)))
        precondition(again == result, "nondeterministic search at fixture \(i)")
    }
}
times.sort()
let result = Report(pack: url.lastPathComponent, entries: trie.count, nodes: trie.nodeCount,
                    loadMilliseconds: load, typoCases: typos.count, oneEditHits: one,
                    twoEditHits: two, completeSearches: completed, maximumVisitedNodes: maxVisited,
                    lookupP95Milliseconds: times[Int(ceil(0.95 * Double(times.count))) - 1])
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
print(String(decoding: try encoder.encode(result), as: UTF8.self))
