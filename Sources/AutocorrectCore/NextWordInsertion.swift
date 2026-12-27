import Foundation

/// A separate, insertion-only path for an explicitly tapped next word.
/// It never deletes existing text, edits an unverified suffix, or inserts automatically.
public enum NextWordInsertion {
    public static func previousToken(at current: DocumentSnapshot) -> String? {
        guard !current.hasSelection, current.hasText, current.after == "",
              let before = current.before else { return nil }
        return previousToken(before: before)
    }

    /// Word immediately before a single literal space in visible host context.
    /// Missing or ambiguous spacing is neutral; never look across a line break.
    public static func previousToken(before: String) -> String? {
        guard before.last == " " else { return nil }
        let prefix = before.dropLast()
        guard let last = prefix.last, !last.isWhitespace else { return nil }
        // One extra character distinguishes an overlong token from a valid 32-letter suffix.
        let tail = prefix.reversed().prefix(33).prefix { !$0.isWhitespace }
        let token = String(tail.reversed())
        guard valid(token) else { return nil }
        return token
    }

    public static func perform(_ candidate: String, offered: [String], at initial: DocumentSnapshot,
                               snapshot: () -> DocumentSnapshot, allowsCorrection: () -> Bool,
                               insertText: (String) -> Void) -> VerifiedHostEdit.Outcome {
        guard previousToken(at: initial) != nil, let before = initial.before,
              valid(candidate), candidate == candidate.lowercased(),
              offered.prefix(2).contains(candidate), allowsCorrection(), snapshot() == initial
        else { return .notStarted }
        let text = candidate + " "
        insertText(text)
        let final = snapshot()
        guard allowsCorrection(), final.id == initial.id, !final.hasSelection,
              final.hasText, final.after == initial.after, final.before == before + text
        else { return .interrupted }
        return .completed(final)
    }

    private static func valid(_ word: String) -> Bool {
        (1...32).contains(word.utf8.count) &&
            word.utf8.allSatisfy { (65...90).contains($0) || (97...122).contains($0) }
    }
}
