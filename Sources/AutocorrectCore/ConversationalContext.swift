import Foundation

/// Immutable, compact corpus-specific bigram counts. Counts are evidence,
/// not calibrated probabilities. No raw corpus text is needed at runtime.
public struct ConversationalContext: Sendable {
    public enum ValidationError: Error, Equatable { case invalidAsset }
    private let data: Data
    private let offsets: [Int]
    public var pairCount: Int { offsets.count }

    public init(data: Data) throws {
        guard data.count >= 12, data.count <= 32 * 1024 * 1024,
              Array(data.prefix(8)) == Array("BACTX001".utf8) else { throw ValidationError.invalidAsset }
        // Normalize Data slices so indices are always zero-based.
        let bytes = Data(data)
        let count = Int(Self.uint32(bytes, at: 8))
        guard (1...301_000).contains(count) else { throw ValidationError.invalidAsset }
        var positions: [Int] = []
        positions.reserveCapacity(count)
        var cursor = 12
        var previous: [UInt8] = []
        for _ in 0..<count {
            guard cursor < bytes.count else { throw ValidationError.invalidAsset }
            let length = Int(bytes[cursor])
            guard (3...65).contains(length), cursor + 1 + length + 4 <= bytes.count else {
                throw ValidationError.invalidAsset
            }
            let key = Array(bytes[(cursor + 1)..<(cursor + 1 + length)])
            guard Self.validKey(key), Self.uint32(bytes, at: cursor + 1 + length) > 0,
                  previous.isEmpty || previous.lexicographicallyPrecedes(key) else {
                throw ValidationError.invalidAsset
            }
            positions.append(cursor)
            previous = key
            cursor += 1 + length + 4
        }
        guard cursor == bytes.count else { throw ValidationError.invalidAsset }
        self.data = bytes
        offsets = positions
    }

    private static func uint32(_ bytes: Data, at i: Int) -> UInt32 {
        UInt32(bytes[i]) | UInt32(bytes[i+1]) << 8 | UInt32(bytes[i+2]) << 16 | UInt32(bytes[i+3]) << 24
    }
    private static func validWord(_ bytes: ArraySlice<UInt8>) -> Bool {
        guard (1...32).contains(bytes.count), let first = bytes.first, let last = bytes.last,
              (97...122).contains(first), (97...122).contains(last),
              bytes.filter({ $0 == 39 }).count <= 1 else { return false }
        return bytes.allSatisfy { (97...122).contains($0) || $0 == 39 }
    }
    private static func validKey(_ bytes: [UInt8]) -> Bool {
        guard let space = bytes.firstIndex(of: 32), space > 0, space < bytes.count - 1 else { return false }
        return validWord(bytes[..<space]) && validWord(bytes[(space+1)...])
    }

    /// Only exact lowercase ASCII words, with at most one internal apostrophe.
    public func count(previous: String, word: String) -> UInt32 {
        guard previous.utf8.count <= 32, word.utf8.count <= 32 else { return 0 }
        let key = Array((previous + " " + word).utf8)
        guard Self.validKey(key) else { return 0 }
        var low = 0, high = offsets.count
        while low < high {
            let mid = low + (high - low) / 2
            let pos = offsets[mid], length = Int(data[pos])
            let stored = data[(pos + 1)..<(pos + 1 + length)]
            if stored.elementsEqual(key) { return Self.uint32(data, at: pos + 1 + length) }
            if stored.lexicographicallyPrecedes(key) { low = mid + 1 } else { high = mid }
        }
        return 0
    }
}
