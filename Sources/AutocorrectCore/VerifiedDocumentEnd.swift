import Foundation

/// Preserves evidence of a known document end across exact keyboard-owned
/// mutations when the host alternates between empty and unavailable suffixes.
/// Unknown context alone never establishes an end.
public struct VerifiedDocumentEnd: Sendable {
    private var confirmed: DocumentSnapshot?
    private var expectedPrefix: String?

    public init() {}

    public mutating func reset() {
        confirmed = nil
        expectedPrefix = nil
    }

    public mutating func observe(_ raw: DocumentSnapshot, allowed: Bool) -> DocumentSnapshot {
        guard allowed, !raw.hasSelection, raw.after == nil || raw.after == "" else {
            reset()
            return raw
        }
        guard let prefix = raw.before ?? (!raw.hasText ? "" : nil),
              raw.hasText == !prefix.isEmpty else {
            reset()
            return raw
        }
        let observed = DocumentSnapshot(id: raw.id, before: raw.before, after: "",
                                        hasSelection: false, hasText: raw.hasText)
        if let prior = confirmed, prior.id == raw.id {
            if let expectedPrefix, prefix == expectedPrefix {
                confirmed = observed
                self.expectedPrefix = nil
                return observed
            }
            if prefix == (prior.before ?? ""), raw.hasText == prior.hasText {
                // A host may report its pre-insertion snapshot until a later callback.
                confirmed = observed
                return observed
            }
        }
        reset()
        if raw.after == "" || !raw.hasText {
            confirmed = observed
            return observed
        }
        return raw
    }

    public mutating func willInsert(_ text: String, at raw: DocumentSnapshot, allowed: Bool) {
        let current = observe(raw, allowed: allowed)
        guard current == confirmed,
              expectedPrefix == nil, let prefix = current.before ?? (!current.hasText ? "" : nil)
        else { reset(); return }
        expectedPrefix = prefix + text
    }

    public mutating func willDelete(at raw: DocumentSnapshot, allowed: Bool) {
        let current = observe(raw, allowed: allowed)
        guard current == confirmed,
              expectedPrefix == nil, let prefix = current.before, !prefix.isEmpty
        else { reset(); return }
        expectedPrefix = String(prefix.dropLast())
    }
}
