import Foundation
var report = RetrievalAccounting()
var valid = 0, rejected = 0
let flags = [false, true]
for known in flags {
    for distance in 1...3 {
        for one in flags {
            for two in flags {
                for complete in flags {
                    let search = RetrievalAccounting.Search(targetKnown: known, distance: distance,
                        oneHit: one, twoHit: two, complete: complete)
                    let before = report.cases
                    do {
                        try report.record(clean: false, guarded: false, search: search)
                        valid += 1
                    } catch {
                        precondition(report.cases == before)
                        rejected += 1
                    }
                    precondition(report.reconciles)
                }
            }
        }
    }
}
for (clean, guarded) in [(true,true), (true,false), (false,true)] {
    try report.record(clean: clean, guarded: guarded)
    do {
        try report.record(clean: clean, guarded: guarded, search: .init(targetKnown: true,
            distance: 1, oneHit: true, twoHit: true, complete: true))
        fatalError("accepted excluded search")
    } catch { rejected += 1 }
}
precondition(valid == 14 && rejected == 37 && report.cases == 17 && report.reconciles)
precondition(report.buckets == ["clean":2,"guardedError":1,"targetAbsent":6,"outsideOSA":2,"withinOSA":6])
precondition(report.outcomes.count == 6 && report.outcomes.values.allSatisfy { $0 == 1 })
for search in [nil, RetrievalAccounting.Search(targetKnown: true, distance: 0, oneHit: false, twoHit: false, complete: true)] {
    do { try report.record(clean: false, guarded: false, search: search); fatalError("accepted invalid input") }
    catch { precondition(report.cases == 17 && report.reconciles) }
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
print(String(decoding: try encoder.encode(report), as: UTF8.self))
print("valid=17 rejected=39 allPassed=true")
