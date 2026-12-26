/// Paired comparison only on selected commercial autocorrection events.
/// No counterfactual claim about untouched words or actual host behavior.
struct SelectedCommercialComparison: Encodable {
    let samplingFrame = "commercial-autocorrection-events-only"
    let representativeCleanOpportunityDenominator = false
    let independent = false
    private(set) var cases = 0
    private(set) var clean = 0
    private(set) var commercialCorrect = 0
    private(set) var commercialCorrectedErrors = 0
    private(set) var commercialChangedCleanToWrong = 0
    private(set) var draftUntappedCorrect = 0
    private(set) var bothCorrect = 0
    private(set) var commercialOnlyCorrect = 0
    private(set) var draftOnlyCorrect = 0
    private(set) var neitherCorrect = 0

    mutating func record(_ event: Event, draft: CorrectionDecision) {
        guard let commercial = event.commercialCorrect else {
            preconditionFailure("missing commercial outcome")
        }
        cases += 1
        let cleanRow = event.typed == event.intended
        if cleanRow { clean += 1 }
        if commercial {
            commercialCorrect += 1
            if !cleanRow { commercialCorrectedErrors += 1 }
        } else if cleanRow {
            commercialChangedCleanToWrong += 1
        }
        let draftCorrect: Bool
        if case .replace(let target) = draft {
            draftCorrect = target == event.intended
        } else {
            draftCorrect = cleanRow
        }
        if draftCorrect { draftUntappedCorrect += 1 }
        switch (commercial, draftCorrect) {
        case (true, true): bothCorrect += 1
        case (true, false): commercialOnlyCorrect += 1
        case (false, true): draftOnlyCorrect += 1
        case (false, false): neitherCorrect += 1
        }
    }

    static func selfTest() {
        var comparison = Self()
        comparison.record(Event(typed: "teh", intended: "the", category: "error", commercialCorrect: true),
                          draft: .replace("the"))
        comparison.record(Event(typed: "thn", intended: "then", category: "error", commercialCorrect: true),
                          draft: .suggest(["then"]))
        comparison.record(Event(typed: "colour", intended: "colour", category: "clean", commercialCorrect: false),
                          draft: .preserve)
        comparison.record(Event(typed: "thx", intended: "then", category: "error", commercialCorrect: false),
                          draft: .preserve)
        precondition(comparison.cases == 4 && comparison.clean == 1)
        precondition(comparison.commercialCorrect == 2 && comparison.draftUntappedCorrect == 2)
        precondition(comparison.commercialCorrectedErrors == 2 && comparison.commercialChangedCleanToWrong == 1)
        precondition(comparison.bothCorrect == 1 && comparison.commercialOnlyCorrect == 1 &&
                     comparison.draftOnlyCorrect == 1 && comparison.neitherCorrect == 1)
    }
}
