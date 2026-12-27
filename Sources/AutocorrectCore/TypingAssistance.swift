/// Bounded UI candidates; only the existing reviewed correction decision can
/// authorize an automatic edit. Native spelling guesses and completions are tap-only.
public enum TypingAssistance {
    public static func eligible(_ token: String) -> Bool {
        guard (2...32).contains(token.utf8.count),
              token.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) }) else { return false }
        let lower = token.lowercased()
        return token == lower || token == lower.prefix(1).uppercased() + lower.dropFirst()
    }

    public static func candidates(for token: String, baseline: CorrectionDecision,
                                  guesses: @autoclosure () -> [String],
                                  completions: @autoclosure () -> [String],
                                  originalKnown: Bool, originalProtected: Bool,
                                  preferCompletions: Bool = false) -> [String] {
        guard eligible(token), !originalProtected else { return [] }
        let lower = token.lowercased()
        let title = token != lower
        var output: [String] = []
        var seen: Set<String> = [lower]
        func append(_ values: [String], completion: Bool) {
            for raw in values.prefix(32) where output.count < 2 {
                guard (1...32).contains(raw.utf8.count),
                      raw.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) }),
                      raw == raw.lowercased() || raw == raw.lowercased().prefix(1).uppercased() + raw.lowercased().dropFirst()
                else { continue }
                let value = raw.lowercased()
                guard !completion || (value.hasPrefix(lower) && value.count > lower.count),
                      seen.insert(value).inserted else { continue }
                output.append(title ? value.prefix(1).uppercased() + value.dropFirst() : value)
            }
        }
        if case .replace(let value) = baseline { append([value], completion: false) }
        if preferCompletions && output.count < 2 { append(completions(), completion: true) }
        if case .suggest(let values) = baseline { append(values, completion: false) }
        if output.count < 2 && !originalKnown && token.utf8.count >= 3 {
            append(guesses(), completion: false)
        }
        if !preferCompletions && output.count < 2 { append(completions(), completion: true) }
        return output
    }
}
