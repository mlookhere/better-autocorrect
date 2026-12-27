import Foundation

/// Research-only comparison, using identical entries and unchanged original-word guards.
struct RetrievalStudy {
    struct InvalidInput: Error {}
    struct Distribution: Encodable {
        let count: Int
        let p50: Double?
        let p95: Double?
        init(_ values: [Double]) {
            let ordered = values.sorted()
            count = ordered.count
            func percentile(_ p: Double) -> Double? {
                ordered.isEmpty ? nil : ordered[Int(ceil(Double(ordered.count) * p)) - 1]
            }
            p50 = percentile(0.5)
            p95 = percentile(0.95)
        }
    }
    struct Report: Encodable {
        let accounting: RetrievalAccounting
        let categories: [String: RetrievalAccounting]
        let oneEditBuildMicroseconds: Double
        let twoEditBuildMicroseconds: Double
        let oneEditCandidates: Distribution
        let twoEditCandidates: Distribution
        let oneEditProbes: Distribution
        let twoEditVisitedNodes: Distribution
        let oneEditMicroseconds: Distribution
        let twoEditMicroseconds: Distribution
    }
    private let one: IndexedLexicon
    private let two: TwoEditLexicon
    private let oneBuild: Double
    private let twoBuild: Double
    private let maxVisited: Int
    private let maxMatches: Int
    private var accounting = RetrievalAccounting()
    private var categories: [String: RetrievalAccounting] = [:]
    private var oneCandidates: [Double] = [], twoCandidates: [Double] = []
    private var probes: [Double] = [], nodes: [Double] = []
    private var oneTimes: [Double] = [], twoTimes: [Double] = []

    init(entries: [IndexedLexicon.Entry], maxVisited: Int = 50_000, maxMatches: Int = 1_024) throws {
        guard (1...100_000).contains(maxVisited), (1...4_096).contains(maxMatches) else { throw InvalidInput() }
        self.maxVisited = maxVisited
        self.maxMatches = maxMatches
        let clock = ContinuousClock()
        let start = clock.now
        one = try IndexedLexicon(entries: entries)
        oneBuild = Self.microseconds(start.duration(to: clock.now))
        let trieEntries = entries.map { TwoEditLexicon.Entry(word: $0.word, frequency: $0.frequency) }
        let trieStart = clock.now
        two = try TwoEditLexicon(entries: trieEntries)
        twoBuild = Self.microseconds(trieStart.duration(to: clock.now))
    }

    mutating func record(typed: String, intended: String, protected: Bool) throws {
        guard accounting.cases < 4_096, Self.valid(typed, minimum: 3), Self.valid(intended, minimum: 1) else { throw InvalidInput() }
        let clean = typed == intended
        let guarded = protected || one.contains(typed)
        if clean || guarded {
            try recordObservation(typed: typed, intended: intended, clean: clean, guarded: guarded)
            return
        }
        let clock = ContinuousClock()
        let start = clock.now
        let single = one.lookupAll(typed)
        let oneTime = Self.microseconds(start.duration(to: clock.now))
        let second = clock.now
        let multiple = two.lookup(typed, maxVisited: maxVisited, maxMatches: maxMatches)
        let twoTime = Self.microseconds(second.duration(to: clock.now))
        let singleWords = Set(single.candidates.map(\.entry.word))
        let multipleWords = Set(multiple.matches.map(\.entry.word))
        guard single.isComplete, !single.originalIsKnown, !multiple.originalIsKnown,
              singleWords.count == single.candidates.count, multipleWords.count == multiple.matches.count,
              multiple.visitedNodes <= maxVisited, multipleWords.count <= maxMatches,
              !multiple.isComplete || singleWords.isSubset(of: multipleWords)
        else { throw InvalidInput() }
        try recordObservation(typed: typed, intended: intended, clean: false, guarded: false, search: .init(
            targetKnown: one.contains(intended), distance: Self.distance(typed, intended),
            oneHit: singleWords.contains(intended), twoHit: multipleWords.contains(intended), complete: multiple.isComplete))
        oneCandidates.append(Double(singleWords.count))
        twoCandidates.append(Double(multipleWords.count))
        probes.append(Double(single.probes))
        nodes.append(Double(multiple.visitedNodes))
        oneTimes.append(oneTime)
        twoTimes.append(twoTime)
    }

