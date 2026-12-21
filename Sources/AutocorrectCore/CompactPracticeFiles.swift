import Foundation

/// Bounded local file reads; caller owns the security-scoped access lifetime.
enum CompactPracticeFiles {
    enum ReadError: Error, Equatable {
        case invalidDirectory, invalidFile, invalidSize
    }

    static func read(directory: URL) throws -> (candidate: Data, notice: Data) {
        let values = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink == false else {
            throw ReadError.invalidDirectory
        }
        return (
            try readFile(directory.appendingPathComponent("protection.txt"), limit: 4 * 1024 * 1024),
            try readFile(directory.appendingPathComponent("Copyright"), limit: 64 * 1024)
        )
    }

    private static func readFile(_ url: URL, limit: Int) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink == false else {
            throw ReadError.invalidFile
        }
        guard let size = values.fileSize, size > 0, size <= limit else { throw ReadError.invalidSize }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        while data.count <= limit {
            let chunk = try handle.read(upToCount: min(64 * 1024, limit + 1 - data.count)) ?? Data()
            if chunk.isEmpty { break }
            data.append(chunk)
        }
        guard !data.isEmpty, data.count <= limit, data.count == size else { throw ReadError.invalidSize }
        return data
    }
}
