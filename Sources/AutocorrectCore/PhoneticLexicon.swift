import Foundation

/// Research candidate source, not a pronunciation predictor or replacement policy.
public struct PhoneticLexicon: Sendable {
    public enum ValidationError: Error, Equatable { case invalidPack, invalidRow, duplicateRow }
    public struct Lookup: Sendable {
        public let candidates: [String]
        public let isComplete: Bool
        public let usedSpellingFallback: Bool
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
        let variant: String
        let pronunciation: String
        init(from decoder: any Decoder) throws {
            var c = try decoder.unkeyedContainer()
            key = try c.decode(String.self)
            surface = try c.decode(String.self)
            variant = try c.decode(String.self)
            pronunciation = try c.decode(String.self)
            guard c.isAtEnd else { throw ValidationError.invalidRow }
        }
    }
    private struct Signatures: Sendable {
        var exact = Set<String>()
        var coarse = Set<String>()
    }
    private static let vowels: Set<String> = ["AA","AE","AH","AO","AW","AY","EH","ER","EY","IH","IY","OW","OY","UH","UW"]
    private static let consonants: [String: String] = [
        "B":"P","P":"P","F":"F","V":"F","D":"T","T":"T","DH":"T","TH":"T",
        "G":"K","K":"K","S":"S","Z":"S","SH":"X","ZH":"X","CH":"X","JH":"X",
        "M":"M","N":"N","NG":"N","L":"L","R":"R","HH":"H","W":"W","Y":"Y"
    ]
    private static let phones = vowels.union(consonants.keys)
    private let signatures: [String: Signatures]
    private let exact: [String: [String]]
    private let coarse: [String: [String]]
    public let recordCount: Int
    public var wordCount: Int { signatures.count }
    public var exactBucketCount: Int { exact.count }
    public var coarseBucketCount: Int { coarse.count }

    private static func validWord(_ value: String) -> Bool {
        (1...32).contains(value.utf8.count) && value.utf8.allSatisfy { (97...122).contains($0) }
    }

    private static func parsePhones(_ value: String) throws -> [String] {
        let tokens = value.split(separator: " ", omittingEmptySubsequences: false)
        guard (1...128).contains(tokens.count) else { throw ValidationError.invalidRow }
        return try tokens.map { token in
            let stressed = token.last.map { "012".contains($0) } ?? false
            let base = String(stressed ? token.dropLast() : token[...])
            guard phones.contains(base), !stressed || vowels.contains(base)
            else { throw ValidationError.invalidRow }
            return base
        }
    }

    private static func collapse(_ groups: [String]) -> String {
        var result = ""
        for group in groups where !group.isEmpty {
            if result.last.map(String.init) != group { result += group }
        }
        return result
    }

    private static func phoneSignature(_ tokens: [String]) -> String {
        collapse(tokens.enumerated().compactMap { i, phone in
            vowels.contains(phone) ? (i == 0 ? "A" : nil) : consonants[phone]
        })
    }

    /// Explicit lossy spelling heuristic for words without dictionary pronunciation.
    /// No claim of accurate grapheme-to-phoneme conversion.
    private static func spellingSignature(_ word: String) -> String {
        var value = word
        for (prefix, replacement) in [("kn","n"),("wr","r"),("gn","n"),("ps","s")] where value.hasPrefix(prefix) {
            value = replacement + value.dropFirst(prefix.count)
            break
        }
        for (pattern, replacement) in [("tch","ch"),("dge","j"),("ph","f"),("ck","k"),("qu","kw"),("sh","X"),("ch","X"),("th","t"),("x","ks")] {
            value = value.replacingOccurrences(of: pattern, with: replacement)
        }
        let letters = Array(value)
        var groups: [String] = []
        for (i, letter) in letters.enumerated() {
            let next = i + 1 < letters.count ? letters[i+1] : " "
            let group: String
            switch letter {
            case "a","e","i","o","u","y": group = i == 0 ? "A" : ""
            case "b","p": group = "P"
            case "f","v": group = "F"
            case "d","t": group = "T"
            case "c": group = "eiy".contains(next) ? "S" : "K"
            case "g","k","q": group = "K"
            case "s","z": group = "S"
            case "j","X": group = "X"
            case "m": group = "M"
            case "n": group = "N"
            case "l": group = "L"
            case "r": group = "R"
            case "h": group = "H"
            case "w": group = "W"
            default: group = ""
            }
            groups.append(group)
        }
        return collapse(groups)
    }

