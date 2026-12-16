/// Small, hand-authored bootstrap dataset, not a production dictionary.
public enum EnglishBaseline {
    public static func engine(protectedWords: Set<String> = []) -> CorrectionEngine {
        CorrectionEngine(
            words: [
                "about", "and", "are", "because", "believe", "can", "cat", "cut",
                "definitely", "dog", "for", "friend", "from", "going", "good", "have",
                "hello", "help", "here", "how", "know", "like", "love", "message",
                "not", "of", "people", "please", "receive", "really", "right", "see",
                "some", "thank", "that", "the", "their", "them", "then", "there",
                "they", "this", "time", "today", "tomorrow", "want", "was", "were",
                "what", "when", "where", "will", "with", "work", "would", "you", "your"
            ],
            reviewedTypos: [
                "teh": "the", "adn": "and", "recieve": "receive",
                "definately": "definitely", "becuase": "because", "freind": "friend",
                "thier": "their", "tomorow": "tomorrow"
            ],
            protectedWords: protectedWords
        )
    }
}
