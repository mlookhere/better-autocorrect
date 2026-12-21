import Foundation

/// Preservation-only vocabulary. Membership never authorizes a replacement.
public struct ProtectedVocabulary: Sendable {
    public enum ValidationError: Error, Equatable {
        case invalidPack, invalidSource, duplicateSource, tooManyWords
    }

    private let words: Set<String>
    public var count: Int { words.count }

    public init(words: Set<String> = []) {
        self.words = words
    }

    public func contains(_ word: String) -> Bool { words.contains(word) }

    private struct Header: Decodable {
        let schema: Int
        let research_only: Bool
        let role: String
        let source: String
        let locale: String
    }

    private struct Row: Decodable {
        let key: String
        let surface: String
        let valid: Bool
        init(from decoder: any Decoder) throws {
            var fields = try decoder.unkeyedContainer()
            key = try fields.decode(String.self)
            surface = try fields.decode(String.self)
            valid = try fields.decode(Bool.self)
            guard fields.isAtEnd else { throw ValidationError.invalidPack }
        }
    }

    private static let locales = [
        "scowl-en_US": "en_US", "scowl-en_GB-ise": "en_GB-ise",
        "scowl-en_CA": "en_CA", "scowl-en_AU": "en_AU"
    ]

    /// Only exact lowercase ASCII forms are needed for the current ranker.
    /// A case-folded proper name, invalid surface or raw frequency entry
    /// cannot silently become a protected lowercase word.
    public static func load(packs: [Data], explicitWords: Set<String> = []) throws -> Self {
        guard packs.count <= locales.count else { throw ValidationError.invalidPack }
        var words = explicitWords
        var seen = Set<String>()
        let decoder = JSONDecoder()
        for data in packs {
            guard !data.isEmpty, data.count <= 64 * 1024 * 1024,
                  let text = String(data: data, encoding: .utf8), text.hasSuffix("\n")
            else { throw ValidationError.invalidPack }
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            guard (3...250_002).contains(lines.count), let first = lines.first
            else { throw ValidationError.invalidPack }
            let header = try decoder.decode(Header.self, from: Data(first.utf8))
            guard header.schema == 1, header.research_only, header.role == "spelling",
                  locales[header.source] == header.locale
            else { throw ValidationError.invalidSource }
            guard seen.insert(header.source).inserted else { throw ValidationError.duplicateSource }
            for line in lines.dropFirst().dropLast() {
                let row = try decoder.decode(Row.self, from: Data(line.utf8))
                guard row.valid, row.key == row.surface,
                      (1...32).contains(row.surface.utf8.count),
                      row.surface.utf8.allSatisfy({ (97...122).contains($0) })
                else { continue }
                words.insert(row.surface)
            }
            guard words.count <= 250_000 else { throw ValidationError.tooManyWords }
        }
        guard words.count <= 250_000 else { throw ValidationError.tooManyWords }
        return Self(words: words)
    }
}
