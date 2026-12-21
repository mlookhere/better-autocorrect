import Foundation

/// Research-only relative edit-event evidence. Error-only observations do not
/// measure per-character opportunities and are not a calibrated error channel.
public struct LearnedEditCosts: Sendable {
    public enum ValidationError: Error, Equatable { case invalidReport, invalidEvent }
    private struct Event: Decodable {
        let operation: String
        let intended: String
        let observed: String
        let count: Int
    }
    private struct Results: Decodable {
        let train: [String: Int]
        let train_events: [Event]
    }
    private struct Report: Decodable {
        let schema: Int
        let research_only: Bool
        let source_revision: String
        let source_license: String
        let results: Results
    }
    private static let letters = Array("abcdefghijklmnopqrstuvwxyz".utf8)
    private static let sizes = ["delete":26, "insert":26, "substitute":650, "transpose":650]
    private let deletions: [Double]
    private let insertions: [Double]
    private let substitutions: [Double]
    private let transpositions: [Double]

    private static func key(_ op: String, _ i: String, _ o: String) -> String { op + ":" + i + ":" + o }
    private static func valid(_ value: String) -> Bool { value.utf8.allSatisfy { (97...122).contains($0) } }
    public init(data: Data) throws {
        guard !data.isEmpty, data.count <= 1_048_576 else { throw ValidationError.invalidReport }
        let report = try JSONDecoder().decode(Report.self, from: data)
        guard report.schema == 1, report.research_only,
              report.source_revision == "252ee893b75dbf6186facf9ffda5fc4bc5dc9eca",
              report.source_license == "CC BY-SA 4.0",
              (1...1352).contains(report.results.train_events.count) else { throw ValidationError.invalidReport }
        var counts: [String:Int] = [:], totals: [String:Int] = [:]
        for e in report.results.train_events {
            guard (1...200_000).contains(e.count), Self.valid(e.intended), Self.valid(e.observed) else {
                throw ValidationError.invalidEvent
            }
            let i=e.intended, o=e.observed
            switch e.operation {
            case "delete": guard i.utf8.count == 1 && o.isEmpty else { throw ValidationError.invalidEvent }
            case "insert": guard i.isEmpty && o.utf8.count == 1 else { throw ValidationError.invalidEvent }
            case "substitute": guard i.utf8.count == 1 && o.utf8.count == 1 && i != o else { throw ValidationError.invalidEvent }
            case "transpose": guard i.utf8.count == 2 && o == String(i.reversed()) && i != o else { throw ValidationError.invalidEvent }
            default: throw ValidationError.invalidEvent
            }
            guard counts.updateValue(e.count, forKey: Self.key(e.operation,i,o)) == nil else { throw ValidationError.invalidEvent }
            totals[e.operation, default:0] += e.count
        }
        for op in Self.sizes.keys {
            guard let total=totals[op], total > 0, total <= 200_000,
                  report.results.train["operation_"+op] == total else { throw ValidationError.invalidReport }
        }
        // Laplace smoothing relative to a uniform event distribution within
        // each operation. Cap the adjustment to avoid rare-event overconfidence.
        func adjusted(_ op: String, _ i: String, _ o: String, _ base: Double) -> Double {
            let k=Double(Self.sizes[op]!), n=Double(counts[Self.key(op,i,o),default:0])
            let lift=log((n+1)*k/(Double(totals[op]!)+k))
            return base - 0.75 * min(1,max(-1,lift))
        }
        let strings=Self.letters.map { String(decoding:[$0],as:UTF8.self) }
        deletions=strings.map { adjusted("delete",$0,"",2) }
        insertions=strings.map { adjusted("insert","",$0,2) }
        var sub:[Double]=[], trans:[Double]=[]
        for i in strings {
            for o in strings {
                sub.append(i == o ? 0 : adjusted("substitute",i,o,Double(KeyboardErrorCost.cost(typed:o,candidate:i)!)/50))
                trans.append(i == o ? 0 : adjusted("transpose",i+o,o+i,1.4))
            }
        }
        substitutions=sub
        transpositions=trans
    }

    public func cost(typed: String, candidate: String) -> Double? {
        let a=Array(candidate.utf8), b=Array(typed.utf8)
        guard a.count <= 32, b.count <= 32, Self.valid(candidate), Self.valid(typed) else { return nil }
        let x=a.map { Int($0-97) }, y=b.map { Int($0-97) }, width=b.count+1
        var d=Array(repeating:0.0,count:(a.count+1)*width)
        for i in x.indices { d[(i+1)*width]=d[i*width]+deletions[x[i]] }
        for j in y.indices { d[j+1]=d[j]+insertions[y[j]] }
        for i in x.indices {
            for j in y.indices {
                var best=min(d[i*width+j+1]+deletions[x[i]],d[(i+1)*width+j]+insertions[y[j]],
                             d[i*width+j]+substitutions[x[i]*26+y[j]])
                if i > 0, j > 0, x[i-1] == y[j], x[i] == y[j-1], x[i] != x[i-1] {
                    best=min(best,d[(i-1)*width+j-1]+transpositions[x[i-1]*26+x[i]])
                }
                d[(i+1)*width+j+1]=best
            }
        }
        return d[a.count*width+b.count]
    }
}
