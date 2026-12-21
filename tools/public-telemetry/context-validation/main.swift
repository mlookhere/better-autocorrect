import Foundation

guard CommandLine.arguments.count == 3 else { fatalError("expected binary and TSV") }
let binary = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]), options: .mappedIfSafe)
let context = try ConversationalContext(data: binary)
let text = try String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8)
var checked = 0
for line in text.split(separator: "\n").dropFirst() {
    let parts = line.split(separator: "\t")
    guard parts.count == 3, let expected = UInt32(parts[2]),
          context.count(previous: String(parts[0]), word: String(parts[1])) == expected else {
        fatalError("context parity failure")
    }
    checked += 1
}
precondition(checked == context.pairCount)
print("Verified \(checked) exact Swift binary/TSV lookups")
