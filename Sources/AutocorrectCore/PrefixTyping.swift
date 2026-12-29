/// The visible word immediately before the cursor, independent of typing history.
/// A nil suffix remains unknown; this type never asserts a document end.
public struct PrefixWord: Equatable, Sendable {
    public let token: String
    public let snapshot: DocumentSnapshot

    public init?(at current: DocumentSnapshot) {
        guard !current.hasSelection, let before = current.before else { return nil }
        var start = before.endIndex
        var count = 0
        while start > before.startIndex {
            let index = before.index(before: start)
            let character = before[index]
            if character.isWhitespace { break }
            guard character.utf8.count == 1, character.utf8.allSatisfy(Self.isLetter), count < 32
            else { return nil }
            start = index
            count += 1
        }
        guard count > 0 else { return nil }
        token = String(before[start...])
        snapshot = current
    }

    public var canReplace: Bool { PrefixEdit.allowsBoundary(snapshot) }

    /// Reuse the observed prefix; never borrow context from another document
    /// or infer a prior word across a line break or ambiguous boundary.
    public var previousToken: String? {
        guard let before = snapshot.before, before.hasSuffix(token) else { return nil }
        return NextWordInsertion.previousToken(before: String(before.dropLast(token.count)))
    }

    public func replacement(with candidate: String, separator: String) -> TextEdit? {
        guard canReplace, candidate != token, (1...32).contains(candidate.utf8.count),
              candidate.utf8.allSatisfy(Self.isLetter), TrackedWord.isCommitSeparator(separator)
        else { return nil }
        return PrefixEdit.difference(from: token, to: candidate + separator)
    }

    private static func isLetter(_ byte: UInt8) -> Bool {
        (65...90).contains(byte) || (97...122).contains(byte)
    }
}

/// Bounded pre-cursor replacement, including explicitly requested completion.
/// UIKit proxy observations may lag behind synchronous input commands. Require
/// fresh evidence before mutation, allow only observed intermediate prefixes
/// during the batch, and verify the result; never delete to the right or retry.
public enum PrefixEdit {
    public static func allowsBoundary(_ state: DocumentSnapshot) -> Bool {
        !state.hasSelection && (state.after?.first.map(\.isWhitespace) ?? true)
    }

    public static func matches(_ state: DocumentSnapshot, reference: DocumentSnapshot,
                               prefix: String) -> Bool {
        compatible(state, reference: reference) && state.before == prefix
    }

    private static func compatible(_ state: DocumentSnapshot, reference: DocumentSnapshot) -> Bool {
        guard state.id == reference.id, allowsBoundary(state) else { return false }
        if let expected = reference.after, let actual = state.after { return expected == actual }
        return true
    }

    static func difference(from original: String, to replacement: String) -> TextEdit {
        let shared = zip(original, replacement).prefix { $0 == $1 }.count
        return TextEdit(deleteCount: original.count - shared, insert: String(replacement.dropFirst(shared)))
    }

    public static func nextWord(_ candidate: String, offered: [String], at current: DocumentSnapshot) -> TextEdit? {
        guard allowsBoundary(current), let before = current.before, before.last == " ",
              before.dropLast().last?.isWhitespace == false, offered.prefix(3).contains(candidate),
              (1...32).contains(candidate.utf8.count), candidate.utf8.allSatisfy({ (97...122).contains($0) })
        else { return nil }
        return TextEdit(deleteCount: 0, insert: candidate + " ")
    }

    public static func perform(_ edit: TextEdit, at initial: DocumentSnapshot,
                               snapshot: () -> DocumentSnapshot?, allowsCorrection: () -> Bool,
                               deleteBackward: () -> Void, insertText: (String) -> Void) -> VerifiedHostEdit.Outcome {
        guard allowsBoundary(initial), let before = initial.before, !before.isEmpty,
              (0...34).contains(edit.deleteCount), edit.deleteCount <= before.count,
              !edit.insert.isEmpty, edit.insert.utf8.count <= 34,
              allowsCorrection(), let fresh = snapshot(), matches(fresh, reference: initial, prefix: before)
        else { return .notStarted }
        var expected = before
        var allowedPrefixes = Set([before])
        var mutated = false
        func canContinue() -> Bool {
            guard let state = snapshot(), allowsCorrection(),
                  compatible(state, reference: initial) else { return false }
            if let prefix = state.before { return allowedPrefixes.contains(prefix) }
            return expected.isEmpty
        }
        for _ in 0..<edit.deleteCount {
            guard canContinue() else { return mutated ? .interrupted : .notStarted }
            deleteBackward()
            mutated = true
            expected.removeLast()
            allowedPrefixes.insert(expected)
        }
        guard canContinue() else { return mutated ? .interrupted : .notStarted }
        insertText(edit.insert)
        guard let final = snapshot(), allowsCorrection(),
              matches(final, reference: initial, prefix: expected + edit.insert)
        else { return .interrupted }
        return .completed(final)
    }
}

public struct PrefixReceipt: Sendable {
    public let originalToken: String
    private let original: String
    private let replacement: String
    private let snapshot: DocumentSnapshot

    public init?(word: PrefixWord, candidate: String, separator: String, after: DocumentSnapshot) {
        guard word.replacement(with: candidate, separator: separator) != nil,
              let before = word.snapshot.before,
              PrefixEdit.matches(after, reference: word.snapshot,
                prefix: String(before.dropLast(word.token.count)) + candidate + separator)
        else { return nil }
        originalToken = word.token
        original = word.token + separator
        replacement = candidate + separator
        snapshot = after
    }

    public func undo(at current: DocumentSnapshot) -> TextEdit? {
        guard let before = snapshot.before,
              PrefixEdit.matches(current, reference: snapshot, prefix: before),
              before.hasSuffix(replacement) else { return nil }
        return PrefixEdit.difference(from: replacement, to: original)
    }
}

/// Small offline startup fallback for next-word suggestions while the corpus loads.
public enum BasicNextWords {
    public static func after(_ word: String) -> [String] {
        switch word.lowercased() {
        case "i": ["am", "want"]
        case "you": ["are", "can"]
        case "we", "they": ["are", "have"]
        case "how": ["are", "much"]
        case "thank": ["you"]
        case "good": ["morning", "night"]
        case "want", "need": ["to"]
        default: []
        }
    }
}
