import Foundation

/// Local-only prospective scoring. Input claims require independent review;
/// schema checks cannot establish actual collection provenance or independence.
enum WordOpportunityAudit {
    enum ValidationError: Error { case invalidStudy, invalidBoundary }
    struct Study: Decodable {
        let schema: Int
        let samplingFrame: String
        let beforeAutomaticCorrection: Bool
        let participantCount: Int
        let opportunityCount: Int
        let rows: [Boundary]
    }
    struct Boundary: Decodable {
        let participant: Int
        let ordinal: Int
        let typed: String?
        let intended: String?
        let previous: String?
    }
    struct Screen: Encodable {
        let precisionLower95: Double?
        let falseCleanUpper95: Double?
        let meetsNumericScreen: Bool

        init(_ counts: Metrics) {
            precisionLower95 = ConfidenceTraining.interval(successes: counts.correctAutomatic,
                total: counts.automatic)?.lower
            falseCleanUpper95 = ConfidenceTraining.interval(successes: counts.falseClean,
                total: counts.clean)?.upper
            meetsNumericScreen = counts.automatic >= 200 && counts.clean >= 1000 &&
                (precisionLower95 ?? 0) >= 0.98 && (falseCleanUpper95 ?? 1) <= 0.002
        }
    }
    struct Report: Encodable {
        let evaluation = "prospective-local-word-opportunities"
        let samplingFrame = "declared-all-observed-word-boundaries"
        let provenanceVerified = false
        let independent = false
        let automaticApproved = false
        let actualHostEditsMeasured = false
        let participants: Int
        let participantsWithScoredWords: Int
        let observedBoundaries: Int
        let unlabelledBoundaries: Int
        let unsupportedBoundaries: Int
        let scoredBoundaries: Int
        let allBoundariesScored: Bool
        let contextAvailableBoundaries: Int
        let reviewed: Summary
        let draft: Summary
        let hypotheticalResearch: Summary
        let researchNumericScreen: Screen
    }

    static func run(_ study: Study, engine: UnifiedCandidateFacade,
                    vocabulary: EnglishVocabulary) throws -> Report {
        guard study.schema == 1, study.samplingFrame == "all-observed-word-boundaries",
              study.beforeAutomaticCorrection, (1...100_000).contains(study.opportunityCount),
              study.rows.count == study.opportunityCount,
              (1...study.opportunityCount).contains(study.participantCount)
        else { throw ValidationError.invalidStudy }

        let baseline = EnglishBaseline.engine()
        var nextOrdinal: [Int: Int] = [:]
        var previousEmitted: [Int: String] = [:]
        var scoredParticipants = Set<Int>()
        var reviewed = Metrics(), draft = Metrics(), research = Metrics()
        var unlabelled = 0, unsupported = 0, withContext = 0
        for row in study.rows {
            guard (1...study.participantCount).contains(row.participant),
                  row.ordinal == nextOrdinal[row.participant, default: 1]
            else { throw ValidationError.invalidBoundary }
            nextOrdinal[row.participant] = row.ordinal + 1
            // Optional context must match the immediately preceding recorded
            // emission for this participant. Nil is always a valid reset.
            if let previous = row.previous {
                guard valid(previous), previousEmitted[row.participant] == previous
                else { throw ValidationError.invalidBoundary }
            }
            previousEmitted[row.participant] = row.typed.flatMap { valid($0) ? $0 : nil }
            guard let typed = row.typed, let intended = row.intended else {
                guard row.typed == nil, row.intended == nil, row.previous == nil
                else { throw ValidationError.invalidBoundary }
                unlabelled += 1
                continue
            }
            // Retain every boundary in accounting, including unsupported text.
            guard valid(typed), valid(intended) else { unsupported += 1; continue }
            if row.previous != nil { withContext += 1 }
            scoredParticipants.insert(row.participant)
            let event = Event(typed: typed, intended: intended, category: "word")
            let assessment = engine.assess(typed, previous: row.previous)
            let old = baseline.decision(for: typed)
            let protected = baseline.recognizes(typed) || baseline.protects(typed) ||
                vocabulary.protected.contains(typed)
            let alternatives = protected || typed.utf8.count < 3 ? [] :
                EnglishCorrectionPreview.tapAlternatives(from: assessment.research,
                    normalizedToken: typed, titleCase: false, allowed: vocabulary.candidates)
            let live = LiveSuggestionPolicy.draftDecision(baseline: old, expanded: alternatives,
                token: typed, protected: protected)
            if case .replace = live { precondition(live == old) }
            reviewed.record(event, old)
            draft.record(event, live)
            research.record(event, assessment.research)
        }
        guard nextOrdinal.count == study.participantCount,
              reviewed.cases > 0, reviewed.cases + unlabelled + unsupported == study.opportunityCount
        else { throw ValidationError.invalidStudy }
        return Report(participants: nextOrdinal.count, participantsWithScoredWords: scoredParticipants.count,
            observedBoundaries: study.opportunityCount, unlabelledBoundaries: unlabelled,
            unsupportedBoundaries: unsupported, scoredBoundaries: reviewed.cases,
            allBoundariesScored: reviewed.cases == study.opportunityCount,
            contextAvailableBoundaries: withContext, reviewed: Summary(reviewed), draft: Summary(draft),
            hypotheticalResearch: Summary(research), researchNumericScreen: Screen(research))
    }

