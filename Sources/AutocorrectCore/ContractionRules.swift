/// Reviewed apostrophe restoration, separate from approximate spelling search.
/// A candidate must be attested by the supplied research vocabulary.
public struct ContractionRules: Sendable {
    private static let automatic: [String: String] = [
        "dont": "don't", "doesnt": "doesn't", "didnt": "didn't",
        "couldnt": "couldn't", "shouldnt": "shouldn't", "wouldnt": "wouldn't",
        "isnt": "isn't", "arent": "aren't", "wasnt": "wasn't", "werent": "weren't",
        "havent": "haven't", "hasnt": "hasn't", "hadnt": "hadn't", "mustnt": "mustn't",
        "neednt": "needn't", "mightnt": "mightn't",
        "youre": "you're", "theyre": "they're", "youve": "you've",
        "theyve": "they've", "weve": "we've", "youll": "you'll",
        "theyll": "they'll", "itll": "it'll", "youd": "you'd", "theyd": "they'd"
    ]
    private static let ambiguous: [String: String] = [
        "cant": "can't", "wont": "won't", "ill": "i'll", "hell": "he'll",
        "well": "we'll", "were": "we're", "wed": "we'd", "shell": "she'll",
        "shed": "she'd", "its": "it's", "id": "i'd", "im": "i'm",
        "ive": "i've", "lets": "let's", "hes": "he's", "shes": "she's",
        "thats": "that's", "whats": "what's", "whos": "who's",
        "heres": "here's", "theres": "there's", "hows": "how's",
        "wheres": "where's", "yall": "y'all", "oclock": "o'clock",
        "maam": "ma'am", "itd": "it'd", "whod": "who'd"
    ]

    public static var reviewedTargets: Set<String> {
        Set(automatic.values).union(ambiguous.values)
    }
    private let attested: Set<String>
    public var attestedTargetCount: Int { attested.count }

    /// Exact ASCII apostrophes and lowercase target spellings only.
    public init(attestedTargets: Set<String>) {
        attested = attestedTargets.intersection(Self.reviewedTargets)
    }

    /// Frozen research policy. Counts refer to the same preceding word and
    /// the two competing spellings; missing evidence does not authorize edits.
    public struct ContextEvidence: Sendable {
        public let originalCount: UInt64
        public let targetCount: UInt64
        public init(originalCount: UInt64, targetCount: UInt64) {
            self.originalCount = originalCount
            self.targetCount = targetCount
        }
    }

    public func contextualDecision(for token: String, evidence: ContextEvidence?,
                                   originalIsKnown: Bool = false,
                                   originalIsProtected: Bool = false) -> CorrectionDecision {
        let base = decision(for: token, originalIsKnown: originalIsKnown,
                            originalIsProtected: originalIsProtected)
        guard case .replace(let target) = base else { return base }
        // Conservative hypothesis; not calibrated to human contraction errors.
        guard let evidence, evidence.targetCount >= 100_000,
              Double(evidence.targetCount) / (Double(evidence.originalCount) + 1) >= 100
        else { return .suggest([target]) }
        return base
    }

    public func decision(for token: String, originalIsKnown: Bool = false,
                         originalIsProtected: Bool = false) -> CorrectionDecision {
        guard !originalIsKnown, !originalIsProtected,
              (2...32).contains(token.utf8.count),
              token.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) })
        else { return .preserve }
        let lower = token.lowercased()
        let title = lower.prefix(1).uppercased() + lower.dropFirst()
        guard token == lower || token == title else { return .preserve }
        guard let target = Self.automatic[lower] ?? Self.ambiguous[lower],
              attested.contains(target) else { return .preserve }
        // Preserve the English first-person pronoun's case even for lowercase input.
        let formatted = token == title || target.hasPrefix("i'")
            ? target.prefix(1).uppercased() + target.dropFirst()
            : target
        if token == lower, lower.utf8.count >= 3, Self.automatic[lower] != nil {
            return .replace(formatted)
        }
        return .suggest([formatted])
    }
}
