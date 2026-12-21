/// Immutable, compact research trie. Searches a bounded optimal-string-alignment
/// neighborhood, not every possible unrestricted Damerau edit sequence.
public struct TwoEditLexicon: Sendable {
    public struct Entry: Equatable, Sendable {
        public let word: String
        public let frequency: UInt64
        public init(word: String, frequency: UInt64) {
            self.word = word
            self.frequency = frequency
        }
    }
    public struct Match: Equatable, Sendable {
        public let entry: Entry
        public let edits: Int
        public let errorCost: Int
    }
    public struct Search: Equatable, Sendable {
        public let matches: [Match]
        public let originalIsKnown: Bool
        public let visitedNodes: Int
        public let isComplete: Bool
    }
    public enum ValidationError: Error, Equatable {
        case invalidWord(String), duplicateWord(String), tooManyEntries
    }
    private struct Node: Sendable {
        var firstChild: Int32 = -1
        var nextSibling: Int32 = -1
        var terminal: Int32 = -1
        var letter: UInt8 = 0
    }
    private let nodes: [Node]
    private let entries: [Entry]
    public var count: Int { entries.count }
    public var nodeCount: Int { nodes.count }

    private static func valid(_ word: String) -> Bool {
        (1...32).contains(word.utf8.count) && word.utf8.allSatisfy { (97...122).contains($0) }
    }

    public init(entries: [Entry]) throws {
        guard entries.count <= 250_000 else { throw ValidationError.tooManyEntries }
        let sorted = entries.sorted { $0.word < $1.word }
        for (i, entry) in sorted.enumerated() {
            guard Self.valid(entry.word) else { throw ValidationError.invalidWord(entry.word) }
            if i > 0, sorted[i - 1].word == entry.word { throw ValidationError.duplicateWord(entry.word) }
        }
        var nodes = [Node()]
        var path = [0]
        var previous: [UInt8] = []
        // Reverse lexical order makes prepended sibling lists ascending.
        for i in sorted.indices.reversed() {
            let bytes = Array(sorted[i].word.utf8)
            var shared = 0
            while shared < min(bytes.count, previous.count), bytes[shared] == previous[shared] { shared += 1 }
            path.removeLast(path.count - shared - 1)
            for letter in bytes.dropFirst(shared) {
                let parent = path.last!
                let next = Int32(nodes.count)
                nodes.append(Node(nextSibling: nodes[parent].firstChild, letter: letter))
                nodes[parent].firstChild = next
                path.append(Int(next))
            }
            nodes[path.last!].terminal = Int32(i)
            previous = bytes
        }
        self.nodes = nodes
        self.entries = sorted
    }

    public func contains(_ word: String) -> Bool {
        guard Self.valid(word) else { return false }
        var node = 0
        for letter in word.utf8 {
            var child = nodes[node].firstChild
            while child >= 0, nodes[Int(child)].letter < letter { child = nodes[Int(child)].nextSibling }
            guard child >= 0, nodes[Int(child)].letter == letter else { return false }
            node = Int(child)
        }
        return nodes[node].terminal >= 0
    }

    /// A deterministic bounded DFS. An exhausted budget is explicitly incomplete.
    /// Results include one- and two-edit alternatives, never the original.
    public func lookup(_ typed: String, maxVisited: Int = 50_000, maxMatches: Int = 1_024) -> Search {
        let known = contains(typed)
        guard Self.valid(typed), maxVisited > 0, maxMatches > 0 else {
            return Search(matches: [], originalIsKnown: known, visitedNodes: 0, isComplete: false)
        }
        let query = Array(typed.utf8)
        let visitLimit = min(maxVisited, 100_000), matchLimit = min(maxMatches, 4_096)
        var visited = 0, complete = true
        var matches: [Match] = []
        func visit(_ index: Int, prior: [Int], earlier: [Int]?, priorLetter: UInt8?) {
            guard complete else { return }
            guard visited < visitLimit else { complete = false; return }
            visited += 1
            let node = nodes[index]
            var row = [prior[0] + 1]
            row.reserveCapacity(query.count + 1)
            for j in 1...query.count {
                var cost = min(row[j - 1] + 1, prior[j] + 1,
                               prior[j - 1] + (node.letter == query[j - 1] ? 0 : 1))
                if j > 1, let earlier, let priorLetter,
                   node.letter == query[j - 2], priorLetter == query[j - 1] {
                    cost = min(cost, earlier[j - 2] + 1)
                }
                row.append(cost)
            }
            if node.terminal >= 0, (1...2).contains(row[query.count]) {
                let entry = entries[Int(node.terminal)]
                if let cost = KeyboardErrorCost.cost(typed: typed, candidate: entry.word) {
                    guard matches.count < matchLimit else { complete = false; return }
                    matches.append(Match(entry: entry, edits: row[query.count], errorCost: cost))
                }
            }
            guard row.min()! <= 2 else { return }
            var child = node.firstChild
            while child >= 0, complete {
                visit(Int(child), prior: row, earlier: prior, priorLetter: node.letter)
                child = nodes[Int(child)].nextSibling
            }
        }
        let firstRow = Array(0...query.count)
        var child = nodes[0].firstChild
        while child >= 0, complete {
            visit(Int(child), prior: firstRow, earlier: nil, priorLetter: nil)
            child = nodes[Int(child)].nextSibling
        }
        matches.sort {
            if $0.errorCost != $1.errorCost { return $0.errorCost < $1.errorCost }
            if $0.entry.frequency != $1.entry.frequency { return $0.entry.frequency > $1.entry.frequency }
            return $0.entry.word < $1.entry.word
        }
        return Search(matches: matches, originalIsKnown: known, visitedNodes: visited, isComplete: complete)
    }
}
