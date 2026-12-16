import AutocorrectCore
import BenchmarkSupport
import Foundation

let corpus = try BenchmarkCorpus.load()
let engine = EnglishBaseline.engine()
let reports = [BenchmarkCase.Split.calibration, .holdout].map { split in
    BenchmarkReport.run(corpus, split: split, decide: engine.decision(for:))
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
let output = try encoder.encode(reports)
print(String(decoding: output, as: UTF8.self))
