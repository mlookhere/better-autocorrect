import Foundation

/// Transient proxy state. Never persist or transmit it.
public struct DocumentSnapshot: Equatable, Sendable {
    public let id: UUID
    public let before: String?
    public let after: String?
    public let hasSelection: Bool
    public let hasText: Bool

    public init(id: UUID, before: String?, after: String?, hasSelection: Bool, hasText: Bool) {
        self.id = id
        self.before = before
        self.after = after
        self.hasSelection = hasSelection
        self.hasText = hasText
    }

    public var atWordStart: Bool {
        guard !hasSelection else { return false }
        if !hasText { return (before ?? "").isEmpty && (after ?? "").isEmpty }
        return before?.last?.isWhitespace == true
    }

    public var atKnownWordEnd: Bool {
        guard !hasSelection, let after else { return false }
        return after.isEmpty || after.first?.isWhitespace == true
    }
}

public struct TextEdit: Equatable, Sendable {
    public let deleteCount: Int
    public let insert: String
}

public struct TrackedWord: Equatable, Sendable {
    public let token: String
    public let snapshot: DocumentSnapshot

    private init(token: String, snapshot: DocumentSnapshot) {
        self.token = token
        self.snapshot = snapshot
    }

    /// Only track ASCII words actually typed through this keyboard.
    public static func advance(previous: Self?, letter: String,
                               from before: DocumentSnapshot, to after: DocumentSnapshot) -> Self? {
        guard letter.utf8.count == 1,
              letter.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) }),
              before.id == after.id, !before.hasSelection, !after.hasSelection,
              (before.after == after.after ||
               (!before.hasText && before.atWordStart && before.after == nil && after.after == "")),
              let visible = after.before,
              let priorText = before.before ?? (!before.hasText ? "" : nil),
              visible == priorText + letter else { return nil }
        let token: String
        if let previous, previous.snapshot == before {
            token = previous.token + letter
        } else if before.atWordStart {
            token = letter
        } else { return nil }
        guard token.count <= 32,
              visible.hasSuffix(token),
              (visible == token || visible.dropLast(token.count).last?.isWhitespace == true) else { return nil }
        return Self(token: token, snapshot: after)
    }

    /// Period/colon are intentionally deferred: they can begin a domain or URL.
    public static func isCommitSeparator(_ value: String) -> Bool {
        [" ", ",", "!", "?"].contains(value)
    }

    private func permitsReplacement(_ candidate: String) -> Bool {
        let bytes = Array(candidate.utf8)
        func isLetter(_ byte: UInt8) -> Bool {
            (65...90).contains(byte) || (97...122).contains(byte)
        }
        if (1...32).contains(bytes.count), bytes.allSatisfy(isLetter) { return true }
        // Apostrophe restoration only: exactly one internal ASCII apostrophe,
        // identical original letters (apart from capitalization).
        guard bytes.count == token.utf8.count + 1, bytes.count <= 33,
              let first = bytes.first, let last = bytes.last,
              isLetter(first), isLetter(last), bytes.filter({ $0 == 39 }).count == 1,
              bytes.allSatisfy({ isLetter($0) || $0 == 39 }) else { return false }
        return String(decoding: bytes.filter { $0 != 39 }, as: UTF8.self).lowercased() == token.lowercased()
    }

    public func replacement(with candidate: String, separator: String,
                            at current: DocumentSnapshot) -> TextEdit? {
        guard current == snapshot, current.atKnownWordEnd,
              current.before?.hasSuffix(token) == true,
              candidate != token, permitsReplacement(candidate),
              Self.isCommitSeparator(separator) else { return nil }
        return TextEdit(deleteCount: token.count, insert: candidate + separator)
    }
}

public struct CorrectionReceipt: Sendable {
    private let original: String
    private let inserted: String
    private let snapshot: DocumentSnapshot

    public init?(word: TrackedWord, edit: TextEdit, after: DocumentSnapshot) {
        guard let last = edit.insert.last,
              TrackedWord.isCommitSeparator(String(last)),
              word.replacement(with: String(edit.insert.dropLast()), separator: String(last), at: word.snapshot) == edit,
              after.id == word.snapshot.id, after.after == word.snapshot.after,
              !after.hasSelection, let prior = word.snapshot.before,
              after.before == String(prior.dropLast(word.token.count)) + edit.insert
        else { return nil }
        original = word.token + String(last)
        inserted = edit.insert
        snapshot = after
    }

    public func undo(at current: DocumentSnapshot) -> TextEdit? {
        guard current == snapshot, !current.hasSelection,
              current.before?.hasSuffix(inserted) == true else { return nil }
        return TextEdit(deleteCount: inserted.count, insert: original)
    }
}
