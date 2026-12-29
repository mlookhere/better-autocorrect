import Foundation

/// Research-only positive context evidence from a pruned bigram count source.
/// Missing pairs are neutral, not evidence that a word is incorrect.
public struct BigramContext: Sendable {
    public enum ValidationError: Error, Equatable {
        case invalidPack, invalidSource, invalidRow, duplicatePair, empty
    }

    private struct History: Sendable {
        let counts: [String: UInt64]
        let total: Double
    }

    private let histories: [String: History]
    public let observedPairCount: Int
    public var previousWordCount: Int { histories.count }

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
            guard fields.isAtEnd else { throw ValidationError.invalidRow }
        }
    }

    private static func valid(_ word: Substring) -> Bool {
        (1...32).contains(word.utf8.count) &&
        word.utf8.allSatisfy { (97...122).contains($0) }
    }

    public init(data: Data) throws {
        guard !data.isEmpty, data.count <= 64 * 1024 * 1024,
              let text = String(data: data, encoding: .utf8), text.hasSuffix("\n")
        else { throw ValidationError.invalidPack }

        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard (3...500_002).contains(lines.count), let first = lines.first
        else { throw ValidationError.invalidPack }
        let decoder = JSONDecoder()
        let header = try decoder.decode(Header.self, from: Data(first.utf8))
        guard header.schema == 1, header.research_only,
              header.role == "context", header.source == "symspell-bigram"
        else { throw ValidationError.invalidSource }

        var counts: [String: [String: UInt64]] = [:]
        var pairs = 0
        for line in lines.dropFirst().dropLast() {
            let row = try decoder.decode(Row.self, from: Data(line.utf8))
            let tokens = row.surface.split(separator: " ", omittingEmptySubsequences: false)
            guard tokens.count == 2, !tokens.contains(where: \.isEmpty)
            else { throw ValidationError.invalidRow }
            // Do not transform case-sensitive or unsupported entries into lowercase evidence.
            guard row.key == row.surface, tokens.allSatisfy(Self.valid) else { continue }
            let previous = String(tokens[0]), word = String(tokens[1])
            guard counts[previous, default: [:]].updateValue(row.count, forKey: word) == nil
            else { throw ValidationError.duplicatePair }
            pairs += 1
        }
        guard pairs > 0 else { throw ValidationError.empty }
        self.init(validatedCounts: counts, pairs: pairs)
    }

    /// Typed observed counts, independent of any research file format.
    public init(counts: [String: [String: UInt64]]) throws {
        var pairs = 0
        for (previous, following) in counts {
            guard Self.valid(previous[...]), !following.isEmpty,
                  following.count <= 500_000 - pairs else { throw ValidationError.invalidRow }
            for (word, count) in following {
                guard Self.valid(word[...]), count > 0 else { throw ValidationError.invalidRow }
            }
            pairs += following.count
        }
        guard pairs > 0 else { throw ValidationError.empty }
        self.init(validatedCounts: counts, pairs: pairs)
    }

    private init(validatedCounts counts: [String: [String: UInt64]], pairs: Int) {
        observedPairCount = pairs
        histories = counts.mapValues { values in
            let total = values.keys.sorted().reduce(0.0) { $0 + Double(values[$1, default: 0]) }
            return History(counts: values, total: total)
        }
    }

    public func count(previous: String, word: String) -> UInt64 {
        histories[previous]?.counts[word] ?? 0
    }

    /// Explicit next-word candidates from observed adjacent counts. Missing
    /// history produces no prediction; lexical ties are deterministic.
    public func nextWords(previous: String, allowed: Set<String>, limit: Int = 3) -> [String] {
        guard (1...3).contains(limit), let history = histories[previous] else { return [] }
        var best: [(word: String, count: UInt64)] = []
        for (word, count) in history.counts where count > 0 && allowed.contains(word) {
            let index = best.firstIndex {
                count > $0.count || (count == $0.count && word < $0.word)
            } ?? best.endIndex
            if index < limit {
                best.insert((word, count), at: index)
                if best.count > limit { best.removeLast() }
            }
        }
        return best.map(\.word)
    }

    /// Log-lift of an observed pair relative to a compatible unigram prior.
    /// Backoff weight 100 and cap 4 are research hypotheses, not learned parameters.
    /// Positive-only evidence avoids punishing words missing from the pruned source.
    public func adjustment(previous: String?, word: String, unigramLogPrior: Double) -> Double {
        guard unigramLogPrior.isFinite, (-40...0).contains(unigramLogPrior),
              let previous, let history = histories[previous],
              let count = history.counts[word], count > 0
        else { return 0 }
        let backoff = 100.0
        let conditional = (Double(count) + backoff * exp(unigramLogPrior)) / (history.total + backoff)
        return min(4, max(0, log(conditional) - unigramLogPrior))
    }
}
