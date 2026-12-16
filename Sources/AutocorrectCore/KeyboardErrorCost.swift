/// Initial QWERTY error model. Costs are hypotheses, not calibrated probabilities.
/// Lower cost means a more plausible typo; zero means exact equality.
public enum KeyboardErrorCost {
    private static let keys: [UInt8: (x: Int, y: Int)] = {
        var positions: [UInt8: (x: Int, y: Int)] = [:]
        for (row, letters) in ["qwertyuiop", "asdfghjkl", "zxcvbnm"].enumerated() {
            for (column, key) in letters.utf8.enumerated() {
                positions[key] = (2 * column + row, 2 * row)
            }
        }
        return positions
    }()

    /// Weighted optimal string alignment (restricted Damerau-Levenshtein).
    /// Bounded lowercase ASCII inputs keep work and memory predictable.
    public static func cost(typed: String, candidate: String) -> Int? {
        let a = Array(typed.utf8), b = Array(candidate.utf8)
        guard a.count <= 32, b.count <= 32,
              a.allSatisfy({ keys[$0] != nil }),
              b.allSatisfy({ keys[$0] != nil })
        else { return nil }

        let width = b.count + 1
        var table = Array(repeating: 0, count: (a.count + 1) * width)
        for i in 0...a.count { table[i * width] = i * 100 }
        for j in 0...b.count { table[j] = j * 100 }
        guard !a.isEmpty, !b.isEmpty else { return max(a.count, b.count) * 100 }

        for i in 1...a.count {
            for j in 1...b.count {
                let substitution = substitutionCost(a[i - 1], b[j - 1])
                var best = min(
                    table[(i - 1) * width + j] + 100,
                    table[i * width + j - 1] + 100,
                    table[(i - 1) * width + j - 1] + substitution
                )
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    best = min(best, table[(i - 2) * width + j - 2] + 70)
                }
                table[i * width + j] = best
            }
        }
        return table[a.count * width + b.count]
    }

    private static func substitutionCost(_ a: UInt8, _ b: UInt8) -> Int {
        if a == b { return 0 }
        guard let p = keys[a], let q = keys[b] else { return 100 }
        let dx = p.x - q.x, dy = p.y - q.y
        return dx * dx + dy * dy <= 5 ? 55 : 100
    }
}