    static func selfTest() throws {
        let evidence = try EnglishFrequencyEvidence(unigrams: Data("cat\t100\nthe\t100\n".utf8),
            bigrams: Data("the\tcat\t20\n".utf8))
        let vocabulary = try EnglishVocabulary(candidates: Data("cat\nthe\n".utf8),
            protection: Data("cat\nthe\n".utf8))
        let engine = try evidence.candidateFacade(vocabulary: vocabulary, contractions: .init(attestedTargets: []))
        let rows: [Boundary] = [
            .init(participant: 1, ordinal: 1, typed: "teh", intended: "the", previous: nil),
            .init(participant: 2, ordinal: 1, typed: "cat", intended: "cat", previous: nil),
            .init(participant: 1, ordinal: 2, typed: nil, intended: nil, previous: nil),
            .init(participant: 2, ordinal: 2, typed: "cat", intended: "cat", previous: "cat"),
            .init(participant: 2, ordinal: 3, typed: "Cat", intended: "Cat", previous: nil)
        ]
        func study(_ rows: [Boundary], count: Int = 5, frame: String = "all-observed-word-boundaries") -> Study {
            .init(schema: 1, samplingFrame: frame, beforeAutomaticCorrection: true,
                participantCount: 2, opportunityCount: count, rows: rows)
        }
        let result = try run(study(rows), engine: engine, vocabulary: vocabulary)
        precondition(result.observedBoundaries == 5 && result.scoredBoundaries == 3)
        precondition(result.unlabelledBoundaries == 1 && result.unsupportedBoundaries == 1)
        precondition(!result.allBoundariesScored)
        precondition(result.contextAvailableBoundaries == 1 && result.participantsWithScoredWords == 2)
        precondition(result.reviewed.metrics.correctAutomatic == 1 && result.draft.metrics.automatic == 1)
        precondition(!result.researchNumericScreen.meetsNumericScreen && !result.automaticApproved)
        var injected = rows
        injected[1] = .init(participant: 2, ordinal: 1, typed: "cat", intended: "cat", previous: "teh")
        var referenceLeak = rows
        referenceLeak[3] = .init(participant: 2, ordinal: 2, typed: "cat", intended: "cat", previous: "the")
        var afterUnknown = rows
        afterUnknown.append(.init(participant: 1, ordinal: 3, typed: "cat", intended: "cat", previous: "teh"))
        for invalid in [study(rows, count: 6), study(rows, frame: "commercial-autocorrection-events-only"),
                        study([rows[0], rows[1], rows[0], rows[3], rows[4]]),
                        study(injected), study(referenceLeak), study(afterUnknown, count: 6)] {
            do {
                _ = try run(invalid, engine: engine, vocabulary: vocabulary)
                preconditionFailure("accepted invalid study")
            } catch is ValidationError {}
        }
    }
}
