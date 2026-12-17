import Foundation

struct Fixture: Decodable {
    let typed: String
    let intended: String
    let distance: Int
}
struct Counts: Encodable {
    var cases = 0
    var knownOriginals = 0
    var baselineHits = 0
    var phoneticHits = 0
    var unionHits = 0
    var addedHits = 0
    var phoneticIncomplete = 0
    var baselineIncomplete = 0
    var spellingFallback = 0
    var maximumPhoneticCandidates = 0
    var totalPhoneticCandidates = 0
    var unknownOriginals = 0
    var unknownBaselineHits = 0
    var unknownUnionHits = 0
}
struct Report: Encodable {
    let pack: String
    let pronunciationRecords: Int
    let pronunciationWords: Int
    let exactBuckets: Int
    let coarseBuckets: Int
    let loadMilliseconds: Double
    let phoneticP95Microseconds: Double
    let categories: [String:Counts]
}
guard CommandLine.arguments.count == 4 else { fatalError("expected lexical pack, pronunciation pack, holdout") }
func read(_ i: Int) throws -> Data {
    try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[i]))
}
func microseconds(_ d: Duration) -> Double {
    let c = d.components
    return Double(c.seconds)*1e6 + Double(c.attoseconds)/1e12
}
let pack = try ResearchLanguagePack(data: read(1))
let vocabulary = Set(pack.entries.map(\.word))
let trie = try TwoEditLexicon(entries: pack.entries.map { .init(word: $0.word, frequency: UInt64($0.score)) })
let clock = ContinuousClock()
let started = clock.now
let model = try PhoneticLexicon(data: read(2), vocabulary: vocabulary)
let load = microseconds(started.duration(to: clock.now))/1000
let fixtures = try JSONDecoder().decode([Fixture].self, from: read(3))
precondition(fixtures.count == 1549)
var counts: [String:Counts] = [:]
var timings: [Double] = []
for f in fixtures {
    let base = trie.lookup(f.typed)
    let start = clock.now
    let phonetic = model.lookup(f.typed)
    timings.append(microseconds(start.duration(to: clock.now)))
    let b = base.matches.contains { $0.entry.word == f.intended }
    let p = phonetic.candidates.contains(f.intended)
    precondition(phonetic.candidates.allSatisfy { vocabulary.contains($0) && $0 != f.typed })
    for group in ["all", f.distance == 1 ? "one" : f.distance == 2 ? "two" : "threePlus"] {
        var c = counts[group,default:Counts()]
        c.cases += 1
        c.knownOriginals += base.originalIsKnown ? 1 : 0
        c.baselineHits += b ? 1 : 0
        c.phoneticHits += p ? 1 : 0
        c.unionHits += b || p ? 1 : 0
        c.addedHits += !b && p ? 1 : 0
        c.phoneticIncomplete += phonetic.isComplete ? 0 : 1
        c.baselineIncomplete += base.isComplete ? 0 : 1
        c.spellingFallback += phonetic.usedSpellingFallback ? 1 : 0
        c.maximumPhoneticCandidates = max(c.maximumPhoneticCandidates, phonetic.candidates.count)
        c.totalPhoneticCandidates += phonetic.candidates.count
        if !base.originalIsKnown {
            c.unknownOriginals += 1
            c.unknownBaselineHits += b ? 1 : 0
            c.unknownUnionHits += b || p ? 1 : 0
        }
        counts[group] = c
    }
}
timings.sort()
let result = Report(pack: URL(fileURLWithPath:CommandLine.arguments[1]).lastPathComponent,
    pronunciationRecords:model.recordCount, pronunciationWords:model.wordCount,
    exactBuckets:model.exactBucketCount, coarseBuckets:model.coarseBucketCount,
    loadMilliseconds:load, phoneticP95Microseconds:timings[Int(ceil(0.95*Double(timings.count)))-1], categories:counts)
let encoder=JSONEncoder()
encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
print(String(decoding:try encoder.encode(result),as:UTF8.self))
