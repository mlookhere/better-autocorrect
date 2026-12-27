import Foundation

/// Opt-in, transient protection from OS-supplied single-token input terms.
/// Never retains replacement text or creates a correction.
public struct SupplementaryVocabulary: Sendable {
    public enum State: Equatable, Sendable { case disabled, loading, enabled }
    public static let capacity = 4096
    public static let scanLimit = 16384

    private var documentID: UUID?
    private var requestID: UUID?
    private var words: Set<String> = []
    public private(set) var state: State = .disabled

    public init() {}
    public var count: Int { words.count }

    public mutating func reset() {
        documentID = nil
        requestID = nil
        words.removeAll()
        state = .disabled
    }

    public mutating func synchronize(documentID: UUID, allowsCorrection: Bool) {
        guard allowsCorrection, self.documentID == documentID else { reset(); return }
    }

    public mutating func begin(documentID: UUID, allowsCorrection: Bool) -> UUID? {
        synchronize(documentID: documentID, allowsCorrection: allowsCorrection)
        guard allowsCorrection, state == .disabled else { return nil }
        let request = UUID()
        self.documentID = documentID
        requestID = request
        state = .loading
        return request
    }

    /// Reject stale completions before accessing the supplied sequence.
    @discardableResult
    public mutating func complete<S: Sequence>(request: UUID, documentID: UUID,
                                                allowsCorrection: Bool, inputs: S) -> Bool where S.Element == String {
        guard state == .loading, requestID == request else { return false }
        synchronize(documentID: documentID, allowsCorrection: allowsCorrection)
        guard state == .loading, requestID == request else { return false }
        for input in inputs.prefix(Self.scanLimit) {
            if let word = Self.normalize(input) {
                words.insert(word)
                if words.count == Self.capacity { break }
            }
        }
        requestID = nil
        state = .enabled
        return true
    }

    public func decision(for token: String, baseline: CorrectionDecision) -> CorrectionDecision {
        protects(token) ? .preserve : baseline
    }

    public func protects(_ token: String) -> Bool {
        guard state == .enabled, let normalized = Self.normalize(token) else { return false }
        return words.contains(normalized)
    }

    private static func normalize(_ token: String) -> String? {
        guard (3...32).contains(token.utf8.count),
              token.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) })
        else { return nil }
        return token.lowercased()
    }
}
