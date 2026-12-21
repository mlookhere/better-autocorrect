import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 3 else { fatalError("expected candidate and notice paths") }
func read(_ path: String, limit: Int) throws -> Data {
    let url = URL(fileURLWithPath: path)
    guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0, size <= limit
    else { throw CompactProtectionVocabulary.ValidationError.invalidSize }
    return try Data(contentsOf: url)
}
let candidate = try read(arguments[1], limit: 4 * 1024 * 1024)
let notice = try read(arguments[2], limit: 64 * 1024)
let clock = ContinuousClock()
func micros(_ duration: Duration) -> Double {
    Double(duration.components.seconds) * 1e6 + Double(duration.components.attoseconds) / 1e12
}
let start = clock.now
let vocabulary = try CompactProtectionVocabulary.load(candidate: candidate, notice: notice)
let loadMicroseconds = micros(start.duration(to: clock.now))
let words = String(decoding: candidate, as: UTF8.self).split(separator: "\n").dropFirst().map(String.init)
let reference = Set(words)
precondition(reference.count == vocabulary.count && words.count == CompactProtectionVocabulary.expectedCount)
var corrupt = candidate
corrupt[corrupt.startIndex] ^= 1
do {
    _ = try CompactProtectionVocabulary.load(candidate: corrupt, notice: notice)
    fatalError("tampered candidate accepted")
} catch CompactProtectionVocabulary.ValidationError.candidateMismatch {}
corrupt = notice
corrupt[corrupt.startIndex] ^= 1
do {
    _ = try CompactProtectionVocabulary.load(candidate: candidate, notice: corrupt)
    fatalError("tampered notice accepted")
} catch CompactProtectionVocabulary.ValidationError.noticeMismatch {}
var times: [Double] = []
var negatives = 0
for word in words {
    let start = clock.now
    let found = vocabulary.contains(word)
    times.append(micros(start.duration(to: clock.now)))
    precondition(found, "membership mismatch")
    let probe = word + "z"
    if probe.utf8.count <= 32 && !reference.contains(probe) {
        let start = clock.now
        let found = vocabulary.contains(probe)
        times.append(micros(start.duration(to: clock.now)))
        precondition(!found, "negative membership mismatch")
        negatives += 1
    }
}
precondition(negatives >= 10_000)
times.sort()
let report: [String: Any] = [
    "status": "candidate-only", "words_verified": words.count,
    "negative_probes_verified": negatives, "payload_bytes": vocabulary.payloadBytes,
    "load_microseconds": loadMicroseconds, "p95_lookup_microseconds": times[Int(ceil(Double(times.count) * 0.95)) - 1],
    "tampered_candidate_rejected": true, "tampered_notice_rejected": true
]
let output = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
print(String(decoding: output, as: UTF8.self))
