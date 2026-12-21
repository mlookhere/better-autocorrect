import Foundation
import Testing
@testable import AutocorrectCore

struct CompactPracticeFilesTests {
    private func withFolder(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder)
    }

    @Test func exactFilesReadWithoutTransformation() throws {
        try withFolder { folder in
            let candidate = Data("synthetic\n".utf8)
            let notice = Data("Copyright\r\nnotice\n".utf8)
            try candidate.write(to: folder.appendingPathComponent("protection.txt"))
            try notice.write(to: folder.appendingPathComponent("Copyright"))
            let files = try CompactPracticeFiles.read(directory: folder)
            #expect(files.candidate == candidate)
            #expect(files.notice == notice)
        }
    }

    @Test func missingEmptyAndOversizedFilesRejected() throws {
        try withFolder { folder in
            let candidate = folder.appendingPathComponent("protection.txt")
            let notice = folder.appendingPathComponent("Copyright")
            #expect(throws: (any Error).self) { try CompactPracticeFiles.read(directory: folder) }
            try Data("synthetic".utf8).write(to: candidate)
            try Data().write(to: notice)
            #expect(throws: CompactPracticeFiles.ReadError.invalidSize) { try CompactPracticeFiles.read(directory: folder) }
            try Data(repeating: 97, count: 64 * 1024 + 1).write(to: notice)
            #expect(throws: CompactPracticeFiles.ReadError.invalidSize) { try CompactPracticeFiles.read(directory: folder) }
            try Data("notice".utf8).write(to: notice)
            try Data(repeating: 97, count: 4 * 1024 * 1024 + 1).write(to: candidate)
            #expect(throws: CompactPracticeFiles.ReadError.invalidSize) { try CompactPracticeFiles.read(directory: folder) }
        }
    }

    @Test func symbolicLinksAndDirectoriesRejected() throws {
        try withFolder { folder in
            let candidate = folder.appendingPathComponent("protection.txt")
            let notice = folder.appendingPathComponent("Copyright")
            let outside = folder.appendingPathComponent("other")
            try Data("synthetic".utf8).write(to: outside)
            try FileManager.default.createSymbolicLink(at: candidate, withDestinationURL: outside)
            try Data("notice".utf8).write(to: notice)
            #expect(throws: CompactPracticeFiles.ReadError.invalidFile) { try CompactPracticeFiles.read(directory: folder) }
            try FileManager.default.removeItem(at: candidate)
            try FileManager.default.createDirectory(at: candidate, withIntermediateDirectories: false)
            #expect(throws: CompactPracticeFiles.ReadError.invalidFile) { try CompactPracticeFiles.read(directory: folder) }
        }
    }
}
