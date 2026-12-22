/// Transient correction/undo state. A restriction invalidates pending actions
/// even when the visible document snapshot is unchanged.
public struct PendingHostCorrection: Sendable {
    public var word: TrackedWord?
    public var receipt: CorrectionReceipt?

    public init(word: TrackedWord? = nil, receipt: CorrectionReceipt? = nil) {
        self.word = word
        self.receipt = receipt
    }

    public mutating func synchronize(at current: DocumentSnapshot, allowsCorrection: Bool) {
        guard allowsCorrection else {
            word = nil
            receipt = nil
            return
        }
        if word?.snapshot != current { word = nil }
        if receipt?.undo(at: current) == nil { receipt = nil }
    }
}
