import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// Immutable, offline candidate preview. Experimental replacement proposals
/// require explicit test-build opt-in and separate host edit authorization.
/// Construct off the keyboard's main actor before using the preview in a UI.
public struct EnglishCorrectionPreview: Sendable {
    public enum ValidationError: Error, Equatable {
        case missingOrChangedAsset(String), unsupportedDigest
    }

    private struct Asset {
        let path: String
        let bytes: Int
        let blob: String
    }

    private static let assets = [
        Asset(path: "fiction/unigrams.tsv", bytes: 150110, blob: "dc3122dfa8be4ba94e375a5fca425f013257914c"),
        Asset(path: "fiction/bigrams.tsv", bytes: 82655, blob: "286570fd9f4724481e59a5b63abb04caead97aef"),
        Asset(path: "validity/candidates.txt", bytes: 75831, blob: "289ef4a46a586b5c9b377f6a91761c91019eb5f5"),
        Asset(path: "validity/protected-dialects.txt", bytes: 787974, blob: "a30ff71aa99685e6fb5a0615b8e7c3842c74c5c5"),
        Asset(path: "fiction/NOTICE.md", bytes: 1296, blob: "a67b4cadf7d4496d26aa59060442a9256fcd2f85"),
        Asset(path: "validity/Copyright", bytes: 7178, blob: "efca59787cec3cae06819a52eb8397a5ee81c8ac"),
        Asset(path: "validity/NOTICE.md", bytes: 495, blob: "538b01e8bffa51fd6819c19eb0cb304004d3ee71")
    ]

    private let vocabulary: EnglishVocabulary
    private let facade: UnifiedCandidateFacade
    private let context: BigramContext
    private let completionIndex: OfflineCompletionIndex

    /// Validate the exact reviewed Git blob identities in a read-only app resource
    /// directory, including notices. This is identity checking, not a signature.
    public init(assetDirectory: URL) throws {
        #if canImport(CryptoKit)
        var data: [String: Data] = [:]
        for asset in Self.assets {
            let url = assetDirectory.appendingPathComponent(asset.path)
            guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  size == asset.bytes,
                  let bytes = try? Data(contentsOf: url, options: .mappedIfSafe),
                  bytes.count == asset.bytes else {
                throw ValidationError.missingOrChangedAsset(asset.path)
            }
            var hash = Insecure.SHA1()
            hash.update(data: Data("blob \(bytes.count)\0".utf8))
            hash.update(data: bytes)
            let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
            guard digest == asset.blob else { throw ValidationError.missingOrChangedAsset(asset.path) }
            data[asset.path] = bytes
        }
        func required(_ name: String) throws -> Data {
            guard let value = data[name] else { throw ValidationError.missingOrChangedAsset(name) }
            return value
        }
        let evidence = try EnglishFrequencyEvidence(unigrams: required("fiction/unigrams.tsv"),
                                                    bigrams: required("fiction/bigrams.tsv"))
        let vocabulary = try EnglishVocabulary(candidates: required("validity/candidates.txt"),
                                               protection: required("validity/protected-dialects.txt"))
        try self.init(evidence: evidence, vocabulary: vocabulary)
        #else
        throw ValidationError.unsupportedDigest
        #endif
    }

    /// Format-only initializer for local tests. The public resource loader verifies pins.
    init(evidence: EnglishFrequencyEvidence, vocabulary: EnglishVocabulary) throws {
        self.vocabulary = vocabulary
        context = evidence.context
        completionIndex = OfflineCompletionIndex(words: vocabulary.candidates, frequencies: evidence.unigrams)
        facade = try evidence.candidateFacade(vocabulary: vocabulary,
                                              contractions: .init(attestedTargets: []))
    }

    public func protects(_ token: String) -> Bool {
        guard let lower = Self.normalized(token) else { return false }
        return vocabulary.protected.contains(lower)
    }

    /// Even a research .replace is only a tap candidate here. Structural edits
    /// and targets outside the attested spelling vocabulary are not offered.
    public func suggestions(for token: String, previous: String? = nil,
                            keep: Bool = false) -> [String] {
        guard !keep, let lower = Self.normalized(token), lower.utf8.count >= 3,
              !vocabulary.protected.contains(lower) else { return [] }
        let result = facade.assess(lower, previous: previous.flatMap(Self.normalized))
        return Self.tapAlternatives(from: result.research, normalizedToken: lower,
                                    titleCase: token != lower, allowed: vocabulary.candidates)
    }

    /// Private-trial proposal using one/two-edit consensus and observed
    /// preceding-word evidence, not a calibrated probability. Missing context
    /// is neutral; the existing word-only benchmark uses the default nil.
    public func experimentalReplacement(for token: String, previous: String? = nil,
                                        enabled: Bool = false) -> String? {
        Self.experimentalReplacement(for: token, enabled: enabled, vocabulary: vocabulary,
                                     assessment: facade.assess(token, previous: previous.flatMap(Self.normalized)))
    }

    /// Shared with the offline audit so its proposal uses exactly the live filters.
    static func experimentalReplacement(for token: String, enabled: Bool,
                                        vocabulary: EnglishVocabulary,
                                        assessment: @autoclosure () -> UnifiedCandidateFacade.Assessment) -> String? {
        guard enabled, let lower = Self.normalized(token), token == lower,
              lower.utf8.count >= 3, !vocabulary.protected.contains(lower),
              !vocabulary.candidates.contains(lower) else { return nil }
        let result = assessment()
        guard result.spellingSearchComplete, result.automaticEvidence != nil,
              case .replace(let target) = result.research,
              target != lower, vocabulary.candidates.contains(target) else { return nil }
        return target
    }

    /// Shared by the keyboard preview and the word-only evaluation. The caller
    /// must enforce token eligibility and protection before assessing the word.
    static func tapAlternatives(from decision: CorrectionDecision, normalizedToken: String,
                                titleCase: Bool, allowed: Set<String>) -> [String] {
        let candidates = LiveSuggestionPolicy.alternatives(decision)
        return candidates.filter { $0 != normalizedToken && allowed.contains($0) }
            .prefix(2).map { titleCase ? $0.prefix(1).uppercased() + $0.dropFirst() : $0 }
    }

    /// Independent literal completions from bundled English words.
    public func completions(for token: String) -> [String] {
        completionIndex.completions(for: token)
    }

    /// Tap-only predictions. Never insert text or authorize a correction.
    public func nextWords(after token: String) -> [String] {
        guard let lower = Self.normalized(token), vocabulary.protected.contains(lower)
        else { return [] }
        return context.nextWords(previous: lower, allowed: vocabulary.candidates)
    }

    private static func normalized(_ token: String) -> String? {
        guard (1...32).contains(token.utf8.count),
              token.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) })
        else { return nil }
        let lower = token.lowercased()
        guard token == lower || token == lower.prefix(1).uppercased() + lower.dropFirst()
        else { return nil }
        return lower
    }
}
