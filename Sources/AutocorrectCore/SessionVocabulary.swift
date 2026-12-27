import Foundation

/// Transient, negative-feedback-only vocabulary. No serialization or history.
public struct SessionVocabulary: Sendable {
    public static let capacity = 64
    private var documentID: UUID?
    private var words: [String] = []

    public init() {}
    public var count: Int { words.count }

    public mutating func reset() {
        documentID = nil
        words.removeAll()
    }

    public mutating func synchronize(documentID: UUID, allowsCorrection: Bool) {
        guard allowsCorrection else { reset(); return }
        if self.documentID != documentID {
            reset()
            self.documentID = documentID
        }
    }

    public func decision(for token: String, baseline: CorrectionDecision) -> CorrectionDecision {
        protects(token) ? .preserve : baseline
    }

    public func protects(_ token: String) -> Bool {
        guard let normalized = Self.normalize(token) else { return false }
        return words.contains(normalized)
    }

    /// A Keep is feedback only when a real alternative was offered and the
    /// literal space was inserted at exactly the tracked document state.
    public mutating func recordKeep(_ word: TrackedWord, offered: CorrectionDecision,
                                    after: DocumentSnapshot, allowsCorrection: Bool) {
        let before = word.snapshot
        synchronize(documentID: after.id, allowsCorrection: allowsCorrection)
        guard allowsCorrection, offered != .preserve,
              before.atKnownWordEnd, before.hasText,
              let prefix = before.before, prefix.hasSuffix(word.token),
              matches(after, before: before, expectedPrefix: prefix + " ") else { return }
        remember(word.token)
    }

    /// Only an authorized receipt and completed verified undo constitute feedback.
    public mutating func recordUndo(_ receipt: CorrectionReceipt, at before: DocumentSnapshot,
                                    outcome: VerifiedHostEdit.Outcome, allowsCorrection: Bool) {
        guard allowsCorrection else { reset(); return }
        guard case .completed(let after) = outcome else { return }
        synchronize(documentID: after.id, allowsCorrection: allowsCorrection)
        guard let edit = receipt.undo(at: before), let prefix = before.before,
              edit.deleteCount <= prefix.count,
              matches(after, before: before,
                      expectedPrefix: String(prefix.dropLast(edit.deleteCount)) + edit.insert) else { return }
        remember(String(edit.insert.dropLast()))
    }

    public mutating func recordPrefixKeep(_ word: PrefixWord, offered: [String],
                                         after: DocumentSnapshot, allowsCorrection: Bool) {
        synchronize(documentID: after.id, allowsCorrection: allowsCorrection)
        guard allowsCorrection, word.canReplace, !offered.isEmpty,
              let before = word.snapshot.before,
              PrefixEdit.matches(after, reference: word.snapshot, prefix: before + " ")
        else { return }
        remember(word.token)
    }

    public mutating func recordPrefixUndo(_ receipt: PrefixReceipt, at before: DocumentSnapshot,
                                         outcome: VerifiedHostEdit.Outcome, allowsCorrection: Bool) {
        guard allowsCorrection else { reset(); return }
        guard case .completed(let after) = outcome else { return }
        synchronize(documentID: after.id, allowsCorrection: allowsCorrection)
        guard let edit = receipt.undo(at: before), let prefix = before.before,
              edit.deleteCount <= prefix.count,
              PrefixEdit.matches(after, reference: before,
                prefix: String(prefix.dropLast(edit.deleteCount)) + edit.insert) else { return }
        remember(receipt.originalToken)
    }

    private func matches(_ after: DocumentSnapshot, before: DocumentSnapshot, expectedPrefix: String) -> Bool {
        documentID == before.id && after.id == before.id && !after.hasSelection &&
            after.hasText && after.before == expectedPrefix && after.after == before.after
    }

    private mutating func remember(_ token: String) {
        guard let normalized = Self.normalize(token) else { return }
        // Recency of explicit feedback only, never ordinary typing.
        words.removeAll { $0 == normalized }
        if words.count == Self.capacity { words.removeFirst() }
        words.append(normalized)
    }

    private static func normalize(_ token: String) -> String? {
        guard (3...32).contains(token.utf8.count),
              token.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) })
        else { return nil }
        return token.lowercased()
    }
}
