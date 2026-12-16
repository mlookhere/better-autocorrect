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
        if !hasText { return true }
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
              before.after == after.after else { return nil }
        let token: String
        if let previous, previous.snapshot == before {
            token = previous.token + letter
        } else if before.atWordStart {
            token = letter
        } else { return nil }
        guard token.count <= 32,
              let visible = after.before, visible.hasSuffix(token),
              let prior = visible.dropLast(token.count).last.map({ $0.isWhitespace }) ?? (visible == token ? true : nil),
              prior else { return nil }
        return Self(token: token, snapshot: after)
    }

    public func replacement(with candidate: String, separator: String,
                            at current: DocumentSnapshot) -> TextEdit? {
        guard current == snapshot, current.atKnownWordEnd,
              current.before?.hasSuffix(token) == true,
              candidate != token, (1...32).contains(candidate.utf8.count),
              candidate.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) }),
              separator == " " else { return nil }
        return TextEdit(deleteCount: token.count, insert: candidate + separator)
    }
}

public struct CorrectionReceipt: Sendable {
    private let original: String
    private let inserted: String
    private let snapshot: DocumentSnapshot

    public init?(word: TrackedWord, edit: TextEdit, after: DocumentSnapshot) {
        guard let candidate = edit.insert.split(separator: " ").first.map(String.init),
              word.replacement(with: candidate, separator: " ", at: word.snapshot) == edit,
              after.id == word.snapshot.id, after.after == word.snapshot.after,
              !after.hasSelection, after.before?.hasSuffix(edit.insert) == true
        else { return nil }
        original = word.token + " "
        inserted = edit.insert
        snapshot = after
    }

    public func undo(at current: DocumentSnapshot) -> TextEdit? {
        guard current == snapshot, !current.hasSelection,
              current.before?.hasSuffix(inserted) == true else { return nil }
        return TextEdit(deleteCount: inserted.count, insert: original)
    }
}
