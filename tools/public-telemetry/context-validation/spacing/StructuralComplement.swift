import Foundation

/// Preserve the primary source's ordering. Only fill unused display slots.
/// Counts from different corpora are not numerically comparable.
enum StructuralComplement {
    static func alternatives(_ decision: CorrectionDecision) -> [String] {
        switch decision {
        case .preserve: []
        case .replace(let value): [value]
        case .suggest(let values): values
        }
    }

    static func fill(primary: CorrectionDecision, secondary: CorrectionDecision,
                     guarded: Bool) -> CorrectionDecision {
        guard !guarded else { return .preserve }
        var seen = Set<String>()
        let words = (alternatives(primary) + alternatives(secondary))
            .filter { seen.insert($0).inserted }.prefix(2)
        return words.isEmpty ? .preserve : .suggest(Array(words))
    }

    static func selfTest() {
        precondition(fill(primary: .replace("a lot"), secondary: .suggest(["a lot", "al ot"]), guarded: false)
                     == .suggest(["a lot", "al ot"]))
        precondition(fill(primary: .suggest(["a b", "ab c"]), secondary: .replace("abc d"), guarded: false)
                     == .suggest(["a b", "ab c"]))
        precondition(fill(primary: .preserve, secondary: .replace("a lot"), guarded: false) == .suggest(["a lot"]))
        precondition(fill(primary: .preserve, secondary: .preserve, guarded: false) == .preserve)
        precondition(fill(primary: .replace("a lot"), secondary: .replace("al ot"), guarded: true) == .preserve)
        precondition(fill(primary: .suggest(["a lot", "a lot"]), secondary: .suggest(["al ot"]), guarded: false)
                     == .suggest(["a lot", "al ot"]))
        print("Structural complement self-tests passed (6 cases)")
    }
}
