import Foundation

/// Explicit local practice import only; no persistence, network or host mutation.
public struct CompactProtectionPractice: Sendable {
    private let vocabulary: CompactProtectionVocabulary
    public let copyrightNotice: String
    public var count: Int { vocabulary.count }

    public init(directory: URL) throws {
        let files = try CompactPracticeFiles.read(directory: directory)
        vocabulary = try CompactProtectionVocabulary.load(candidate: files.candidate, notice: files.notice)
        guard let notice = String(data: files.notice, encoding: .utf8) else {
            throw CompactProtectionVocabulary.ValidationError.noticeMismatch
        }
        copyrightNotice = notice
    }

    public struct Assessment: Equatable, Sendable {
        public let baseline: CorrectionDecision
        public let protected: CorrectionDecision
        public let exactMatch: Bool
    }

    public func assess(_ token: String) -> Assessment {
        let baseline = EnglishBaseline.engine().decision(for: token)
        return .init(baseline: baseline, protected: vocabulary.decision(for: token, baseline: baseline),
                     exactMatch: vocabulary.contains(token))
    }
}
