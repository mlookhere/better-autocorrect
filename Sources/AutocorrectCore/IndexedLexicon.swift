/// Research-stage lexical index. Inputs must be reviewed lowercase ASCII entries.
/// Frequency is an ordinal/count from one calibrated source, never a sum of raw sources.
public struct IndexedLexicon: Sendable {
    public struct Entry: Equatable, Sendable {
        public let word: String
        public let frequency: UInt64

        public init(word: String, frequency: UInt64) {
            self.word = word
            self.frequency = frequency
        }
    }

    public struct Candidate: Equatable, Sendable {
        public let entry: Entry
        public let errorCost: Int
    }

    public struct Lookup: Equatable, Sendable {
        public let original: String
        public let originalIsKnown: Bool
        public let candidates: [Candidate]
        public let probes: Int
        public let totalMatches: Int
        public var isComplete: Bool { probes > 0 && candidates.count == totalMatches }
    }

    public enum ValidationError: Error, Equatable {
        case invalidWord(String)
        case duplicateWord(String)
    }

    private let entries: [String: Entry]
    private static let alphabet = Array("abcdefghijklmnopqrstuvwxyz".utf8)

    public init(entries: [Entry]) throws {
        var index: [String: Entry] = [:]
        index.reserveCapacity(entries.count)
        for entry in entries {
            guard Self.valid(entry.word) else { throw ValidationError.invalidWord(entry.word) }
            guard index.updateValue(entry, forKey: entry.word) == nil else {
                throw ValidationError.duplicateWord(entry.word)
            }
        }
        self.entries = index
    }

    public var count: Int { entries.count }

    public func contains(_ word: String) -> Bool { entries[word] != nil }

    private static func valid(_ word: String) -> Bool {
        (1...32).contains(word.utf8.count) && word.utf8.allSatisfy { (97...122).contains($0) }
    }

    /// Exact hash probes for every single insertion, deletion, substitution or adjacent
    /// transposition. Work is bounded by input length, not dictionary size.
    /// No automatic replacements are authorized by this method.
    public func lookup(_ original: String, limit: Int = 3) -> Lookup {
        search(original, limit: max(0, min(limit, 16)))
    }

    /// Complete one-edit candidate set for confidence comparison, not a UI list.
    public func lookupAll(_ original: String) -> Lookup {
        search(original, limit: nil)
    }

    private func search(_ original: String, limit: Int?) -> Lookup {
        guard Self.valid(original), limit != 0 else {
            return Lookup(original: original, originalIsKnown: contains(original), candidates: [], probes: 0, totalMatches: 0)
        }
        let bytes = Array(original.utf8)
        var seen = Set<String>()
        var matches: [Candidate] = []
        func probe(_ variant: [UInt8]) {
            guard (1...32).contains(variant.count) else { return }
            let word = String(decoding: variant, as: UTF8.self)
            guard word != original, seen.insert(word).inserted,
                  let entry = entries[word],
                  let cost = KeyboardErrorCost.cost(typed: original, candidate: word)
            else { return }
            matches.append(Candidate(entry: entry, errorCost: cost))
        }

        for i in bytes.indices {
            var variant = bytes
            variant.remove(at: i)
            probe(variant)

            variant = bytes
            for letter in Self.alphabet where letter != bytes[i] {
                variant[i] = letter
                probe(variant)
            }

            if i + 1 < bytes.count && bytes[i] != bytes[i + 1] {
                variant = bytes
                variant.swapAt(i, i + 1)
                probe(variant)
            }
        }

        if bytes.count < 32 {
            for i in 0...bytes.count {
                var variant = bytes
                variant.insert(97, at: i)
                for letter in Self.alphabet {
                    variant[i] = letter
                    probe(variant)
                }
            }
        }

        matches.sort {
            if $0.errorCost != $1.errorCost { return $0.errorCost < $1.errorCost }
            if $0.entry.frequency != $1.entry.frequency { return $0.entry.frequency > $1.entry.frequency }
            return $0.entry.word < $1.entry.word
        }
        return Lookup(original: original, originalIsKnown: contains(original),
                      candidates: limit.map { Array(matches.prefix($0)) } ?? matches,
                      probes: seen.count, totalMatches: matches.count)
    }
}
