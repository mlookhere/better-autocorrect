import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// Candidate-only exact-token protection. Never creates or ranks corrections.
public struct CompactProtectionVocabulary: Sendable {
    public enum ValidationError: Error, Equatable {
        case invalidSize, invalidHeader, malformedWord, unorderedOrDuplicate, invalidCount
        case candidateMismatch, noticeMismatch, unavailableDigest
    }

    private static let header = Array("# better-autocorrect-protection-v1 candidate-only\n".utf8)
    public static let expectedCount = 79_276
    public static let expectedBytes = 753_972
    private static let candidateDigest = "402c63f2ff890b4cb348ec43833c82cf9ee38ce5e3508a93b2afcaf57b63c3ec"
    private static let noticeDigest = "9101b00a7d504f925073d1360c4745c58bd76329f163542ab01fb8de710ad96a"

    private let data: Data
    private let offsets: [UInt32]
    public var count: Int { offsets.count - 1 }
    /// Logical retained payload, excluding allocator overhead and temporary parsing storage.
    public var payloadBytes: Int { data.count + offsets.count * MemoryLayout<UInt32>.stride }

    /// Only the reviewed candidate and its complete matching copyright notice may load.
    public static func load(candidate: Data, notice: Data) throws -> Self {
        guard candidate.count == expectedBytes else { throw ValidationError.candidateMismatch }
        guard !notice.isEmpty, notice.count <= 64 * 1024 else { throw ValidationError.noticeMismatch }
        #if canImport(CryptoKit)
        func digest(_ bytes: Data) -> String {
            SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        }
        guard digest(candidate) == candidateDigest else { throw ValidationError.candidateMismatch }
        guard digest(notice) == noticeDigest else { throw ValidationError.noticeMismatch }
        let vocabulary = try Self(validatingFormat: candidate)
        guard vocabulary.count == expectedCount else { throw ValidationError.invalidCount }
        return vocabulary
        #else
        throw ValidationError.unavailableDigest
        #endif
    }

    // Internal format-only initializer for synthetic unit tests. Public loading always verifies both pins.
    init(validatingFormat data: Data) throws {
        guard !data.isEmpty, data.count <= 4 * 1024 * 1024 else { throw ValidationError.invalidSize }
        let starts = try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> [UInt32] in
            guard bytes.prefix(Self.header.count).elementsEqual(Self.header) else {
                throw ValidationError.invalidHeader
            }
            guard bytes.last == 10 else { throw ValidationError.malformedWord }
            var starts: [UInt32] = []
            var start = Self.header.count
            for end in start..<bytes.count {
                guard bytes[end] == 10 else {
                    guard (97...122).contains(bytes[end]), end - start < 32 else {
                        throw ValidationError.malformedWord
                    }
                    continue
                }
                guard (3...32).contains(end - start) else { throw ValidationError.malformedWord }
                if let previous = starts.last {
                    guard bytes[Int(previous)..<(start - 1)].lexicographicallyPrecedes(bytes[start..<end]) else {
                        throw ValidationError.unorderedOrDuplicate
                    }
                }
                guard starts.count < 250_000 else { throw ValidationError.invalidCount }
                starts.append(UInt32(start))
                start = end + 1
            }
            guard !starts.isEmpty else { throw ValidationError.invalidCount }
            starts.append(UInt32(bytes.count))
            return starts
        }
        self.data = data
        offsets = starts
    }

    public func contains(_ token: String) -> Bool {
        guard (3...32).contains(token.utf8.count),
              token.utf8.allSatisfy({ (97...122).contains($0) }) else { return false }
        return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var low = 0, high = count
            while low < high {
                let mid = low + (high - low) / 2
                let word = bytes[Int(offsets[mid])..<(Int(offsets[mid + 1]) - 1)]
                if word.elementsEqual(token.utf8) { return true }
                if word.lexicographicallyPrecedes(token.utf8) { low = mid + 1 }
                else { high = mid }
            }
            return false
        }
    }

    public func decision(for token: String, baseline: CorrectionDecision) -> CorrectionDecision {
        contains(token) ? .preserve : baseline
    }
}
