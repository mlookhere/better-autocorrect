import UIKit
import AutocorrectCore

@MainActor
final class NativeTypingAssistance {
    private let checker = UITextChecker()
    private let language = UITextChecker.availableLanguages.first { $0 == "en_US" || $0 == "en-US" }
        ?? UITextChecker.availableLanguages.first { $0 == "en" || $0.hasPrefix("en_") || $0.hasPrefix("en-") }

    func guesses(for token: String) -> [String] {
        guard TypingAssistance.eligible(token), token.utf8.count >= 3, let language else { return [] }
        let range = NSRange(location: 0, length: token.utf16.count)
        let misspelled = checker.rangeOfMisspelledWord(in: token, range: range,
            startingAt: 0, wrap: false, language: language)
        guard misspelled == range else { return [] }
        return Array((checker.guesses(forWordRange: range, in: token, language: language) ?? []).prefix(32))
    }

    func completions(for token: String) -> [String] {
        guard TypingAssistance.eligible(token), let language else { return [] }
        let range = NSRange(location: 0, length: token.utf16.count)
        return Array((checker.completions(forPartialWordRange: range, in: token, language: language) ?? []).prefix(32))
    }
}
