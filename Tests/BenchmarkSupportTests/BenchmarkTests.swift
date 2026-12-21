import AutocorrectCore
import BenchmarkSupport
import Testing

struct BenchmarkTests {
    private func item(_ typed: String, _ intended: String) -> BenchmarkCase {
        BenchmarkCase(id: typed, split: .holdout, category: "test", typed: typed, intended: intended)
    }

    @Test func metricsSeparateWrongCorrectionsAndAbstention() {
        var m = BenchmarkMetrics()
        m.record(item("teh", "the"), decision: .replace("the"))
        m.record(item("wrod", "word"), decision: .replace("wood"))
        m.record(item("helo", "hello"), decision: .suggest(["help", "hello"]))
        m.record(item("there", "there"), decision: .replace("their"))
        m.record(item("cat", "cat"), decision: .preserve)
        #expect(m.total == 5)
        #expect(m.precision == 1.0 / 3.0)
        #expect(m.recall == 1.0 / 3.0)
        #expect(m.topOneRecall == 1.0 / 3.0)
        #expect(m.topTwoRecall == 2.0 / 3.0)
        #expect(m.topThreeRecall == 2.0 / 3.0)
        #expect(m.falseCorrectionsPer100Clean == 50)
        #expect(m.wrongTypoReplacements == 1)
    }

    @Test func displayCapacityAndCleanSuggestionsAreMeasuredSeparately() {
        var m = BenchmarkMetrics()
        m.record(item("wrod", "word"), decision: .suggest(["wood", "world", "word"]))
        m.record(item("cat", "cat"), decision: .suggest(["cut"]))
        #expect(m.topOneRecall == 0)
        #expect(m.topTwoRecall == 0)
        #expect(m.topThreeRecall == 1)
        #expect(m.cleanSuggestions == 1)
        #expect(m.replacements == 0)
    }

    @Test func undefinedRatiosAreNotPerfectScores() {
        let m = BenchmarkMetrics()
        #expect(m.precision == nil)
        #expect(m.recall == nil)
        #expect(m.topThreeRecall == nil)
        #expect(m.falseCorrectionsPer100Clean == nil)
    }

    @Test func corpusIsValidAndSplitsAreDisjoint() throws {
        let corpus = try BenchmarkCorpus.load()
        #expect(corpus.count >= 40)
        let a = Set(corpus.filter { $0.split == .calibration }.map { $0.typed.lowercased() })
        let b = Set(corpus.filter { $0.split == .holdout }.map { $0.typed.lowercased() })
        #expect(a.isDisjoint(with: b))
        #expect(throws: CorpusError.self) { try BenchmarkCorpus.validate(corpus + [corpus[0]]) }
    }

    @Test func reportDoesNotMultiplyCountsByLatencyRepetitions() throws {
        let corpus = try BenchmarkCorpus.load()
        let report = BenchmarkReport.run(corpus, split: .holdout, repetitions: 3, decide: { _ in .preserve })
        #expect(report.counts.total == corpus.filter { $0.split == .holdout }.count)
        #expect(report.counts.replacements == 0)
        #expect(report.latencyP95Microseconds >= report.latencyP50Microseconds)
    }
}
