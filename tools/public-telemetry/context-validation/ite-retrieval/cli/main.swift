import Foundation

private struct Event: Decodable {
    let typed: String
    let intended: String
}

private func run() throws {
    let args = CommandLine.arguments
    guard args.count == 9 else { throw RetrievalStudy.InvalidInput() }
    func read(_ index: Int) throws -> Data {
        try Data(contentsOf: URL(fileURLWithPath: args[index]))
    }
    let lexicon = try ResearchLanguagePack(data: read(2))
    let prior = try FrequencyPrior.load(data: read(3), vocabulary: Set(lexicon.entries.map(\.word)))
    let domain = try String(contentsOfFile: args[8], encoding: .utf8)
    let protection = try ProtectedVocabulary.load(packs: (4...7).map { try read($0) },
        explicitWords: Set(domain.split(whereSeparator: \.isWhitespace).map(String.init)))
    var study = try RetrievalStudy(entries: lexicon.entries.map {
        .init(word: $0.word, frequency: prior.count(for: $0.word))
    })
    let raw = try read(1)
    guard raw.count <= 1024 * 1024, let sample = String(data: raw, encoding: .utf8) else {
        throw RetrievalStudy.InvalidInput()
    }
    let decoder = JSONDecoder()
    for line in sample.split(separator: "\n") {
        let event = try decoder.decode(Event.self, from: Data(line.utf8))
        try study.record(typed: event.typed, intended: event.intended, protected: protection.contains(event.typed))
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    print(String(decoding: try encoder.encode(study.finish()), as: UTF8.self))
}

do {
    try run()
} catch {
    // Do not echo event contents, paths, or decoder errors into CI logs.
    FileHandle.standardError.write(Data("ITE retrieval study failed validation\n".utf8))
    exit(1)
}
