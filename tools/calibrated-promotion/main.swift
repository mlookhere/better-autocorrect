import Foundation
import AutocorrectCore

struct Fixture: Decodable {
    let id: String
    let category: String
    let prefix: String
    let typed: String
    let intended: String
}

struct FeatureRow: Encodable {
    let id: String
    let group: String
    let category: String
    let clean: Bool
    let eligible: Bool
    let correct: Bool
    let edits: Int
    let features: [Double]
}

enum InputError: Error { case arguments, invalidFixtures }

guard CommandLine.arguments.count == 10 else { throw InputError.arguments }
let args = Array(CommandLine.arguments.dropFirst())
func read(_ path: String) throws -> Data { try Data(contentsOf: URL(fileURLWithPath: path)) }
let pack = try ResearchLanguagePack(data: read(args[0]))
let prior = try FrequencyPrior.load(data: read(args[1]), vocabulary: Set(pack.entries.map(\.word)))
let context = try BigramContext(data: read(args[2]))
let protection = try ProtectedVocabulary.load(packs: args[3...6].map { try read($0) })
let domain = Set(String(decoding: try read(args[8]), as: UTF8.self).split(whereSeparator: \.isWhitespace).map(String.init))
let trie = try TwoEditLexicon(entries: pack.entries.map {
    .init(word: $0.word, frequency: prior.count(for: $0.word))
})
let fixtures = try JSONDecoder().decode([Fixture].self, from: read(args[7]))
guard !fixtures.isEmpty, Set(fixtures.map(\.id)).count == fixtures.count else { throw InputError.invalidFixtures }
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]

for row in fixtures {
    let word = row.typed
    let clean = word == row.intended
    func emit(eligible: Bool = false, correct: Bool = false, edits: Int = 0, features: [Double] = []) throws {
        let record = FeatureRow(id: row.id, group: row.intended, category: row.category, clean: clean,
                                eligible: eligible, correct: correct, edits: edits, features: features)
        print(String(decoding: try encoder.encode(record), as: UTF8.self))
    }
    guard (3...32).contains(word.utf8.count), word.utf8.allSatisfy({ (97...122).contains($0) }),
          !trie.contains(word), !protection.contains(word), !domain.contains(word) else {
        try emit(); continue
    }
    let found = trie.lookup(word)
    guard found.isComplete, !found.matches.isEmpty else { try emit(); continue }
    let previous = row.prefix.split(separator: " ").last.map(String.init)
    func adjustment(_ value: String) -> Double {
        context.adjustment(previous: previous, word: value, unigramLogPrior: prior.logPrior(for: value))
    }
    var ranked: [(match: TwoEditLexicon.Match, cost: Int, ctx: Double, score: Double)] = []
    for match in found.matches {
        let value = match.entry.word
        let cost = RepeatedLetterEvidence.adjustedCost(typed: word, candidate: value, baseCost: match.errorCost)
        let ctx = adjustment(value)
        let score: Double = prior.logPrior(for: value) - 0.02 * Double(cost) + ctx
        ranked.append((match, cost, ctx, score))
    }
    ranked.sort { a, b in
        if a.score != b.score { return a.score > b.score }
        return a.match.entry.word < b.match.entry.word
    }
    let best = ranked[0]
    let originalScore = prior.logPrior(for: word) + adjustment(word)
    let margin = best.score - originalScore
    let runner = ranked.count > 1 ? best.score - ranked[1].score : margin
    // Model inputs are bounded, auditable features; intended text is only a label.
    let features: [Double] = [margin, runner, Double(best.cost)/100, Double(best.match.edits),
                    best.ctx, log1p(Double(prior.count(for: best.match.entry.word))),
                    Double(word.utf8.count), log1p(Double(ranked.count))]
    let eligible = margin > 0 && prior.count(for: best.match.entry.word) >= 100 && features.allSatisfy { $0.isFinite }
    try emit(eligible: eligible, correct: best.match.entry.word == row.intended,
             edits: best.match.edits, features: features)
}
