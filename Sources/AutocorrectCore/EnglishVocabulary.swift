import Foundation

/// Separate attested correction targets from the broader preservation vocabulary.
/// The caller must verify the source pins and notices before supplying these bytes.
public struct EnglishVocabulary: Sendable {
    public enum ValidationError: Error, Equatable {
        case invalidSize, invalidWord, unorderedOrDuplicate, unprotectedCandidate
    }

    public let candidates: Set<String>
    public let protected: Set<String>

    public init(candidates: Data, protection: Data) throws {
        let targets = try Self.words(candidates)
        let protected = try Self.words(protection)
        guard targets.isSubset(of: protected) else { throw ValidationError.unprotectedCandidate }
        self.candidates = targets
        self.protected = protected
    }

    private static func words(_ data: Data) throws -> Set<String> {
        guard !data.isEmpty, data.count <= 8 * 1024 * 1024,
              let text = String(data: data, encoding: .utf8), text.hasSuffix("\n")
        else { throw ValidationError.invalidSize }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).dropLast()
        guard (1...250_000).contains(lines.count) else { throw ValidationError.invalidSize }
        var words = Set<String>()
        words.reserveCapacity(lines.count)
        var previous = ""
        for line in lines {
            guard (1...32).contains(line.utf8.count),
                  line.utf8.allSatisfy({ (97...122).contains($0) })
            else { throw ValidationError.invalidWord }
            let word = String(line)
            guard previous < word else { throw ValidationError.unorderedOrDuplicate }
            words.insert(word)
            previous = word
        }
        return words
    }
}
