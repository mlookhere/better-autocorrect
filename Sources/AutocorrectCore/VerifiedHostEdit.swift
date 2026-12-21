/// Executes an already-authorized edit synchronously, checking the visible proxy
/// state after each mutation. This is not an atomic transaction or a rollback.
public enum VerifiedHostEdit {
    public enum Outcome: Equatable, Sendable {
        case notStarted
        case interrupted
        case completed(DocumentSnapshot)
    }

    public static func perform(_ edit: TextEdit, at initial: DocumentSnapshot,
                               snapshot: () -> DocumentSnapshot,
                               allowsCorrection: () -> Bool,
                               deleteBackward: () -> Void,
                               insertText: (String) -> Void) -> Outcome {
        guard !initial.hasSelection, initial.hasText,
              let before = initial.before, let after = initial.after,
              (1...34).contains(edit.deleteCount), edit.deleteCount <= before.count,
              !edit.insert.isEmpty, edit.insert.utf8.count <= 34,
              allowsCorrection(), snapshot() == initial else { return .notStarted }

        var expected = before
        var verified = initial
        func matches(_ current: DocumentSnapshot, prefix: String) -> Bool {
            current.id == initial.id && !current.hasSelection && current.after == after &&
                current.hasText == (!prefix.isEmpty || !after.isEmpty) &&
                (current.before == prefix ||
                    (prefix.isEmpty && !current.hasText && current.before == nil))
        }

        for step in 0..<edit.deleteCount {
            guard allowsCorrection(), snapshot() == verified else {
                return step == 0 ? .notStarted : .interrupted
            }
            deleteBackward()
            expected.removeLast()
            verified = snapshot()
            guard matches(verified, prefix: expected) else { return .interrupted }
        }
        guard allowsCorrection(), snapshot() == verified else { return .interrupted }
        insertText(edit.insert)
        let final = snapshot()
        guard allowsCorrection(), matches(final, prefix: expected + edit.insert) else {
            return .interrupted
        }
        return .completed(final)
    }
}
