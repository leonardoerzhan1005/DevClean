import XCTest
@testable import DevClean

final class DockerParsingTests: XCTestCase {

    func testParseSizeHandlesDockerUnits() {
        XCTAssertEqual(DockerService.parseSize("0B"), 0)
        XCTAssertEqual(DockerService.parseSize("1kB"), 1024)
        XCTAssertEqual(DockerService.parseSize("1MB"), 1024 * 1024)
        XCTAssertEqual(DockerService.parseSize("2GB"), 2 * 1024 * 1024 * 1024)
        XCTAssertEqual(DockerService.parseSize("12.4GB"),
                       Int64(12.4 * 1024 * 1024 * 1024))
    }

    func testParseSizeIgnoresPercentSuffix() {
        // docker prints "4.158GB (33%)" in the Reclaimable column
        XCTAssertEqual(DockerService.parseSize("4.158GB (33%)"),
                       Int64(4.158 * 1024 * 1024 * 1024))
    }

    func testParseSizeSurvivesGarbage() {
        XCTAssertEqual(DockerService.parseSize(""), 0)
        XCTAssertEqual(DockerService.parseSize("N/A"), 0)
    }

    func testPruneCommandsAreExpected() {
        XCTAssertEqual(DockerPrune.dangling.command, "docker system prune -f")
        XCTAssertEqual(DockerPrune.unusedImages.command, "docker image prune -a -f")
        XCTAssertTrue(DockerPrune.volumes.isDangerous)
        XCTAssertFalse(DockerPrune.dangling.isDangerous)
    }
}

final class FormattingTests: XCTestCase {

    func testZeroIsNotPrintedAsZeroKB() {
        XCTAssertEqual(Int64(0).formattedBytes, "0 KB")
        XCTAssertEqual(Int64(-5).formattedBytes, "0 KB")
    }

    func testBytesAreFormatted() {
        XCTAssertFalse(Int64(5 * 1024 * 1024).formattedBytes.isEmpty)
        XCTAssertEqual(Int64(3 * 1024 * 1024 * 1024).formattedBytes, "3.22 GB")
    }

    func testEnglishPlurals() {
        XCTAssertEqual(plural(1, "file", "files"), "1 file")
        XCTAssertEqual(plural(2, "file", "files"), "2 files")
        XCTAssertEqual(plural(5, "file", "files"), "5 files")
        XCTAssertEqual(plural(11, "file", "files"), "11 files")
        XCTAssertEqual(plural(21, "file", "files"), "21 files")
        XCTAssertEqual(plural(112, "file", "files"), "112 files")
        XCTAssertEqual(plural(0, "file", "files"), "0 files")
        XCTAssertEqual(plural(1, "directory", "directories"), "1 directory")
        XCTAssertEqual(plural(101, "directory", "directories"), "101 directories")
    }

    func testRelativeDates() {
        XCTAssertEqual(Date().relativeText, "today")
        XCTAssertEqual(Date(timeIntervalSinceNow: -86400 - 60).relativeText, "yesterday")
        XCTAssertEqual(Date(timeIntervalSinceNow: -10 * 86400 - 7200).relativeText, "10 days ago")
        XCTAssertEqual(Date(timeIntervalSinceNow: -45 * 86400).relativeText, "1 month ago")
        XCTAssertEqual(Date(timeIntervalSinceNow: -100 * 86400).relativeText, "3 months ago")
        XCTAssertEqual(Date(timeIntervalSinceNow: -400 * 86400).relativeText, "1 year ago")
        XCTAssertEqual(Date(timeIntervalSinceNow: -800 * 86400).relativeText, "2 years ago")
    }
}

final class GitignoreTests: XCTestCase {

    func testSecretsAreAlwaysIgnored() {
        let content = GitignoreTemplates.content(for: [])
        for line in [".env", "*.pem", "id_rsa"] {
            XCTAssertTrue(content.contains(line), "\(line) must be in every .gitignore")
        }
        XCTAssertTrue(content.contains("!.env.example"), "The example config must not be ignored")
    }

    func testStackSpecificEntries() {
        XCTAssertTrue(GitignoreTemplates.content(for: [.node]).contains("node_modules/"))
        XCTAssertTrue(GitignoreTemplates.content(for: [.rust]).contains("target/"))
        XCTAssertTrue(GitignoreTemplates.content(for: [.python]).contains("__pycache__/"))
        XCTAssertTrue(GitignoreTemplates.content(for: [.unity]).contains("Library/"))
    }

    func testMultipleStacksAreCombined() {
        let content = GitignoreTemplates.content(for: [.node, .python])
        XCTAssertTrue(content.contains("node_modules/"))
        XCTAssertTrue(content.contains(".venv/"))
    }
}

final class SizeCacheTests: XCTestCase {

    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("devclean-cache-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        SizeCache.shared.forget(paths: [folder.path])
        try? FileManager.default.removeItem(at: folder)
    }

    func testValueIsReturnedWhileDirectoryUnchanged() {
        let mtime = SizeCache.modificationDate(of: folder.path)
        XCTAssertNotNil(mtime)
        SizeCache.shared.store(path: folder.path, size: 12345, directoryModified: mtime)
        XCTAssertEqual(SizeCache.shared.cached(for: folder.path, directoryModified: mtime), 12345)
    }

    func testChangedDirectoryInvalidatesEntry() throws {
        let mtime = SizeCache.modificationDate(of: folder.path)
        SizeCache.shared.store(path: folder.path, size: 999, directoryModified: mtime)

        // A new file moves the directory's mtime — the cache must miss.
        FileManager.default.createFile(atPath: folder.appendingPathComponent("x").path,
                                       contents: Data([1, 2, 3]))
        let updated = SizeCache.modificationDate(of: folder.path)
        XCTAssertNil(SizeCache.shared.cached(for: folder.path, directoryModified: updated))
    }

    func testForgetRemovesEntry() {
        let mtime = SizeCache.modificationDate(of: folder.path)
        SizeCache.shared.store(path: folder.path, size: 42, directoryModified: mtime)
        SizeCache.shared.forget(paths: [folder.path])
        XCTAssertNil(SizeCache.shared.cached(for: folder.path, directoryModified: mtime))
    }

    func testUnknownPathIsAMiss() {
        XCTAssertNil(SizeCache.shared.cached(for: "/nope", directoryModified: Date()))
        XCTAssertNil(SizeCache.shared.cached(for: folder.path, directoryModified: nil))
    }
}

final class ChunkSizeTests: XCTestCase {

    func testSmallListsAreSpreadAcrossLanes() {
        // Forty cache directories must spread over several du processes.
        let size = DiskSizer.parallelChunkSize(for: 40)
        XCTAssertLessThan(size, 40)
        let chunks = Array(1...40).chunked(into: size)
        XCTAssertGreaterThan(chunks.count, 1)
    }

    func testLargeListsKeepReasonableChunks() {
        XCTAssertEqual(DiskSizer.parallelChunkSize(for: 2000), 60)
        XCTAssertEqual(DiskSizer.parallelChunkSize(for: 1), 1)
        XCTAssertEqual(DiskSizer.parallelChunkSize(for: 0), 1)
    }

    func testEveryPathEndsUpInExactlyOneChunk() {
        for count in [1, 7, 40, 137, 500] {
            let paths = (0..<count).map { "p\($0)" }
            let chunks = paths.chunked(into: DiskSizer.parallelChunkSize(for: count))
            XCTAssertEqual(chunks.flatMap { $0 }.count, count)
            XCTAssertEqual(Set(chunks.flatMap { $0 }).count, count)
        }
    }
}
