import Foundation

struct Fixture: Decodable {
    let typed: String
    let intended: String
    let distance: Int
}
struct Counts: Encodable {
    var cases=0, retrieved=0, complete=0, replacements=0, correct=0, assisted=0
    var precision: Double? { replacements == 0 ? nil : Double(correct)/Double(replacements) }
    var recall: Double? { cases == 0 ? nil : Double(correct)/Double(cases) }
    var assistedRecall: Double? { cases == 0 ? nil : Double(assisted)/Double(cases) }
    enum CodingKeys: String,CodingKey { case cases,retrieved,complete,replacements,correct,assisted,precision,recall,assistedRecall }
    func encode(to encoder: Encoder) throws {
        var c=encoder.container(keyedBy:CodingKeys.self)
        try c.encode(cases,forKey:.cases); try c.encode(retrieved,forKey:.retrieved)
        try c.encode(complete,forKey:.complete); try c.encode(replacements,forKey:.replacements)
        try c.encode(correct,forKey:.correct); try c.encode(assisted,forKey:.assisted)
        try c.encodeIfPresent(precision,forKey:.precision); try c.encodeIfPresent(recall,forKey:.recall)
        try c.encodeIfPresent(assistedRecall,forKey:.assistedRecall)
    }
}
enum Mode: String,CaseIterable { case fixed, learned, learnedStricterMulti }
guard CommandLine.arguments.count == 5 else { fatalError("expected lexical, frequency, model, fixtures") }
func read(_ i: Int) throws -> Data { try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[i])) }
let pack=try ResearchLanguagePack(data:read(1))
let prior=try FrequencyPrior.load(data:read(2),vocabulary:Set(pack.entries.map(\.word)))
let model=try LearnedEditCosts(data:read(3))
let trie=try TwoEditLexicon(entries:pack.entries.map { .init(word:$0.word,frequency:prior.count(for:$0.word)) })
let fixtures=try JSONDecoder().decode([Fixture].self,from:read(4))
var results:[String:[String:Counts]]=[:]
for fixture in fixtures {
    let found=trie.lookup(fixture.typed)
    let group=fixture.distance==1 ? "one" : fixture.distance==2 ? "two" : "threePlus"
    let retrieved=found.matches.contains { $0.entry.word==fixture.intended }
    for mode in Mode.allCases {
        var counts=results[mode.rawValue,default:[:]][group,default:Counts()]
        counts.cases+=1
        if retrieved { counts.retrieved+=1 }
        if found.isComplete { counts.complete+=1 }
        defer { results[mode.rawValue,default:[:]][group]=counts }
        guard found.isComplete,!found.originalIsKnown,fixture.typed.utf8.count>=3 else { continue }
        var scores:[(word:String,score:Double,edits:Int)]=[]
        for match in found.matches {
            let cost=mode == .fixed ? Double(match.errorCost)/50 : model.cost(typed:fixture.typed,candidate:match.entry.word)!
            scores.append((match.entry.word,log1p(Double(prior.count(for:match.entry.word)))-cost,match.edits))
        }
        scores.sort { $0.score == $1.score ? $0.word < $1.word : $0.score > $1.score }
        guard let best=scores.first else { continue }
        let original=log1p(Double(prior.count(for:fixture.typed)))
        let margin=best.score-original
        let runner=scores.count>1 ? best.score-scores[1].score : margin
        let short=fixture.typed.utf8.count==3
        // Preregistered stricter multi-edit hypothesis, not fitted thresholds.
        let extra=mode == .learnedStricterMulti && best.edits==2 ? 2.0 : 0.0
        let replace=prior.count(for:best.word)>=10_000 && margin >= (short ? 6 : 4)+extra &&
            runner >= (short ? 2.5 : 1.5)+extra
        if replace {
            counts.replacements+=1
            if best.word==fixture.intended { counts.correct+=1; counts.assisted+=1 }
        } else if scores.filter({$0.score>original}).prefix(2).contains(where:{$0.word==fixture.intended}) {
            counts.assisted+=1
        }
    }
}
let encoder=JSONEncoder()
encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
print(String(decoding:try encoder.encode(results),as:UTF8.self))
