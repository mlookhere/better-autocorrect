import Foundation

/// Parsed, bounded English occurrence counts. Frequency does not confer word validity.
/// Callers must verify asset provenance and hashes before loading.
public struct EnglishFrequencyEvidence: Sendable {
    public enum ValidationError: Error, Equatable {
        case invalidSize, invalidRow, unorderedOrDuplicate, inconsistentCounts
    }

    public let unigrams: [String: UInt64]
    public let context: BigramContext

    public init(unigrams: Data, bigrams: Data) throws {
        var words: [String: UInt64] = [:]
        var previousWord = ""
        for line in try Self.lines(unigrams, maximumBytes: 8 * 1024 * 1024, maximumRows: 100_000) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count == 2, Self.valid(fields[0]),
                  let count = Self.count(fields[1]) else { throw ValidationError.invalidRow }
            let word = String(fields[0])
            guard previousWord < word else { throw ValidationError.unorderedOrDuplicate }
            words[word] = count
            previousWord = word
        }

        var pairs: [String: [String: UInt64]] = [:]
        var incoming: [String: UInt64] = [:]
        var outgoing: [String: UInt64] = [:]
        var previousPair: (String, String)?
        for line in try Self.lines(bigrams, maximumBytes: 32 * 1024 * 1024, maximumRows: 300_000) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count == 3, Self.valid(fields[0]), Self.valid(fields[1]),
                  let count = Self.count(fields[2]), count >= 2
            else { throw ValidationError.invalidRow }
            let a = String(fields[0]), b = String(fields[1])
            if let previousPair, !(previousPair.0 < a || (previousPair.0 == a && previousPair.1 < b)) {
                throw ValidationError.unorderedOrDuplicate
            }
            guard let aCount = words[a], let bCount = words[b],
                  count <= aCount - outgoing[a, default: 0],
                  count <= bCount - incoming[b, default: 0]
            else { throw ValidationError.inconsistentCounts }
            outgoing[a, default: 0] += count
            incoming[b, default: 0] += count
            pairs[a, default: [:]][b] = count
            previousPair = (a, b)
        }

        self.unigrams = words
        self.context = try BigramContext(counts: pairs)
    }

    /// Construct the existing research facade using independently supplied valid words.
    /// No automatic policy promotion is performed here.
    public func candidateFacade(vocabulary: Set<String>, protection: ProtectedVocabulary,
                                contractions: ContractionRules) throws -> UnifiedCandidateFacade {
        let prior = try FrequencyPrior(counts: unigrams, vocabulary: vocabulary)
        return try UnifiedCandidateFacade(vocabulary: vocabulary, prior: prior,
            context: context, protection: protection, contractions: contractions)
    }

    /// Use attested targets and preserve valid words across the reviewed dialects.
    /// The facade remains an offline comparison until independently approved.
    public func candidateFacade(vocabulary: EnglishVocabulary,
                                contractions: ContractionRules) throws -> UnifiedCandidateFacade {
        guard vocabulary.candidates.allSatisfy({ unigrams[$0] != nil })
        else { throw ValidationError.inconsistentCounts }
        return try candidateFacade(vocabulary: vocabulary.candidates,
            protection: ProtectedVocabulary(words: vocabulary.protected), contractions: contractions)
    }

    private static func lines(_ data: Data, maximumBytes: Int, maximumRows: Int) throws -> [Substring] {
        guard !data.isEmpty, data.count <= maximumBytes,
              let text = String(data: data, encoding: .utf8), text.hasSuffix("\n")
        else { throw ValidationError.invalidSize }
        let rows = text.split(separator: "\n", omittingEmptySubsequences: false).dropLast()
        guard (1...maximumRows).contains(rows.count) else { throw ValidationError.invalidSize }
        return Array(rows)
    }

    private static func valid(_ word: Substring) -> Bool {
        (1...32).contains(word.utf8.count) && word.utf8.allSatisfy { (97...122).contains($0) }
    }

    private static func count(_ value: Substring) -> UInt64? {
        guard (1...20).contains(value.utf8.count),
              value.utf8.allSatisfy({ (48...57).contains($0) }),
              let result = UInt64(value), result > 0, String(result) == value
        else { return nil }
        return result
    }
}
