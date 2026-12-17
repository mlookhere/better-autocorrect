import Foundation

struct Fixture: Decodable {
    let typed: String
    let intended: String
    let prefix: String?
}
enum Mode: String, CaseIterable {
    case fixedSingle, empiricalSingle, fixedMulti, empiricalMulti, contextualFixed, contextualEmpirical
    var multi: Bool { self != .fixedSingle && self != .empiricalSingle }
    var empirical: Bool { self == .empiricalSingle || self == .empiricalMulti || self == .contextualEmpirical }
    var contextual: Bool { self == .contextualFixed || self == .contextualEmpirical }
}
struct Decision: Codable, Equatable {
    let replacement: String?
    let suggestions: [String]
    let hasCandidates: Bool
    let complete: Bool
    static let preserve = Decision(replacement: nil, suggestions: [], hasCandidates: false, complete: true)
}
struct Run: Encodable {
    let decisions: [Decision]
    let p95Microseconds: Double
}
enum InputError: Error { case arguments, empty }

func fixedPenalty(_ observed: UInt8, _ intended: UInt8) -> Double {
    let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
    func position(_ key: UInt8) -> (Int,Int) {
        for (j,row) in rows.enumerated() {
            if let i = Array(row.utf8).firstIndex(of: key) { return (2*i+j,2*j) }
        }
        preconditionFailure("nonletter")
    }
    let a = position(observed), b = position(intended)
    let x = a.0-b.0, y = a.1-b.1
    return x*x+y*y <= 5 ? 1.1 : 2
}

func choose(_ values: [(word: String, score: Double, count: UInt64)], original: Double, length: Int, complete: Bool) -> Decision {
    guard complete else { return Decision(replacement: nil, suggestions: [], hasCandidates: !values.isEmpty, complete: false) }
    let ranked = values.sorted { $0.score == $1.score ? $0.word < $1.word : $0.score > $1.score }
    guard let best = ranked.first else { return .preserve }
    let margin = best.score-original
    let runner = ranked.count > 1 ? best.score-ranked[1].score : margin
    let short = length == 3
    let auto = best.count >= 10_000 && margin >= (short ? 6 : 4) && runner >= (short ? 2.5 : 1.5)
    return Decision(replacement: auto ? best.word : nil,
                    suggestions: ranked.filter { $0.score > original }.prefix(2).map(\.word),
                    hasCandidates: true, complete: true)
}

if CommandLine.arguments == [CommandLine.arguments[0], "--self-test"] {
    precondition(fixedPenalty(103,104) == 1.1)
    precondition(fixedPenalty(97,112) == 2)
    let values = [(word:"hello",score:12.0,count:UInt64(100_000)), (word:"help",score:9.0,count:UInt64(100_000))]
    precondition(choose(values, original: 2, length: 5, complete: true).replacement == "hello")
    precondition(choose(values, original: 2, length: 5, complete: false).replacement == nil)
    precondition(choose([values[0],(word:"help",score:12,count:100_000)], original: 2, length: 5, complete: true).replacement == nil)
    print("5 ranking smoke assertions passed")
} else {
    guard CommandLine.arguments.count == 11 else { throw InputError.arguments }
    let a = Array(CommandLine.arguments.dropFirst())
    func read(_ i: Int) throws -> Data { try Data(contentsOf: URL(fileURLWithPath: a[i])) }
    let pack = try ResearchLanguagePack(data: read(0))
    let words = Set(pack.entries.map(\.word))
    let prior = try FrequencyPrior.load(data: read(1), vocabulary: words)
    let context = try BigramContext(data: read(2))
    let domain = Set(String(decoding: try read(7), as: UTF8.self).split(whereSeparator: \.isWhitespace).map(String.init))
    let protection = try ProtectedVocabulary.load(packs: (3...6).map { try read($0) }, explicitWords: domain)
    let channel = try EmpiricalErrorChannel(data: read(8))
    let fixtures = try JSONDecoder().decode([Fixture].self, from: read(9))
    guard !fixtures.isEmpty else { throw InputError.empty }
    let trie = try TwoEditLexicon(entries: pack.entries.map { .init(word: $0.word, frequency: prior.count(for: $0.word)) })
    let alphabet = Array("abcdefghijklmnopqrstuvwxyz".utf8)
    func decide(_ f: Fixture, _ mode: Mode) -> Decision {
        let word = f.typed, bytes = Array(word.utf8)
        guard (3...32).contains(bytes.count), bytes.allSatisfy({ (97...122).contains($0) }),
              !words.contains(word), !protection.contains(word) else { return .preserve }
        let previous = f.prefix?.split(separator: " ").last.map(String.init)
        func score(_ value: String) -> Double {
            let evidence = mode.contextual ? context.adjustment(previous: previous, word: value, unigramLogPrior: prior.logPrior(for: value)) : 0
            return log1p(Double(prior.count(for: value))) + evidence
        }
        var candidates: [(word: String, score: Double, count: UInt64)] = []
        func append(_ value: String, _ cost: Double) {
            candidates.append((value, score(value)-cost, prior.count(for: value)))
        }
        if mode.multi {
            let found = trie.lookup(word)
            guard found.isComplete else { return Decision(replacement: nil, suggestions: [], hasCandidates: !found.matches.isEmpty, complete: false) }
            for m in found.matches {
                let cost = mode.empirical ? channel.editPenalty(typed: word, candidate: m.entry.word) : Double(m.errorCost)/50
                guard let cost else { return Decision(replacement: nil, suggestions: [], hasCandidates: true, complete: false) }
                append(m.entry.word, cost)
            }
        } else {
            for i in bytes.indices {
                var variant = bytes
                for letter in alphabet where letter != bytes[i] {
                    variant[i] = letter
                    let value = String(decoding: variant, as: UTF8.self)
                    guard words.contains(value) else { continue }
                    let penalty = mode.empirical ? channel.substitutionPenalty(observed: bytes[i], intended: letter)! : fixedPenalty(bytes[i],letter)
                    append(value, penalty)
                }
            }
        }
        return choose(candidates, original: score(word), length: bytes.count, complete: true)
    }
    let clock = ContinuousClock()
    var output: [String:Run] = [:]
    for mode in Mode.allCases {
        var times: [Double] = []
        var decisions: [Decision] = []
        for fixture in fixtures {
            let start = clock.now
            decisions.append(decide(fixture,mode))
            let elapsed = start.duration(to: clock.now).components
            times.append(Double(elapsed.seconds)*1e6 + Double(elapsed.attoseconds)/1e12)
        }
        times.sort()
        output[mode.rawValue] = Run(decisions: decisions, p95Microseconds: times[Int(ceil(0.95*Double(times.count)))-1])
    }
    print(String(decoding: try JSONEncoder().encode(output), as: UTF8.self))
}
