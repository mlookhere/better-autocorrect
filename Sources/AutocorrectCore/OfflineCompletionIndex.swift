/// Frequency-ranked literal completions from the verified bundled vocabulary.
/// No system keyboard language, text checker, or network is consulted.
public struct OfflineCompletionIndex: Sendable {
    private struct Entry: Sendable {
        let word: String
        let count: UInt64
    }
    private let entries: [Entry]

    public init(words: Set<String>, frequencies: [String: UInt64]) {
        entries = words.compactMap { word in
            guard (1...32).contains(word.utf8.count),
                  word.utf8.allSatisfy({ (97...122).contains($0) }),
                  let count = frequencies[word], count > 0 else { return nil }
            return Entry(word: word, count: count)
        }.sorted { $0.word < $1.word }
    }

    public func completions(for token: String) -> [String] {
        guard (2...31).contains(token.utf8.count),
              token.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) }) else { return [] }
        let prefix = token.lowercased()
        let titleCase = token != prefix
        guard !titleCase || token == prefix.prefix(1).uppercased() + prefix.dropFirst() else { return [] }
        var low = 0, high = entries.count
        while low < high {
            let middle = low + (high - low) / 2
            if entries[middle].word < prefix { low = middle + 1 }
            else { high = middle }
        }
        var best: [Entry] = []
        for entry in entries.dropFirst(low) {
            guard entry.word.hasPrefix(prefix) else { break }
            guard entry.word != prefix else { continue }
            best.append(entry)
            best.sort {
                if $0.count != $1.count { return $0.count > $1.count }
                return $0.word < $1.word
            }
            if best.count > 2 { best.removeLast() }
        }
        return best.map { titleCase ? $0.word.prefix(1).uppercased() + $0.word.dropFirst() : $0.word }
    }
}
