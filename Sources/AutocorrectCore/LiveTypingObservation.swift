import Foundation

/// One unconfirmed literal keypress. A delayed observation may recover tracking
/// only through the existing exact-snapshot authorization rules.
public struct PendingLetter: Sendable {
    private let previous: TrackedWord?
    private let letter: String
    private let before: DocumentSnapshot

    public init?(previous: TrackedWord?, letter: String, before: DocumentSnapshot) {
        guard letter.utf8.count == 1, letter.utf8.allSatisfy(Self.isLetter),
              !before.hasSelection, previous?.snapshot == before || before.atWordStart else { return nil }
        self.previous = previous
        self.letter = letter
        self.before = before
    }

    public func resolve(at current: DocumentSnapshot) -> TrackedWord? {
        TrackedWord.advance(previous: previous, letter: letter, from: before, to: current)
    }

    public func isWaiting(at current: DocumentSnapshot) -> Bool { current == before }

    private static func isLetter(_ byte: UInt8) -> Bool {
        (65...90).contains(byte) || (97...122).contains(byte)
    }
}

/// Read-only fallback when host snapshots cannot authorize a replacement.
/// This token is never converted into a TrackedWord or used to mutate the host.
public struct LiveTypingPreview: Sendable {
    private var documentID: UUID?
    private var typed = ""
    private var overflow = false

    public init() {}

    public mutating func reset() {
        documentID = nil
        typed = ""
        overflow = false
    }

    public mutating func record(_ value: String, at current: DocumentSnapshot) {
        if documentID != current.id || current.hasSelection { reset() }
        documentID = current.id
        guard !current.hasSelection, value.utf8.count == 1,
              value.utf8.allSatisfy(Self.isLetter) else { typed = ""; overflow = false; return }
        if let before = current.before, !typed.isEmpty, !before.hasSuffix(typed) {
            typed = ""
            overflow = false
        }
        guard !overflow else { return }
        if typed.utf8.count < 32 { typed += value }
        else { typed = ""; overflow = true }
    }

    public func token(at current: DocumentSnapshot) -> String? {
        guard !current.hasSelection else { return nil }
        if let before = current.before { return Self.visibleToken(before) }
        guard documentID == current.id, !typed.isEmpty else { return nil }
        return typed
    }

    private static func visibleToken(_ before: String) -> String? {
        var start = before.endIndex
        var count = 0
        while start > before.startIndex {
            let previous = before.index(before: start)
            let character = before[previous]
            if character.isWhitespace { break }
            guard character.utf8.count == 1, character.utf8.allSatisfy(isLetter), count < 32 else { return nil }
            count += 1
            start = previous
        }
        return count == 0 ? nil : String(before[start...])
    }

    private static func isLetter(_ byte: UInt8) -> Bool {
        (65...90).contains(byte) || (97...122).contains(byte)
    }
}
