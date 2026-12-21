import Foundation

/// Research-only directional channel trained on aligned touchscreen observations.
/// Input is an aggregate count matrix, not raw touch events.
public struct EmpiricalErrorChannel: Sendable {
    public enum ValidationError: Error, Equatable {
        case invalidReport, invalidMatrix
    }

    private static let alphabet = Array("abcdefghijklmnopqrstuvwxyz".utf8)
    private static let revision = "b7a6d7fb3d2ce9f8d5bb24ec492a720636da7bd4"
    private let penalties: [Double]

    private struct Report: Decodable {
        let schema: Int
        let research_only: Bool
        let source_revision: String
        let source_license: String
        let train_taps: Int
        let train_nearest_confusion: [String: [String: Int]]
    }

    public init(data: Data) throws {
        guard !data.isEmpty, data.count <= 1_048_576 else { throw ValidationError.invalidReport }
        let report = try JSONDecoder().decode(Report.self, from: data)
        guard report.schema == 1, report.research_only,
              report.source_revision == Self.revision, report.source_license == "CC BY 4.0",
              (1...43_735).contains(report.train_taps)
        else { throw ValidationError.invalidReport }
        let letters = Self.alphabet.map { String(decoding: [$0], as: UTF8.self) }
        let expected = Set(letters)
        let matrix = report.train_nearest_confusion
        guard Set(matrix.keys) == expected else { throw ValidationError.invalidMatrix }
        var counts: [[Int]] = []
        for letter in letters {
            guard let row = matrix[letter], Set(row.keys) == expected else { throw ValidationError.invalidMatrix }
            let values = letters.map { row[$0, default: -1] }
            guard values.allSatisfy({ (0...43_735).contains($0) }), values.reduce(0, +) > 0
            else { throw ValidationError.invalidMatrix }
            counts.append(values)
        }
        let totals = counts.map { $0.reduce(0, +) }
        guard totals.reduce(0, +) == report.train_taps else { throw ValidationError.invalidMatrix }
        var result: [Double] = []
        result.reserveCapacity(676)
        for intended in 0..<26 {
            for observed in 0..<26 {
                // Conditional probabilities of the same observed key under two intents.
                let correct = (Double(counts[observed][observed]) + 0.5) / (Double(totals[observed]) + 13)
                let mistaken = (Double(counts[intended][observed]) + 0.5) / (Double(totals[intended]) + 13)
                result.append(log(correct) - log(mistaken))
            }
        }
        penalties = result
    }

    private static func index(_ byte: UInt8) -> Int? {
        (97...122).contains(byte) ? Int(byte - 97) : nil
    }

    /// Exact signed log likelihood ratio for a substitution, matching the Python ablation.
    public func substitutionPenalty(observed: UInt8, intended: UInt8) -> Double? {
        guard let o = Self.index(observed), let i = Self.index(intended) else { return nil }
        return penalties[i * 26 + o]
    }

    /// Bounded experimental OSA channel. Nonidentity substitutions are floored
    /// at 0.05 to keep edit costs positive; insertion/deletion (2.0) and
    /// transposition (1.4) retain existing fixed hypotheses, not learned values.
    public func editPenalty(typed: String, candidate: String) -> Double? {
        let a = Array(typed.utf8), b = Array(candidate.utf8)
        guard a.count <= 32, b.count <= 32,
              a.allSatisfy({ Self.index($0) != nil }),
              b.allSatisfy({ Self.index($0) != nil }) else { return nil }
        guard !a.isEmpty, !b.isEmpty else { return 2 * Double(max(a.count, b.count)) }
        let width = b.count + 1
        var table = Array(repeating: 0.0, count: (a.count + 1) * width)
        for i in 0...a.count { table[i * width] = 2 * Double(i) }
        for j in 0...b.count { table[j] = 2 * Double(j) }
        for i in 1...a.count {
            for j in 1...b.count {
                let sub = a[i-1] == b[j-1] ? 0 : max(0.05, penalties[Int(b[j-1]-97)*26+Int(a[i-1]-97)])
                var best = min(table[(i-1)*width+j]+2,
                               table[i*width+j-1]+2,
                               table[(i-1)*width+j-1]+sub)
                if i > 1, j > 1, a[i-1] == b[j-2], a[i-2] == b[j-1] {
                    best = min(best, table[(i-2)*width+j-2]+1.4)
                }
                table[i*width+j] = best
            }
        }
        return table[a.count*width+b.count]
    }
}
