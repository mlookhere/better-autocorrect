import Foundation

/// Offline missing-space experiment. Never changes letters or known words.
public enum WordSegmentation {
    public struct Candidate: Equatable, Sendable {
        public let text: String
        public let minimumPairCount: UInt64
        public let score: Double
    }
    public struct Result: Sendable {
        public let candidates: [Candidate]
        public let examined: Int
        public let decision: CorrectionDecision
    }
    private static let reviewed: [String:String] = [
        "alot":"a lot", "thankyou":"thank you", "letme":"let me",
        "howareyou":"how are you", "seeyou":"see you", "goodmorning":"good morning",
        "goodnight":"good night", "ofcourse":"of course", "atleast":"at least",
        "aswell":"as well", "rightnow":"right now", "nevermind":"never mind",
        "idontknow":"i dont know", "whatabout":"what about", "canwe":"can we",
        "wouldyou":"would you", "couldyou":"could you", "inthe":"in the",
        "onthe":"on the", "tothe":"to the", "doyou":"do you",
        "haveyou":"have you", "areyou":"are you", "notyet":"not yet"
    ]
    public static var reviewedSplits: [String:String] { reviewed }

    public static func assess(_ typed: String, protected: Bool = false,
                              known: (String) -> Bool,
                              pairCount: (String, String) -> UInt64) -> Result {
        let empty = Result(candidates: [], examined: 0, decision: .preserve)
        let bytes = Array(typed.utf8)
        guard !protected, (3...32).contains(bytes.count),
              bytes.allSatisfy({ (97...122).contains($0) }), !known(typed) else { return empty }
        var candidates: [Candidate] = []
        var examined = 0
        func part(_ start: Int, _ end: Int) -> String {
            String(decoding: bytes[start..<end], as: UTF8.self)
        }
        func eligible(_ word: String) -> Bool {
            (word.count > 1 || word == "a" || word == "i") && known(word)
        }
        func add(_ words: [String]) {
            examined += 1
            guard words.allSatisfy(eligible) else { return }
            let minimum = zip(words, words.dropFirst()).map { pairCount($0.0, $0.1) }.min() ?? 0
            guard minimum > 0 else { return }
            let score = log1p(Double(minimum)) - Double(words.count - 2)
            let text = words.map { $0 == "i" ? "I" : $0 }.joined(separator: " ")
            candidates.append(Candidate(text: text, minimumPairCount: minimum, score: score))
        }
        for i in 1..<bytes.count {
            add([part(0,i),part(i,bytes.count)])
            for j in (i+1)..<bytes.count {
                add([part(0,i),part(i,j),part(j,bytes.count)])
            }
        }
        candidates.sort { $0.score == $1.score ? $0.text < $1.text : $0.score > $1.score }
        guard let best = candidates.first else { return Result(candidates: [], examined: examined, decision: .preserve) }
        let margin = candidates.count > 1 ? best.score - candidates[1].score : Double.infinity
        // Fixed, uncalibrated research thresholds. Generic candidates never auto-promote.
        let auto = reviewed[typed] == best.text.lowercased() && best.minimumPairCount >= 100_000 && margin >= log(10)
        return Result(candidates: candidates, examined: examined,
                      decision: auto ? .replace(best.text) : .suggest(candidates.prefix(2).map(\.text)))
    }
}
