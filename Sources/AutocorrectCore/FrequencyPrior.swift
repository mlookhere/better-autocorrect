import Foundation

/// Add-one smoothed research prior on one occurrence-count source.
/// AOSP ordinal scores are deliberately not accepted as counts by the pack loader.
public struct FrequencyPrior: Sendable {
    public enum ValidationError: Error, Equatable {
        case invalidVocabulary, invalidPack, duplicateWord(String)
    }

    private let counts: [String: UInt64]
    private let logTotal: Double
    public let vocabularyCount: Int
    public var observedCount: Int { counts.count }

    private static func valid(_ word: String) -> Bool {
        (1...32).contains(word.utf8.count) && word.utf8.allSatisfy { (97...122).contains($0) }
    }

    public init(counts: [String: UInt64], vocabulary: Set<String>) throws {
        let support = vocabulary.union(counts.keys)
        guard !support.isEmpty, support.count <= 250_000,
              support.allSatisfy(Self.valid) else { throw ValidationError.invalidVocabulary }
        self.counts = counts
        vocabularyCount = support.count
        // One additional bucket for all out-of-vocabulary observations.
        // Sorted accumulation is deterministic; Double avoids UInt64 sum overflow.
        let total = counts.keys.sorted().reduce(Double(support.count + 1)) {
            $0 + Double(counts[$1, default: 0])
        }
        logTotal = log(total)
    }

    public func count(for word: String) -> UInt64 { counts[word, default: 0] }

    public func logPrior(for word: String) -> Double {
        // Match ranker's bounded score contract. Floor is a numerical policy,
        // not a claim that the resulting scores form an exact distribution.
        max(-40, log1p(Double(count(for: word))) - logTotal)
    }

    private struct Header: Decodable {
        let schema: Int
        let research_only: Bool
        let role: String
        let source: String
    }

    private struct Row: Decodable {
        let key: String
        let surface: String
        let count: UInt64
        init(from decoder: any Decoder) throws {
            var fields = try decoder.unkeyedContainer()
            key = try fields.decode(String.self)
            surface = try fields.decode(String.self)
            count = try fields.decode(UInt64.self)
            guard fields.isAtEnd else { throw ValidationError.invalidPack }
        }
    }

    /// Accepts only the versioned SymSpell unigram auxiliary pack.
    /// Unsupported or case-variant rows are not promoted into lowercase vocabulary.
    public static func load(data: Data, vocabulary: Set<String>) throws -> Self {
        guard !data.isEmpty, data.count <= 64 * 1024 * 1024,
              let text = String(data: data, encoding: .utf8), text.hasSuffix("\n")
        else { throw ValidationError.invalidPack }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard (3...250_002).contains(lines.count), let first = lines.first else {
            throw ValidationError.invalidPack
        }
        let decoder = JSONDecoder()
        let header = try decoder.decode(Header.self, from: Data(first.utf8))
        guard header.schema == 1, header.research_only,
              header.role == "frequency", header.source == "symspell-unigram"
        else { throw ValidationError.invalidPack }
        var counts: [String: UInt64] = [:]
        for line in lines.dropFirst().dropLast() {
            let row = try decoder.decode(Row.self, from: Data(line.utf8))
            guard row.key == row.surface, valid(row.key) else { continue }
            guard counts.updateValue(row.count, forKey: row.key) == nil else {
                throw ValidationError.duplicateWord(row.key)
            }
        }
        guard !counts.isEmpty else { throw ValidationError.invalidPack }
        return try Self(counts: counts, vocabulary: vocabulary)
    }
}
