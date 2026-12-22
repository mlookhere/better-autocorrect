/// Research-only aggregate accounting. Incomplete searches cannot establish absence.
struct RetrievalAccounting: Encodable {
    enum Bucket: String, CaseIterable {
        case clean, guardedError, targetAbsent, outsideOSA, withinOSA
    }
    enum Outcome: String, CaseIterable {
        case completeBoth, completeTwoOnly, incompleteBothObserved
        case incompleteOneOnlyObserved, incompleteTwoOnlyObserved, incompleteNoHitObserved
    }
    enum InvalidObservation: Error { case inconsistent }
    struct Search {
        let targetKnown: Bool
        let distance: Int
        let oneHit: Bool
        let twoHit: Bool
        let complete: Bool
    }
    private(set) var cases = 0
    private(set) var buckets = Dictionary(uniqueKeysWithValues: Bucket.allCases.map { ($0.rawValue, 0) })
    private(set) var outcomes = Dictionary(uniqueKeysWithValues: Outcome.allCases.map { ($0.rawValue, 0) })
    private(set) var completeSearches = 0
    private(set) var incompleteSearches = 0

    mutating func record(clean: Bool, guarded: Bool, search: Search? = nil) throws {
        let bucket: Bucket
        var outcome: Outcome?
        if clean || guarded {
            guard search == nil else { throw InvalidObservation.inconsistent }
            bucket = clean ? .clean : .guardedError
        } else {
            guard let s = search, s.distance >= 1,
                  s.oneHit == (s.targetKnown && s.distance == 1),
                  !s.twoHit || (s.targetKnown && s.distance <= 2),
                  !s.complete || s.twoHit == (s.targetKnown && s.distance <= 2)
            else { throw InvalidObservation.inconsistent }
            bucket = !s.targetKnown ? .targetAbsent : s.distance > 2 ? .outsideOSA : .withinOSA
            if bucket == .withinOSA {
                if s.complete {
                    outcome = s.oneHit ? .completeBoth : .completeTwoOnly
                } else {
                    switch (s.oneHit, s.twoHit) {
                    case (true, true): outcome = .incompleteBothObserved
                    case (true, false): outcome = .incompleteOneOnlyObserved
                    case (false, true): outcome = .incompleteTwoOnlyObserved
                    case (false, false): outcome = .incompleteNoHitObserved
                    }
                }
            }
            if s.complete { completeSearches += 1 } else { incompleteSearches += 1 }
        }
        cases += 1
        buckets[bucket.rawValue, default: 0] += 1
        if let outcome { outcomes[outcome.rawValue, default: 0] += 1 }
    }

    var reconciles: Bool {
        buckets.values.reduce(0, +) == cases &&
        outcomes.values.reduce(0, +) == buckets[Bucket.withinOSA.rawValue] &&
        completeSearches + incompleteSearches == cases - buckets[Bucket.clean.rawValue, default: 0]
            - buckets[Bucket.guardedError.rawValue, default: 0]
    }
}