    public init(data: Data, vocabulary: Set<String>) throws {
        guard !data.isEmpty, data.count <= 64 * 1024 * 1024,
              vocabulary.count <= 250_000, vocabulary.allSatisfy(Self.validWord),
              let text = String(data: data, encoding: .utf8), text.hasSuffix("\n")
        else { throw ValidationError.invalidPack }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard (3...250_002).contains(lines.count), let first = lines.first else { throw ValidationError.invalidPack }
        let decoder = JSONDecoder()
        let header = try decoder.decode(Header.self, from: Data(first.utf8))
        guard header.schema == 1, header.research_only, header.role == "phonetics", header.source == "cmudict"
        else { throw ValidationError.invalidPack }
        var words: [String: Signatures] = [:]
        var seen = Set<String>()
        for line in lines.dropFirst().dropLast() {
            let row = try decoder.decode(Row.self, from: Data(line.utf8))
            let tokens = try Self.parsePhones(row.pronunciation)
            guard row.key == row.surface, Self.validWord(row.key) else { continue }
            guard seen.insert(row.variant + ":" + row.pronunciation).inserted else { throw ValidationError.duplicateRow }
            let exactKey = tokens.joined(separator: " ")
            let coarseKey = Self.phoneSignature(tokens)
            words[row.key, default: Signatures()].exact.insert(exactKey)
            if coarseKey.count >= 2 { words[row.key, default: Signatures()].coarse.insert(coarseKey) }
        }
        guard !words.isEmpty else { throw ValidationError.invalidPack }
        var exactIndex: [String: Set<String>] = [:], coarseIndex: [String: Set<String>] = [:]
        for (word, value) in words where vocabulary.contains(word) {
            for key in value.exact { exactIndex[key, default: []].insert(word) }
            for key in value.coarse { coarseIndex[key, default: []].insert(word) }
            let spelling = Self.spellingSignature(word)
            if spelling.count >= 2 { coarseIndex[spelling, default: []].insert(word) }
        }
        signatures = words
        exact = exactIndex.mapValues { $0.sorted() }
        coarse = coarseIndex.mapValues { $0.sorted() }
        recordCount = lines.count - 2
    }

    public func lookup(_ word: String, maxMatches: Int = 512) -> Lookup {
        guard Self.validWord(word), word.utf8.count >= 3, maxMatches > 0 else {
            return Lookup(candidates: [], isComplete: false, usedSpellingFallback: false)
        }
        let known = signatures[word]
        let spelling = Self.spellingSignature(word)
        var keys = known?.coarse ?? []
        if spelling.count >= 2 { keys.insert(spelling) }
        let limit = min(maxMatches, 1024)
        var result = Set<String>()
        func add(_ values: [String]) -> Bool {
            for value in values where value != word {
                result.insert(value)
                if result.count > limit { return false }
            }
            return true
        }
        for key in (known?.exact ?? []).sorted() {
            guard add(exact[key] ?? []) else {
                return Lookup(candidates: [], isComplete: false, usedSpellingFallback: known == nil)
            }
        }
        for key in keys.sorted() {
            guard add(coarse[key] ?? []) else {
                return Lookup(candidates: [], isComplete: false, usedSpellingFallback: known == nil)
            }
        }
        return Lookup(candidates: result.sorted(), isComplete: true, usedSpellingFallback: known == nil)
    }
}
