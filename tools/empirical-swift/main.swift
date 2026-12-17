import Foundation

struct Output: Encodable {
    let schema = 1
    let penalties: [String: [String: Double]]
    let smoke: [String: Double]
}

guard CommandLine.arguments.count == 2 else { fatalError("expected aggregate report") }
let model = try EmpiricalErrorChannel(data: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
let letters = Array("abcdefghijklmnopqrstuvwxyz".utf8)
var values: [String: [String: Double]] = [:]
for intended in letters {
    let key = String(decoding: [intended], as: UTF8.self)
    var row: [String: Double] = [:]
    for observed in letters {
        row[String(decoding: [observed], as: UTF8.self)] = model.substitutionPenalty(observed: observed, intended: intended)!
    }
    values[key] = row
}
let smoke = ["identity":model.editPenalty(typed: "hello", candidate: "hello")!,
             "transpose":model.editPenalty(typed: "wrod", candidate: "word")!,
             "two_missing":model.editPenalty(typed: "defnitly", candidate: "definitely")!]
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
print(String(decoding: try encoder.encode(Output(penalties: values, smoke: smoke)), as: UTF8.self))
