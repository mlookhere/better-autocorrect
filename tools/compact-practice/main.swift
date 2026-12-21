import Foundation

guard CommandLine.arguments.count == 2 else { fatalError("expected compiler output folder") }
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let files = try CompactPracticeFiles.read(directory: folder)
let practice = try CompactProtectionPractice(directory: folder)
let vocabulary = try CompactProtectionVocabulary.load(candidate: files.candidate, notice: files.notice)
precondition(Data(practice.copyrightNotice.utf8) == files.notice)
precondition(practice.count == vocabulary.count)
let baseline = EnglishBaseline.engine()
let probes = ["teh", "adn", "hello", "cat", "Teh", "github", "donot", "你好", "a.b", ""]
var matching = 0
for token in probes {
    let result = practice.assess(token)
    let expected = baseline.decision(for: token)
    precondition(result.baseline == expected)
    precondition(result.protected == vocabulary.decision(for: token, baseline: expected))
    precondition(result.exactMatch == vocabulary.contains(token))
    if result.exactMatch { matching += 1 }
}
precondition(matching > 0 && matching < probes.count)
print(String(decoding: try JSONSerialization.data(withJSONObject: [
    "words": practice.count, "notice_roundtrip_verified": true,
    "decision_parity_cases": probes.count, "matched_probes": matching, "status": "practice-only"
] as [String: Any], options: [.prettyPrinted, .sortedKeys]), as: UTF8.self))
