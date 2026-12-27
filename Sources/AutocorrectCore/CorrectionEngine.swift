public enum CorrectionDecision: Equatable, Sendable {
    case preserve
    case suggest([String])
    case replace(String)
}

/// The supplied lexicon and reviewed typo pairs are deliberately separate:
/// approximate matches may suggest, but never authorize automatic replacement.
public struct CorrectionEngine: Sendable {
    private let words: Set<String>
    private let reviewedTypos: [String: String]
    private let protectedWords: Set<String>

    public init(
        words: Set<String>,
        reviewedTypos: [String: String] = [:],
        protectedWords: Set<String> = []
    ) {
        self.words = Set(words.map { $0.lowercased() })
        self.reviewedTypos = reviewedTypos
        self.protectedWords = Set(protectedWords.map { $0.lowercased() })
    }

    public func decision(for token: String) -> CorrectionDecision {
        guard (3...32).contains(token.utf8.count),
              token.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) })
        else { return .preserve }

        let normalized = token.lowercased()
        guard !words.contains(normalized), !protectedWords.contains(normalized)
        else { return .preserve }

        // Acronyms and mixed-case names/code are outside automatic correction.
        let titleCase = token == normalized.prefix(1).uppercased() + normalized.dropFirst()
        guard token == normalized || titleCase else { return .preserve }

        func formatted(_ candidate: String) -> String {
            titleCase ? candidate.prefix(1).uppercased() + candidate.dropFirst() : candidate
        }

        if let target = reviewedTypos[normalized],
           words.contains(target), target != normalized,
           target.utf8.allSatisfy({ (97...122).contains($0) }) {
            return titleCase ? .suggest([formatted(target)]) : .replace(target)
        }

        // Initial baseline: bounded one-edit suggestions from a small lexicon.
        // Replace this linear scan with an indexed provider before scaling the lexicon.
        let candidates = words.filter {
            $0.utf8.allSatisfy { (97...122).contains($0) } &&
            Self.isOneEdit(normalized, $0)
        }.sorted().prefix(3).map(formatted)

        return candidates.isEmpty ? .preserve : .suggest(candidates)
    }

    public func recognizes(_ token: String) -> Bool { words.contains(token.lowercased()) }
    public func protects(_ token: String) -> Bool { protectedWords.contains(token.lowercased()) }

    /// Literal prefix completions, never automatic correction decisions.
    /// The live bootstrap vocabulary has no calibrated frequency ranking.
    public func prefixCompletions(for token: String) -> [String] {
        guard (2...31).contains(token.utf8.count),
              token.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) })
        else { return [] }
        let normalized = token.lowercased()
        let titleCase = token == normalized.prefix(1).uppercased() + normalized.dropFirst()
        guard token == normalized || titleCase, !protectedWords.contains(normalized)
        else { return [] }
        return words.filter {
            $0.count > normalized.count && $0.utf8.count <= 32 &&
            $0.hasPrefix(normalized) && !protectedWords.contains($0) &&
            $0.utf8.allSatisfy { (97...122).contains($0) }
        }.sorted {
            $0.count == $1.count ? $0 < $1 : $0.count < $1.count
        }.prefix(2).map {
            titleCase ? $0.prefix(1).uppercased() + $0.dropFirst() : $0
        }
    }

    private static func isOneEdit(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8), b = Array(rhs.utf8)
        guard abs(a.count - b.count) <= 1, a != b else { return false }

        if a.count == b.count {
            let mismatches = a.indices.filter { a[$0] != b[$0] }
            if mismatches.count == 1 { return true }
            guard mismatches.count == 2 else { return false }
            let i = mismatches[0], j = mismatches[1]
            return j == i + 1 && a[i] == b[j] && a[j] == b[i]
        }

        let shorter = a.count < b.count ? a : b
        let longer = a.count < b.count ? b : a
        var i = 0
        while i < shorter.count && shorter[i] == longer[i] { i += 1 }
        return shorter.dropFirst(i).elementsEqual(longer.dropFirst(i + 1))
    }
}
