import Foundation

func words(_ alphabet: [Character], maxLength: Int) -> [String] {
    var result: [String] = [], level = [""]
    for _ in 1...maxLength {
        level = level.flatMap { prefix in alphabet.map { prefix + String($0) } }
        result += level
    }
    return result
}

// Independent full-matrix OSA reference; no trie pruning or weighted costs.
func distance(_ lhs: String, _ rhs: String) -> Int {
    let a = Array(lhs), b = Array(rhs)
    var d = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
    for i in 0...a.count { d[i][0] = i }
    for j in 0...b.count { d[0][j] = j }
    for i in 1...a.count {
        for j in 1...b.count {
            d[i][j] = min(d[i-1][j]+1, d[i][j-1]+1, d[i-1][j-1]+(a[i-1] == b[j-1] ? 0 : 1))
            if i > 1 && j > 1 && a[i-1] == b[j-2] && a[i-2] == b[j-1] {
                d[i][j] = min(d[i][j], d[i-2][j-2]+1)
            }
        }
    }
    return d[a.count][b.count]
}

let dictionary = words(Array("abc"), maxLength: 5)
let queries = dictionary.filter { $0.count >= 3 } + [String(repeating: "a", count: 32), "zzzz", "abcz", "zzabc"]
let one = try IndexedLexicon(entries: dictionary.map { .init(word: $0, frequency: 1) })
let two = try TwoEditLexicon(entries: dictionary.map { .init(word: $0, frequency: 1) })
var comparisons = 0, bounded = 0
for query in queries {
    let expected = Dictionary(uniqueKeysWithValues: dictionary.map { ($0, distance(query, $0)) })
    comparisons += expected.count
    let expectedOne = Set(expected.filter { $0.value == 1 }.keys)
    let expectedTwo = Set(expected.filter { (1...2).contains($0.value) }.keys)
    let a = one.lookupAll(query), b = two.lookup(query)
    precondition(a.isComplete && b.isComplete)
    precondition(a.originalIsKnown == dictionary.contains(query) && b.originalIsKnown == a.originalIsKnown)
    precondition(Set(a.candidates.map(\.entry.word)) == expectedOne)
    precondition(Set(b.matches.map(\.entry.word)) == expectedTwo)
    precondition(b.matches.count == expectedTwo.count && b.matches.allSatisfy { expected[$0.entry.word] == $0.edits })
    for (visits, matches) in [(1, 1024), (50_000, 1)] {
        let limited = two.lookup(query, maxVisited: visits, maxMatches: matches)
        let observed = Set(limited.matches.map(\.entry.word))
        precondition(limited.visitedNodes <= visits && limited.matches.count <= matches)
        precondition(observed.count == limited.matches.count && observed.isSubset(of: expectedTwo))
        if limited.isComplete { precondition(observed == expectedTwo) } else { bounded += 1 }
    }
}
print("queries=\(queries.count) dictionary=\(dictionary.count) referencePairs=\(comparisons) boundedIncomplete=\(bounded) allPassed=true")
