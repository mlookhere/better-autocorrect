import Foundation

struct ImpactEvent: Decodable {
    let typed: String
    let intended: String
    let category: String
    var isError: Bool { typed != intended }
}

struct OutcomeCounts: Encodable, Equatable {
    var automatic = 0
    var correctAutomatic = 0
    var wrongErrorAutomatic = 0
    var falseCleanAutomatic = 0
    var assistedTopTwo = 0
    var cleanSuggestions = 0
    var finalCorrect = 0

    mutating func record(_ event: ImpactEvent, _ decision: CorrectionDecision) {
        var final = event.typed
        switch decision {
        case .replace(let word):
            automatic += 1
            final = word
            if event.isError {
                if word == event.intended {
                    correctAutomatic += 1
                    assistedTopTwo += 1
                } else { wrongErrorAutomatic += 1 }
            } else if word != event.intended { falseCleanAutomatic += 1 }
        case .suggest(let words):
            if event.isError {
                if words.prefix(2).contains(event.intended) { assistedTopTwo += 1 }
            } else { cleanSuggestions += 1 }
        case .preserve: break
        }
        if final == event.intended { finalCorrect += 1 }
    }
}

struct ProtectionImpact: Encodable {
    var cases = 0, errors = 0, clean = 0
    var typedMatches = 0, intendedMatches = 0, errorTypedMatches = 0, cleanTypedMatches = 0
    var changedDecisions = 0
    var correctAutomaticSuppressed = 0, wrongErrorAutomaticPrevented = 0
    var falseCleanAutomaticPrevented = 0, assistedTopTwoLost = 0, cleanSuggestionsSuppressed = 0
    var baseline = OutcomeCounts(), protected = OutcomeCounts()

    mutating func record(_ event: ImpactEvent, baseline decision: CorrectionDecision,
                         protected veto: CorrectionDecision, typedMatch: Bool, intendedMatch: Bool) {
        precondition(veto == (typedMatch ? .preserve : decision), "veto generated a new decision")
        cases += 1
        if event.isError { errors += 1 } else { clean += 1 }
        if intendedMatch { intendedMatches += 1 }
        if typedMatch {
            typedMatches += 1
            if event.isError { errorTypedMatches += 1 } else { cleanTypedMatches += 1 }
        }
        baseline.record(event, decision)
        protected.record(event, veto)
        guard decision != veto else { return }
        changedDecisions += 1
        switch decision {
        case .replace(let word):
            precondition(word != event.typed, "identity replacement")
            if event.isError {
                if word == event.intended {
                    correctAutomaticSuppressed += 1
                    assistedTopTwoLost += 1
                } else { wrongErrorAutomaticPrevented += 1 }
            } else { falseCleanAutomaticPrevented += 1 }
        case .suggest(let words):
            if event.isError {
                if words.prefix(2).contains(event.intended) { assistedTopTwoLost += 1 }
            } else { cleanSuggestionsSuppressed += 1 }
        case .preserve: preconditionFailure("preserve changed")
        }
    }

    func validate() {
        precondition(cases == errors + clean && typedMatches == errorTypedMatches + cleanTypedMatches)
        precondition(baseline.automatic == baseline.correctAutomatic + baseline.wrongErrorAutomatic + baseline.falseCleanAutomatic)
        precondition(protected.automatic == protected.correctAutomatic + protected.wrongErrorAutomatic + protected.falseCleanAutomatic)
        precondition(baseline.correctAutomatic - protected.correctAutomatic == correctAutomaticSuppressed)
        precondition(baseline.wrongErrorAutomatic - protected.wrongErrorAutomatic == wrongErrorAutomaticPrevented)
        precondition(baseline.falseCleanAutomatic - protected.falseCleanAutomatic == falseCleanAutomaticPrevented)
        precondition(baseline.assistedTopTwo - protected.assistedTopTwo == assistedTopTwoLost)
        precondition(baseline.cleanSuggestions - protected.cleanSuggestions == cleanSuggestionsSuppressed)
        precondition(protected.finalCorrect - baseline.finalCorrect == falseCleanAutomaticPrevented - correctAutomaticSuppressed)
        precondition(changedDecisions <= typedMatches && typedMatches <= cases && intendedMatches <= cases)
    }
}
