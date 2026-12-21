/// Experimental one-edit refinement for accidentally omitted or repeated letters.
/// Only an exact adjacent duplicate insertion/deletion can receive the discount.
public enum RepeatedLetterEvidence {
    public static func adjustedCost(typed: String, candidate: String, baseCost: Int) -> Int {
        guard baseCost == 100 else { return baseCost }
        let a = Array(typed.utf8), b = Array(candidate.utf8)
        guard !a.isEmpty, !b.isEmpty, a.count <= 32, b.count <= 32,
              abs(a.count - b.count) == 1,
              (a + b).allSatisfy({ (97...122).contains($0) }) else { return baseCost }
        let longer = a.count > b.count ? a : b
        let shorter = a.count > b.count ? b : a
        for i in longer.indices {
            let repeated = (i > 0 && longer[i] == longer[i - 1]) ||
                (i + 1 < longer.count && longer[i] == longer[i + 1])
            guard repeated else { continue }
            if longer.prefix(i).elementsEqual(shorter.prefix(i)) &&
                longer.dropFirst(i + 1).elementsEqual(shorter.dropFirst(i)) {
                return 45
            }
        }
        return baseCost
    }
}
