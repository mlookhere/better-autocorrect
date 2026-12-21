import Foundation

/// Explicit research-only parser. No implicit asset discovery or runtime integration.
public struct ResearchLanguagePack: Sendable {
    public struct Entry: Equatable, Sendable {
        public let word: String
        public let score: UInt8
    }

    public enum ValidationError: Error, Equatable {
        case invalidSize, invalidHeader, malformedRow, unorderedOrDuplicate, invalidCount
    }

    public static let header = "# better-autocorrect-lexicon-v1 research-only"
    public let entries: [Entry]

    public init(data: Data) throws {
        guard !data.isEmpty, data.count <= 8 * 1024 * 1024 else { throw ValidationError.invalidSize }
        guard let text = String(data: data, encoding: .utf8), text.hasSuffix("\n") else {
            throw ValidationError.malformedRow
        }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard let first = lines.first, first == Self.header else { throw ValidationError.invalidHeader }
        guard (3...250_002).contains(lines.count) else { throw ValidationError.invalidCount }
        var result: [Entry] = []
        result.reserveCapacity(lines.count - 2)
        for line in lines.dropFirst().dropLast() {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count == 2,
                  (1...32).contains(fields[0].utf8.count),
                  fields[0].utf8.allSatisfy({ (97...122).contains($0) }),
                  (1...3).contains(fields[1].utf8.count),
                  fields[1].utf8.allSatisfy({ (48...57).contains($0) }),
                  let score = UInt8(fields[1]), score > 0, String(score) == fields[1]
            else { throw ValidationError.malformedRow }
            let word = String(fields[0])
            if let previous = result.last, previous.word >= word {
                throw ValidationError.unorderedOrDuplicate
            }
            result.append(Entry(word: word, score: score))
        }
        entries = result
    }
}
