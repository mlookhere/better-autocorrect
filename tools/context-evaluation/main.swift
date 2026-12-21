import Foundation

struct Report: Codable {
    let acceptedPairs: Int
    let previousWords: Int
    let loadMilliseconds: Double
    let lookupP95Microseconds: Double
    let commonPairCount: UInt64
    let commonPairAdjustment: Double
    let absentAdjustment: Double
}

enum SmokeError: Error { case arguments, coverage, invalidAdjustment }

func microseconds(_ duration: Duration) -> Double {
    let parts = duration.components
    return Double(parts.seconds) * 1_000_000 + Double(parts.attoseconds) / 1e12
}

guard CommandLine.arguments.count == 2 else { throw SmokeError.arguments }
let clock = ContinuousClock()
let start = clock.now
let model = try BigramContext(data: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
let load = microseconds(start.duration(to: clock.now)) / 1_000
guard model.observedPairCount >= 100_000,
      model.count(previous: "of", word: "the") > 0 else { throw SmokeError.coverage }

// Fixed, authored smoke probes; not an independent accuracy benchmark.
let queries = [("of", "the"), ("in", "the"), ("for", "you"), ("thank", "you"),
               ("drink", "water"), ("zzzzzz", "qqqqqq")]
var timings: [Double] = []
var sum = 0.0
for _ in 0..<200 {
    for (previous, word) in queries {
        let before = clock.now
        let value = model.adjustment(previous: previous, word: word, unigramLogPrior: -8)
        timings.append(microseconds(before.duration(to: clock.now)))
        guard (0...4).contains(value) else { throw SmokeError.invalidAdjustment }
        sum += value
    }
}
let absent = model.adjustment(previous: nil, word: "the", unigramLogPrior: -8)
guard absent == 0, sum > 0 else { throw SmokeError.invalidAdjustment }
timings.sort()
let p95 = timings[Int(ceil(0.95 * Double(timings.count))) - 1]
let result = Report(acceptedPairs: model.observedPairCount, previousWords: model.previousWordCount,
                    loadMilliseconds: load, lookupP95Microseconds: p95,
                    commonPairCount: model.count(previous: "of", word: "the"),
                    commonPairAdjustment: model.adjustment(previous: "of", word: "the", unigramLogPrior: -8),
                    absentAdjustment: absent)
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
print(String(decoding: try encoder.encode(result), as: UTF8.self))