    func finish() throws -> Report {
        guard accounting.cases > 0, accounting.reconciles, categoriesReconcile,
              oneTimes.count == accounting.completeSearches + accounting.incompleteSearches else { throw InvalidInput() }
        return Report(accounting: accounting, categories: categories, oneEditBuildMicroseconds: oneBuild, twoEditBuildMicroseconds: twoBuild,
            oneEditCandidates: Distribution(oneCandidates), twoEditCandidates: Distribution(twoCandidates),
            oneEditProbes: Distribution(probes), twoEditVisitedNodes: Distribution(nodes),
            oneEditMicroseconds: Distribution(oneTimes), twoEditMicroseconds: Distribution(twoTimes))
    }

    private mutating func recordObservation(typed: String, intended: String, clean: Bool, guarded: Bool,
                                            search: RetrievalAccounting.Search? = nil) throws {
        // Category is retrospective only: it cannot affect lookup or protection.
        let category = Self.category(typed, intended)
        var group = categories[category, default: RetrievalAccounting()]
        try group.record(clean: clean, guarded: guarded, search: search)
        try accounting.record(clean: clean, guarded: guarded, search: search)
        categories[category] = group
    }

    private var categoriesReconcile: Bool {
        let groups = categories.values
        return groups.allSatisfy(\.reconciles) &&
            groups.reduce(0) { $0 + $1.cases } == accounting.cases &&
            groups.reduce(0) { $0 + $1.completeSearches } == accounting.completeSearches &&
            groups.reduce(0) { $0 + $1.incompleteSearches } == accounting.incompleteSearches &&
            accounting.buckets.allSatisfy { key, total in
                groups.reduce(0) { $0 + $1.buckets[key, default: 0] } == total
            } &&
            accounting.outcomes.allSatisfy { key, total in
                groups.reduce(0) { $0 + $1.outcomes[key, default: 0] } == total
            }
    }

    /// Matches the existing ITE kind taxonomy on eligible lowercase ASCII single tokens.
    static func category(_ typed: String, _ intended: String) -> String {
        let a = Array(typed.utf8), b = Array(intended.utf8)
        if a == b { return "identity" }
        if a.count == b.count {
            let differences = a.indices.filter { a[$0] != b[$0] }
            if differences.count == 1 { return "substitution" }
            if differences.count == 2 {
                let i = differences[0], j = differences[1]
                if j == i + 1 && a[i] == b[j] && a[j] == b[i] { return "transposition" }
            }
        }
        if abs(a.count - b.count) == 1 {
            let longer = a.count > b.count ? a : b
            let shorter = a.count > b.count ? b : a
            if longer.indices.contains(where: { i in
                longer[..<i].elementsEqual(shorter.prefix(i)) &&
                longer[(i + 1)...].elementsEqual(shorter.dropFirst(i))
            }) {
                return a.count > b.count ? "extra" : "missing"
            }
        }
        return "complex"
    }

    private static func valid(_ word: String, minimum: Int) -> Bool {
        (minimum...32).contains(word.utf8.count) && word.utf8.allSatisfy { (97...122).contains($0) }
    }

    private static func microseconds(_ duration: Duration) -> Double {
        let d = duration.components
        return Double(d.seconds) * 1e6 + Double(d.attoseconds) / 1e12
    }

    /// Unweighted restricted Damerau-Levenshtein reference, separate from weighted ranking costs.
    static func distance(_ typed: String, _ intended: String) -> Int {
        let a = Array(typed.utf8), b = Array(intended.utf8)
        var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { table[i][0] = i }
        for j in 0...b.count { table[0][j] = j }
        for i in a.indices {
            for j in b.indices {
                var d = min(table[i][j+1] + 1, table[i+1][j] + 1, table[i][j] + (a[i] == b[j] ? 0 : 1))
                if i > 0, j > 0, a[i] == b[j-1], a[i-1] == b[j] {
                    d = min(d, table[i-1][j-1] + 1)
                }
                table[i+1][j+1] = d
            }
        }
        return table[a.count][b.count]
    }
}
