import Foundation
let entries: [IndexedLexicon.Entry] = ["the", "cat", "dog", "a", "hello"].map { .init(word: $0, frequency: 1) }
var study = try RetrievalStudy(entries: entries)
for (typed, intended, guarded) in [("cat","cat",false),("cat","dog",false),("name","cat",true),
                                  ("xxx","qxx",false),("zzz","dog",false),("teh","the",false),("cte","cat",false)] {
    try study.record(typed: typed, intended: intended, protected: guarded)
}
let report = try study.finish()
precondition(report.accounting.cases == 7 && report.accounting.reconciles)
precondition(report.accounting.buckets == ["clean":1,"guardedError":2,"targetAbsent":1,"outsideOSA":1,"withinOSA":2])
precondition(report.accounting.outcomes["completeBoth"] == 1 && report.accounting.outcomes["completeTwoOnly"] == 1)
precondition(report.accounting.completeSearches == 4 && report.accounting.incompleteSearches == 0)
precondition(report.oneEditCandidates.count == 4 && report.twoEditVisitedNodes.count == 4)
precondition(report.categories.values.reduce(0) { $0 + $1.cases } == 7)
precondition(report.categories["identity"]?.cases == 1)
precondition(report.categories["transposition"]?.outcomes["completeBoth"] == 1)
for (typed, intended, category) in [
    ("cat","cat","identity"), ("cat","bat","substitution"),
    ("teh","the","transposition"), ("catt","cat","extra"),
    ("ct","cat","missing"), ("cat","dog","complex"),
    ("abca","abc","extra"), ("xabc","abc","extra"), ("abc","abxc","missing")
] {
    precondition(RetrievalStudy.category(typed, intended) == category)
}
var bounded = try RetrievalStudy(entries: entries, maxVisited: 1)
try bounded.record(typed: "teh", intended: "the", protected: false)
try bounded.record(typed: "cte", intended: "cat", protected: false)
let limited = try bounded.finish()
precondition(limited.accounting.incompleteSearches == 2 && limited.accounting.outcomes["incompleteOneOnlyObserved"] == 1)
precondition(limited.accounting.outcomes["incompleteNoHitObserved"] == 1 && limited.twoEditVisitedNodes.p95 == 1)
var empty = try RetrievalStudy(entries: entries)
do { _ = try empty.finish(); fatalError("accepted empty") } catch is RetrievalStudy.InvalidInput {}
for (typed,intended) in [("ab","abc"),("ABC","abc"),("abc",""),(String(repeating:"a",count:33),"a")] {
    do { try empty.record(typed:typed,intended:intended,protected:false); fatalError("accepted invalid") }
    catch is RetrievalStudy.InvalidInput {}
}
for _ in 0..<4096 { try empty.record(typed:"cat",intended:"cat",protected:false) }
let cap = try empty.finish()
precondition(cap.accounting.cases == 4096 && cap.oneEditMicroseconds.count == 0 && cap.oneEditMicroseconds.p95 == nil)
do { try empty.record(typed:"cat",intended:"cat",protected:false); fatalError("accepted overflow") }
catch is RetrievalStudy.InvalidInput {}
precondition(RetrievalStudy.distance("ca","abc") == 3 && RetrievalStudy.distance("teh","the") == 1)
let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
print(String(decoding:try encoder.encode(report),as:UTF8.self))
print("completeRows=7 boundedRows=2 cappedRows=4096 rejectedInputs=6 allPassed=true")
