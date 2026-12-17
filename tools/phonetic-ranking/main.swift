import Foundation

struct Fixture: Decodable {
    let typed: String
    let intended: String
    let distance: Int
}
struct Counts: Encodable {
    var cases=0, retrieved=0, complete=0, replacements=0, correct=0, assisted=0
    var phoneticIncomplete=0, vetoed=0
    var precision: Double? { replacements == 0 ? nil : Double(correct)/Double(replacements) }
    var recall: Double? { cases == 0 ? nil : Double(correct)/Double(cases) }
    var assistedRecall: Double? { cases == 0 ? nil : Double(assisted)/Double(cases) }
    enum CodingKeys: String,CodingKey { case cases,retrieved,complete,replacements,correct,assisted,precision,recall,assistedRecall,phoneticIncomplete,vetoed }
    func encode(to encoder: Encoder) throws {
        var c=encoder.container(keyedBy:CodingKeys.self)
        try c.encode(cases,forKey:.cases); try c.encode(retrieved,forKey:.retrieved)
        try c.encode(phoneticIncomplete,forKey:.phoneticIncomplete); try c.encode(vetoed,forKey:.vetoed)
        try c.encode(complete,forKey:.complete); try c.encode(replacements,forKey:.replacements)
        try c.encode(correct,forKey:.correct); try c.encode(assisted,forKey:.assisted)
        try c.encodeIfPresent(precision,forKey:.precision); try c.encodeIfPresent(recall,forKey:.recall)
        try c.encodeIfPresent(assistedRecall,forKey:.assistedRecall)
    }
}
enum Mode: String,CaseIterable { case baseline, phoneticSuggestions, phoneticVeto }
guard CommandLine.arguments.count == 6 else { fatalError("expected lexical, frequency, model, fixtures, pronunciations") }
func read(_ i: Int) throws -> Data { try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[i])) }
let pack=try ResearchLanguagePack(data:read(1))
let prior=try FrequencyPrior.load(data:read(2),vocabulary:Set(pack.entries.map(\.word)))
let model=try LearnedEditCosts(data:read(3))
let trie=try TwoEditLexicon(entries:pack.entries.map { .init(word:$0.word,frequency:prior.count(for:$0.word)) })
let phonetics=try PhoneticLexicon(data:read(5),vocabulary:Set(pack.entries.map(\.word)))
let fixtures=try JSONDecoder().decode([Fixture].self,from:read(4))
var results:[String:[String:Counts]]=[:]
let clock=ContinuousClock()
var phoneticTimes:[Double]=[]
for fixture in fixtures {
    let found=trie.lookup(fixture.typed)
    let group=fixture.distance==1 ? "one" : fixture.distance==2 ? "two" : "threePlus"
    let retrieved=found.matches.contains { $0.entry.word==fixture.intended }
    let original=log1p(Double(prior.count(for:fixture.typed)))
    var scores:[(word:String,score:Double,edits:Int)]=[]
    let safe=found.isComplete && !found.originalIsKnown && fixture.typed.utf8.count>=3
    if safe {
        for match in found.matches {
            let cost=model.cost(typed:fixture.typed,candidate:match.entry.word)!
            scores.append((match.entry.word,log1p(Double(prior.count(for:match.entry.word)))-cost,match.edits))
        }
    }
    scores.sort { $0.score == $1.score ? $0.word < $1.word : $0.score > $1.score }
    var baseline: CorrectionDecision = .preserve
    if let best=scores.first {
        let margin=best.score-original
        let runner=scores.count>1 ? best.score-scores[1].score : margin
        let short=fixture.typed.utf8.count==3
        let extra=best.edits==2 ? 2.0 : 0.0
        let replace=prior.count(for:best.word)>=10_000 && margin >= (short ? 6 : 4)+extra &&
            runner >= (short ? 2.5 : 1.5)+extra
        let suggestions=scores.filter {$0.score>original}.prefix(2).map(\.word)
        baseline=replace ? .replace(best.word) : suggestions.isEmpty ? .preserve : .suggest(suggestions)
    }
    let start=clock.now
    let phonetic=phonetics.lookup(fixture.typed)
    let edits=scores.map { PhoneticFallback.Candidate(word:$0.word,score:$0.score) }
    let phoneticScores=phonetic.candidates.compactMap { word -> PhoneticFallback.Candidate? in
        guard let cost=model.cost(typed:fixture.typed,candidate:word) else { return nil }
        return .init(word:word,score:log1p(Double(prior.count(for:word)))-cost)
    }
    let elapsed=start.duration(to:clock.now).components
    phoneticTimes.append(Double(elapsed.seconds)*1e6+Double(elapsed.attoseconds)/1e12)
    for mode in Mode.allCases {
        var counts=results[mode.rawValue,default:[:]][group,default:Counts()]
        counts.cases+=1
        if retrieved { counts.retrieved+=1 }
        if found.isComplete { counts.complete+=1 }
        if !phonetic.isComplete { counts.phoneticIncomplete+=1 }
        let decision=mode == .baseline || !safe ? baseline :
            PhoneticFallback.decide(original:fixture.typed,originalScore:original,baseline:baseline,
                editCandidates:edits,phoneticCandidates:phoneticScores,complete:phonetic.isComplete,
                protected:found.originalIsKnown,policy:mode == .phoneticVeto ? .vetoExperiment : .suggestionsOnly)
        if case .replace = baseline, decision != baseline { counts.vetoed+=1 }
        switch decision {
        case .replace(let word):
            counts.replacements+=1
            if word==fixture.intended { counts.correct+=1; counts.assisted+=1 }
        case .suggest(let words):
            if words.prefix(2).contains(fixture.intended) { counts.assisted+=1 }
        case .preserve: break
        }
        results[mode.rawValue,default:[:]][group]=counts
    }
}
struct Report: Encodable {
    let policies:[String:[String:Counts]]
    let phoneticP95Microseconds:Double
}
phoneticTimes.sort()
let report=Report(policies:results,phoneticP95Microseconds:phoneticTimes[Int(ceil(Double(phoneticTimes.count)*0.95))-1])
let encoder=JSONEncoder()
encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
print(String(decoding:try encoder.encode(report),as:UTF8.self))
